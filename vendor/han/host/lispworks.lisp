(in-package :han.host)

;; LispWorks defaults new strings to BASE-CHAR on Unix.  Establish the
;; Unicode-capable application policy before the remaining systems are
;; compiled or loaded, so delivery cannot specialize their strings narrowly.
(eval-when (:compile-toplevel :load-toplevel :execute)
  (lw:set-default-character-element-type 'character))

(defun argv (&optional (keep-first nil))
  (let ((args sys:*line-arguments-list*))
    (if keep-first args (rest args))))

(defun getenv (name)
  (lw:environment-variable name))

(defun quit (&optional (code 0))
  (lw:quit :status (%finish-exit-output code)))

(defmacro prepare-runtime-io ()
  "Prepare Unicode character policy before configuring live process streams."
  ;; Expand into the delivered entry point. Level-5 delivery does not retain
  ;; the required startup semantics when this setup is hidden behind a call.
  '(progn
     (lw:set-default-character-element-type 'character)
     (hcl:set-console-external-format :utf-8)
     t))

(fli:define-foreign-function (%lispworks-posix-write "write")
    ((file-descriptor :int)
     (buffer (:pointer :void))
     (count :size-t))
  :result-type :ssize-t)

(fli:define-foreign-function (%lispworks-fopen "fopen")
    ((pathname (:pointer :void))
     (mode (:pointer :void)))
  :result-type (:pointer :void))

(fli:define-foreign-function (%lispworks-fileno "fileno")
    ((file (:pointer :void)))
  :result-type :int)

(fli:define-foreign-function (%lispworks-fclose "fclose")
    ((file (:pointer :void)))
  :result-type :int)

(defun %literal-file-pathname (path)
  ;; On Unix LispWorks removes a backslash escape when a CL pathname is
  ;; passed to the OS, and rejects empty intermediate directory components.
  (pathname
   (with-character-output-to-string (out)
     (loop for index below (length path)
           for char = (char path index)
           unless (and (char= char #\/) (plusp index)
                       (char= (char path (1- index)) #\/))
             do (when (find char "\\*:")
                  (write-char #\\ out))
                (write-char char out)))))

#+(or darwin macosx linux)
(progn
  (fli:define-foreign-function (%lispworks-readlink "readlink")
      ((path (:pointer :void)) (buffer (:pointer :void)) (size :size-t))
    :result-type :ssize-t)

  (fli:define-foreign-function (%lispworks-rename "rename")
      ((old (:pointer :void)) (new (:pointer :void))) :result-type :int)

  (defun %literal-file-stat (name)
    ;; GET-FILE-STAT follows links. Identify the final link, including a
    ;; dangling one, before asking LispWorks for its native stat structure.
    (fli:with-dynamic-foreign-objects ((buffer :char))
      (let* ((path (fli:convert-to-dynamic-foreign-string name :external-format :utf-8))
             (result (%lispworks-readlink path buffer 1)))
        (if (minusp result)
            (let ((errno (lw:errno-value)))
              (if (= errno 22) ; EINVAL: final entry is not a symbolic link
                  (multiple-value-bind (stat stat-errno) ;; This API takes a Lisp filespec, unlike readlink(2).
                      (sys:get-file-stat (%literal-file-pathname name))
                    (if stat (values (sys:file-stat-mode stat) (sys:file-stat-device stat)
                                     (sys:file-stat-inode stat))
                        (- stat-errno)))
                  (- errno)))
            #o120000)))) ; S_IFLNK

  (defun %literal-rename-errno (source target)
    (fli:with-dynamic-foreign-objects ()
      (let ((old (fli:convert-to-dynamic-foreign-string source :external-format :utf-8))
            (new (fli:convert-to-dynamic-foreign-string target :external-format :utf-8)))
        (if (zerop (%lispworks-rename old new)) 0 (lw:errno-value)))))

  (fli:define-foreign-function (%lispworks-open "open")
      ((path (:pointer :void)) (flags :int) (mode :int))
    :variadic-num-of-fixed 2
    :result-type :int)

  (fli:define-foreign-function (%lispworks-flock "flock")
      ((fd :int) (operation :int))
    :result-type :int)

  (fli:define-foreign-function (%lispworks-close "close") ((fd :int))
    :result-type :int)

  (defun %close-lock-file (fd)
    (%lispworks-close fd))

  (defun %open-lock-file (path flags)
    (fli:with-dynamic-foreign-objects ()
      (let* ((cstring (fli:convert-to-dynamic-foreign-string
                       path :external-format :utf-8))
             (fd (%lispworks-open cstring flags #o666)))
        (if (minusp fd)
            (values nil (lw:errno-value))
            fd))))

  (defun %try-exclusive-file-lock (fd)
    (unless (zerop (%lispworks-flock fd (logior 2 4))) ; LOCK_EX | LOCK_NB
      (lw:errno-value))))

(defclass %lispworks-utf8-output-stream
    (stream:fundamental-character-output-stream)
  ((file-descriptor
    :initarg :file-descriptor
    :reader %lispworks-output-file-descriptor)
   (line-column
    :initform 0
    :accessor %lispworks-output-line-column)))

(defun %lispworks-character-substring (string start end)
  (if (and (zerop start)
           (= end (length string)))
      string
      (let ((result (make-array (- end start) :element-type 'character)))
        (loop for source-index from start below end
              for target-index from 0
              do (setf (char result target-index)
                       (char string source-index)))
        result)))

(defun %lispworks-write-utf8-string (file-descriptor string)
  ;; OPEN treats /dev/stdout and /dev/stderr as console streams and can ignore
  ;; the requested external format when the descriptor is a pipe. Encode and
  ;; write bytes directly so redirected, piped, and terminal output agree.
  (fli:with-dynamic-foreign-objects ()
    (multiple-value-bind (pointer character-count byte-count)
        (fli:convert-to-dynamic-foreign-string
         string :external-format :utf-8 :null-terminated-p nil)
      (declare (ignore character-count))
      (let ((cursor (fli:copy-pointer pointer))
            (remaining byte-count))
        (loop while (> remaining 0)
              for written = (%lispworks-posix-write
                             file-descriptor cursor remaining)
              do (unless (> written 0)
                   (error "write(2) failed for file descriptor ~D."
                          file-descriptor))
                 (fli:incf-pointer cursor written)
                 (decf remaining written)))))
  string)

(defun append-utf8-line (path line)
  "Append LINE and one newline to PATH using C append mode and UTF-8 bytes."
  (let* ((file-path (%prepare-native-file path))
         (path-string (%native-open-name path))
         (text (%utf8-line-string line)))
    (fli:with-dynamic-foreign-objects ()
      (multiple-value-bind (path-pointer path-characters path-bytes)
          (fli:convert-to-dynamic-foreign-string
           path-string :external-format :utf-8)
        (declare (ignore path-characters path-bytes))
        (multiple-value-bind (mode-pointer mode-characters mode-bytes)
            (fli:convert-to-dynamic-foreign-string
             "ab" :external-format :utf-8)
          (declare (ignore mode-characters mode-bytes))
          (let ((file (%lispworks-fopen path-pointer mode-pointer)))
            (when (fli:null-pointer-p file)
              (error "fopen(3) failed for append path ~A." path-string))
            (unwind-protect
                 (let ((file-descriptor (%lispworks-fileno file)))
                   (when (< file-descriptor 0)
                     (error "fileno(3) failed for append path ~A."
                            path-string))
                   (%lispworks-write-utf8-string file-descriptor text))
              (%lispworks-fclose file))))))
    file-path))

(defmethod stream:stream-write-char
    ((stream %lispworks-utf8-output-stream) character)
  (%lispworks-write-utf8-string
   (%lispworks-output-file-descriptor stream)
   (make-string 1 :element-type 'character :initial-element character))
  (if (char= character #\Newline)
      (setf (%lispworks-output-line-column stream) 0)
      (incf (%lispworks-output-line-column stream)))
  character)

(defmethod stream:stream-write-string
    ((stream %lispworks-utf8-output-stream) string
     &optional (start 0) (end (length string)))
  (let ((text (%lispworks-character-substring string start end)))
    (%lispworks-write-utf8-string
     (%lispworks-output-file-descriptor stream) text)
    (loop for character across text
          do (if (char= character #\Newline)
                 (setf (%lispworks-output-line-column stream) 0)
                 (incf (%lispworks-output-line-column stream)))))
  string)

(defmethod stream:stream-line-column
    ((stream %lispworks-utf8-output-stream))
  (%lispworks-output-line-column stream))

(defmethod stream:stream-finish-output
    ((stream %lispworks-utf8-output-stream))
  (declare (ignore stream))
  nil)

(defmethod stream:stream-force-output
    ((stream %lispworks-utf8-output-stream))
  (declare (ignore stream))
  nil)

(defmethod stream:stream-clear-output
    ((stream %lispworks-utf8-output-stream))
  (declare (ignore stream))
  nil)

(defun %lispworks-runtime-output (file-descriptor)
  (make-instance '%lispworks-utf8-output-stream
                 :file-descriptor file-descriptor))

(defun configure-runtime-io ()
  "Configure portable command-line character I/O for this host."
  ;; Reassert the saved policy before constructing the live process streams.
  (lw:set-default-character-element-type 'character)
  (hcl:set-console-external-format :utf-8)
  (let ((standard-output (%lispworks-runtime-output 1))
        (error-output (%lispworks-runtime-output 2)))
    (setf *standard-output* standard-output
          *error-output* error-output
          *trace-output* error-output))
  t)

(fli:define-foreign-function (%lispworks-getpid "getpid") ()
  :result-type :int)

(defun current-process-id ()
  "Return the operating-system process ID of the current Lisp process."
  (%lispworks-getpid))

(fli:define-foreign-function (%lispworks-isatty "isatty")
    ((file-descriptor :int))
  :result-type :int)

(defmethod interactive-stream-p ((stream %lispworks-utf8-output-stream))
  ;; LispWorks' fundamental-stream default is NIL, even for a live console fd.
  (and (open-stream-p stream)
       (= (%lispworks-isatty (%lispworks-output-file-descriptor stream)) 1)))

(defun standard-input-terminal-p ()
  "Return true when the process standard input file descriptor is a terminal."
  (= (%lispworks-isatty 0) 1))

(defun standard-error-terminal-p ()
  "Query process stderr (fd 2), not *ERROR-OUTPUT*, without reading or writing."
  (= (%lispworks-isatty 2) 1))

#+(or darwin macosx linux)
(defun %lispworks-os-name (path)
  (let ((name (%native-open-name path)))
    (when (or (zerop (length name)) (find (code-char 0) name))
      (error "Invalid operating system path: ~S" name))
    name))

#+(or darwin macosx linux)
(defun %lispworks-absolute-name (name directory)
  (if (char= (char name 0) #\/)
      name
      (concatenate 'string directory "/" name)))

#+(or darwin macosx linux)
(defun %lispworks-open-directory (directory)
  (fli:with-dynamic-foreign-objects ()
    (let* ((name (fli:convert-to-dynamic-foreign-string directory :external-format :utf-8))
           (fd (%lispworks-open name
                                #+linux #o12200000 ; O_PATH | O_DIRECTORY | O_CLOEXEC
                                #-linux #x41100000 ; O_SEARCH | O_CLOEXEC
                                0)))
      (when (minusp fd)
        (error "Cannot open child working directory ~S (errno ~D)." directory (lw:errno-value)))
      fd)))

#+linux
(fli:define-foreign-function (%lispworks-access "access")
    ((name (:pointer :void)) (mode :int))
  :result-type :int)

#+linux
(defun %lispworks-launch-in-directory (directory launch)
  ;; LispWorks 8.1 can misencode the native chdir argument and then continue
  ;; in the parent directory. The child inherits the directory fd at fork.
  ;; Its ASCII procfs name needs a terminating NUL, and exec closes the fd.
  (let ((fd (%lispworks-open-directory directory)))
    (unwind-protect
         (let ((alias (format nil "/proc/self/fd/~D/" fd)))
           (fli:with-dynamic-foreign-objects ()
             (let ((name (fli:convert-to-dynamic-foreign-string alias :external-format :utf-8)))
               (unless (zerop (%lispworks-access name 1)) ; X_OK
                 (error "Cannot enter child working directory ~S via ~A (errno ~D)."
                        directory alias (lw:errno-value)))))
           (funcall launch (concatenate 'string alias (string (code-char 0)))))
      (%lispworks-close fd))))

#+(or darwin macosx)
(fli:define-foreign-function (%lispworks-thread-fchdir "pthread_fchdir_np")
    ((fd :int)) :result-type :int)

#+(or darwin macosx)
(defun %lispworks-launch-in-directory (directory launch)
  ;; Darwin's per-thread cwd is inherited by a fork. Preserve whether the
  ;; caller already had an override: clearing a missing override gives EBADF.
  ;; Reinstalling "." unconditionally would pin a thread which had previously
  ;; followed subsequent process-wide working directory changes.
  (let ((target (%lispworks-open-directory directory)))
    (unwind-protect
         (let ((saved (%lispworks-open-directory ".")))
           (unwind-protect
                (let ((had-override nil))
                  (unwind-protect
                       (progn
                         (setf had-override (zerop (%lispworks-thread-fchdir -1)))
                         (unless (or had-override (= (lw:errno-value) 9)) ; EBADF
                           (error "Cannot determine the thread working directory (errno ~D)."
                                  (lw:errno-value)))
                         (unless (zerop (%lispworks-thread-fchdir target))
                           (error "Cannot enter child working directory ~S (errno ~D)."
                                  directory (lw:errno-value)))
                         (funcall launch nil))
                    (let ((status (%lispworks-thread-fchdir (if had-override saved -1))))
                      (unless (or (zerop status) (and (not had-override) (= (lw:errno-value) 9)))
                        (error "Cannot restore the thread working directory (errno ~D)." (lw:errno-value))))))
             (%lispworks-close saved)))
      (%lispworks-close target))))

(defun %lispworks-sync-command-designator (command)
  (cond
    ((stringp command) command)
    ((and (consp command)
          (stringp (car command)))
     command)
    (t
     (error "COMMAND must be a string or a non-empty string list: ~S"
            command))))

(defun run-program-sync
    (command &key input (output :string) (error-output :string)
                  (ignore-error-status t))
  "Run external COMMAND synchronously and return stdout, stderr, and exit code."
  (let ((temp-files nil))
    (unwind-protect
         (multiple-value-bind (run-input input-temp-files)
             (%prepare-sync-input input temp-files)
           (setf temp-files input-temp-files)
           (multiple-value-bind (run-output output-capture output-temp-files)
               (%prepare-sync-output output temp-files "han-host-output")
             (setf temp-files output-temp-files)
             (multiple-value-bind (run-error error-capture error-temp-files)
                 (%prepare-sync-output error-output temp-files
                                       "han-host-error" *error-output*)
               (setf temp-files error-temp-files)
               (multiple-value-bind (exit-code signal-code)
                   (system:run-shell-command
                    (%lispworks-sync-command-designator command)
                    :wait t
                    :input run-input
                    :output run-output
                    :error-output run-error)
                 (let ((code (%signal-exit-code exit-code signal-code))
                       (stdout (%finalize-sync-output output-capture))
                       (stderr (%finalize-sync-output error-capture)))
                   (%check-sync-exit-code command code ignore-error-status)
                   (values stdout stderr code))))))
      (%cleanup-sync-temp-files temp-files))))

;; Start an external program and return a unified host process handle
(defun run-program (program
                    &key
                      (arguments '())
                      input
                      (directory nil dir-p)
                      (environment nil env-p))
  #-(or darwin macosx linux)
  (unless (file-exists-p program)
    (error "(Need file path) Program file does not exist: ~A" program))
  (let* (#+(or darwin macosx linux)
         (name (%lispworks-os-name program))
         (child-directory
           #+(or darwin macosx linux)
           (when directory
             (%lispworks-absolute-name (%lispworks-os-name directory)
                                       (namestring (working-directory-pathname))))
           #-(or darwin macosx linux) directory)
         (command
           #+(or darwin macosx linux)
           ;; A vector separates the resolved executable path from argv[0].
           (coerce (list* (%lispworks-absolute-name name (or child-directory "."))
                          name arguments)
                   'simple-vector)
           #-(or darwin macosx linux) (if arguments (cons program arguments) program))
         ;; On Darwin, resolve redirected input before changing the thread cwd.
         (run-input
           #+(or darwin macosx)
           (if (and directory (typep input '(or pathname string))) (truename input) input)
           #-(or darwin macosx) input))
    (flet ((launch (native-directory)
             (apply #'system:run-shell-command
                    command :wait nil :input run-input :output :stream
                    :error-output :stream :save-exit-status t
                    (append (when (or native-directory (and dir-p (null directory)))
                              (list :current-directory native-directory))
                            (when env-p (list :environment environment))))))
      (multiple-value-bind (out-stream err-stream pid)
          #+(or darwin macosx linux)
          (if child-directory
              (%lispworks-launch-in-directory child-directory #'launch)
              (launch nil))
          #-(or darwin macosx linux) (launch directory)
        (make-host-process
         :backend :lispworks
         :native-handle out-stream
         :pid pid
         :input-stream input
         :output-stream out-stream
         :error-stream err-stream)))))

;; Return the current status(:running/:exited/:unknown) of the process
(defun process-status (process)
  (if (null (process-exit-code process))
      :running
      :exited))

;; Return an integer exit code for exited process, or return NIL
(defun process-exit-code (process)
  (or (host-process-exit-code process)
      (let ((status-stream (host-process-native-handle process)))
        (when status-stream
          (multiple-value-bind (exit-code signal-code)
              (system:pipe-exit-status status-stream :wait nil)
            (let ((code (%signal-exit-code exit-code signal-code)))
              (when code
                (setf (host-process-exit-code process) code
                      (host-process-signal-code process) signal-code))
              code))))))

;; Block until the process ends and return the original process handle
(defun process-wait (process)
  (let ((status-stream (host-process-native-handle process)))
    (when status-stream
      (multiple-value-bind (exit-code signal-code)
          (system:pipe-exit-status status-stream :wait t)
        (setf (host-process-exit-code process)
              (%signal-exit-code exit-code signal-code)
              (host-process-signal-code process)
              signal-code))))
  process)

;; Turn off(not kill) local process-related flows/handles
(defun process-close (process)
  (%close-stream-safely (host-process-output-stream process))
  (%close-stream-safely (host-process-error-stream process))
  nil)
