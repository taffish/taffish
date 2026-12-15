(in-package :han.host)

;; All file operations below return either a nonnegative result or -errno.
;; File descriptors are never returned to application code. Buffers are
;; specialized, contiguous octet vectors, pinned across each foreign call.
(defun %fo-buffer (length)
  ;; LispWorks does not permit a zero-sized pinnable array. Empty IO
  ;; still returns zero bytes and never transfers this spare byte.
  (make-array (max 1 length) :element-type '(unsigned-byte 8)
              #+lispworks :allocation #+lispworks :pinnable))

;; On Linux x86-64, use the kernel's blocking getrandom operation via the
;; longstanding libc syscall entry. Neither getentropy nor its getrandom
;; wrapper is available in glibc before 2.25. Never use this number on
;; another ABI. Other targets retain getentropy's all-or-error contract.
#+(and linux (or x86-64 x86_64))
(defconstant +fo-sys-getrandom+ 318)

(defun standard-output-terminal-p ()
  "Whether the process stdout descriptor (1) refers to a terminal."
  #+sbcl (= 1 (sb-unix:unix-isatty 1))
  #+lispworks (= 1 (%lispworks-isatty 1))
  #+(and ecl unicode (or darwin linux)) (%ecl-isatty 1)
  #+(and ccl 64-bit-target (or darwin linux))
  (= 1 (ccl:external-call "isatty" :int 1 :int))
  #-(or sbcl lispworks (and ecl unicode (or darwin linux))
        (and ccl 64-bit-target (or darwin linux)))
  (signal-unsupported-host-function 'standard-output-terminal-p))

#+(and (or sbcl lispworks) (or darwin macosx linux))
(progn
  ;; SB-UNIX's stat values lose fractions of seconds. LispWorks' file
  ;; information follows links. Read the full native struct stat here.
  ;; Offsets are bytes in Darwin arm64 and Linux x86-64, respectively.
  (defun %fo-decode-stat (buffer)
    (labels ((unsigned-field (offset width)
               (loop with word = 0
                     for i downfrom (+ offset width -1) to offset
                     do (setf word (+ (ash word 8) (aref buffer i)))
                     finally (return word)))
             (signed-long (index)
               (let ((word (unsigned-field index 8)))
                 (if (logbitp 63 word) (- word (ash 1 64)) word))))
      #+(or darwin macosx)
      (values (unsigned-field 4 2) (unsigned-field 0 4) (unsigned-field 8 8)
              (unsigned-field 6 2) (unsigned-field 16 4) (signed-long 96)
              (signed-long 48) (signed-long 56) (signed-long 64) (signed-long 72))
      #+linux
      (values (unsigned-field 24 4) (unsigned-field 0 8) (unsigned-field 8 8)
              (unsigned-field 16 8) (unsigned-field 28 4) (signed-long 48)
              (signed-long 88) (signed-long 96) (signed-long 104) (signed-long 112))))

  (defun %fo-check-layout ()
    ;; Check before creating an entry. A late failure in fstat would
    ;; leave us unable to verify its identity for cleanup.
    (unless (member (machine-type)
                    #+(or darwin macosx) '("arm64" "aarch64")
                    #+linux '("x86-64" "x86_64" "amd64") :test #'string-equal)
      (error 'unsupported-host-function :function-name 'file-info
             :implementation (lisp-implementation-type))))

  (defun %fo-stat (name fd follow)
    (let* ((buffer (%fo-buffer 256))
           (result (%fo-stat-into name fd follow buffer)))
      (if (minusp result) result (%fo-decode-stat buffer)))))

#+(and sbcl (or darwin linux))
(progn
  (sb-alien:define-alien-routine ("getuid" %fo-uid) sb-alien:unsigned-int)
  (sb-alien:define-alien-routine ("geteuid" %fo-euid) sb-alien:unsigned-int)
  (sb-alien:define-alien-routine ("stat" %fo-stat-raw) sb-alien:int
    (path sb-alien:c-string) (buffer sb-alien:system-area-pointer))
  (sb-alien:define-alien-routine ("lstat" %fo-lstat-raw) sb-alien:int
    (path sb-alien:c-string) (buffer sb-alien:system-area-pointer))
  (sb-alien:define-alien-routine ("fstat" %fo-fstat-raw) sb-alien:int
    (fd sb-alien:int) (buffer sb-alien:system-area-pointer))
  (sb-alien:define-alien-routine ("fsync" %fo-fsync-raw) sb-alien:int (fd sb-alien:int))
  (sb-alien:define-alien-routine ("fchmod" %fo-fchmod-raw) sb-alien:int
    (fd sb-alien:int) (mode sb-alien:int))
  (sb-alien:define-alien-routine ("chmod" %fo-chmod-raw) sb-alien:int
    (path sb-alien:c-string) (mode sb-alien:int))
  (sb-alien:define-alien-routine ("rmdir" %fo-rmdir-raw) sb-alien:int (path sb-alien:c-string))
  #+(and linux (or x86-64 x86_64))
  (sb-alien:define-alien-routine ("syscall" %fo-getrandom) sb-alien:long
    (number sb-alien:long) (buffer sb-alien:system-area-pointer)
    (length sb-alien:unsigned-long) (flags sb-alien:unsigned-long))
  #-(and linux (or x86-64 x86_64))
  (sb-alien:define-alien-routine ("getentropy" %fo-entropy-raw) sb-alien:int
    (buffer sb-alien:system-area-pointer) (length sb-alien:unsigned-long))

  (defmacro %fo-sb-call (call)
    `(multiple-value-bind (result errno) ,call
       (cond ((eq result t) 0)
             ((null result) (- errno))
             ((minusp result) (- (sb-alien:get-errno)))
             (t result))))

  (defun %fo-stat-into (name fd follow buffer)
    (let ((sb-alien::*default-c-string-external-format* :utf-8))
      (sb-sys:with-pinned-objects (buffer)
        (let ((ptr (sb-sys:vector-sap buffer)))
          (%fo-sb-call (cond (fd (%fo-fstat-raw fd ptr))
                             (follow (%fo-stat-raw name ptr))
                             (t (%fo-lstat-raw name ptr))))))))

  (defun %fo-path-call (op name &optional (mode 0) (flags 0))
    (let ((sb-alien::*default-c-string-external-format* :utf-8)
          (name (coerce name 'simple-string)))
      (ecase op
        (:open (%fo-sb-call (sb-unix:unix-open name flags mode)))
        (:chmod (%fo-sb-call (%fo-chmod-raw name mode)))
        (:mkdir (%fo-sb-call (sb-unix:unix-mkdir name mode)))
        (:rmdir (%fo-sb-call (%fo-rmdir-raw name)))
        (:unlink (%fo-sb-call (sb-unix:unix-unlink name))))))

  (defun %fo-fd-call (op fd &optional (mode 0))
    (ecase op
      (:sync (%fo-sb-call (%fo-fsync-raw fd)))
      (:close (%fo-sb-call (sb-unix:unix-close fd)))
      (:chmod (%fo-sb-call (%fo-fchmod-raw fd mode)))))

  (defun %fo-io (op fd buffer count)
    (sb-sys:with-pinned-objects (buffer)
      (let ((ptr (sb-sys:vector-sap buffer)))
        (ecase op
          (:read (%fo-sb-call (sb-unix:unix-read fd ptr count)))
          (:write (%fo-sb-call (sb-unix:unix-write fd buffer 0 count)))
          (:entropy
           #+(and linux (or x86-64 x86_64))
           (%fo-sb-call (%fo-getrandom +fo-sys-getrandom+ ptr count 0))
           #-(and linux (or x86-64 x86_64))
           (%fo-sb-call (%fo-entropy-raw ptr count))))))))

#+(and lispworks (or darwin macosx linux))
(progn
  (fli:define-foreign-function (%fo-uid "getuid") () :result-type :unsigned-int)
  (fli:define-foreign-function (%fo-euid "geteuid") () :result-type :unsigned-int)
  (fli:define-foreign-function (%fo-stat-raw "stat")
      ((name (:pointer :void)) (buffer :lisp-simple-1d-array)) :result-type :int)
  (fli:define-foreign-function (%fo-lstat-raw "lstat")
      ((name (:pointer :void)) (buffer :lisp-simple-1d-array)) :result-type :int)
  (fli:define-foreign-function (%fo-fstat-raw "fstat")
      ((fd :int) (buffer :lisp-simple-1d-array)) :result-type :int)
  (fli:define-foreign-function (%fo-fsync-raw "fsync") ((fd :int)) :result-type :int)
  (fli:define-foreign-function (%fo-fchmod-raw "fchmod")
      ((fd :int) (mode :int)) :result-type :int)
  (fli:define-foreign-function (%fo-chmod-raw "chmod")
      ((name (:pointer :void)) (mode :int)) :result-type :int)
  (fli:define-foreign-function (%fo-mkdir-raw "mkdir")
      ((name (:pointer :void)) (mode :int)) :result-type :int)
  (fli:define-foreign-function (%fo-rmdir-raw "rmdir")
      ((name (:pointer :void))) :result-type :int)
  (fli:define-foreign-function (%fo-unlink-raw "unlink")
      ((name (:pointer :void))) :result-type :int)
  (fli:define-foreign-function (%fo-read-raw "read")
      ((fd :int) (buffer :lisp-simple-1d-array) (size :size-t)) :result-type :ssize-t)
  (fli:define-foreign-function (%fo-write-raw "write")
      ((fd :int) (buffer :lisp-simple-1d-array) (size :size-t)) :result-type :ssize-t)
  #+(and linux (or x86-64 x86_64))
  (fli:define-foreign-function (%fo-getrandom "syscall")
      ((number :long) (buffer :lisp-simple-1d-array) (size :size-t) (flags :unsigned-long))
      :result-type :long)
  #-(and linux (or x86-64 x86_64))
  (fli:define-foreign-function (%fo-entropy-raw "getentropy")
      ((buffer :lisp-simple-1d-array) (size :size-t)) :result-type :int)

  (defun %fo-lw-result (value)
    (if (minusp value) (- (lw:errno-value)) value))

  (defun %fo-stat-into (name fd follow buffer)
    (if fd
        (%fo-lw-result (%fo-fstat-raw fd buffer))
        (fli:with-dynamic-foreign-objects ()
          (let ((path (fli:convert-to-dynamic-foreign-string name :external-format :utf-8)))
            (%fo-lw-result (if follow (%fo-stat-raw path buffer)
                               (%fo-lstat-raw path buffer)))))))

  (defun %fo-path-call (op name &optional (mode 0) (flags 0))
    (fli:with-dynamic-foreign-objects ()
      (let ((path (fli:convert-to-dynamic-foreign-string name :external-format :utf-8)))
        (%fo-lw-result
         (ecase op
           (:open (%lispworks-open path flags mode))
           (:chmod (%fo-chmod-raw path mode))
           (:mkdir (%fo-mkdir-raw path mode))
           (:rmdir (%fo-rmdir-raw path))
           (:unlink (%fo-unlink-raw path)))))))

  (defun %fo-fd-call (op fd &optional (mode 0))
    (%fo-lw-result
     (ecase op
       (:sync (%fo-fsync-raw fd))
       (:close (%lispworks-close fd))
       (:chmod (%fo-fchmod-raw fd mode)))))

  (defun %fo-io (op fd buffer count)
    (%fo-lw-result
     (ecase op
       (:read (%fo-read-raw fd buffer count))
       (:write (%fo-write-raw fd buffer count))
       (:entropy
        #+(and linux (or x86-64 x86_64))
        (%fo-getrandom +fo-sys-getrandom+ buffer count 0)
        #-(and linux (or x86-64 x86_64))
        (%fo-entropy-raw buffer count))))))

#+(and ecl unicode (or darwin linux))
(progn
  (ffi:clines "#include <errno.h>" "#include <fcntl.h>" "#include <sys/stat.h>"
              "#include <unistd.h>"
              #-(and linux (or x86-64 x86_64)) "#include <sys/random.h>"
              "#ifdef __APPLE__"
              "#define HAN_MTIME(st) (st).st_mtimespec"
              "#define HAN_CTIME(st) (st).st_ctimespec"
              "#else"
              "#define HAN_MTIME(st) (st).st_mtim"
              "#define HAN_CTIME(st) (st).st_ctim"
              "#endif")

  (defun %fo-uid () (ffi:c-inline () () :unsigned-int "getuid()" :one-liner t))
  (defun %fo-euid () (ffi:c-inline () () :unsigned-int "geteuid()" :one-liner t))

  (defun %fo-stat (name fd follow)
    (ffi:c-inline ((%ecl-c-string name) (or fd -1) (if follow 1 0))
                  (:cstring :int :int)
                  (values :int :uint64-t :uint64-t :uint64-t :uint64-t
                          :int64-t :int64-t :int64-t :int64-t :int64-t)
      "{ struct stat st = {0};
         int rc = #1 >= 0 ? fstat(#1, &st) : (#2 ? stat(#0, &st) : lstat(#0, &st));
         @(return 0) = rc < 0 ? -errno : (int)st.st_mode;
         @(return 1) = st.st_dev; @(return 2) = st.st_ino;
         @(return 3) = st.st_nlink; @(return 4) = st.st_uid;
         @(return 5) = st.st_size; @(return 6) = HAN_MTIME(st).tv_sec;
         @(return 7) = HAN_MTIME(st).tv_nsec;
         @(return 8) = HAN_CTIME(st).tv_sec; @(return 9) = HAN_CTIME(st).tv_nsec; }"))

  (defun %fo-path-call (op name &optional (mode 0) (flags 0))
    (ffi:c-inline ((ecase op (:open 0) (:chmod 1) (:mkdir 2) (:rmdir 3) (:unlink 4))
                   (%ecl-c-string name) mode flags)
                  (:int :cstring :int :int) :int
      "{ int rc;
         switch (#0) {
         case 0: rc = open(#1, #3, #2); break;
         case 1: rc = chmod(#1, #2); break;
         case 2: rc = mkdir(#1, #2); break;
         case 3: rc = rmdir(#1); break;
         default: rc = unlink(#1); break;
         }
         @(return) = rc < 0 ? -errno : rc; }"))

  (defun %fo-fd-call (op fd &optional (mode 0))
    (ffi:c-inline ((ecase op (:sync 0) (:close 1) (:chmod 2)) fd mode)
                  (:int :int :int) :int
      "{ int rc = #0 == 0 ? fsync(#1) : (#0 == 1 ? close(#1) : fchmod(#1, #2));
         @(return) = rc < 0 ? -errno : rc; }"))

  (defun %fo-io (op fd buffer count)
    (ffi:c-inline ((ecase op (:read 0) (:write 1) (:entropy 2)) fd buffer count
                   #+(and linux (or x86-64 x86_64)) +fo-sys-getrandom+)
                  (:int :int :object :int #+(and linux (or x86-64 x86_64)) :long) :int
      #+(and linux (or x86-64 x86_64))
      "{ void *buf = #2->vector.self.b8;
         ssize_t rc = #0 == 0 ? read(#1, buf, #3) :
                      (#0 == 1 ? write(#1, buf, #3) : syscall(#4, buf, (size_t)#3, 0UL));
         @(return) = rc < 0 ? -errno : (int)rc; }"
      #-(and linux (or x86-64 x86_64))
      "{ void *buf = #2->vector.self.b8;
         ssize_t rc = #0 == 0 ? read(#1, buf, #3) :
                      (#0 == 1 ? write(#1, buf, #3) : getentropy(buf, #3));
         @(return) = rc < 0 ? -errno : (int)rc; }")))

#+(and ccl 64-bit-target (or darwin linux))
(progn
  (defun %fo-uid () (ccl:external-call "getuid" :unsigned-fullword))
  (defun %fo-euid () (ccl:external-call "geteuid" :unsigned-fullword))

  (defun %fo-stat (name fd follow)
    (ccl:rlet ((st :stat))
      (let ((rc
              (if fd
                  (ccl::int-errno-ffcall
                   (ccl::%kernel-import target::kernel-import-lisp-fstat)
                   :int fd :address st :int)
                  (ccl:with-encoded-cstrs :utf-8 ((path name))
                    (ccl::int-errno-ffcall
                     (ccl::%kernel-import
                      (if follow target::kernel-import-lisp-stat
                          target::kernel-import-lisp-lstat))
                     :address path :address st :int)))))
        (if (minusp rc)
            rc
            (values (ccl:pref st :stat.st_mode) (ccl:pref st :stat.st_dev)
                    (ccl:pref st :stat.st_ino) (ccl:pref st :stat.st_nlink)
                    (ccl:pref st :stat.st_uid) (ccl:pref st :stat.st_size)
                    (ccl:pref st #+darwin :stat.st_mtimespec.tv_sec #+linux :stat.st_mtim.tv_sec)
                    (ccl:pref st #+darwin :stat.st_mtimespec.tv_nsec #+linux :stat.st_mtim.tv_nsec)
                    (ccl:pref st #+darwin :stat.st_ctimespec.tv_sec #+linux :stat.st_ctim.tv_sec)
                    (ccl:pref st #+darwin :stat.st_ctimespec.tv_nsec #+linux :stat.st_ctim.tv_nsec))))))

  (defun %fo-ccl-result (value)
    (if (minusp value) (ccl::%get-errno) value))

  (defun %fo-path-call (op name &optional (mode 0) (flags 0))
    (ccl:with-encoded-cstrs :utf-8 ((path name))
      (if (eq op :open)
          (ccl::fd-open-path path flags mode)
          (%fo-ccl-result
           (ecase op
             (:chmod (ccl:external-call "chmod" :address path :int mode :int))
             (:mkdir (ccl:external-call "mkdir" :address path :int mode :int))
             (:rmdir (ccl:external-call "rmdir" :address path :int))
             (:unlink (ccl:external-call "unlink" :address path :int)))))))

  (defun %fo-fd-call (op fd &optional (mode 0))
    (%fo-ccl-result
     (ecase op
       (:sync (ccl:external-call "fsync" :int fd :int))
       (:close (ccl:external-call "close" :int fd :int))
       (:chmod (ccl:external-call "fchmod" :int fd :int mode :int)))))

  (defun %fo-io (op fd buffer count)
    (ccl:with-pointer-to-ivector (ptr buffer)
      (%fo-ccl-result
       (ecase op
         (:read (ccl:external-call "read" :int fd :address ptr :unsigned-doubleword count :signed-doubleword))
         (:write (ccl:external-call "write" :int fd :address ptr :unsigned-doubleword count :signed-doubleword))
         (:entropy
          #+(and linux (or x86-64 x86_64))
          (ccl:external-call "syscall" :signed-doubleword +fo-sys-getrandom+
                             :address ptr :unsigned-doubleword count :unsigned-doubleword 0
                             :signed-doubleword)
          #-(and linux (or x86-64 x86_64))
          (ccl:external-call "getentropy" :address ptr :unsigned-doubleword count :int)))))))

#-(and (or sbcl lispworks (and ecl unicode) (and ccl 64-bit-target))
       (or darwin macosx linux))
(progn
  (defun %fo-unavailable ()
    (error 'unsupported-host-function :function-name 'file-info
           :implementation (lisp-implementation-type)))
  (defun %fo-uid () (%fo-unavailable))
  (defun %fo-euid () (%fo-unavailable))
  (defun %fo-stat (&rest args) (declare (ignore args)) (%fo-unavailable))
  (defun %fo-path-call (&rest args) (declare (ignore args)) (%fo-unavailable))
  (defun %fo-fd-call (&rest args) (declare (ignore args)) (%fo-unavailable))
  (defun %fo-io (&rest args) (declare (ignore args)) (%fo-unavailable)))


(defun %fo-entropy-read (op fd buffer count)
  ;; Report a byte count for both APIs. A zero from getrandom must never
  ;; be mistaken for a successful getentropy call.
  (let ((rc (%fo-io op fd buffer count)))
    #+(and linux (or x86-64 x86_64)) rc
    #-(and linux (or x86-64 x86_64)) (if (zerop rc) count rc)))
