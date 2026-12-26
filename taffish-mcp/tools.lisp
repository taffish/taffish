(in-package :taffish.mcp)

;;;; ============================================================
;;;; taffish-mcp / tools.lisp
;;;; ============================================================

(defmacro %quietly (&body body)
  `(let ((*standard-output* (make-broadcast-stream)))
     ,@body))

(defun %schema-object (&rest properties)
  (%json-object
   (cons "type" "object")
   (cons "properties" (apply #'%json-object properties))))

(defun %schema-string (&optional description)
  (if description
      (%json-object (cons "type" "string") (cons "description" description))
      (%json-object (cons "type" "string"))))

(defun %schema-app-version (&optional (prefix ""))
  (%schema-string
   (concatenate 'string prefix
                "Omit for exact artifact. Include -rN. Prefix literal v twice (vv1.2.3-r1).")))

(defun %schema-container-backend ()
  (%schema-string
   "apptainer, podman or docker. Default from TAFFISH_CONTAINER_BACKEND."))

(defun %schema-integer (&optional description)
  (if description
      (%json-object (cons "type" "integer") (cons "description" description))
      (%json-object (cons "type" "integer"))))

(defun %schema-document-bytes (file)
  (%json-object
   (cons "type" "integer")
   (cons "minimum" 0)
   (cons "default" +default-document-bytes+)
   (cons "description"
         (format nil "~A UTF-8 limit. 0 returns byte count with empty text." file))))

(defun %schema-boolean (&optional description)
  (if description
      (%json-object (cons "type" "boolean") (cons "description" description))
      (%json-object (cons "type" "boolean"))))

(defun %schema-string-array (&optional description)
  (let ((schema (%json-object
                 (cons "type" "array")
                 (cons "items" (%json-object (cons "type" "string"))))))
    (when description
      (han.json:set-json schema "description" description))
    schema))

(defun %tool-schema (&key properties required)
  (let* ((schema (%schema-object
                  (cons "scope" (%schema-string "user or system"))))
         (fields (%json-get schema "properties")))
    ;; Match the mode check in call-tool. Keep the classic schema intact.
    (when (%mcp-management-p)
      (setf (gethash "userHome" fields) (%schema-string "Override TAFFISH user home.")
            (gethash "systemHome" fields) (%schema-string "Override TAFFISH system home.")))
    (dolist (pair properties)
      (han.json:set-json fields (car pair) (cdr pair)))
    (when required
      (han.json:set-json schema "required" (coerce required 'vector)))
    schema))

(defun %history-schema ()
  (let ((schema (%schema-object
                 (cons "scope" (%json-object (cons "type" "string") (cons "enum" #("user"))))
                 (cons "last" (%schema-integer "Number of latest events."))
                 (cons "id" (%schema-string "Filter by history id."))
                 (cons "pathOnly" (%schema-boolean "Return only the history file path.")))))
    (when (%mcp-management-p)
      (setf (gethash "userHome" (%json-get schema "properties"))
            (%schema-string "Override the user home containing logs/history.jsonl.")))
    schema))

(defun %tool-annotations (name)
  (let* ((effect (%mcp-tool-effect name))
         (read-p (case effect ((:read :probe :inspect-run) t))))
    ;; Hints describe the broadest effect, even if dryRun defaults to true.
    ;; New plans and interface cursors can evict older in-memory entries.
    (%json-object
     (cons "readOnlyHint" read-p)
     (cons "destructiveHint" (not (or read-p (member effect '(:create :review)))))
     (cons "openWorldHint" (case effect ((:probe :download :review :launch) t)))
     (cons "idempotentHint"
           (or (eq effect :review)
               (and read-p (not (member name '("taffish_get_app_interface"
                                               "taffish_plan_invocation") :test #'equal))))))))

(defun %tool (name title description input-schema)
  (%json-object
   (cons "name" name)
   (cons "title" title)
   (cons "description" description)
   (cons "inputSchema" input-schema)
   (cons "annotations" (%tool-annotations name))))

(defun %package-schema (install-p preview-p)
  (let ((schema
          (%tool-schema
           :properties
           (append
            (list (cons "target" (%schema-string "One name instead of targets."))
                  (cons "targets" (%schema-string-array "Names instead of target."))
                  (cons "version" (%schema-app-version "Single target only. "))
                  (cons "force" (%schema-boolean
                                 (if install-p "Allow replacement of existing install paths."
                                     "Allow missing targets. Multiple matches still require an exact choice."))))
            (when install-p
              (list (cons "installDependencies" (%schema-boolean "Include dependencies. Default true."))))
            (unless preview-p
              (list (cons "dryRun" (%schema-boolean "Plan only without writing. Default true."))))))))
    (when preview-p (setf (gethash "additionalProperties" schema) nil))
    schema))

(defun %classic-tools-list ()
  (%json-object
   (cons "tools"
         (%json-array
          (%tool "taffish_get_version"
                 "Get TAFFISH Version"
                 "Connection mode, workspace, homes and versions. Check execution readiness separately."
                 (%tool-schema :properties
                               (list (cons "includeIdentity"
                                           (%schema-boolean "Read local MCP file and scope-specific installer receipt digests. Default false.")))))
          (%tool "taffish_get_help"
                 "Get TAFFISH MCP Help"
                 "TAF syntax: topic=flow, section=Quick start. Forward blocks: Parent And Child Flows. Containers: containers. For help-v1 defaults use app. CLI lookup: hub. Headings: reference."
                 (%tool-schema
                  :properties (list (cons "topic" (%schema-string "Topic: reference, language, arguments, flow, project-spec, shell, containers, mcp, tools, compiler, hub, app, project or safety."))
                                    (cons "section" (%schema-string "Reference heading substring."))
                                    (cons "offset" (%schema-integer "Character offset."))
                                    (cons "limit" (%schema-integer "1..8192 characters, default 3456. Continue at nextOffset.")))))
          (%tool "taffish_validate_source"
                 "Validate TAF Source"
                 "Check TAF without running. Read structuredContent.ok and error even if isError=false."
                 (%tool-schema
                  :properties (list (cons "source" (%schema-string "TAF lines: optional ARGS, RUN, then <shell> or <taffish>."))
                                    (cons "args" (%schema-string-array "Sample argv without command. Omit for none."))
                                    (cons "containerBackend" (%schema-container-backend)))
                  :required '("source")))
          (%tool "taffish_compile_source"
                 "Compile TAF Source"
                 "Preview TAF without running. Check shell and summary.flow.steps against the request. Return the TAF source for drafts. On error read error.hint and recheck."
                 (%tool-schema
                  :properties (list (cons "source" (%schema-string "TAF lines: optional ARGS, RUN, then <shell> or <taffish>."))
                                    (cons "args" (%schema-string-array "Sample argv without command. Omit for none."))
                                    (cons "offset" (%schema-integer "Character offset for shellPart. Copy nextOffset."))
                                    (cons "limit" (%schema-integer "1..8192 chars. For paged preview only, omit for full shell and summary."))
                                    (cons "shellSha256" (%schema-string "Required after page one. Never execute a fragment."))
                                    (cons "containerBackend" (%schema-container-backend)))
                  :required '("source")))
          (%tool "taffish_summarize_source"
                 "Summarize TAF Source"
                 "Trace inline steps, args, streams and redirects in TAF text. step selects child help only. No execution."
                 (%tool-schema
                  :properties (list (cons "source" (%schema-string "TAF lines: optional ARGS, RUN, then <shell> or <taffish>."))
                                    (cons "step" (%schema-integer "One-based occurrence."))
                                    (cons "scope" (%schema-string "Child scope: user or system."))
                                    (cons "entry" (%schema-string "Child #entry."))
                                    (cons "scenario" (%schema-string "Child scenario.")))
                  :required '("source")))
          (%tool "taffish_validate_file"
                 "Validate TAF File"
                 "Check a .taf file without running. Read structuredContent.ok and error even if isError=false."
                 (%tool-schema
                  :properties (list (cons "path" (%schema-string "Local .taf file."))
                                    (cons "args" (%schema-string-array "Sample argv without command. Omit for none."))
                                    (cons "containerBackend" (%schema-container-backend)))
                  :required '("path")))
          (%tool "taffish_compile_file"
                 "Compile TAF File"
                 "Preview shell for a local .taf file without running it."
                 (%tool-schema
                  :properties (list (cons "path" (%schema-string "Local .taf file."))
                                    (cons "args" (%schema-string-array "Sample argv without command. Omit for none."))
                                    (cons "offset" (%schema-integer "Character offset for shellPart. Copy nextOffset."))
                                    (cons "limit" (%schema-integer "1..8192 chars. For paged preview only, omit for full shell and summary."))
                                    (cons "shellSha256" (%schema-string "Required after page one. Never execute a fragment."))
                                    (cons "containerBackend" (%schema-container-backend)))
                  :required '("path")))
          (%tool "taffish_summarize_file"
                 "Summarize TAF File"
                 "Trace static steps, arguments, streams and redirects in a .taf file. step for child help only. No execution."
                 (%tool-schema
                  :properties (list (cons "path" (%schema-string "TAF file."))
                                    (cons "step" (%schema-integer "One-based occurrence."))
                                    (cons "scope" (%schema-string "Child scope: user or system."))
                                    (cons "entry" (%schema-string "Child #entry."))
                                    (cons "scenario" (%schema-string "Child scenario.")))
                  :required '("path")))
          (%tool "taffish_check_environment"
                 "Check TAFFISH Environment"
                 "Local read-only diagnostics. Choose environment (default), index or hub (installed files). Distinguish missing evidence and shortcut warnings from damage. Never repairs or runs Apps."
                 (%tool-schema :properties
                               (list (cons "check" (%json-object (cons "type" "string")
                                                                 (cons "enum" #("environment" "index" "hub"))))
                                     (cons "targets" (%schema-string-array "hub only. Installed names or commands. Omit for all.")))))
          (%tool "taffish_get_config"
                 "Get TAFFISH Config"
                 "Return effective TAFFISH runtime configuration. Read-only."
                 (%tool-schema))
          (%tool "taffish_get_config_paths"
                 "Get TAFFISH Config Paths"
                 "Return TAFFISH config file paths. Read-only."
                 (%tool-schema))
          (%tool "taffish_update_index"
                 "Update TAFFISH Index"
                 "With authorization, fetch and store the local App Index and origin. Optional Catalog v2 sync caches only catalog.json. No interface ZIP download, activation or repair."
                 (%tool-schema
                  :properties (list (cons "url" (%schema-string "Override index URL."))
                                    (cons "syncInterfaceCatalog" (%schema-boolean "Also verify and cache the small Catalog v2 manifest. Default false. Both modes record the Index origin. No App archives are fetched or activated.")))))
          (%tool "taffish_search_apps"
                 "Search TAFFISH Apps"
                 "Discover Apps in the local Index. Start with compact=true. Pick a match or change keywords after a miss. Index hits do not prove installation."
                 (%tool-schema
                  :properties (list (cons "query" (%schema-string "Name or keywords (all terms)."))
                                    (cons "compact" (%schema-boolean "Summaries. Omit for full records."))
                                    (cons "offset" (%json-object (cons "type" "integer")
                                                                 (cons "minimum" 0)
                                                                 (cons "description" "Repeat nextOffset with the same query.")))
                                    (cons "limit" (%schema-integer "Page size. Default 5 compact, 20 full.")))
                  :required '("query")))
          (%tool "taffish_get_app_info"
                 "Get TAFFISH App Info"
                 "Index only. Compare version_id with latest. For an upstream version use taf info PACKAGE UPSTREAM or pick the largest numeric -rN among exact upstream matches in versions."
                 (%tool-schema
                  :properties (list (cons "target" (%schema-string "Name, command or artifact."))
                                    (cons "version" (%schema-app-version))
                                    (cons "compact" (%schema-boolean "Start here for versions and meta.keywords. If absent or for the image, omit compact for the full record.")))
                  :required '("target")))
          (%tool "taffish_resolve_app"
                 "Resolve TAFFISH App"
                 "Resolve name, alias or artifact. Specify a version if ambiguous. Uninstalled releases give Index evidence only."
                 (%tool-schema
                  :properties (list (cons "target" (%schema-string "Name, command or artifact."))
                                    (cons "version" (%schema-app-version)))
                  :required '("target")))
          (%tool "taffish_inspect_app"
                 "Inspect TAFFISH App"
                 "Inspect the local Index and installed manifest, declared main file, help and trust metadata. Check trust.source_commit_verified before attributing a commit to this installation. Read-only."
                 (%tool-schema
                  :properties (list (cons "target" (%schema-string "Name, command or artifact."))
                                    (cons "version" (%schema-app-version))
                                    (cons "includeHelp" (%schema-boolean "docs/help.md, default true."))
                                    (cons "includeSource" (%schema-boolean "Main source, default false."))
                                    (cons "helpMaxBytes" (%schema-document-bytes "docs/help.md")))
                  :required '("target")))
          (%tool "taffish_summarize_app_usage"
                 "Summarize TAFFISH App Usage"
                 "Read wrapper args and help even without Interface. Check main_analysis.status. For option rules use taffish_get_app_interface."
                 (%tool-schema
                  :properties (list (cons "target" (%schema-string "Name, command or artifact."))
                                    (cons "version" (%schema-app-version))
                                    (cons "includeHelp" (%schema-boolean "docs/help.md, default true."))
                                    (cons "helpMaxBytes" (%schema-document-bytes "docs/help.md")))
                  :required '("target")))
          (%tool "taffish_compile_app_invocation"
                 "Compile TAFFISH App Invocation"
                 "Preview installed wrapper from raw argv even without Interface. Needs Index and source. TAF binding only, no option validation or execution."
                 (%tool-schema
                  :properties (list (cons "target" (%schema-string "Name, command or artifact."))
                                    (cons "version" (%schema-app-version))
                                    (cons "args" (%schema-string-array "Raw argv after launcher processing. Omit the launcher and its -- or --compile. Keep the actual program, subcommand, tool -- and any literal quotes needed by the next shell."))
                                    (cons "containerBackend" (%schema-container-backend)))
                  :required '("target")))
          (%tool "taffish_list_apps"
                 "List TAFFISH Apps"
                 "Inventory installed versions or local Index entries. Start with compact=true. Use taffish_search_apps for keywords."
                 (%tool-schema
                  :properties (list (cons "mode" (%schema-string "local/installed (default) or online/index."))
                                    (cons "compact" (%schema-boolean "Short rows. Omit for full items."))
                                    (cons "offset" (%json-object (cons "type" "integer")
                                                                 (cons "minimum" 0)
                                                                 (cons "description" "Start at 0. Repeat nextOffset with the same mode and scope.")))
                                    (cons "limit" (%schema-integer "Page size. Default 5 compact, all full.")))))
          (%tool "taffish_check_outdated"
                 "Check Outdated TAFFISH Apps"
                 "Compare software in items and each installed release in interfaces. Check active, recommended, cached and requires_fetch separately. Read-only."
                 (%tool-schema
                  :properties (list (cons "target" (%schema-string "Optional single app or command."))
                                    (cons "targets" (%schema-string-array "Optional apps or commands."))
                                    (cons "kind" (%schema-string "Filter: tool, flow, or all. Default all.")))))
          (%tool "taffish_plan_install_all"
                 "Plan Install All TAFFISH Apps"
                 "Preview software and items[].interface for selected new installations. Check needs_fetch_p for a pending Catalog ZIP. No downloads or writes."
                 (%tool-schema
                  :properties (list (cons "kind" (%schema-string "Filter: tool, flow, or all. Default all."))
                                    (cons "pruneOld" (%schema-boolean "Request safe pruning after install. Requires a valid installed index latest; protects private/newer versions. Dry-run never deletes.")))))
          (%tool "taffish_plan_upgrade"
                 "Plan TAFFISH Upgrade"
                 "Preview software upgrades and their interface selections. interfaces lists existing releases separately. No downloads, activation or installation."
                 (%tool-schema
                  :properties (list (cons "target" (%schema-string "Optional single app or command."))
                                    (cons "targets" (%schema-string-array "Optional apps or commands."))
                                    (cons "kind" (%schema-string "Filter: tool, flow, or all. Default all."))
                                    (cons "pruneOld" (%schema-boolean "Plan pruning old versions after upgrade. Does not delete.")))))
          (%tool "taffish_plan_prune"
                 "Plan TAFFISH Prune"
                 "Plan removal of older same-source app versions, retaining a valid installed index latest. Missing targets and private/newer versions are protected. Dry-run only; does not delete files."
                 (%tool-schema
                  :properties (list (cons "target" (%schema-string "Optional single app or command."))
                                    (cons "targets" (%schema-string-array "Optional apps or commands."))
                                    (cons "kind" (%schema-string "Filter: tool, flow, or all. Default all.")))))
          (%tool "taffish_locate_app"
                 "Locate TAFFISH App"
                 "Verify local paths and active interface without an Index. Select an exact installed release."
                 (%tool-schema
                  :properties (list (cons "target" (%schema-string "Name, command or artifact."))
                                    (cons "version" (%schema-app-version)))
                  :required '("target")))
          (%tool "taffish_list_history"
                 "List TAFFISH History"
                 "User's private history including system Apps. No system log, scope filter or clearing."
                 (%history-schema))
          (%tool "taffish_plan_install"
                 "Preview TAFFISH App Installation"
                 "Plan specific apps from the local Index. Review scope, dependencies, replacement risk and results[].interface. needs_fetch_p indicates a pending Catalog ZIP. No downloads or writes."
                 (%package-schema t t))
          (%tool "taffish_plan_uninstall"
                 "Preview TAFFISH App Removal"
                 "Plan removal of specific local apps or commands. Inspect exact targets and paths. No changes."
                 (%package-schema nil t))
          (%tool "taffish_install_app"
                 "Install TAFFISH App"
                 "Defaults to dryRun=true. With authorization, dryRun=false may fetch apps, dependencies and selected interface ZIPs, write caches and activate verified descriptions. Force may replace files. Prefer taffish_plan_install for previews."
                 (%package-schema t nil))
          (%tool "taffish_uninstall_app"
                 "Uninstall TAFFISH App"
                 "Defaults to dryRun=true. With authorization, dryRun=false deletes local installations and updates aliases. Prefer taffish_plan_uninstall for previews."
                 (%package-schema nil nil))
          (%tool "taffish_create_project"
                 "Create TAFFISH Project"
                 "Create a new TAFFISH app project in the current working directory. Writes files."
                 (%tool-schema
                  :properties (list (cons "name" (%schema-string "Project/app name."))
                                    (cons "kind" (%schema-string "tool or flow."))
                                    (cons "version" (%schema-string "Project version."))
                                    (cons "release" (%schema-integer "Project release number."))
                                    (cons "license" (%schema-string "License id."))
                                    (cons "repo" (%schema-string "Git repository URL. Local projects can use GitLab or other Git hosts. The taf publish command requires GitHub."))
                                    (cons "image" (%schema-string "Container image URL."))
                                    (cons "docker" (%schema-boolean "Create Dockerfile."))
                                    (cons "actions" (%schema-boolean "Create GitHub Actions image workflow.")))
                  :required '("name")))
          (%tool "taffish_check_project"
                 "Check TAFFISH Project"
                 "Check the current TAFFISH app project, including smoke metadata validation for containerized projects. Read-only."
                 (%tool-schema
                  :properties (list (cons "startDir" (%schema-string "Project directory.")))))
          (%tool "taffish_inspect_project"
                 "Inspect TAFFISH Project"
                 "Inspect the manifest, entry summary, docs/help.md, release.md, artifacts, smoke and trust metadata. Check project.ok before treating paths.main_file as the declared entry. Read-only."
                 (%tool-schema
                  :properties (list (cons "startDir" (%schema-string "Project directory."))
                                    (cons "includeHelp" (%schema-boolean "docs/help.md, default true."))
                                    (cons "includeSource" (%schema-boolean "Main source, default false."))
                                    (cons "includeRelease" (%schema-boolean "release.md, default true."))
                                    (cons "helpMaxBytes" (%schema-document-bytes "docs/help.md"))
                                    (cons "releaseMaxBytes" (%schema-document-bytes "release.md")))))
          (%tool "taffish_summarize_project_usage"
                 "Summarize TAFFISH Project Usage"
                 "Read project command, args, help, containers, smoke, trust and dependencies. Check main_analysis.status before using arguments. Read-only."
                 (%tool-schema
                  :properties (list (cons "startDir" (%schema-string "Project directory."))
                                    (cons "includeHelp" (%schema-boolean "docs/help.md, default true."))
                                    (cons "helpMaxBytes" (%schema-document-bytes "docs/help.md")))))
          (%tool "taffish_compile_project"
                 "Compile TAFFISH Project"
                 "Preview project shell without running."
                 (%tool-schema
                  :properties (list (cons "startDir" (%schema-string "Project directory."))
                                    (cons "args" (%schema-string-array "Runtime arguments passed to the taf script."))
                                    (cons "containerBackend" (%schema-container-backend)))))
          (%tool "taffish_build_project"
                 "Build TAFFISH Project Wrapper"
                 "Ask before writing the wrapper and snapshot to target/. For a Flow, stop unless the user also permits editing taffish.toml. The build may rewrite [dependencies] and remove stale entries even on a cache hit. No project execution or image build."
                 (%tool-schema
                  :properties (list (cons "startDir" (%schema-string "Project directory.")))))))))

(defun tools-list ()
  (let ((available (concatenate 'vector
                                (%json-get (%classic-tools-list) "tools")
                                (vector (%interface-tool))
                                (%invocation-tools))))
    (%json-object
     (cons "tools" (remove-if-not (lambda (tool) (%mcp-tool-allowed-p (%json-get tool "name")))
                                  available)))))

(defun %mcp-scope (arguments)
  (let ((scope (%json-string arguments "scope" "user")))
    (cond
      ((string-equal scope "user") :user)
      ((string-equal scope "system") :system)
      (t (error "scope must be user or system, got: ~S" scope)))))

(defun %package-target-specs (arguments)
  ;; Validate the whole selection before either a preview or a write reaches Core.
  (flet ((nonblank (s)
           (and (stringp s)
                (plusp (length (string-trim '(#\Space #\Tab #\Newline #\Return) s))))))
    (when (and (nth-value 1 (gethash "target" arguments))
               (nth-value 1 (gethash "targets" arguments)))
      (error "Specify either target or targets, never both."))
    (let* ((batch (gethash "targets" arguments))
           (targets (cond ((han.json:json-array-p batch) (coerce batch 'list))
                          ;; Preserve older clients that send one string in targets.
                          ((stringp batch) (list batch))
                          (t (list (gethash "target" arguments))))))
      (unless (and targets (every #'nonblank targets))
        (error "Supply a nonblank target or a nonempty targets array of nonblank app or command names."))
      (multiple-value-bind (version supplied-p) (gethash "version" arguments)
        (cond ((not supplied-p) targets)
              ((cdr targets)
               (error "version requires exactly one target. Omit version or request each version separately."))
              ((not (nonblank version)) (error "version must be a nonblank string."))
              (t (list (list :query (first targets) :version-id version))))))))

(defun %mcp-optional-targets (arguments)
  (let ((targets (%json-string-array-or-single arguments "targets"))
        (target (%json-string arguments "target")))
    (or targets
        (and target (list target)))))

(defun %mcp-kind (arguments)
  (or (%json-string arguments "kind") "all"))

(defun %mcp-receipt-digest (bytes scope)
  ;; The installer emits a flat format-1 receipt. Read only its declared
  ;; MCP checksum. Never treat a local declaration as authentication.
  (let ((fields (make-hash-table :test #'equal)))
    (with-input-from-string (in (taf.core:decode-utf8-octets bytes))
      (loop for line = (read-line in nil nil) while line
            for separator = (search " = " line)
            for key = (and separator (subseq line 0 separator))
            do (unless (and key (plusp (length key)) (not (gethash key fields)))
                 (return-from %mcp-receipt-digest nil))
               (setf (gethash key fields) (subseq line (+ separator 3)))))
    (let ((declared (gethash "taffish_mcp_sha256" fields)))
      (when (and (equal (gethash "format_version" fields) "1")
                 (equal (gethash "scope" fields) (format nil "\"~A\"" scope))
                 declared (= (length declared) 66)
                 (char= (char declared 0) #\") (char= (char declared 65) #\")
                 (every (lambda (c) (find c "0123456789abcdef")) (subseq declared 1 65)))
        (subseq declared 1 65)))))

(defun %mcp-identity (home scope)
  (let* ((start *mcp-startup-file*)
         (path (getf start :path))
         (receipt (and home
                       (ignore-errors
                         (han.host:read-regular-file-octets
                          (han.path:join-path home "install-receipt.toml") :max-bytes 65536)))))
    (multiple-value-bind (bytes info)
        (and path (ignore-errors
                    (han.host:read-regular-file-octets (truename path)
                                                       :max-bytes (* 128 1024 1024))))
      (let* ((disk (and bytes (han.digest:sha256-octets bytes)))
             (unchanged (and bytes (equal info (getf start :info)))))
        (when (and unchanged (not (getf start :sha256)))
          (setf (getf start :sha256) disk))
        (list :executable (or path :null)
              :startup-file-unchanged (if bytes unchanged :null)
              :startup-sha256 (or (getf start :sha256) :null)
              :disk-sha256 (or disk :null)
              :same-bytes (if (and disk (getf start :sha256))
                              (equal disk (getf start :sha256)) :null)
              :receipt-sha256 (if receipt (han.digest:sha256-octets receipt) :null)
              :receipt-mcp-sha256
              (or (and receipt (ignore-errors (%mcp-receipt-digest receipt scope))) :null))))))

(defun %mcp-connection-info (arguments)
  (let* ((user (%json-string arguments "userHome"))
         (system (%json-string arguments "systemHome"))
         (scope (%mcp-scope arguments))
         (user-root (ignore-errors
                      (han.path:absolute-pathname (taf.core::%taffish-user-home user))))
         (system-root (ignore-errors
                        (han.path:absolute-pathname (taf.core::%taffish-system-home system)))))
    (append
     (list :connection (list :workspace (or (ignore-errors (%compiler-work-dir)) :null)
                             :scope scope :home-override (and (or user system) t)
                             :user-home (or user-root :null)
                             :system-home (or system-root :null)))
     (when (eq (%json-bool arguments "includeIdentity") t)
       (list :identity (%mcp-identity (if (eq scope :user) user-root system-root)
                                      (%keyword-json-string scope)))))))

(defun %call-get-version (arguments)
  (%tool-success
   "TAFFISH version metadata."
   (append
    (%mcp-connection-info arguments)
    (list :taffish-mcp *taffish-mcp-version*
         :taf taf.cli:*taf-version*
         :taffish taffish.cli:*taffish-version*
         :mcp-protocol *mcp-default-protocol-version*
         :supported-protocols (%protocol-versions)
         :mode (%mcp-mode)
         :management-enabled (%mcp-management-p)
         :execution-enabled (%mcp-execution-enabled-p)
         :features (append (when (%mcp-management-p)
                             '("hub_safe_install_dry_run" "project_build_no_image"))
                           (when (%mcp-execution-enabled-p)
                             '("reviewed_invocation" "run_receipt" "plan_summary" "separate_review_start"))
                           '("offline_reference" "app_interface" "invocation_plan"
                     "execution_check" "connection_identity" "package_preview"
                     "compiler_source"
                     "compiler_file"
                     "app_resolve"
                     "app_inspect"
                     "app_usage"
                     "app_invocation_compile"
                     "hub_read"
                     "hub_outdated"
                     "hub_upgrade_plan"
                     "hub_install_all_plan"
                     "hub_prune_plan"
                     "project_check"
                     "project_inspect"
                     "project_usage"
                     "project_compile"
                     "smoke_metadata"
                     "trust_metadata"
                     "resources"
                     "prompts"))
         :not-exposed '("taf_run"
                        "taf_publish"
                        "container_image_build")))))

(defun %help-topic-uri (topic)
  (cond
    ((or (null topic) (string-equal topic "mcp"))
     "taffish://mcp/help")
    ((string-equal topic "tools")
     "taffish://mcp/tool-groups")
    ((string-equal topic "compiler")
     "taffish://compiler/help")
    ((string-equal topic "hub")
     "taffish://hub/install-model")
    ((string-equal topic "app")
     "taffish://mcp/app-inspection-model")
    ((string-equal topic "project")
     "taffish://mcp/project-inspection-model")
    ((string-equal topic "safety")
     "taffish://mcp/safety")
    (t
     (error "Unknown help topic: ~A. Use mcp, tools, compiler, hub, app, project, safety or reference for more topics."
            topic))))

(defun %resource-first-text (resource-result)
  (let* ((contents (han.json:get-json resource-result "contents"))
         (first (and (han.json:json-array-p contents)
                     (> (length contents) 0)
                     (aref contents 0))))
    (or (and first (han.json:get-json first "text"))
        "")))

(defun %call-get-help (arguments)
  (let* ((topic (%json-string arguments "topic" "mcp"))
         (uri (if (%reference-topic-p topic)
                  (return-from %call-get-help (%call-reference-help arguments))
                  (%help-topic-uri topic)))
         (text (%resource-first-text (read-resource uri))))
    (%tool-success
     text
     (list :topic topic
           :uri uri
           :text text))))

(defun %call-doctor-check (arguments)
  (let ((result (taf.core:system-doctor :scope (%mcp-scope arguments)
                                        :check (or (%json-string arguments "check") "environment")
                                        :targets (%json-string-array-or-single arguments "targets")
                                        :user-home (%json-string arguments "userHome")
                                        :system-home (%json-string arguments "systemHome")
                                        :init-p nil
                                        :verbose nil)))
    (%tool-success (format nil "TAFFISH doctor status: ~A"
                           (getf result :status))
                   (append result
                           (list :taffish-container-backend
                                 (han.host:getenv "TAFFISH_CONTAINER_BACKEND"))))))

(defun %call-config-get (arguments)
  (let ((result (taf.core:system-config :scope (%mcp-scope arguments)
                                        :user-home (%json-string arguments "userHome")
                                        :system-home (%json-string arguments "systemHome")
                                        :verbose nil)))
    (%tool-success "TAFFISH effective config." result)))

(defun %call-config-path (arguments)
  (let ((result (taf.core:system-config-path :scope (%mcp-scope arguments)
                                             :user-home (%json-string arguments "userHome")
                                             :system-home (%json-string arguments "systemHome")
                                             :verbose nil)))
    (%tool-success "TAFFISH config paths." result)))

(defun %call-update-index (arguments)
  (let ((sync (%json-get arguments "syncInterfaceCatalog" nil)))
    (unless (typep sync 'boolean)
      (error "syncInterfaceCatalog must be a boolean."))
    (let ((result (taf.core:hub-update :scope (%mcp-scope arguments)
                                     :sync-interface-catalog sync
                                     :user-home (%json-string arguments "userHome")
                                     :system-home (%json-string arguments "systemHome")
                                     :index-url (%json-string arguments "url")
                                     :verbose nil)))
    (%tool-success (format nil "Updated TAFFISH index from ~A."
                           (getf result :source))
                   result))))

(defun %package-boolean (arguments key default)
  (let ((value (%json-get arguments key default)))
    (unless (typep value 'boolean)
      (error "~A must be a JSON boolean." key))
    value))

(defun %compact-search-match (match)
  ;; Project only the selected release. Never shorten identity fields.
  (let* ((meta (%json-get (getf match :record) "meta"))
         (summary (and (han.json:json-object-p meta) (%json-get meta "summary"))))
    (list :name (getf match :name)
          :version-id (or (getf match :version-id) :null)
          :kind (or (getf match :kind) :null)
          :command (or (getf match :command) :null)
          :matched-fields (coerce (getf match :matched-fields) 'vector)
          :summary (cond ((not (stringp summary)) :null)
                         ((> (length summary) 160)
                          (concatenate 'string (subseq summary 0 159) "…"))
                         (t summary)))))

(defun %compact-search-page (result offset)
  (let* ((rows (map 'vector #'%compact-search-match (getf result :matches)))
         (end (+ offset (length rows)))
         (total (getf result :total)))
    (%json-object
     (cons "query" (getf result :query))
     (cons "scope" (%keyword-json-string (getf result :scope)))
     (cons "total" total)
     (cons "limit" (getf result :limit))
     (cons "offset" offset)
     (cons "nextOffset" (if (< end total) end :null))
     (cons "matches" (%mcp-json-value rows)))))

(defun %call-search-apps (arguments)
  (let* ((compact (%package-boolean arguments "compact" nil))
         (offset (%json-get arguments "offset" 0))
         (limit (if compact (%json-get arguments "limit" 5)
                    (%json-int arguments "limit" 20))))
    (unless (typep offset '(integer 0 *))
      (error "offset must be a non-negative integer."))
    (when (and compact (not (typep limit '(integer 1 *))))
      (error "Compact search limit must be a positive integer."))
    (let* ((result (taf.core:hub-search :query (%json-string arguments "query")
                                       :scope (%mcp-scope arguments)
                                       :user-home (%json-string arguments "userHome")
                                       :system-home (%json-string arguments "systemHome")
                                       :limit limit :offset offset :verbose nil))
           (total (getf result :total)))
      (if compact
          (let ((page (%compact-search-page result offset)))
            (%tool-success (%compact-json page) page))
          (%tool-success (format nil "Found ~A matching TAFFISH app(s)." total)
                         result)))))

(defun %compact-info-keywords (record)
  ;; Return the entire list or leave membership unknown. A prefix cannot prove absence.
  (let ((words (%json-get (%json-get record "meta") "keywords")))
    (when (and (han.json:json-array-p words) (every #'stringp words)
               (<= (%utf8-byte-length (%compact-json words)) 1024))
      words)))

(defun %call-get-app-info (arguments)
  (let* ((compact (%package-boolean arguments "compact" nil))
         (result (taf.core:hub-info :query (%json-string arguments "target")
                                    :version-id (%json-string arguments "version")
                                    :scope (%mcp-scope arguments)
                                    :user-home (%json-string arguments "userHome")
                                    :system-home (%json-string arguments "systemHome")
                                    :verbose nil)))
    (if compact
        (let ((data (taf.core::%hub-info-output result t))
              (words (%compact-info-keywords (getf result :record))))
          (setf (gethash "scope" data) (%keyword-json-string (getf result :scope)))
          (when words
            (setf (gethash "meta" data) (%json-object (cons "keywords" words))))
          (%tool-success (%compact-json data) data))
        (%tool-success (format nil "Resolved TAFFISH target ~A." (getf result :query))
                       result))))

(defun %compact-list-item (item mode)
  (append (list :name (getf item :name)
                :command-name (or (getf item :command-name) :null)
                :kind (or (getf item :kind) :null))
          (if (eq mode :online)
              (list :latest-version-id (or (getf item :latest-version-id) :null))
              (list :version-id (getf item :version-id)
                    :artifact-name (getf item :artifact-name)
                    :launcher-exists-p (getf item :launcher-exists-p)))))

(defun %list-apps-page (result offset limit compact)
  ;; HUB-LIST already orders all rows before limiting them. Page that order.
  (let* ((total (getf result :total))
         (mode (getf result :mode))
         (end (if limit (min total (+ offset limit)) total))
         (items (subseq (getf result :items) (min offset total) end))
         (rows (if compact
                   (map 'vector (lambda (row) (%compact-list-item row mode)) items)
                   (coerce items 'vector)))
         (page (%mcp-json-value
                (list :mode mode :scope (getf result :scope) :total total
                      :offset offset :limit (or limit :null) :items rows))))
    (unless compact
      (setf (gethash "home" page) (getf result :home)
            (gethash "index_file" page) (getf result :index-file)))
    (setf (gethash "nextOffset" page) (if (< end total) end :null))
    page))

(defun %call-list-apps (arguments)
  (let* ((compact (%package-boolean arguments "compact" nil))
         (paged (or compact (nth-value 1 (gethash "offset" arguments))))
         (offset (%json-get arguments "offset" 0))
         (limit (if paged (%json-get arguments "limit" (and compact 5))
                    (%json-int arguments "limit" nil))))
    (unless (typep offset '(integer 0 *))
      (error "offset must be a non-negative integer."))
    (when (and paged (or compact (nth-value 1 (gethash "limit" arguments)))
               (not (typep limit '(integer 1 *))))
      (error "Page limit must be a positive integer."))
    (let ((result (taf.core:hub-list :mode (or (%json-string arguments "mode") "local")
                                     :scope (%mcp-scope arguments)
                                     :user-home (%json-string arguments "userHome")
                                     :system-home (%json-string arguments "systemHome")
                                     :limit (unless paged limit)
                                     :verbose nil)))
      (if paged
          (let ((page (%list-apps-page result offset limit compact)))
            (%tool-success (%compact-json page) page))
          (%tool-success (format nil "Listed ~A TAFFISH app(s)." (length (getf result :items)))
                         result)))))

(defun %call-check-outdated (arguments)
  (let ((result (taf.core:hub-outdated
                 :targets (%mcp-optional-targets arguments)
                 :scope (%mcp-scope arguments)
                 :user-home (%json-string arguments "userHome")
                 :system-home (%json-string arguments "systemHome")
                 :kind (%mcp-kind arguments)
                 :verbose nil)))
    (setf (getf result :interfaces) (taf.core::%hub-diagnostic-json-value (getf result :interfaces)))
    (%tool-success
     (format nil "Found ~A software update(s). Check interfaces separately for every installed release."
             (getf (getf result :summary) :outdated))
     (append (list :ok t) result))))

(defun %call-plan-install-all (arguments)
  (let ((result (taf.core:hub-install-all
                 :scope (%mcp-scope arguments)
                 :user-home (%json-string arguments "userHome")
                 :system-home (%json-string arguments "systemHome")
                 :kind (%mcp-kind arguments)
                 :dry-run-p t
                 :yes-p nil
                 :prune-old-p (%json-bool arguments "pruneOld" nil)
                 :verbose nil)))
    (%tool-success
     (format nil "Planned install-all for ~A TAFFISH app(s)."
             (getf (getf result :summary) :total))
     (append (list :ok t) result))))

(defun %call-plan-upgrade (arguments)
  (let ((result (taf.core:hub-upgrade
                 :targets (%mcp-optional-targets arguments)
                 :scope (%mcp-scope arguments)
                 :user-home (%json-string arguments "userHome")
                 :system-home (%json-string arguments "systemHome")
                 :kind (%mcp-kind arguments)
                 :dry-run-p t
                 :yes-p nil
                 :prune-old-p (%json-bool arguments "pruneOld" nil)
                 :verbose nil)))
    (setf (getf result :interfaces) (taf.core::%hub-diagnostic-json-value (getf result :interfaces)))
    (%tool-success
     (format nil "Planned upgrade for ~A TAFFISH app(s)."
             (getf (getf result :summary) :installable))
     (append (list :ok t) result))))

(defun %call-plan-prune (arguments)
  (let ((result (taf.core:hub-prune
                 :targets (%mcp-optional-targets arguments)
                 :scope (%mcp-scope arguments)
                 :user-home (%json-string arguments "userHome")
                 :system-home (%json-string arguments "systemHome")
                 :kind (%mcp-kind arguments)
                 :dry-run-p t
                 :yes-p nil
                 :verbose nil)))
    (%tool-success
     (format nil "Planned prune for ~A TAFFISH app(s)."
             (getf (getf result :summary) :prunable))
     (append (list :ok t) result))))

(defun %call-which (arguments)
  (let ((result (taf.core:hub-which :query (%json-string arguments "target")
                                    :version-id (%json-string arguments "version")
                                    :scope (%mcp-scope arguments)
                                    :user-home (%json-string arguments "userHome")
                                    :system-home (%json-string arguments "systemHome")
                                    :verbose nil)))
    (setf (getf result :interface)
          (taf.core::%hub-diagnostic-json-value
           (taf.core::%hub-active-interface result (getf result :scope))))
    (%tool-success (format nil "Located TAFFISH target ~A."
                           (getf result :query))
                   result)))

(defun %call-history-list (arguments)
  (unless (and (equal (%json-get arguments "scope" "user") "user")
               (not (nth-value 1 (gethash "systemHome" arguments))))
    (error "History is user-only. No system history is available. Omit systemHome and use scope=user only with permission to read personal history."))
  (let ((result (taf.core:system-history :last (%json-int arguments "last" 20)
                                         :id (%json-string arguments "id")
                                         :path-p (%json-bool arguments "pathOnly" nil)
                                         :clear-p nil
                                         :user-home (%home-override arguments "userHome")
                                         :verbose nil)))
    (%tool-success (format nil "Read ~A TAFFISH history event(s)."
                           (or (getf result :count) 0))
                   result)))

(defun %package-dry-run-p (arguments install-p preview-p)
  (if preview-p
      (let ((fields (%json-get (%package-schema install-p t) "properties")))
        (maphash (lambda (key value)
                   (declare (ignore value))
                   (unless (gethash key fields)
                     (error "Unexpected field on a preview-only request: ~A" key)))
                 arguments)
        t)
      (%package-boolean arguments "dryRun" t)))

(defun %call-install-app (arguments &key preview-p)
  (let* ((target-specs (%package-target-specs arguments))
         (dry-run (%package-dry-run-p arguments t preview-p))
         (force (%package-boolean arguments "force" nil))
         (install-dependencies (%package-boolean arguments "installDependencies" t)))
    (handler-case
        (let ((result (taf.core:hub-install-many
                       :targets target-specs
                       :scope (%mcp-scope arguments)
                       :user-home (%json-string arguments "userHome")
                       :system-home (%json-string arguments "systemHome")
                       :force-p force
                       :dry-run-p dry-run
                       :install-dependencies-p install-dependencies
                       :verbose nil)))
          (%tool-success (format nil "TAFFISH install ~A for ~A target(s)."
                                 (if dry-run "dry-run completed" "completed")
                                 (getf result :target-count))
                         (append (list :ok t) result)))
      (error (c)
        (%tool-success
         "TAFFISH install failed."
         (list :ok nil
               :dry-run-p dry-run
               :force-p force
               :targets target-specs
               :error (%mcp-error-object c "install-error")))))))

(defun %call-uninstall-app (arguments &key preview-p)
  (let* ((target-specs (%package-target-specs arguments))
         (dry-run (%package-dry-run-p arguments nil preview-p))
         (force (%package-boolean arguments "force" nil)))
    (handler-case
        (let ((result (taf.core:hub-uninstall-many
                       :targets target-specs
                       :scope (%mcp-scope arguments)
                       :user-home (%json-string arguments "userHome")
                       :system-home (%json-string arguments "systemHome")
                       :force-p force
                       :dry-run-p dry-run
                       :verbose nil)))
          (%tool-success (format nil "TAFFISH uninstall ~A for ~A target(s)."
                                 (if dry-run "dry-run completed" "completed")
                                 (getf result :target-count))
                         (append (list :ok t) result)))
      (error (c)
        (%tool-success
         "TAFFISH uninstall failed."
         (list :ok nil
               :dry-run-p dry-run
               :force-p force
               :targets target-specs
               :error (%mcp-error-object c "uninstall-error")))))))

(defun %project-new-argv (arguments)
  (let ((args nil))
    (let ((kind (%json-string arguments "kind")))
      (cond
        ((and kind (string-equal kind "tool")) (push "--tool" args))
        ((and kind (string-equal kind "flow")) (push "--flow" args))
        ((null kind) nil)
        (t (error "kind must be tool or flow, got: ~S" kind))))
    (labels ((add (flag value)
               (when value
                 (push flag args)
                 (push (princ-to-string value) args))))
      (add "--version" (%json-string arguments "version"))
      (add "--release" (%json-int arguments "release" nil))
      (add "--license" (%json-string arguments "license"))
      (add "--repo" (%json-string arguments "repo"))
      (add "--image" (%json-string arguments "image")))
    (when (%json-bool arguments "docker" nil)
      (push "--docker" args))
    (when (and (nth-value 1 (%json-get arguments "actions"))
               (not (%json-bool arguments "actions" t)))
      (push "--no-actions" args))
    (nreverse args)))

(defun %call-new-project (arguments)
  (let* ((name (%json-string arguments "name"))
         (project-dir (and name (han.path:join-path (han.os:current-directory) name))))
    (unless name
      (error "name is required."))
    (%quietly
      (taf.core:project-new name (%project-new-argv arguments)))
    (%tool-success (format nil "Created TAFFISH project: ~A" name)
                   (list :name name
                         :project-dir (han.path:->namestring project-dir)))))

(defun %call-check-project (arguments)
  (let ((result (taf.core:project-check
                 (or (%json-string arguments "startDir")
                     (han.os:current-directory))
                 nil)))
    (%tool-success (format nil "TAFFISH project check passed: ~A"
                           (getf result :name))
                   result)))

(defun %call-compile-project (arguments)
  (let* ((args (%json-string-array-or-single arguments "args"))
         (shell (apply #'taf.core:project-compile
                       (or args nil)
                       (or (%json-string arguments "startDir")
                           (han.os:current-directory))
                       (let ((backend (%json-string arguments "containerBackend")))
                         (if backend
                             (list :container-backend backend)
                             nil)))))
    (%tool-success "Project compiled to shell. Preview only. No steps ran."
                   (list :ok t
                         :shell shell
                         :bytes (%utf8-byte-length shell)))))

(defun %call-build-project (arguments)
  (let ((result (taf.core:project-build
                 :command-p t
                 :image-p nil
                 :start-dir (or (%json-string arguments "startDir")
                                (han.os:current-directory))
                 :verbose nil)))
    (%tool-success
     (format nil "~A~A"
             (if (eq :up-to-date (getf (getf result :command) :status))
                 "Wrapper and snapshot are up to date."
                 "Rebuilt wrapper and snapshot.")
             (if (eq :flow (getf (getf result :project) :kind))
                 " Flow synchronization may have rewritten [dependencies] in taffish.toml."
                 ""))
     result)))

(defun call-tool (name arguments)
  (unless (%mcp-tool-effect name)
    (return-from call-tool (%tool-error (format nil "Unknown TAFFISH MCP tool: ~A" name))))
  (unless (%mcp-tool-allowed-p name)
    (return-from call-tool (%tool-error "Tool unavailable in this MCP mode.")))
  (when (and (not (%mcp-management-p)) (han.json:json-object-p arguments)
             (or (nth-value 1 (%json-get arguments "userHome"))
                 (nth-value 1 (%json-get arguments "systemHome"))))
    (return-from call-tool (%tool-error "Home overrides require classic mode.")))
  (let ((args (if (han.json:json-object-p arguments)
                  arguments
                  (han.json:make-json-object))))
    (handler-case
        (cond
          ((string= name "taffish_get_app_interface") (%call-get-app-interface args))
          ((string= name "taffish_plan_invocation") (%call-plan-invocation args))
          ((string= name "taffish_check_execution") (%call-check-execution args))
          ((string= name "taffish_get_plan_summary") (%call-get-plan-summary args))
          ((string= name "taffish_request_run_review") (%call-run-plan args :review))
          ((string= name "taffish_start_approved_run") (%call-run-plan args :start))
          ((string= name "taffish_run_plan") (%call-run-plan args))
          ((string= name "taffish_get_run_result") (%call-run-result args))
          ((string= name "taffish_get_version") (%call-get-version args))
          ((string= name "taffish_get_help") (%call-get-help args))
          ((string= name "taffish_validate_source") (%call-taffish-validate-source args))
          ((string= name "taffish_compile_source") (%call-taffish-compile-source args))
          ((string= name "taffish_summarize_source") (%call-taffish-summarize-source args))
          ((string= name "taffish_validate_file") (%call-taffish-validate-file args))
          ((string= name "taffish_compile_file") (%call-taffish-compile-file args))
          ((string= name "taffish_summarize_file") (%call-taffish-summarize-file args))
          ((string= name "taffish_check_environment") (%call-doctor-check args))
          ((string= name "taffish_get_config") (%call-config-get args))
          ((string= name "taffish_get_config_paths") (%call-config-path args))
          ((string= name "taffish_update_index") (%call-update-index args))
          ((string= name "taffish_search_apps") (%call-search-apps args))
          ((string= name "taffish_get_app_info") (%call-get-app-info args))
          ((string= name "taffish_resolve_app") (%call-resolve-app args))
          ((string= name "taffish_inspect_app") (%call-inspect-app args))
          ((string= name "taffish_summarize_app_usage") (%call-summarize-app-usage args))
          ((string= name "taffish_compile_app_invocation") (%call-compile-app-invocation args))
          ((string= name "taffish_list_apps") (%call-list-apps args))
          ((string= name "taffish_check_outdated") (%call-check-outdated args))
          ((string= name "taffish_plan_install_all") (%call-plan-install-all args))
          ((string= name "taffish_plan_upgrade") (%call-plan-upgrade args))
          ((string= name "taffish_plan_prune") (%call-plan-prune args))
          ((string= name "taffish_plan_install") (%call-install-app args :preview-p t))
          ((string= name "taffish_plan_uninstall") (%call-uninstall-app args :preview-p t))
          ((string= name "taffish_locate_app") (%call-which args))
          ((string= name "taffish_list_history") (%call-history-list args))
          ((string= name "taffish_install_app") (%call-install-app args))
          ((string= name "taffish_uninstall_app") (%call-uninstall-app args))
          ((string= name "taffish_create_project") (%call-new-project args))
          ((string= name "taffish_check_project") (%call-check-project args))
          ((string= name "taffish_inspect_project") (%call-inspect-project args))
          ((string= name "taffish_summarize_project_usage") (%call-summarize-project-usage args))
          ((string= name "taffish_compile_project") (%call-compile-project args))
          ((string= name "taffish_build_project") (%call-build-project args))
          (t (%tool-error (format nil "Unknown TAFFISH MCP tool: ~A" name))))
      (error (c)
        (if (or (typep c 'taffish.core:taffish-error)
                (member name '("taffish_compile_source" "taffish_compile_file"
                               "taffish_summarize_source" "taffish_summarize_file")
                        :test #'equal))
            (%compiler-business-error c)
            (%business-error-result c))))))
