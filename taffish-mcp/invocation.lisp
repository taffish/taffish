(in-package :taffish.mcp)

;; A capability to request review is not a capability to launch. No command,
;; filename, environment override or extra argument can be added at dispatch.
(defvar *mcp-plans* nil)
(defvar *mcp-running* nil)
(defvar *replay-number-tokens* nil)

(defun %action-tool (name title description required properties writep)
  (let* ((schema (apply #'%schema-object properties))
         (tool (%tool name title description schema)))
    (setf (gethash "additionalProperties" schema) nil
          (gethash "required" schema) required
          (gethash "outputSchema" tool) (%json-object (cons "type" "object"))
          (gethash "annotations" tool)
          (%json-object (cons "readOnlyHint" (not writep))
                        (cons "destructiveHint" writep)
                        (cons "openWorldHint" writep)))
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
            (cons "entry" (%schema-string "App entry ID from entries[].id."))
            (cons "scenario" (%schema-string "App use from scenarios[].key."))
            (cons "values" (%json-object (cons "type" "object")
                                        (cons "description" "App only. Map parameters[].id to typed JSON values. Preserve numbers and booleans including 0 and false. Omit unspecified inputs. No CLI flags.")))
            (cons "context"
                  (%json-object
                   (cons "type" "object")
                   (cons "description" "Omit unless assuming App resources. Even {} limits to preview. help-v1 stdin (absent, mapped or undecided), available, occupied, complete, pendingIndex or slot (analysis only).")))
            (cons "path" (%schema-string "Saved .taf in workspace."))
            (cons "startDir" (%schema-string "Project root within workspace."))
            (cons "args" (%schema-string-array "File/project arguments only."))
            (cons "inputs" (%schema-string-array "File/project only. Workspace files to stage read-only."))
            (cons "outputs" (%schema-string-array "File/project only. Expected files to collect from isolated scratch."))
            (cons "stdin" (%schema-string "Declared file for file/project stdin. Never MCP stdin.")))
      nil)
     (%action-tool "taffish_run_plan" "Submit one sealed plan"
                   "Stage for separate human review. After approval submit the SAME pair once. Query the receipt; never approve for the user."
                   #("planId" "requestKey") (list id key) t)
     (%action-tool "taffish_get_run_result" "Read a run receipt"
                   "Get status and artifact checks by runId or requestKey. Do not resubmit on disconnect."
                   #() (list (cons "runId" (%schema-string)) key) nil))))

(defun %invocation-fields (args allowed)
  (maphash (lambda (k v)
             (unless (and (member k allowed :test #'equal)
                          (cond ((member k '("values" "context") :test #'equal) (han.json:json-object-p v))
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

(defun %action-result (data)
  (let* ((status (gethash "executionStatus" data))
         (failed (or (member status '("failed" "denied" "unknown" "timeout" "output_limit"
                                       "expired" "cancelled") :test #'equal)
                     (equal (gethash "artifactStatus" data) "missing"))))
    (%tool-result (%compact-json data) data :is-error failed)))

(defun %app-preview-context (args doc values process)
  ;; Environment assumptions can illustrate constraints, never authorize,
  ;; map a real resource or supply the spelling of a number.
  (let ((input (gethash "context" args)) (ctx (%json-object)))
    (when input
      (unless (equal "help-v1" (gethash "taffish:profile" doc))
        (error "Preview assumptions require help-v1."))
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
    (when (equal "help-v1" (gethash "taffish:profile" doc))
      (setf (gethash "lexemes" ctx)
            (or *replay-number-tokens* (taf.core:interface-number-lexemes values))
            (gethash "defaultLexemes" ctx)
            (taf.core:interface-default-lexemes process)))
    ctx))

(defun %prepare-app (args)
  (%invocation-fields args '("kind" "appRef" "scope" "interfaceSha256" "entry" "scenario" "values" "context"))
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
    (let* ((doc (getf view :document))
           (values (gethash "values" args (%json-object)))
           (process (when (equal "help-v1" (gethash "taffish:profile" doc))
                      (%interface-selection (gethash "$graph" doc (vector doc)) args t)))
           (binding (taf.core:plan-interface-invocation
                     doc (if process (gethash "id" process) (gethash "entry" args))
                     (gethash "scenario" args) values (%app-preview-context args doc values process)))
           (argv (getf binding :argv)))
      (unless (equal (getf binding :status) "ready")
        (let ((response (%mcp-json-value binding)))
          (setf (gethash "executed" response) nil
                (gethash "executionEligible" response) nil
                (gethash "interfaceSha256" response) (getf view :sha256))
          (when (and (equal (gethash "status" response) "unsupported")
                     (equal (%json-get (gethash "assessment" response) "scope") "custom"))
            (setf (gethash "notice" response)
                  "Outside this scenario. This alone does not imply invalid App options. Check assessment.outside and the entry rules. No executable plan."))
          (throw 'preview response)))
      (unless (member (aref argv 0) (list ref (getf view :command)) :test #'equal)
        (error "The description names a different command."))
      (let* ((params (coerce (subseq argv 1) 'list))
             (pinned (cons ref params))
             (summary (%json-object (cons "binding" (%mcp-json-value binding))
                                    (cons "argv" (coerce pinned 'vector))
                                    (cons "appRef" ref)
                                    (cons "interfaceSha256" (getf view :sha256))
                                    (cons "notice" "Binding ready only. Review effects and outputs. Only executionEligible=true allows requesting independent approval. Nothing ran.")))
             (compiled
               (handler-case
                   (progn
                     (when (gethash "context" args)
                       (error "Assumed resources are for preview only. Omit context when no assumptions are needed."))
                     (when (and (%mcp-execution-enabled-p)
                                (not (equal (getf view :profile) "help-v1")))
                       (error "Legacy App descriptions support preview only."))
                     (when (getf binding :collection-restriction)
                       (error "~A" (getf binding :collection-restriction)))
                     (taf.core:compile-isolated-invocation
                      :app (getf view :main-file) params :command ref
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
                       :revision (getf view :revision) :interface-sha256 (getf view :sha256)
                       :provenance-sha256 (getf view :provenance-sha256)
                       :launcher-sha256 (han.digest:sha256-file (getf view :launcher))
                       :wrapper-sha256 (han.digest:sha256-file (getf view :command-file))
                       :app-kind (getf view :kind)
                       :inputs (getf binding :input-paths) :outputs (getf binding :output-paths)
                       :argv (coerce pinned 'vector)))
         summary)))))

(defun %prepare-code (args kind)
  (let* ((file-p (equal kind "file"))
         (field (if file-p "path" "startDir"))
         (path (gethash field args))
         (params (gethash "args" args #())))
    (%invocation-fields args (list "kind" field "args" "inputs" "outputs" "stdin"))
    (unless (and path (or (not file-p) (%string-suffix-p ".taf" path)))
      (error "Provide the workspace ~A." field))
    (let ((compiled (taf.core:compile-isolated-invocation
                     (if file-p :file :project) path (coerce params 'list))))
      (values (append compiled
                      (list :argv params :inputs (gethash "inputs" args #())
                            :outputs (gethash "outputs" args #()) :stdin (gethash "stdin" args :null)))
              (%json-object (cons "argv" params)
                            (cons "notice" "Local code requires separate review. Only explicitly staged inputs are available."))))))

(defun %prepare-invocation (args)
  (let ((kind (gethash "kind" args)))
    (multiple-value-bind (compiled summary)
        (cond ((equal kind "app") (%prepare-app args))
              ((member kind '("file" "project") :test #'equal) (%prepare-code args kind))
              ((not (nth-value 1 (gethash "kind" args)))
               (error "Missing kind. Send kind=\"app\" with appRef, kind=\"file\" with path or kind=\"project\" with startDir. Preserve the requested values."))
              (t (error "kind must be app, file or project.")))
      (let ((plan (%mcp-json-value (list* :kind kind :compiler *taffish-mcp-version* compiled))))
        (dolist (field '("kind" "program_sha256" "source_sha256" "inputs" "outputs" "image" "backend"))
          (setf (gethash field summary) (gethash field plan)))
        (setf (gethash "isolatedDirectory" summary) "/work"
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
    (setf *mcp-plans*
          (cons (list id until (gethash "digest" review) (%compact-json args)
                      (taf.core:interface-number-lexemes (gethash "values" args)))
                (subseq *mcp-plans* 0 (min 15 (length *mcp-plans*))))
          (gethash "status" summary) "ready"
          (gethash "planId" summary) id
          (gethash "expires" summary) until
          (gethash "requestKey" summary) id
          (gethash "planDigest" summary) (gethash "digest" review)
          (gethash "policy" summary) (gethash "policy" review)
          (gethash "authorizationRequired" summary) t
          (gethash "executionEligible" summary) t)))

(defun %call-plan-invocation (args)
  (%action-result
   (catch 'preview
     (multiple-value-bind (plan summary) (%prepare-invocation args)
       (if (%mcp-execution-enabled-p)
           (handler-case (%store-plan args plan summary)
             (error (c) (setf (gethash "restriction" summary) (princ-to-string c))))
           (setf (gethash "restriction" summary) "Execution disabled. No files created."))
       summary))))

(defun %check-run-key (key)
  (unless (%valid-plan-key-p key) (error "Use the exact key issued with the plan."))
  key)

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

(defun %call-run-plan (args)
  (%invocation-fields args '("planId" "requestKey"))
  (let* ((id (%check-run-key (gethash "planId" args)))
         (record (assoc id *mcp-plans* :test #'equal)))
    (unless (equal id (gethash "requestKey" args))
      (error "Request key does not belong to this plan."))
    (unless (and record (< (%run-now) (second record)))
      (error "Plan expired or belongs to a different session. Query its receipt before re-planning."))
    (when (and (%active-plan) (not (equal id (cdr *mcp-running*))))
      (error "Another plan is active. Query its receipt before submitting more work."))
    (let* ((*replay-number-tokens* (fifth record))
           (plan (catch 'preview
                   (%prepare-invocation (taf.core:parse-unique-json (fourth record))))))
      (unless (gethash "program" plan) (error "The plan is no longer eligible."))
      (let ((receipt (%runner-rpc
                      "submit" :data (%json-object (cons "planId" id)
                                                  (cons "expires" (second record))
                                                  (cons "digest" (third record))
                                                  (cons "plan" plan)))))
        (when (and (not *mcp-running*) (equal "running" (gethash "executionStatus" receipt)))
          (setf *mcp-running* (cons *mcp-request-id* id)))
        (when (equal "awaiting_approval" (gethash "executionStatus" receipt))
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
