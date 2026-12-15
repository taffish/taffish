(in-package :taf.core)

;;;; One hop, through a verified local view. No Index, download, repair,
;;;; implicit child selection, shell evaluation or transfer of permissions.

(defun %flow-node (app id)
  (format nil "~A ~A ~A ~A ~A" (gethash "repository" app) (gethash "appName" app)
          (gethash "version" app) (gethash "command" app) id))

(defun %flow-query (view process)
  (han.json:json-object
   (cons "target" (getf view :artifact)) (cons "scope" (string-downcase (getf view :scope)))
   (cons "interfaceSha256" (getf view :sha256)) (cons "entry" (gethash "id" process))))

(defun %flow-child (command version-id scope)
  (let ((view (installed-interface-view command :version (%hub-version-selector version-id)
                                                :scope scope)))
    (cond ((not (eq :ready (getf view :status))) (values nil (getf view :reason)))
          ((not (equal "help-v1" (getf view :profile))) (values nil "legacy-profile"))
          (t view))))

(defun %flow-provided-valid-p (refs process)
  (let ((inputs (%cwl-parameters (gethash "inputs" process) "inputs")))
    (handler-case
        (every (lambda (ref) (%help-ref ref inputs "provided")) refs)
      (%interface-problem () nil))))

(defun flow-slot-help (view process scenario key &optional (trail #()))
  "Resolve only the selected slot of a checked parent. TRAIL lists ancestors
excluding this parent. Provided fields are declarations, not overrides."
  (let* ((form (gethash "taffish:form" process))
         (slot (%iv-find key (gethash "slots" form)))
         (doc (getf view :document))
         (parent (%flow-node (gethash "taffish:app" doc) (gethash "id" process))))
    (unless (and (equal "help-v1" (getf view :profile)) slot
                 (find scenario (gethash "uses" slot) :test #'equal))
      (error "Select a declared slot for the current help-v1 entry and scenario."))
    (let* ((target (gethash "target" slot))
           (refs (gethash "provided" slot #()))
           (path (concatenate 'vector trail (vector parent)))
           (id (and target (gethash "entry" target)))
           (child (and target (%flow-node target id)))
           (result (han.json:json-object
                    (cons "slot" key) (cons "target" (or target :null))
                    (cons "provided" refs) (cons "overrideProven" nil)
                    (cons "helpResolved" nil) (cons "forwarded" nil)
                    (cons "trail" path) (cons "cycle" nil))))
      (flet ((stop (reason)
               (setf (gethash "reason" result) reason)
               (return-from flow-slot-help result)))
        (unless target (stop "undeclared-target"))
        (when (or (find parent trail :test #'equal) (find child path :test #'equal))
          (setf (gethash "cycle" result) t)
          (stop "cycle"))
        (when (> (length path) 32) (stop "depth-limit"))
        (multiple-value-bind (local reason)
            (%flow-child (gethash "command" target) (gethash "version" target) (getf view :scope))
          (unless local (stop reason))
          (let* ((definition (getf local :document))
                 (entry (%iv-process-for definition id)))
            (unless (and entry (equal child (%flow-node (gethash "taffish:app" definition) id)))
              (stop "target-mismatch"))
            (unless (%flow-provided-valid-p refs entry) (stop "provided-mismatch"))
            (setf (gethash "helpResolved" result) t
                  (gethash "helpQuery" result) (%flow-query local entry)
                  (gethash "revision" result) (getf local :revision)
                  (gethash "source" result) (getf local :source)
                  (gethash "review" result) (getf local :review)
                  (gethash "provenanceSha256" result) (getf local :provenance-sha256))
            result))))))

;; Associate only explicit, unambiguous prefixes with their source words.
;; This is not the inverse of CWL binding. Positional inputs, arbitrary shell
;; expansions, combined flags and custom decoders cannot be inferred this way.
(defun %flow-literal (word)
  (when (equal "literal" (getf word :kind)) (getf word :value)))

(defun %flow-matching-entries (view args)
  (let ((doc (getf view :document)))
    (loop for entry across (gethash "$graph" doc (vector doc))
          for words = (gethash "baseCommand" entry)
          when (and (<= (1- (length words)) (length args))
                    (loop for i from 1 below (length words)
                          always (equal (aref words i) (%flow-literal (aref args (1- i))))))
            collect entry)))

(defun %flow-options (inputs args start)
  (let ((prefixes (make-hash-table :test #'equal))
        (seen (make-hash-table :test #'equal)))
    (loop for p across inputs for binding = (gethash "inputBinding" p)
          for prefix = (and binding (gethash "prefix" binding))
          when prefix do (push p (gethash prefix prefixes)))
    (loop with i = start while (< i (length args))
          for word = (%flow-literal (aref args i))
          for options = (gethash word prefixes)
          do (unless (and options (null (cdr options)) (not (equal word "--")))
               (return (values seen i)))
             (let* ((p (first options)) (id (gethash "id" p))
                    (type (%cwl-nonnull (%interface-type-shape (gethash "type" p))))
                    (flag (equal type "boolean")))
               (unless (or flag (and (or (stringp type) (%cwl-tag-p type :enum))
                                     (gethash "separate" (gethash "inputBinding" p) t)
                                     (< (1+ i) (length args))))
                 (return (values seen i)))
               (incf i)
               (let ((value (if flag (list :kind "literal" :value t) (aref args i))))
                 (when (or (member (getf value :kind) '("argv" "block" "dynamic") :test #'equal)
                           (and (not flag) (gethash (%flow-literal value) prefixes)))
                   (return (values seen (1- i))))
                 (push value (gethash id seen))
                 (unless flag (incf i))
                 (unless (equal "literal" (getf value :kind))
                   (return (values seen (1- i))))))
          finally (return (values seen i)))))

(defun %flow-fields (process args use)
  (let* ((inputs (gethash "inputs" process))
         (start (1- (length (gethash "baseCommand" process)))))
    (multiple-value-bind (seen end) (%flow-options inputs args start)
      (let ((partial (< end (length args))))
        (list :unresolved-from (if partial end :null)
              :inputs
              (map 'vector
                   (lambda (p)
                     (let* ((id (gethash "id" p)) (words (gethash id seen))
                            (shape (%interface-type-shape (gethash "type" p)))
                            (required (not (or (%cwl-tag-p shape :nullable)
                                               (%cwl-present-p p "default")))))
                       (list :id id :required-by-type required
                             :listed (if use
                                         (some (lambda (ref) (equal id (gethash "input" ref)))
                                               (gethash "inputs" use))
                                         :null)
                             :source (cond ((rest words) "repeated")
                                           (words (getf (first words) :kind))
                                           (partial "unknown")
                                           (required "check-required")
                                           (t "not-observed"))
                             :words (coerce (reverse words) 'vector))))
                   inputs))))))

(defun flow-step-help (step &key (scope :user) entry scenario)
  "Describe a source step in a selected local scope. A matched launcher
does not prove what a later shell will resolve or what an App will accept."
  (let ((command (getf step :command)) (args (getf step :arguments)))
    (unless (and (stringp command) (%string-prefix-p "taf-" command))
      (return-from flow-step-help (list :status "dynamic")))
    (multiple-value-bind (view reason) (%flow-child command nil scope)
      (unless view (return-from flow-step-help (list :status "unavailable" :reason reason)))
      (let* ((matches (%flow-matching-entries view args))
             (process (if entry (find entry matches :key (lambda (p) (gethash "id" p)) :test #'equal)
                          (and (null (rest matches)) (first matches))))
             (form (and process (gethash "taffish:form" process)))
             (use (and scenario form (%iv-find scenario (gethash "scenarios" form))))
             (identity (list :app-ref (getf view :artifact)
                             :interface-sha256 (getf view :sha256)
                             :version-source (if (equal command (getf view :artifact)) "explicit" "local-alias"))))
        (unless process
          (return-from flow-step-help
            (append identity (list :status "select-entry"
                                   :candidates (map 'vector (lambda (p) (gethash "id" p)) matches)))))
        (when (and scenario (not use)) (error "Unknown child scenario."))
        (append identity
                (list :status "observations" :help-query (%flow-query view process)
                      :override-proven nil :stdin (if use (gethash "stdin" (gethash "context" use)) :null)
                      :notice "Static prefix observations only. Check the child use, rules, streams and any forwarded arguments.")
                (%flow-fields process args use))))))
