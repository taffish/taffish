(in-package :taffish.mcp)

;; Process configuration, never supplied through a tool argument. A typo must
;; not broaden the caller's rights to include the classic management tools.
(defun %mcp-mode ()
  (let ((value (or (han.host:getenv "TAFFISH_MCP_MODE") "classic")))
    (if (member value '("classic" "readonly" "execute") :test #'equal)
        value "readonly")))

(defun %mcp-read-only-p () (equal (%mcp-mode) "readonly"))

;; Capture file identity at stdio startup. Defer hashing large executables
;; until requested, and only associate a digest with the original file
;; while its device, inode, size, timestamps and other attributes agree.
(defvar *mcp-startup-file* nil)

(defun %mcp-startup-file ()
  (ignore-errors
    (let* ((raw (han.host:find-executable (first (han.host:argv t))))
           (path (and raw (han.path:absolute-pathname raw)))
           (info (and path (han.host:file-info path :follow-links t))))
      (when (eq (getf info :type) :regular)
        (list :path path :info info :sha256 nil)))))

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

(defun %mcp-runner-current-p ()
  ;; If the installation changed in place, argv and RUNNER may both
  ;; resolve to the new executable while the earlier server is still live.
  (let ((startup (getf *mcp-startup-file* :info))
        (runner (%mcp-worker-binary)))
    (and startup runner
         (equal startup (ignore-errors (han.host:file-info runner :follow-links t))))))

(defun %mcp-management-p () (equal (%mcp-mode) "classic"))

;; Discovery, annotations and direct (including legacy) calls share the same
;; classification. New tools need an explicit assignment before exposure.
(defun %mcp-tool-effect (name)
  (cond
    ((member name '("taffish_get_version" "taffish_get_help"
                    "taffish_validate_source" "taffish_validate_file"
                    "taffish_compile_source" "taffish_compile_file"
                    "taffish_summarize_source" "taffish_summarize_file"
                    "taffish_get_config" "taffish_get_config_paths"
                    "taffish_search_apps" "taffish_get_app_info" "taffish_resolve_app"
                    "taffish_inspect_app" "taffish_summarize_app_usage"
                    "taffish_compile_app_invocation" "taffish_get_app_interface"
                    "taffish_list_apps" "taffish_check_outdated"
                    "taffish_plan_install_all" "taffish_plan_upgrade" "taffish_plan_prune"
                    "taffish_plan_install" "taffish_plan_uninstall"
                    "taffish_locate_app" "taffish_list_history"
                    "taffish_check_project" "taffish_inspect_project"
                    "taffish_summarize_project_usage" "taffish_compile_project")
             :test #'equal) :read)
    ;; May inspect a container engine, even though nothing is launched.
    ((member name '("taffish_check_environment" "taffish_check_execution"
                    "taffish_plan_invocation") :test #'equal) :probe)
    ((equal name "taffish_create_project") :create)
    ((member name '("taffish_uninstall_app" "taffish_build_project") :test #'equal)
     :replace)
    ((member name '("taffish_update_index" "taffish_install_app") :test #'equal)
     :download)
    ((member name '("taffish_get_run_result" "taffish_get_plan_summary") :test #'equal)
     :inspect-run)
    ((equal name "taffish_request_run_review") :review)
    ((member name '("taffish_start_approved_run" "taffish_run_plan") :test #'equal)
     :launch)))

(defun %mcp-tool-allowed-p (name)
  (case (%mcp-tool-effect name)
    ((:read :probe) t)
    ((:create :replace :download) (%mcp-management-p))
    ((:inspect-run :review :launch) (%mcp-execution-enabled-p))))

(defvar *mcp-request-id* nil)
