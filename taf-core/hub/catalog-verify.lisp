(in-package :taf.core)

;;;; The catalog is a subset of the App Index. Its independent anchor table
;;;; binds each exact packaging release to a source commit and a Hub directory.

(defun %catalog-alnum-p (ch)
  (or (%ascii-alpha-char-p ch) (%cwl-ascii-digit-p ch)))

(defun %catalog-name-p (text &optional (extra "_.-"))
  (and (stringp text) (plusp (length text)) (%catalog-alnum-p (char text 0))
       (every (lambda (ch) (or (%catalog-alnum-p ch) (find ch extra))) text)))

(defun %catalog-repository-p (text)
  (let ((prefix "https://github.com/"))
    (and (%hub-string-prefix-p prefix text)
         (let ((pair (%split-string-on-char (subseq text (length prefix)) #\/)))
           (and (= (length pair) 2)
                (every (lambda (s) (and (plusp (length s)) (not (member s '("." "..") :test #'equal)))) pair)
                (every (lambda (c) (or (%catalog-alnum-p c) (find c "_-"))) (first pair))
                (every (lambda (c) (or (%catalog-alnum-p c) (find c "_.-"))) (second pair)))))))

(defun %catalog-version-parts (id)
  ;; The upstream version may itself include hyphens or "-r".
  ;; The complete ZIP member name must fit in a 16-bit length field.
  (let ((at (and (stringp id) (< (length id) 65536) (search "-r" id :from-end t))))
    (%catalog-ensure (and at (%catalog-name-p (subseq id 0 at) "_.+-")
                          (%catalog-positive-digits-p (subseq id (+ at 2))))
                     "version" "Expected an exact packaging version ending in -rN.")
    (values (subseq id 0 at) (parse-integer id :start (+ at 2)))))

(defun %catalog-identity (row)
  (list (han.json:get-json row "repository") (han.json:get-json row "app")
        (han.json:get-json row "version_id") (han.json:get-json row "command")
        (han.json:get-json (han.json:get-json row "source") "commit")))

(defun %catalog-anchor-project (row)
  (%catalog-shape row "anchor" '("repository" "app" "version_id" "command" "source" "hub_path"))
  (%catalog-shape (gethash "source" row) "anchor.source" '("commit"))
  (destructuring-bind (repo app id command commit) (%catalog-identity row)
    (let* ((path (gethash "hub_path" row))
           (parts (and (stringp path) (%split-string-on-char path #\/))))
      (%catalog-ensure (and (%catalog-repository-p repo) (%catalog-name-p app)
                            (%catalog-name-p command) (%catalog-hex-p commit 40)
                            (>= (length parts) 3) (every #'%catalog-name-p parts)
                            (equal (car (last parts)) app))
                       "anchor" "Invalid App identity or Hub directory in anchor.")
      (multiple-value-bind (version release) (%catalog-version-parts id)
        (list :name app :command-name command :repository-url repo
              :version version :release release :hub-path path)))))

(defun %catalog-check-index-record (index key project)
  (destructuring-bind (repo app id command commit) key
    (let* ((package (han.json:get-json (han.json:get-json index "packages") app))
           (record (han.json:get-json (han.json:get-json package "versions") id)))
      (%catalog-ensure
       (and (equal (han.json:get-json record "name") app)
            (equal (han.json:get-json record "version_id") id)
            (equal (han.json:get-json record "version") (getf project :version))
            (eql (han.json:get-json record "release") (getf project :release))
            (equal (han.json:get-json record "repository_url") repo)
            (equal (han.json:get-json (han.json:get-json record "command") "name") command)
            (equal (han.json:get-json (han.json:get-json record "source") "commit") commit))
       "index-identity" "No matching App Index record for ~A ~A." app id))))

(defun %catalog-anchors (manifest rows index)
  (%catalog-ensure (and (han.json:json-array-p rows) (= (length rows) (getf manifest :versions)))
                   "anchors" "Wrong number of release anchors.")
  (let ((projects (make-hash-table :test 'equal))
        (versions (make-hash-table :test 'equal))
        (apps (make-hash-table :test 'equal)))
    (loop for row across rows
          for project = (%catalog-anchor-project row)
          for key = (%catalog-identity row)
          for version-key = (list (second key) (third key))
          do (%catalog-ensure (not (gethash version-key versions))
                              "anchors" "Duplicate App release ~A ~A." (second key) (third key))
             (when index (%catalog-check-index-record index key project))
             (setf (gethash version-key versions) t
                   (gethash (second key) apps) t
                   (gethash key projects) project))
    (%catalog-ensure (= (getf manifest :apps) (hash-table-count apps))
                     "anchors" "App count differs from manifest.")
    projects))

(defun %catalog-pin (history key digest reason)
  (multiple-value-bind (previous present) (gethash key history)
    (%catalog-ensure (or (not present) (equal previous digest))
                     reason "Conflicting SHA-256 for previously accepted ~A." key)
    (setf (gethash key history) digest)))

(defun %catalog-pin-manifest (history trust url digest)
  (%catalog-pin history (format nil "~A|manifest|~A" trust url) digest "manifest-pin"))

(defun %catalog-pin-entries (history trust catalog)
  ;; Validated identity components cannot contain a vertical bar.
  (loop for entry across (gethash "entries" catalog)
        for key = (format nil "~A|revision|~{~A|~}~D" trust (%catalog-identity entry)
                          (gethash "description_revision" entry))
        do (%catalog-pin history key (gethash "sha256" (gethash "interface" entry)) "revision")))

(defun %catalog-archive-members (archive expected)
  (let ((members (han.zip:list-entries archive)))
    (%catalog-ensure (and (zerop (han.zip:archive-comment-length archive))
                          (= (length members) expected))
                     "members" "Unexpected ZIP comment or member count.")
    ;; Han also supports STORE and non-Unix archives. This release format
    ;; explicitly requires DEFLATE and the Unix regular-file mode.
    (dolist (member members)
      (%catalog-ensure (and (plusp (han.zip:entry-size member))
                            (= 8 (han.zip:entry-method member))
                            (= 8 (ldb (byte 4 28) (han.zip:entry-external-attributes member))))
                       "members" "Expected a regular DEFLATE member: ~A." (han.zip:entry-name member)))))

(defun %catalog-member-json (raw path)
  (handler-case (%catalog-json raw)
    (%catalog-error (e) (%catalog-fail (%catalog-reason e) "Invalid ~A: ~A" path e))))

(defun %catalog-read-directory (archive manifest)
  (let ((member (han.zip:find-entry archive "catalog.json")))
    (%catalog-ensure (and member (<= (han.zip:entry-size member) (* 16 1024 1024)))
                     "catalog" "Missing or oversized catalog.json."))
  (let ((raw (han.zip:read-entry archive "catalog.json")))
    (%catalog-ensure (equal (han.digest:sha256-octets raw) (getf manifest :catalog-sha))
                     "catalog" "SHA-256 mismatch for catalog.json.")
    (let* ((document (%catalog-shape (%catalog-member-json raw "catalog.json")
                                     "catalog.json" '("schema_version" "entries")))
           (entries (gethash "entries" document)))
      (%catalog-ensure (and (eql (gethash "schema_version" document) 1)
                            (han.json:json-array-p entries) (= (length entries) (getf manifest :versions)))
                       "catalog" "Invalid catalog version or entry count.")
      document)))

(defun %catalog-member-ref (archive ref directory filename cwl-p)
  (%catalog-shape ref filename (if cwl-p '("path" "sha256" "bytes") '("path" "sha256")))
  (%catalog-sha ref)
  (let* ((expected (concatenate 'string directory filename))
         (member (han.zip:find-entry archive expected)))
    (%catalog-ensure (and (equal (gethash "path" ref) expected) member
                          (or (not cwl-p) (eql (gethash "bytes" ref) (han.zip:entry-size member))))
                     "member" "Missing, misplaced or mis-sized ZIP member ~A." expected)
    (when cwl-p
      (%catalog-ensure (<= 1 (han.zip:entry-size member) +interface-document-limit+)
                       "size" "CWL member ~A must contain 1 to ~D bytes."
                       expected +interface-document-limit+))))

(defun %catalog-entry-project (archive entry projects)
  (%catalog-shape entry "catalog entry" '("repository" "app" "version_id" "command" "source"
                                          "profile" "description_revision" "interface" "review"))
  (%catalog-shape (gethash "source" entry) "entry.source" '("commit"))
  (let* ((key (%catalog-identity entry))
         (project (gethash key projects))
         (revision (gethash "description_revision" entry))
         (interface (gethash "interface" entry)))
    (%catalog-ensure (and project (typep revision '(integer 1 *)))
                     "entry" "Unmatched or repeated release, or invalid revision.")
    (%catalog-ensure (%help-profile-p (gethash "profile" entry))
                     "entry" "~A" (%hub-message "interface.unsupported"))
    (remhash key projects)
    (let ((directory (format nil "entries/~A/~A/rev-~D/" (getf project :hub-path) (third key) revision)))
      (%catalog-member-ref archive interface directory "interface.cwl" t)
      (%catalog-member-ref archive (gethash "review" entry) directory "review.json" nil))
    project))

(defun %catalog-read-member (archive ref)
  (let* ((name (gethash "path" ref)) (raw (han.zip:read-entry archive name)))
    (%catalog-ensure (and (or (not (nth-value 1 (gethash "bytes" ref)))
                             (= (gethash "bytes" ref) (length raw)))
                          (equal (gethash "sha256" ref) (han.digest:sha256-octets raw)))
                     "member" "Length or SHA-256 mismatch for ~A." name)
    raw))

(defun %catalog-approval-text-p (text)
  ;; Require some content beyond Unicode White_Space and C0/C1 controls.
  (and (stringp text)
       (loop for ch across text for code = (char-code ch)
             thereis (not (or (<= code #x20) (<= #x7f code #xa0)
                              (<= #x2000 code #x200a)
                              (member code '(#x1680 #x2028 #x2029 #x202f #x205f #x3000)))))))

;; SHA-256 of the frozen help-v1/SHA256SUMS bytes. This optional review
;; field identifies the standard, not the downloaded snapshot manifest.
(defparameter +help-v1-manifest-sha256+
  "ca3d5ffbc1e2a2ccdcfd03d680db16db937c0cfe334620d042154fccbd1cfa2b")

(defun %catalog-check-review (entry review)
  (let* ((interface (gethash "interface" entry))
         (identity (%catalog-shape (han.json:get-json review "identity") "review.identity"
                                   '("repository" "app" "version_id" "command" "source"
                                     "profile" "description_revision")))
         (approval (gethash "approval" review)))
    (%catalog-shape (gethash "source" identity) "review.identity.source" '("commit"))
    (%catalog-ensure
     (and (equal (gethash "status" review) "approved")
          (equal (gethash "redistribution" review) "cleared")
          (equal (gethash "authoring_standard" review) "1.0")
          (equal (gethash "manifest_sha256" review +help-v1-manifest-sha256+)
                 +help-v1-manifest-sha256+)
          (equal (%catalog-identity identity) (%catalog-identity entry))
          (eql (gethash "description_revision" identity) (gethash "description_revision" entry))
          (%help-profile-p (gethash "profile" identity))
          (equal (gethash "profile" identity) (gethash "profile" entry))
          (equal (gethash "interface_sha256" review) (gethash "sha256" interface))
          (eql (gethash "interface_bytes" review (gethash "bytes" interface)) (gethash "bytes" interface))
          (%catalog-approval-text-p (han.json:get-json approval "reviewer"))
          (%catalog-approval-text-p (han.json:get-json approval "evidence"))
          (%cwl-date-p (han.json:get-json approval "date")))
     "review" "Unapproved or mismatched review for ~A." (gethash "path" interface))))

(defun %catalog-check-cwl (entry project raw)
  (let* ((ref (gethash "interface" entry))
         (summary (handler-case (%project-interface-summary-from-octets project raw)
                    (simple-error (e)
                      (%catalog-fail "cwl" "Invalid ~A: ~A" (gethash "path" ref) e)))))
    (%catalog-ensure (and (eq :ready (getf summary :interface-status))
                          (equal (getf summary :interface-profile) (gethash "profile" entry))
                          (eql (getf summary :interface-revision) (gethash "description_revision" entry))
                          (equal (getf summary :interface-sha256) (gethash "sha256" ref)))
                     "cwl" "Interface metadata or digest mismatch for ~A." (gethash "path" ref))
    summary))

(defmacro %with-catalog-archive ((archive path) &body body)
  `(handler-case
       (han.zip:with-open-archive (,archive ,path :max-archive-size +catalog-zip-limit+
                                   :max-entries (1+ (* 2 +catalog-version-limit+))
                                   :max-entry-size +catalog-zip-limit+ :max-total-size (* 2048 1024 1024))
         ,@body)
     (han.zip:zip-error (e) (%catalog-fail "zip" "Invalid catalog ZIP: ~A" e))))

(defun %catalog-verify (manifest anchors-doc zip-path index &key (full t))
  "Verify a size/hash-checked ZIP and decoded independent anchors. Only a
previously verified, byte-identical archive may skip the payload checks."
  (let ((projects (%catalog-anchors manifest anchors-doc index)))
    (with-open-file (stream zip-path :element-type '(unsigned-byte 8))
      (%catalog-ensure (= (file-length stream) (getf manifest :zip-bytes))
                       "zip" "ZIP length differs from manifest."))
    (%with-catalog-archive (archive zip-path)
      (%catalog-archive-members archive (getf manifest :members))
      (let* ((catalog (%catalog-read-directory archive manifest))
             (entries (gethash "entries" catalog))
             (matched (map 'vector (lambda (entry) (%catalog-entry-project archive entry projects))
                           entries)))
        ;; Each unique release consumes exactly one anchor and two disjoint
        ;; member names. Together with the count this rules out unlisted files.
        (%catalog-ensure (zerop (hash-table-count projects)) "anchors" "Unreferenced source anchor.")
        (when full
          (loop for entry across entries for project across matched
                for review = (gethash "review" entry)
                for cwl = (gethash "interface" entry)
                do (%catalog-check-review entry (%catalog-member-json (%catalog-read-member archive review)
                                                                      (gethash "path" review)))
                   ;; The project checker already hashes the exact CWL bytes.
                   (%catalog-check-cwl entry project (han.zip:read-entry archive (gethash "path" cwl)))))
        catalog))))

(defun %catalog-release (zip-path catalog identity)
  "Keep the descriptors used for the read alongside the original octets."
  (let ((entry (find identity (gethash "entries" catalog)
                     :test #'equal :key #'%catalog-identity)))
    (when entry
      (%with-catalog-archive (archive zip-path)
        (values (%catalog-read-member archive (gethash "interface" entry))
                (%catalog-read-member archive (gethash "review" entry))
                entry)))))

