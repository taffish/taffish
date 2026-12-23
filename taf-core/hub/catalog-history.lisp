(in-package :taf.core)

;;;; Revision pins outlive the download cache. GitHub and Gitee publish the
;;;; same releases. The selected home and the local trust class stay separate.

(defun %catalog-history-key (trust entry)
  ;; This is also the v1 history key. Validated components cannot contain '|'.
  (format nil "~A|revision|~{~A|~}~D" trust (%catalog-identity entry)
          (gethash "description_revision" entry)))

(defun %catalog-history-file (home key)
  (han.path:join-path home "interface-history/"
                      (concatenate 'string (han.digest:sha256-string
                                            (concatenate 'string "help-v1|" key)) ".json")))

(defun %catalog-legacy-json (file &optional digest (limit +catalog-manifest-limit+))
  ;; Never let an unreadable old snapshot suppress unrelated releases.
  (handler-case (%catalog-bounded-json file limit digest)
    (%catalog-error () nil) (file-error () nil) (stream-error () nil)))

(defun %catalog-legacy-row (root receipt entry)
  ;; Before history.json, only the directory in the *selected* archive
  ;; identified verified releases. Read no CWL, reviews or orphan snapshots.
  (handler-case
      (let ((file (han.path:join-path root "objects/"
                                     (concatenate 'string (%catalog-sha receipt "archive_sha256") ".zip"))))
        (%catalog-safe-file file)
        (han.zip:with-open-archive (archive file :max-archive-size (* 128 1024 1024)
                                    :max-entries (1+ (* 2 +catalog-version-limit+))
                                    :max-entry-size (* 128 1024 1024) :max-total-size (* 2048 1024 1024))
          (let ((member (han.zip:find-entry archive "catalog.json")))
            (unless (and member (<= (han.zip:entry-size member) +catalog-document-limit+))
              (return-from %catalog-legacy-row nil)))
          (let* ((raw (han.zip:read-entry archive "catalog.json"))
                 (doc (when (equal (han.digest:sha256-octets raw) (%catalog-sha receipt "catalog_sha256"))
                        (%catalog-json raw)))
                 (rows (han.json:get-json doc "entries")))
            (when (and (eql 1 (han.json:get-json doc "schema_version"))
                       (han.json:json-array-p rows) (eql (length rows) (gethash "app_versions" receipt)))
              (loop for row across rows
                    when (and (equal (%catalog-identity entry) (%catalog-identity row))
                              (eql (gethash "description_revision" entry) (gethash "description_revision" row)))
                      return row)))))
    (%catalog-error () nil) (file-error () nil) (stream-error () nil) (han.zip:zip-error () nil)))

(defun %catalog-check-legacy-pin (key next pin row)
  ;; A directory can classify only a pin for that exact document.
  (let* ((old (han.json:get-json (han.json:get-json row "interface") "sha256"))
         (profile (and (%catalog-hex-p old 64) (or (null pin) (equal pin old)) (gethash "profile" row))))
    (when (and (or pin old) (not (equal (or pin old) next))
               (not (equal profile "help-v1-draft5")))
      (if (%help-profile-p profile)
          (%catalog-fail "revision" "Conflicting previously verified help-v1 revision for ~A." key)
          (%catalog-fail "history"
                         "Conflicting unclassified revision for ~A. Check the original Catalog receipt." key)))))

(defun %catalog-check-legacy-history (root pointer trust key entry)
  (let* ((id (han.json:get-json pointer "snapshot_id"))
         (sha (han.json:get-json pointer "receipt_sha256"))
         (dir (when (%catalog-hex-p id 64) (han.path:join-path root "snapshots/" (concatenate 'string id "/"))))
         (receipt (and dir (%catalog-hex-p sha 64)
                       (%catalog-legacy-json (han.path:join-path dir "receipt.json") sha))))
    (when (and (equal (han.json:get-json receipt "schema") "taffish.interface-cache/v1")
               (typep (gethash "validator" receipt) '(integer 1 7))
               (%catalog-generation-p (gethash "generation" receipt))
               (equal (gethash "generation" receipt) (gethash "generation" pointer))
               (%catalog-hex-p (gethash "archive_sha256" receipt) 64)
               (equal (gethash "archive_sha256" receipt) (gethash "archive_sha256" pointer)))
      (let* ((digest (gethash "history_sha256" receipt))
             (history (and (%catalog-hex-p digest 64)
                           (%catalog-legacy-json (han.path:join-path dir "history.json")
                                                 digest (* 64 1024 1024))))
             (pin (han.json:get-json history key))
             (next (%catalog-sha (gethash "interface" entry))))
        ;; Cumulative pins span sites. The receipt can prove a profile only
        ;; for the trust class of its particular archive.
        (unless (and (hash-table-p history) (or (not pin) (equal pin next)))
          (%catalog-check-legacy-pin key next pin
                                     (when (equal trust (%catalog-trust (gethash "site" receipt)))
                                       (%catalog-legacy-row root receipt entry))))))))

(defun %catalog-check-history (home site entry &key (check-legacy-p t))
  "Check without writing. The second value indicates an existing v2 pin."
  (let* ((trust (%catalog-trust site))
         (key (%catalog-history-key trust entry))
         (file (%catalog-history-file home key)))
    (%catalog-ensure (not (equal trust "unsupported")) "catalog-source" "Unsupported history source.")
    (if (%catalog-safe-file file t)
        (let ((pin (%catalog-bounded-json file +catalog-manifest-limit+)))
          (%catalog-ensure
           (and (equal (han.json:get-json pin "schema") "taffish.interface-history/v2")
                (equal trust (gethash "trust" pin)) (%help-profile-p (gethash "profile" pin))
                (%catalog-same-entry-p entry (gethash "entry" pin)))
           "revision" "Previously verified Catalog revision changed for ~A." key)
          (values t t))
        (when check-legacy-p
          (let* ((root (%catalog-root home))
                 (current (%catalog-legacy-json (han.path:join-path root "current.json")))
                 (anchor (%catalog-legacy-json (han.path:join-path root "history-anchor.json"))))
            (%catalog-check-legacy-history root current trust key entry)
            (unless (every (lambda (k) (equal (han.json:get-json anchor k) (han.json:get-json current k)))
                           '("snapshot_id" "receipt_sha256" "generation" "archive_sha256"))
              (%catalog-check-legacy-history root anchor trust key entry))
            (values t nil))))))

(defun %catalog-save-history (home scope site entry)
  "Recheck concurrent v2 pins under the Index lock. The caller has already
checked the read-only legacy archive before taking this lock."
  (let ((*catalog-path-probes* nil))
    (unless (nth-value 1 (%catalog-check-history home site entry :check-legacy-p nil))
      (let* ((trust (%catalog-trust site))
             (file (%catalog-history-file home (%catalog-history-key trust entry)))
             (dir (%catalog-ensure-directory (%taffish-home-dir home "interface-history"))))
        (%catalog-access scope "755" dir)
        (%call-with-catalog-temp-directory
         dir (lambda (stage)
               (let ((next (han.path:join-path stage "history.json")))
                 (han.json:write-json-file
                  next (han.json:json-object (cons "schema" "taffish.interface-history/v2")
                                             (cons "trust" trust) (cons "profile" "help-v1")
                                             (cons "entry" entry)))
                 (%catalog-read-bytes next +catalog-manifest-limit+)
                 (%catalog-access scope "644" next)
                 (%catalog-replace next file))))))
    t))
