(in-package :taf.core)

;;;; Read a published installation generation. Never consult the current
;;;; Index or shared ZIP, repair a pointer, or fall back to mutable sources.

(defun %view-guard (function)
  ;; Keep the shared repair/installation guard conservative. A read-only
  ;; consumer must distinguish inaccessible evidence from confirmed damage.
  (let ((result (%hub-interface-guard function)))
    (if (and (eq :invalid (getf result :status))
             (member (getf result :reason) '("io" "inspection-failed") :test #'equal))
        (list :status :unavailable :reason "inspection-failed")
        result)))

(defun %view-alias-owner-p (entry)
  ;; Match the actual command alias, not whichever version sorts last.
  (let ((alias (getf entry :command-launcher-file)))
    (when (and alias (not (%hub-installed-path-problem entry)))
      (let ((issues (%hub-diagnostic-file-issues alias :executable-p t)))
        (when (eq :unknown (%hub-diagnostic-state issues))
          (%catalog-fail "inspection-failed" "Cannot inspect the command alias."))
        (and (null issues)
             (equal (%project-sha256-file alias)
                    (%project-sha256-string
                     (%hub-install-launcher-string
                      (getf entry :command-file) :launcher-name (getf entry :command-base)
                      :artifact-name (getf entry :artifact-name)))))))))

