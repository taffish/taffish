(in-package :taffish.mcp)

(han.test:deftest test-taffish-mcp-entry-startup-error-boundary ()
  (dolist (stage '(:io :language))
    (dolist (broken-stderr '(nil t))
      (let* ((symbols '(han.host:configure-runtime-io han.host:quit
                        taffish.i18n:call-with-resolved-language))
             (originals (mapcar #'symbol-function symbols))
             (exit-tag (gensym "CLI-EXIT"))
             (*standard-output* (make-string-output-stream))
             (*error-output* (if broken-stderr
                                 (make-string-input-stream "")
                                 (make-string-output-stream))))
        (unwind-protect
             (progn
               (setf (symbol-function 'han.host:configure-runtime-io)
                     (lambda ()
                       (when (eq stage :io) (error "startup test")))
                     (symbol-function 'taffish.i18n:call-with-resolved-language)
                     (lambda (function &rest options)
                       (declare (ignore function options))
                       (error "startup test"))
                     (symbol-function 'han.host:quit)
                     (lambda (&optional (code 0)) (throw exit-tag code)))
               (han.test:check-equal 1 (catch exit-tag (taffish.mcp:main '("--help"))))
               (han.test:check-equal "" (get-output-stream-string *standard-output*))
               (unless broken-stderr
                 (han.test:check-true
                  (search "[TAFFISH-MCP-ERROR] startup test"
                          (get-output-stream-string *error-output*)))))
          (loop for symbol in symbols for original in originals
                do (setf (symbol-function symbol) original)))))))


;;;; ============================================================
;;;; taffish-mcp / test.lisp
;;;; ============================================================

(defun %mcp-test-parse (string)
  (han.json:parse-json string))

(defun %mcp-test-result (response)
  (han.json:get-json response "result"))

(defun %mcp-test-error (response)
  (han.json:get-json response "error"))

(defun %mcp-test-tool-names ()
  (let* ((result (tools-list))
         (tools (han.json:get-json result "tools")))
    (loop for i from 0 below (length tools)
          collect (han.json:get-json (aref tools i) "name"))))

(defun %mcp-test-tool (name)
  (let* ((result (tools-list))
         (tools (han.json:get-json result "tools")))
    (loop for i from 0 below (length tools)
          for tool = (aref tools i)
          when (string= name (han.json:get-json tool "name"))
            return tool)))

(defun %mcp-test-structured (tool-result)
  (han.json:get-json tool-result "structuredContent"))

(defun %mcp-test-reply-text (result)
  (han.json:get-json (aref (han.json:get-json result "content") 0) "text"))

(han.test:deftest test-taffish-mcp-compact-keywords ()
  (flet ((words (values)
           (%compact-info-keywords
            (%json-object (cons "meta" (%json-object (cons "keywords" values)))))))
    (han.test:check-equal "[]" (%compact-json (words #())))
    (han.test:check-equal "label" (aref (words #("label" "label2")) 0))
    (han.test:check-true (words (vector (make-string 1020 :initial-element #\a))))
    (han.test:check-false (words (vector (make-string 1021 :initial-element #\a))))
    (han.test:check-false (words (vector (make-string 400 :initial-element #\中))))
    (dolist (value '(#("ok" 1) :null "text" nil))
      (han.test:check-false (words value)))
    (han.test:check-false (%compact-info-keywords (%json-object)))))

(han.test:deftest test-taffish-mcp-compact-search ()
  (let* ((schema (%json-get (%mcp-test-tool "taffish_search_apps") "inputSchema"))
         (fields (%json-get schema "properties"))
         (record (%json-object (cons "meta" :null)))
         (result (list :query "example" :scope :system :limit 1 :total 3
                       :matches (list (list :name "example" :record record))))
         (page (%compact-search-page result 1))
         (item (aref (%json-get page "matches") 0)))
    (han.test:check-equal "boolean" (%json-get (%json-get fields "compact") "type"))
    (han.test:check-equal 0 (%json-get (%json-get fields "offset") "minimum"))
    (han.test:check-equal "system" (%json-get page "scope"))
    (han.test:check-equal 2 (%json-get page "nextOffset"))
    (han.test:check-equal :null (%json-get (%compact-search-page result 2) "nextOffset"))
    (han.test:check-equal "example" (%json-get item "name"))
    (dolist (field '("summary" "version_id" "command" "kind"))
      (han.test:check-equal :null (%json-get item field)))
    (han.test:check-equal "[]" (%compact-json (%json-get item "matched_fields")))
    (han.test:check-false (nth-value 1 (gethash "record" item)))
    (han.test:check-equal record (getf (first (getf result :matches)) :record))))

(han.test:deftest test-taffish-mcp-compact-inventory ()
  (dolist (name '("taffish_get_app_info" "taffish_list_apps"))
    (let* ((schema (%json-get (%mcp-test-tool name) "inputSchema"))
           (fields (%json-get schema "properties")))
      (han.test:check-equal "boolean" (%json-get (%json-get fields "compact") "type"))
      (when (string= name "taffish_list_apps")
        (han.test:check-equal 0 (%json-get (%json-get fields "offset") "minimum")))))
  (let* ((result (list :scope :system :mode :online :total 2 :home "/example/"
                       :items (list (list :name "a") (list :name "b" :versions '("1-r1")))))
         (page (%list-apps-page result 1 1 t))
         (item (aref (%json-get page "items") 0)))
    (han.test:check-equal "system" (%json-get page "scope"))
    (han.test:check-equal 1 (%json-get (%list-apps-page result 0 1 t) "nextOffset"))
    (han.test:check-equal :null (%json-get page "nextOffset"))
    (han.test:check-equal "b" (%json-get item "name"))
    (han.test:check-equal :null (%json-get item "latest_version_id"))
    (han.test:check-false (nth-value 1 (gethash "home" page)))
    (han.test:check-equal "/example/" (%json-get (%list-apps-page result 0 nil nil) "home"))
    (han.test:check-equal "[]" (%compact-json (%json-get (%list-apps-page result 2 1 t) "items")))))

(defun %mcp-test-temp-root ()
  (han.path:join-path
   (han.path:temporary-directory)
   (format nil "taffish-mcp-test-~A-~A/"
           (get-universal-time)
           (random 1000000))))

(defun %mcp-test-write-file (path content)
  (ensure-directories-exist path)
  (with-open-file (out path
                       :direction :output
                       :if-exists :supersede
                       :if-does-not-exist :create)
    (write-string content out))
  path)

(defun %mcp-test-replace-substring (string old new)
  (let ((pos (search old string :test #'char=)))
    (unless pos
      (error "Substring not found: ~S" old))
    (concatenate 'string
                 (subseq string 0 pos)
                 new
                 (subseq string (+ pos (length old))))))

(defun %mcp-test-realize-smoke (project-dir)
  (let* ((path (han.path:join-path project-dir "taffish.toml"))
         (toml (han.os:load-string path)))
    (%mcp-test-write-file
     path
     (%mcp-test-replace-substring
      (%mcp-test-replace-substring toml
                                   "exist = [\"TODO\"]"
                                   "exist = [\"sh\"]")
      "test = [\"TODO --help\"]"
      "test = [\"sh -c true\"]"))))

(defmacro with-mcp-env ((name value) &body body)
  (let ((old-getenv (gensym "OLD-GETENV"))
        (env-name (gensym "ENV-NAME"))
        (env-value (gensym "ENV-VALUE")))
    `(let ((,old-getenv (symbol-function 'han.host:getenv))
           (,env-name ,name)
           (,env-value ,value))
       (unwind-protect
            (progn
              (setf (symbol-function 'han.host:getenv)
                    (lambda (name)
                      (if (string= name ,env-name)
                          ,env-value
                          (funcall ,old-getenv name))))
              ,@body)
         (setf (symbol-function 'han.host:getenv) ,old-getenv)))))

(defmacro with-mcp-available-backends (backends &body body)
  (let ((old-function (gensym "OLD-FUNCTION"))
        (backend-list (gensym "BACKEND-LIST")))
    `(let ((,old-function (symbol-function 'taffish.mcp::%mcp-available-backends))
           (,backend-list ,backends))
       (unwind-protect
            (progn
              (setf (symbol-function 'taffish.mcp::%mcp-available-backends)
                    (lambda () ,backend-list))
              ,@body)
         (setf (symbol-function 'taffish.mcp::%mcp-available-backends)
               ,old-function)))))

(defun %mcp-test-write-current-index (home string)
  (let ((file (han.path:join-path home "index" "current.json")))
    (%mcp-test-write-file file string)
    file))

(defun %mcp-test-app-index (source)
  (format nil "{
  \"schema_version\": \"taffish.index/v1\",
  \"generated_at\": \"2026-05-11T00:00:00Z\",
  \"packages\": {
    \"mcp-demo\": {
      \"name\": \"mcp-demo\",
      \"latest\": \"0.1.0-r1\",
      \"repository_url\": \"https://github.com/taffish/mcp-demo\",
      \"command\": {\"name\": \"taf-mcp-demo\"},
      \"versions\": {
        \"0.1.0-r1\": {
          \"name\": \"mcp-demo\",
          \"kind\": \"tool\",
          \"version\": \"0.1.0\",
          \"release\": 1,
          \"version_id\": \"0.1.0-r1\",
          \"tag\": \"v0.1.0-r1\",
          \"license\": \"MIT\",
          \"repository_url\": \"https://github.com/taffish/mcp-demo\",
          \"repository_slug\": \"taffish/mcp-demo\",
          \"command\": {\"name\": \"taf-mcp-demo\"},
          \"runtime\": {\"pipe\": true, \"command_mode\": true},
          \"paths\": {\"main\": \"src/main.taf\", \"help\": \"docs/help.md\"},
          \"container\": {
            \"image\": \"ghcr.io/taffish/mcp-demo:0.1.0-r1\",
            \"digest\": \"sha256:2222222222222222222222222222222222222222222222222222222222222222\",
            \"platforms\": [\"linux/amd64\"]
          },
          \"smoke\": {
            \"backend\": \"docker\",
            \"timeout\": 60,
            \"exist\": [\"sh\"],
            \"test\": [\"sh -c true\"],
            \"status\": \"passed\"
          },
          \"source\": {
            \"repository\": \"taffish/mcp-demo\",
            \"ref\": \"v0.1.0-r1\",
            \"local_path\": \"~A\"
          }
        }
      }
    }
  },
  \"commands\": {
    \"taf-mcp-demo\": {\"package\": \"mcp-demo\", \"version\": \"0.1.0-r1\"}
  }
}" (han.path:->namestring source)))

(defmacro with-mcp-installed-app ((root user-home system-home) &body body)
  `(let* ((,root (%mcp-test-temp-root))
          (,user-home (han.path:join-path ,root "user-home"))
          (,system-home (han.path:join-path ,root "system-home"))
          (source-root (han.path:join-path ,root "source-root/")))
     (unwind-protect
          (progn
            (ensure-directories-exist source-root)
            (uiop:with-current-directory (source-root)
              (taf.core:project-new "mcp-demo" '("--tool")))
            (%mcp-test-write-file
             (han.path:join-path source-root "mcp-demo" "src" "main.taf")
             "ARGS
<!(--/-i)input>
<(--/-t)threads=1>
RUN
<taf-app:shell>
echo \"input: ::input::\"
echo \"threads: ::threads::\"
")
            (%mcp-test-write-file
             (han.path:join-path source-root "mcp-demo" "docs" "help.md")
             "# mcp-demo

Usage: taf-mcp-demo-v0.1.0-r1 --input reads.fa [--threads 4]
")
            (%mcp-test-write-current-index
             ,user-home
             (%mcp-test-app-index
              (han.path:join-path source-root "mcp-demo")))
            (taf.core:hub-install :query "mcp-demo"
                                  :user-home ,user-home
                                  :system-home ,system-home
                                  :dry-run-p nil
                                  :verbose nil)
            ,@body)
       (han.path:delete-directory-tree ,root :if-does-not-exist :ignore))))

(defmacro with-mcp-project ((root project-dir nested-dir) &body body)
  `(let* ((,root (%mcp-test-temp-root))
          (,project-dir (han.path:join-path ,root "mcp-project"))
          (,nested-dir (han.path:join-path ,project-dir "src")))
     (unwind-protect
          (progn
            (ensure-directories-exist ,root)
            (uiop:with-current-directory (,root)
              (taf.core:project-new "mcp-project" '("--tool")))
            (%mcp-test-write-file
             (han.path:join-path ,project-dir "src" "main.taf")
             "ARGS
<!(--/-i)input>
<(--/-t)threads=1>
RUN
<taf-app:shell>
echo \"input: ::input::\"
echo \"threads: ::threads::\"
")
            (%mcp-test-write-file
             (han.path:join-path ,project-dir "docs" "help.md")
             "# mcp-project

Usage: taf-mcp-project-v0.1.0-r1 --input reads.fa [--threads 4]
")
            (%mcp-test-write-file
             (han.path:join-path ,project-dir "release.md")
             "# mcp-project 0.1.0-r1

Initial MCP project test release.
")
            ,@body)
       (han.path:delete-directory-tree ,root :if-does-not-exist :ignore))))

(han.test:deftest test-taffish-mcp-version-string-basic ()
  (han.test:check-true (search "taffish-mcp 0.13.2" *taffish-mcp-version*)))

(han.test:deftest test-taffish-mcp-initialize-response ()
  (let* ((raw "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\",\"params\":{\"protocolVersion\":\"2025-06-18\"}}")
         (response (%mcp-test-parse (handle-json-rpc-string raw)))
         (result (%mcp-test-result response)))
    (han.test:check-equal "2.0" (han.json:get-json response "jsonrpc"))
    (han.test:check-equal 1 (han.json:get-json response "id"))
    (han.test:check-equal "2025-06-18"
                          (han.json:get-json result "protocolVersion"))
    (han.test:check-true
     (han.json:json-object-p (han.json:get-json result "capabilities")))))

(han.test:deftest test-taffish-mcp-tools-list ()
  (let ((names (%mcp-test-tool-names)))
    (han.test:check-true (member "taffish_get_version" names :test #'string=))
    (han.test:check-true (member "taffish_get_help" names :test #'string=))
    (han.test:check-true (member "taffish_validate_source" names :test #'string=))
    (han.test:check-true (member "taffish_compile_source" names :test #'string=))
    (han.test:check-true (member "taffish_summarize_source" names :test #'string=))
    (han.test:check-true (member "taffish_validate_file" names :test #'string=))
    (han.test:check-true (member "taffish_compile_file" names :test #'string=))
    (han.test:check-true (member "taffish_summarize_file" names :test #'string=))
    (han.test:check-true (member "taffish_check_environment" names :test #'string=))
    (han.test:check-true (member "taffish_search_apps" names :test #'string=))
    (han.test:check-true (member "taffish_resolve_app" names :test #'string=))
    (han.test:check-true (member "taffish_inspect_app" names :test #'string=))
    (han.test:check-true (member "taffish_summarize_app_usage" names :test #'string=))
    (han.test:check-true (member "taffish_compile_app_invocation" names :test #'string=))
    (han.test:check-true (member "taffish_check_outdated" names :test #'string=))
    (han.test:check-true (member "taffish_plan_install_all" names :test #'string=))
    (han.test:check-true (member "taffish_plan_upgrade" names :test #'string=))
    (han.test:check-true (member "taffish_plan_prune" names :test #'string=))
    (han.test:check-true (member "taffish_build_project" names :test #'string=))
    (han.test:check-true (member "taffish_create_project" names :test #'string=))
    (han.test:check-true (member "taffish_inspect_project" names :test #'string=))
    (han.test:check-true (member "taffish_summarize_project_usage" names :test #'string=))
    (han.test:check-true (member "taffish_locate_app" names :test #'string=))
    (han.test:check-true (member "taffish_list_history" names :test #'string=))
    (han.test:check-false (member "taffish_doctor_check" names :test #'string=))
    (han.test:check-false (member "taffish_config_get" names :test #'string=))
    (han.test:check-false (member "taffish_config_language" names :test #'string=))
    (han.test:check-false (member "taffish_set_language" names :test #'string=))
    (han.test:check-false (member "taffish_which" names :test #'string=))
    (han.test:check-false (member "taffish_run_project" names :test #'string=))
    (han.test:check-false (member "taffish_publish_project" names :test #'string=))
    (han.test:check-false (member "taffish_resume_publish" names :test #'string=))
    (han.test:check-false (member "taffish_publish_status" names :test #'string=))))

(han.test:deftest test-taffish-mcp-create-docker-project-uses-native-workflow ()
  (let ((root (%mcp-test-temp-root)))
    (unwind-protect
         (progn
           (ensure-directories-exist root)
           (uiop:with-current-directory (root)
             (let* ((arguments (%json-object
                                (cons "name" "mcp-native-actions")
                                (cons "kind" "tool")
                                (cons "docker" t)))
                    (result (call-tool "taffish_create_project" arguments))
                    (structured (%mcp-test-structured result))
                    (workflow
                      (han.os:load-string
                       (han.path:join-path
                        root "mcp-native-actions" ".github" "workflows"
                        "build-image.yml"))))
               (han.test:check-equal nil (han.json:get-json result "isError"))
               (han.test:check-equal
                "mcp-native-actions"
                (han.json:get-json structured "name"))
               (han.test:check-true
                (han.path:directory-exists-p
                 (han.json:get-json structured "project_dir")))
               (han.test:check-true (search "ubuntu-24.04-arm" workflow))
               (han.test:check-true
                (search "fromJSON(needs.prepare.outputs.matrix)" workflow))
               (han.test:check-false (search "docker/setup-qemu-action" workflow))
               (han.test:check-false (search "continue-on-error: true" workflow)))))
      (han.path:delete-directory-tree root :if-does-not-exist :ignore))))

(han.test:deftest test-taffish-mcp-get-version ()
  (let* ((result (call-tool "taffish_get_version" (han.json:make-json-object)))
         (structured (%mcp-test-structured result)))
    (han.test:check-equal nil (han.json:get-json result "isError"))
    (han.test:check-true
     (search "taffish-mcp 0.13.2"
             (han.json:get-json structured "taffish_mcp")))
    (han.test:check-true
     (> (length (han.json:get-json structured "features")) 0))
    (han.test:check-true
     (loop with features = (han.json:get-json structured "features")
           for i from 0 below (length features)
           thereis (string= "project_inspect" (aref features i))))
    (han.test:check-true
     (loop with features = (han.json:get-json structured "features")
           for i from 0 below (length features)
           thereis (string= "project_usage" (aref features i))))
    (han.test:check-true
     (loop with features = (han.json:get-json structured "features")
           for i from 0 below (length features)
           thereis (string= "hub_upgrade_plan" (aref features i))))))

(han.test:deftest test-taffish-mcp-cli-help-locales-preserve-options ()
  (let ((english
          (taffish.i18n:with-language ("en")
            (%get-taffish-mcp-cli-help-string)))
        (chinese
          (taffish.i18n:with-language ("zh")
            (%get-taffish-mcp-cli-help-string))))
    (han.test:check-true (search "Usage:" english))
    (han.test:check-true (search "用法：" chinese))
    (dolist (option '("-h" "--help" "-v" "--version"))
      (han.test:check-true (search option english))
      (han.test:check-true (search option chinese)))
    (dolist (alias '("-h" "--help" "help"))
      (han.test:check-true (%taffish-mcp-help-option-p alias)))
    (dolist (alias '("-v" "--version" "version"))
      (han.test:check-true (%taffish-mcp-version-option-p alias)))))

(han.test:deftest test-taffish-mcp-machine-help-is-language-invariant ()
  (let ((english
          (taffish.i18n:with-language ("en") (help nil)))
        (chinese
          (taffish.i18n:with-language ("zh") (help nil))))
    (han.test:check-equal english chinese)
    (han.test:check-true (search "Purpose:" english))
    (han.test:check-false (search "用途：" chinese))))

(han.test:deftest test-taffish-mcp-history-only-reads-user-log ()
  (let ((root (%mcp-test-temp-root)))
    (unwind-protect
         (with-mcp-env ("TAFFISH_MCP_MODE" "classic")
           (let* ((tool (%mcp-test-tool "taffish_list_history"))
                  (fields (%json-get (%json-get tool "inputSchema") "properties"))
                  (args (%json-object (cons "userHome" (han.path:->namestring root))
                                      (cons "scope" "user"))))
             (han.test:check-true (%json-get fields "userHome"))
             (han.test:check-false (%json-get fields "systemHome"))
             (han.test:check-equal '("user") (coerce (%json-get (%json-get fields "scope") "enum") 'list))
             (%mcp-test-write-file (han.path:join-path root "logs/history.jsonl")
                                   (format nil "{\"id\":\"personal\"}~%"))
             (flet ((query () (call-tool "taffish_list_history" args)))
               (han.test:check-equal 1 (%json-get (%mcp-test-structured (query)) "count"))
               (setf (gethash "scope" args) "system")
               (han.test:check-true (%json-get (query) "isError"))
               (remhash "scope" args)
               (setf (gethash "systemHome" args) (han.path:->namestring root))
               (han.test:check-true (%json-get (query) "isError"))
               (remhash "systemHome" args)
               (dolist (bad '(:null "" 123))
                 (setf (gethash "userHome" args) bad)
                 (han.test:check-true (%json-get (query) "isError"))))))
      (han.path:delete-directory-tree root :if-does-not-exist :ignore))))

(han.test:deftest test-taffish-mcp-flow-step-home-selection ()
  (let ((root (%mcp-test-temp-root)))
    (unwind-protect
         (let* ((bad (han.path:join-path root "bad/"))
                (empty (han.path:join-path root "empty/"))
                (args (%json-object (cons "step" 1)
                                    (cons "userHome" (han.path:->namestring bad))
                                    (cons "systemHome" (han.path:->namestring empty))))
                (steps (vector (list :command "taf-demo-v0.1-r1"))))
           (ensure-directories-exist empty)
           (%mcp-test-write-file (han.path:join-path bad "apps/demo/0.1-r1/install.json") "{")
           (with-mcp-env ("TAFFISH_USER_HOME" (han.path:->namestring empty))
             (with-mcp-env ("TAFFISH_SYSTEM_HOME" (han.path:->namestring bad))
               (han.test:check-equal "installation" (getf (%flow-selection steps args) :reason))
               (setf (gethash "scope" args) "system")
               (han.test:check-equal "not-installed" (getf (%flow-selection steps args) :reason))
               (remhash "systemHome" args)
               (han.test:check-equal "installation" (getf (%flow-selection steps args) :reason)))))
      (han.path:delete-directory-tree root :if-does-not-exist :ignore))))

(han.test:deftest test-taffish-mcp-get-config-observes-default-auto ()
  (let ((root (%mcp-test-temp-root)))
    (unwind-protect
         (let ((user-home (han.path:join-path root "user/"))
               (system-home (han.path:join-path root "system/")))
           (with-mcp-env ("TAFFISH_CONFIG" nil)
             (let* ((arguments
                      (%json-object
                       (cons "scope" "user")
                       (cons "userHome" (han.path:->namestring user-home))
                       (cons "systemHome" (han.path:->namestring system-home))))
                    (result (call-tool "taffish_get_config" arguments))
                    (structured (%mcp-test-structured result)))
               (han.test:check-equal nil (han.json:get-json result "isError"))
               (han.test:check-equal "taffish.config/v1"
                                     (han.json:get-json structured
                                                        "schema_version"))
               (han.test:check-equal "auto"
                                     (han.json:get-json structured "language")))))
      (han.path:delete-directory-tree root :if-does-not-exist :ignore))))

(han.test:deftest test-taffish-mcp-check-environment-projects-diagnostics ()
  (let ((root (%mcp-test-temp-root)))
    (unwind-protect
         (let* ((user-home (han.path:join-path root "user/"))
                (system-home (han.path:join-path root "system/"))
                (result
                  (call-tool
                   "taffish_check_environment"
                   (%json-object
                    (cons "scope" "user")
                    (cons "userHome" (han.path:->namestring user-home))
                    (cons "systemHome" (han.path:->namestring system-home)))))
                (structured (%mcp-test-structured result))
                (diagnostics (han.json:get-json structured "diagnostics")))
           (han.test:check-equal nil (han.json:get-json result "isError"))
           (han.test:check-true (vectorp diagnostics))
           (han.test:check-true (> (length diagnostics) 0))
           (han.test:check-true
            (stringp (han.json:get-json structured "diagnostic_status")))
           (han.test:check-false
            (han.json:get-json structured "init_p")))
      (han.path:delete-directory-tree root :if-does-not-exist :ignore))))

(han.test:deftest test-taffish-mcp-check-environment-schema-is-read-only ()
  (let* ((tool (%mcp-test-tool "taffish_check_environment"))
         (schema (han.json:get-json tool "inputSchema"))
         (properties (han.json:get-json schema "properties")))
    (han.test:check-true tool)
    (han.test:check-true
     (search "read-only" (han.json:get-json tool "description")))
    (dolist (forbidden '("init" "initP" "fix" "force" "repair"))
      (multiple-value-bind (value present-p)
          (han.json:get-json properties forbidden)
        (declare (ignore value))
        (han.test:check-false present-p)))))

(han.test:deftest test-taffish-mcp-get-help ()
  (let* ((result (call-tool
                  "taffish_get_help"
                  (%json-object (cons "topic" "compiler"))))
         (structured (%mcp-test-structured result)))
    (han.test:check-equal nil (han.json:get-json result "isError"))
    (han.test:check-equal "taffish://compiler/help"
                          (han.json:get-json structured "uri"))
    (han.test:check-true
     (search "taffish_compile_source"
             (han.json:get-json structured "text")))))

(han.test:deftest test-taffish-mcp-positional-help ()
  (dolist (topic '("language" "arguments" "flow"))
    (let* ((reply (call-tool "taffish_get_help" (%json-object (cons "topic" topic))))
           (page (han.json:get-json (%mcp-test-structured reply) "text")))
      (han.test:check-true (search "::$1::" page))
      (unless (string= topic "arguments")
        (han.test:check-true (search "[[taf:" page))))))

(han.test:deftest test-taffish-mcp-positional-bases ()
  (dolist (body '("echo ::$0:: ::$1::" "echo ::$1:: ::$2::"))
    (let* ((args (%json-object (cons "source" (format nil "<shell>~%~A~%" body))
                               (cons "args" (vector "first" "second"))))
           (data (%mcp-test-structured (call-tool "taffish_compile_source" args))))
      (han.test:check-true (search "echo first second" (han.json:get-json data "shell"))))))

(han.test:deftest test-taffish-mcp-get-app-help ()
  (let* ((result (call-tool
                  "taffish_get_help"
                  (%json-object (cons "topic" "app"))))
         (structured (%mcp-test-structured result)))
    (han.test:check-equal nil (han.json:get-json result "isError"))
    (han.test:check-equal "taffish://mcp/app-inspection-model"
                          (han.json:get-json structured "uri"))
    (han.test:check-true
     (search "taffish_inspect_app"
             (han.json:get-json structured "text")))))

(han.test:deftest test-taffish-mcp-get-project-help ()
  (let* ((result (call-tool
                  "taffish_get_help"
                  (%json-object (cons "topic" "project"))))
         (structured (%mcp-test-structured result)))
    (han.test:check-equal nil (han.json:get-json result "isError"))
    (han.test:check-equal "taffish://mcp/project-inspection-model"
                          (han.json:get-json structured "uri"))
    (han.test:check-true
     (search "taffish_inspect_project"
             (han.json:get-json structured "text")))))

(han.test:deftest test-taffish-mcp-compile-source ()
  (let* ((result (call-tool
                  "taffish_compile_source"
                  (%json-object (cons "source" "echo hello"))))
         (structured (%mcp-test-structured result)))
    (han.test:check-equal nil (han.json:get-json result "isError"))
    (han.test:check-equal t (han.json:get-json structured "ok"))
    (han.test:check-true
     (search "echo hello" (han.json:get-json structured "shell")))))

(han.test:deftest test-taffish-mcp-flow-positional-arguments ()
  (let* ((source (format nil "<taffish>~%[[taf: taf-child ::$1:: ::$2:: ]] > ::$3::~%"))
         (summary (%taffish-source-summary source (%parse-taffish-source source)))
         (step (aref (getf (getf summary :flow) :steps) 0)))
    (han.test:check-equal '(1 2) (map 'list (lambda (a) (getf a :name)) (getf step :arguments)))
    (han.test:check-equal "parameter" (getf (aref (getf step :redirects) 0) :kind))))

(han.test:deftest test-taffish-mcp-container-declarations ()
  (flet ((block-info (tag)
           (first (%program-blocks-summary
                   (%parse-taffish-source (format nil "<~A>~%echo hello~%" tag))))))
    (han.test:check-equal nil (getf (block-info "shell") :backend-kinds))
    (han.test:check-equal "docker" (getf (block-info "'docker:demo") :backend))
    (han.test:check-equal '("container") (getf (block-info "taf-app:container:demo") :backend-kinds))
    (let ((multi (block-info "docker/podman:demo")))
      (han.test:check-equal '("docker" "podman") (getf multi :backend-kinds))
      (han.test:check-equal nil (getf multi :backend)))))

(han.test:deftest test-taffish-mcp-compiler-cpu-context ()
  (let ((request (%json-object)) (cpus (taf.core::%get-cpus)))
    (han.test:check-equal cpus (cdr (assoc :cpus (%compiler-context request nil))))
    (han.test:check-equal cpus (cdr (assoc :cpus (%app-compiler-context request "taf-demo" '("a") nil))))))

(han.test:deftest test-taffish-mcp-source-argv-excludes-launcher ()
  (let ((request (%json-object (cons "source" (format nil "<shell>~%echo ::$1::~%")))))
    (dolist (args (list nil (han.json:json-array)))
      (when args (han.json:set-json request "args" args))
      (let ((validation (call-tool "taffish_validate_source" request))
            (compilation (call-tool "taffish_compile_source" request)))
        (han.test:check-equal nil (han.json:get-json (%mcp-test-structured validation) "ok" :missing))
        (han.test:check-true (search "$1" (%mcp-test-reply-text validation)))
        (han.test:check-true (han.json:get-json compilation "isError"))))
    (han.json:set-json request "source" (format nil "<shell>~%echo ::*CMD*:: [::*ARGV*::]~%"))
    (dolist (example '(("echo taffish []") ("echo taffish [file.txt]" "file.txt")
                       ("echo taffish [taffish]" "taffish")))
      (han.json:set-json request "args" (coerce (rest example) 'vector))
      (let ((data (%mcp-test-structured (call-tool "taffish_compile_source" request))))
        (han.test:check-true (search (first example) (han.json:get-json data "shell")))))))

(han.test:deftest test-taffish-mcp-source-and-file-inline-boundaries ()
  (let ((file (make-pathname :directory '(:absolute "资料 [1]") :name "main" :type "taf")))
    (han.test:check-equal "/资料 [1]" (%compiler-load-dir file))
    (han.test:check-equal (%compiler-work-dir) (%compiler-load-dir nil)))
  (let* ((root (%mcp-test-temp-root))
         (file (han.path:join-path root "main.taf"))
         (source (format nil "<taffish>~%[[taf: taf-child ::(@:)step:: ]]~%"))
         (args (han.json:json-array "taffish" "@step:" "sample]].fa" "a'b\"c")))
    (unwind-protect
         (progn
           (%mcp-test-write-file file source)
           (dolist (entry `(("taffish_compile_source" "source" ,source)
                            ("taffish_compile_file" "path" ,(han.path:->namestring file))))
             (destructuring-bind (tool key value) entry
               (let* ((result (call-tool tool (%json-object (cons key value) (cons "args" args))))
                      (data (%mcp-test-structured result))
                      (shell (han.json:get-json data "shell"))
                      (json (han.json:encode-json data)))
                 (han.test:check-equal nil (han.json:get-json result "isError"))
                 (han.test:check-equal t (han.json:get-json data "ok"))
                 (han.test:check-true (search "sample]].fa" shell))
                 (han.test:check-equal nil (search "taffish_step_2=" shell))
                 (han.test:check-equal nil (search "resolved-parts" json))
                 (han.test:check-equal nil (search "source-line" json))))))
      (han.path:delete-directory-tree root :if-does-not-exist :ignore))))

(han.test:deftest test-taffish-mcp-project-and-app-inline-boundaries ()
  (with-mcp-project (root project-dir nested-dir)
    (%mcp-test-write-file
     (han.path:join-path project-dir "src" "main.taf")
     (format nil "<taffish>~%[[taf: taf-child ::(@:)step:: ]]~%"))
    (let ((user-home (han.path:join-path root "user"))
          (system-home (han.path:join-path root "system"))
          (args (han.json:json-array "@step:" "sample]].fa" "a'b\"c")))
      (let ((index (%mcp-test-app-index project-dir)))
        (loop while (search "mcp-demo" index)
              do (setf index (%mcp-test-replace-substring index "mcp-demo" "mcp-project")))
        (%mcp-test-write-current-index user-home index))
      (taf.core:hub-install-from-project :start-dir project-dir :user-home user-home
                                         :system-home system-home :verbose nil)
      (dolist (entry
                (list (list "taffish_compile_project"
                            (%json-object (cons "startDir" (han.path:->namestring nested-dir))
                                          (cons "args" args)))
                      (list "taffish_compile_app_invocation"
                            (%json-object (cons "target" "taf-mcp-project-v0.1.0-r1")
                                          (cons "userHome" (han.path:->namestring user-home))
                                          (cons "systemHome" (han.path:->namestring system-home))
                                          (cons "args" args)))))
        (let* ((result (apply #'call-tool entry))
               (data (%mcp-test-structured result)))
          (when (han.json:get-json result "isError")
            (error "~A: ~A" (first entry) (han.json:encode-json result)))
          (han.test:check-equal nil (han.json:get-json result "isError"))
          (han.test:check-equal t (han.json:get-json data "ok"))
          (han.test:check-true (search "sample]].fa" (han.json:get-json data "shell")))
          (han.test:check-equal nil (search "taffish_step_2=" (han.json:get-json data "shell"))))))))

(han.test:deftest test-taffish-mcp-inline-comments-and-tabs-compile ()
  (let* ((root (%mcp-test-temp-root))
         (file (han.path:join-path root "main.taf"))
         (source (format nil "<taffish>~%# [[taf: taf-hidden ignored]]~%~C# [[taf: ]]~%# [[taf: unfinished~%[[taf: taf-live~C--compile~Carg]]~%"
                         #\Tab #\Tab #\Tab)))
    (unwind-protect
         (progn
           (%mcp-test-write-file file source)
           (dolist (entry `(("taffish_compile_source" "source" ,source)
                            ("taffish_compile_file" "path" ,(han.path:->namestring file))))
             (destructuring-bind (tool key value) entry
               (let* ((result (call-tool tool (%json-object (cons key value))))
                      (data (%mcp-test-structured result))
                      (shell (han.json:get-json data "shell")))
                 (han.test:check-equal nil (han.json:get-json result "isError"))
                 (han.test:check-equal t (han.json:get-json data "ok"))
                 (han.test:check-true
                  (search (format nil "if taf-live~C--compile~Carg" #\Tab #\Tab) shell))
                 (han.test:check-equal nil (search "if taf-hidden" shell))
                 (han.test:check-equal nil (search "taffish_step_2=" shell))))))
      (han.path:delete-directory-tree root :if-does-not-exist :ignore))))

(han.test:deftest test-taffish-mcp-document-byte-limit ()
  (dolist (key '("helpMaxBytes" "releaseMaxBytes"))
    (han.test:check-equal 262144 (%document-byte-limit (%json-object) key))
    (dolist (value '(0 1 262145))
      (han.test:check-equal value (%document-byte-limit (%json-object (cons key value)) key)))
    (dolist (value '(-1 "0" "bad" nil t :null 1.5))
      (han.test:check-error (error)
        (%document-byte-limit (%json-object (cons key value)) key)))))

(han.test:deftest test-taffish-mcp-document-limit-before-lookup ()
  (dolist (name '("taffish_inspect_app" "taffish_summarize_app_usage"
                  "taffish_inspect_project" "taffish_summarize_project_usage"))
    (let* ((result (call-tool name (%json-object (cons "helpMaxBytes" -1))))
           (detail (%json-get (%mcp-test-structured result) "error")))
      (han.test:check-true (%json-get result "isError"))
      (han.test:check-equal "business-error" (%json-get detail "kind"))
      (han.test:check-true (search "helpMaxBytes" (%json-get detail "message"))))))

(han.test:deftest test-taffish-mcp-utf8-byte-boundaries ()
  (dolist (case '(("" 0 "" 0) ("abc" 2 "ab" 3) ("中文" 2 "" 6)
                  ("Aé中B" 2 "A" 7) ("Aé中B" 3 "Aé" 7) ("Aé中B" 5 "Aé" 7)
                  ("Aé中B" 6 "Aé中" 7) ("Aé中B" 7 "Aé中B" 7)))
    (destructuring-bind (text limit prefix size) case
      (han.test:check-equal (list prefix size (> size limit))
                            (multiple-value-list (%capped-utf8-text text limit)))))
  (let ((ch (han.host:unicode-scalar-char #x1f600)))
    (when ch
      (han.test:check-equal '("" 4 t)
                            (multiple-value-list (%capped-utf8-text (string ch) 3)))))
  (let ((*mcp-max-taf-source-bytes* 6))
    (han.test:check-equal "中文" (%ensure-taf-source-size "中文"))
    (han.test:check-error (error) (%ensure-taf-source-size "中文a"))))

(han.test:deftest test-taffish-mcp-compile-source-preserves-unicode ()
  (let* ((result (call-tool
                  "taffish_compile_source"
                  (%json-object
                   (cons "source"
                         "<shell>\nprintf '%s\\n' '你好，MCP'"))))
         (structured (%mcp-test-structured result)))
    (han.test:check-equal nil (han.json:get-json result "isError"))
    (han.test:check-equal t (han.json:get-json structured "ok"))
    (han.test:check-equal (length (%run-bytes (han.json:get-json structured "shell")))
                          (han.json:get-json structured "bytes"))
    (han.test:check-true
     (search "你好，MCP" (han.json:get-json structured "shell")))))

(han.test:deftest test-taffish-mcp-validate-source-reports-invalid ()
  (let* ((result (call-tool
                  "taffish_validate_source"
                  (%json-object (cons "source" ""))))
         (structured (%mcp-test-structured result)))
    (han.test:check-equal nil (han.json:get-json result "isError"))
    (han.test:check-equal nil (han.json:get-json structured "ok"))
    (han.test:check-true
     (han.json:json-object-p (han.json:get-json structured "error")))))

(han.test:deftest test-taffish-mcp-summarize-source ()
  (let* ((source "::(--/-n)name=World::\necho hello @name")
         (result (call-tool
                  "taffish_summarize_source"
                  (%json-object (cons "source" source))))
         (structured (%mcp-test-structured result))
         (args (han.json:get-json structured "args")))
    (han.test:check-equal nil (han.json:get-json result "isError"))
    (han.test:check-equal t (han.json:get-json structured "ok"))
    (han.test:check-equal 1 (length args))))

(han.test:deftest test-taffish-mcp-flow-static-redirect ()
  (let* ((source (format nil "<taffish>~%[[taf: taf-first ]] | [[taf: taf-second ]] < other.txt~%"))
         (result (call-tool "taffish_summarize_source" (%json-object (cons "source" source))))
         (flow (han.json:get-json (%mcp-test-structured result) "flow"))
         (step (aref (han.json:get-json flow "steps") 1)))
    (han.test:check-equal :null (han.json:get-json step "pipe_from"))
    (han.test:check-true (search "stdin" (han.json:get-json flow "notice")))
    (han.test:check-true (search "Static" (%mcp-test-reply-text result)))))

(han.test:deftest test-taffish-mcp-compile-file ()
  (let* ((root (%mcp-test-temp-root))
         (file (han.path:join-path root "main.taf")))
    (unwind-protect
         (progn
           (%mcp-test-write-file file "echo from-file")
           (let* ((result (call-tool
                           "taffish_compile_file"
                           (%json-object
                            (cons "path" (han.path:->namestring file)))))
                  (structured (%mcp-test-structured result)))
             (han.test:check-equal nil (han.json:get-json result "isError"))
             (han.test:check-equal t (han.json:get-json structured "ok"))
             (han.test:check-true
              (search "echo from-file"
                      (han.json:get-json structured "shell")))))
      (han.path:delete-directory-tree root :if-does-not-exist :ignore))))

(han.test:deftest test-taffish-mcp-json-keeps-string-lists-as-arrays ()
  (let ((value (%mcp-json-value '("uname" "-a"))))
    (han.test:check-true (han.json:json-array-p value))
    (han.test:check-equal "uname" (aref value 0))
    (han.test:check-equal "-a" (aref value 1))))

(han.test:deftest test-taffish-mcp-compiler-context-includes-backend-probe ()
  (let* ((context (%compiler-context (han.json:make-json-object)
                                     '("taffish")))
         (container (cdr (assoc :container context :test #'eql))))
    (han.test:check-true
     (assoc :available-backends container :test #'eql))))

(han.test:deftest test-taffish-mcp-compile-source-uses-env-backend ()
  (let ((source (format nil "RUN~%<container:ghcr.io/taffish/mcp-demo:0.1.0-r1>~%echo hi")))
    (with-mcp-env ("TAFFISH_CONTAINER_BACKEND" "podman")
      (with-mcp-available-backends (list :apptainer :podman :docker)
        (let* ((result (call-tool
                        "taffish_compile_source"
                        (%json-object (cons "source" source))))
               (structured (%mcp-test-structured result))
               (shell (han.json:get-json structured "shell")))
          (han.test:check-equal nil (han.json:get-json result "isError"))
          (han.test:check-equal t (han.json:get-json structured "ok"))
          (han.test:check-true (search "# CHOSEN BACKEND: PODMAN" shell))
          (han.test:check-true (search "# FORCE BACKEND: :PODMAN" shell)))))))

(han.test:deftest test-taffish-mcp-container-backend-arg-overrides-env ()
  (let ((source (format nil "RUN~%<container:ghcr.io/taffish/mcp-demo:0.1.0-r1>~%echo hi")))
    (with-mcp-env ("TAFFISH_CONTAINER_BACKEND" "podman")
      (with-mcp-available-backends (list :apptainer :podman :docker)
        (let* ((result (call-tool
                        "taffish_compile_source"
                        (%json-object
                         (cons "source" source)
                         (cons "containerBackend" "docker"))))
               (structured (%mcp-test-structured result))
               (shell (han.json:get-json structured "shell")))
          (han.test:check-equal nil (han.json:get-json result "isError"))
          (han.test:check-equal t (han.json:get-json structured "ok"))
          (han.test:check-true (search "# CHOSEN BACKEND: DOCKER" shell))
          (han.test:check-true (search "# FORCE BACKEND: :DOCKER" shell)))))))

(han.test:deftest test-taffish-mcp-compile-source-uses-env-run-args ()
  (let ((source (format nil "RUN~%<container:ghcr.io/taffish/mcp-demo:0.1.0-r1$@[docker: --ipc host]>~%echo hi")))
    (with-mcp-env ("TAFFISH_CONTAINER_BACKEND" "docker")
      (with-mcp-env ("TAFFISH_DOCKER_RUN_ARGS" "--gpus all")
        (with-mcp-available-backends (list :apptainer :podman :docker)
          (let* ((result (call-tool
                          "taffish_compile_source"
                          (%json-object (cons "source" source))))
                 (structured (%mcp-test-structured result))
                 (shell (han.json:get-json structured "shell")))
            (han.test:check-equal nil (han.json:get-json result "isError"))
            (han.test:check-equal t (han.json:get-json structured "ok"))
            (han.test:check-true (search "# CHOSEN BACKEND: DOCKER" shell))
            (han.test:check-true (search "--ipc host --gpus all" shell))))))))

(han.test:deftest test-taffish-mcp-invalid-env-backend-is-structured-error ()
  (let ((source (format nil "RUN~%<container:ghcr.io/taffish/mcp-demo:0.1.0-r1>~%echo hi")))
    (with-mcp-env ("TAFFISH_CONTAINER_BACKEND" "bad-backend")
      (with-mcp-available-backends (list :apptainer :podman :docker)
        (let* ((result (call-tool
                        "taffish_compile_source"
                        (%json-object (cons "source" source))))
               (structured (%mcp-test-structured result))
               (error (han.json:get-json structured "error")))
          (han.test:check-equal t (han.json:get-json result "isError"))
          (han.test:check-equal nil (han.json:get-json structured "ok"))
          (han.test:check-true
           (search "bad-backend" (han.json:get-json error "message"))))))))

(han.test:deftest test-taffish-mcp-resolve-installed-app ()
  (with-mcp-installed-app (root user-home system-home)
    (let* ((result (call-tool
                    "taffish_resolve_app"
                    (%json-object
                     (cons "target" "taf-mcp-demo-v0.1.0-r1")
                     (cons "userHome" (han.path:->namestring user-home))
                     (cons "systemHome" (han.path:->namestring system-home)))))
           (structured (%mcp-test-structured result))
           (index (han.json:get-json structured "index"))
           (install (han.json:get-json structured "install")))
      (han.test:check-equal nil (han.json:get-json result "isError"))
      (han.test:check-equal "mcp-demo"
                            (han.json:get-json index "package_name"))
      (han.test:check-equal "taf-mcp-demo-v0.1.0-r1"
                            (han.json:get-json index "artifact_name"))
      (han.test:check-equal t
                            (han.json:get-json install "installed_p"))
      (han.test:check-equal t
                            (han.json:get-json install "source_dir_exists_p")))))

(han.test:deftest test-taffish-mcp-installed-version-binds-index-record ()
  (with-mcp-installed-app (root user-home system-home)
    (let* ((index (han.json:parse-json (%mcp-test-app-index root)))
           (package (gethash "mcp-demo" (gethash "packages" index)))
           (versions (gethash "versions" package))
           (record (gethash "0.1.0-r1" versions))
           (request (%json-object (cons "target" "mcp-demo")
                                  (cons "userHome" (han.path:->namestring user-home))
                                  (cons "systemHome" (han.path:->namestring system-home)))))
      ;; A local installation still has a precise identity without an Index default.
      (remhash "latest" package)
      (%mcp-test-write-current-index user-home (han.json:encode-json index))
      (let* ((result (call-tool "taffish_resolve_app" request))
             (data (%mcp-test-structured result)))
        (han.test:check-equal nil (han.json:get-json result "isError"))
        (han.test:check-equal "0.1.0-r1" (gethash "version_id" (gethash "index" data))))
      ;; Neither a conflicting record nor a missing record may supply local help.
      (setf (gethash "latest" package) "0.1.0-r1"
            (gethash "version_id" record) "0.1.0-r2")
      (flet ((reject ()
               (%mcp-test-write-current-index user-home (han.json:encode-json index))
               (let ((result (call-tool "taffish_inspect_app" request)))
                 (han.test:check-true (han.json:get-json result "isError"))
                 (han.test:check-equal nil (gethash "help" (%mcp-test-structured result))))))
        (reject)
        (remhash "0.1.0-r1" versions)
        (reject)))))

(han.test:deftest test-taffish-mcp-private-trust-does-not-inherit-index ()
  (let* ((public (han.json:parse-json (%mcp-test-app-index "/tmp")))
         (package (gethash "mcp-demo" (gethash "packages" public)))
         (record (gethash "0.1.0-r1" (gethash "versions" package)))
         (which (list :origin-kind "local-project" :repository-url "file:///local"))
         (descriptor (list :index (list :record record) :install (list :which which))))
    (setf (gethash "commit" (gethash "source" record)) (make-string 40 :initial-element #\a))
    (let ((trust (%app-trust-summary descriptor nil)))
      (han.test:check-equal :null (getf trust :source-commit))
      (han.test:check-equal :null (getf trust :container-digest))
      (han.test:check-equal nil (getf trust :smoke-present))
      (han.test:check-equal "local-project" (getf trust :origin-kind)))))

(han.test:deftest test-taffish-mcp-usage-distinguishes-incomplete-main ()
  (with-mcp-installed-app (root user-home system-home)
    (let* ((request (%json-object (cons "target" "mcp-demo")
                                  (cons "userHome" (han.path:->namestring user-home))
                                  (cons "systemHome" (han.path:->namestring system-home))))
           (*mcp-max-taf-source-bytes* 1)
           (reply (call-tool "taffish_summarize_app_usage" request))
           (data (%mcp-test-structured reply))
           (analysis (gethash "main_analysis" data)))
      (han.test:check-true (gethash "ok" data))
      (han.test:check-equal "error" (gethash "status" analysis))
      (han.test:check-true (search "too large" (gethash "message" analysis)))
      (han.test:check-true (search "incomplete" (%mcp-test-reply-text reply)))
      (han.test:check-true (gethash "text" (gethash "help" data))))))

(han.test:deftest test-taffish-mcp-inspect-app-reads-project-main-help ()
  (with-mcp-installed-app (root user-home system-home)
    (let* ((result (call-tool
                    "taffish_inspect_app"
                    (%json-object
                     (cons "target" "mcp-demo")
                     (cons "userHome" (han.path:->namestring user-home))
                     (cons "systemHome" (han.path:->namestring system-home)))))
           (structured (%mcp-test-structured result))
           (project (han.json:get-json structured "project"))
           (main (han.json:get-json structured "main"))
           (summary (han.json:get-json main "summary"))
           (args (han.json:get-json summary "args"))
           (help (han.json:get-json structured "help"))
           (smoke (han.json:get-json structured "smoke"))
           (trust (han.json:get-json structured "trust"))
           (toml (han.json:get-json structured "toml")))
      (han.test:check-equal nil (han.json:get-json result "isError"))
      (han.test:check-equal t (han.json:get-json structured "source_available_p"))
      (han.test:check-equal t (han.json:get-json project "ok"))
      (han.test:check-equal t (han.json:get-json main "available_p"))
      (han.test:check-equal 2 (length args))
      (han.test:check-equal "docker" (han.json:get-json smoke "backend"))
      (han.test:check-equal t (han.json:get-json trust "smoke_present"))
      (han.test:check-true (search "This inspection" (han.json:get-json trust "note")))
      (han.test:check-equal nil
                            (han.json:get-json trust
                                               "smoke_executed_by_mcp"))
      (han.test:check-true
       (search "Usage: taf-mcp-demo-v0.1.0-r1"
               (han.json:get-json help "text")))
      (han.test:check-true
       (search "[package]"
               (han.json:get-json toml "text"))))))

(han.test:deftest test-taffish-mcp-app-help-utf8-prefix ()
  (with-mcp-project (root project-dir nested-dir)
    (let ((path (han.path:join-path project-dir "docs" "help.md")))
      (han.host:with-open-utf8-file (out path :direction :output :if-exists :supersede)
        (write-string "中文" out))
      (let ((result (%app-read-capped-file path 4 "docs/help.md")))
        (han.test:check-equal 6 (getf result :bytes))
        (han.test:check-equal "中" (getf result :text))
        (han.test:check-true (getf result :truncated-p)))
      (let ((zero (%app-read-capped-file path 0 "docs/help.md")))
        (han.test:check-equal 6 (getf zero :bytes))
        (han.test:check-equal "" (getf zero :text))
        (han.test:check-true (getf zero :truncated-p)))
      (%mcp-test-write-file path "")
      (let ((empty (%app-read-capped-file path 0 "docs/help.md")))
        (han.test:check-equal 0 (getf empty :bytes))
        (han.test:check-equal "" (getf empty :text))
        (han.test:check-equal nil (getf empty :truncated-p))))))

(han.test:deftest test-taffish-mcp-summarize-app-usage ()
  (with-mcp-installed-app (root user-home system-home)
    (let* ((result (call-tool
                    "taffish_summarize_app_usage"
                    (%json-object
                     (cons "target" "taf-mcp-demo")
                     (cons "userHome" (han.path:->namestring user-home))
                     (cons "systemHome" (han.path:->namestring system-home)))))
           (structured (%mcp-test-structured result))
           (required (han.json:get-json structured "required_args"))
           (smoke (han.json:get-json structured "smoke"))
           (trust (han.json:get-json structured "trust")))
      (han.test:check-equal nil (han.json:get-json result "isError"))
      (han.test:check-equal "taf-mcp-demo-v0.1.0-r1"
                            (han.json:get-json structured "recommended_command"))
      (han.test:check-equal 1 (length required))
      (han.test:check-true (search "input" (%mcp-test-reply-text result)))
      (han.test:check-true (search "taffish_plan_invocation" (han.json:get-json structured "usage_note")))
      (han.test:check-equal "docker" (han.json:get-json smoke "backend"))
      (han.test:check-equal
       "sha256:2222222222222222222222222222222222222222222222222222222222222222"
       (han.json:get-json trust "container_digest")))))

(han.test:deftest test-taffish-mcp-compile-app-invocation ()
  (with-mcp-installed-app (root user-home system-home)
    (let* ((args (han.json:json-array "--input" "reads.fa" "--threads" "8"))
           (result (call-tool
                    "taffish_compile_app_invocation"
                    (%json-object
                     (cons "target" "taf-mcp-demo-v0.1.0-r1")
                     (cons "args" args)
                     (cons "userHome" (han.path:->namestring user-home))
                     (cons "systemHome" (han.path:->namestring system-home)))))
           (structured (%mcp-test-structured result)))
      (han.test:check-equal nil (han.json:get-json result "isError"))
      (han.test:check-equal t (han.json:get-json structured "ok"))
      (han.test:check-equal t (han.json:get-json structured "compiled"))
      (han.test:check-equal nil (han.json:get-json structured "executed" :missing))
      (han.test:check-equal "unknown" (han.json:get-json structured "app_option_validity"))
      (han.test:check-true (search "unknown" (%mcp-test-reply-text result)))
      (han.test:check-true
       (search "reads.fa" (han.json:get-json structured "shell")))
      (han.test:check-true
       (search "threads: 8" (han.json:get-json structured "shell"))))))

(han.test:deftest test-taffish-mcp-app-compiler-context-includes-backend-probe ()
  (let* ((context (%app-compiler-context (han.json:make-json-object)
                                         "taf-demo"
                                         '("uname" "-a")
                                         nil))
         (container (cdr (assoc :container context :test #'eql))))
    (han.test:check-true
     (assoc :available-backends container :test #'eql))))

(han.test:deftest test-taffish-mcp-app-compiler-context-uses-env-backend ()
  (with-mcp-env ("TAFFISH_CONTAINER_BACKEND" "apptainer")
    (let* ((context (%app-compiler-context (han.json:make-json-object)
                                           "taf-demo"
                                           '("uname" "-a")
                                           nil))
           (container (cdr (assoc :container context :test #'eql))))
      (han.test:check-equal
       (cdr (assoc :force-backend container :test #'eql))
       :apptainer))))

(han.test:deftest test-taffish-mcp-app-compiler-context-uses-env-run-args ()
  (with-mcp-env ("TAFFISH_APPTAINER_RUN_ARGS" "--nv")
    (let* ((context (%app-compiler-context (han.json:make-json-object)
                                           "taf-demo"
                                           '("uname" "-a")
                                           nil))
           (container (cdr (assoc :container context :test #'eql))))
      (han.test:check-equal
       (cdr (assoc :apptainer-env-exec-args container :test #'eql))
       "--nv"))))

(han.test:deftest test-taffish-mcp-compile-app-invocation-keeps-args-array ()
  (with-mcp-installed-app (root user-home system-home)
    (let* ((args (han.json:json-array "--input" "reads.fa"))
           (result (call-tool
                    "taffish_compile_app_invocation"
                    (%json-object
                     (cons "target" "taf-mcp-demo-v0.1.0-r1")
                     (cons "args" args)
                     (cons "userHome" (han.path:->namestring user-home))
                     (cons "systemHome" (han.path:->namestring system-home)))))
           (structured (%mcp-test-structured result))
           (returned-args (han.json:get-json structured "args")))
      (han.test:check-equal nil (han.json:get-json result "isError"))
      (han.test:check-true (han.json:json-array-p returned-args))
      (han.test:check-equal "--input" (aref returned-args 0))
      (han.test:check-equal "reads.fa" (aref returned-args 1)))))

(han.test:deftest test-taffish-mcp-install-already-installed-is-structured ()
  (with-mcp-installed-app (root user-home system-home)
    (let* ((result (call-tool
                    "taffish_install_app"
                    (%json-object
                     (cons "target" "mcp-demo")
                     (cons "userHome" (han.path:->namestring user-home))
                     (cons "systemHome" (han.path:->namestring system-home)))))
           (structured (%mcp-test-structured result))
           (error (han.json:get-json structured "error")))
      (han.test:check-equal nil (han.json:get-json result "isError"))
      (han.test:check-equal nil (han.json:get-json structured "ok"))
      (han.test:check-equal t (han.json:get-json structured "dry_run_p"))
      (han.test:check-equal "already-installed"
                            (han.json:get-json error "kind")))))

(han.test:deftest test-mcp-package-selectors-before-core ()
  ;; Capture even a requested write. No rejected selector may reach Core.
  (let* ((functions '(taf.core:hub-install-many taf.core:hub-uninstall-many))
         (originals (mapcar #'symbol-function functions))
         (calls nil))
    (unwind-protect
         (progn
           (dolist (fn functions)
             (setf (symbol-function fn)
                   (lambda (&rest args)
                     (push args calls)
                     (list :target-count (length (getf args :targets))))))
           (dolist (name '("taffish_plan_install" "taffish_plan_uninstall"
                           "taffish_install_app" "taffish_uninstall_app"))
             (let ((one (cons "target" "alpha"))
                   (many (cons "targets" #("alpha" "beta")))
                   (version (cons "version" "1.0-r2"))
                   (install-p (member name '("taffish_plan_install" "taffish_install_app") :test #'equal))
                   (classic-p (member name '("taffish_install_app" "taffish_uninstall_app") :test #'equal)))
               (dolist (args (list (%json-object)
                                   (%json-object one many)
                                   (%json-object one (cons "targets" #()))
                                   (%json-object many version)
                                   (%json-object (cons "targets" #()))
                                   (%json-object (cons "targets" #("alpha" "")))
                                   (%json-object (cons "targets" (vector "alpha" (string #\Tab))))
                                   (%json-object (cons "target" "  "))
                                   (%json-object one (cons "version" (format nil "~C~C" #\Return #\Newline)))
                                   (%json-object (cons "target" :null))
                                   (%json-object one (cons "version" ""))))
                 (when classic-p (setf (gethash "dryRun" args) nil))
                 (han.test:check-true (%json-get (call-tool name args) "isError"))
                 (han.test:check-false calls))
               (dolist (key (append '("force") (when install-p '("installDependencies"))
                                    (when classic-p '("dryRun"))))
                 (dolist (value (list "false" 0 :null #() (%json-object)))
                   (let ((args (%json-object one (cons key value))))
                     (han.test:check-true (%json-get (call-tool name args) "isError"))
                     (han.test:check-false calls))))
               (flet ((accepted (args expected &key force (dry-run t) (dependencies t))
                        (han.test:check-true (%json-get (%mcp-test-structured
                                                        (call-tool name args)) "ok"))
                        (han.test:check-equal 1 (length calls))
                        (han.test:check-equal expected (getf (first calls) :targets))
                        (han.test:check-equal force (getf (first calls) :force-p))
                        (han.test:check-equal dry-run (getf (first calls) :dry-run-p))
                        (when install-p
                          (han.test:check-equal dependencies (getf (first calls) :install-dependencies-p)))
                        (setf calls nil)))
                 (accepted (%json-object one) '("alpha"))
                 (accepted (%json-object many) '("alpha" "beta"))
                 (accepted (%json-object (cons "targets" " alpha ")) '(" alpha "))
                 (accepted (%json-object one (cons "version" " vv1.2.3-r1 "))
                           '((:query "alpha" :version-id " vv1.2.3-r1 ")))
                 (accepted (%json-object one (cons "force" t)) '("alpha") :force t)
                 (when classic-p
                   (accepted (%json-object one (cons "dryRun" nil)) '("alpha") :dry-run nil))
                 (when install-p
                   (accepted (%json-object one (cons "installDependencies" nil)) '("alpha") :dependencies nil))
                 (dolist (field (list one (cons "targets" #("alpha"))))
                   (accepted (%json-object field version)
                             '((:query "alpha" :version-id "1.0-r2"))))))))
      (loop for fn in functions for original in originals
            do (setf (symbol-function fn) original)))))

(han.test:deftest test-mcp-package-previews-never-write ()
  (with-mcp-installed-app (root user-home system-home)
    (let* ((launcher (han.path:join-path user-home "bin" "taf-mcp-demo-v0.1.0-r1"))
           (before (han.digest:sha256-file launcher))
           (args (%json-object
                  (cons "target" "mcp-demo") (cons "force" t)
                  (cons "userHome" (han.path:->namestring user-home))
                  (cons "systemHome" (han.path:->namestring system-home)))))
      (dolist (tool '("taffish_plan_install" "taffish_plan_uninstall"))
        (let ((data (%mcp-test-structured (call-tool tool args))))
          (han.test:check-true (%json-get data "ok"))
          (han.test:check-true (%json-get data "dry_run_p"))
          (han.test:check-equal 1 (%json-get data "target_count")))
        (dolist (field '("dryRun" "repair"))
          (setf (gethash field args) nil)
          (han.test:check-true (%json-get (call-tool tool args) "isError"))
          (remhash field args))
        (han.test:check-equal before (han.digest:sha256-file launcher))))))

(han.test:deftest test-mcp-identity-disambiguates-replacements ()
  (let* ((root (%mcp-test-temp-root))
         (file (han.path:join-path root "taffish-mcp"))
         (original (symbol-function '%mcp-worker-binary)))
    (unwind-protect
         (progn
           (setf (symbol-function '%mcp-worker-binary) (lambda () (han.path:->namestring file)))
           (%mcp-test-write-file file "first")
           (let ((*mcp-startup-file* nil))
             (han.test:check-false (%mcp-runner-current-p)))
           (let* ((info (han.host:file-info file))
                  (*mcp-startup-file* (list :path file :info info :sha256 nil))
                  (saved (getf (%mcp-identity nil "user") :startup-sha256)))
             (han.test:check-true (%mcp-runner-current-p))
             (han.test:check-equal (han.digest:sha256-file file) saved)
             (%mcp-test-write-file file "second")
             (han.test:check-false (%mcp-runner-current-p))
             (let ((verdict (%mcp-identity nil "user")))
               (han.test:check-equal saved (getf verdict :startup-sha256))
               (han.test:check-equal (han.digest:sha256-file file) (getf verdict :disk-sha256))
               (han.test:check-false (getf verdict :same-bytes))
               (han.test:check-false (getf verdict :startup-file-unchanged)))
             ;; Replaced before the first evidence request: no startup digest.
             (setf (getf *mcp-startup-file* :sha256) nil)
             (let ((verdict (%mcp-identity nil "user")))
               (han.test:check-equal :null (getf verdict :startup-sha256))
               (han.test:check-equal :null (getf verdict :same-bytes)))))
      (setf (symbol-function '%mcp-worker-binary) original)
      (han.path:delete-directory-tree root :if-does-not-exist :ignore))))

(han.test:deftest test-taffish-mcp-check-outdated-current-install ()
  (with-mcp-installed-app (root user-home system-home)
    (let* ((result (call-tool
                    "taffish_check_outdated"
                    (%json-object
                     (cons "userHome" (han.path:->namestring user-home))
                     (cons "systemHome" (han.path:->namestring system-home)))))
           (structured (%mcp-test-structured result))
           (summary (han.json:get-json structured "summary")))
      (han.test:check-equal nil (han.json:get-json result "isError"))
      (han.test:check-equal t (han.json:get-json structured "ok"))
      (han.test:check-equal "outdated"
                            (han.json:get-json structured "operation"))
      (han.test:check-equal 1 (han.json:get-json summary "total"))
      (han.test:check-equal 0 (han.json:get-json summary "outdated"))
      (let* ((item (aref (gethash "interfaces" structured) 0))
             (active (gethash "active" item))
             (args (%json-object (cons "target" "taf-mcp-demo-v0.1.0-r1")
                                 (cons "userHome" (han.path:->namestring user-home))
                                 (cons "systemHome" (han.path:->namestring system-home)))))
        (han.test:check-equal "unavailable" (gethash "status" active))
        (han.test:check-equal :null (gethash "provenance_sha256" active))
        (delete-file (han.path:join-path user-home "index/current.json"))
        (han.test:check-true
         (equalp active (gethash "interface" (%mcp-test-structured (call-tool "taffish_locate_app" args))))))
      (han.test:check-equal 1 (han.json:get-json summary "current")))))

(han.test:deftest test-taffish-mcp-plan-install-all-is-dry-run ()
  (let* ((root (%mcp-test-temp-root))
         (user-home (han.path:join-path root "user-home"))
         (system-home (han.path:join-path root "system-home"))
         (source-root (han.path:join-path root "source-root/")))
    (unwind-protect
         (progn
           (ensure-directories-exist source-root)
           (uiop:with-current-directory (source-root)
             (taf.core:project-new "mcp-demo" '("--tool")))
           (let* ((index (han.json:parse-json (%mcp-test-app-index (han.path:join-path source-root "mcp-demo"))))
                  (package (gethash "mcp-demo" (gethash "packages" index)))
                  (record (gethash "0.1.0-r1" (gethash "versions" package))))
             (setf (gethash "interface" record)
                   (%json-object (cons "source" "bundled") (cons "revision" 2)
                                 (cons "path" "docs/interface.cwl") (cons "bytes" 8)
                                 (cons "sha256" (make-string 64 :initial-element #\a))))
             (%mcp-test-write-current-index user-home (han.json:encode-json index)))
           (let* ((result (call-tool
                           "taffish_plan_install_all"
                           (%json-object
                            (cons "kind" "tool")
                            (cons "userHome" (han.path:->namestring user-home))
                            (cons "systemHome" (han.path:->namestring system-home)))))
                  (structured (%mcp-test-structured result))
                  (summary (han.json:get-json structured "summary")))
             (han.test:check-equal nil (han.json:get-json result "isError"))
             (han.test:check-equal t (han.json:get-json structured "ok"))
             (han.test:check-equal "install_all"
                                   (han.json:get-json structured "operation"))
             (let ((preview (gethash "interface" (aref (gethash "items" structured) 0))))
               (han.test:check-equal "would_adopt" (gethash "status" preview))
               (han.test:check-equal "bundled" (gethash "source" preview))
               (han.test:check-equal 2 (gethash "revision" preview)))
             (han.test:check-equal t
                                   (han.json:get-json structured "dry_run_p"))
             (han.test:check-equal 1 (han.json:get-json summary "total"))
             (han.test:check-equal 1 (han.json:get-json summary "install"))))
      (han.path:delete-directory-tree root :if-does-not-exist :ignore))))

(han.test:deftest test-taffish-mcp-plan-upgrade-and-prune-are-dry-run ()
  (with-mcp-installed-app (root user-home system-home)
    (let* ((upgrade-result (call-tool
                            "taffish_plan_upgrade"
                            (%json-object
                             (cons "target" "mcp-demo")
                             (cons "userHome" (han.path:->namestring user-home))
                             (cons "systemHome" (han.path:->namestring system-home)))))
           (upgrade (%mcp-test-structured upgrade-result))
           (upgrade-summary (han.json:get-json upgrade "summary"))
           (prune-result (call-tool
                          "taffish_plan_prune"
                          (%json-object
                           (cons "target" "mcp-demo")
                           (cons "userHome" (han.path:->namestring user-home))
                           (cons "systemHome" (han.path:->namestring system-home)))))
           (prune (%mcp-test-structured prune-result))
           (prune-summary (han.json:get-json prune "summary")))
      (han.test:check-equal nil (han.json:get-json upgrade-result "isError"))
      (han.test:check-equal t (han.json:get-json upgrade "ok"))
      (han.test:check-equal "upgrade" (han.json:get-json upgrade "operation"))
      (han.test:check-equal t (han.json:get-json upgrade "dry_run_p"))
      (han.test:check-equal 1 (han.json:get-json upgrade-summary "total"))
      (han.test:check-equal 0 (han.json:get-json upgrade-summary "installable"))
      (han.test:check-equal nil (han.json:get-json prune-result "isError"))
      (han.test:check-equal t (han.json:get-json prune "ok"))
      (han.test:check-equal "prune" (han.json:get-json prune "operation"))
      (han.test:check-equal t (han.json:get-json prune "dry_run_p"))
      (han.test:check-equal 1 (han.json:get-json prune-summary "total"))
      (han.test:check-equal 0 (han.json:get-json prune-summary "prunable")))))

(han.test:deftest test-taffish-mcp-plans-share-version-order-and-index-target ()
  (han.test::with-taf-hub-temp-dir (root)
    (multiple-value-bind (home index package) (han.test::%taf-hub-order-fixture root)
      (declare (ignore index package))
      (han.test::%taf-hub-order-install home "2.0.0-a.7.3-r1")
      (dolist (name '("taffish_check_outdated" "taffish_plan_install_all"
                      "taffish_plan_upgrade" "taffish_plan_prune"))
        (let* ((response (call-tool name (%json-object
                                         (cons "userHome" (han.path:->namestring home))
                                         (cons "systemHome" (han.path:->namestring home)))))
               (body (%mcp-test-structured response))
               (item (aref (han.json:get-json body "items") 0)))
          (han.test:check-equal nil (han.json:get-json response "isError"))
          (han.test:check-equal t (han.json:get-json body "ok"))
          (han.test:check-equal "2.0.0-a.7.10-r1" (han.json:get-json item "latest_version_id"))
          (han.test:check-equal
           (cond ((string= name "taffish_plan_prune") "skip")
                 ((string= name "taffish_plan_install_all") "upgrade")
                 (t "install_latest"))
           (han.json:get-json item "action"))
          (unless (string= name "taffish_check_outdated")
            (han.test:check-equal t (han.json:get-json body "dry_run_p")))))
      (han.test:check-equal '("2.0.0-a.7.3-r1") (han.test::%taf-hub-order-versions home)))))

(han.test:deftest test-taffish-mcp-plans-isolate-kind-filter-errors ()
  (han.test::with-taf-hub-temp-dir (root)
    (dolist (pair '((:flow "tool") (:tool "flow")))
      (multiple-value-bind (home index package)
          (han.test::%taf-hub-order-fixture
           (han.path:join-path root (format nil "~A/" (first pair))) (first pair))
        (han.test::%taf-hub-order-install home "2.0.0-a.7.3-r1")
        (setf (gethash "nightly-r1" (gethash "versions" package))
              (%json-object (cons "version" "nightly") (cons "release" 1)
                            (cons "kind" (string-downcase (string (first pair)))))
              (gethash "latest" package) "nightly-r1")
        (han.test::%taf-hub-order-write-index home index)
        (dolist (name '("taffish_check_outdated" "taffish_plan_upgrade"))
          (dolist (kind (list (second pair) "all"))
            (let* ((response (call-tool name (%json-object
                                             (cons "kind" kind)
                                             (cons "userHome" (han.path:->namestring home))
                                             (cons "systemHome" (han.path:->namestring home)))))
                   (body (%mcp-test-structured response)))
              (if (string= kind "all")
                  (progn
                    (han.test:check-equal t (han.json:get-json response "isError"))
                    (han.test:check-equal nil (han.json:get-json body "ok"))
                    (han.test:check-equal "business-error"
                      (han.json:get-json (han.json:get-json body "error") "kind")))
                  (progn
                    (han.test:check-equal nil (han.json:get-json response "isError"))
                    (han.test:check-equal t (han.json:get-json body "ok"))
                    (han.test:check-equal 0 (length (han.json:get-json body "items")))
                    (unless (string= name "taffish_check_outdated")
                      (han.test:check-equal t (han.json:get-json body "dry_run_p"))))))))
        (han.test:check-equal '("2.0.0-a.7.3-r1") (han.test::%taf-hub-order-versions home))))))

(han.test:deftest test-taffish-mcp-compile-app-invocation-reports-invalid ()
  (with-mcp-installed-app (root user-home system-home)
    (let ((request (%json-object
                    (cons "target" "taf-mcp-demo-v0.1.0-r1")
                    (cons "userHome" (han.path:->namestring user-home))
                    (cons "systemHome" (han.path:->namestring system-home)))))
      (dolist (args '(nil #() #("")))
        (when args (han.json:set-json request "args" args))
        (let* ((result (call-tool "taffish_compile_app_invocation" request))
               (structured (%mcp-test-structured result)))
          (han.test:check-equal nil (han.json:get-json result "isError"))
          (han.test:check-equal nil (han.json:get-json structured "ok" :missing))
          (han.test:check-equal nil (han.json:get-json structured "compiled" :missing))
          (han.test:check-equal (%compact-json (or args #()))
                                (%compact-json (han.json:get-json structured "args")))
          (han.test:check-true (search "failed" (%mcp-test-reply-text result)))
          (han.test:check-true (search "input" (%mcp-test-reply-text result)))
          (han.test:check-true (han.json:json-object-p (han.json:get-json structured "error"))))))))

(han.test:deftest test-taffish-mcp-inspect-project ()
  (with-mcp-project (root project-dir nested-dir)
    (let* ((result (call-tool
                    "taffish_inspect_project"
                    (%json-object
                     (cons "startDir" (han.path:->namestring nested-dir)))))
           (structured (%mcp-test-structured result))
           (project (han.json:get-json structured "project"))
           (check (han.json:get-json project "check"))
           (main (han.json:get-json structured "main"))
           (summary (han.json:get-json main "summary"))
           (args (han.json:get-json summary "args"))
           (help (han.json:get-json structured "help"))
           (release (han.json:get-json structured "release")))
      (han.test:check-equal nil (han.json:get-json result "isError"))
      (han.test:check-equal t (han.json:get-json structured "ok"))
      (han.test:check-equal t (han.json:get-json project "ok"))
      (han.test:check-equal "mcp-project"
                            (han.json:get-json check "name"))
      (han.test:check-equal t (han.json:get-json main "available"))
      (han.test:check-equal 2 (length args))
      (han.test:check-true
       (search "Usage: taf-mcp-project-v0.1.0-r1"
               (han.json:get-json help "text")))
      (han.test:check-true
       (search "Initial MCP project test release"
               (han.json:get-json release "text"))))))

(han.test:deftest test-taffish-mcp-inspect-project-not-found-is-ok-false ()
  (let ((root (%mcp-test-temp-root)))
    (unwind-protect
         (progn
           (ensure-directories-exist root)
           (let* ((result (call-tool
                           "taffish_inspect_project"
                           (%json-object
                            (cons "startDir" (han.path:->namestring root)))))
                  (structured (%mcp-test-structured result))
                  (error (han.json:get-json structured "error")))
             (han.test:check-equal nil (han.json:get-json result "isError"))
             (han.test:check-equal nil (han.json:get-json structured "ok"))
             (han.test:check-equal "project-not-found"
                                   (han.json:get-json error "kind"))))
      (han.path:delete-directory-tree root :if-does-not-exist :ignore))))

(han.test:deftest test-taffish-mcp-summarize-project-usage ()
  (with-mcp-project (root project-dir nested-dir)
    (let* ((result (call-tool
                    "taffish_summarize_project_usage"
                    (%json-object
                     (cons "startDir" (han.path:->namestring nested-dir)))))
           (structured (%mcp-test-structured result))
           (required (han.json:get-json structured "required_args")))
      (han.test:check-equal nil (han.json:get-json result "isError"))
      (han.test:check-equal t (han.json:get-json structured "ok"))
      (han.test:check-equal "mcp-project"
                            (han.json:get-json structured "name"))
      (han.test:check-equal "taf-mcp-project-v0.1.0-r1"
                            (han.json:get-json structured "recommended_command"))
      (han.test:check-equal 1 (length required)))))

(han.test:deftest test-taffish-mcp-container-project-exposes-smoke ()
  (let* ((root (%mcp-test-temp-root))
         (project-dir (han.path:join-path root "mcp-smoke"))
         (nested-dir (han.path:join-path project-dir "src")))
    (unwind-protect
         (progn
           (ensure-directories-exist root)
           (uiop:with-current-directory (root)
             (taf.core:project-new "mcp-smoke" '("--tool" "--docker")))
           (%mcp-test-realize-smoke project-dir)
           (let* ((result (call-tool
                           "taffish_summarize_project_usage"
                           (%json-object
                            (cons "startDir"
                                  (han.path:->namestring nested-dir)))))
                  (structured (%mcp-test-structured result))
                  (smoke (han.json:get-json structured "smoke"))
                  (trust (han.json:get-json structured "trust")))
             (han.test:check-equal nil (han.json:get-json result "isError"))
             (han.test:check-equal t (han.json:get-json structured "ok"))
             (han.test:check-equal "docker"
                                   (han.json:get-json smoke "backend"))
             (han.test:check-equal "taffish.toml"
                                   (han.json:get-json trust "smoke_source"))
             (han.test:check-equal nil
                                   (han.json:get-json
                                    trust
                                    "smoke_executed_by_mcp"))))
      (han.path:delete-directory-tree root :if-does-not-exist :ignore))))

(han.test:deftest test-taffish-mcp-compile-project-has-ok-field ()
  (with-mcp-project (root project-dir nested-dir)
    (let* ((result (call-tool
                    "taffish_compile_project"
                    (%json-object
                     (cons "startDir" (han.path:->namestring nested-dir))
                     (cons "args" (han.json:json-array "--input" "reads.fa")))))
           (structured (%mcp-test-structured result)))
      (han.test:check-equal nil (han.json:get-json result "isError"))
      (han.test:check-equal t (han.json:get-json structured "ok"))
      (han.test:check-true
       (search "reads.fa" (han.json:get-json structured "shell"))))))

(han.test:deftest test-taffish-mcp-build-project-is-idempotent ()
  (with-mcp-project (root project-dir nested-dir)
    (let* ((arguments
             (%json-object
              (cons "startDir" (han.path:->namestring nested-dir))))
           (first-result (call-tool "taffish_build_project" arguments))
           (first (%mcp-test-structured first-result))
           (first-command (han.json:get-json first "command"))
           (second-result (call-tool "taffish_build_project" arguments))
           (second (%mcp-test-structured second-result))
           (second-command (han.json:get-json second "command")))
      (han.test:check-equal nil (han.json:get-json first-result "isError"))
      (han.test:check-equal nil (han.json:get-json second-result "isError"))
      (han.test:check-equal "rebuilt"
                            (han.json:get-json first-command "status"))
      (han.test:check-equal "up_to_date"
                            (han.json:get-json second-command "status"))
      (han.test:check-equal
       (han.json:get-json first-command "source_sha256")
       (han.json:get-json second-command "source_sha256"))
      (han.test:check-equal
       (han.json:get-json first-command "wrapper_sha256")
       (han.json:get-json second-command "wrapper_sha256"))
      (han.test:check-true
       (han.path:file-exists-p
        (han.json:get-json second-command "manifest_file"))))))

(han.test:deftest test-taffish-mcp-tools-call-unknown-is-tool-error ()
  (let* ((raw "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"tools/call\",\"params\":{\"name\":\"missing_tool\",\"arguments\":{}}}")
         (response (%mcp-test-parse (handle-json-rpc-string raw)))
         (result (%mcp-test-result response))
         (structured (%mcp-test-structured result))
         (error (han.json:get-json structured "error")))
    (han.test:check-equal t (han.json:get-json result "isError"))
    (han.test:check-equal nil (han.json:get-json structured "ok"))
    (han.test:check-equal "mcp-error" (han.json:get-json error "kind"))
    (han.test:check-true
     (search "Unknown TAFFISH MCP tool"
             (han.json:get-json
              (aref (han.json:get-json result "content") 0)
              "text")))))

(han.test:deftest test-taffish-mcp-resources-list ()
  (let* ((result (resources-list))
         (resources (han.json:get-json result "resources")))
    (han.test:check-true (> (length resources) 0))
    (han.test:check-equal "taffish://config"
                          (han.json:get-json (aref resources 0) "uri"))
    (han.test:check-true
     (loop for i from 0 below (length resources)
           thereis (string= "taffish://project/current/summary"
                            (han.json:get-json (aref resources i) "uri"))))
    (han.test:check-true
     (loop for i from 0 below (length resources)
           thereis (string= "taffish://project/current/docs/help.md"
                            (han.json:get-json (aref resources i) "uri"))))
    (han.test:check-true
     (loop for i from 0 below (length resources)
           thereis (string= "taffish://project/current/release.md"
                            (han.json:get-json (aref resources i) "uri"))))
    (han.test:check-true
     (loop for i from 0 below (length resources)
           thereis (string= "taffish://mcp/project-inspection-model"
                            (han.json:get-json (aref resources i) "uri"))))))

(han.test:deftest test-taffish-mcp-compiler-help-resource ()
  (let* ((result (read-resource "taffish://compiler/help"))
         (contents (han.json:get-json result "contents"))
         (text (han.json:get-json (aref contents 0) "text")))
    (han.test:check-true (search "taffish_compile_source" text))))

(han.test:deftest test-taffish-mcp-tools-resource ()
  (let* ((result (read-resource "taffish://mcp/tools"))
         (contents (han.json:get-json result "contents"))
         (text (han.json:get-json (aref contents 0) "text")))
    (han.test:check-true (search "taffish_get_version" text))
    (han.test:check-true (search "taffish_compile_source" text))))

(han.test:deftest test-taffish-mcp-resource-unknown-returns-error-content ()
  (let* ((result (read-resource "taffish://missing"))
         (contents (han.json:get-json result "contents"))
         (text (han.json:get-json (aref contents 0) "text")))
    (han.test:check-true (search "TAFFISH-MCP-ERROR" text))))

(han.test:deftest test-taffish-mcp-project-resources ()
  (with-mcp-project (root project-dir nested-dir)
    (uiop:with-current-directory (nested-dir)
      (let* ((summary-result (read-resource "taffish://project/current/summary"))
             (summary-text (han.json:get-json
                            (aref (han.json:get-json summary-result "contents") 0)
                            "text"))
             (summary (han.json:parse-json summary-text))
             (help-result (read-resource "taffish://project/current/docs/help.md"))
             (help-text (han.json:get-json
                         (aref (han.json:get-json help-result "contents") 0)
                         "text"))
             (release-result (read-resource "taffish://project/current/release.md"))
             (release-text (han.json:get-json
                            (aref (han.json:get-json release-result "contents") 0)
                            "text")))
        (han.test:check-equal t (han.json:get-json summary "ok"))
        (han.test:check-true (search "mcp-project" summary-text))
        (han.test:check-true (search "taf-mcp-project-v0.1.0-r1" help-text))
        (han.test:check-true (search "Initial MCP project test release"
                                     release-text))))))

(han.test:deftest test-taffish-mcp-prompts-list ()
  (let* ((result (prompts-list))
         (prompts (han.json:get-json result "prompts")))
    (han.test:check-true (> (length prompts) 0))
    (han.test:check-equal "create-taffish-tool"
                          (han.json:get-json (aref prompts 0) "name"))
    (han.test:check-true
     (loop for i from 0 below (length prompts)
           thereis (string= "explain-taf-source"
                            (han.json:get-json (aref prompts i) "name"))))
    (han.test:check-true
     (loop for i from 0 below (length prompts)
           thereis (string= "inspect-taffish-app"
                            (han.json:get-json (aref prompts i) "name"))))))

(han.test:deftest test-taffish-mcp-discovery-is-language-invariant ()
  (dolist (producer (list #'tools-list #'resources-list #'prompts-list))
    (let ((english
            (taffish.i18n:with-language ("en")
              (han.json:encode-json (funcall producer))))
          (chinese
            (taffish.i18n:with-language ("zh")
              (han.json:encode-json (funcall producer)))))
      (han.test:check-equal chinese english))))

(han.test:deftest test-taffish-mcp-doctor-result-is-language-invariant ()
  (let ((root (%mcp-test-temp-root)))
    (unwind-protect
         (let* ((user-home (han.path:join-path root "user/"))
                (system-home (han.path:join-path root "system/"))
                (arguments
                  (%json-object
                   (cons "scope" "user")
                   (cons "userHome" (han.path:->namestring user-home))
                   (cons "systemHome" (han.path:->namestring system-home))))
                (taf.core::*taffish-doctor-backend-probe-function*
                  (lambda (spec)
                    (list :name (first spec) :status :missing :path nil
                          :exit-code nil :detail "")))
                (english
                  (taffish.i18n:with-language ("en")
                    (han.json:encode-json
                     (call-tool "taffish_check_environment" arguments))))
                (chinese
                  (taffish.i18n:with-language ("zh")
                    (han.json:encode-json
                     (call-tool "taffish_check_environment" arguments)))))
           (han.test:check-equal chinese english))
      (han.path:delete-directory-tree root :if-does-not-exist :ignore))))

(han.test:deftest test-taffish-mcp-core-error-result-is-language-invariant ()
  (let* ((root (%mcp-test-temp-root))
         (missing (han.path:join-path root "missing-project"))
         (arguments (%json-object
                     (cons "startDir" (han.path:->namestring missing)))))
    (unwind-protect
         (let ((english
                 (taffish.i18n:with-language ("en")
                   (han.json:encode-json
                    (call-tool "taffish_inspect_project" arguments))))
               (chinese
                 (taffish.i18n:with-language ("zh")
                   (han.json:encode-json
                    (call-tool "taffish_inspect_project" arguments)))))
           (han.test:check-equal chinese english)
           (han.test:check-true (search "project-not-found" english)))
      (han.path:delete-directory-tree root :if-does-not-exist :ignore))))

(han.test:deftest test-taffish-mcp-prompt-uses-arguments ()
  (let* ((result (get-prompt
                  "inspect-taffish-app"
                  (%json-object (cons "target" "taf-demo-v0.1.0-r1"))))
         (messages (han.json:get-json result "messages"))
         (text (han.json:get-json
                (han.json:get-json (aref messages 0) "content")
                "text")))
    (han.test:check-true (search "Target: taf-demo-v0.1.0-r1" text))))

(han.test:deftest test-taffish-mcp-prompt-unknown ()
  (let* ((result (get-prompt "missing-prompt" (han.json:make-json-object)))
         (messages (han.json:get-json result "messages"))
         (text (han.json:get-json
                (han.json:get-json (aref messages 0) "content")
                "text")))
    (han.test:check-true (search "Unknown TAFFISH MCP prompt" text))))

(han.test:deftest test-taffish-mcp-json-rpc-method-not-found ()
  (let* ((raw "{\"jsonrpc\":\"2.0\",\"id\":9,\"method\":\"no/such\"}")
         (response (%mcp-test-parse (handle-json-rpc-string raw)))
         (error (%mcp-test-error response)))
    (han.test:check-equal -32601 (han.json:get-json error "code"))))

(han.test:deftest test-taffish-mcp-stdio-server-emits-only-json-rpc ()
  (let ((input
        (make-string-input-stream
           (format nil
                   "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"ping\",\"params\":{}}~%")))
        (output (make-string-output-stream :element-type 'character))
        (errors (make-string-output-stream :element-type 'character)))
    (let ((*standard-input* input)
          (*standard-output* output)
          (*error-output* errors))
      (run-stdio-server))
    (let* ((text (get-output-stream-string output))
           (response (han.json:parse-json text)))
      (han.test:check-equal "2.0" (han.json:get-json response "jsonrpc"))
      (han.test:check-equal 1 (han.json:get-json response "id"))
      (han.test:check-false (search "TAFFISH-MCP" text))
      (han.test:check-equal "" (get-output-stream-string errors)))))

(han.test:deftest test-taffish-mcp-doctor-specialized-contract ()
  (let* ((root (%mcp-test-temp-root))
         (home (han.path:join-path root "missing/")))
    (unwind-protect
         (progn
           (dolist (check '("index" "hub"))
             (let* ((arguments (%json-object (cons "check" check)
                                              (cons "userHome" (namestring home))
                                              (cons "systemHome" (namestring home))))
                    (result (call-tool "taffish_check_environment" arguments))
                    (data (%mcp-test-structured result)))
               (han.test:check-equal nil (han.json:get-json result "isError"))
               (han.test:check-equal check (han.json:get-json data "check"))
               (han.test:check-equal 0 (han.json:get-json data "exit_code"))))
           (han.test:check-false (han.path:directory-exists-p home))
           (let ((result (call-tool "taffish_check_environment"
                                   (%json-object (cons "check" "index") (cons "targets" #("x"))))))
             (han.test:check-equal t (han.json:get-json result "isError"))))
      (han.path:delete-directory-tree root :if-does-not-exist :ignore))))

(han.test:deftest test-taffish-mcp-does-not-expose-repair ()
  (let* ((result (read-resource "taffish://mcp/safety"))
         (text (han.json:get-json
                (aref (han.json:get-json result "contents") 0) "text")))
    (han.test:check-true (search "Repair is CLI-only" text))
    (han.test:check-true (search "Do not emulate it" text)))
  (dolist (name '("taffish_install_app" "taffish_plan_install_all" "taffish_check_environment"))
    (let* ((tool (%mcp-test-tool name))
           (properties (han.json:get-json (han.json:get-json tool "inputSchema") "properties")))
      (han.test:check-false (nth-value 1 (han.json:get-json properties "repair")))))
  (let ((original (symbol-function 'taf.core:hub-install-many)) (captured nil))
    (unwind-protect
         (progn
           (setf (symbol-function 'taf.core:hub-install-many)
                 (lambda (&rest args)
                   (setf captured args)
                   (list :target-count 1 :dry-run-p t :results nil)))
           (let ((result (call-tool "taffish_install_app"
                          (%json-object (cons "target" "demo") (cons "repair" t)))))
             (han.test:check-true captured)
             (han.test:check-false (getf captured :repair-p))
             (han.test:check-true (getf captured :dry-run-p))
             (han.test:check-false (han.json:get-json result "isError"))
             (han.test:check-true
              (han.json:get-json (%mcp-test-structured result) "ok"))))
      (setf (symbol-function 'taf.core:hub-install-many) original))))

(han.test:deftest test-taffish-mcp-v1-default-entry-is-never-first-by-position ()
  (let* ((main (%json-object (cons "id" "#main")))
         (other (%json-object (cons "id" "#other")))
         (query (%json-object (cons "scenario" "rows")))
         (entries (vector other main)))
    (han.test:check-true (eq main (%interface-selection entries query)))
    (han.test:check-true (null (%interface-selection entries (%json-object))))
    (han.test:check-true
     (handler-case (progn (%interface-selection (vector other) query) nil)
       (error () t)))
    (setf (gethash "entry" query) "other")
    (han.test:check-true (eq other (%interface-selection entries query)))))

(han.test:deftest test-taffish-mcp-app-help-binding-and-slot-queries ()
  (let* ((args (%json-object (cons "topic" "app")))
         (text (%mcp-test-reply-text (call-tool "taffish_get_help" args))))
    (dolist (field '("executionEligible" "binding.diagnostics" "binding.assessment.effects"
                     "diagnostics and assessment.effects" "slotResolution.helpQuery unchanged"
                     "slotResolution.trail separately"))
      (han.test:check-true (search field text)))))

(han.test:deftest test-taffish-mcp-project-prompts-use-declared-entry ()
  (let ((prompts (han.json:get-json (prompts-list) "prompts")))
    (dolist (name '("debug-taffish-project" "explain-taf-script"))
      (let* ((prompt (find name prompts :test #'equal
                           :key (lambda (item) (han.json:get-json item "name"))))
             (result (get-prompt name (%json-object)))
             (message (aref (han.json:get-json result "messages") 0))
             (text (han.json:get-json (han.json:get-json message "content") "text")))
        (han.test:check-false (search "main.taf" (han.json:get-json prompt "description")))
        (dolist (field '("project.ok" "paths.main_file" "project.error"))
          (han.test:check-true (search field text)))))))
