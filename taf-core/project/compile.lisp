(in-package :taf.core)

;;;; ============================================================
;;;; project / compile.lisp
;;;; ============================================================

(defun %strip-trailing-slash (string)
  (if (and (stringp string)
           (> (length string) 1)
           (char= #\/ (char string (1- (length string)))))
      (subseq string 0 (1- (length string)))
      string))

(defun %fallback-homedir (user)
  (cond
    ((or (null user) (string= user ""))
     nil)
    ((string= user "root")
     "/root")
    (t
     (format nil "/home/~A" user))))

(defun %parse-positive-integer-or-nil (string)
  (when (and (stringp string)
             (not (string= "" (string-trim '(#\Space #\Tab #\Newline)
                                           string))))
    (let ((n (ignore-errors
              (parse-integer string :junk-allowed t))))
      (when (and n (> n 0))
        n))))

(defun %probe-command-output (argv limit timeout &key environment allow-stderr)
  ;; Private fixed CPU and path probes only. The synchronous adapter can
  ;; stage even empty stdin on disk. Never accept a partial response.
  (handler-case
      (let ((r (han.process:run-program-supervised
                argv :environment-mode (if environment :replace :inherit)
                :environment environment :input :null :output :pipe :error-output :pipe
                :max-stdout-bytes limit :max-stderr-bytes 4096 :timeout timeout)))
        (when (and (eq :completed (han.process:result-reason r))
                   (eq :exited (han.process:result-state r))
                   (eql 0 (han.process:result-code r))
                   (han.process:result-reaped-p r)
                   (eq :complete (han.process:result-stdout-status r))
                   (eq :complete (han.process:result-stderr-status r))
                   (or allow-stderr (zerop (length (han.process:result-stderr r))))
                   (not (han.process:result-cleanup-error r))
                   (not (han.process:result-close-error r)))
          (decode-utf8-octets (han.process:result-stdout r))))
    (han.host:child-process-error () nil)
    (han.process:supervision-error (e)
      ;; A failed wait transfer may leave the caller as the sole owner.
      (let* ((failure (han.process:result-close-error (han.process:supervision-error-result e)))
             (token (and (typep failure 'han.host:child-process-error)
                         (han.host:child-error-token failure))))
        (when token (han.host:close-child token :defer-on-error t)))
      nil)
    (%interface-problem () nil)))

(defun %try-get-cpus-by-command (command)
  ;; Keep the same shell and PATH lookup as the standalone compiler.
  ;; Only the three literal commands below are passed to the shell.
  (let ((out (%probe-command-output (han.host:shell-command-argv command)
                                    256 5 :allow-stderr t)))
    (when out
      (%parse-positive-integer-or-nil (subseq out 0 (position #\Newline out))))))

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
          (%project-error "compile-backend"
                          :value (%project-repr backend))))))
    (t
     (%project-error "compile-backend-type"
                     :value (%project-repr (type-of backend))))))

(defun %resolve-container-backend (explicit-backend)
  (%normalize-container-backend
   (or explicit-backend
       (han.host:getenv "TAFFISH_CONTAINER_BACKEND"))))

(defun %container-env-args (name)
  (let ((value (han.host:getenv name)))
    (when (and (stringp value)
               (not (string= "" (string-trim '(#\Space #\Tab #\Newline #\Return)
                                             value))))
      value)))

(defun %parse-project-compile-options (options)
  (unless (evenp (length options))
    (%project-error "compile-options" :value (%project-repr options)))
  (loop for key in options by #'cddr do
    (unless (member key '(:container-backend) :test #'eql)
      (%project-error "compile-option" :value (%project-repr key))))
  (list :container-backend (getf options :container-backend)))

(defun %absolute-directory-namestring (path)
  (%strip-trailing-slash
   (han.host:native-namestring
    (han.path:directory-pathname
     (han.path:absolute-pathname path)))))

(defun %load-directory-namestring (file)
  (%strip-trailing-slash
   (han.host:native-namestring
    (han.path:parent-directory-pathname
     (han.path:absolute-pathname file)))))

(defun %probe-taf-source-file (path)
  ;; Keep existing Lisp namestrings readable. A wrapper's literal Unix
  ;; path can also contain brackets that a Lisp reader treats as a glob.
  ;; Han 0.5.1 has a native parser only in its host adapter.
  (if (and (stringp path) (find #\[ path))
      (or (ignore-errors (han.path:file-exists-p path))
          (han.path:file-exists-p (han.host::%literal-file-pathname path)))
      (han.path:file-exists-p path)))

(defun %make-project-core-context
    (command-name main-file args workdir &key container-backend run-p)
  (let* ((user (han.os:current-user))
         (home (or (let ((name (han.os:home-directory)))
                     (and name (han.host:native-namestring (pathname name))))
                   (han.host:getenv "HOME")
                   (%fallback-homedir user)))
         (force-backend (%resolve-container-backend container-backend))
         (container-config
           (list (cons :available-backends (%get-available-backends)))))
    (when force-backend
      (push (cons :force-backend force-backend) container-config))
    (let ((docker-run-args (%container-env-args "TAFFISH_DOCKER_RUN_ARGS"))
          (podman-run-args (%container-env-args "TAFFISH_PODMAN_RUN_ARGS"))
          (apptainer-run-args (%container-env-args "TAFFISH_APPTAINER_RUN_ARGS")))
      (when docker-run-args
        (push (cons :docker-env-run-args docker-run-args) container-config))
      (when podman-run-args
        (push (cons :podman-env-run-args podman-run-args) container-config))
      (when apptainer-run-args
        (push (cons :apptainer-env-exec-args apptainer-run-args) container-config)))
    (list* (cons :user user)
           (cons :homedir (and home (%strip-trailing-slash home)))
           (cons :workdir (%absolute-directory-namestring workdir))
           (cons :loaddir (%load-directory-namestring main-file))
           (cons :argv args)
           (cons :cmd command-name)
           (cons :cpus (%get-cpus))
           (cons :container (nreverse container-config))
           ;; Do not freeze an ambient default into child compilations.
           (when (and run-p container-backend force-backend)
             (list (cons :flow-backend force-backend))))))

(defun %compile-project (args start-dir container-backend &key run-p)
  (let* ((project (%read-checked-project start-dir))
         (main-file (getf project :main-file))
         (command-name (getf project :command-name))
         (taf-code (han.os:load-string main-file))
         (context (%make-project-core-context
                   command-name main-file args start-dir
                   :container-backend container-backend :run-p run-p)))
    (taffish.core:taffish-to-shell taf-code args context)))

(defun project-compile (&optional (args nil)
                          (start-dir (han.os:current-directory))
                        &rest options)
  (unless (listp args)
    (%project-error "compile-args"
                    :value (%project-repr (type-of args))))
  (%compile-project args start-dir
                    (getf (%parse-project-compile-options options) :container-backend)))
