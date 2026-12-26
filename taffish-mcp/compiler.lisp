(in-package :taffish.mcp)

;;;; ============================================================
;;;; taffish-mcp / compiler.lisp
;;;; ============================================================

(defparameter *mcp-max-taf-source-bytes* 1048576)

(defun %utf8-byte-length (text &optional limit)
  "Return the full byte count and, if truncated, the first excluded character index."
  ;; Measure decoded text, not its JSON spelling. Do not allocate an encoded copy.
  (let ((bytes 0) (cut nil))
    (loop for ch across text for index from 0
          for code = (or (han.host:char-unicode-scalar ch) (error "Invalid character."))
          do (incf bytes (cond ((< code #x80) 1) ((< code #x800) 2)
                               ((< code #x10000) 3) (t 4)))
             (when (and limit (null cut) (> bytes limit))
               (setf cut index)))
    (values bytes cut)))

(defun %capped-utf8-text (text limit)
  (check-type limit (integer 0 *))
  (multiple-value-bind (bytes cut) (%utf8-byte-length text limit)
    (values (if cut (subseq text 0 cut) text) bytes (not (null cut)))))

(defun %ensure-taf-source-size (source)
  (let ((bytes (%utf8-byte-length source)))
    (when (> bytes *mcp-max-taf-source-bytes*)
      (error "TAF source is too large for MCP compiler tools: ~A bytes, max ~A bytes."
             bytes *mcp-max-taf-source-bytes*)))
  source)

(defun %required-json-string (arguments key)
  (multiple-value-bind (value present-p)
      (%json-get arguments key)
    (unless present-p
      (error "~A is required." key))
    (cond
      ((stringp value) value)
      ((or (null value) (eq value :null))
       (error "~A must be a string." key))
      (t
       (princ-to-string value)))))

(defun %compiler-string-prefix-p (prefix string)
  (and (stringp prefix)
       (stringp string)
       (<= (length prefix) (length string))
       (loop for i from 0 below (length prefix)
             always (char-equal (char prefix i) (char string i)))))

(defun %string-suffix-p (suffix string)
  (and (stringp suffix)
       (stringp string)
       (<= (length suffix) (length string))
       (let ((offset (- (length string) (length suffix))))
         (loop for i from 0 below (length suffix)
               always (char-equal (char suffix i)
                                  (char string (+ offset i)))))))

(defun %substring-present-p (needle string)
  (and (stringp needle)
       (stringp string)
       (not (null (search needle string :test #'char-equal)))))

(defun %normalize-compiler-backend (backend)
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
          (error "containerBackend or TAFFISH_CONTAINER_BACKEND must be apptainer, podman, or docker, got: ~S"
                 backend)))))
    (t
     (error "containerBackend or TAFFISH_CONTAINER_BACKEND must be apptainer, podman, or docker, got: ~S"
            backend))))

(defun %resolve-compiler-backend (explicit-backend)
  (%normalize-compiler-backend
   (or explicit-backend
       (han.host:getenv "TAFFISH_CONTAINER_BACKEND"))))

(defun %container-env-args (name)
  (let ((value (han.host:getenv name)))
    (when (and (stringp value)
               (not (string= "" (string-trim '(#\Space #\Tab #\Newline #\Return)
                                             value))))
      value)))

(defun %add-container-env-run-args (container-config)
  (let ((docker-run-args (%container-env-args "TAFFISH_DOCKER_RUN_ARGS"))
        (podman-run-args (%container-env-args "TAFFISH_PODMAN_RUN_ARGS"))
        (apptainer-run-args (%container-env-args "TAFFISH_APPTAINER_RUN_ARGS")))
    (when docker-run-args
      (push (cons :docker-env-run-args docker-run-args) container-config))
    (when podman-run-args
      (push (cons :podman-env-run-args podman-run-args) container-config))
    (when apptainer-run-args
      (push (cons :apptainer-env-exec-args apptainer-run-args) container-config))
    container-config))

(defun %mcp-available-backends ()
  (let ((out nil))
    (when (han.os:find-executable "apptainer")
      (push :apptainer out))
    (when (han.os:find-executable "podman")
      (push :podman out))
    (when (han.os:find-executable "docker")
      (push :docker out))
    (nreverse out)))

(defun %fallback-homedir (user)
  (cond
    ((or (null user) (string= user "")) nil)
    ((string= user "root") "/root")
    (t (format nil "/home/~A" user))))

(defun %strip-trailing-slash (string)
  (if (and (stringp string)
           (> (length string) 1)
           (char= #\/ (char string (1- (length string)))))
      (subseq string 0 (1- (length string)))
      string))

(defun %compiler-load-dir (source-path)
  (if source-path
      (%strip-trailing-slash
       (han.path:->namestring
        (han.path:parent-directory-pathname
         (han.path:absolute-pathname source-path))))
      (%strip-trailing-slash
       (han.path:->namestring
        (han.path:directory-pathname
         (han.path:absolute-pathname (han.os:current-directory)))))))

(defun %compiler-work-dir ()
  (%strip-trailing-slash
   (han.path:->namestring
    (han.path:directory-pathname
     (han.path:absolute-pathname (han.os:current-directory))))))

(defun %compiler-context (arguments args &optional source-path (command-name "taffish"))
  (let* ((user (han.os:current-user))
         (home (or (let ((name (han.os:home-directory)))
                     (and name (han.host:native-namestring (pathname name))))
                   (han.host:getenv "HOME")
                   (%fallback-homedir user)))
         (backend (%resolve-compiler-backend
                   (%json-string arguments "containerBackend")))
         (container-config
           (list (cons :available-backends (%mcp-available-backends)))))
    (when backend
      (push (cons :force-backend backend) container-config))
    (setf container-config (%add-container-env-run-args container-config))
    (list (cons :user user)
          (cons :homedir (and home (%strip-trailing-slash home)))
          (cons :workdir (%compiler-work-dir))
          (cons :loaddir (%compiler-load-dir source-path))
          (cons :cpus (taf.core::%get-cpus))
          (cons :argv args)
          (cons :cmd command-name)
          (cons :container (nreverse container-config)))))

;; Use the native repair key, not a substring of a user-controlled message.
;; Render the shared syntax hints in built-in English, regardless of CLI locale.
(defun %compiler-hint (condition)
  (when (typep condition 'taffish.core:taffish-error)
    (let* ((hint (taffish.core::taffish-error-hint condition))
           (key (first hint))
           (line (taffish.core:taffish-error-source-string condition)))
      (cond
        ((equal key "position")
         "Pass sample values in args, one string per position, without a command name. Keep the positional placeholders in the source.")
        ((member key '("option" "block") :test #'equal)
         (format nil "In args, pass ~A followed by ~A."
                 (getf (rest hint) :entry)
                 (if (equal key "block") "the block tokens as separate strings" "its value as a separate string")))
        ((equal key "arg-close")
         "Close the substitution with :: on the same line, for example ::$1:: or ::name::.")
        ((and (equal key "empty-tag") (stringp line) (search "</" line))
         "Remove the closing tag. A TAF block ends at the next block or end of source.")
        ((equal key "tag")
         "Use RUN then <shell> or <taffish> on its own line before the command. See topic=flow, section=Quick start.")
        ((member key '("call-close" "call" "spec" "entry" "empty-tag" "duplicate-run"
                       "duplicate-args" "args-first" "args-head") :test #'equal)
         (taffish.i18n:with-language ("en")
           (taffish.i18n:message (concatenate 'string "taffish.cli.hint." key))))))))

(defun %compiler-condition-plist (condition &optional kind)
  ;; Only the existing validation and main-file views include source excerpts.
  (let* ((native (typep condition 'taffish.core:taffish-error))
         (line (and native (taffish.core:taffish-error-line condition)))
         (column (and native (taffish.core:taffish-error-column condition)))
         (hint (%compiler-hint condition)))
    (append (when kind (list :kind kind))
            (list :message (%mcp-error-message condition))
            (when hint (list :hint hint))
            (if (and native (not kind))
                (list :line line :column column
                      :source-string (taffish.core:taffish-error-source-string condition))
                (append (when line (list :line line)) (when column (list :column column)))))))

(defun %compiler-error-text (problem)
  ;; Keep long diagnostics in structuredContent. Put the location first for
  ;; clients that can see only the beginning of the text.
  (flet ((short (s) (if (> (length s) 320) (concatenate 'string (subseq s 0 320) "...") s)))
    (format nil "~@[line ~D~]~@[, column ~D~]~:[~;: ~]~A~@[ ~A~]"
            (getf problem :line) (getf problem :column) (getf problem :line)
            (short (getf problem :message)) (short (getf problem :hint)))))

(defun %compiler-business-error (condition)
  (let ((problem (%compiler-condition-plist
                  condition (%mcp-error-kind (%mcp-error-message condition) "business-error"))))
    (%tool-error (%compiler-error-text problem) (list :ok nil :error problem))))

(defun %compiler-failure (condition &rest details)
  (let ((problem (%compiler-condition-plist condition)))
    (%tool-success
     (format nil "TAF compilation failed. No shell generated. ~A" (%compiler-error-text problem))
     (list* :ok nil :error problem details))))

(defun %line-kind-keyword (kind)
  (cond
    ((eq kind :empty) :empty)
    ((eq kind :comment) :comment)
    ((eq kind :tag) :tag)
    (t :code)))

(defun %line-kind-counts (lines)
  (let ((empty 0)
        (comment 0)
        (tag 0)
        (code 0))
    (dolist (line lines)
      (case (%line-kind-keyword (taffish.core:taf-line-kind line))
        (:empty (incf empty))
        (:comment (incf comment))
        (:tag (incf tag))
        (t (incf code))))
    (list :total (length lines)
          :empty empty
          :comment comment
          :tag tag
          :code code)))

(defun %line-token-text (line)
  (with-output-to-string (out)
    (dolist (token (taffish.core:taf-line-tokens line))
      (write-string (taffish.core:taf-token-value token) out))))

(defun %arg-spec-summary (arg-spec)
  (list :name (han.args:arg-spec-name arg-spec)
        :long-entry (han.args:arg-spec-long-entry arg-spec)
        :short-entry (han.args:arg-spec-short-entry arg-spec)
        :slot-entry (han.args:arg-spec-slot-entry arg-spec)
        :arity (han.args:arg-spec-arity arg-spec)
        :required (han.args:arg-spec-required arg-spec)
        :visibility (han.args:arg-spec-visibility arg-spec)
        :default (han.args:arg-spec-default arg-spec)))

(defun %program-args-summary (program)
  (let ((items nil))
    (maphash (lambda (name arg-spec)
               (declare (ignore name))
               (push (%arg-spec-summary arg-spec) items))
             (han.args:args-spec-args-table
              (taffish.core:taf-program-args-spec program)))
    ;; Positional names are integers. Keep their JSON type in the summary.
    (sort items #'string<
          :key (lambda (item) (princ-to-string (getf item :name))))))

(defun %block-backend-kinds (head line)
  ;; Only the literal prefix can declare a backend. An image or run argument
  ;; may be dynamic, so do not parse unbound arguments as literal tag text.
  (let* ((first (first (taffish.core:taf-line-tokens head)))
         (prefix (and first (eq (taffish.core:taf-token-kind first) :text)
                      (taffish.core:taf-token-value first)))
         (app (and prefix (taffish.emitter.builtins.taf-app:match-taf-app-tag prefix line)))
         (tag (and prefix (taffish.emitter.builtins.container::%parse-tag-heredoc-switch
                           (or (getf app :next-tag) prefix))))
         (colon (position #\: tag)))
    (when colon
      (taffish.emitter.builtins.container::%parse-container-head (subseq tag 0 colon)))))

(defun %block-summary (block)
  (let* ((head (car block))
         (line (taffish.core:taf-line-line-number head))
         (kinds (%block-backend-kinds head line)))
    ;; A source summary describes candidates, independent of the current host.
    (list :tag (%line-token-text head)
          :line line
          :backend (and kinds (null (rest kinds)) (not (eq (first kinds) :container))
                        (string-downcase (first kinds)))
          :backend-kinds (mapcar #'string-downcase kinds)
          :line-count (length block))))

(defun %program-blocks-summary (program)
  (mapcar #'%block-summary
          (taffish.core:taf-program-body program)))

(defun %container-blocks-summary (blocks)
  (remove-if-not (lambda (block) (getf block :backend-kinds))
                 blocks))

(defun %taf-app-blocks-summary (blocks)
  (remove-if-not (lambda (block)
                   (%compiler-string-prefix-p "taf-app:" (getf block :tag)))
                 blocks))

(defun %taf-call-lines (program steps)
  ;; Preserve one summary per original code line, even for a pipeline.
  (let ((numbers (make-hash-table)))
    (loop for step across steps do (setf (gethash (getf step :line) numbers) t))
    (loop for line in (taffish.core:taf-program-lines program)
          for n = (taffish.core:taf-line-line-number line)
          when (gethash n numbers)
            collect (list :line n :text (taffish.core:taf-line-raw-string line)))))

(defun %flow-selection (steps args)
  (let ((id (gethash "step" args)) (scope (gethash "scope" args "user"))
        (entry (gethash "entry" args)) (scenario (gethash "scenario" args)))
    (unless (and (typep id '(integer 1 *)) (<= id (length steps))
                 (member scope '("user" "system") :test #'equal)
                 (or (not entry) (stringp entry)) (or (not scenario) (stringp scenario)))
      (error "Select a valid step number and local scope from the source summary."))
    (taf.core:flow-step-help (aref steps (1- id))
                             :scope (if (equal scope "user") :user :system)
                             :user-home (%home-override args "userHome")
                             :system-home (%home-override args "systemHome")
                             :entry entry :scenario scenario)))

(defun %taffish-source-summary (source program &optional args)
  (let* ((lines (taffish.core:taf-program-lines program))
         (blocks (%program-blocks-summary program))
         (containers (%container-blocks-summary blocks))
         (taf-app-tags (%taf-app-blocks-summary blocks))
         (flow (taffish.core:analyze-taf-flow program))
         (steps (getf flow :steps))
         (taf-calls (%taf-call-lines program steps)))
    (when (plusp (length steps))
      (setf (getf flow :notice)
            "Static source only. No runtime transfer observed. A later stdin file redirect overrides a pipe into that step."))
    (when (and args (some (lambda (k) (nth-value 1 (gethash k args)))
                          '("step" "entry" "scenario")))
      (setf (getf flow :child) (%flow-selection steps args)))
    (list :ok t
          :bytes (%utf8-byte-length source)
          :line-kinds (%line-kind-counts lines)
          :args (%program-args-summary program)
          :blocks blocks
          :containers containers
          :taf-app-tags taf-app-tags
          :flow flow
          :taf-calls taf-calls
          :uses-taf-app (or taf-app-tags taf-calls))))

(defun %source-summary-result (summary)
  (let ((flow (getf summary :flow)))
    (%tool-success
     (format nil "TAF source contains ~D declared argument(s) and ~D App step(s). ~A"
             (length (getf summary :args)) (length (getf flow :steps))
             (or (getf flow :notice) "Static source only. Nothing ran."))
     summary)))

(defun %parse-taffish-source (source)
  (taffish.core:parse-taf source))

(defun %compile-taffish-source (source arguments &optional source-path)
  (let* ((program (%parse-taffish-source source))
         (args (%json-string-array-or-single arguments "args"))
         (context (%compiler-context arguments args source-path))
         (result (taffish.core:bind-taf program args context))
         (shell (taffish.core:compile-taf result)))
    (values shell program)))

(defun %read-taf-source-file (path)
  (unless (%string-suffix-p ".taf" path)
    (error "path must point to a .taf file, got: ~S" path))
  (let ((file (han.path:file-exists-p path)))
    (unless file
      (error "TAF source file does not exist: ~A" path))
    (values (%ensure-taf-source-size
             (han.os:load-string file))
            file)))

(defun %call-taffish-validate-source (arguments)
  (let ((source (%ensure-taf-source-size
                 (%required-json-string arguments "source"))))
    (handler-case
        (multiple-value-bind (shell program)
            (%compile-taffish-source source arguments)
          (declare (ignore shell))
          (%tool-success
           "TAF source compiled. Nothing ran."
           (list :ok t
                 :summary (%taffish-source-summary source program))))
      (error (c)
        (%compiler-failure c)))))

(defun %shell-page (shell arguments)
  ;; Recompile the same inputs on each read. Never expose a slice as 'shell'.
  (let* ((offset (%json-get arguments "offset" 0))
         (limit (%json-get arguments "limit" 2048))
         (pin (%json-get arguments "shellSha256" :absent))
         (total (length shell)))
    (unless (and (typep offset '(integer 0 *)) (< offset total)
                 (typep limit '(integer 1 8192)))
      (error "Expected a character offset within the preview and limit 1..8192."))
    (let ((digest (han.digest:sha256-string shell))
          (end (min total (+ offset limit))))
      (unless (or (and (zerop offset) (eq pin :absent)) (equal pin digest))
        (error "Repeat the shellSha256 of the same preview, or restart without offset or shellSha256."))
      (%json-object (cons "ok" t) (cons "offset" offset) (cons "total" total)
                    (cons "nextOffset" (if (< end total) end :null))
                    (cons "bytes" (%utf8-byte-length shell))
                    (cons "shellSha256" digest) (cons "shellPart" (subseq shell offset end))))))

(defun %compile-preview (shell source program arguments &optional file)
  (let ((path (when file (han.path:->namestring file))))
    (if (some (lambda (key) (nth-value 1 (gethash key arguments)))
              '("offset" "limit" "shellSha256"))
        (let ((page (%shell-page shell arguments)))
          (when path (setf (gethash "path" page) path))
          (%tool-success (%compact-json page) page))
        (%tool-success
         (format nil "TAF ~A compiled. See structuredContent.shell for the preview. Nothing ran.~A"
                 (if file "file" "source")
                 (if (> (length shell) 3000) " For short pages repeat with limit=2048." ""))
         (append (list :ok t) (when path (list :path path))
                 (list :shell shell :bytes (%utf8-byte-length shell)
                       :summary (%taffish-source-summary source program)))))))

(defun %call-taffish-compile-source (arguments)
  (let ((source (%ensure-taf-source-size
                 (%required-json-string arguments "source"))))
    (multiple-value-bind (shell program)
        (%compile-taffish-source source arguments)
      (%compile-preview shell source program arguments))))

(defun %call-taffish-summarize-source (arguments)
  (let* ((source (%ensure-taf-source-size
                  (%required-json-string arguments "source")))
         (program (%parse-taffish-source source)))
    (%source-summary-result (%taffish-source-summary source program arguments))))

(defun %call-taffish-validate-file (arguments)
  (multiple-value-bind (source file)
      (%read-taf-source-file (%required-json-string arguments "path"))
    (handler-case
        (multiple-value-bind (shell program)
            (%compile-taffish-source source arguments file)
          (declare (ignore shell))
          (%tool-success
           "TAF file compiled. Nothing ran."
           (list :ok t
                 :path (han.path:->namestring file)
                 :summary (%taffish-source-summary source program))))
      (error (c)
        (%compiler-failure c :path (han.path:->namestring file))))))

(defun %call-taffish-compile-file (arguments)
  (multiple-value-bind (source file)
      (%read-taf-source-file (%required-json-string arguments "path"))
    (multiple-value-bind (shell program)
        (%compile-taffish-source source arguments file)
      (%compile-preview shell source program arguments file))))

(defun %call-taffish-summarize-file (arguments)
  (multiple-value-bind (source file)
      (%read-taf-source-file (%required-json-string arguments "path"))
    (let ((program (%parse-taffish-source source)))
      (%source-summary-result
       (append (list :path (han.path:->namestring file))
               (%taffish-source-summary source program arguments))))))
