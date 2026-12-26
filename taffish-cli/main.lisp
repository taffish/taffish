(in-package :taffish.cli)

;;;; ============================================================
;;;; main.lisp
;;;; ============================================================

(defun %clean-string (string &key (trim-fun #'string-trim))
  (funcall trim-fun '(#\Space #\Tab) string))

(defun %strip-trailing-slash (string)
  (if (and (stringp string)
           (> (length string) 1)
           (char= #\/ (char string (1- (length string)))))
      (subseq string 0 (1- (length string)))
      string))

(defun %get-loaddir (load-path)
  (if (and load-path (or (stringp load-path)
                         (pathnamep load-path)))
      (%strip-trailing-slash
       (han.host:native-namestring
        (han.path:absolute-pathname
         (han.path:parent-directory-pathname load-path))))
      (error "LOAD-FILE expect PATH or STRING, but got: [~S] ~S"
             (type-of load-path) load-path)))

(defun %parse-positive-integer (string)
  (when (and (stringp string)
             (not (string= "" (string-trim '(#\Space #\Tab #\Newline) string))))
    (let ((n (ignore-errors
              (parse-integer string :junk-allowed t))))
      (when (and n (> n 0))
        n))))

(defun %first-line (lines)
  (and (listp lines)
       (car lines)))

(defun %try-get-cpus-by-command (command)
  (multiple-value-bind (out err exit-code)
      (han.os:run-shell-command command :wait t :lines t)
    (declare (ignore err))
    (when (and (integerp exit-code)
               (= exit-code 0))
      (%parse-positive-integer (%first-line out)))))

(defun %get-cpus ()
  (or (%try-get-cpus-by-command "getconf _NPROCESSORS_ONLN")
      (%try-get-cpus-by-command "nproc")
      (%try-get-cpus-by-command "sysctl -n hw.ncpu")
      1))

(defun %get-available-backends ()
  (let ((out nil))
    (when (han.os:find-executable "apptainer")
      (push :apptainer out))
    (when (han.os:find-executable "podman")
      (push :podman out))
    (when (han.os:find-executable "docker")
      (push :docker out))
    (nreverse out)))

(defun %normalize-container-backend (backend)
  (cond
    ((null backend) nil)
    ((member backend '(:apptainer :podman :docker) :test #'eql)
     backend)
    ((stringp backend)
     (let ((clean-backend
             (string-trim '(#\Space #\Tab #\Newline #\Return) backend)))
       (cond
         ((string= clean-backend "") nil)
         ((string-equal clean-backend "apptainer") :apptainer)
         ((string-equal clean-backend "podman") :podman)
         ((string-equal clean-backend "docker") :docker)
         (t
          (error "TAFFISH_CONTAINER_BACKEND must be apptainer, podman or docker, but got: ~S"
                 backend)))))
    (t
     (error "TAFFISH_CONTAINER_BACKEND must be a string or keyword, but got: ~S"
            (type-of backend)))))

(defun %container-env-args (name)
  (let ((value (han.host:getenv name)))
    (when (and (stringp value)
               (not (string= "" (string-trim '(#\Space #\Tab #\Newline #\Return)
                                             value))))
      value)))

(defun %make-container-config (&optional container-backend)
  (let ((config (list (cons :available-backends (%get-available-backends))))
        (force-backend (%normalize-container-backend container-backend)))
    (when force-backend
      (push (cons :force-backend force-backend) config))
    (let ((docker-run-args (%container-env-args "TAFFISH_DOCKER_RUN_ARGS"))
          (podman-run-args (%container-env-args "TAFFISH_PODMAN_RUN_ARGS"))
          (apptainer-run-args (%container-env-args "TAFFISH_APPTAINER_RUN_ARGS")))
      (when docker-run-args
        (push (cons :docker-env-run-args docker-run-args) config))
      (when podman-run-args
        (push (cons :podman-env-run-args podman-run-args) config))
      (when apptainer-run-args
        (push (cons :apptainer-env-exec-args apptainer-run-args) config)))
    (nreverse config)))

(defun %fallback-homedir (user)
  (cond
    ((or (null user) (string= user ""))
     nil)
    ((string= user "root")
     "/root")
    (t
     (format nil "/home/~A" user))))

(defun %make-core-context (cmd input-source argv)
  (let* ((user (han.os:current-user))
         ;; Standard Flow launchers compile a file, never the caller's stdin.
         (flow-backend (and (eq :file (car input-source))
                            (%normalize-container-backend
                             (han.host:getenv "TAFFISH_INTERNAL_FLOW_BACKEND"))))
         (home (or (let ((name (han.os:home-directory)))
                     (and name (han.host:native-namestring (pathname name))))
                   (han.host:getenv "HOME")
                   (%fallback-homedir user))))
    (list* (cons :user    user)
           (cons :homedir (and home (%strip-trailing-slash home)))
           (cons :workdir (%strip-trailing-slash
                           (han.host:native-namestring
                            (han.host:working-directory-pathname))))
           (cons :loaddir (case (car input-source)
                            (:file  (%get-loaddir (cdr input-source)))
                            (:stdin nil)))
           (cons :argv argv)
           (cons :cmd  cmd)
           (cons :cpus (%get-cpus))
           (cons :container
                 (%make-container-config
                  (or flow-backend (han.host:getenv "TAFFISH_CONTAINER_BACKEND"))))
           (when flow-backend
             (list (cons :flow-backend flow-backend))))))

;; -> (values <input-source: (:stdin)/(:file . <file>)>
;;            <core-args>
;;            <core-context>)
(defun %parse-raw-args (raw-argv)
  (if raw-argv
      (let ((cmd (car raw-argv))
            (first (car (cdr raw-argv)))
            (file nil))
        (cond
          ;; taffish
          ((null first)
           (let ((input-source '(:stdin)))
             (values input-source nil
                     (%make-core-context cmd input-source nil))))
          ;; taffish -h/--help ...
          ((let ((clean-first (%clean-string first)))
             (or (string= clean-first "-h")
                 (string= clean-first "--help")))
           (values :help nil nil))
          ;; taffish -v/--version ...
          ((let ((clean-first (%clean-string first)))
             (or (string= clean-first "-v")
                 (string= clean-first "--version")))
           (values :version nil nil))
          ;; taffish -- ...
          ((string= (%clean-string first) "--")
           (let ((input-source '(:stdin))
                 (core-args (cddr raw-argv)))
             (values input-source core-args
                     (%make-core-context cmd input-source core-args))))
          ((setf file (ignore-errors (taf.core::%probe-taf-source-file first)))
           (let* ((load-path (han.path:->namestring file))
                  (input-source (cons :file load-path))
                  (core-args (cddr raw-argv)))
             (values input-source core-args
                     (%make-core-context cmd input-source core-args))))
          (t
           (let ((input-source '(:stdin))
                 (core-args (cdr raw-argv)))
             (values input-source core-args
                     (%make-core-context cmd input-source core-args))))))
      (error "~A" (%taffish-command-missing-message))))

;;;; -----------------------------------------------------------
;;;; main
;;;; -----------------------------------------------------------

(defun %print-caret-line (column source)
  (when (and (integerp column) (<= 1 column (1+ (length source))))
    (write-string "    " *error-output*)
    (loop for i below (1- column)
          do (write-char (if (char= #\Tab (char source i)) #\Tab #\Space)
                         *error-output*))
    (write-line "^" *error-output*)))

(defun %print-taffish-error (condition &optional (prefix "[TAFFISH-ERROR]"))
  (let ((line (taffish.core:taffish-error-line condition))
        (column (taffish.core:taffish-error-column condition))
        (source-string (taffish.core:taffish-error-source-string condition))
        (hint (taffish.core::taffish-error-hint condition))
        (message (taffish.core:taffish-error-message condition)))
    (format *error-output* "~A ~A~%" prefix message)
    (when line
      (format *error-output* "  --> line ~A" line)
      (when column
        (format *error-output* ", column ~A" column))
      (format *error-output* "~%"))
    (when source-string
      (format *error-output* "    ~A~%" source-string)
      (%print-caret-line column source-string))
    (when hint
      (format *error-output* "  ~A ~A~%"
              (taffish.i18n:message "taffish.cli.hint")
              (apply #'taffish.i18n:message-with
                     (concatenate 'string "taffish.cli.hint." (first hint))
                     (rest hint))))))

(defun %print-general-error (condition)
  (format *error-output* "[TAFFISH-ERROR] ~A~%" condition))

(defun %main (raw-argv)
  (handler-case
      (progn
        ;; Require both signals so an ordinary compiler invocation can still
        ;; pass the same token as a positional argument to a TAF program.
        (let ((history-file (and (equal (rest raw-argv) '("--taffish-wrapper-history"))
                                 (han.host:getenv "TAFFISH_INTERNAL_HISTORY_FILE"))))
          (if (and history-file (plusp (length history-file)))
              (taf.core:system-record-wrapper-history history-file *standard-input*)
              (multiple-value-bind (input-source core-args core-context)
                  (%parse-raw-args raw-argv)
                (case input-source
                  (:help (run-taffish-help))
                  (:version (run-taffish-version))
                  (t (run-taffish-cli input-source core-args core-context))))))
        (han.host:quit 0))
    (taffish.core:taffish-error (c)
      (%print-taffish-error c)
      (han.host:quit 1))
    (error (c)
      (%print-general-error c)
      (han.host:quit 1))))

(defun main (&optional (raw-argv (han.host:argv t)))
  (han.host:with-cli-error-boundary ("[TAFFISH-ERROR]")
    (han.host:prepare-runtime-io)
    (han.host:configure-runtime-io)
    (taffish.i18n:call-with-resolved-language
     (lambda () (%main raw-argv)))))
