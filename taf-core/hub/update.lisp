(in-package :taf.core)

;;;; Commit the App Index first. Only the explicit CLI update opts in to the
;;;; independently verified catalog. Other callers retain their existing plist.

(defun %hub-read-index-source (source)
  (let ((path (or (%hub-file-url-path source) source)))
    (let ((bytes (cond ((%hub-http-url-p source) (%catalog-fetch-index source))
                       ((han.path:file-exists-p path)
                        (%catalog-read-bytes path +catalog-index-limit+))
                       ((%hub-file-url-path source)
                        (%hub-error "update-local-missing" :path path))
                       (t (%hub-error "update-source" :source source)))))
      (values (%catalog-decode bytes) bytes))))

(defun %hub-validate-index-string (string source)
  (unless (%hub-non-empty-string-p string)
    (%hub-error "update-empty" :source source))
  (let ((index (handler-case (%catalog-parse string) (%catalog-error () nil))))
    (unless (and (hash-table-p index)
                 (equal (gethash "schema_version" index) "taffish.index/v1")
                 (hash-table-p (gethash "packages" index))
                 (hash-table-p (gethash "commands" index)))
      (%hub-error "update-invalid" :source source))
    (values string index)))

(defun %hub-stage-index (directory name text bytes)
  (let ((path (han.path:join-path directory name)))
    (if bytes
        (with-open-file (out path :direction :output :if-exists :error
                                 :element-type '(unsigned-byte 8))
          (write-sequence bytes out))
        (with-open-file (out path :direction :output :if-exists :error)
          (write-string text out)))
    path))

(defun %hub-next-index-snapshot (home timestamp)
  ;; Always called under the writer lock. Keep the usual name when available.
  (loop for count from 0
        for name = (if (zerop count) timestamp (format nil "~A.~D" timestamp count))
        for file = (%hub-index-snapshot-file home name)
        unless (%catalog-safe-file file t) return file))

(defun %hub-publish-index-origin (home scope stage digest site)
  ;; Write before the Index switch, under the same writer lock. Interrupted
  ;; pairs with different hashes cannot authorize adopting a stale catalog.
  (let ((file (han.path:join-path stage "catalog-source.json")))
    (han.json:write-json-file
     file (han.json:json-object (cons "schema" "taffish.catalog-source/v1")
                                (cons "index_sha256" digest)
                                (cons "trust" (%catalog-trust site))))
    (%catalog-access scope "644" file)
    (%catalog-replace file (%catalog-index-origin home))))

(defun %hub-index-origin-token (home)
  ;; A damaged optional marker grants no adoption rights. A legacy Index
  ;; can still be stored while this path is unusable.
  (let ((file (%catalog-index-origin home)))
    (handler-case
        (when (%catalog-safe-file file t)
          (han.digest:sha256-octets (%catalog-read-bytes file +catalog-manifest-limit+)))
      (%catalog-error () :unavailable)
      (file-error () :unavailable)
      (stream-error () :unavailable))))

(defun %hub-save-index (home scope timestamp text bytes prior &optional catalog-site
                                                                  (origin-token nil guard-origin))
  (let* ((index-dir (%catalog-ensure-directory (%taffish-home-dir home "index")))
         (snapshots (%catalog-ensure-directory (%hub-index-snapshots-dir home)))
         (current (%hub-index-current-file home)))
    (%catalog-access scope "755" index-dir snapshots)
    (%call-with-catalog-temp-directory
     index-dir
     (lambda (dir)
       (let* ((copy (%hub-stage-index dir "snapshot.json" text bytes))
              (next (%hub-stage-index dir "current.json" text bytes))
              (digest (han.digest:sha256-file next)))
         (%catalog-access scope "644" copy next)
         (%call-with-index-lock
          home
          (lambda ()
            (unless (and (equal prior (%catalog-file-digest current))
                         (or (not guard-origin) (equal origin-token (%hub-index-origin-token home))))
              (%hub-error "update-race"))
            (let ((snapshot (%hub-next-index-snapshot home timestamp)))
              (when catalog-site
                (%hub-publish-index-origin home scope dir digest catalog-site))
              (%catalog-replace copy snapshot)
              (%catalog-replace next current)
              (values snapshot digest)))))))))

(defun %print-catalog-update-result (catalog)
  (case (getf catalog :status)
    ((:updated :unchanged)
     (%hub-print-message (if (eq (getf catalog :status) :updated)
                             "catalog.updated" "catalog.unchanged")
                         :generation (getf catalog :generation)
                         :apps (getf catalog :apps) :versions (getf catalog :versions)
                         :archive (%hub-message (if (getf catalog :reused)
                                                    "catalog.reused" "catalog.fetched"))))
    ((:failed :superseded)
     (let ((active (getf catalog :active-generation)))
       (handler-case
           (write-line (%hub-message "catalog.warning"
                                     :stage (getf catalog :stage) :reason (getf catalog :reason)
                                     :detail (getf catalog :detail)
                                     :state (if active
                                                (%hub-message "catalog.retained" :generation active)
                                                (%hub-message "catalog.unavailable")))
                       *error-output*)
         (stream-error () nil)))))
  nil)

(defun %print-hub-update-result (result)
  (%hub-print-message "update.header")
  (%print-hub-info-field "scope"
                         (string-downcase (string (getf result :scope))))
  (%print-hub-info-field "source" (%catalog-display-source (getf result :source)))
  (%print-hub-info-field "current" (getf result :current-file))
  (%print-hub-info-field "snapshot" (getf result :snapshot-file))
  (%print-hub-info-field "bytes" (getf result :bytes))
  (%print-catalog-update-result (getf result :interface-catalog)))

(defun %hub-update-index (home scope source sync-interface-catalog)
  (%operation-stage (if (%hub-http-url-p source) "download" "read-index"))
  (let* ((timestamp (%hub-timestamp))
         (current (%hub-index-current-file home))
         (prior (%catalog-file-digest current))
         (origin-token (%hub-index-origin-token home)))
    (multiple-value-bind (text bytes) (%hub-read-index-source source)
      (let ((index (nth-value 1 (%hub-validate-index-string text (%catalog-display-source source)))))
        (%operation-stage "save-index")
        (multiple-value-bind (snapshot digest)
            (%hub-save-index home scope timestamp text bytes prior
                             (and sync-interface-catalog (not (eq origin-token :unavailable))
                                  (or (nth-value 1 (gethash "interface_catalog" index))
                                      (stringp origin-token))
                                  (or (%catalog-site source) :unsupported))
                             origin-token)
          (append (list :scope scope :home (%directory-namestring home)
                        :source source :current-file (han.path:->namestring current)
                        :snapshot-file (han.path:->namestring snapshot)
                        :timestamp timestamp :bytes (length bytes))
                  (when sync-interface-catalog
                    (list :interface-catalog
                          (%hub-sync-interface-catalog home scope source index digest)))))))))

(defun hub-update (&key index-url (scope :user) user-home system-home (verbose t)
                     (sync-interface-catalog nil))
  (%with-operation-progress (verbose)
    (let* ((scope (%normalize-taffish-scope scope))
           (user (%taffish-user-home user-home))
           (system (%taffish-system-home system-home))
           (home (%hub-selected-root
                  (%taffish-home :scope scope :user-home user :system-home system)))
           (source (%resolve-taffish-index-url :explicit-url index-url :scope scope
                                                :user-home user :system-home system))
           (result (%hub-update-index home scope source sync-interface-catalog)))
      (when verbose
        (%operation-progress-yield)
        (%print-hub-update-result result))
      result)))
