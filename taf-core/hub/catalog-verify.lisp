(in-package :taf.core)

;;;; A single revision of one App. Only metadata derived from a validated
;;;; Catalog v2 row or an equivalent Index binding enters this verifier.

(defun %catalog-entry-project (entry)
  (destructuring-bind (repo app id command commit)
      (%catalog-check-identity (%catalog-identity entry))
    (multiple-value-bind (version release) (%catalog-version-parts id)
      (list :name app :command-name command :repository-url repo
            :version version :release release :version-id id :commit commit))))

(defun %catalog-check-octets (ref bytes limit name)
  (%catalog-ensure (and (hash-table-p ref) (<= 1 (length bytes) limit)
                        (eql (length bytes) (gethash "bytes" ref)))
                   "size" "Length mismatch for ~A." name)
  (%catalog-ensure (equal (han.digest:sha256-octets bytes) (%catalog-sha ref))
                   "digest" "SHA-256 mismatch for ~A." name)
  bytes)

(defun %catalog-review-text-p (text)
  ;; Require some content beyond Unicode White_Space and C0/C1 controls.
  (and (stringp text)
       (loop for ch across text for code = (char-code ch)
             thereis (not (or (< code #x20) (<= #x7f code #x9f) (%help-whitespace-p ch))))))

(defun %catalog-check-review (entry review)
  "Check the public v2 review against this exact App commit and CWL."
  (%catalog-shape review "review.json"
                  '("repository" "app" "version_id" "command" "source" "description_revision"
                    "interface" "verification" "limitations" "attribution"))
  (%catalog-shape (gethash "source" review) "review.source" '("commit"))
  (%catalog-shape (gethash "interface" review) "review.interface" '("sha256"))
  (%catalog-ensure
   (and (equal (%catalog-check-identity (%catalog-identity review)) (%catalog-identity entry))
        (typep (gethash "description_revision" review) '(integer 1 *))
        (eql (gethash "description_revision" review) (gethash "description_revision" entry))
        (equal (%catalog-sha (gethash "interface" review))
               (han.json:get-json (gethash "interface" entry) "sha256"))
        (every (lambda (field) (%catalog-review-text-p (gethash field review)))
               '("verification" "limitations" "attribution")))
   "review" "Incomplete or mismatched public review for this App release.")
  t)

(defun %catalog-check-review-bytes (entry raw)
  "Recheck the original review from an archive or an installed generation."
  (%catalog-check-octets (gethash "review" entry) raw +catalog-member-limit+ "review.json")
  (%catalog-check-review entry (%catalog-json raw)))

(defun %catalog-check-cwl (entry project raw)
  ;; The project checker verifies English, namespace, profile, App identity
  ;; and the full static contract. A ready partial description is legitimate.
  (%catalog-check-octets (gethash "interface" entry) raw +catalog-member-limit+ "interface.cwl")
  (%catalog-ensure (equal (%catalog-identity entry)
                          (loop for key in '(:repository-url :name :version-id :command-name :commit)
                                collect (getf project key)))
                   "identity" "The project does not match the selected App release.")
  (let ((summary (handler-case (%project-interface-summary-from-octets project raw)
                   (simple-error (e) (%catalog-fail "cwl" "Invalid interface.cwl: ~A" e)))))
    (%catalog-ensure (and (eq :ready (getf summary :interface-status))
                          (%help-profile-p (getf summary :interface-profile))
                          (eql (getf summary :interface-revision) (gethash "description_revision" entry)))
                     "cwl" "Expected a ready help-v1 document with the selected revision.")
    summary))

(defun %catalog-check-zip-layout (archive raw entry)
  ;; Han verifies the matching local and central headers, flags, ranges,
  ;; attributes and names. This format also excludes padding, extra fields
  ;; and per-file comments. Count the two ASCII names in both headers.
  (let ((members (han.zip:list-entries archive))
        (offset 0)
        (directory-size 0))
    (%catalog-ensure (and (zerop (han.zip:archive-comment-length archive))
                          (equal (mapcar #'han.zip:entry-name members) '("interface.cwl" "review.json")))
                     "members" "Expected interface.cwl then review.json, without an archive comment.")
    (loop for member in members for key in '("interface" "review")
          for name = (han.zip:entry-name member)
          for size = (han.zip:entry-size member)
          do (%catalog-ensure
              (and (= 8 (han.zip:entry-method member))
                   (= 8 (ldb (byte 4 28) (han.zip:entry-external-attributes member)))
                   (plusp size) (eql size (han.json:get-json (gethash key entry) "bytes")))
              "members" "Expected a regular DEFLATE member with the declared size for ~A." name)
             ;; Han lists central directory order. Verify local order too.
             (%catalog-ensure
              (and (<= (+ offset 30 (length name)) (length raw))
                   (zerop (aref raw (+ offset 6))) (zerop (aref raw (+ offset 7)))
                   (loop for ch across name for pos from (+ offset 30)
                         always (= (char-code ch) (aref raw pos))))
              "members" "Unexpected local member order or flags for ~A." name)
             (incf offset (+ 30 (length name) (han.zip:entry-compressed-size member)))
             (incf directory-size (+ 46 (length name))))
    (%catalog-ensure (= (length raw) (+ offset directory-size 22))
                     "members" "Unexpected additional ZIP data.")))

(defun %catalog-read-archive (entry zip-path)
  (%catalog-safe-file zip-path)
  (let ((raw (%catalog-read-bytes zip-path +catalog-zip-limit+)))
    (%catalog-check-octets (gethash "archive" entry) raw +catalog-zip-limit+ "interface.zip")
    (handler-case
        (han.zip:with-open-archive (archive zip-path :max-archive-size +catalog-zip-limit+
                                   :max-entries 2 :max-entry-size +catalog-member-limit+
                                   :max-total-size (* 2 +catalog-member-limit+))
          (%catalog-check-zip-layout archive raw entry)
          ;; Han bounds the actual inflated streams and checks their CRCs.
          (values (han.zip:read-entry archive "interface.cwl")
                  (han.zip:read-entry archive "review.json")))
      (han.zip:zip-error (e) (%catalog-fail "zip" "Invalid interface.zip: ~A" e)))))

(defun %catalog-verify (entry zip-path)
  "Return the original CWL, original review and checked summary for one binding."
  (multiple-value-bind (bytes review) (%catalog-read-archive entry zip-path)
    (%catalog-check-review-bytes entry review)
    (values bytes review (%catalog-check-cwl entry (%catalog-entry-project entry) bytes))))