(defun %view-select-installation (home target version)
  (multiple-value-bind (entries issues unresolved)
      (%hub-diagnose-installations home (list target) t)
    (let* ((id (%hub-normalize-version-id version))
           (matches (remove-if-not (lambda (e) (%hub-uninstall-entry-match-p e target id)) entries))
           (alias-p (and (not id) matches
                         (every (lambda (e) (equal target (getf e :command-base))) matches)))
           (owners (if alias-p (remove-if-not #'%view-alias-owner-p matches) matches)))
      (cond
        ((not matches)
         ;; An unreadable package may own a custom command. Do not claim
         ;; absence, or let an unrelated failure hide a known bad receipt.
         (cond ((some (lambda (i)
                        (and (eq :invalid (getf i :state))
                             (or (not id) (not (getf i :version-id))
                                 (equal id (getf i :version-id)))))
                      issues)
                (list :status :invalid :reason "installation"))
               (unresolved (list :status :unavailable :reason "inspection-failed"))
               (t (list :status :unavailable :reason "not-installed"))))
        ((or (not owners) (rest owners))
         (list :status :unavailable :reason (if owners "ambiguous" "alias-unverified")
               :candidates (sort (mapcar (lambda (e) (getf e :artifact-name)) matches) #'string<)))
        (t (first owners))))))

(defun %view-project (entry receipt scope snapshot)
  ;; Reconstruct only the identity fields needed by the installation check.
  ;; The frozen project and the active provenance must independently agree.
  (let* ((record
           (han.json:json-object
            (cons "name" (getf entry :package-name))
            (cons "version_id" (getf entry :version-id))
            (cons "repository_url" (gethash "repository_url" receipt))
            (cons "command" (han.json:json-object (cons "name" (getf entry :command-base))))
            (cons "source" (han.json:json-object (cons "commit" (gethash "source_commit" receipt))))))
         (project (%hub-interface-project
                   (list* :record record :scope scope :command-name (getf entry :command-base) entry)
                   receipt snapshot)))
    (%catalog-ensure (or (getf project :commit) (getf project :private-p))
                     "source" "The receipt does not verify a source commit or local project.")
    project))

(defun %view-declared-main (root)
  (let ((toml (%parse-taffish-toml (han.path:join-path root "taffish.toml"))))
    (%ensure-main-path (%toml-ref toml "package" "main" :required t))))

(defun %view-snapshot-main (snapshot)
  (let* ((*project-regular-input-p* #'%catalog-safe-file)
         (path (han.path:join-path snapshot (%view-declared-main snapshot))))
    (%catalog-safe-file path)
    (%catalog-ensure (%hub-diagnostic-contained-p path snapshot)
                     "path" "Main file outside the frozen snapshot.")
    (%catalog-native-name path)))

(defun %view-document (project bytes info frozen)
  (%catalog-ensure (%hub-interface-previous-p info project)
                   "identity" "Interface provenance and installation disagree.")
  (if (equal "bundled" (gethash "source" info))
      (%catalog-ensure (and (equal "docs/interface.cwl" (gethash "snapshot_path" info))
                            (%catalog-safe-file frozen)
                            (equalp bytes (%catalog-read-bytes frozen +installed-interface-limit+)))
                       "snapshot" "Bundled interface differs from frozen source.")
      (let ((catalog (gethash "catalog" info)))
        (%catalog-ensure
         (and (getf project :commit) (hash-table-p catalog)
              (equal "approved" (gethash "approval" catalog))
              (%catalog-generation-p (gethash "generation" catalog))
              (every (lambda (k) (%catalog-hex-p (gethash k catalog) 64))
                     '("manifest_sha256" "archive_sha256" "review_sha256")))
         "catalog" "Missing approved catalog provenance.")))
  (let* ((*interface-member-order* (make-hash-table :test 'eq))
         (document (%parse-interface-json (%interface-decode-utf8 bytes))))
    (%catalog-ensure
     (and (eq :ready (%check-interface-document document project))
          (equal "ready" (gethash "static_check" info))
          (equal (gethash "profile" info) (gethash "taffish:profile" document))
          (eql (gethash "description_revision" info) (gethash "taffish:revision" document))
          (equal (gethash "entry_coverage" info) (gethash "taffish:entryCoverage" document)))
     "receipt" "The interface does not agree with its provenance.")
    document))

(defun %view-read-installation (entry scope)
  (let* ((path (getf entry :metadata-file))
         (receipt (%catalog-bounded-json path +catalog-manifest-limit+))
         (snapshot (%hub-interface-snapshot entry))
         (frozen (han.path:join-path snapshot "docs/interface.cwl")))
    (%catalog-ensure (equalp receipt (getf entry :metadata))
                     "installation" "The installed receipt changed.")
    (let ((state (getf (%hub-diagnose-entry entry) :state)))
      (%catalog-ensure (eq :verified state)
                       (if (eq state :unknown) "inspection-failed" "installation")
                       "Cannot verify the installed launcher and snapshot."))
    (let ((project (%view-project entry receipt scope snapshot)))
      (multiple-value-bind (bytes info damaged recovery provenance)
          (%hub-interface-read (getf entry :install-root) :with-provenance-digest t)
        (declare (ignore recovery))
        (when damaged (%catalog-fail "damaged" "Incomplete interface generation."))
        (unless bytes
          (return-from %view-read-installation
            (list :status :unavailable
                  :reason (cond
                            ((%catalog-safe-file frozen t)
                             (if (eq :template (getf (%project-interface-summary-from-octets
                                                       project (%catalog-read-bytes frozen +installed-interface-limit+))
                                                      :interface-status))
                                 "template" "not-adopted"))
                            ((getf project :private-p) "private")
                            (t "missing")))))
        (list :status :ready :document (%view-document project bytes info frozen)
              :provenance-sha256 provenance
              :review (if (equal "catalog" (gethash "source" info)) "approved" "not-attested")
              :source (gethash "source" info) :sha256 (gethash "interface_sha256" info)
              :profile (gethash "profile" info) :revision (gethash "description_revision" info)
              :commit (getf project :commit) :repository (getf project :repository-url)
              :kind (gethash "kind" receipt) :command-file (getf entry :command-file)
              :snapshot (%catalog-native-name snapshot) :main-file (%view-snapshot-main snapshot)
              :launcher (getf entry :launcher-file))))))

(defun installed-interface-view (target &key version (scope :user) user-home system-home)
  "Read one installed App's active description. Only :READY carries a
document. A verified local installation is not permission to run it."
  (let* ((scope (%normalize-taffish-scope scope))
         (home (%taffish-home :scope scope :user-home user-home :system-home system-home))
         (entry (%view-guard (lambda () (%view-select-installation home target version)))))
    (if (getf entry :status) entry
        (append (list :scope scope :name (getf entry :package-name)
                      :version (getf entry :version-id) :command (getf entry :command-base)
                      :artifact (getf entry :artifact-name))
                (handler-case
                    (%view-guard (lambda () (%view-read-installation entry scope)))
                  (%interface-problem (e)
                    (append (%hub-interface-failure "interface" e)
                            (list :issue (%interface-issue-name e)
                                  :location (%catalog-diagnostic (%interface-issue-location e)))))
                  (simple-error (e) (%hub-interface-failure "interface" e)))))))
