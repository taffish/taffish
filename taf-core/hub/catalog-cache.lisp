(in-package :taf.core)

;;;; A reader pins one receipt, its two immutable metadata files, and a
;;;; content-addressed ZIP. Only current.json makes a generation visible.

(defconstant +catalog-validation-version+ 7)
(defconstant +catalog-manifest-limit+ (* 64 1024))
(defconstant +catalog-anchors-limit+ (* 16 1024 1024))
(defconstant +catalog-history-limit+ (* 64 1024 1024))
(defvar *catalog-stage* nil)

(defstruct (%catalog-state (:conc-name %cs-))
  url site manifest manifest-sha anchors zip directory catalog index-sha current-checks-p history-sha)

(defun %catalog-step (stage)
  (setf *catalog-stage* stage)
  (%operation-stage stage :force-p t))

(defun %catalog-root (home)
  (%taffish-home-dir home "interface-catalog"))

(defun %catalog-current (home)
  (han.path:join-path (%catalog-root home) "current.json"))

(defun %catalog-history-anchor (home)
  (han.path:join-path (%catalog-root home) "history-anchor.json"))

(defun %catalog-head-digests (home)
  (list (%catalog-file-digest (%catalog-current home))
        (%catalog-file-digest (%catalog-history-anchor home))))

(defun %catalog-index-origin (home)
  (han.path:join-path home "index/catalog-source.json"))

(defun %catalog-trust (site)
  (cond ((member site '(:github :gitee "github" "gitee") :test #'equal) "official")
        ((member site '(:local "local") :test #'equal) "local")
        (t "unsupported")))

(defun %catalog-origin-matches-p (origin digest site)
  (let ((trust (%catalog-trust site)))
    (and (hash-table-p origin)
         (equal "taffish.catalog-source/v1" (gethash "schema" origin))
         (%catalog-hex-p digest 64)
         (equal digest (gethash "index_sha256" origin))
         (not (equal trust "unsupported"))
         (equal trust (gethash "trust" origin)))))

(defun %catalog-index-authorizes-p (home digest site)
  (let ((file (%catalog-index-origin home)))
    (and (%catalog-safe-file file t)
         (%catalog-origin-matches-p (%catalog-bounded-json file +catalog-manifest-limit+)
                                    digest site))))

