(in-package :taf.core)

;;;; Catalog v2. A version record chooses one immutable archive, independently
;;;; of whether the optional catalog.json has been fetched. Neither supplies a host.

(defparameter +catalog-url-prefix+
  "https://raw.githubusercontent.com/taffish/interface-catalog/")
(defconstant +catalog-zip-limit+ (* 8 1024 1024))
(defconstant +catalog-member-limit+ (* 32 1024 1024))
(defconstant +catalog-document-limit+ (* 16 1024 1024))
(defconstant +catalog-version-limit+ 10000)

(defun %catalog-hex-p (value digits)
  (and (stringp value) (= (length value) digits)
       (every (lambda (c) (or (%cwl-ascii-digit-p c) (char<= #\a c #\f))) value)))

(defun %catalog-positive-digits-p (value)
  (and (plusp (length value)) (char/= #\0 (char value 0))
       (every #'%cwl-ascii-digit-p value)))

(defun %catalog-generation-p (value)
  (and (stringp value) (> (length value) 11) (char= #\. (char value 10))
       (%cwl-date-p (subseq value 0 10))
       (%catalog-positive-digits-p (subseq value 11))))

(defun %catalog-shape (object label required &optional optional)
  (%catalog-ensure
   (and (hash-table-p object)
        (every (lambda (k) (nth-value 1 (gethash k object))) required)
        (loop for k being the hash-keys of object
              always (or (member k required :test #'equal) (member k optional :test #'equal))))
   "fields" "Missing or unexpected fields in ~A." label)
  object)

(defun %catalog-count (object key limit)
  (let ((n (gethash key object)))
    (%catalog-ensure (and (integerp n) (<= 1 n limit))
                     "size" "Invalid ~A, expected an integer from 1 to ~D." key limit)
    n))

(defun %catalog-sha (object &optional (key "sha256"))
  (let ((hash (gethash key object)))
    (%catalog-ensure (%catalog-hex-p hash 64) "digest" "Invalid ~A." key)
    hash))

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
  (let ((at (and (stringp id) (< (length id) 65536) (search "-r" id :from-end t))))
    (%catalog-ensure (and at (%catalog-name-p (subseq id 0 at) "_.+-")
                          (%catalog-positive-digits-p (subseq id (+ at 2))))
                     "version" "Expected an exact packaging version ending in -rN.")
    (values (subseq id 0 at) (parse-integer id :start (+ at 2)))))

(defun %catalog-identity (row)
  (list (han.json:get-json row "repository") (han.json:get-json row "app")
        (han.json:get-json row "version_id") (han.json:get-json row "command")
        (han.json:get-json (han.json:get-json row "source") "commit")))

(defun %catalog-check-file (file path limit &optional extra-fields)
  (%catalog-shape file path (append '("path" "bytes" "sha256") extra-fields))
  (%catalog-ensure (equal (gethash "path" file) path) "location" "Expected path ~A." path)
  (%catalog-count file "bytes" limit)
  (%catalog-sha file)
  file)

(defun %catalog-source (index)
  "Return the pinned v2 source, or NIL when this Index advertises none."
  (%catalog-ensure (hash-table-p index) "index" "Expected an App Index object.")
  (multiple-value-bind (source present) (gethash "interface_source" index)
    (when present
      (%catalog-ensure (not (nth-value 1 (gethash "interface_catalog" index)))
                       "mixed" "Mixed legacy and v2 catalog pointers.")
      (%catalog-shape source "interface_source"
                      '("repository" "schema_version" "profile" "commit" "manifest")
                      '("ref" "version" "committed_at"))
      (%catalog-ensure
       (and (equal (gethash "repository" source) "https://github.com/taffish/interface-catalog")
            (eql 2 (gethash "schema_version" source))
            (%help-profile-p (gethash "profile" source))
            (%catalog-hex-p (gethash "commit" source) 40))
       "catalog-source" "Expected the official Catalog v2, help-v1 and a pinned commit.")
      ;; The descriptive ref and timestamp never participate in a download URL.
      (let ((ref (gethash "ref" source :absent))
            (version (gethash "version" source :absent))
            (stamp (gethash "committed_at" source :absent)))
        (%catalog-ensure
         (and (or (eq stamp :absent) (%hub-non-empty-string-p stamp))
              (or (member version '(:absent :null)) (%hub-non-empty-string-p version))
              (or (eq ref :absent)
                  (and (equal ref "refs/heads/main") (member version '(:absent :null)))
                  (and (%hub-string-prefix-p "refs/tags/" ref)
                       (%hub-non-empty-string-p (subseq ref 10))
                       (or (eq version :absent) (equal version (subseq ref 10))))))
         "catalog-source" "Inconsistent catalog reference metadata."))
      (%catalog-check-file (gethash "manifest" source) "catalog.json" +catalog-document-limit+)
      source)))

(defun %catalog-entry-directory (path app id revision)
  ;; Validate the literal repository-relative path before any encoding or
  ;; joining. Classifications may include any number of family directories.
  (let* ((parts (and (stringp path) (%split-string-on-char path #\/)))
         (folders (butlast (rest parts) 4)))
    (%catalog-ensure
     (and (equal (first parts) "entries") (>= (length folders) 2)
          (every #'%catalog-name-p folders))
     "location" "Invalid Catalog classification or archive path.")
    (destructuring-bind (name version rev file) (last parts 4)
      (%catalog-ensure
       (and (%catalog-name-p name) (%hub-string-prefix-p "rev-" rev)
            (%catalog-positive-digits-p (subseq rev 4)) (equal file "interface.zip")
            (or (null app) (and (equal name app) (equal version id)
                                (equal rev (format nil "rev-~D" revision)))))
       "location" "Catalog archive path does not match the selected App release and revision.")
      (%catalog-version-parts version))
    (subseq path 0 (1+ (position #\/ path :from-end t)))))

(defun %catalog-location-path (path)
  "Accept only the two repository paths used by the Catalog v2 transport."
  (unless (equal path "catalog.json")
    (%catalog-entry-directory path nil nil nil))
  path)

(defun %catalog-check-identity (key &optional record)
  (destructuring-bind (repo app id command commit) key
    (let ((prefix "https://github.com/taffish/"))
      (%catalog-ensure
       (and (%hub-string-prefix-p prefix repo) (%catalog-name-p (subseq repo (length prefix)))
            (%catalog-name-p app) (%catalog-name-p command) (%catalog-hex-p commit 40))
       "identity" "Invalid Catalog App release identity."))
    (multiple-value-bind (version release) (%catalog-version-parts id)
      (when record
        (let ((repository (han.json:get-json (gethash "source" record) "repository" :absent)))
          (%catalog-ensure
           (and (equal version (gethash "version" record version))
                (eql release (gethash "release" record release))
                (or (eq repository :absent)
                    (equal repository (subseq repo (length "https://github.com/")))))
           "index-identity" "Conflicting App Index identity fields.")))))
  key)

(defun %catalog-index-entry (record binding)
  "Normalize a selected ZIP and its two members to the catalog.json row shape."
  (%catalog-shape binding "catalog binding" '("source" "revision" "path" "bytes" "sha256" "members"))
  (let* ((source (gethash "source" record))
         (key (%catalog-check-identity
               (list (gethash "repository_url" record) (gethash "name" record)
                     (gethash "version_id" record) (han.json:get-json (gethash "command" record) "name")
                     (han.json:get-json source "commit")) record))
         (revision (gethash "revision" binding))
         (path (gethash "path" binding))
         (directory (%catalog-entry-directory path (second key) (third key) revision))
         (members (%catalog-shape (gethash "members" binding) "members" '("interface.cwl" "review.json"))))
    (labels ((file (name object limit)
             (han.json:json-object (cons "path" name)
                                   (cons "bytes" (%catalog-count object "bytes" limit))
                                   (cons "sha256" (%catalog-sha object))))
             (member-file (filename)
               (let ((object (%catalog-shape (gethash filename members) filename '("bytes" "sha256"))))
                 (file (concatenate 'string directory filename) object +catalog-member-limit+))))
      (destructuring-bind (repo app id command commit) key
        (han.json:json-object
           (cons "repository" repo) (cons "app" app) (cons "version_id" id) (cons "command" command)
           (cons "source" (han.json:json-object (cons "commit" commit)))
           (cons "description_revision" revision) (cons "archive" (file path binding +catalog-zip-limit+))
           (cons "interface" (member-file "interface.cwl")) (cons "review" (member-file "review.json")))))))

(defun %catalog-choice (index record)
  "Read one release's choice without consulting a cache or selecting an alternative."
  (%catalog-ensure (and (hash-table-p index) (hash-table-p record))
                   "index" "Expected an Index and an App version record.")
  (multiple-value-bind (binding present) (gethash "interface" record)
    (when (and (nth-value 1 (gethash "interface_catalog" index))
               (or present (nth-value 1 (gethash "interface_source" index))))
      (%catalog-fail "mixed" "Mixed legacy and v2 interface declarations."))
    (cond
      ((not present) (values :legacy nil))
      ((eq binding :null) (values :missing nil))
      ((not (hash-table-p binding)) (%catalog-fail "binding" "Invalid App interface binding."))
      ((nth-value 1 (gethash "status" binding))
       (%catalog-shape binding "interface status" '("status"))
       (let ((status (gethash "status" binding)))
         (cond ((equal status "unknown") (values :unknown nil))
               ((equal status "conflict") (values :conflict nil))
               (t (%catalog-fail "binding" "Unknown App interface status.")))))
      ((not (typep (gethash "revision" binding) '(integer 1 *)))
       (%catalog-fail "revision" "Expected a positive description revision."))
      ((equal (gethash "source" binding) "bundled")
       (values :bundled (%catalog-check-file binding "docs/interface.cwl" +catalog-member-limit+
                                             '("source" "revision"))))
      ((equal (gethash "source" binding) "catalog")
       (%catalog-ensure (%catalog-source index) "catalog-source" "No pinned Catalog source.")
       (values :catalog (%catalog-index-entry record binding)))
      (t (%catalog-fail "binding" "Unknown App interface source.")))))

(defun %catalog-entries (doc)
  "Validate the entire v2 directory, returning entries by five-part release identity."
  (%catalog-shape doc "catalog.json" '("schema_version" "profile" "entries"))
  (let ((rows (gethash "entries" doc))
        (entries (make-hash-table :test 'equal))
        (versions (make-hash-table :test 'equal)))
    (%catalog-ensure (and (eql (gethash "schema_version" doc) 2)
                          (%help-profile-p (gethash "profile" doc)) (han.json:json-array-p rows))
                     "manifest" "Expected a Catalog v2 help-v1 entries array.")
    (loop for row across rows do
      (%catalog-shape row "catalog entry" '("repository" "app" "version_id" "command" "source"
                                             "description_revision" "interface" "review" "archive"))
      (%catalog-shape (gethash "source" row) "entry.source" '("commit"))
      (let* ((key (%catalog-check-identity (%catalog-identity row)))
             (release (list (second key) (third key)))
             (revision (gethash "description_revision" row))
             (archive (gethash "archive" row)))
        ;; Multiple identities for a single App/version are ambiguous too.
        (%catalog-ensure (not (gethash release versions)) "duplicate" "Duplicate Catalog release.")
        (%catalog-ensure (typep revision '(integer 1 *)) "revision" "Invalid description revision.")
        (let ((dir (%catalog-entry-directory (han.json:get-json archive "path")
                                             (second key) (third key) revision)))
          (flet ((check (key name limit)
                   (%catalog-check-file (gethash key row) (concatenate 'string dir name) limit)))
            (check "archive" "interface.zip" +catalog-zip-limit+)
            (check "interface" "interface.cwl" +catalog-member-limit+)
            (check "review" "review.json" +catalog-member-limit+)))
        (setf (gethash release versions) t (gethash key entries) row)))
    entries))

(defun %catalog-same-entry-p (a b)
  ;; EQUALP would silently ignore case in paths, commands and upstream versions.
  (and (hash-table-p a) (hash-table-p b)
       (equal (%catalog-identity a) (%catalog-identity b))
       (eql (gethash "description_revision" a) (gethash "description_revision" b))
       (loop for key in '("archive" "interface" "review")
             for left = (gethash key a) for right = (gethash key b)
             always (and (hash-table-p left) (hash-table-p right)
                         (every (lambda (field) (equal (gethash field left) (gethash field right)))
                                '("path" "bytes" "sha256"))))))
