(in-package :taf.core)

;;;; A state belongs to one operation, one scope and one Index. Only the
;;;; verified ZIP is shared on disk. Reading a plan never creates a directory.

(defun %catalog-open-state (home scope)
  (let* ((file (%hub-index-current-file home))
         (bytes (progn (%catalog-safe-file file) (%catalog-read-bytes file +catalog-index-limit+)))
         (digest (han.digest:sha256-octets bytes))
         (index (%catalog-json bytes))
         (origin (%catalog-read-origin home))
         (site (%catalog-origin-site origin)))
    (%catalog-ensure (and (equal (han.json:get-json index "schema_version") "taffish.index/v1")
                          (hash-table-p (han.json:get-json index "packages")))
                     "index" "Invalid App Index.")
    (make-%catalog-state :index index :index-sha digest :scope scope
                         :site (when (%catalog-origin-matches-p origin digest site scope) site)
                         :local-index (when (eq site :local) (gethash "local_index" origin)))))

(defun %catalog-object (home entry)
  (han.path:join-path (%catalog-root home) "objects/"
                      (concatenate 'string (%catalog-sha (gethash "archive" entry)) ".zip")))

(defun %catalog-selection-evidence (home state entry &key publishing-p)
  (let* ((source (%catalog-source (%cs-index state)))
         (ref (gethash "manifest" source))
         (file (%catalog-manifest-file home source)))
    (%catalog-ensure (%cs-site state) "catalog-source"
                     "No trusted Index source for this scope. Run taf update.")
    (cond
      ((or (%cs-entries state) (%catalog-safe-file file t))
       (unless (%cs-entries state)
         ;; A manifest arrived after an Index-only preview. Read it on retry
         ;; outside the publication lock, never assume the new evidence agrees.
         (%catalog-ensure (not publishing-p) "manifest"
                          "Catalog manifest arrived during transfer. Retry with the new manifest.")
         (let ((raw (%catalog-read-bytes file +catalog-document-limit+)))
           (%catalog-ensure (and (= (length raw) (gethash "bytes" ref))
                                 (equal (han.digest:sha256-octets raw) (%catalog-sha ref)))
                            "manifest" "Invalid cached catalog.json. Run taf update.")
           (setf (%cs-entries state) (%catalog-entries (%catalog-json raw)))))
       (%catalog-check-selection (%cs-entries state) entry)
       "verified")
      (t
       (%catalog-ensure (not (%catalog-safe-file (%catalog-manifest-file home source ".rejected") t))
                        "manifest" "Rejected catalog.json. Retry taf update.")
       "declared"))))

(defun %catalog-acquire (home state entry)
  "Prepare one exact Index selection outside installation locks. Never extract
archive paths. Verify cached material just like a new download."
  (let* ((scope (%cs-scope state))
         (site (%cs-site state))
         (evidence (%catalog-selection-evidence home state entry))
         (source (%catalog-source (%cs-index state)))
         (ref (gethash "archive" entry))
         (object (%catalog-object home entry)))
    (%catalog-check-history home site entry)
    (%catalog-authorized-state home state)
    (flet ((accept (file new-p)
             (multiple-value-bind (bytes review summary) (%catalog-verify entry file)
               (when new-p (%catalog-access scope "644" file))
               (%call-with-index-lock
                home
                (lambda ()
                  (%catalog-authorized-state home state)
                  (%catalog-selection-evidence home state entry :publishing-p t)
                  (%catalog-save-history home scope site entry)
                  (when new-p (%catalog-replace file object))))
               (list :entry entry :bytes bytes :review review :summary summary
                     :manifest-status evidence :reused (not new-p)))))
      (if (%catalog-fetched-p object ref)
          (accept object nil)
          (let* ((root (%catalog-ensure-directory (%catalog-root home)))
                 (objects (%catalog-ensure-directory (han.path:join-path root "objects/"))))
            (%catalog-access scope "755" root objects)
            (%call-with-catalog-temp-directory
             objects
             (lambda (stage)
               (let ((next (han.path:join-path stage "interface.zip")))
                 (%catalog-fetch site (%cs-local-index state)
                                 (list (gethash "commit" source) (gethash "path" ref))
                                 next +catalog-zip-limit+
                                 :bytes (gethash "bytes" ref) :sha (%catalog-sha ref))
                 (accept next t)))))))))
