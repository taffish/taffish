(in-package :taf.core)

;;;; ============================================================
;;;; hub / info.lisp
;;;; ============================================================

(defun %hub-json-ref (object key &optional default)
  (han.json:get-json object key default))

(defun %hub-json-string (object key &optional default)
  (let ((value (%hub-json-ref object key default)))
    (cond
      ((eq value :null) nil)
      ((or (stringp value) (null value)) value)
      (t (princ-to-string value)))))

(defun %hub-json-integer-string (object key &optional default)
  (let ((value (%hub-json-ref object key default)))
    (cond
      ((null value) nil)
      ((eq value :null) nil)
      ((integerp value) (princ-to-string value))
      ((stringp value) value)
      (t (princ-to-string value)))))

(defun %hub-json-bool-string (object key)
  (multiple-value-bind (value present-p)
      (han.json:get-json object key)
    (if present-p
        (if value "yes" "no")
        "<unknown>")))

(defun %hub-json-bool-display-string (object key)
  (let ((value (%hub-json-bool-string object key)))
    (cond
      ((string= value "yes") (%hub-status-display :yes))
      ((string= value "no") (%hub-status-display :no))
      (t (%hub-message "value.unknown")))))

(defun %hub-normalize-version-id (version-id)
  (cond
    ((null version-id) nil)
    ((and (stringp version-id)
          (> (length version-id) 1)
          (char= (char version-id 0) #\v))
     (subseq version-id 1))
    (t version-id)))

(defun %hub-version-selector (id)
  "Pass an exact ID through a user selector that consumes one leading v."
  (if (%hub-string-prefix-p "v" id) (concatenate 'string "v" id) id))

(defun %hub-normalize-target (target label)
  (cond
    ((stringp target)
     (list :query target :version-id nil))
    ((and (consp target)
          (%hub-non-empty-string-p (getf target :query)))
     (list :query (getf target :query)
           :version-id (getf target :version-id)))
    (t
     (%hub-error "target-invalid"
                 :command label
                 :target (%hub-repr target)))))

(defun %hub-positional-version-id-p (word)
  ;; A complete ID may itself look like a versioned command. Defer only
  ;; that form until the Index or installed receipts are available.
  (and (%version-id-info word)
       (not (and (%hub-string-prefix-p "taf-" word)
                 (let ((split (search "-v" word :start2 4)))
                   (and split (%version-id-info (subseq word (+ split 2)))))))))

(defun %hub-positional-pair-p (items positionals-p)
  (and positionals-p (= 2 (length items))
       (notany (lambda (item) (getf item :version-id)) items)))

(defun %hub-id-or-artifact (items label artifact-p exact-p)
  (let ((query (getf (first items) :query))
        (value (getf (second items) :query)))
    (cond
      ((and artifact-p exact-p)
       (%hub-error "ambiguous-artifact" :command label :query query :value value))
      (artifact-p items)
      (t (list (list :query query :version-id value))))))

(defun %hub-normalize-targets (targets label &optional positionals-p)
  (let ((items (mapcar (lambda (target)
                         (%hub-normalize-target target label))
                       targets)))
    (unless items
      (%hub-error "target-missing" :command label))
    (if (and (%hub-positional-pair-p items positionals-p)
             (%hub-positional-version-id-p (getf (second items) :query)))
        (list (list :query (getf (first items) :query)
                    :version-id (getf (second items) :query)))
        items)))

(defun %hub-json-array-from-list (items)
  (coerce items 'vector))

(defun %hub-index-file (home)
  (%hub-index-current-file home))

(defun %hub-load-index (home &optional (label "info"))
  (let ((file (%hub-index-file home)))
    (unless (han.path:file-exists-p file)
      (%hub-error "index-missing"
                  :command label
                  :path (han.path:->namestring file)))
    (let ((index (han.json:read-json-file file)))
      (unless (han.json:json-object-p index)
        (%hub-error "index-not-object"
                    :command label
                    :path (han.path:->namestring file)))
      (unless (string= (or (%hub-json-string index "schema_version") "")
                       "taffish.index/v1")
        (%hub-error "index-schema"
                    :command label
                    :schema (or (%hub-json-string index "schema_version")
                                "<missing>")))
      index)))

(defun %hub-version-argument (id)
  "Encode an exact ID so it cannot be mistaken for an option or a second target."
  (if (or (%hub-string-prefix-p "-" id)
          (and (%hub-string-prefix-p "taf-" id) (not (%hub-positional-version-id-p id))))
      (concatenate 'string "v" id)
      (%hub-version-selector id)))

(defun %hub-version-display (id)
  (let ((selector (%hub-version-argument id)))
    (if (equal selector id) id (format nil "~A (~A)" id selector))))

(defun %hub-record-command-name (package-entry record)
  (let ((record-command (%hub-json-ref record "command"))
        (package-command (%hub-json-ref package-entry "command")))
    (or (and (han.json:json-object-p record-command)
             (%hub-json-string record-command "name"))
        (and (han.json:json-object-p package-command)
             (%hub-json-string package-command "name")))))

(defun %hub-record-artifact-name (package-entry record)
  (let ((command-name (%hub-record-command-name package-entry record))
        (version (%hub-json-string record "version"))
        (release (%hub-json-integer-string record "release")))
    (and (%hub-non-empty-string-p command-name)
         (%hub-non-empty-string-p version)
         (%hub-non-empty-string-p release)
         (format nil "~A-v~A-r~A" command-name version release))))

(defun %hub-version-id-info (version-id)
  (and (%hub-non-empty-string-p version-id)
       (%publish-release-info-from-tag (format nil "v~A" version-id))))

(defun %hub-version-id-newer-p (a b)
  (let ((order (%compare-version-ids a b)))
    ;; Tie-breaking is for deterministic display/alias order, not identity.
    (if (zerop order) (string> a b) (> order 0))))

(defun %hub-available-versions (versions)
  (format nil "~{~A~^, ~}"
          (mapcar #'%hub-version-display
                  (sort (han.json:json-keys versions) #'%hub-version-id-newer-p))))

(defun %hub-package-version-ids (package-entry)
  (let ((versions (%hub-json-ref package-entry "versions")))
    (when (han.json:json-object-p versions)
      (sort (copy-list (han.json:json-keys versions))
            #'%hub-version-id-newer-p))))

(defun %hub-format-version-list
    (version-ids latest-version-id selected-version-id)
  (format nil "~{~A~^, ~}"
          (mapcar
           (lambda (version-id)
             (let ((marks nil))
               (when (and latest-version-id
                          (string= version-id latest-version-id))
                 (push "latest" marks))
               (when (and selected-version-id
                          (string= version-id selected-version-id)
                          (not (and latest-version-id
                                    (string= version-id latest-version-id))))
                 (push "selected" marks))
               (if marks
                   (format nil "~A [~{~A~^, ~}]" (%hub-version-display version-id) (nreverse marks))
                   (%hub-version-display version-id))))
           version-ids)))

(defun %hub-find-artifact-target (packages query)
  (let ((found nil))
    (maphash
     (lambda (package-name package-entry)
       (when (and (null found)
                  (han.json:json-object-p package-entry))
         (let ((versions (%hub-json-ref package-entry "versions")))
           (when (han.json:json-object-p versions)
             (maphash
              (lambda (version-id record)
                (when (and (null found)
                           (han.json:json-object-p record)
                           (string= query
                                    (or (%hub-record-artifact-name
                                         package-entry record)
                                        "")))
                  (setf found
                        (list :package-name package-name
                              :package-entry package-entry
                              :version-id version-id
                              :record record))))
              versions)))))
     packages)
    found))

(defun %hub-info-package (index query label)
  (unless (%hub-non-empty-string-p query)
    (%hub-error "target-missing" :command label))
  (let ((packages (%hub-json-ref index "packages"))
        (commands (%hub-json-ref index "commands")))
    (unless (han.json:json-object-p packages)
      (%hub-error "index-missing-object" :command label :field "packages"))
    (unless (han.json:json-object-p commands)
      (%hub-error "index-missing-object" :command label :field "commands"))
    (multiple-value-bind (package-entry package-present-p)
        (han.json:get-json packages query)
      (let* ((command-entry nil)
             (command-present-p nil)
             (query-kind nil)
             (package-name nil)
             (default-version-id nil))
        (if package-present-p
            (setf query-kind :package
                  package-name query
                  default-version-id (%hub-json-string package-entry "latest"))
            (multiple-value-setq (command-entry command-present-p)
              (han.json:get-json commands query)))
        (when command-present-p
          (unless (han.json:json-object-p command-entry)
            (%hub-error "command-entry" :command label :query query))
          (setf query-kind :command
                package-name (%hub-json-string command-entry "package")
                default-version-id (%hub-json-string command-entry "version"))
          (multiple-value-setq (package-entry package-present-p)
            (han.json:get-json packages package-name)))
        (when (and (not package-present-p)
                   (not command-present-p))
          (let ((artifact (%hub-find-artifact-target packages query)))
            (when artifact
              (setf query-kind :artifact
                    package-name (getf artifact :package-name)
                    package-entry (getf artifact :package-entry)
                    package-present-p t
                    default-version-id (getf artifact :version-id)))))
        (unless package-present-p
          (%hub-error "not-found" :command label :query query))
        (unless (han.json:json-object-p package-entry)
          (%hub-error "package-entry"
                      :command label
                      :package package-name))
        (let ((versions (%hub-json-ref package-entry "versions")))
          (unless (han.json:json-object-p versions)
            (%hub-error "package-no-versions"
                        :command label
                        :package package-name))
          (values package-name package-entry versions query-kind default-version-id))))))

(defun %hub-missing-version (label package version versions)
  (%hub-error "package-version-missing" :command label :package package
              :version version :available (%hub-available-versions versions)))

(defun %hub-index-identity-p (record package id)
  ;; A redundant version_id must never redirect a selected key to another
  ;; installation. Older indexes can omit it or use a decimal release string.
  (let ((version (%hub-json-ref record "version"))
        (release (%hub-json-ref record "release")))
    (and (equal id (%hub-json-ref record "version_id" id))
         (equal package (%hub-json-ref record "name" package))
         (or (null version) (null release)
             (equal id (format nil "~A-r~A" version release))))))

(defun %hub-check-index-identity (record package id label)
  (unless (%hub-index-identity-p record package id)
    (%hub-error "index-identity" :command label :package package :version id)))

(defun %hub-resolve-info-target
    (index query requested-version-id &optional (label "info"))
  (multiple-value-bind (package entry versions kind default)
      (%hub-info-package index query label)
    (let ((id (or (%hub-normalize-version-id requested-version-id)
                  default (%hub-json-string entry "latest"))))
      (when (and (eq kind :artifact) (not (equal id default)))
        (%hub-error "exact-version-conflict" :command label :query query
                    :exact default :requested id))
      (unless (%hub-non-empty-string-p id)
        (%hub-error "package-no-latest" :command label :package package
                    :available (%hub-available-versions versions)))
      (multiple-value-bind (record present-p) (han.json:get-json versions id)
        (unless present-p
          (%hub-missing-version label package id versions))
        (unless (han.json:json-object-p record)
          (%hub-error "version-record" :command label :package package :version id))
        (%hub-check-index-identity record package id label)
        (list :query query :query-kind kind :package-name package
              :package-entry entry :version-id id :record record)))))

(defun %hub-upstream-version-id (versions package value label)
  (let ((best nil) (highest 0))
    (maphash
     (lambda (id record)
       (when (and (han.json:json-object-p record)
                  (equal value (%hub-json-ref record "version")))
         (%hub-check-index-identity record package id label)
         (let* ((raw (%hub-json-ref record "release"))
                (release (cond ((integerp raw) raw)
                               ((%publish-digit-string-p raw) (parse-integer raw)))))
           (unless (and release (plusp release)
                        (equal id (format nil "~A-r~D" value release)))
             (%hub-error "index-identity" :command label :package package :version id))
           (when (> release highest)
             (setf highest release best id)))))
     versions)
    best))

(defun %hub-index-targets (index items label positionals-p &key exact-only-p)
  ;; Only the CLI's two unqualified words need disambiguation. Arrays of
  ;; independent targets (including MCP requests) retain their exact meaning.
  (unless (%hub-positional-pair-p items positionals-p)
    (return-from %hub-index-targets items))
  (let ((query (getf (first items) :query))
        (value (getf (second items) :query)))
    (multiple-value-bind (package entry versions kind)
        (%hub-info-package index query label)
      (declare (ignore entry))
      (when (eq kind :artifact)
        (return-from %hub-index-targets items))
      (when (%version-id-info value)
        ;; Never retry an ID as an upstream version, even if absent.
        (return-from %hub-index-targets
          (%hub-id-or-artifact items label
                               (%hub-find-artifact-target (%hub-json-ref index "packages") value)
                               (nth-value 1 (gethash value versions)))))
      (when exact-only-p (return-from %hub-index-targets items))
      (let* ((packages (%hub-json-ref index "packages"))
             (target-p (or (nth-value 1 (gethash value packages))
                           (nth-value 1 (gethash value (%hub-json-ref index "commands")))
                           (%hub-find-artifact-target packages value)))
             (id (%hub-upstream-version-id versions package value label)))
        (cond
          ((and target-p id)
           (%hub-error "ambiguous-version" :command label :query query :value value))
          (target-p items)
          (id (list (list :query query :version-id (%hub-version-selector id))))
          (t (%hub-missing-version label package value versions)))))))

(defun %print-hub-info-field (label value)
  (when (and value (not (eq value :null)))
    (%print-display-fields (list (list (%hub-label label) (princ-to-string value)))
                           :min-label-width 15)))

(defun %hub-json-array-string (value)
  (cond
    ((or (null value) (eq value :null))
     nil)
    ((vectorp value)
     (format nil "~{~A~^, ~}" (loop for item across value collect item)))
    ((listp value)
     (format nil "~{~A~^, ~}" value))
    (t
     (princ-to-string value))))

(defun %hub-json-array-length (value)
  (cond
    ((or (null value) (eq value :null)) 0)
    ((or (vectorp value) (listp value)) (length value))
    (t 1)))

(defun %hub-short-summary (record)
  "One line of optional discovery text. Never shorten identity fields."
  (let ((meta (%hub-json-ref record "meta")))
    (when (han.json:json-object-p meta)
      (loop for key in '("summary" "description")
            for value = (%hub-json-ref meta key)
            when (stringp value) do
              (let ((line (string-trim '(#\Space #\Tab #\Return #\Newline) value)))
                (when (plusp (length line))
                  (return (substitute-if
                           #\Space (lambda (c) (< (char-code c) 32))
                           (if (> (length line) 160)
                               (concatenate 'string (subseq line 0 159) "…")
                               line)))))))))

(defun %print-hub-info-result (result &optional compact-p)
  (let* ((record (getf result :record))
         (package-entry (getf result :package-entry))
         (latest-version-id (%hub-json-string package-entry "latest"))
         (version-ids (%hub-package-version-ids package-entry))
         (command (%hub-json-ref record "command"))
         (runtime (%hub-json-ref record "runtime"))
         (paths (%hub-json-ref record "paths"))
         (container (%hub-json-ref record "container"))
         (smoke (%hub-json-ref record "smoke"))
         (source (%hub-json-ref record "source")))
    (%hub-print-message "info.header" :name (getf result :package-name))
    (%print-hub-info-field "summary" (%hub-short-summary record))
    (unless compact-p
      (%print-hub-info-field "scope"
                             (string-downcase (string (getf result :scope))))
      (%print-hub-info-field "query"
                             (format nil "~A (~A)"
                                     (getf result :query)
                                     (string-downcase
                                      (string (getf result :query-kind)))))
      (%print-hub-info-field "index" (getf result :index-file)))
    (%print-hub-info-field "latest" latest-version-id)
    (%print-hub-info-field
     "versions"
     (and version-ids
          (%hub-format-version-list
           version-ids
           latest-version-id
           (getf result :version-id))))
    (when compact-p
      (%print-hub-info-field "command" (%hub-record-command-name package-entry record))
      (%print-hub-info-field "kind" (%hub-json-string record "kind"))
      (%print-hub-info-field "version id" (getf result :version-id))
      (%print-hub-info-field "selector" (%hub-version-argument (getf result :version-id)))
      (return-from %print-hub-info-result nil))
    (%print-hub-info-field "name" (%hub-json-string record "name"))
    (%print-hub-info-field "kind" (%hub-json-string record "kind"))
    (%print-hub-info-field "version" (%hub-json-string record "version"))
    (%print-hub-info-field "release" (%hub-json-integer-string record "release"))
    (%print-hub-info-field "version id" (getf result :version-id))
    (%print-hub-info-field "interface recommendation" (getf result :interface-recommendation))
    (%print-hub-info-field "tag" (%hub-json-string record "tag"))
    (%print-hub-info-field "license" (%hub-json-string record "license"))
    (%print-hub-info-field "command"
                           (and (han.json:json-object-p command)
                                (%hub-json-string command "name")))
    (%print-hub-info-field "repository"
                           (%hub-json-string record "repository_url"))
    (%print-hub-info-field "repo slug"
                           (%hub-json-string record "repository_slug"))
    (when (han.json:json-object-p runtime)
      (%print-hub-info-field
       "runtime"
       (%hub-message
        "info.runtime"
        :pipe (%hub-json-bool-display-string runtime "pipe")
        :command-mode (%hub-json-bool-display-string runtime "command_mode"))))
    (when (han.json:json-object-p paths)
      (%print-hub-info-field "main" (%hub-json-string paths "main"))
      (%print-hub-info-field "help" (%hub-json-string paths "help"))
      (%print-hub-info-field "dockerfile" (%hub-json-string paths "dockerfile")))
    (when (han.json:json-object-p container)
      (%print-hub-info-field "container" (%hub-json-string container "image"))
      (%print-hub-info-field "image tag" (%hub-json-string container "image_tag"))
      (%print-hub-info-field "digest" (%hub-json-string container "digest"))
      (%print-hub-info-field
       "platforms"
       (%hub-json-array-string (%hub-json-ref container "platforms"))))
    (when (han.json:json-object-p smoke)
      (%print-hub-info-field
       "smoke"
       (%hub-message
        "info.smoke"
        :backend (or (%hub-json-string smoke "backend")
                     (%hub-message "value.unknown"))
        :timeout (or (%hub-json-integer-string smoke "timeout")
                     (%hub-message "value.unknown"))
        :exist (%hub-json-array-length (%hub-json-ref smoke "exist"))
        :test (%hub-json-array-length (%hub-json-ref smoke "test"))))
      (%print-hub-info-field
       "smoke exist"
       (%hub-json-array-string (%hub-json-ref smoke "exist")))
      (%print-hub-info-field
       "smoke test"
       (%hub-json-array-string (%hub-json-ref smoke "test"))))
    (when (han.json:json-object-p source)
      (%print-hub-info-field "source ref" (%hub-json-string source "ref"))
      (%print-hub-info-field "source commit" (%hub-json-string source "commit"))
      (%print-hub-info-field "source url" (%hub-json-string source "html_url")))
    nil))

(defun %hub-info-result (index scope home query version-id)
  (let ((target (%hub-resolve-info-target index query version-id)))
    (append (list :scope scope :home (%directory-namestring home)
                  :index-file (han.path:->namestring (%hub-index-file home))
                  :interface-recommendation (%hub-recommendation-text index (getf target :record)))
            target)))

(defun %hub-info-json-record (result)
  (let ((record (getf result :record)))
    (if (gethash "version_id" record)
        record
        (let ((copy (han.json:json-object (cons "version_id" (getf result :version-id)))))
          (maphash (lambda (key value) (setf (gethash key copy) value)) record)
          copy))))

(defun %hub-info-output (result compact-p)
  (unless compact-p (return-from %hub-info-output (%hub-info-json-record result)))
  (let ((record (getf result :record))
        (entry (getf result :package-entry))
        (id (getf result :version-id)))
    (han.json:json-object
     (cons "name" (getf result :package-name))
     (cons "version_id" id)
     (cons "selector" (%hub-version-argument id))
     (cons "latest" (or (%hub-json-string entry "latest") :null))
     (cons "versions" (%hub-json-array-from-list (%hub-package-version-ids entry)))
     (cons "command" (or (%hub-record-command-name entry record) :null))
     (cons "kind" (or (%hub-json-string record "kind") :null))
     (cons "summary" (or (%hub-short-summary record) :null)))))

(defun hub-info (&key
                   query
                   version-id
                   (scope :user)
                   user-home
                   system-home
                   json-p
                   compact-p
                   (verbose t))
  (let* ((normalized-scope (%normalize-taffish-scope scope))
         (user-home-path (%taffish-user-home user-home))
         (system-home-path (%taffish-system-home system-home))
         (home (%taffish-home :scope normalized-scope
                              :user-home user-home-path
                              :system-home system-home-path))
         (result (%hub-info-result (%hub-load-index home) normalized-scope
                                   home query version-id)))
    (when verbose
      (if json-p
          (format t "~A" (han.json:encode-json (%hub-info-output result compact-p)
                                               :indent (unless compact-p 2)))
          (%print-hub-info-result result compact-p)))
    result))

(defun hub-info-many (&key
                        targets
                        positionals-p
                        (scope :user)
                        user-home
                        system-home
                        json-p
                        compact-p
                        (verbose t))
  (let* ((normalized (%hub-normalize-targets targets "info" positionals-p))
         (normalized-scope (%normalize-taffish-scope scope))
         (home (%taffish-home :scope normalized-scope :user-home user-home
                              :system-home system-home))
         (index (%hub-load-index home))
         (items (%hub-index-targets index normalized "info" positionals-p))
         (results
           (mapcar (lambda (target)
                     (%hub-info-result index normalized-scope home
                                       (getf target :query) (getf target :version-id)))
                   items))
         (summary (list :scope scope
                        :target-count (length results)
                        :targets items
                        :results results
                        :json-p json-p)))
    (when verbose
      (if json-p
          (format t "~A"
                  (han.json:encode-json
                   (if (and positionals-p (null (rest results)))
                       (%hub-info-output (first results) compact-p)
                       (map 'vector (lambda (r) (%hub-info-output r compact-p)) results))
                   :indent (unless compact-p 2)))
          (loop for result in results
                for first-p = t then nil do
                  (unless first-p
                    (format t "~%"))
                  (%print-hub-info-result result compact-p))))
    summary))