(defun %catalog-object (home manifest)
  (han.path:join-path (%catalog-root home) "objects/"
                      (concatenate 'string (getf manifest :zip-sha) ".zip")))

(defun %catalog-bounded-json (path limit &optional digest)
  (%catalog-safe-file path)
  (let ((bytes (%catalog-read-bytes path limit)))
    (when digest
      (%catalog-ensure (equal digest (han.digest:sha256-octets bytes))
                       "digest" "Cached metadata digest mismatch."))
    (%catalog-json bytes)))

(defun %catalog-zip-matches-p (path manifest)
  (and (%catalog-safe-file path t)
       (with-open-file (in path :element-type '(unsigned-byte 8))
         (and (= (file-length in) (getf manifest :zip-bytes))
              (equal (han.digest:sha256-stream in) (getf manifest :zip-sha))))))

(defun %catalog-receipt (state)
  (let* ((m (%cs-manifest state))
         (receipt
           (han.json:json-object
            (cons "schema" "taffish.interface-cache/v1")
            (cons "validator" +catalog-validation-version+)
            (cons "nested_bindings_checked" (if (%cs-current-checks-p state) t :false))
            (cons "verified_at" (%hub-timestamp))
            (cons "site" (%cs-site state))
            (cons "manifest_url" (%cs-url state))
            (cons "manifest_sha256" (%cs-manifest-sha state))
            (cons "generation" (getf m :generation))
            (cons "archive_sha256" (getf m :zip-sha))
            (cons "archive_bytes" (getf m :zip-bytes))
            (cons "anchors_sha256" (getf m :anchors-sha))
            (cons "catalog_sha256" (getf m :catalog-sha))
            (cons "apps" (getf m :apps))
            (cons "app_versions" (getf m :versions)))))
    (when (%cs-history-sha state)
      (setf (gethash "history_sha256" receipt) (%cs-history-sha state)))
    receipt))

(defun %catalog-checked-receipt (state receipt)
  (let ((expected (%catalog-receipt state)))
    (maphash (lambda (key value)
               ;; Old receipts remain useful for revision history. They
               ;; cannot certify checks added since the previous sync.
               (unless (member key '("validator" "verified_at" "nested_bindings_checked") :test #'equal)
                 (%catalog-ensure (equal value (gethash key receipt))
                                  "receipt" "Inconsistent cached ~A." key)))
             expected)))

(defun %catalog-load-assets (state)
  (let* ((dir (%cs-directory state))
         (url (%cs-url state))
         (record (%cs-manifest state))
         (document (%catalog-bounded-json (han.path:join-path dir "snapshot.json")
                                          +catalog-manifest-limit+ (%cs-manifest-sha state)))
         (manifest (%catalog-manifest document (%catalog-pointer url) (getf record :generation))))
    (loop for (key value) on record by #'cddr
          do (%catalog-ensure (equal value (getf manifest key)) "receipt" "Cached manifest differs at ~A." key))
    (setf (%cs-anchors state)
          (%catalog-bounded-json (han.path:join-path dir "app-source-anchors.json")
                                 +catalog-anchors-limit+ (getf manifest :anchors-sha))
          (%cs-manifest state) manifest)
    state))

(defun %catalog-load-state (home directory receipt pointer verify-archive)
  (let* ((url (gethash "manifest_url" receipt))
         (site (gethash "site" receipt))
         (digest (%catalog-sha receipt "manifest_sha256"))
         (generation (nth-value 2 (%catalog-pointer url)))
         (manifest (list :generation generation :zip-sha (%catalog-sha receipt "archive_sha256")
                         :zip-bytes (%catalog-count receipt "archive_bytes" +catalog-zip-limit+)
                         :anchors-sha (%catalog-sha receipt "anchors_sha256")
                         :catalog-sha (%catalog-sha receipt "catalog_sha256")
                         :apps (%catalog-count receipt "apps" +catalog-version-limit+)
                         :versions (%catalog-count receipt "app_versions" +catalog-version-limit+)))
         (zip (%catalog-object home manifest))
         (state (make-%catalog-state :url url :site site :manifest manifest :manifest-sha digest
                                     :zip zip :directory directory
                                     :current-checks-p (and (eql +catalog-validation-version+ (gethash "validator" receipt))
                                                            (eq t (gethash "nested_bindings_checked" receipt))))))
    (%catalog-ensure (and (typep (gethash "validator" receipt) `(integer 1 ,+catalog-validation-version+))
                          (member site '("github" "gitee" "local") :test #'equal)
                          (equal generation (gethash "generation" pointer))
                          (equal (getf manifest :zip-sha) (gethash "archive_sha256" pointer)))
                     "receipt" "Catalog pointer does not match its receipt.")
    (when (nth-value 1 (gethash "history_sha256" receipt))
      (setf (%cs-history-sha state) (%catalog-sha receipt "history_sha256")))
    (%catalog-checked-receipt state receipt)
    (when verify-archive
      (%catalog-load-assets state)
      (%catalog-ensure (%catalog-zip-matches-p zip manifest) "receipt" "Cached archive differs from its receipt."))
    state))

(defun %catalog-read-pointer (file)
  (flet ((invalid ()
           (%catalog-fail "catalog-pointer"
                          "Invalid catalog pointer ~A. Restore a verified pointer backup if an update from its original source cannot recover it."
                          (%catalog-native-name file))))
    (let ((pointer (handler-case (%catalog-bounded-json file +catalog-manifest-limit+)
                     (%catalog-error (condition)
                       (if (member (%catalog-reason condition) '("json" "utf8") :test #'equal)
                           (invalid)
                           (error condition))))))
      (unless (and (hash-table-p pointer)
                   (%catalog-hex-p (gethash "snapshot_id" pointer) 64)
                   (%catalog-hex-p (gethash "receipt_sha256" pointer) 64))
        (invalid))
      pointer)))

(defun %catalog-read-current (home &key (verify-archive t) (pointer-file (%catalog-current home)))
  (let* ((root (%catalog-root home))
         (pointer (%catalog-read-pointer pointer-file))
         (id (gethash "snapshot_id" pointer))
         (digest (gethash "receipt_sha256" pointer))
         (dir (han.path:join-path root "snapshots/" (concatenate 'string id "/")))
         (receipt (%catalog-bounded-json (han.path:join-path dir "receipt.json")
                                        +catalog-manifest-limit+ digest)))
    (%catalog-ensure (hash-table-p receipt) "receipt" "Invalid catalog receipt.")
    (%catalog-load-state home dir receipt pointer verify-archive)))

(defun %catalog-update-baseline (home prior)
  ;; An interrupted pointer write and a missing pointer use the same anchor.
  ;; Never substitute it for a valid pointer whose receipt or history failed.
  (when (first prior)
    (handler-case (return-from %catalog-update-baseline
                    (%catalog-read-current home :verify-archive nil))
      (%catalog-error (condition)
        (unless (and (second prior) (equal (%catalog-reason condition) "catalog-pointer"))
          (error condition)))))
  (when (second prior)
    (values (%catalog-read-current home :verify-archive nil
                                   :pointer-file (%catalog-history-anchor home))
            t)))

(defun %catalog-check-state (state index &key (full (not (%cs-current-checks-p state))))
  ;; Earlier receipts still pin bytes and revision history. Recheck every
  ;; review and document before read-only adoption or failed-update fallback.
  (setf (%cs-catalog state)
        (%catalog-verify (%cs-manifest state) (%cs-anchors state) (%cs-zip state) index
                         :full full))
  state)

(defun %catalog-authorized-state (home state)
  ;; Multiple target installs can load different Indexes in one process.
  ;; Recheck the small origin record without hashing the ZIP per target.
  (%catalog-ensure (%catalog-index-authorizes-p home (%cs-index-sha state) (%cs-site state))
                   "catalog-source" "Catalog origin does not match the current Index. Run taf update for this scope.")
  state)

(defun %catalog-adoption-state (home)
  ;; A failed refresh retains the last good ZIP. Its origin must still
  ;; agree with the selected Index before it can supply new installations.
  (let ((state (%catalog-read-current home)))
    (setf (%cs-index-sha state) (%catalog-file-digest (%hub-index-current-file home)))
    (%catalog-check-state (%catalog-authorized-state home state) nil)))

(defun %catalog-current-if-valid (home)
  ;; Missing, damaged or obsolete local evidence must not authorize reuse.
  (handler-case
      (when (%catalog-safe-file (%catalog-current home) t)
        (%catalog-adoption-state home))
    (%catalog-error () nil)
    (file-error () nil)
    (stream-error () nil)
    (han.zip:zip-error () nil)))

(defun %catalog-saved-history (old)
  (if (and old (%cs-history-sha old))
      (let ((history (%catalog-bounded-json (han.path:join-path (%cs-directory old) "history.json")
                                            +catalog-history-limit+ (%cs-history-sha old))))
        (%catalog-ensure (hash-table-p history) "history" "Invalid catalog digest history.")
        history)
      (han.json:make-json-object)))

(defun %catalog-migrate-history (old state history)
  ;; Only the active receipt proves a legacy snapshot was selected. An
  ;; unreferenced snapshot directory may be from an interrupted activation.
  (when (and old (null (%cs-history-sha old)))
    (let* ((manifest (%cs-manifest old))
           (catalog
             (cond ((equal (getf manifest :catalog-sha) (getf (%cs-manifest state) :catalog-sha))
                    (%cs-catalog state))
                   ((%catalog-zip-matches-p (%cs-zip old) manifest)
                    (%with-catalog-archive (archive (%cs-zip old))
                      (%catalog-read-directory archive manifest)))
                   (t (%catalog-fail "history" "Restore the previous catalog archive before changing snapshots.")))))
      (%catalog-pin-entries history (%catalog-trust (%cs-site old)) catalog))))

(defun %catalog-write-pointer (stage state id receipt-path)
  (let ((path (han.path:join-path stage "current.json"))
        (manifest (%cs-manifest state)))
    (han.json:write-json-file
     path (han.json:json-object
           (cons "snapshot_id" id)
           (cons "receipt_sha256" (han.digest:sha256-file receipt-path))
           (cons "generation" (getf manifest :generation))
           (cons "archive_sha256" (getf manifest :zip-sha))))
    path))

(defun %catalog-access (scope mode &rest paths)
  (when (eq scope :system)
    (let ((argv (list* (%catalog-utility "chmod") mode (mapcar #'%catalog-native-name paths))))
      (%catalog-ensure (eql 0 (nth-value 2 (han.os:run-program argv)))
                       "permissions" "Could not publish readable system metadata."))))

(defun %catalog-snapshot-files (home stage state scope history)
  ;; Publish the receipt in a fresh directory. Readers cannot reach it yet.
  (let* ((root (%catalog-root home))
         (id (han.digest:sha256-string (%catalog-native-name stage)))
         (dir (han.path:join-path root "snapshots/" (concatenate 'string id "/")))
         (snapshot (han.path:join-path dir "snapshot.json"))
         (anchors (han.path:join-path dir "app-source-anchors.json"))
         (receipt (han.path:join-path dir "receipt.json"))
         (pins (han.path:join-path dir "history.json")))
    (%catalog-ensure (eql 0 (nth-value 2 (han.os:run-program
                                          (list (%catalog-utility "mkdir") "-m" "700" (%catalog-native-name dir)))))
                     "snapshot" "Cannot reserve a new catalog snapshot.")
    (%catalog-check-directory dir)
    (%catalog-replace (han.path:join-path stage "snapshot.json") snapshot)
    (%catalog-replace (han.path:join-path stage "app-source-anchors.json") anchors)
    (han.json:write-json-file pins history)
    (with-open-file (in pins :element-type '(unsigned-byte 8))
      (%catalog-ensure (<= (file-length in) +catalog-history-limit+) "size" "Catalog digest history too large.")
      (setf (%cs-history-sha state) (han.digest:sha256-stream in)))
    (han.json:write-json-file receipt (%catalog-receipt state))
    (%catalog-access scope "755" dir)
    (%catalog-access scope "644" snapshot anchors receipt pins)
    (let ((pointer (%catalog-write-pointer stage state id receipt)))
      (%catalog-access scope "644" pointer)
      pointer)))

(defun %catalog-report (status state reused)
  (let ((m (%cs-manifest state)))
    (list :status status :stage *catalog-stage* :generation (getf m :generation)
          :active-generation (getf m :generation) :apps (getf m :apps)
          :versions (getf m :versions) :reused reused
          :transferred-bytes *catalog-transferred-bytes*)))

(defun %catalog-confirm-index (home digest &optional site)
  (%catalog-ensure (and (equal digest (%catalog-file-digest (%hub-index-current-file home)))
                        (or (null site) (%catalog-index-authorizes-p home digest site)))
                   "superseded" "Another update changed the App Index."))

(defun %catalog-save-history-anchor (home scope stage pointer)
  ;; The backup establishes a lower bound on digest history even if current
  ;; is lost. Only the current pointer authorizes reading installed data.
  (let ((file (han.path:join-path stage "history-anchor.json")))
    (with-open-file (out file :direction :output :if-exists :error :element-type '(unsigned-byte 8))
      (%catalog-copy-bounded pointer out +catalog-manifest-limit+))
    (%catalog-access scope "644" file)
    (%catalog-replace file (%catalog-history-anchor home))))

(defun %catalog-activate (home scope stage state index-sha prior reused history)
  (%catalog-step "catalog-activate")
  (let* ((manifest (%cs-manifest state))
         (object (%catalog-object home manifest))
         (pointer (%catalog-current home)))
    (%call-with-index-lock
     home
     (lambda ()
       (%catalog-confirm-index home index-sha (%cs-site state))
       (unless (equal prior (%catalog-head-digests home))
         (let ((winner (%catalog-current-if-valid home)))
           (when (and winner (%cs-current-checks-p winner)
                      (equal (%cs-site state) (%cs-site winner))
                      (equal (%cs-url state) (%cs-url winner))
                      (equal (%cs-manifest-sha state) (%cs-manifest-sha winner)))
             (return-from %catalog-activate (%catalog-report :unchanged winner t))))
         (%catalog-fail "superseded" "Another update activated a different catalog."))
       (%catalog-ensure (%catalog-zip-matches-p (%cs-zip state) manifest)
                        "digest" "Archive changed before activation.")
       (unless reused
         (%catalog-access scope "644" (%cs-zip state))
         (%catalog-replace (%cs-zip state) object))
       (let ((next (%catalog-snapshot-files home stage state scope history)))
         (%catalog-save-history-anchor home scope stage next)
         (%catalog-replace next pointer))))
    (%catalog-report :updated state reused)))

(defun %catalog-gather (home source site url stage commit path generation history)
  (let* ((snapshot (han.path:join-path stage "snapshot.json"))
         (anchors (han.path:join-path stage "app-source-anchors.json")))
    (%catalog-fetch site source (list commit path) snapshot +catalog-manifest-limit+)
    (let ((digest (han.digest:sha256-file snapshot)))
      (%catalog-pin-manifest history (%catalog-trust site) url digest)
      (let* ((manifest (%catalog-manifest
                        (%catalog-bounded-json snapshot +catalog-manifest-limit+)
                        commit generation))
             (object (%catalog-object home manifest))
             (reused (%catalog-zip-matches-p object manifest))
             (zip (if reused object (han.path:join-path stage "catalog.zip"))))
        (%catalog-step "catalog-download")
        (%catalog-fetch site source (getf manifest :anchors-source) anchors
                        +catalog-anchors-limit+ :sha (getf manifest :anchors-sha))
        (unless reused (%catalog-fetch-archive site source manifest zip))
        (values (make-%catalog-state
                 :site (string-downcase (symbol-name site)) :url url :zip zip
                 :manifest manifest :manifest-sha digest
                 :anchors (%catalog-bounded-json anchors +catalog-anchors-limit+
                                                 (getf manifest :anchors-sha)))
                reused)))))

(defun %catalog-sync-snapshot (home scope index index-sha source site url old prior recovering)
  (multiple-value-bind (commit path generation) (%catalog-pointer url)
    (let* ((root (%catalog-root home))
           (staging (han.path:join-path root "staging/"))
           (history (%catalog-saved-history old))
           (same-trust (and old (equal (%catalog-trust site) (%catalog-trust (%cs-site old))))))
      (when old
        (%catalog-pin-manifest history (%catalog-trust (%cs-site old)) (%cs-url old) (%cs-manifest-sha old)))
      (when recovering
        (%catalog-ensure (and same-trust (equal (%cs-url old) url)) "catalog-pointer"
                         "Cannot recover ~A. Restore a verified backup or update the ~A source using manifest ~A."
                         (%catalog-native-name (%catalog-current home)) (%catalog-trust (%cs-site old)) (%cs-url old)))
      (when (and (not recovering) same-trust (equal (%cs-url old) url) (%cs-current-checks-p old)
                 (%cs-history-sha old) (%catalog-zip-matches-p (%cs-zip old) (%cs-manifest old))
                 ;; A lost or damaged replica can be fetched under the existing pins.
                 (handler-case (%catalog-load-assets old)
                   (%catalog-error () nil) (file-error () nil) (stream-error () nil)))
        (%catalog-step "catalog-verify")
        (%catalog-check-state old index)
        (%call-with-index-lock
         home
         (lambda ()
           (%catalog-confirm-index home index-sha site)
           (%catalog-ensure (equal prior (%catalog-head-digests home))
                            "superseded" "Another update activated a different catalog.")
           (unless (equal (first prior) (second prior))
             (%call-with-catalog-temp-directory
              root (lambda (stage) (%catalog-save-history-anchor home scope stage (%catalog-current home)))))))
        (return-from %catalog-sync-snapshot (%catalog-report :unchanged old t)))
      (dolist (dir (list root (han.path:join-path root "objects/")
                         (han.path:join-path root "snapshots/") staging))
        (%catalog-ensure-directory dir)
        (%catalog-access scope "755" dir))
      (%call-with-catalog-temp-directory
       staging
       (lambda (stage)
         (multiple-value-bind (state reused)
             (%catalog-gather home source site url stage commit path generation history)
           (%catalog-step "catalog-verify")
           (%catalog-check-state state index
                                 :full (not (and same-trust (%cs-current-checks-p old)
                                                 (equal (getf (%cs-manifest old) :zip-sha)
                                                        (getf (%cs-manifest state) :zip-sha)))))
           (setf (%cs-current-checks-p state) t)
           (%catalog-migrate-history old state history)
           (%catalog-pin-entries history (%catalog-trust site) (%cs-catalog state))
           (%catalog-activate home scope stage state index-sha prior reused history)))))))

(defun %catalog-diagnostic (condition)
  ;; Untrusted member names and diagnostics must never control a terminal.
  (let ((string (princ-to-string condition)))
    (map 'string (lambda (c) (if (or (< (char-code c) 32) (<= 127 (char-code c) 159)) #\Space c))
         (subseq string 0 (min 350 (length string))))))

(defun %hub-sync-interface-catalog (home scope source index index-sha)
  (multiple-value-bind (descriptor present) (gethash "interface_catalog" index)
    (unless present (return-from %hub-sync-interface-catalog (list :status :not-advertised)))
    (let ((*catalog-stage* "catalog-manifest") (*catalog-transferred-bytes* 0)
          (generation nil))
      (labels ((failed (reason condition)
                 (let ((old (%catalog-current-if-valid home)))
                   (list :status (if (equal reason "superseded") :superseded :failed)
                         :stage *catalog-stage* :reason reason
                         :detail (%catalog-diagnostic condition)
                         :generation generation :transferred-bytes *catalog-transferred-bytes*
                         :active-generation (and old (getf (%cs-manifest old) :generation))))))
        (handler-case
            (let ((site (%catalog-site source))
                  (url (and (hash-table-p descriptor) (gethash "manifest_url" descriptor))))
              (%catalog-step "catalog-manifest")
              (%catalog-ensure site "unsupported-source" "~A" (%hub-message "catalog.unsupported"))
              (setf generation (nth-value 2 (%catalog-pointer url)))
              (%catalog-confirm-index home index-sha site)
              (let ((prior (%catalog-head-digests home)))
                (multiple-value-bind (old recovering) (%catalog-update-baseline home prior)
                  (%catalog-sync-snapshot home scope index index-sha source site url old prior recovering))))
          (%catalog-error (e) (failed (%catalog-reason e) e))
          (han.zip:zip-error (e) (failed "zip" e))
          (file-error (e) (failed "io" e))
          (stream-error (e) (failed "io" e)))))))
