(in-package :taffish.mcp)

;; A capability to request review is not a capability to launch. No command,
;; filename, environment override or extra argument can be added at dispatch.
(defvar *mcp-plans* nil)
(defvar *mcp-running* nil)
(defvar *replay-number-tokens* nil)

(defun %action-tool (name title description required properties)
  (let* ((schema (apply #'%schema-object properties))
         (tool (%tool name title description schema)))
    (setf (gethash "additionalProperties" schema) nil
          (gethash "required" schema) required
          (gethash "outputSchema" tool) (%json-object (cons "type" "object")))
    tool))

(defun %invocation-tools ()
  (let ((id (cons "planId" (%schema-string "Exact identifier issued by the plan tool.")))
        (key (cons "requestKey" (%schema-string "Use the issued key, including on retry."))))
    (vector
     (%action-tool
      "taffish_plan_invocation" "Check an invocation"
      "Check typed App options against installed rules or preview a saved file or Flow. Always send kind. Check top-level status and executionEligible. No execution."
      #("kind")
      (list (cons "kind" (%json-object (cons "type" "string") (cons "enum" #("app" "file" "project"))
                                      (cons "description" "Required. Use app with appRef, file with path, project with startDir.")))
            (cons "appRef" (%schema-string "For kind=app copy appRef from taffish_get_app_interface."))
            (cons "scope" (%schema-string "App only. Match installed scope, user (default) or system."))
            (cons "interfaceSha256" (%schema-string "Copy the exact App interfaceSha256. Never invent a digest."))
            (cons "provenanceSha256" (%schema-string "App only. Copy the installed provenanceSha256 to pin the source and review as well."))
            (cons "entry" (%schema-string "App entry ID from entries[].id."))
            (cons "scenario" (%schema-string "App use from scenarios[].key."))
            (cons "values" (%json-object (cons "type" "object")
                                        (cons "description" "App only. Map parameters[].id to typed JSON values. Preserve 0, false, \"\" and null. Omit unspecified inputs. For File use {\"class\":\"File\",\"path\":\"example.nwk\"}, for Directory {\"class\":\"Directory\",\"path\":\"example-dir\"}. Map real paths. No resourceHint. No CLI flags.")))
            (cons "context"
                  (%json-object
                   (cons "type" "object")
                   (cons "description" "Omit unless assuming App resources. Even {} limits to preview. help-v1 stdin (absent, mapped or undecided), available, occupied, complete, pendingIndex or slot (analysis only).")))
            (cons "path" (%schema-string "Saved .taf in workspace."))
            (cons "startDir" (%schema-string "Project root within workspace."))
            (cons "args" (%schema-string-array "File/project arguments only."))
            (cons "inputs" (%schema-string-array "File/project only. Workspace files to stage read-only."))
            (cons "outputs" (%schema-string-array "File/project only. Expected files to collect from isolated scratch."))
            (cons "stdin" (%schema-string "Declared file for file/project stdin. Never MCP stdin."))
            (cons "resources" (%run-resource-schema))))
     (%action-tool "taffish_check_execution" "Check execution prerequisites"
                   "Check this connection, limits and trusted local configuration. No writes, pull, approval or launch. Always check the specific plan separately."
                   #() nil)
     (%action-tool "taffish_get_plan_summary" "Read a sealed plan summary"
                   "Recover the original review summary for a current planId on this connection. This is not approval or a fresh check of the inputs."
                   #("planId") (list id))
     (%action-tool "taffish_request_run_review" "Request independent review"
                   "Stage the exact plan for independent human review. Repeating this request never starts work. Show the original summary first."
                   #("planId" "requestKey") (list id key))
     (%action-tool "taffish_start_approved_run" "Start an independently approved plan"
                   "Recheck and start the same independently approved plan at most once. Cannot stage a plan or grant approval. Check the receipt after disconnect."
                   #("planId" "requestKey") (list id key))
     (%action-tool "taffish_run_plan" "Submit one sealed plan (compatibility)"
                   "Prefer taffish_request_run_review, then taffish_start_approved_run after human approval. This tool requests review and can start the run on retry with the same pair. Never approve for the user or poll this tool. Check taffish_get_run_result instead."
                   #("planId" "requestKey") (list id key))
     (%action-tool "taffish_get_run_result" "Read a run receipt"
                   "Get status and artifact checks by runId or requestKey. Do not resubmit on disconnect."
                   #() (list (cons "runId" (%schema-string)) key)))))

(defun %invocation-fields (args allowed)
  (maphash (lambda (k v)
             (unless (and (member k allowed :test #'equal)
                          (cond ((member k '("values" "context" "resources") :test #'equal) (han.json:json-object-p v))
                                ((member k '("args" "inputs" "outputs") :test #'equal)
                                 (and (han.json:json-array-p v) (<= (length v) 4096)
                                      (every #'stringp v)))
                                (t (and (stringp v) (plusp (length v)) (<= (length v) 4096)))))
               (cond ((and (member "appRef" allowed :test #'equal)
                           (member k '("args" "inputs" "outputs" "stdin" "values") :test #'equal))
                      (error "Invalid App field or value: ~A. Use values, a JSON object keyed by declared input IDs. File/project fields do not apply." k))
                     ((and (member "args" allowed :test #'equal)
                           (member k '("scope" "values" "appRef") :test #'equal))
                      (error "App-only field: ~A. For files and projects use args as an array of strings." k))
                     (t (error "Unexpected field or value: ~A" k))))) args))

(defun %app-plan-text (data)
  ;; Keep the full JSON for text clients. Put the decision before long argv
  ;; and binding details without affecting canonical JSON or stored plans.
  (let* ((keys (han.json:json-keys data))
         (priority '("status" "executionEligible" "executed" "diagnostics" "restriction" "notice"))
         (first (loop for key in priority when (member key keys :test #'equal) collect key)))
    (han.host:with-character-output-to-string (out)
      (write-char #\{ out)
      (loop for key in (append first (remove-if (lambda (k) (member k first :test #'equal)) keys))
            for comma = nil then t
            do (when comma (write-char #\, out))
               (han.json:write-json key out :indent nil)
               (write-char #\: out)
               (han.json:write-json (gethash key data) out :indent nil))
      (write-char #\} out))))

(defun %action-result (data &key app-plan)
  (let* ((status (gethash "executionStatus" data))
         (failed (or (member status '("failed" "denied" "unknown" "timeout" "output_limit"
                                       "expired" "cancelled") :test #'equal)
                     (equal (gethash "artifactStatus" data) "missing"))))
    (%tool-result (if app-plan (%app-plan-text data) (%compact-json data)) data :is-error failed)))

(defun %call-check-execution (args)
  ;; Inspect only trusted settings of this connection. Do not try another
  ;; daemon or select an arbitrary image from a list.
  (%invocation-fields args nil)
  (let* ((enabled (%mcp-execution-enabled-p))
         (result (%json-object (cons "mode" (%mcp-mode))
                               (cons "execution_enabled" enabled)
                               (cons "workspace" (%compiler-work-dir))
                               (cons "hostIsolation" "requires_host_verification")
                               (cons "executed" nil)))
         (issues nil) (ids nil) (checked nil))
    (flet ((issue (code message next)
             (push (%json-object (cons "code" code) (cons "message" (princ-to-string message))
                                 (cons "next" next)) issues)))
      (cond
        ((not enabled)
         (if (equal "execute" (%mcp-mode))
             (issue "runner_unavailable" "The configured runner does not match this server."
                    "Check the absolute runner path and reconnect.")
             (issue "execution_disabled" "This connection does not offer execution."
                    "Use preview, or ask the owner about a separate execution connection.")))
        (t
         (unless (%mcp-runner-current-p)
           (issue "runner_changed" "The startup file can no longer be verified."
                  "Check receipts, verify the installation and reconnect before planning."))
         (setf (gethash "codeAllowed" result) (equal "1" (han.host:getenv "TAFFISH_MCP_ALLOW_CODE")))
         (handler-case (setf (gethash "resources" result) (%run-limits))
           (error (e) (issue "invalid_limits" e "Check TAFFISH_MCP_LIMITS in the trusted launcher.")))
         (handler-case (%run-state)
           (error (e) (issue "state_unavailable" e "Check private state ownership and workspace separation.")))
         (handler-case
             (multiple-value-bind (approved fixed) (%run-image-ids)
               (setf ids approved (gethash "imageCount" result) (length ids)
                     (gethash "imagePolicy" result) (if fixed "fixed" "allowlist")))
           (error (e) (issue "invalid_images" e "Check the pinned image ID or the list of local image IDs.")))
         (handler-case
             (multiple-value-bind (engine name) (%run-engine)
               (setf (gethash "engine" result) name)
               (let ((env (%run-environment engine name)))
                 (when (and ids (null (cdr ids)))
                   (handler-case
                       (progn (%run-inspect-image-id engine env (first ids)) (setf checked t))
                     (error (e) (issue "image_unavailable" e "Verify local engine access and the pinned image."))))))
           (error (e) (issue "engine_unavailable" e "Check the trusted local engine path and endpoint."))))))
    (setf (gethash "status" result) (cond ((not enabled) "disabled") (issues "blocked")
                                          (checked "checked") (t "needs_plan"))
          (gethash "issues" result) (coerce (nreverse issues) 'vector))
    (%action-result result)))

(defun %app-preview-context (args values process)
  ;; Environment assumptions can illustrate constraints, never authorize,
  ;; map a real resource or supply the spelling of a number.
  (let ((input (gethash "context" args)) (ctx (%json-object)))
    (when input
      (maphash
       (lambda (key value)
         (unless
             (cond ((equal key "complete") (typep value 'boolean))
                   ((equal key "slot")
                    (let* ((form (gethash "taffish:form" process))
                           (slot (find value (gethash "slots" form)
                                       :key (lambda (x) (gethash "key" x)) :test #'equal)))
                      (and slot (find (gethash "scenario" args) (gethash "uses" slot) :test #'equal)
                           (setf (gethash "transferRequested" ctx) t))))
                   ((equal key "stdin") (member value '("absent" "mapped" "undecided") :test #'equal))
                   ((equal key "pendingIndex") (typep value '(integer 0 *)))
                   ((member key '("occupied" "available") :test #'equal)
                    (and (han.json:json-array-p value) (every #'stringp value))))
           (error "Invalid preview assumption: ~A" key))
         (setf (gethash key ctx) value))
       input))
    (setf (gethash "lexemes" ctx)
          (or *replay-number-tokens* (taf.core:interface-number-lexemes values))
          (gethash "defaultLexemes" ctx)
          (taf.core:interface-default-lexemes process))
    ctx))

(defun %app-plan-evidence (response view)
  (setf (gethash "appRef" response) (getf view :artifact)
        (gethash "scope" response) (string-downcase (getf view :scope))
        (gethash "source" response) (getf view :source)
        (gethash "revision" response) (getf view :revision)
        (gethash "review" response) (getf view :review)
        (gethash "reviewSha256" response) (or (getf view :review-sha256) :null)
        (gethash "provenanceSha256" response) (getf view :provenance-sha256)
        (gethash "interfaceSha256" response) (getf view :sha256))
  response)

(defun %prepare-app (args limits)
  (%invocation-fields args '("kind" "appRef" "scope" "interfaceSha256" "provenanceSha256"
                             "entry" "scenario" "values" "context" "resources"))
  (unless (and (member (gethash "scope" args "user") '("user" "system") :test #'equal)
               (gethash "appRef" args) (gethash "interfaceSha256" args))
    (error "Copy appRef, scope and interfaceSha256 from taffish_get_app_interface. Stop if the description is unavailable."))
  (let* ((ref (gethash "appRef" args))
         (view (taf.core:installed-interface-view ref :scope (%mcp-scope args))))
    (unless (eq (getf view :status) :ready)
      (error "Installed interface unavailable (~A). Stop planning. Check same-version help and provenance."
             (getf view :reason)))
    (unless (and (equal ref (getf view :artifact))
                 (equal (getf view :sha256) (gethash "interfaceSha256" args)))
      (error "App identity or interface changed. Query the installed version again."))
    (when (and (gethash "provenanceSha256" args)
               (not (equal (gethash "provenanceSha256" args) (getf view :provenance-sha256))))
      (error "App provenance changed. Query the installed version and re-plan."))
    (let* ((doc (%interface-document view))
           (values (gethash "values" args (%json-object)))
           (process (%interface-selection (gethash "$graph" doc (vector doc)) args))
           ;; Freeze the same entry ID used for binding, including an implicit #main.
           (entry (and process (gethash "id" process)))
           (binding (taf.core:plan-interface-invocation
                     doc entry
                     (gethash "scenario" args) values (%app-preview-context args values process)))
           (argv (getf binding :argv)))
      (unless (equal (getf binding :status) "ready")
        (let ((response (%app-plan-evidence (%mcp-json-value binding) view)))
          (setf (gethash "executed" response) nil
                (gethash "executionEligible" response) nil)
          (when (and (equal (gethash "status" response) "unsupported")
                     (equal (%json-get (gethash "assessment" response) "scope") "custom"))
            (setf (gethash "notice" response)
                  "Outside this scenario. This alone does not imply invalid App options. Check assessment.outside and the entry rules. No executable plan."))
          (throw 'preview response)))
      (unless (member (aref argv 0) (list ref (getf view :command)) :test #'equal)
        (error "The description names a different command."))
      (let* ((params (coerce (subseq argv 1) 'list))
             (pinned (cons ref params))
             (summary (%app-plan-evidence
                       (%json-object (cons "binding" (%mcp-json-value binding))
                                     (cons "argv" (coerce pinned 'vector))
                                     (cons "notice" "Binding ready only. Review effects and outputs. Only executionEligible=true allows requesting independent approval. Nothing ran."))
                       view))
             (compiled
               (handler-case
                   (progn
                     (when (gethash "context" args)
                       (error "Assumed resources are for preview only. Omit context when no assumptions are needed."))
                     (when (getf binding :collection-restriction)
                       (error "~A" (getf binding :collection-restriction)))
                     (taf.core:compile-isolated-invocation
                      :app (getf view :main-file) params :command ref :cpus (gethash "cpus" limits)
                      :base-command (getf binding :base-command)))
                 (error (c)
                   (setf (gethash "status" summary) "preview_only"
                         (gethash "executionEligible" summary) nil
                         (gethash "executed" summary) nil
                         (gethash "restriction" summary) (princ-to-string c))
                   (throw 'preview summary)))))
        (values
         (append compiled
                 (list :app-ref ref :version (getf view :version) :commit (or (getf view :commit) :null)
                       :scope (gethash "scope" args "user")
                       :entry entry :scenario (gethash "scenario" args :null)
                       :revision (getf view :revision) :interface-sha256 (getf view :sha256)
                       :source (getf view :source) :review (getf view :review)
                       :review-sha256 (or (getf view :review-sha256) :null)
                       :install-root (getf view :install-root)
                       :provenance-sha256 (getf view :provenance-sha256)
                       :launcher-sha256 (han.digest:sha256-file (getf view :launcher))
                       :wrapper-sha256 (han.digest:sha256-file (getf view :command-file))
                       :app-kind (getf view :kind)
                       :inputs (getf binding :input-paths) :outputs (getf binding :output-paths)
                       :argv (coerce pinned 'vector)))
         summary)))))

(defun %prepare-code (args kind limits)
  (let* ((file-p (equal kind "file"))
         (field (if file-p "path" "startDir"))
         (path (gethash field args))
         (params (gethash "args" args #())))
    (%invocation-fields args (list "kind" field "args" "inputs" "outputs" "stdin" "resources"))
    (unless (and path (or (not file-p) (%string-suffix-p ".taf" path)))
      (error "Provide the workspace ~A." field))
    (let ((compiled (taf.core:compile-isolated-invocation
                     (if file-p :file :project) path (coerce params 'list) :cpus (gethash "cpus" limits))))
      (values (append compiled
                      (list :argv params :inputs (gethash "inputs" args #())
                            :outputs (gethash "outputs" args #()) :stdin (gethash "stdin" args :null)))
              (%json-object (cons "argv" params)
                            (cons "notice" "Local code requires separate review. Only explicitly staged inputs are available."))))))

(defun %prepare-invocation (args)
  (let* ((kind (gethash "kind" args))
         (requested (gethash "resources" args (%json-object)))
         (limits (if (%mcp-execution-enabled-p)
                     (%run-limits requested)
                     (%run-limits requested nil))))
    (multiple-value-bind (compiled summary)
        (cond ((equal kind "app") (%prepare-app args limits))
              ((member kind '("file" "project") :test #'equal) (%prepare-code args kind limits))
              ((not (nth-value 1 (gethash "kind" args)))
               (error "Missing kind. Send kind=\"app\" with appRef, kind=\"file\" with path or kind=\"project\" with startDir. Preserve the requested values."))
              (t (error "kind must be app, file or project.")))
      (let ((plan (%mcp-json-value (list* :kind kind :compiler *taffish-mcp-version*
                                         :resources limits compiled))))
        (dolist (field '("kind" "program_sha256" "source_sha256" "inputs" "outputs" "image" "backend"))
          (setf (gethash field summary) (gethash field plan)))
        (setf (gethash "resources" summary) limits
              (gethash "isolatedDirectory" summary) "/work"
              (gethash "workspace" summary) (%compiler-work-dir)
              (gethash "status" summary) "preview_only"
              (gethash "executionEligible" summary) nil
              (gethash "executed" summary) nil)
        (values plan summary)))))

(defun %runner-rpc (action &key key data)
  (unless (%mcp-execution-enabled-p) (error "Controlled execution is disabled."))
  (%native-runner-rpc action :data data :key key))

(defun %valid-plan-key-p (key)
  (and (stringp key) (= 64 (length key))
       (every (lambda (c) (find c "0123456789abcdef")) key)))

(defun %store-plan (args plan summary)
  (let* ((review (%runner-rpc "check" :data plan))
         (id (gethash "planId" review))
         (until (+ (%run-now) 600)))
    (unless (%valid-plan-key-p id) (error "Invalid review identifier."))
    (setf (gethash "status" summary) "ready"
          (gethash "planId" summary) id
          (gethash "expires" summary) until
          (gethash "requestKey" summary) id
          (gethash "planDigest" summary) (gethash "digest" review)
          (gethash "policy" summary) (gethash "policy" review)
          (gethash "authorizationRequired" summary) t
          (gethash "executionEligible" summary) t)
    ;; Keep the original, bounded summary, not the source program or file
    ;; contents. An observation of this copy never refreshes an approval.
    (let ((copy (%json-object (cons "planId" id) (cons "planDigest" (gethash "digest" review))
                              (cons "policy" (gethash "policy" review)) (cons "expires" until)
                              (cons "outputPolicy" "new_private_results")
                              (cons "authorizationRequired" t))))
      (dolist (name '("kind" "file" "compiler" "app_ref" "scope" "version" "entry" "scenario"
                      "commit" "revision" "source" "review" "review_sha256" "interface_sha256" "provenance_sha256" "argv"
                      "source_sha256" "program_sha256" "manifest_sha256" "outputs" "stdin" "image"))
        (when (nth-value 1 (gethash name plan)) (setf (gethash name copy) (gethash name plan))))
      (setf *mcp-plans*
            (cons (list id until (gethash "digest" review) (%compact-json args)
                        (taf.core:interface-number-lexemes (gethash "values" args))
                        (%compact-json copy))
                  (subseq *mcp-plans* 0 (min 15 (length *mcp-plans*))))))))

(defun %call-plan-invocation (args)
  (%action-result
   (catch 'preview
     (multiple-value-bind (plan summary) (%prepare-invocation args)
       (if (%mcp-execution-enabled-p)
           (handler-case (%store-plan args plan summary)
             (error (c) (setf (gethash "restriction" summary) (princ-to-string c))))
           (setf (gethash "restriction" summary) "Execution disabled. No files created."))
       summary))
   :app-plan (equal (gethash "kind" args) "app")))

(defun %check-run-key (key)
  (unless (%valid-plan-key-p key) (error "Use the exact key issued with the plan."))
  key)

(defun %current-plan (id)
  (let ((record (assoc (%check-run-key id) *mcp-plans* :test #'equal)))
    (unless (and record (< (%run-now) (second record)))
      (error "Plan expired or belongs to a different session. Query its receipt before re-planning."))
    record))

(defun %call-get-plan-summary (args)
  (%invocation-fields args '("planId"))
  (%action-result (taf.core:parse-unique-json (sixth (%current-plan (gethash "planId" args))))))

(defun %call-run-result (args)
  (%invocation-fields args '("runId" "requestKey"))
  (unless (= (hash-table-count args) 1)
    (error "Specify exactly one runId or requestKey."))
  (%action-result
   (%runner-rpc "status" :key (%check-run-key (or (gethash "runId" args)
                                                  (gethash "requestKey" args))))))

(defun %active-plan ()
  (when *mcp-running*
    (unless (member (gethash "executionStatus" (%runner-rpc "status" :key (cdr *mcp-running*)))
                    '("running" "unknown") :test #'equal)
      (setf *mcp-running* nil)))
  *mcp-running*)

(defun %call-run-plan (args &optional (intent :submit))
  (%invocation-fields args '("planId" "requestKey"))
  (let* ((id (%check-run-key (gethash "planId" args)))
         (record (%current-plan id)))
    (unless (equal id (gethash "requestKey" args))
      (error "Request key does not belong to this plan."))
    (let ((prior (%runner-rpc "existing" :key id)))
      (when (and prior (not (equal "awaiting_approval" (gethash "executionStatus" prior))))
        (return-from %call-run-plan (%action-result prior)))
      (when (and (eq intent :start) (not prior))
        (error "No pending review. Request independent review first.")))
    (when (and (%active-plan) (not (equal id (cdr *mcp-running*))))
      (error "Another plan is active. Query its receipt before submitting more work."))
    (let* ((*replay-number-tokens* (fifth record))
           (plan (catch 'preview
                   (%prepare-invocation (taf.core:parse-unique-json (fourth record))))))
      (unless (gethash "program" plan) (error "The plan is no longer eligible."))
      (let ((receipt (%runner-rpc
                      (ecase intent (:submit "submit") (:review "review") (:start "start"))
                      :data (%json-object (cons "planId" id)
                                                  (cons "expires" (second record))
                                                  (cons "digest" (third record))
                                                  (cons "plan" plan)))))
        (when (and (not *mcp-running*) (equal "running" (gethash "executionStatus" receipt)))
          (setf *mcp-running* (cons *mcp-request-id* id)))
        (when (and (equal "awaiting_approval" (gethash "executionStatus" receipt))
                   (not (equal "approved" (gethash "approvalStatus" receipt))))
          (setf (gethash "next" receipt)
                "A human must review the pending plan independently. Never approve it for the user."))
        (%action-result receipt)))))

(defun %cancel-plan-request (id)
  (when (and *mcp-running* (equal id (car *mcp-running*)))
    (ignore-errors (%runner-rpc "cancel" :key (cdr *mcp-running*))))
  nil)

(defun %stop-plan-runs ()
  (when *mcp-running* (%cancel-plan-request (car *mcp-running*)))
  (setf *mcp-running* nil *mcp-plans* nil *interface-cursors* nil))
