(in-package :taf.core)

;;;; The Index selects an exact release. A manifest is optional corroborating
;;;; evidence, never a source of alternative revisions or download sites.

(defconstant +catalog-manifest-limit+ (* 64 1024)) ; pointers and receipts only
(defvar *catalog-stage* nil)

(defun %catalog-step (stage)
  (setf *catalog-stage* stage)
  (%operation-stage stage :force-p t))

(defun %catalog-root (home)
  (%taffish-home-dir home "interface-catalog"))

(defun %catalog-index-origin (home)
  (han.path:join-path home "index/catalog-source.json"))

(defun %catalog-trust (site)
  (cond ((member site '(:github :gitee "github" "gitee") :test #'equal) "official")
        ((member site '(:local "local") :test #'equal) "local")
        (t "unsupported")))

(defun %catalog-bounded-json (path limit &optional digest)
  (%catalog-safe-file path)
  (let ((bytes (%catalog-read-bytes path limit)))
    (when digest
      (%catalog-ensure (equal digest (han.digest:sha256-octets bytes))
                       "digest" "Cached metadata digest mismatch."))
    (%catalog-json bytes)))

(defun %catalog-access (scope mode &rest paths)
  (when (eq scope :system)
    (let ((argv (list* (%catalog-utility "chmod") mode (mapcar #'%catalog-native-name paths))))
      (%catalog-ensure (eql 0 (nth-value 2 (han.os:run-program argv)))
                       "permissions" "Could not publish readable system metadata."))))

(defun %catalog-diagnostic (condition)
  ;; Untrusted member names and diagnostics must never control a terminal.
  (let ((string (princ-to-string condition)))
    (map 'string (lambda (c) (if (or (< (char-code c) 32) (<= 127 (char-code c) 159)) #\Space c))
         (subseq string 0 (min 350 (length string))))))


(defun %catalog-origin-site (origin)
  (let ((site (han.json:get-json origin "site")))
    (cond ((equal site "github") :github)
          ((equal site "gitee") :gitee)
          ((equal site "local") :local))))

(defun %catalog-origin-matches-p (origin digest site &optional scope)
  (let ((actual (%catalog-origin-site origin)))
    (and actual
         (equal (string-downcase site) (gethash "site" origin))
         (equal "taffish.catalog-source/v2" (gethash "schema" origin))
         (%catalog-hex-p digest 64)
         (equal digest (gethash "index_sha256" origin))
         (equal (%catalog-trust actual) (gethash "trust" origin))
         (if scope (equal (string-downcase scope) (gethash "scope" origin))
             (member (gethash "scope" origin) '("user" "system") :test #'equal))
         (or (not (eq actual :local))
             (%hub-string-prefix-p "/" (gethash "local_index" origin))))))

(defun %catalog-read-origin (home)
  (let ((file (%catalog-index-origin home)))
    (when (%catalog-safe-file file t)
      (%catalog-bounded-json file +catalog-manifest-limit+))))

(defun %catalog-index-authorizes-p (home digest site &optional scope)
  (%catalog-origin-matches-p (%catalog-read-origin home) digest site scope))

(defstruct (%catalog-state (:conc-name %cs-))
  index index-sha site scope local-index entries)

(defun %catalog-authorized-state (home state)
  (let ((origin (%catalog-read-origin home)))
    (%catalog-ensure
     (and (%catalog-origin-matches-p origin (%cs-index-sha state) (%cs-site state) (%cs-scope state))
          (or (null (%cs-local-index state))
              (equal (%cs-local-index state) (gethash "local_index" origin)))
          (equal (%cs-index-sha state) (%catalog-file-digest (%hub-index-current-file home))))
     "catalog-source" "The Index or its download source changed. Retry after taf update."))
  state)

(defun %catalog-manifest-file (home descriptor &optional (suffix ".json"))
  (han.path:join-path (%catalog-root home) "manifests/"
                      (concatenate 'string (%catalog-sha (gethash "manifest" descriptor)) suffix)))

(defun %catalog-fetched-p (file ref)
  (and (%catalog-safe-file file t)
       (with-open-file (in file :element-type '(unsigned-byte 8))
         (and (eql (file-length in) (gethash "bytes" ref))
              (equal (han.digest:sha256-stream in) (%catalog-sha ref))))))

(defun %catalog-check-selection (entries entry)
  (%catalog-ensure
   (let ((actual (gethash (%catalog-identity entry) entries)))
     (and actual (%catalog-same-entry-p entry actual)))
   "manifest-binding" "Selected archive disagrees with catalog.json for ~A ~A."
   (gethash "app" entry) (gethash "version_id" entry)))

(defun %catalog-check-selections (index entries)
  ;; Catalog can cover releases not retained in this Index. Only the Index
  ;; decides whether a particular release uses a bundle or a ZIP.
  (loop for name being the hash-keys of (gethash "packages" index) using (hash-value package)
        for versions = (han.json:get-json package "versions")
        when (hash-table-p versions)
          do (loop for id being the hash-keys of versions using (hash-value record)
                   when (equal "catalog" (han.json:get-json (han.json:get-json record "interface") "source"))
                     do (%catalog-ensure (and (equal name (gethash "name" record))
                                            (equal id (gethash "version_id" record)))
                                       "manifest-binding" "Mismatched package or version key.")
                        (%catalog-check-selection entries (nth-value 1 (%catalog-choice index record))))))

(defun %catalog-publish-file (home scope state file dest)
  (%catalog-access scope "644" file)
  (%call-with-index-lock
   home
   (lambda ()
     (handler-case (%catalog-authorized-state home state)
       (%catalog-error () (%catalog-fail "superseded" "Another update changed the App Index.")))
     (%catalog-replace file dest))))

(defun %catalog-sync-manifest (home state descriptor)
  (let* ((scope (%cs-scope state))
         (ref (gethash "manifest" descriptor))
         (commit (gethash "commit" descriptor))
         (root (%catalog-ensure-directory (%catalog-root home)))
         (folder (%catalog-ensure-directory (han.path:join-path root "manifests/")))
         (file (%catalog-manifest-file home descriptor))
         (cached (%catalog-fetched-p file ref)))
    (%catalog-access scope "755" root folder)
    (unless cached
      (%call-with-catalog-temp-directory
       folder
       (lambda (stage)
         (let ((next (han.path:join-path stage "catalog.json")))
           (handler-case
               (%catalog-fetch (%cs-site state) (%cs-local-index state)
                               (list commit "catalog.json") next +catalog-document-limit+
                               :bytes (gethash "bytes" ref) :sha (%catalog-sha ref))
             (%catalog-error (e)
               ;; A failed GET supplies no evidence. Wrong bytes do. Remember
               ;; them as a rejection until we receive the declared document.
               (when (member (%catalog-reason e) '("size" "digest") :test #'equal)
                 (let ((mark (han.path:join-path stage "rejected")))
                   (han.json:write-json-file mark (gethash "manifest" descriptor))
                   (%catalog-publish-file home scope state mark
                                          (%catalog-manifest-file home descriptor ".rejected"))))
               (error e)))
           ;; The immutable bytes are evidence even for a contradictory entry.
           ;; Check the requested row again on every use, including cache hits.
           (%catalog-publish-file home scope state next file)))))
    (let* ((doc (%catalog-bounded-json file +catalog-document-limit+ (%catalog-sha ref)))
           (entries (%catalog-entries doc))
           (names (make-hash-table :test 'equal)))
      (%catalog-check-selections (%cs-index state) entries)
      (loop for key being the hash-keys of entries do (setf (gethash (second key) names) t))
      (list :status (if cached :unchanged :updated) :stage *catalog-stage*
            :generation commit :manifest-sha256 (%catalog-sha ref)
            :apps (hash-table-count names) :versions (hash-table-count entries)
            :reused cached :transferred-bytes *catalog-transferred-bytes*))))

(defun %hub-sync-interface-catalog (home scope source index index-sha)
  (let ((*catalog-stage* "catalog-manifest") (*catalog-transferred-bytes* 0))
    (flet ((failed (reason condition)
             (list :status (if (equal reason "superseded") :superseded :failed)
                   :stage *catalog-stage* :reason reason :detail (%catalog-diagnostic condition)
                   :transferred-bytes *catalog-transferred-bytes*)))
      (handler-case
          (let ((descriptor (%catalog-source index))
                (site (%catalog-site source)))
            (unless descriptor
              (return-from %hub-sync-interface-catalog (list :status :not-advertised)))
            (%catalog-step "catalog-manifest")
            (%catalog-ensure site "unsupported-source" "~A" (%hub-message "catalog.unsupported"))
            (%catalog-sync-manifest
             home (make-%catalog-state :site site :scope scope :index index :index-sha index-sha
                                       :local-index (when (eq site :local)
                                                      (%catalog-native-name (or (%hub-file-url-path source) source))))
             descriptor))
        (%catalog-error (e) (failed (%catalog-reason e) e))
        (file-error (e) (failed "io" e))
        (stream-error (e) (failed "io" e))))))
