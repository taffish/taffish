(in-package :han.host)

;; Compile the fixed, local C source with the host at build time. Only the
;; resulting module is needed by the FASL/delivered image. No compiler,
;; build tree, writable temporary directory or companion file at run time.
;; Keep UIOP references out of native programs linked by ECL. The build
;; macro is only needed while compiling this file or loading it as source.
(eval-when (:compile-toplevel :execute)
  (defmacro %build-launcher ()
    (let* ((source (merge-pathnames "child-linux.c" (or *compile-file-truename* *load-truename*)))
           (dir (make-private-directory (uiop:temporary-directory)))
           (file (concatenate 'string dir "child.so")))
      (unwind-protect
           (progn
             (uiop:run-program (list "cc" "-std=c11" "-O2" "-fPIC" "-shared" "-Wl,-z,now"
                                     "-o" file (uiop:native-namestring source))
                               :output :interactive :error-output :interactive)
             (list 'quote (read-regular-file-octets file :max-bytes 1048576)))
        (%fo-path-call :unlink file)
        (%fo-path-call :rmdir dir)))))

(defparameter *linux-launcher* (%build-launcher))

#+ecl
(ffi:clines "#include <stdint.h>" "#include <unistd.h>" "#include <dlfcn.h>")
(%p-binding %p-memfd "syscall" :long :long :ptr :long)
(%p-binding %p-dlopen "dlopen" :ptr :ptr :int)
(%p-binding %p-dlclose "dlclose" :int :ptr)
#+lispworks
(fli:define-foreign-funcallable %p-call-launcher ((plan :unsigned-long)) :result-type :int)

(defun %p-invoke (entry plan)
  #+lispworks (%p-call-launcher (fli:make-pointer :address entry) plan)
  #+sbcl (sb-alien:alien-funcall
          (sb-alien:sap-alien (sb-sys:int-sap entry)
                              (function sb-alien:int sb-alien:unsigned-long))
          plan)
  #+ccl (ccl:ff-call (ccl:%int-to-ptr entry) :unsigned-doubleword plan :int)
  #+ecl (ffi:c-inline (entry plan) (:uint64-t :uint64-t) :int
                      "((int (*)(const uintptr_t *))(uintptr_t)#0)((const uintptr_t *)#1)"
                      :one-liner t))

(defun %p-launcher-module ()
  ;; Linux x86-64 SYS_memfd_create, MFD_CLOEXEC | MFD_ALLOW_SEALING.
  ;; Keep the descriptor until dlclose. Never cache a native address in
  ;; an image or re-use the descriptor's path across concurrent launches.
  (let ((fd (%p-memfd 319 (%p-utf8 "han-child") 3)))
    (when (minusp fd) (%child-error :launcher (%p-errno)))
    (%p-own-fd fd)
    (handler-case (%fo-write-transfer nil fd *linux-launcher* #'%fo-io)
      (file-operation-error (e) (%child-error :launcher (file-operation-error-errno e))))
    ;; F_ADD_SEALS: immutable before the system loader sees the module.
    (%p-checked (%p-fcntl fd 1033 15) :launcher)
    (let ((handle (%p-dlopen (%p-utf8 (format nil "/proc/self/fd/~D" fd)) 2))) ; RTLD_NOW
      (when (zerop handle) (%child-error :launcher))
      handle)))

#+lispworks
(defun %p-register-before-exec (child pid pipes plan confirm register)
  ;; The kernel child is waiting for one byte. A nonlocal exit during
  ;; registration must release it without running the requested command.
  (let (result)
    (unwind-protect
         (progn (funcall register child pid pipes)
                (setf (%p-u64 (+ plan 64)) 1))
      (setf result (%p-invoke confirm plan)))
    (when (minusp result)
      ;; The runtime owns this wait even if chdir or exec failed.
      (unwind-protect (child-status child :timeout nil) (close-child child))
      (%child-error :spawn (- result)))
    child))

(defun %p-launch (child arguments directory mode environment channels session
                  #+lispworks &optional #+lispworks (register #'%p-register))
  (%p-with-arena
    ;; Private LP64 request to han_launch. Words 4..6 select
    ;; /dev/null (zero) or an already duplicated descriptor above stderr.
    ;; Word 7 optionally points to a registration record. Word 8 commits it.
    (let* ((plan (%p-vector (list (%p-vector (mapcar #'%p-utf8 arguments))
                                  (%p-environment mode environment)
                                  (if directory (%p-utf8 directory) 0)
                                  (if session 1 0) 0 0 0
                                  #+lispworks (%p-allocate 16) #-lispworks 0
                                  0)))
           (pipes (%p-redirections channels
                                   (lambda (i fd) (setf (%p-u64 (+ plan 32 (* 8 i))) (or fd 0)))))
           (handle (%p-launcher-module)))
      (unwind-protect
           (let ((entry (%p-dlsym handle (%p-utf8 "han_launch")))
                 #+lispworks (confirm (%p-dlsym handle (%p-utf8 "han_confirm"))))
             #+lispworks (when (zerop confirm) (%child-error :launcher))
             (when (zerop entry) (%child-error :launcher))
             (let ((pid (%p-invoke entry plan)))
               (unless (plusp pid) (%child-error :spawn (- pid)))
               #+lispworks (%p-register-before-exec child pid pipes plan confirm register)
               #-lispworks (%p-register child pid pipes)))
        (%p-dlclose handle)))))
