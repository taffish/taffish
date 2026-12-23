(in-package :taf.core)

;;;; Read-only projections. The installed generation is independent of both
;;;; the Index recommendation and the disposable download cache.

(defun %hub-interface-directory (entry)
  (han.path:join-path (han.path:parent-directory-pathname (getf entry :metadata-file)) "interfaces/"))

(defun %hub-interface-directories (entries)
  ;; Most pre-interface installations have no such directory. Probe them
  ;; together, without running a subprocess or parsing a project per App.
  (handler-case (%catalog-read-only-probes nil (mapcar #'%hub-interface-directory entries))
    (%catalog-error () nil) (file-error () nil) (stream-error () nil)))

(defun %hub-active-interface (entry scope &optional inspection)
  (let ((view (handler-case
                  (%view-guard
                   (lambda ()
                     (if (%catalog-path-present-p (%hub-interface-directory entry) "directory" t)
                         (%view-read-installation entry scope inspection t)
                         (list :status :unavailable :reason "missing"))))
                (%interface-problem (e)
                  (list :status :invalid :reason (%interface-issue-name e)))
                (simple-error () (list :status :invalid :reason "interface")))))
    ;; Only the local comparison needs the unabridged record.
    (values (loop for key in '(:status :reason :source :revision :sha256 :provenance-sha256 :profile :review)
                  append (list key (getf view key)))
            (getf view :provenance))))

(defun %hub-interface-recommendation (index record)
  (multiple-value-bind (kind entry) (%catalog-choice index record)
    (case kind
      ((:bundled :catalog)
       (let ((catalog-p (eq kind :catalog)))
         (values (list :source (string-downcase kind)
                       :revision (gethash (if catalog-p "description_revision" "revision") entry)
                       :sha256 (%catalog-sha (if catalog-p (gethash "interface" entry) entry)))
                 (and catalog-p entry))))
      (otherwise (%hub-interface-absence kind)))))

(defun %hub-recommendation-text (index record)
  (let ((choice (%hub-interface-guard (lambda () (%hub-interface-recommendation index record)))))
    (cond ((getf choice :source)
           (format nil "~A rev-~D" (getf choice :source) (getf choice :revision)))
          ((eq :invalid (getf choice :status))
           (%hub-message "interface.invalid" :reason (getf choice :reason) :detail ""))
          ((not (equal "not-synced" (getf choice :reason)))
           (%hub-message (format nil "interface.~A" (getf choice :reason)))))))

(defun %hub-interface-change (old choice catalog)
  ;; Share the installer's revision, same-text source change and archive
  ;; conflict rules. This partial candidate is never written.
  (let ((candidate (han.json:json-object
                    (cons "profile" "help-v1") (cons "source" (getf choice :source))
                    (cons "description_revision" (getf choice :revision))
                    (cons "interface_sha256" (getf choice :sha256))
                    (cons "catalog" (han.json:json-object (cons "entry" catalog))))))
    (case (%hub-interface-action old candidate t)
      (:adopt (list :status :outdated))
      (:keep (list :status :current))
      (:downgrade (%hub-interface-failure "downgrade"))
      (otherwise (%hub-interface-failure "revision-conflict")))))

(defun %hub-interface-comparison (home scope index entry record active old)
  (let ((receipt (getf entry :metadata)))
    (cond
      ((%hub-upgrade-local-project-entry-p entry) (%hub-interface-absence :private))
      ((not (hash-table-p record)) (list :status :unavailable :reason "missing-index"))
      (t
       (multiple-value-bind (choice catalog) (%hub-interface-recommendation index record)
         (when (getf choice :status) (return-from %hub-interface-comparison choice))
         (%catalog-ensure
          (and (equal (gethash "name" record) (getf entry :package-name))
               (equal (gethash "version_id" record) (getf entry :version-id))
               (equal (gethash "repository_url" record) (gethash "repository_url" receipt))
               (equal (gethash "scope" receipt) (string-downcase scope))
               (equal (han.json:get-json (gethash "command" record) "name") (getf entry :command-base))
               (%hub-interface-verified-commit record receipt))
          "identity" "The installed release does not match this Index recommendation.")
         (let* ((change (if (or (eq (getf active :status) :invalid)
                                (equal "inspection-failed" (getf active :reason)))
                            (list :status (getf active :status) :reason (getf active :reason))
                            (%hub-interface-change old choice catalog)))
                ;; Trust in the recommendation is separate from the health
                ;; of the installed generation, even at the same revision.
                (preview (when (and catalog (member (getf change :status) '(:outdated :current)))
                           (%hub-preview-interface
                            (list :home home :scope scope :record record
                                  :package-name (getf entry :package-name)
                                  :version-id (getf entry :version-id)))))
                (cached (when catalog
                          (if (eq (getf preview :status) :would-adopt)
                              (not (getf preview :needs-fetch-p))
                              (%catalog-fetched-p (%catalog-object home catalog)
                                                  (gethash "archive" catalog))))))
           (when (eq (getf preview :status) :invalid)
             (setf change preview))
           (append change (list :recommended choice :cached (when catalog (or cached :false))
                                :requires-fetch (if (and catalog (not cached)
                                                         (eq (getf change :status) :outdated))
                                                    t :false)))))))))

(defun %hub-interface-statuses (home scope index entries targets kind software)
  (let* ((inspections (make-hash-table :test 'equal))
         (packages (gethash "packages" index))
         (selected
           (loop for entry in entries
                 when (and (or (not targets)
                               (some (lambda (target) (%hub-upgrade-entry-target-match-p entry target)) targets))
                           (or (eq kind :all)
                               (%hub-upgrade-kind-match-p
                                (%hub-upgrade-entry-kind entry (gethash (getf entry :package-name) packages)) kind)))
                   collect entry))
         (*catalog-path-probes* (%hub-interface-directories selected))
         (*interface-catalog-cache* (make-hash-table :test 'equal)))
    (dolist (item software)
      (let ((check (getf item :validation)))
        (when check (setf (gethash (getf check :metadata-file) inspections) check))))
    (map 'vector
         (lambda (entry)
           (let* ((name (getf entry :package-name)) (id (getf entry :version-id))
                  (versions (han.json:get-json (gethash name packages) "versions"))
                  (record (han.json:get-json versions id))
                  (check (gethash (getf entry :metadata-file) inspections)))
             (multiple-value-bind (active old) (%hub-active-interface entry scope check)
               (let ((row (%view-guard
                           (lambda () (%hub-interface-comparison home scope index entry record active old)))))
                 (list :name name :version-id id :artifact-name (getf entry :artifact-name) :active active
                       :status (getf row :status) :reason (getf row :reason)
                       :recommended (getf row :recommended) :cached (getf row :cached)
                       :requires-fetch (getf row :requires-fetch))))))
         selected)))
