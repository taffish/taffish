(in-package :taffish.mcp)

;; Process configuration, never supplied through a tool argument. A typo must
;; not broaden the caller's rights to include the classic management tools.
(defun %mcp-mode ()
  (let ((value (or (han.host:getenv "TAFFISH_MCP_MODE") "classic")))
    (if (member value '("classic" "readonly" "execute") :test #'equal)
        value "readonly")))

(defun %mcp-read-only-p () (equal (%mcp-mode) "readonly"))

(defun %mcp-worker-binary ()
  ;; Trusted launcher setting. Never accept programs from an MCP request.
  (let* ((path (han.host:getenv "TAFFISH_MCP_RUNNER"))
         (slash (and path (position #\/ path :from-end t)))
         (name (and slash (subseq path (1+ slash)))))
    (and name (char= #\/ (char path 0))
         (or (equal name "taffish-mcp") (eql 0 (search "taffish-mcp-" name)))
         (ignore-errors
           (let* ((info (han.host:file-info path :follow-links t))
                  (self (han.host:find-executable (first (han.host:argv t))))
                  (actual (han.host:file-info self :follow-links t)))
             (and (eq :regular (getf info :type))
                  (logtest #o111 (getf info :mode))
                  (= (getf info :device) (getf actual :device))
                  (= (getf info :inode) (getf actual :inode)) path))))))

(defun %mcp-execution-enabled-p ()
  (and (equal (%mcp-mode) "execute") (%mcp-worker-binary) t))

(defun %mcp-management-p () (equal (%mcp-mode) "classic"))

(defun %mcp-tool-allowed-p (name)
  (cond ((member name '("taffish_run_plan" "taffish_get_run_result") :test #'equal)
         (%mcp-execution-enabled-p))
        ((member name '("taffish_update_index" "taffish_install_app"
                        "taffish_uninstall_app" "taffish_create_project"
                        "taffish_build_project") :test #'equal)
         (%mcp-management-p))
        (t t)))

(defvar *mcp-request-id* nil)
