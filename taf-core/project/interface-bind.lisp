(in-package :taf.core)

;;;; One concrete, offline invocation of an already identity-checked interface.
;;;; Never evaluate CWL code. "ready" describes binding only, not authorization,
;;;; file availability, wrapper behavior or successful execution.

(defun %invocation-diagnostic (severity code field message)
  (han.json:json-object (cons "severity" severity) (cons "code" code)
                        (cons "field" field) (cons "message" message)))

(defun %invocation-stop (status code field message)
  (throw 'invocation-blocked
    (list :status status :argv #() :results #() :input-paths #() :output-paths #()
          :emitted #() :diagnostics (vector (%invocation-diagnostic "error" code field message)))))

(defun %invocation-limit (id)
  (%invocation-stop "unsupported" "argv_limit" id
                    "Maximum 4096 items, 32 KiB per word, 128 KiB per invocation."))

(defun %invocation-bytes (word id)
  (when (> (length word) 32768) (%invocation-limit id))
  (let ((n (loop for c across word for cp = (han.host:char-unicode-scalar c)
                 sum (cond ((or (null cp) (zerop cp) (= cp 10) (= cp 13))
                            (%invocation-stop "unsupported" "invalid_text" id
                                              "Invalid character for wrapper transport."))
                           ((< cp #x80) 1) ((< cp #x800) 2) ((< cp #x10000) 3) (t 4)))))
    (when (> n 32768) (%invocation-limit id))
    n))

(defun %invocation-process (document entry)
  (unless (and (equal (gethash "taffish:profile" document) "help-v1-draft5")
               (equal (gethash "taffish:status" document) "ready")
               (equal (gethash "cwlVersion" document) "v1.2"))
    (%invocation-stop "unsupported" "profile" "entry" "A ready draft5 interface is required."))
  (let* ((id (if (and (plusp (length entry)) (char= #\# (char entry 0)))
                 entry (concatenate 'string "#" entry)))
         (graph (gethash "$graph" document))
         (processes (or graph (vector document)))
         (ids (map 'list (lambda (p) (gethash "id" p)) processes))
         (index (position id ids :test #'equal))
         (process (and index (aref processes index)))
         (*interface-draft* 5)
         (*interface-namespaces* (gethash "$namespaces" document))
         (*interface-stale-translations* 0)
         (*interface-binding-notes* nil))
    (unless process
      (%invocation-stop "invalid" "unknown_entry" "entry" "Select a declared entry ID."))
    ;; Check the selected process again, including its exact expression library.
    (%cwl-check-process process ids (gethash "command" (gethash "taffish:app" document))
                        :ready id (null graph))
    process))

(defun %invocation-values (inputs raw)
  (unless (hash-table-p raw)
    (%invocation-stop "invalid" "input_object" "values" "Expected an object keyed by input ID."))
  (dolist (id (han.json:json-keys raw))
    (unless (gethash id inputs)
      (%invocation-stop "invalid" "unknown_input" id "Unknown input ID.")))
  ;; Give actionable diagnostics before using the author's effective-value model.
  (dolist (id (han.json:json-keys inputs))
    (let* ((param (gethash id inputs))
           (value (gethash id raw :missing)))
      (unless (and (%form-absent-p value) (%cwl-present-p param "default"))
        (unless (%interface-type-accepts-p (gethash "type" param)
                                           (if (eq value :missing) :null value))
          (if (eq value :missing)
              (%invocation-stop "needs_input" "missing_input" id "A required input is missing.")
              (%invocation-stop "invalid" "wrong_type" id "Value does not match the declared type."))))))
  (%form-effective-inputs inputs raw "values"))

(defun %invocation-rule-state (rule raw effective)
  (let* ((when-fn (%form-rule-condition rule))
         (applies (or (null when-fn) (funcall when-fn raw effective))))
    (cond ((null applies) t)
          ((eq applies :unknown) :unknown)
          (t (funcall (%form-rule-assert rule) raw effective)))))

(defun %invocation-unfilled (predicate raw effective)
  ;; Give a useful follow-up for positive requirements such as count >= 1
  ;; on a default-empty array. A supplied empty list is a real value.
  (let ((op (gethash "op" predicate)))
    (cond ((member op '("all" "any") :test #'equal)
           (some (lambda (p) (%invocation-unfilled p raw effective)) (gethash "args" predicate)))
          ((or (member op '("defined" "emitted" "supplied") :test #'equal)
               (and (equal op "count") (plusp (gethash "min" predicate 0))))
           (let* ((id (gethash "input" (gethash "ref" predicate)))
                  (value (gethash id effective)))
             (when (and (not (%cwl-present-p raw id))
                        (or (equal op "supplied") (eq value :null)
                            (and (equal op "count") (han.json:json-array-p value)
                                 (< (length value) (gethash "min" predicate)))))
               id))))))

(defun %invocation-rules (object inputs raw effective scope)
  (loop for (id . rule) in (%form-rules object inputs scope)
        for node across (gethash "rules" object)
        for state = (%invocation-rule-state rule raw effective)
        for code = (if (eq state :unknown) "rule_unknown" "rule_failed")
        for field = (%cwl-at scope id)
        unless (eq state t)
          collect (cond
                    ((not (%form-rule-hard-p rule))
                     (%invocation-diagnostic "warning" code field (gethash "doc" node)))
                    ((eq state :unknown)
                     (%invocation-stop "unsupported" code field (gethash "doc" node)))
                    (t (let ((missing (%invocation-unfilled (gethash "assert" node) raw effective)))
                         (%invocation-stop (if missing "needs_input" "invalid")
                                           code (or missing field) (gethash "doc" node)))))))

(defun %invocation-results (form scene inputs raw effective)
  (coerce
   (loop for key across (gethash "results" scene)
         for card = (find key (gethash "results" form) :key (lambda (v) (gethash "key" v))
                          :test #'equal)
         for condition = (gethash "when" card)
         for state = (or (null condition)
                         (funcall (%form-predicate condition inputs key) raw effective))
         when state collect
           (let* ((ref (gethash "pathFrom" card))
                  (path (when ref (%form-lookup effective (%form-reference ref inputs key))))
                  (item (han.json:json-object
                         (cons "key" key) (cons "kind" (gethash "kind" card))
                         (cons "quantity" (gethash "quantity" card))
                         (cons "doc" (gethash "doc" card))
                         (cons "condition" (if (eq state :unknown) "unknown" "active")))))
             (when (and (eq state t) (%cwl-nonblank-p path) (not (equal path "-")))
               (setf (gethash "path" item) path))
             item))
   'vector))

(defun %invocation-collection-restriction (results paths)
  ;; A side-effect card is a warning for review, never an artifact. A file
  ;; needs both an active, single-file card and the corresponding bound path.
  (let ((remaining (coerce paths 'list)) (declared nil))
    (loop for item across results
          for kind = (gethash "kind" item)
          for path = (gethash "path" item)
          do (cond
               ((not (equal (gethash "condition" item) "active"))
                (return-from %invocation-collection-restriction
                  "A result condition could not be established."))
               ((equal kind "side-effect"))
               ((member kind '("stdout" "stderr") :test #'equal)
                (setf declared t))
               ((and (equal kind "file") (equal (gethash "quantity" item) "one")
                     path (member path remaining :test #'equal))
                (setf declared t remaining (remove path remaining :test #'equal :count 1)))
               (t (return-from %invocation-collection-restriction
                    "Only streams and single files with an explicit bound path can be collected."))))
    (cond (remaining "A bound output path has no matching active result card.")
          ((not declared) "No collectable result was declared for this invocation."))))

(defun %invocation-safe-word (word id)
  ;; This is a conservative subset for unencoded static fragments and plain
  ;; bindings shared by argv and shell-text wrappers. Do not add hidden quoting.
  (unless (and (%cwl-nonblank-p word)
               (every (lambda (c)
                        (or (%ascii-alpha-char-p c) (%cwl-ascii-digit-p c)
                            (find c "._+@%:=-,/")))
                      word))
    (%invocation-stop "unsupported" "unverified_transport" id
                      "This unencoded word cannot be verified across wrapper layers."))
  word)

(defun %invocation-join (words separator id)
  ;; Bound separator expansion before allocating a command word.
  (when (> (+ (* (1- (length words)) (length separator))
              (loop for s in words sum (length s))) 32768)
    (%invocation-limit id))
  (han.host:with-character-output-to-string (out)
    (loop for word in words for i from 0 do
      (unless (zerop i) (write-string separator out))
      (write-string word out))))

(defun %invocation-string (v id)
  (cond ((stringp v) v)
        ((hash-table-p v)
         (let ((path (gethash "path" v)))
           (unless (and (%cwl-nonblank-p path)
                        (member (gethash "class" v) '("File" "Directory") :test #'equal)
                        (not (or (gethash "secondaryFiles" v) (gethash "listing" v)
                                 (gethash "contents" v))))
             (%invocation-stop "unsupported" "resource_staging" id
                               "Use a concrete local path without staging or companion files."))
           path))
        (t (han.json:encode-json v :indent nil))))

(defun %invocation-encoded (id binding value items)
  ;; %cwl-binding and %cwl-check-encoding validate all six exact signatures.
  (let ((expression (gethash "valueFrom" binding))
        (separator (gethash "itemSeparator" binding)))
    (when (> (loop for item in items sum (%invocation-bytes item id)) 131072)
      (%invocation-limit id))
    (unless (or (null expression) (%form-encoding-domain-p value expression))
      (%invocation-stop "unsupported" "encoding_domain" id "Outside the fixed encoding domain."))
    (cond ((member expression '("$(tf_csv_v1(self))" "$(tf_csv_word_v1(self))") :test #'equal)
           (setf items (list (%invocation-join
                              (loop for s in items collect (%iv-quoted s #\" "\"\"")) "," id))))
          (separator (setf items (list (%invocation-join items separator id)))))
    (if (and expression (not (equal expression "$(tf_csv_v1(self))")))
        (loop for s in items collect (%iv-quoted s #\' "'\"'\"'"))
        (loop for s in items collect (%invocation-safe-word s id)))))

(defun %invocation-bind (id param value)
  (let* ((binding (gethash "inputBinding" param))
         (prefix (and binding (gethash "prefix" binding)))
         (shape (%form-bare-shape (gethash "type" param)))
         (item (%cwl-item shape))
         (array-p (han.json:json-array-p value))
         (role (or (gethash "taffish:inputRole" param) (gethash "taffish:role" param))))
    (when (and array-p (> (length value) 4096)) (%invocation-limit id))
    (when (or (eq value :null) (and array-p (zerop (length value))))
      (return-from %invocation-bind nil))
    (when (or (null binding) (%cwl-tag-p item :record) (gethash "secondaryFiles" param))
      (%invocation-stop "unsupported" "missing_binding" id
                        "No verified direct binding for this input."))
    (when prefix (%invocation-bytes prefix id) (%invocation-safe-word prefix id))
    (when (equal shape "boolean")
      (let ((cli (gethash "taffish:cli" param)))
        (when (and value
                   (or (not prefix)
                       (and cli (not (member prefix (list (gethash "long" cli) (gethash "short" cli))
                                             :test #'equal)))))
          (%invocation-stop "unsupported" "boolean_flag" id "No verified boolean flag.")))
      (return-from %invocation-bind (when value (list prefix))))
    (when (and (equal item "boolean") (not (gethash "itemSeparator" binding)))
      (%invocation-stop "unsupported" "boolean_array" id
                        "The binding would discard individual boolean values."))
    (let* ((items (if array-p (loop for v across value collect (%invocation-string v id))
                      (list (%invocation-string value id))))
           (words (%invocation-encoded id binding value items))
           (input-p (or (member role '("input-path" "input-path-or-stdin" "directory-path") :test #'equal)
                        (member item '("File" "Directory") :test #'equal)))
           (output-p (equal role "output-path")))
      (when (and (or input-p output-p) (not (every #'%cwl-nonblank-p items)))
        (%invocation-stop "invalid" "empty_path" id "A path cannot be empty."))
      (when (and input-p (member "-" items :test #'equal))
        (%invocation-stop "unsupported" "stdin_marker" id
                          "A stdin marker needs a verified data source and position."))
      (when (and (null prefix) (not (eq (%form-scalar-class item) :number))
                 (some (lambda (s) (and (plusp (length s)) (char= #\- (char s 0)))) items))
        (%invocation-stop "unsupported" "ambiguous_position" id
                          "A positional word may be interpreted as an option."))
      (values (cond ((null prefix) words)
                    ((gethash "separate" binding t) (cons prefix words))
                    ((and array-p (not (gethash "itemSeparator" binding)))
                     (%invocation-stop "unsupported" "array_prefix" id "Ambiguous array prefix."))
                    (t (list (concatenate 'string prefix (first words)))))
              (when input-p items)
              (when output-p (remove "-" items :test #'equal))))))

(defun %invocation-command (process inputs effective)
  ;; IDs are local ASCII fragments. Stable sorting after json-keys gives
  ;; position then lexical ID, independent of presentation or hash order.
  (let* ((base (gethash "baseCommand" process))
         (ids (stable-sort (han.json:json-keys inputs) #'<
                           :key (lambda (id)
                                  (let ((b (gethash "inputBinding" (gethash id inputs))))
                                    (if b (gethash "position" b 0) 0)))))
         (tokens nil) (emitted nil) (reads nil) (writes nil)
         (count (length base)) (bytes 0))
    (when (> count 4096) (%invocation-limit "baseCommand"))
    (loop for word across base do
      (incf bytes (1+ (%invocation-bytes word "baseCommand")))
      (when (> bytes 131072) (%invocation-limit "baseCommand"))
      (%invocation-safe-word word "baseCommand"))
    (dolist (id ids)
      (multiple-value-bind (words in out)
          (%invocation-bind id (gethash id inputs) (gethash id effective))
        (when words (push id emitted))
        (dolist (word words)
          (incf bytes (1+ (%invocation-bytes word id)))
          (when (or (> (incf count) 4096) (> bytes 131072)) (%invocation-limit id))
          (push word tokens))
        (dolist (path in) (push path reads))
        (dolist (path out) (push path writes))))
    (let ((argv (concatenate 'vector base (nreverse tokens))))
      (when (and (> (length argv) 1)
                 (member (aref argv 1) '("--compile" "--help" "-h" "--version" "-v" "--")
                         :test #'equal))
        (%invocation-stop "unsupported" "launcher_option" "entry"
                          "The wrapper intercepts this first argument."))
      (list :argv argv :base-command base :emitted (coerce (nreverse emitted) 'vector)
            :input-paths (coerce (nreverse reads) 'vector)
            :output-paths (coerce (nreverse writes) 'vector)))))

(defun %invocation-plan (process scenario raw)
  (let* ((inputs (%cwl-parameters (gethash "inputs" process) "inputs"))
         (form (gethash "taffish:form" process))
         (scene (find scenario (gethash "scenarios" form)
                      :key (lambda (s) (gethash "key" s)) :test #'equal)))
    (unless scene
      (%invocation-stop "invalid" "unknown_scenario" "scenario" "Select a declared scenario key."))
    (when (equal (gethash "kind" scene) "navigation")
      (%invocation-stop "unsupported" "navigation" "entry" "Select a callable entry."))
    (let* ((stdin (gethash "stdin" (gethash "context" scene)))
           (effective (%invocation-values inputs raw))
           (diagnostics (append (%invocation-rules form inputs raw effective "native")
                                (%invocation-rules scene inputs raw effective "scenario")))
           (results (%invocation-results form scene inputs raw effective)))
      (when (or (equal stdin "required")
                (some (lambda (k) (gethash k process)) '("stdin" "stdout" "stderr")))
        (%invocation-stop "unsupported" "stream_context" "context"
                          "An independent verified stream context is required."))
      (let* ((command (%invocation-command process inputs effective))
             (restriction (%invocation-collection-restriction results (getf command :output-paths))))
        (list* :status "ready" :diagnostics (coerce diagnostics 'vector)
               :results results :stdin stdin :effective effective
               (if restriction (list* :collection-restriction restriction command) command))))))

(defun %iv-transport (iv process)
  ;; Execution consumers have a narrower contract than the logical binder.
  ;; Reuse the existing verified wrapper subset. Require an exact match, not
  ;; a re-encoding or a best-effort rewrite of the help-v1 words.
  (let ((inputs (%cwl-parameters (gethash "inputs" process) "inputs")))
    (loop for param across (gethash "inputs" process)
          for shape = (%form-bare-shape (gethash "type" param))
          for binding = (gethash "inputBinding" param)
          when (or (%cwl-tag-p (%cwl-item shape) :record)
                   (and binding (gethash "itemSeparator" binding)))
            do (%invocation-stop "unsupported" "transport_subset" (gethash "id" param)
                                 "No verified wrapper transport for this group or list."))
    (let ((command (%invocation-command process inputs (gethash "effective" iv))))
      (unless (%form-equal (getf command :argv) (gethash "words" iv))
        (%invocation-stop "unsupported" "transport_difference" "entry"
                          "The wrapper cannot guarantee the exact logical words."))
      command)))

(defun %iv-restriction (report process command)
  (let* ((form (gethash "taffish:form" process)) (entry (gethash "entry" form))
         (required (gethash "requires" report)))
    (cond
      ((not (equal (gethash "dispatch" entry) "program"))
       "Only direct program dispatch can be compiled for execution.")
      ((or (eq required :null) (plusp (length required)))
       "Noninteractive operation is not established.")
      ((or (not (equal (gethash "stdinRequirement" report) "unused"))
           (some (lambda (key) (gethash key process)) '("stdin" "stdout" "stderr")))
       "Stream mapping must be verified independently.")
      ((or (plusp (length (gethash "gaps" report)))
           (not (equal "complete" (gethash "effectsCoverage" report)))
           (plusp (length (gethash "risks" report)))
           (not (equal "conditional" (gethash "prediction" report))))
       "Review unresolved coverage, output conditions and effects before execution.")
      (t (%invocation-collection-restriction (gethash "resultCards" report)
                                            (getf command :output-paths))))))

(defun %iv-plan (document entry scenario values context)
  (let ((process (%iv-process-for document entry)))
    (unless (and process (%iv-find scenario (gethash "scenarios" (gethash "taffish:form" process))))
      (%invocation-stop "invalid" "unknown_use" "scenario" "Select a declared entry and use."))
    (let* ((report (evaluate-interface-invocation document entry scenario values context))
           (state (gethash "state" report))
           (command
             (catch 'invocation-blocked
               (unless (gethash "planReady" report)
                 (%invocation-stop (if (equal state "preview") "unsupported" state)
                                   "not_ready" "entry" "See the current use, risks and diagnostics."))
               (%iv-transport report process))))
      (if (getf command :status)
          (progn
            (setf (getf command :diagnostics)
                  (concatenate 'vector (gethash "diagnostics" report) (getf command :diagnostics)))
            (list* :assessment report command))
          (let ((restriction (%iv-restriction report process command)))
            (list* :assessment report :status "ready" :diagnostics (gethash "diagnostics" report)
                   :results (gethash "resultCards" report) :stdin (gethash "stdinRequirement" report)
                   :effective (gethash "effective" report)
                   (if restriction (list* :collection-restriction restriction command) command)))))))

(defun plan-interface-invocation (document entry scenario values &optional context)
  "Produce a non-executing wrapper argv plan for a verified installed document."
  (catch 'invocation-blocked
    (unless (and (%cwl-nonblank-p entry) (%cwl-nonblank-p scenario))
      (%invocation-stop "needs_input" "select_scenario" "scenario"
                        "Provide the entry ID and scenario key."))
    (handler-case
        (if (equal (gethash "taffish:profile" document) "help-v1")
            (%iv-plan document entry scenario values context)
            (%invocation-plan (%invocation-process document entry) scenario values))
      (error ()
        (%invocation-stop "unsupported" "interface_contract" "entry"
                          "The selected entry cannot be verified by this consumer.")))))
