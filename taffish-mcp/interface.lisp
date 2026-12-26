(in-package :taffish.mcp)

;;;; Authoritative values come from the checked local document. Project just
;;;; the selected part for the model. Do not drop predicates or invent flags.

(defun %interface-tool ()
  (let* ((schema
           (%schema-object
            (cons "target" (%schema-string "Installed name, command or exact artifact."))
            (cons "version" (%schema-app-version))
            (cons "scope" (%schema-string "user (default) or system."))
            (cons "entry" (%schema-string "entries[].id, optional #."))
            (cons "scenario" (%schema-string "scenarios[].key for rules and examples."))
            (cons "slot" (%schema-string "Flow scenario slot, help only."))
            (cons "trail" (%schema-string-array "Repeat ancestor trail for next slot."))
            (cons "parameter" (%schema-string "parameters[].id for help and omission rules."))
            (cons "query" (%schema-string "Substring filter for entries or inputs."))
            (cons "compact" (%schema-boolean "Short navigation or one parameter. Scenario and slot always return full details."))
            (cons "pageBytes" (%json-object (cons "type" "integer") (cons "minimum" 2048)
                                           (cons "maximum" 16384)
                                           (cons "description" "JSON page budget. Default 4096 compact, 16384 full.")))
            (cons "offset" (%schema-integer "nextOffset with pinned digest."))
            (cons "cursor" (%schema-string "nextCursor for same query and session."))
            (cons "queryId" (%schema-string "Optional on continuation. Drop queryId, cursor and offset for new selections."))
            (cons "limit" (%schema-integer "1 to 30, default 10."))
            (cons "interfaceSha256" (%schema-string "Require this installed description digest."))
            (cons "provenanceSha256" (%schema-string "Pin installed source and review."))))
         (tool (%tool "taffish_get_app_interface" "Read Installed App Interface"
                      "Installed App options. Start with target and compact=true. Check app.version, app.command and description revision. Copy IDs and both digests. Read the full scenario before planning."
                      schema)))
    ;; These IDs come from the verified document. Any ASCII ID that fits in
    ;; the original must also fit when the client copies it back verbatim.
    (dolist (key '("entry" "scenario" "parameter" "slot"))
      (let ((field (gethash key (gethash "properties" schema))))
        (setf (gethash "minLength" field) 1
              (gethash "maxLength" field) taf.core::+interface-document-limit+)))
    (setf (gethash "required" schema) #("target")
          (gethash "additionalProperties" schema) nil
          (gethash "outputSchema" tool) (%json-object (cons "type" "object")))
    tool))

(defun %interface-check-arguments (args)
  (when (%json-get args "appRef")
    (error "Invalid interface field: appRef. Pass the artifact as target here. Use appRef in taffish_plan_invocation."))
  (let ((fields (%json-get (%json-get (%interface-tool) "inputSchema") "properties")))
    (maphash (lambda (key value)
               (unless (and (gethash key fields)
                            (cond ((equal key "trail")
                                   ;; A Flow ancestor includes its full entry ID.
                                   ;; Bound the whole chain as well as its depth.
                                   (and (han.json:json-array-p value) (<= (length value) 32)
                                        (every (lambda (s) (and (stringp s) (plusp (length s)))) value)
                                        (<= (loop for s across value sum (length s))
                                            taf.core::+interface-document-limit+)))
                                  ((equal key "compact") (typep value 'boolean))
                                  ((equal key "pageBytes") (typep value '(integer 2048 16384)))
                                  ((equal key "limit") (typep value '(integer 1 30)))
                                  ((equal key "offset") (typep value '(integer 0 *)))
                                  ((equal key "scope") (member value '("user" "system") :test #'equal))
                                  (t (and (stringp value)
                                          (<= 1 (length value) (gethash "maxLength" (gethash key fields) 512))))))
                 (error "Invalid interface field: ~A" key))) args))
  (when (and (gethash "trail" args) (not (gethash "slot" args)))
    (error "A trail is only valid for a slot lookup."))
  (when (and (gethash "slot" args) (not (and (gethash "scenario" args)
                                            (gethash "interfaceSha256" args))))
    (error "Select a Flow scenario and its interfaceSha256 before slot lookup."))
  (unless (gethash "target" args) (error "target is required."))
  (when (and (plusp (gethash "offset" args 0)) (not (gethash "interfaceSha256" args)))
    (error "Repeat the interfaceSha256 from the first page.")))

(defun %interface-fields (data &rest keys)
  (let ((out (%json-object)))
    (dolist (k keys out)
      (multiple-value-bind (value found) (%json-get data k)
        (when found (setf (gethash k out) value))))))

(defun %interface-document (view)
  ;; A ready view must agree with its validated original before projection or binding.
  (let ((doc (getf view :document)))
    (unless (and (equal (getf view :profile) "help-v1")
                 (hash-table-p doc)
                 (equal (gethash "taffish:profile" doc) (getf view :profile)))
      (error "Expected a verified help-v1 description. Query the installed interface again."))
    doc))

(defun %interface-match-p (query name item)
  (or (null query)
      (some (lambda (s) (and (stringp s) (search query s :test #'char-equal)))
            (list name (%json-get item "label") (%json-get item "doc")))))

(defun %interface-entry-summary (process)
  (let ((form (gethash "taffish:form" process))
        (summary (%interface-fields process "id" "label" "baseCommand")))
    (setf (gethash "aliases" summary) (gethash "aliases" form #())
          ;; Keep the existing response shape. Only a scenario has a kind.
          (gethash "kind" summary) :null
          (gethash "entryInfo" summary) (gethash "entry" form))
    summary))

(defun %interface-selection (entries args)
  (let ((id (gethash "entry" args)))
    (cond
      (id (or (find (if (char= (char id 0) #\#) id (concatenate 'string "#" id))
                    entries :key (lambda (item) (gethash "id" item)) :test #'equal)
              (error "Unknown interface entry. Call taffish_get_app_interface with target and copy entries[].id into entry.")))
      ((or (gethash "scenario" args) (gethash "parameter" args))
       (or (find "#main" entries :key (lambda (p) (gethash "id" p)) :test #'equal)
           (error "Select an entry first."))))))

(defun %interface-entry-data (data process args)
  (let* ((form (gethash "taffish:form" process))
         (scenes (%json-get form "scenarios" #()))
         (key (gethash "scenario" args))
         (scene (and key (find key scenes :key (lambda (s) (gethash "key" s)) :test #'equal)))
         (field (gethash "parameter" args))
         (inputs (gethash "inputs" process))
         (query (gethash "query" args)))
    (when (and key (not scene))
      (error "Unknown scenario. Query target and entry, then copy scenarios[].key into scenario."))
    (setf (gethash "entry" data) (gethash "id" process)
          (gethash "baseCommand" data) (gethash "baseCommand" process)
          (gethash "coverage" data) (gethash "taffish:coverage" process)
          (gethash "formCoverage" data) :null
          (gethash "entryInfo" data) (%json-get form "entry" :null)
          (gethash "verification" data) (gethash "taffish:verification" process #())
          (gethash "rules" data) (gethash "rules" form #())
          (gethash "streams" data) (gethash "taffish:streams" process :null)
          (gethash "outputs" data) (gethash "outputs" process))
    (dolist (k '("effects" "groups" "slots" "aliases"))
      (setf (gethash k data) (gethash k form #())))
    (setf (gethash "streamBindings" data) (%interface-fields process "stdin" "stdout" "stderr")
          (gethash "defaultLexemes" data) (taf.core:interface-default-lexemes process))
    (when field
      (let ((param (find field inputs :key (lambda (p) (gethash "id" p)) :test #'equal)))
        (unless param (error "Unknown input. Query target and entry, then copy parameters[].id into parameter."))
        (setf (gethash "parameterId" data) field (gethash "parameter" data) param)))
    (cond
      (scene
       (setf (gethash "scenario" data) scene
             (gethash "results" data)
             (map 'vector (lambda (key)
                            (find key (gethash "results" form)
                                  :key (lambda (card) (gethash "key" card)) :test #'equal))
                  (gethash "results" scene #()))))
      ((not field)
       (setf (gethash "doc" data) (gethash "doc" process :null)
             (gethash "scenarios" data)
             (map 'vector (lambda (s) (%interface-fields s "key" "kind" "label" "level")) scenes))))
    (unless field
      (loop for item across inputs for id = (gethash "id" item)
            when (and (%interface-match-p query id item)
                      (or (not scene) (find id (gethash "inputs" scene)
                                            :key (lambda (ref) (gethash "input" ref)) :test #'equal)))
              collect (%interface-fields item "id" "label" "type" "default"
                                         "taffish:inputRole" "taffish:cli")))))

;; Cursors are short-lived read handles, never execution capabilities. Retain
;; only the binding digest, issuance id and part index.
(defvar *interface-cursors* nil)

(defun %interface-snapshot (data field args)
  (han.digest:sha256-string
   (%compact-json
    (vector field
            (map 'vector (lambda (k) (gethash k data :null))
                 '("profile" "revision" "appRef" "scope" "source" "commit" "review"
                   "interfaceSha256" "provenanceSha256" "slotResolution" "queryId"))
            (map 'vector (lambda (k) (gethash k args :null))
                 '("target" "version" "scope" "entry" "scenario" "parameter" "slot" "trail" "query" "limit" "compact" "pageBytes"))))))

(defun %interface-page-key (snapshot row part)
  (han.digest:sha256-string (format nil "~A/~D/~D" snapshot row part)))

(defun %interface-resume (data field args offset)
  ;; Even identical first-page requests start independent chains. Old clients
  ;; can still follow a cursor alone. Return its original id on every page.
  (let* ((cursor (gethash "cursor" args))
         (id (gethash "queryId" args))
         (record (and cursor (assoc cursor *interface-cursors* :test #'equal))))
    (if cursor
        (unless (and record (or (null id) (equal id (second record))))
          (error "Interface cursor expired or belongs to another query. Restart without queryId, cursor or offset."))
        (when (or id (plusp offset))
          (error "For a new selection omit queryId, cursor and offset. To continue the same query, pass nextCursor as cursor and nextOffset as offset.")))
    (setf (gethash "queryId" data)
          (if record (second record) (han.digest:octets-to-hex (han.host:secure-random-bytes 16))))
    (let ((snapshot (%interface-snapshot data field args))
          (part (if record (third record) 0)))
      (when (and cursor (not (equal cursor (%interface-page-key snapshot offset part))))
        (error "Interface selection changed. Restart without queryId, cursor or offset."))
      (values snapshot part))))

(defun %interface-issue (page)
  (let ((cursor (gethash "nextCursor" page)))
    (when (stringp cursor)
      (push (list cursor (gethash "queryId" page) (gethash "nextPart" page 0)) *interface-cursors*)
      (when (> (length *interface-cursors*) 64) (setf *interface-cursors* (subseq *interface-cursors* 0 64)))))
  page)

(defun %interface-fragment (data text snapshot offset part budget)
  ;; The frame is already ASCII JSON. Quoting it inside the fragment can
  ;; double its size. Count the actual encoded envelope before issuing a cursor.
  (let* ((length (length text))
         (frame (han.digest:sha256-string text))
         (end (min length (+ part (min 7600 (- budget 800))))))
    (unless (< part length) (error "Invalid interface continuation."))
    (loop
      (let* ((more (< end length))
             (next (if more offset (gethash "nextOffset" data)))
             (page (%interface-fields data "interfaceSha256" "provenanceSha256" "queryId")))
        (setf (gethash "status" page) "fragment"
              (gethash "frameSha256" page) frame
              (gethash "frameBytes" page) length
              (gethash "part" page) part
              (gethash "fragment" page) (subseq text part end)
              (gethash "notice" page) "Join fragments in order and verify frameSha256 before reading this JSON page."
              (gethash "nextOffset" page) next
              (gethash "nextPart" page) (if more end 0)
              (gethash "nextCursor" page)
              (if (integerp next) (%interface-page-key snapshot next (if more end 0)) :null))
        (when (<= (length (%compact-json page)) budget)
          (return (%interface-issue page)))
        (setf end (+ part (floor (- end part) 2)))
        (when (= end part) (error "Interface fragment metadata exceeds pageBytes."))))))

(defun %interface-compact-view (data)
  ;; Only advertise navigation and the selected definition. A scenario always
  ;; keeps all native rules, evidence, stream semantics and side effects.
  (let ((out (%interface-fields data "ok" "status" "appRef" "app" "scope" "source" "commit"
                                "profile" "revision" "interfaceSha256" "provenanceSha256"
                                "review" "reviewSha256" "entryCoverage" "explicitEntryRequired"
                                "entry" "baseCommand" "scenarios" "parameterId" "parameter"
                                "defaultLexemes")))
    (setf (gethash "compact" out) t
          (gethash "notice" out)
          "Lookup only. Entry rules, effects and evidence omitted. Read the full scenario before planning. Keep both digests and scope. Drop offset, queryId and cursor for new selections.")
    out))

(defun %interface-page (data field rows args)
  (let* ((compact (gethash "compact" args))
         (budget (gethash "pageBytes" args (if compact 4096 16384)))
         (data (if (and compact (not (gethash "scenario" args)))
                   (%interface-compact-view data) data))
         (offset (gethash "offset" args 0)) (total (length rows))
         (end (min total (+ offset (gethash "limit" args 10))))
         (snapshot nil) (part nil))
    (when (> offset total) (error "Interface offset is beyond the end."))
    (multiple-value-setq (snapshot part) (%interface-resume data field args offset))
    (setf (gethash "total" data) total (gethash "offset" data) offset)
    (loop
      (setf (gethash field data) (coerce (subseq rows offset end) 'vector)
            (gethash "nextOffset" data) (if (< end total) end :null)
            (gethash "nextCursor" data) (if (< end total) (%interface-page-key snapshot end 0) :null))
      ;; Han JSON escapes every non-ASCII character in its wire format.
      (let ((text (%compact-json data)))
        (when (<= (length text) budget)
          (when (plusp part) (error "Interface page changed."))
          (return (%interface-issue data)))
        ;; When even the metadata with [] would overflow, fragment this
        ;; whole selection once instead of repeating all rules for each row.
        (when (or (<= end (1+ offset))
                  (> (- (length text) (length (%compact-json (gethash field data))))
                     (- budget 2)))
          (return (%interface-fragment data text snapshot offset part budget))))
      (setf end (+ offset (floor (- end offset) 2))))))

(defun %interface-data (view args)
  (let* ((doc (%interface-document view))
         (entries (gethash "$graph" doc (vector doc)))
         (process (%interface-selection entries args))
         (query (gethash "query" args))
         (data (%json-object
                (cons "ok" t) (cons "status" "ready")
                (cons "appRef" (getf view :artifact)) (cons "app" (gethash "taffish:app" doc))
                (cons "scope" (string-downcase (getf view :scope)))
                (cons "source" (getf view :source)) (cons "commit" (or (getf view :commit) :null))
                (cons "interfaceSha256" (getf view :sha256)) (cons "revision" (getf view :revision))
                (cons "profile" (getf view :profile)) (cons "entryCoverage" (gethash "taffish:entryCoverage" doc))
                (cons "provenanceSha256" (getf view :provenance-sha256))
                (cons "review" (getf view :review))
                (cons "reviewSha256" (or (getf view :review-sha256) :null))
                (cons "baseLanguage" (gethash "taffish:baseLanguage" doc))
                (cons "entryBasis" (gethash "taffish:entryBasis" doc)))))
    (setf (gethash "notice" data)
          (cond ((gethash "scenario" args)
                 "Description only. Read scenario.inputs with inputScope. Unlisted inputs are outside a closed scenario and unresolved in an open one. common lists frequent inputs. Check types, defaults and rules for requirements. Empty outputs can still produce files or streams.")
                ((gethash "parameter" args)
                 "Parameter definition only. To check a use, call taffish_get_app_interface with the same target, version if supplied, scope, interfaceSha256 and entry. Omit parameter and pagination fields to list scenarios. Then repeat with parameter and the relevant scenarios[].key as scenario. Empty outputs can still produce files or streams.")
                (process
                 "Description only. Select scenario by scenarios[].key or parameter by parameters[].id. Empty outputs can still produce files or streams.")
                (t
                 "Description only. Query taffish_get_app_interface again with target and entry from entries[].id. Keep scope, interfaceSha256 and provenanceSha256. Drop pagination fields.")))
    (if process
        (setf (gethash "evidence" data) (gethash "taffish:evidence" doc))
        (setf (gethash "navigation" data) (gethash "taffish:navigation" doc #())
              (gethash "explicitEntryRequired" data)
              (not (find "#main" entries :key (lambda (p) (gethash "id" p)) :test #'equal))))
    (when (gethash "slot" args)
      (unless process (error "Slot lookup requires a help-v1 Flow."))
      (setf (gethash "slotResolution" data)
            (taf.core:flow-slot-help view process (gethash "scenario" args)
                                     (gethash "slot" args) (gethash "trail" args #()))))
    (if process
        (%interface-page data "parameters" (%interface-entry-data data process args) args)
        (%interface-page data "entries"
                         (loop for p across entries
                               when (or (%interface-match-p query (gethash "id" p) p)
                                        (some (lambda (a) (search query a :test #'char-equal))
                                              (%json-get (gethash "taffish:form" p) "aliases" #())))
                                 collect (%interface-entry-summary p)) args))))

(defun %call-get-app-interface (arguments)
  (%interface-check-arguments arguments)
  (let* ((view (taf.core:installed-interface-view
                (gethash "target" arguments) :version (gethash "version" arguments)
                :scope (if (equal "system" (gethash "scope" arguments)) :system :user)))
         (digest (gethash "interfaceSha256" arguments)))
    (cond
      ((not (eq (getf view :status) :ready))
       (let* ((reason (getf view :reason)) (issue (getf view :issue))
              (next (cond ((and (equal issue "unsupported") (equal (getf view :location) "/taffish:profile"))
                           "Only help-v1 is supported. Check the exact App release. Do not infer bindings.")
                          ((equal issue "unsupported")
                           "Use a consumer supporting the declared profile or feature. Do not guess bindings.")
                          ((equal issue "invalid")
                           "Check the indicated field against the exact App release. Do not infer a command.")
                          ((member reason '("missing" "not-adopted" "private" "template") :test #'equal)
                           (format nil "~A No typed plan. Read same-version help or use taffish_summarize_app_usage when available. With exact user argv, local Index and source, taffish_compile_app_invocation can preview the wrapper only."
                                   (cond ((member reason '("missing" "not-adopted") :test #'equal)
                                          "Check taffish_check_outdated in the original scope. A recommendation can be missing, unknown or in conflict. Record the installed version_id unchanged. Preview with taf upgrade --interfaces APP SELECTOR --dry-run --json. Use the matching selector (vv1.2.3-r1 for v1.2.3-r1) or replace APP SELECTOR with the exact versioned artifact name. Keep --system for system installs. Verify version_id and ask before any update.")
                                         ((equal reason "private") "Check the private project's bundled interface.")
                                         (t "A template has no verified usage."))))
                          ((equal reason "damaged")
                           "Check the installed generation with taffish_check_environment using check=hub. Preserve its provenance and recovery evidence.")
                          ((equal reason "inspection-failed")
                           "Check scope, read access and permission to start local probes. Installation state is unknown. Do not repair on this evidence.")
                          ((equal reason "not-installed") "Check installed versions and scope.")
                          ((equal reason "ambiguous") "Select an exact installed artifact.")
                          (t "Inspect local installation and interface provenance. Do not infer bindings."))))
         (%tool-error (format nil "Interface unavailable (~A). ~A" reason next)
                      (append (list :ok nil :status (getf view :status) :reason reason :next next
                                    :candidates (coerce (getf view :candidates) 'vector))
                              (when issue
                                (list :issue issue :location (getf view :location)
                                      :detail (getf view :detail)))))))
      ((and digest (not (equal digest (getf view :sha256))))
       (%tool-error "Interface changed. Restart the query." '(:ok nil :reason "interface-changed")))
      ((and (gethash "provenanceSha256" arguments)
            (not (equal (gethash "provenanceSha256" arguments) (getf view :provenance-sha256))))
       (%tool-error "Interface provenance changed. Restart the query and re-plan."
                    '(:ok nil :reason "provenance-changed")))
      (t (let ((data (%interface-data view arguments)))
           (%tool-success (%compact-json data) data))))))
