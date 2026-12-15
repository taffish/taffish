(in-package :taffish.mcp)

;; The 2026-07-28 shape travels on each request. Keep the established
;; unversioned stdio shape for legacy clients, including their ping probes.
(defun %modern-request-p (method meta)
  (or (equal method "server/discover")
      (and (han.json:json-object-p meta)
           (some (lambda (key) (nth-value 1 (%json-get meta key)))
                 '("io.modelcontextprotocol/protocolVersion"
                   "io.modelcontextprotocol/clientCapabilities"
                   "io.modelcontextprotocol/clientInfo")))))

(defun %check-modern-request (id method meta)
  (let ((version (%json-get meta "io.modelcontextprotocol/protocolVersion"))
        (capabilities (%json-get meta "io.modelcontextprotocol/clientCapabilities"))
        (client (%json-get meta "io.modelcontextprotocol/clientInfo" :absent)))
    (cond
      ((not (and (stringp version) (han.json:json-object-p capabilities)
                 (or (eq client :absent)
                     (and (han.json:json-object-p client)
                          (stringp (%json-get client "name"))
                          (stringp (%json-get client "version"))))))
       (%json-rpc-error id -32602 "Expected protocolVersion and clientCapabilities in params._meta."))
      ((not (equal version *mcp-modern-version*))
       (%json-rpc-error id -32022 "Unsupported protocol version"
                        (%json-object (cons "supported" (%protocol-versions))
                                      (cons "requested" version))))
      ((equal method "initialize")
       (%json-rpc-error id -32601 "Use server/discover for per-request MCP versions.")))))

(defun %modern-result (method result)
  (han.json:set-json result "resultType" "complete")
  ;; Discovery and inventories vary with local permissions. Keep them private
  ;; and immediately stale, including when the client reuses a server name.
  (when (member method '("server/discover" "tools/list" "resources/list"
                         "resources/read" "prompts/list") :test #'equal)
    (han.json:set-json result "ttlMs" 0)
    (han.json:set-json result "cacheScope" "private"))
  (han.json:set-json result "_meta"
                     (%json-object (cons "io.modelcontextprotocol/serverInfo" (%protocol-info))))
  result)

(defun %listed-name-p (listing key name &optional (field "name"))
  (find name (%json-get listing key)
        :key (lambda (record) (%json-get record field)) :test #'equal))

(defun %handle-method (id method params modern)
  (let ((name (%json-get params "name"))
        (args (%json-get params "arguments" (%empty-result))))
    (flet ((reply (result)
             (%json-rpc-response id (if modern (%modern-result method result) result)))
           (invalid (reason) (%json-rpc-error id -32602 reason)))
      (cond
        ((equal method "initialize") (reply (%initialize-result params)))
        ((equal method "server/discover") (reply (%discovery-result)))
        ((equal method "ping") (reply (%empty-result)))
        ((equal method "tools/list") (reply (tools-list)))
        ((equal method "resources/list") (reply (resources-list)))
        ((equal method "prompts/list") (reply (prompts-list)))
        ((equal method "tools/call")
         (cond
           ((not (and (stringp name) (han.json:json-object-p args)))
            (invalid "Expected tool name and object arguments."))
           ((and modern (not (%listed-name-p (tools-list) "tools" name)))
            (invalid "Unknown tool."))
           (t (let ((*mcp-request-id* id))
                (reply (call-tool name args))))))
        ((equal method "resources/read")
         (let ((uri (%json-get params "uri")))
           (if (and (stringp uri)
                    (or (not modern) (%listed-name-p (resources-list) "resources" uri "uri")))
               (reply (read-resource uri))
               (invalid "Missing or unknown resource URI."))))
        ((equal method "prompts/get")
         (if (and (stringp name) (han.json:json-object-p args)
                  (or (not modern) (%listed-name-p (prompts-list) "prompts" name)))
             (reply (get-prompt name args))
             (invalid "Expected known prompt name and object arguments.")))
        (t (%json-rpc-error id -32601 (format nil "Method not found: ~A" method)))))))

(defun %handle-request (message &optional batch-p)
  (unless (and (han.json:json-object-p message)
               (equal (%json-get message "jsonrpc") "2.0")
               (stringp (%json-get message "method")))
    (return-from %handle-request
      (%json-rpc-error :null -32600 "Invalid Request")))
  (let* ((id (%json-id message))
         (method (%json-get message "method"))
         (params (%json-get message "params" (%empty-result)))
         (meta (when (han.json:json-object-p params)
                 (%json-get params "_meta" (%empty-result))))
         (modern (%modern-request-p method meta)))
    (cond
      ((not (%request-p message))
       ;; Never dispatch ordinary methods for notifications, even when the
       ;; sender supplies arguments for a write or execution tool.
       (when (and (equal method "notifications/cancelled")
                  (han.json:json-object-p params)
                  (typep (%json-get params "requestId") '(or string integer)))
         (%cancel-plan-request (%json-get params "requestId")))
       nil)
      ((not (typep id '(or string integer)))
       (%json-rpc-error :null -32600 "Expected integer or string request id."))
      ((not (and (han.json:json-object-p params) (han.json:json-object-p meta)))
       (%json-rpc-error id -32602 "Expected params and _meta to be objects."))
      ((and modern batch-p)
       (%json-rpc-error id -32600 "Modern requests cannot be batched."))
      (t
       (handler-case
           (or (and modern (%check-modern-request id method meta))
               (%handle-method id method params modern))
         (error (c)
           (%json-rpc-error id -32603 (format nil "Internal error: ~A" c))))))))

(defun handle-json-rpc-message (message)
  (cond
    ((not (han.json:json-array-p message)) (%handle-request message))
    ((zerop (length message)) (%json-rpc-error :null -32600 "Empty batch."))
    (t
     (let ((responses (loop for request across message
                            for response = (%handle-request request t)
                            when response collect response)))
       (and responses (coerce responses 'vector))))))

(defun %decode-request-line (line)
  (taf.core:with-interface-number-tokens
    (let ((message (handler-case (taf.core:parse-unique-json line)
                   (error ()
                     (return-from %decode-request-line
                       (%json-rpc-error :null -32700 "Invalid JSON or duplicate object key."))))))
      (handle-json-rpc-message message))))

(defun handle-json-rpc-string (string)
  (let ((response (%decode-request-line string)))
    (and response (%compact-json response))))

(defun %write-response (response)
  (when response
    (write-string (%compact-json response) *standard-output*)
    (write-char #\Newline *standard-output*)
    (finish-output *standard-output*)))

(defun run-stdio-server ()
  (let ((*mcp-startup-file* (%mcp-startup-file)))
    (unwind-protect
         (loop for line = (read-line *standard-input* nil nil)
               while line
               unless (string= line "")
                 do (%write-response (%decode-request-line line)))
      (%stop-plan-runs))))
