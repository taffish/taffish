(in-package :taf.core)

;; The isolation adapter supplies the container, never a host daemon socket.
;; Reuse the language's resolved lines for one simple container body. Do not
;; parse/rewrite generated shell, change the global emitter table, or drop flags.
(defun %isolated-tool-wrapper (container base-command)
  ;; The regular wrapper delegates once via EMIT-BLOCK. Limit that dynamic
  ;; lookup to our one container emitter. A user value cannot select a command.
  (taffish.core:make-taf-emitter
   :name "isolated-app"
   :match-function #'taffish.emitter.builtins.taf-app:match-taf-app-tag
   :emit-function
   (lambda (info lines result)
     (let ((argv (taffish.core:taf-context-argv (taffish.core:taf-result-context result)))
           (taffish.core:*taf-emitters* (list container)))
       (unless (and (vectorp base-command) (> (length base-command) 1)
                    (equal (first argv) (aref base-command 1))
                    (plusp (length (first argv)))
                    (not (char= #\- (char (first argv) 0))))
         (error "The wrapper requires a fixed command from the installed interface."))
       (taffish.emitter.builtins.taf-app:emit-taf-app info lines result)))))

(defun %isolated-body (program bound &optional base-command)
  (let ((image nil) (backend nil))
    (flet ((body (info lines result)
             (declare (ignore result))
             (let ((kinds (getf info :backend-kinds)))
               (unless (and (= (length (taffish.core:taf-program-body program)) 1)
                            (= (length kinds) 1)
                            (member (first kinds) '(:container :docker :podman))
                            (not (getf info :heredoc-quoted-p))
                            (not (getf info :run-args))
                            (not (getf info :backend-run-args))
                            (not (find #\$ (getf info :tag))))
                 (error "This container layout requires a different runtime."))
               (setf image (getf info :image)
                     backend (string-downcase (first kinds))))
             (mapcar (lambda (line) (getf line :line)) lines)))
      (let* ((emitter (taffish.core:make-taf-emitter
                       :name "isolated-container"
                       :match-function #'taffish.emitter.builtins.container:match-container-tag
                       :emit-function #'body))
             (ordinary (remove-if-not
                        (lambda (item)
                          (member (taffish.core:taf-emitter-name item)
                                  '("shell" "taffish") :test #'string-equal))
                        taffish.core:*taf-emitters*))
             (emitters (cons emitter ordinary))
             (script (taffish.core:compile-taf
                      bound (if base-command
                                (cons (%isolated-tool-wrapper emitter base-command) emitters)
                                emitters))))
        (values script image backend)))))

(defun %invocation-workspace-file (path)
  (let* ((root (han.path:directory-pathname (truename (han.os:current-directory))))
         (base (han.path:->namestring root))
         (file (%catalog-native-name path)))
    (unless (and (%catalog-safe-file file)
                 (eql 0 (search base (han.path:->namestring (truename file)))))
      (error "Select a regular file in the MCP working directory."))
    file))

(defun compile-isolated-invocation (kind path args &key command base-command (cpus 1))
  "Compile a checked source for a fresh /work. The caller, never the model,
supplies a frozen App path from INSTALLED-INTERFACE-VIEW. CPUS reflects the
effective isolated runtime budget, independent of host CPU detection."
  (check-type cpus (integer 1 *))
  (let* ((project (when (eq kind :project)
                    (%invocation-workspace-file (han.path:join-path path "taffish.toml"))
                    (%read-checked-project path)))
         (file (ecase kind
                 (:project (%invocation-workspace-file (getf project :main-file)))
                 (:file (%invocation-workspace-file path))
                 (:app (unless (%catalog-safe-file path) (error "Missing frozen source.")) path)))
         (source (%interface-decode-utf8 (%catalog-read-bytes file 1048576)))
         (program (taffish.core:parse-taf source))
         (context (list (cons :user "nobody") (cons :homedir "/tmp")
                        (cons :workdir "/work") (cons :loaddir "/work")
                        (cons :cmd (or command (getf project :command-name) "taffish"))
                        (cons :cpus cpus) (cons :argv args)))
         (bound (taffish.core:bind-taf program args context)))
    (when (search "[[taf:" source :test #'char-equal)
      (error "Nested App calls require a verified dependency runtime. Use compile preview."))
    (multiple-value-bind (script image backend)
        (%isolated-body program bound (when (eq kind :app) base-command))
      (list :program script :image (or image :null) :backend (or backend :null)
            :file file :source-sha256 (%project-sha256-string source)
            :manifest-sha256 (if project (%project-sha256-file (getf project :toml-file)) :null)
            :program-sha256 (%project-sha256-string script)))))
