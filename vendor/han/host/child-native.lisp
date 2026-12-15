(in-package :han.host)

;; Private LP64 POSIX bindings. No native Lisp process object is registered
;; for these children: only the holder of the child token calls waitpid.
;; Addresses are machine words only at this boundary. No Lisp heap address
;; survives a foreign call. The Darwin spawn objects are opaque.
#+ecl
(ffi:clines "#include <stdlib.h>" "#include <string.h>" "#include <errno.h>" "#include <stdint.h>"
            "#include <sys/wait.h>" "#include <sys/ioctl.h>" "#include <unistd.h>"
            "#include <poll.h>" "#include <spawn.h>" "#include <time.h>"
            "#include <fcntl.h>" "#include <signal.h>" "#include <dlfcn.h>"
            "#ifdef __APPLE__" "#include <crt_externs.h>" "#else"
            "extern int pipe2(int *, int);"
            "#if !defined(__x86_64__)"
            "extern int posix_spawn_file_actions_addclosefrom_np(posix_spawn_file_actions_t *, int);"
            "#endif"
            "#endif"
            "#if defined(__APPLE__) || !defined(__x86_64__)"
            "extern int posix_spawn_file_actions_addchdir_np(posix_spawn_file_actions_t *, const char *);"
            "_Static_assert(sizeof(posix_spawnattr_t)<=512 && sizeof(posix_spawn_file_actions_t)<=512,\"spawn ABI\");" "#endif")

