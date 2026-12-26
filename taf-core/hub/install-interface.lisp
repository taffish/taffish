(in-package :taf.core)

;;;; The outer operation pins its Index and prepares any archives before
;;;; installation locks. No cache or permission survives the operation.

(defvar *interface-catalog-cache* nil)

(defmacro %with-interface-catalog-cache (() &body body)
  `(let ((*interface-catalog-cache*
            (or *interface-catalog-cache* (make-hash-table :test 'equal))))
     ,@body))

(defun %hub-interface-failure (reason &optional condition)
  (append (list :status :invalid :reason reason)
          (when condition (list :detail (%catalog-diagnostic condition)))))

(defun %hub-interface-guard (function)
  ;; Only expected catalog and filesystem errors are optional. Programming
  ;; errors and failures in App installation retain their normal behavior.
  (handler-case (funcall function)
    (%catalog-error (e) (%hub-interface-failure (%catalog-reason e) e))
    (han.zip:zip-error (e) (%hub-interface-failure "zip" e))
    (file-error (e) (%hub-interface-failure "io" e))
    (stream-error (e) (%hub-interface-failure "io" e))))

(defun %hub-install-catalog (home scope)
  (or (and *interface-catalog-cache* (gethash home *interface-catalog-cache*))
      (let ((state (%catalog-open-state home scope)))
        (when *interface-catalog-cache* (setf (gethash home *interface-catalog-cache*) state))
        state)))

(defun %hub-interface-binding (result)
  ;; Legacy indexes and private projects keep their bundled-only path.
  (let ((record (getf result :record)))
    (when (or (eq :local-project (getf result :origin-kind))
              (not (and record (nth-value 1 (gethash "interface" record)))))
      (return-from %hub-interface-binding (values :legacy nil nil)))
    (let* ((state (%hub-install-catalog (getf result :home) (getf result :scope)))
           (index (%cs-index state))
           (package (gethash (getf result :package-name) (gethash "packages" index)))
           (row (han.json:get-json (han.json:get-json package "versions") (getf result :version-id))))
      (%catalog-ensure
       (and row (eq (getf result :scope) (%cs-scope state))
            (equal (getf result :package-name) (han.json:get-json row "name"))
            (equal (getf result :version-id) (han.json:get-json row "version_id"))
            (equal (han.json:encode-json row) (han.json:encode-json record)))
       "index-identity" "The selected release changed. Refresh the plan.")
      (multiple-value-bind (kind entry) (%catalog-choice index row)
        (values kind entry state)))))

(defun %hub-interface-key (state entry)
  (list (%cs-index-sha state) (%cs-scope state) (%cs-site state) (%cs-local-index state)
        (%catalog-identity entry) (%catalog-sha (gethash "archive" entry))))

(defun %hub-prepare-interface (result)
  ;; A description failure must not block software installation. Keep the
  ;; diagnostic next to the selection so a locked pass cannot retry a GET.
  (%hub-interface-guard
   (lambda ()
     (multiple-value-bind (kind entry state) (%hub-interface-binding result)
       (when (eq kind :catalog)
         (let ((key (%hub-interface-key state entry)))
           (or (gethash key *interface-catalog-cache*)
               (setf (gethash key *interface-catalog-cache*)
                     (%hub-interface-guard
                      (lambda ()
                        (if (%hub-interface-retainable-p result entry)
                            '(:compare-only t)
                            (%catalog-acquire (getf result :home) state entry))))))))))))

(defun %hub-publish-interface (result thunk)
  (let* ((home (getf result :home))
         (state (and *interface-catalog-cache* (gethash home *interface-catalog-cache*))))
    (if (or (null state) (eq :local-project (getf result :origin-kind)))
        (funcall thunk)
        (%call-with-index-lock
         home
         (lambda ()
           (if (%cs-site state)
               (%catalog-authorized-state home state)
               (%catalog-ensure (equal (%cs-index-sha state)
                                       (%catalog-file-digest (%hub-index-current-file home)))
                                "superseded" "Another update changed the App Index."))
           (multiple-value-bind (kind entry) (%hub-interface-binding result)
             (when (eq kind :catalog)
               (%catalog-selection-evidence home state entry :publishing-p t)))
           (funcall thunk))))))

(defun %hub-interface-absence (kind)
  (case kind
    (:conflict (%hub-interface-failure "conflict"))
    (otherwise (list :status :unavailable :reason
                     (case kind (:missing "missing") (:unknown "unknown")
                           (:private "private") (:unverified "unverified")
                           (otherwise "not-synced"))))))

(defun %hub-preview-interface (result)
  (%hub-interface-guard
   (lambda ()
     (multiple-value-bind (kind entry state) (%hub-interface-binding result)
       (case kind
         (:catalog
          (let ((home (getf result :home)))
            (%catalog-selection-evidence home state entry)
            (%catalog-check-history home (%cs-site state) entry)
            (list :status :would-adopt :source "catalog"
                  :revision (gethash "description_revision" entry)
                  :needs-fetch-p (not (%catalog-fetched-p (%catalog-object home entry)
                                                         (gethash "archive" entry))))))
         (:bundled (list :status :would-adopt :source "bundled" :revision (gethash "revision" entry)))
         (:legacy nil)
         (otherwise (%hub-interface-absence kind)))))))

(defun %hub-interface-verified-commit (record receipt)
  ;; A healthy build alone says nothing about its Git origin. In particular
  ;; never infer the installed commit from a newer Index or a rewritten URL.
  (let* ((source (gethash "source" record))
         (commit (and (hash-table-p source) (gethash "commit" source))))
    (and (equal (gethash "origin_kind" receipt) "hub-index")
         (eq (gethash "source_commit_verified" receipt) t)
         (%catalog-hex-p commit 40)
         (equal commit (gethash "source_commit" receipt))
         (equal commit (gethash "source_commit_actual" receipt))
         commit)))

(defun %hub-interface-project (result receipt snapshot)
  ;; Use the catalog's stricter no-link check for the parser's file probe.
  ;; A batch preview already knows this path. A writer checks the filesystem.
  (let ((path (han.path:join-path snapshot "taffish.toml"))
        (*project-regular-input-p* #'%catalog-safe-file))
    (let* ((toml (handler-case (%parse-taffish-toml path)
                   (simple-error (e) (%catalog-fail "project" "~A" e))))
           (record (getf result :record))
           (name (%toml-optional-ref toml "package" "name"))
           (command (%toml-optional-ref toml "command" "name"))
           (repository (%toml-optional-ref toml "repository" "url"))
           (version (%toml-optional-ref toml "package" "version"))
           (release (%toml-optional-ref toml "package" "release"))
           (id (getf result :version-id)))
      (%catalog-ensure
       (and (hash-table-p receipt) (hash-table-p record)
            (stringp repository) (plusp (length repository))
            (typep release '(integer 1 *))
            (stringp version) (stringp name) (stringp command)
            (equal name (getf result :package-name)) (equal name (gethash "name" receipt))
            (equal name (gethash "name" record))
            (equal command (getf result :command-name))
            (equal command (han.json:get-json (gethash "command" record) "name"))
            (equal command (gethash "command_name" receipt))
            (equal id (format nil "~A-r~A" version release))
            (equal id (gethash "version_id" record)) (equal id (gethash "version_id" receipt))
            (equal repository (gethash "repository_url" record))
            (equal repository (gethash "repository_url" receipt))
            (equal (gethash "scope" receipt) (string-downcase (getf result :scope))))
       "identity" "App snapshot, receipt and selected version do not agree.")
      (list :name name :command-name command :version version :release release
            :repository-url repository :version-id id
            :commit (%hub-interface-verified-commit record receipt)
            :linked-blob (gethash "linked_worktree_interface_blob" receipt :missing)
            :private-p (equal (gethash "origin_kind" receipt) "local-project")))))

(defun %hub-interface-identity (project)
  (loop for key in '(:repository-url :name :version-id :command-name :commit)
        collect (getf project key)))

(defun %hub-interface-summary (project bytes)
  (let ((summary (handler-case (%project-interface-summary-from-octets project bytes)
                   (simple-error (e) (%catalog-fail "cwl" "~A" e)))))
    (%catalog-ensure (eq :ready (getf summary :interface-status))
                     "template" "An interface template cannot be adopted.")
    summary))

(defun %hub-interface-provenance (project bytes summary source)
  (destructuring-bind (repo name id command commit) (%hub-interface-identity project)
    (han.json:json-object
     (cons "schema" "taffish.interface-provenance/v1")
     (cons "repository" repo) (cons "app" name) (cons "version_id" id)
     (cons "command" command) (cons "source_commit" (or commit :null))
     (cons "source" source) (cons "profile" (getf summary :interface-profile))
     (cons "description_revision" (getf summary :interface-revision))
     (cons "interface_sha256" (getf summary :interface-sha256))
     (cons "interface_bytes" (length bytes))
     (cons "entry_coverage" (getf summary :interface-entry-coverage))
     (cons "static_check" "ready"))))

(defun %hub-interface-bundled (project path)
  (let* ((bytes (%catalog-read-bytes path +installed-interface-limit+))
         (summary (%hub-interface-summary project bytes))
         (record (%hub-interface-provenance project bytes summary "bundled")))
    (setf (gethash "snapshot_path" record) "docs/interface.cwl")
    (values bytes record)))

(defun %hub-bind-provenance (info state)
  (setf (gethash "schema" info) "taffish.interface-provenance/v2"
        (gethash "scope" info) (string-downcase (%cs-scope state))
        (gethash "index_sha256" info) (%cs-index-sha state))
  info)

(defun %hub-catalog-provenance (project state prepared)
  (let* ((bytes (getf prepared :bytes))
         (info (%hub-interface-provenance project bytes (getf prepared :summary) "catalog"))
         (source (%catalog-source (%cs-index state))))
    (setf (gethash "catalog" info)
          (han.json:json-object
           (cons "site" (string-downcase (%cs-site state)))
           (cons "repository" (gethash "repository" source))
           (cons "commit" (gethash "commit" source))
           (cons "manifest_sha256" (%catalog-sha (gethash "manifest" source)))
           (cons "manifest_status" (getf prepared :manifest-status))
           (cons "entry" (getf prepared :entry))))
    (%hub-bind-provenance info state)))

(defun %hub-interface-git (source &rest args)
  ;; Inspect only this installation's Git objects. Do not use a parent repo,
  ;; a replacement object, a checkout filter or a lazy network fetch.
  (handler-case
      (%publish-source-git
       (han.path:->namestring source)
       '("GIT_ALLOW_PROTOCOL=" "GIT_NO_LAZY_FETCH=1" "GIT_TERMINAL_PROMPT=0")
       (append '("--git-dir=.git" "--work-tree=." "-c" "core.fsmonitor=false") args))
    (simple-error ()
      (%catalog-fail "source" "Could not verify docs/interface.cwl in the installed Git commit."))))

(defun %hub-interface-blob (record)
  ;; A successful empty ls-tree result proves absence. No other unexpected
  ;; output, especially 120000 (symlink), is evidence of a regular file.
  (unless (zerop (length record))
    (let* ((tab (position #\Tab record))
           (fields (and tab (%publish-split-string (subseq record 0 tab) #\Space))))
      (%catalog-ensure
       (and (= 3 (length fields)) (member (first fields) '("100644" "100755") :test #'equal)
            (equal (second fields) "blob") (%catalog-hex-p (third fields) 40)
            (equal (subseq record (1+ tab)) (format nil "docs/interface.cwl~%")))
       "source" "Expected a regular docs/interface.cwl blob in the installed commit.")
      (third fields))))

(defun %hub-install-linked-blob (result source commit)
  ;; A linked worktree's gitfile is meaningful only at the verified original
  ;; location. Remember absence or the tracked blob, never a gitdir path.
  (if (and source (%hub-diagnostic-test "-f" (han.path:join-path source ".git"))
           (not (%hub-diagnostic-test "-L" (han.path:join-path source ".git"))))
      (let ((proof (%hub-interface-guard
                    (lambda () (or (%hub-interface-blob
                                    (%hub-interface-git source "ls-tree" "--full-tree" commit
                                                        "--" "docs/interface.cwl")) :null)))))
        (list* :linked-blob (if (listp proof) "unverified" proof) result))
      result))

(defun %hub-interface-unfiltered-blob (source)
  ;; Git needs no repository for hash-object. In particular do not discover
  ;; the copied gitfile when hashing a linked worktree's installed bytes.
  (handler-case
      (%hub-install-trim-output
       (%publish-source-git "/" nil
         (list "hash-object" "--no-filters" "--"
               (%catalog-native-name (han.path:join-path source "docs/interface.cwl")))))
    (simple-error ()
      (%catalog-fail "source" "Could not hash the installed docs/interface.cwl."))))

(defun %hub-interface-bundled-p (source commit present &optional (linked-blob :missing))
  (cond
    ((null commit) present) ; private projects have no Index commit to attest
    ((not (eq linked-blob :missing))
     (unless (eq linked-blob :null)
       (%catalog-ensure
        (and (%catalog-hex-p linked-blob 40) present
             (equal linked-blob (%hub-interface-unfiltered-blob source)))
        "source" "The working copy differs from its verified linked-worktree blob.")
       t))
    ((not (%catalog-path-present-p (han.path:join-path source ".git/") "directory" t))
     ;; A legacy receipt can still prove a catalog match when both copies
     ;; are absent. It cannot attest an unverified working-tree document.
     (%catalog-ensure (not present) "source" "Missing Git objects for docs/interface.cwl.")
     nil)
    (t
     (let ((oid (%hub-interface-blob
                 (%hub-interface-git source "ls-tree" "--full-tree" commit "--" "docs/interface.cwl"))))
       (when oid
         (%catalog-ensure
          (and present (equal oid (%hub-install-trim-output
                                   (%hub-interface-git source "hash-object" "--no-filters"
                                                       "--" "docs/interface.cwl"))))
          "source" "The installed docs/interface.cwl differs from the committed blob.")
         t)))))

(defun %hub-interface-original (project result snapshot)
  ;; An unreadable, invalid or unsupported original is not absence.
  (let* ((original (han.path:join-path (getf result :source-dir) "docs/interface.cwl"))
         (frozen (han.path:join-path snapshot "docs/interface.cwl"))
         (present (%catalog-safe-file frozen t)))
    (%catalog-ensure (eq (not present) (not (%catalog-safe-file original t)))
                     "snapshot" "Interface presence differs from the build snapshot.")
    (if (%hub-interface-bundled-p (getf result :source-dir) (getf project :commit)
                                  present (getf project :linked-blob :missing))
        (multiple-value-bind (bytes provenance) (%hub-interface-bundled project frozen)
          (%catalog-ensure (equalp bytes (%catalog-read-bytes original +installed-interface-limit+))
                           "snapshot" "Interface differs from the build snapshot.")
          (values bytes provenance))
        (%hub-interface-absence (if (getf project :private-p) :private :legacy)))))

(defun %hub-catalog-candidate (entry)
  ;; Only the binding is known. This comparison record is never written.
  (han.json:json-object
   (cons "schema" "taffish.interface-provenance/v2")
   (cons "source" "catalog") (cons "profile" "help-v1")
   (cons "description_revision" (gethash "description_revision" entry))
   (cons "interface_sha256" (%catalog-sha (gethash "interface" entry)))
   (cons "catalog" (han.json:json-object (cons "entry" entry)))))

(defun %hub-interface-select (project result snapshot dry-run-p)
  (multiple-value-bind (kind entry state)
      (if (getf project :private-p) :legacy (%hub-interface-binding result))
    (case kind
      (:legacy (%hub-interface-original project result snapshot))
      ((:bundled :catalog)
       (unless (getf project :commit)
         (return-from %hub-interface-select (%hub-interface-absence :unverified)))
       (cond
         ((eq kind :bundled)
          (multiple-value-bind (bytes info) (%hub-interface-original project result snapshot)
            (%catalog-ensure info "bundled" "Missing selected docs/interface.cwl.")
            (%catalog-check-octets entry bytes +catalog-member-limit+ "docs/interface.cwl")
            (%catalog-ensure (eql (gethash "revision" entry) (gethash "description_revision" info))
                             "revision" "Wrong bundled interface revision.")
            (values bytes (%hub-bind-provenance info state))))
         (t
          (%catalog-ensure (equal (%catalog-identity entry) (%hub-interface-identity project))
                           "identity" "The Catalog release does not match the installed App.")
          (let ((prepared (and *interface-catalog-cache*
                               (gethash (%hub-interface-key state entry) *interface-catalog-cache*))))
            (cond
              ((getf prepared :bytes)
               (values (getf prepared :bytes) (%hub-catalog-provenance project state prepared)
                       (getf prepared :review)))
              ((getf prepared :status) prepared)
              ((or dry-run-p (getf prepared :compare-only))
               ;; The pre-lock decision only saved a download. Check trust
               ;; and compare with the actual installed generation again.
               (let ((plan (%hub-preview-interface result)))
                 (if (eq :would-adopt (getf plan :status))
                     (values nil (%hub-catalog-candidate entry) nil plan)
                     plan)))
              (t (%hub-interface-failure "not-prepared")))))))
      (otherwise (%hub-interface-absence kind)))))

(defun %hub-interface-previous-p (info project)
  ;; Never migrate the old root's resource on the strength of a filename.
  (and info (member (gethash "schema" info) '("taffish.interface-provenance/v1"
                                            "taffish.interface-provenance/v2") :test #'equal)
       (typep (gethash "description_revision" info) '(integer 1 *))
       (member (gethash "source" info) '("bundled" "catalog") :test #'equal)
       (or (getf project :commit) (equal (gethash "source" info) "bundled"))
       (equal (%hub-interface-identity project)
              (loop for key in '("repository" "app" "version_id" "command" "source_commit")
                    collect (%hub-json-string info key)))))

(defun %hub-interface-document (project bytes info frozen &optional review)
  (%catalog-ensure (%hub-interface-previous-p info project)
                   "identity" "Interface provenance and installation disagree.")
  (when (equal (gethash "schema" info) "taffish.interface-provenance/v2")
    (%catalog-ensure (and (%catalog-hex-p (gethash "index_sha256" info) 64)
                          (member (gethash "scope" info) '("user" "system") :test #'equal))
                     "receipt" "Missing verified Index or scope."))
  (if (equal "bundled" (gethash "source" info))
      (%catalog-ensure (and (equal "docs/interface.cwl" (gethash "snapshot_path" info))
                            (%catalog-safe-file frozen)
                            (equalp bytes (%catalog-read-bytes frozen +installed-interface-limit+)))
                       "snapshot" "Bundled interface differs from frozen source.")
      (let* ((catalog (gethash "catalog" info))
             (entry (han.json:get-json catalog "entry")))
        (%catalog-ensure (and (getf project :commit) (hash-table-p catalog))
                         "catalog" "Incomplete Catalog provenance.")
        (if (equal "taffish.interface-provenance/v1" (gethash "schema" info))
            (%catalog-ensure
             (and (equal "approved" (gethash "approval" catalog))
                  (%catalog-generation-p (gethash "generation" catalog))
                  (every (lambda (k) (%catalog-hex-p (gethash k catalog) 64))
                         '("manifest_sha256" "archive_sha256" "review_sha256")))
             "catalog" "Missing approved catalog provenance.")
            (progn
              (%catalog-ensure
               (and review (equal (gethash "repository" catalog) "https://github.com/taffish/interface-catalog")
                    (%catalog-origin-site catalog) (%catalog-hex-p (gethash "commit" catalog) 40)
                    (%catalog-hex-p (gethash "manifest_sha256" catalog) 64)
                    (member (gethash "manifest_status" catalog) '("declared" "verified") :test #'equal)
                    (equal (%hub-interface-identity project) (%catalog-identity entry))
                    (eql (gethash "description_revision" entry) (gethash "description_revision" info))
                    (equal (gethash "interface_sha256" info) (%catalog-sha (gethash "interface" entry))))
               "catalog" "Invalid Catalog release evidence.")
              (%catalog-check-review-bytes entry review)))))

  (let* ((*interface-member-order* (make-hash-table :test 'eq))
         ;; Keep decimal spellings for validation and any later planning in this request.
         (*interface-number-tokens* (or *interface-number-tokens* (make-hash-table :test 'eq)))
         (document (%parse-interface-json (%interface-decode-utf8 bytes))))
    (%catalog-ensure
     (and (eq :ready (%check-interface-document document project))
          (equal "ready" (gethash "static_check" info))
          (equal (gethash "profile" info) (gethash "taffish:profile" document))
          (eql (gethash "description_revision" info) (gethash "taffish:revision" document))
          (equal (gethash "entry_coverage" info) (gethash "taffish:entryCoverage" document)))
     "receipt" "The interface does not agree with its provenance.")
    document))

(defun %hub-interface-action (old candidate intact &optional pinned-digest)
  (cond
    (pinned-digest
     (if (equal pinned-digest (han.digest:sha256-string (han.json:encode-json candidate :indent 2)))
         :adopt :damaged))
    ((not old) :adopt)
    ((not (equal (gethash "profile" old) (gethash "profile" candidate)))
     ;; Only a digest-bound v1 development record can identify a draft.
     (if (and (%installed-interface-unsupported-p old) (equal "help-v1-draft5" (gethash "profile" old))
              (%help-profile-p (gethash "profile" candidate)))
         :adopt :conflict))
    ((< (gethash "description_revision" candidate) (gethash "description_revision" old)) :downgrade)
    ((> (gethash "description_revision" candidate) (gethash "description_revision" old)) :adopt)
    ((not (equal (gethash "interface_sha256" old) (gethash "interface_sha256" candidate))) :conflict)
    ((not (equal (gethash "source" old) (gethash "source" candidate))) :adopt)
    ((equal (gethash "source" candidate) "catalog")
     (let ((before (han.json:get-json (gethash "catalog" old) "entry"))
           (after (han.json:get-json (gethash "catalog" candidate) "entry")))
       (cond ((and before after (not (%catalog-same-entry-p before after))) :conflict)
             ((or (not intact) (and after (not before))) :adopt)
             (t :keep))))
    (intact :keep)
    (t :adopt)))

(defun %hub-interface-retainable-p (result entry)
  ;; A force reinstall only inherits descriptions from the same verified
  ;; release. A full repair may have a damaged App but intact companion files.
  (when (or (getf result :installed-p) (%hub-reinstall-preserves-interfaces-p result))
    (multiple-value-bind (bytes info) (%hub-interface-read (getf result :install-root))
      (when (and bytes (%hub-interface-previous-p info (%catalog-entry-project entry)))
        (%installed-interface-check-scope info (getf result :scope))
        (member (%hub-interface-action info (%hub-catalog-candidate entry) t)
                '(:keep :downgrade))))))

(defun %hub-interface-report (status info)
  (list :status status :source (gethash "source" info)
        :revision (gethash "description_revision" info)))

(defun %hub-interface-adopt (result bytes info review)
  (%hub-interface-guard
   (lambda ()
     (%hub-interface-write (getf result :install-root) (getf result :scope) bytes info
                           :review review :publish (lambda (switch) (%hub-publish-interface result switch)))
     (%hub-interface-report :adopted info))))

(defun %hub-interface-retain (result previous-root project snapshot bytes info report dry-run-p review)
  ;; A digest match alone does not attest the current protocol. Check the
  ;; same frozen source, review and document as a query, including previews.
  (unless bytes (return-from %hub-interface-retain report))
  (handler-case
      (%hub-interface-document project bytes info (han.path:join-path snapshot "docs/interface.cwl") review)
    (simple-error (e) (%catalog-fail "cwl" "~A" e)))
  (when (and previous-root (not dry-run-p))
    (%hub-interface-write (getf result :install-root) (getf result :scope) bytes info :review review))
  (let ((active (%hub-interface-report (if previous-root :retained :current) info)))
    (if (eq (getf report :status) :invalid)
        (append report (list :retained-p t :active active))
        (append active (when (getf report :reason) (list :reason (getf report :reason)))))))

(defun %hub-interface-snapshot (result)
  (han.path:join-path (getf result :source-dir) "target/"
                      (format nil ".~A/" (getf result :artifact-name))))

(defun %hub-interface-probe-files (result)
  (let ((root (getf result :install-root)) (snapshot (%hub-interface-snapshot result)))
    (list (han.path:join-path root "install.json")
          (han.path:join-path root "interfaces/current.json")
          (han.path:join-path root "interfaces/blocked.json")
          (han.path:join-path snapshot "taffish.toml")
          (han.path:join-path snapshot "docs/interface.cwl")
          (han.path:join-path (getf result :source-dir) "docs/interface.cwl"))))

(defun %hub-ensure-interface (result dry-run-p previous-root)
  (let* ((root (getf result :install-root))
         (receipt (%catalog-bounded-json (han.path:join-path root "install.json")
                                         +catalog-manifest-limit+))
         (snapshot (%hub-interface-snapshot result))
         (project (%hub-interface-project result receipt snapshot)))
    (multiple-value-bind (old-bytes old damage pinned digest unsupported old-review)
        (%hub-interface-read (or previous-root root))
      (declare (ignore digest))
      (when (and old (not (%hub-interface-previous-p old project)))
        (%catalog-fail "identity" "Stored provenance does not match this installation."))
      (when old (%installed-interface-check-scope old (getf result :scope)))
      (multiple-value-bind (bytes info review preview)
          (%hub-interface-guard (lambda () (%hub-interface-select project result snapshot dry-run-p)))
        (flet ((retain (reason)
                 (if unsupported
                     ;; Keep revision diagnostics, never publish or report the
                     ;; unsupported document as current, even in a dry run.
                     (values (if (eq (getf reason :status) :invalid)
                                 reason
                                 (list :status :invalid :reason "unsupported"
                                       :detail (%hub-message "interface.unsupported")))
                             unsupported)
                     (%hub-interface-retain result previous-root project snapshot
                                            old-bytes old reason dry-run-p old-review))))
          (cond
            ((null info)
             (retain (if (and (eq damage :damaged) (eq (getf bytes :status) :unavailable))
                         (%hub-interface-failure "damaged") bytes)))
            ((and preview pinned)
             ;; A manifest alone cannot reconstruct a damaged receipt.
             ;; An explicit repair may fetch the object to check the exact pin.
             (list :status :invalid :reason "damaged" :recovery-p t
                   :needs-fetch-p (getf preview :needs-fetch-p)
                   :detail (%hub-message "interface.recovery")))
            (t
             (case (%hub-interface-action old info old-bytes pinned)
               (:damaged (%catalog-fail "damaged" "Cannot verify the previous provenance.json."))
               (:conflict (retain (%hub-interface-failure "revision-conflict")))
               (:downgrade (retain (%hub-interface-failure "downgrade")))
               (:keep (retain nil))
               (:adopt
                (cond
                  (dry-run-p (or preview (%hub-interface-report :would-adopt info)))
                  (preview (retain (%hub-interface-failure "plan-changed")))
                  (t
                    (let ((report (%hub-interface-adopt result bytes info review)))
                      ;; A rebuilt App starts in an empty stage. If the Index
                      ;; changed after preparation, reverify and carry the
                      ;; previous generation into that stage before switching.
                      (if (and previous-root (eq :invalid (getf report :status)))
                          (retain report)
                          report)))))))))))))

(defun %hub-post-install (result &key dry-run-p previous-root)
  "Shared post-install checks. The caller verifies the App and owns the write
lock unless this is a read-only preview. No App or network operations here."
  (multiple-value-bind (report unsupported)
      (%hub-interface-guard (lambda () (%hub-ensure-interface result dry-run-p previous-root)))
    (if (and previous-root (not dry-run-p) (eq (getf report :status) :invalid))
        (%hub-interface-guard
         (lambda ()
           (%installed-interface-preserve-block previous-root (getf result :install-root)
                                                (getf result :scope) unsupported)
           report))
        report)))

(defun %hub-print-interface (report)
  (let ((reason (getf report :reason)))
    (when (getf report :needs-fetch-p)
      (%hub-print-message "interface.fetch"))
    (case (getf report :status)
      (:unavailable
       (%hub-print-message (concatenate 'string "interface." reason)))
      (:invalid
       (%hub-print-message "interface.invalid" :reason reason
                           :detail (or (getf report :detail) (%hub-message "interface.keep")))
       (when (getf report :retained-p) (%hub-print-message "interface.retained")))
      (otherwise
       (%hub-print-message (format nil "interface.~(~A~)" (getf report :status))
                           :source (getf report :source) :revision (getf report :revision))))))
