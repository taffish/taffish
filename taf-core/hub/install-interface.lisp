(in-package :taf.core)

;;;; One lazy, read-only catalog snapshot per home and operation. A repair
;;;; preview ends before the locked plan starts. Never retain a process cache.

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

(defun %hub-install-catalog (home)
  ;; Cache misses and rejection as well as successes. A broken archive must
  ;; not be hashed once for every App in an --all-installed repair.
  (let ((cached (and *interface-catalog-cache* (gethash home *interface-catalog-cache*))))
    (when cached
      (return-from %hub-install-catalog
        (if (%catalog-state-p cached)
            (%hub-interface-guard (lambda () (%catalog-authorized-state home cached)))
            cached)))
    (let ((answer
              (%hub-interface-guard
               (lambda ()
                 (if (%catalog-safe-file (%catalog-current home) t)
                     (%catalog-adoption-state home)
                     (list :status :unavailable :reason "not-synced"))))))
      (when *interface-catalog-cache*
        (setf (gethash home *interface-catalog-cache*) answer))
      answer)))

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

(defun %hub-interface-from-catalog (project home)
  (when (getf project :private-p)
    (return-from %hub-interface-from-catalog (list :status :unavailable :reason "private")))
  (unless (getf project :commit)
    (return-from %hub-interface-from-catalog (list :status :unavailable :reason "unverified")))
  (let ((state (%hub-install-catalog home)))
    (unless (%catalog-state-p state) (return-from %hub-interface-from-catalog state))
    (let* ((manifest (%cs-manifest state)) (generation (getf manifest :generation)))
      (multiple-value-bind (bytes review entry)
          (%catalog-release (%cs-zip state) (%cs-catalog state) (%hub-interface-identity project))
        (unless entry
          (return-from %hub-interface-from-catalog
            (list :status :unavailable :reason "not-listed" :generation generation)))
        ;; Enforce the same bound on existing caches and read-only previews.
        (%check-installed-interface-size (length bytes))
        (%catalog-check-review entry (%catalog-member-json review "review.json"))
        (let* ((summary (%catalog-check-cwl entry project bytes))
               (record (%hub-interface-provenance project bytes summary "catalog")))
          (setf (gethash "catalog" record)
                (han.json:json-object
                 (cons "generation" generation) (cons "site" (%cs-site state))
                 (cons "manifest_url" (%cs-url state))
                 (cons "manifest_sha256" (%cs-manifest-sha state))
                 (cons "archive_sha256" (getf manifest :zip-sha))
                 (cons "member" (gethash "path" (gethash "interface" entry)))
                 (cons "review_sha256" (gethash "sha256" (gethash "review" entry)))
                 (cons "approval" "approved")))
          (values bytes record))))))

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

(defun %hub-interface-select (project result snapshot)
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
        (%hub-interface-from-catalog project (getf result :home)))))

(defun %hub-interface-previous-p (info project)
  ;; Never migrate the old root's resource on the strength of a filename.
  (and info (equal (gethash "schema" info) "taffish.interface-provenance/v1")
       (typep (gethash "description_revision" info) '(integer 1 *))
       (member (gethash "source" info) '("bundled" "catalog") :test #'equal)
       (or (getf project :commit) (equal (gethash "source" info) "bundled"))
       (equal (%hub-interface-identity project)
              (loop for key in '("repository" "app" "version_id" "command" "source_commit")
                    collect (%hub-json-string info key)))))

(defun %hub-interface-document (project bytes info frozen)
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

(defun %hub-interface-action (old candidate intact &optional pinned-digest)
  "A bundled definition wins. Catalog revision order applies per exact identity."
  (cond
    ;; If the record was lost, neither its revision nor its source can be
    ;; inferred from editable CWL bytes. Only the exact pinned pair can heal.
    (pinned-digest
     (if (equal pinned-digest (han.digest:sha256-string (han.json:encode-json candidate :indent 2)))
         :adopt :damaged))
    ((not old) :adopt)
    ((not (equal (gethash "source" old) (gethash "source" candidate)))
     (if (equal (gethash "source" candidate) "bundled") :adopt :conflict))
    ((< (gethash "description_revision" candidate) (gethash "description_revision" old))
     :downgrade)
    ((> (gethash "description_revision" candidate) (gethash "description_revision" old))
     :adopt)
    ((or (not (equal (gethash "interface_sha256" old) (gethash "interface_sha256" candidate)))
         (not (equal (gethash "profile" old) (gethash "profile" candidate))))
     :conflict)
    (intact :keep)
    (t :adopt)))

(defun %hub-interface-report (status info)
  (list :status status :source (gethash "source" info)
        :revision (gethash "description_revision" info)))

(defun %hub-interface-retain (result previous-root project snapshot bytes info report dry-run-p)
  ;; A digest match alone does not attest the current protocol. Check the
  ;; same frozen source, review and document as a query, including previews.
  (unless bytes (return-from %hub-interface-retain report))
  (when previous-root
    (%catalog-ensure (equal (gethash "source" info) "catalog")
                     "receipt" "Only a verified catalog copy can be carried over."))
  (handler-case
      (%hub-interface-document project bytes info (han.path:join-path snapshot "docs/interface.cwl"))
    (simple-error (e) (%catalog-fail "cwl" "~A" e)))
  (when (and previous-root (not dry-run-p))
    (%hub-interface-write (getf result :install-root) (getf result :scope) bytes info))
  (if (eq (getf report :status) :invalid)
      (append report (list :retained-p t))
      (%hub-interface-report (if previous-root :retained :current) info)))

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
    (multiple-value-bind (old-bytes old damage pinned digest unsupported)
        (%hub-interface-read (or previous-root root))
      (declare (ignore digest))
      (when (and old (not (%hub-interface-previous-p old project)))
        (%catalog-fail "identity" "Stored provenance does not match this installation."))
      (multiple-value-bind (bytes info)
          (%hub-interface-guard (lambda () (%hub-interface-select project result snapshot)))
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
                                            old-bytes old reason dry-run-p))))
          (cond
            ((null info)
             (retain (if (and (eq damage :damaged) (eq (getf bytes :status) :unavailable))
                         (%hub-interface-failure "damaged") bytes)))
            (t
             (case (%hub-interface-action old info old-bytes pinned)
               (:damaged (%catalog-fail "damaged" "Cannot verify the previous provenance.json."))
               (:conflict (retain (%hub-interface-failure "revision-conflict")))
               (:downgrade (retain (%hub-interface-failure "downgrade")))
               (:keep
                ;; A real rebuild needs a fresh pair in the staged root.
                (when (and previous-root (not dry-run-p))
                  (%hub-interface-write root (getf result :scope) bytes info))
                (%hub-interface-report (if previous-root :retained :current) info))
               (:adopt
                (unless dry-run-p
                  (%hub-interface-write root (getf result :scope) bytes info))
                (%hub-interface-report (if dry-run-p :would-adopt :adopted) info))))))))))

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
    (case (getf report :status)
      (:unavailable
       (%hub-print-message (concatenate 'string "interface." reason)
                           :generation (getf report :generation)))
      (:invalid
       (%hub-print-message "interface.invalid" :reason reason
                           :detail (or (getf report :detail) (%hub-message "interface.keep")))
       (when (getf report :retained-p) (%hub-print-message "interface.retained")))
      (otherwise
       (%hub-print-message (format nil "interface.~(~A~)" (getf report :status))
                           :source (getf report :source) :revision (getf report :revision))))))