(defmacro %p-binding (name c-name return &rest types)
  (let ((args (loop repeat (length types) collect (gensym "ARG"))))
    (flet ((native (type)
             (ecase type
               (:ptr #+sbcl 'sb-alien:unsigned-long #+lispworks :unsigned-long
                     #+ccl :unsigned-doubleword #+ecl :uint64-t)
               (:short #+sbcl 'sb-alien:short #-sbcl :short)
               (:int #+sbcl 'sb-alien:int #-sbcl :int)
               (:long #+sbcl 'sb-alien:long #+ccl :signed-doubleword
                      #-(or ccl sbcl) :long)
               (:void #+sbcl 'sb-alien:void #-sbcl :void))))
      #+sbcl
      `(sb-alien:define-alien-routine (,c-name ,name) ,(native return)
         ,@(mapcar (lambda (arg type) (list arg (native type))) args types))
      #+lispworks
      `(fli:define-foreign-function (,name ,c-name)
           ,(mapcar (lambda (arg type) (list arg (native type))) args types)
         :result-type ,(native return))
      #+ccl
      `(defun ,name ,args
         (ccl:external-call ,c-name
          ,@(loop for arg in args for type in types append (list (native type) arg))
          ,(native return)))
      #+ecl
      `(defun ,name ,args
         (ffi:c-inline ,args ,(mapcar #'native types) ,(native return)
           ,(format nil "~A~A(~{~A~^,~})" (if (eq return :ptr) "(uintptr_t)" "")
                    c-name (loop for type in types for i from 0
                                 collect (format nil "~A#~D"
                                                 (if (eq type :ptr) "(void*)(uintptr_t)" "") i)))
           :one-liner t)))))

(%p-binding %p-calloc "calloc" :ptr :long :long)
(%p-binding %p-free "free" :void :ptr)
(%p-binding %p-pipe #+linux "pipe2" #-linux "pipe" :int :ptr #+linux :int)
#-linux (%p-binding %p-ioctl "ioctl" :int :int :long)
#-linux (%p-binding %p-dup "dup" :int :int)
#+linux (%p-binding %p-fcntl "fcntl" :int :int :int :int)
#-linux (%p-binding %p-inherit "posix_spawn_file_actions_addinherit_np" :int :ptr :int)
(%p-binding %p-valid-fd "fcntl" :int :int :int)
(%p-binding %p-wait "waitpid" :int :int :ptr :int)
(%p-binding %p-kill "kill" :int :int :int)
(%p-binding %p-read "read" :long :int :ptr :long)
(%p-binding %p-poll "poll" :int :ptr :int :int)
(%p-binding %p-clock "clock_gettime" :int :int :ptr)
#-(and linux (or x86-64 x86_64))
(progn
  (%p-binding %p-actions "posix_spawn_file_actions_init" :int :ptr)
  (%p-binding %p-end-actions "posix_spawn_file_actions_destroy" :int :ptr)
  (%p-binding %p-attributes "posix_spawnattr_init" :int :ptr)
  (%p-binding %p-end-attributes "posix_spawnattr_destroy" :int :ptr)
  (%p-binding %p-flags "posix_spawnattr_setflags" :int :ptr :short)
  (%p-binding %p-mask "posix_spawnattr_setsigmask" :int :ptr :ptr)
  (%p-binding %p-default "posix_spawnattr_setsigdefault" :int :ptr :ptr)
  (%p-binding %p-add-dup "posix_spawn_file_actions_adddup2" :int :ptr :int :int)
  (%p-binding %p-add-open "posix_spawn_file_actions_addopen" :int :ptr :int :ptr :int :int)
  (%p-binding %p-chdir "posix_spawn_file_actions_addchdir_np" :int :ptr :ptr)
  #+linux (%p-binding %p-closefrom "posix_spawn_file_actions_addclosefrom_np" :int :ptr :int)
  (%p-binding %p-spawn "posix_spawn" :int :ptr :ptr :ptr :ptr :ptr :ptr))
#+linux (%p-binding %p-dlsym "dlsym" :ptr :ptr :ptr)
#-linux (%p-binding %p-environ "_NSGetEnviron" :ptr)
#+lispworks (%p-binding %p-memcpy "memcpy" :ptr :ptr :ptr :long)

(defun %p-errno ()
  #+sbcl (sb-alien:get-errno)
  #+ecl (ffi:c-inline () () :int "errno" :one-liner t)
  #+lispworks (lw:errno-value)
  #+ccl (- (ccl::%get-errno)))

(defmacro %p-memory (name bits)
  (let ((type (ecase bits
                (8 #+sbcl 'sb-sys:sap-ref-8 #+ccl 'ccl:%get-unsigned-byte
                   #+lispworks '(:unsigned :char) #+ecl "uint8_t")
                (16 #+sbcl 'sb-sys:sap-ref-16 #+ccl 'ccl:%get-unsigned-word
                    #+lispworks :unsigned-short #+ecl "uint16_t")
                (32 #+sbcl 'sb-sys:sap-ref-32 #+ccl 'ccl:%get-unsigned-long
                    #+lispworks :unsigned-int #+ecl "uint32_t")
                (64 #+sbcl 'sb-sys:sap-ref-64 #+ccl 'ccl::%get-unsigned-long-long
                    #+lispworks :unsigned-long #+ecl "uint64_t"))))
    #+ecl
    `(progn
       (defun ,name (ptr)
         (ffi:c-inline (ptr) (:uint64-t) :uint64-t
           ,(format nil "*(~A*)(uintptr_t)#0" type) :one-liner t))
       (defun (setf ,name) (value ptr)
         (ffi:c-inline (ptr value) (:uint64-t :uint64-t) :uint64-t
           ,(format nil "(*(~A*)(uintptr_t)#0 = #1)" type) :one-liner t)))
    #+sbcl
    `(defmacro ,name (ptr) (list ',type (list 'sb-sys:int-sap ptr) 0))
    #+ccl
    `(defmacro ,name (ptr) (list ',type (list 'ccl:%int-to-ptr ptr)))
    #+lispworks
    `(defmacro ,name (ptr)
       (list 'fli:dereference (list 'fli:make-pointer :address ptr :type (list 'quote ',type))))))

(%p-memory %p-u8 8)
(%p-memory %p-u16 16)
(%p-memory %p-u32 32)
(%p-memory %p-u64 64)

(defun %p-copy (address count)
  (let ((bytes (make-array count #+lispworks :allocation #+lispworks :static :element-type '(unsigned-byte 8))))
    #+sbcl
    (sb-sys:with-pinned-objects (bytes)
      (sb-kernel:system-area-ub8-copy (sb-sys:int-sap address) 0
                                      (sb-sys:vector-sap bytes) 0 count))
    #+ecl
    (ffi:c-inline (bytes address count) (:object :uint64-t :long) :void
                  "memcpy(#0->vector.self.b8,(void*)(uintptr_t)#1,#2)" :one-liner t)
    #+ccl
    (ccl:with-pointer-to-ivector (dest bytes)
      (ccl:external-call "memcpy" :address dest :unsigned-doubleword address
                         :unsigned-doubleword count :address))
    #+lispworks
    (fli:with-dynamic-lisp-array-pointer (dest bytes)
      (%p-memcpy (fli:pointer-address dest) address count))
    bytes))

#+ecl
(progn
  ;; ECL 26.5.5 snapshots active Lisp threads at shutdown and then tries
  ;; to interrupt them. A short-lived wait thread can disappear in between.
  ;; Start one persistent waiter on demand. Acknowledge its startup before
  ;; handing over ownership. No Lisp thread is needed per child.
  (defvar *ecl-wait-lock* (mp:make-lock :name "Han child waits"))
  (defvar *ecl-wake* (mp:make-semaphore))
  (defvar *ecl-waiter* nil)
  (defvar *ecl-polls* nil)

  (defun %ecl-wait-loop (ready)
    (mp:signal-semaphore ready)
    (loop
      (mp:wait-on-semaphore *ecl-wake*)
      ;; Poll all outstanding PIDs without waiting for any one to exit.
      (loop while (mp:with-lock (*ecl-wait-lock*)
                    (setf *ecl-polls* (delete-if-not #'funcall *ecl-polls*)))
            do (sleep 1/20))))

  (defun %p-start-reaper (poll)
    (mp:with-lock (*ecl-wait-lock*)
      (unless (and *ecl-waiter* (mp:process-active-p *ecl-waiter*))
        (let ((ready (mp:make-semaphore)))
          (setf *ecl-waiter* (mp:process-run-function "Han child wait" #'%ecl-wait-loop ready))
          (unless *ecl-waiter* (return-from %p-start-reaper nil))
          (mp:wait-on-semaphore ready)
          (when *ecl-polls* (mp:signal-semaphore *ecl-wake*))))
      ;; Queue and wake under the same lock so an idle transition cannot
      ;; lose a newly transferred wait.
      (unless *ecl-polls* (mp:signal-semaphore *ecl-wake*))
      (push poll *ecl-polls*)
      t)))

#-(or lispworks ecl)
(defun %p-start-reaper (function)
  #+sbcl (sb-thread:make-thread function :name "Han child wait")
  #+ccl (ccl:process-run-function "Han child wait" function))

;; A per-operation arena. All allocations and pipe ends have a single
;; cleanup path, including partial setup or failed exec.
(defvar *p-pointers*)
(defvar *p-fds*)

(defmacro %p-with-arena (&body body)
  `(let ((*p-pointers* nil) (*p-fds* nil))
     (unwind-protect (progn ,@body)
       (dolist (fd *p-fds*) (%close-lock-file fd))
       (mapc #'%p-free *p-pointers*))))

(defun %p-allocate (size)
  (let ((ptr (%p-calloc 1 size)))
    (when (zerop ptr) (%child-error :allocate (%p-errno)))
    (push ptr *p-pointers*)
    ptr))

(defun %p-checked (result operation)
  (unless (zerop result)
    (%child-error operation (if (minusp result) (%p-errno) result))))

(defun %p-utf8 (text)
  ;; Encode argv and newly supplied environment entries independently of
  ;; the host locale. The zero-initialized spare byte terminates the string.
  (let* ((start (%p-allocate (1+ (* 4 (length text)))))
         (ptr start))
    (flet ((emit (n) (setf (%p-u8 ptr) n) (incf ptr)))
      (loop for ch across text for code = (char-unicode-scalar ch)
            do (unless (and code (plusp code)) (%child-error :invalid-text))
               (cond ((< code 128) (emit code))
                     (t (cond ((< code #x800) (emit (logior #xc0 (ash code -6))))
                              (t (if (< code #x10000)
                                     (emit (logior #xe0 (ash code -12)))
                                     (progn
                                       (emit (logior #xf0 (ash code -18)))
                                       (emit (logior #x80 (ldb (byte 6 12) code)))))
                                 (emit (logior #x80 (ldb (byte 6 6) code)))))
                        (emit (logior #x80 (ldb (byte 6 0) code)))))))
    start))

(defun %p-vector (pointers)
  (let ((ptr (%p-allocate (* 8 (1+ (length pointers))))))
    (loop for p in pointers for slot from ptr by 8 do (setf (%p-u64 slot) p))
    ptr))

(defun %p-environment (mode pairs)
  ;; Preserve inherited bytes, including entries outside the Lisp locale.
  (let ((parent (unless (eq mode :replace)
                  (let ((p #+linux (%p-dlsym 0 (%p-utf8 "environ"))
                           #-linux (%p-environ)))
                    (when (zerop p) (%child-error :environment))
                    (%p-u64 p)))))
    (if (eq mode :inherit)
        parent
        (let ((keys (loop for (name . nil) in pairs
                          collect (%p-utf8 (concatenate 'string name "=")))))
          (flet ((overridden (entry)
                   (some (lambda (key)
                           (loop for i from 0 for b = (%p-u8 (+ key i))
                                 until (zerop b) always (= b (%p-u8 (+ entry i)))))
                         keys)))
            (%p-vector
             (append (when (and parent (plusp parent))
                       (loop for slot from parent by 8 for entry = (%p-u64 slot)
                             until (zerop entry) unless (overridden entry) collect entry))
                     (loop for (name . value) in pairs
                           collect (%p-utf8 (concatenate 'string name "=" value))))))))))

(defun %p-own-fd (fd)
  (when (minusp fd) (%child-error :duplicate (%p-errno)))
  (push fd *p-fds*)
  ;; Darwin FIOCLEX has no variadic value argument.
  #-linux (%p-checked (%p-ioctl fd #x20006601) :close-on-exec)
  fd)

(defun %p-source-fd (fd)
  ;; dup2 sources must not be clobbered by another standard-stream action.
  #+linux (%p-own-fd (%p-fcntl fd 1030 3)) ; F_DUPFD_CLOEXEC
  #-linux (loop for copy = (%p-own-fd (%p-dup fd)) until (> copy 2) finally (return copy)))

(defun %p-redirections (channels redirect)
  ;; Snapshot inherited descriptors before allocating any pipe, including
  ;; when one of the three standard descriptors was closed in the parent.
  (loop for kind in channels for target from 0
        when (eq kind :inherit)
          do (when (minusp (%p-valid-fd target 1)) (%child-error :inherit (%p-errno)))
             (funcall redirect target #+linux (%p-source-fd target) #-linux target))
  (loop for kind in channels for target from 0
        collect
        (ecase kind
          (:inherit nil)
          (:null (funcall redirect target nil) nil)
          (:pipe
           (let ((pair (%p-allocate 8)))
             (%p-checked (%p-pipe pair #+linux #o2000000) :pipe)
             (let ((read (%p-u32 pair)) (write (%p-u32 (+ 4 pair))))
               (push read *p-fds*) (push write *p-fds*)
               #-linux
               (dolist (fd (list read write))
                 (%p-checked (%p-ioctl fd #x20006601) :close-on-exec))
               (funcall redirect target (if (> write 2) write (%p-source-fd write)))
               (if (> read 2) read (%p-source-fd read))))))))

(defun %p-register (child pid pipes)
  ;; LispWorks collects even unregistered child exits. Use its own wait
  ;; cell also in non-MP delivered images. Transfer only parent read ends.
  #+lispworks
  (sys::record-child-info (setf (%child-info child) (list pid)))
  (setf (%child-pid child) pid
        (%child-out child) (second pipes)
        (%child-err child) (third pipes)
        *p-fds* (delete (second pipes) (delete (third pipes) *p-fds*)))
  child)

#-(and linux (or x86-64 x86_64))
(defun %p-launch (child arguments directory mode environment channels session)
  (when (< most-positive-fixnum #x100000000)
    (error 'unsupported-host-function :function-name 'start-child
           :implementation (lisp-implementation-type)))
  (%p-with-arena
    ;; Reserve aligned storage for the platform's opaque spawn objects.
    (let ((actions (%p-allocate 512)) (attrs (%p-allocate 512))
          (mask (%p-allocate 128)) (defaults (%p-allocate 128))
          (pid (%p-allocate 4)) (argv (%p-vector (mapcar #'%p-utf8 arguments)))
          (env (%p-environment mode environment)))
      (%p-checked (%p-actions actions) :actions)
      (unwind-protect
           (progn
             (%p-checked (%p-attributes attrs) :attributes)
             (unwind-protect
                  (let (pipes)
                    (when directory (%p-checked (%p-chdir actions (%p-utf8 directory)) :directory))
                    (%p-checked (%p-mask attrs mask) :signal-mask)
                    ;; Restore default INT, PIPE and TERM handling in the child.
                    (setf (%p-u32 defaults) (logior 2 #x1000 #x4000))
                    (%p-checked (%p-default attrs defaults) :signal-default)
                    (%p-checked (%p-flags attrs (logior 12 #-linux #x4000
                                                        (if session #+linux #x80 #-linux #x400 0)))
                                :session)
                    (setf pipes
                          (%p-redirections
                           channels
                           (lambda (number fd)
                             (cond ((null fd)
                                    (%p-checked (%p-add-open actions number (%p-utf8 "/dev/null")
                                                             (if (zerop number) 0 1) 0) :null-device))
                                   #-linux
                                   ((= fd number) (%p-checked (%p-inherit actions number) :inherit))
                                   (t (%p-checked (%p-add-dup actions fd number) :redirect))))))
                    #+linux (%p-checked (%p-closefrom actions 3) :close-from)
                    (%p-checked (%p-spawn pid (%p-u64 argv) actions attrs argv env) :spawn)
                    (%p-register child (%p-u32 pid) pipes))
               (%p-end-attributes attrs)))
        (%p-end-actions actions)))))

(defun monotonic-time ()
  "Return elapsed seconds from a host-specific origin, independent of wall time."
  (%p-with-arena
    (let ((p (%p-allocate 16)))
      (%p-checked (%p-clock #+linux 1 #-linux 6 p) :clock)
      (+ (%p-u64 p) (/ (%p-u64 (+ p 8)) 1000000000)))))

(defun %p-decode-status (raw)
  (let ((sig (logand #x7f raw)))
    (case sig
      (0 (values :exited (ldb (byte 8 8) raw)))
      (127 (values :running nil))
      (otherwise (values :signaled sig)))))

#+lispworks
(defun %p-collect-status (info)
  (unless (cdr info) (sys::waitpid-for-child-info info))
  (if (cdr info) (%p-decode-status (cdr info)) (values :running nil)))

#-lispworks
(defun %p-collect-status (pid)
  (%p-with-arena
    (let* ((word (%p-allocate 4))
           (got (%p-wait pid word 1))) ; WNOHANG
      (cond ((minusp got)
             (let ((errno (%p-errno)))
               (case errno
                 (4 (values :running nil))
                 (10 (values :unknown nil)) ; ECHILD
                 (otherwise (%child-error :wait errno)))))
            ((zerop got) (values :running nil))
            (t (%p-decode-status (%p-u32 word)))))))

(defun %p-send (pid signal)
  (when (minusp (%p-kill pid signal))
    (let ((errno (%p-errno)))
      (unless (= errno 3) (%child-error :terminate errno)))))

(defun %p-events (out err ms)
  ;; Exactly one reader, at most one bounded read per ready pipe. No Lisp
  ;; stream can have prefetched bytes or be waiting on the other descriptor.
  (%p-with-arena
    (let ((pair (%p-allocate 16)))
      (flet ((register (p fd)
               (setf (%p-u32 p) (or fd #xffffffff) (%p-u16 (+ p 4)) 1))
             (take (p fd)
               (when (and fd (plusp (%p-u16 (+ p 6))))
                 (let* ((address (%p-allocate 32768)) (n (%p-read fd address 32768)))
                   (cond ((plusp n) (%p-copy address n))
                         ((zerop n) :eof)
                         (t (let ((errno (%p-errno)))
                              (unless (member errno '(4 #+linux 11 #-linux 35))
                                (%child-error :read errno)))))))))
        (register pair out)
        (register (+ pair 8) err)
        (let ((n (%p-poll pair 2 ms)))
          (when (minusp n)
            (let ((errno (%p-errno)))
              (unless (= errno 4) (%child-error :poll errno))))
          (if (plusp n)
              (values (take pair out) (take (+ pair 8) err))
              (values nil nil)))))))
