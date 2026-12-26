(in-package :taffish.mcp)

(han.test:deftest test-mcp-project-guidance ()
  (let* ((tools (%json-get (%classic-tools-list) "tools"))
         (create (find "taffish_create_project" tools
                       :key (lambda (tool) (%json-get tool "name")) :test #'equal))
         (properties (%json-get (%json-get create "inputSchema") "properties"))
         (repo (%json-get (%json-get properties "repo") "description"))
         (url "https://gitlab.example.org/group/demo"))
    (han.test:check-true (search "GitLab" repo))
    (han.test:check-true (search "taf publish" repo))
    (han.test:check-equal (list "--repo" url) (%project-new-argv (%json-object (cons "repo" url))))
    (dolist (path '("help" "tool-groups" "safety"))
      (let* ((resource (read-resource (concatenate 'string "taffish://mcp/" path)))
             (text (%json-get (aref (%json-get resource "contents") 0) "text")))
        (han.test:check-true (search "taffish.toml" text))
        (han.test:check-true (search "[dependencies]" text))))))

(han.test:deftest test-mcp-hub-version-guidance ()
  (let* ((resource (read-resource "taffish://hub/install-model"))
         (text (%json-get (aref (%json-get resource "contents") 0) "text")))
    (han.test:check-true (search "taf info PACKAGE UPSTREAM --compact --json" text))
    (han.test:check-true (search "taf install PACKAGE SELECTOR --dry-run" text))))

(han.test:deftest test-mcp-offline-reference-pages ()
  (dolist (record *reference-records*)
    (destructuring-bind (topic uri contents) record
      (let* ((resource (read-resource uri))
             (resource-text (%json-get (aref (%json-get resource "contents") 0) "text"))
             (pages
               (han.host:with-character-output-to-string (out)
                 (loop with offset = 0
                       for page = (%json-get
                                   (call-tool "taffish_get_help"
                                              (%json-object (cons "topic" topic)
                                                            (cons "offset" offset)
                                                            (cons "limit" 1031)))
                                   "structuredContent")
                       for next = (%json-get page "nextOffset")
                       do (han.test:check-equal "embedded" (%json-get page "source"))
                          (han.test:check-equal uri (%json-get page "uri"))
                          (han.test:check-equal offset (%json-get page "offset"))
                          (write-string (%json-get page "text") out)
                       until (eq next :null)
                       do (han.test:check-true (> next offset)) (setf offset next)))))
        (han.test:check-equal contents resource-text)
        (han.test:check-equal contents pages)))))

(han.test:deftest test-mcp-offline-section-lookup ()
  (flet ((query (key value)
           (call-tool "taffish_get_help"
                      (%json-object (cons "topic" "language") (cons key value)))))
    (let* ((result (query "section" "args block"))
           (text (%json-get (%json-get result "structuredContent") "text")))
      (han.test:check-true (search "## ARGS Block" text))
      (han.test:check-false (search "## RUN Block" text)))
    (dolist (pair '(("offset" -1) ("limit" 8193) ("limit" 0) ("offset" "0")
                    ("offset" 999999) ("section" "block") ("section" "not-a-heading")))
      (han.test:check-true (%json-get (apply #'query pair) "isError")))))

(han.test:deftest test-mcp-protocol-per-request ()
  (flet ((request (version)
           (handle-json-rpc-message
            (%json-object
             (cons "jsonrpc" "2.0") (cons "id" "trial") (cons "method" "server/discover")
             (cons "params"
                   (%json-object
                    (cons "_meta"
                          (%json-object
                           (cons "io.modelcontextprotocol/protocolVersion" version)
                           (cons "io.modelcontextprotocol/clientCapabilities" (%json-object))))))))))
    (let ((reply (%json-get (request "2026-07-28") "result")))
      (han.test:check-equal "complete" (%json-get reply "resultType"))
      (han.test:check-equal 0 (%json-get reply "ttlMs"))
      (han.test:check-equal "private" (%json-get reply "cacheScope"))
      (han.test:check-true (find "2026-07-28" (%json-get reply "supportedVersions") :test #'equal))
      (han.test:check-true (%json-get (%json-get reply "_meta") "io.modelcontextprotocol/serverInfo")))
    (let ((error (%json-get (request "2099-01-01") "error")))
      (han.test:check-equal -32022 (%json-get error "code"))
      (han.test:check-equal "2099-01-01" (%json-get (%json-get error "data") "requested"))))
  (han.test:check-equal
   "2025-11-25"
   (%json-get (%initialize-result (%json-object (cons "protocolVersion" "2099-01-01")))
              "protocolVersion")))

(han.test:deftest test-mcp-cancel-and-json-ambiguity ()
  (han.test:check-false
   (handle-json-rpc-string
    "{\"jsonrpc\":\"2.0\",\"method\":\"notifications/cancelled\",\"params\":{\"requestId\":3}}"))
  (let ((result (handle-json-rpc-string
                 "{\"jsonrpc\":\"2.0\",\"id\":4,\"method\":\"ping\",\"params\":{\"k\":1,\"\\u006b\":2}}")))
    (han.test:check-equal -32700 (%json-get (%json-get (han.json:parse-json result) "error") "code"))))

(han.test:deftest test-mcp-app-help-text-and-structured-routing ()
  (let* ((reply (call-tool "taffish_get_help" (%json-object (cons "topic" "app"))))
         (text (%json-get (aref (%json-get reply "content") 0) "text")))
    (han.test:check-equal (%json-get (%json-get reply "structuredContent") "text") text)
    (han.test:check-true (search "provenanceSha256" text))
    (dolist (name '("taffish_get_app_interface" "taffish_plan_invocation"
                    "taffish_compile_app_invocation"))
      (han.test:check-true (search name text))
      (han.test:check-true (search name (%mode-instructions))))
    (han.test:check-true (search "kind=app" text))
    (han.test:check-true (search "structuredContent.ok" text))))

(han.test:deftest test-mcp-flow-quick-start ()
  (let* ((result (call-tool "taffish_get_help"
                            (%json-object (cons "topic" "flow") (cons "section" "Quick start"))))
         (data (%json-get result "structuredContent"))
         (text (%json-get data "text")))
    (han.test:check-true (search "::$1::" text))
    (han.test:check-true (search "taffish_compile_source" text))
    (han.test:check-false (search "## Flow project" text))
    (han.test:check-false (integerp (%json-get data "nextOffset")))))

(han.test:deftest test-mcp-native-repair-hints ()
  (dolist (slot '("$0" "$1"))
    (let* ((source (format nil "RUN~%<shell>~%echo ::~A::~%" slot))
           (args (%json-object (cons "source" source))))
      (dolist (name '("taffish_validate_source" "taffish_compile_source"))
        (let* ((r (call-tool name args))
               (problem (%json-get (%json-get r "structuredContent") "error"))
               (hint (%json-get problem "hint")))
          (han.test:check-true (search (format nil "Required positional argument ~A" slot)
                                       (%json-get problem "message")))
          (han.test:check-true (search "args" hint))
          (when (equal slot "$0") (han.test:check-false (search "$1" hint)))))))
  (han.test:check-false (%compiler-hint (make-condition 'simple-error :format-control "Cannot open a file."))))

(han.test:deftest test-mcp-native-location-without-hint ()
  (let* ((problem (make-condition 'taffish.core:taffish-error
                                  :message "Unclassified" :line 7 :column 2 :source-string "not echoed"))
         (result (%compiler-business-error problem))
         (text (%json-get (aref (%json-get result "content") 0) "text"))
         (err (%json-get (%json-get result "structuredContent") "error")))
    (han.test:check-equal "business-error" (%json-get err "kind"))
    (han.test:check-equal "Unclassified" (%json-get err "message"))
    (han.test:check-equal 7 (%json-get err "line"))
    (han.test:check-equal 2 (%json-get err "column"))
    (han.test:check-true (search "line 7, column 2" text))
    (han.test:check-false (search "not echoed" text))
    (dolist (key '("source_string" "hint"))
      (han.test:check-false (nth-value 1 (%json-get err key))))))

(han.test:deftest test-mcp-native-hints-independent-of-language ()
  (dolist (sample '(("ARGS~%<!(--/-n)name>~%RUN~%<shell>~%echo ::name::" "--name")
                    ("RUN~%<shell>~%echo OK~%RUN~%<shell>~%echo OK" "one RUN")))
    (let* ((input (%json-object (cons "source" (format nil (first sample)))))
           (english (taffish.i18n:with-language ("en") (call-tool "taffish_compile_source" input)))
           (chinese (taffish.i18n:with-language ("zh") (call-tool "taffish_compile_source" input)))
           (err (%json-get (%json-get english "structuredContent") "error")))
      (han.test:check-equal (%compact-json english) (%compact-json chinese))
      (han.test:check-true (search (second sample) (%json-get err "hint"))))))

(han.test:deftest test-mcp-compiler-page ()
  (let* ((shell "A中文B")
         (args (%json-object (cons "limit" 2)))
         (page (%shell-page shell args)))
    (han.test:check-equal "A中" (gethash "shellPart" page))
    (han.test:check-equal 8 (gethash "bytes" page))
    (setf (gethash "offset" args) (gethash "nextOffset" page))
    (han.test:check-error (error) (%shell-page shell args))
    (setf (gethash "shellSha256" args) (gethash "shellSha256" page))
    (han.test:check-error (error) (%shell-page "A中文C" args))
    (han.test:check-equal "文B" (gethash "shellPart" (%shell-page shell args)))
    (han.test:check-equal :null (gethash "nextOffset" (%shell-page shell args)))))

(han.test:deftest test-mcp-reference-default-visibility ()
  (dolist (topic '("flow" "project-spec" "arguments"))
    (let* ((args (%json-object (cons "topic" topic)))
           (page (gethash "structuredContent" (%call-reference-help args))))
      (han.test:check-true (<= (length (%compact-json page)) 4096))
      (han.test:check-equal (min (gethash "total" page) 3456) (length (gethash "text" page))))))
