(in-package :taf.core)

;;;; The caller owns the installation write lock. Only current.json publishes
;;;; a generation. Old generations stay readable for readers of an old pointer.

(defconstant +installed-interface-limit+ +interface-document-limit+)

(defun %check-installed-interface-size (size)
  (%catalog-ensure (<= 1 size +installed-interface-limit+)
                   "size" "Expected 1 to ~D bytes for an installed interface."
                   +installed-interface-limit+))

(defun %installed-interface-json (bytes label)
  ;; The strict JSON reader is shared with the CWL validator. A receipt
  ;; failure here must identify the installed file, not the author's CWL.
  (handler-case (%catalog-json bytes)
    (%catalog-error ()
      (%catalog-fail "damaged" "Invalid JSON in ~A." label))))

(defun %installed-interface-pointer (path)
  (when (%catalog-safe-file path t)
    (let* ((raw (%catalog-read-bytes path +catalog-manifest-limit+))
           (pointer (%installed-interface-json raw "interfaces/current.json")))
      (%catalog-shape pointer "interfaces/current.json"
                      '("schema" "generation" "provenance_sha256"))
      (%catalog-ensure (and (equal "taffish.installed-interface/v1" (gethash "schema" pointer))
                            (%catalog-hex-p (gethash "generation" pointer) 64)
                            (%catalog-hex-p (gethash "provenance_sha256" pointer) 64))
                       "pointer" "Unrecognized pointer in interfaces/current.json.")
      (values pointer (han.digest:sha256-octets raw)))))

(defun %installed-interface-generation (dir id)
  (han.path:join-path dir "generations/" (concatenate 'string id "/")))

(defun %installed-interface-v2-p (info)
  (equal (han.json:get-json info "schema") "taffish.interface-provenance/v2"))

(defun %installed-interface-review-p (info)
  (and (%installed-interface-v2-p info) (equal "catalog" (gethash "source" info))))

(defun %installed-interface-check-scope (info scope)
  (when (%installed-interface-v2-p info)
    (%catalog-ensure (equal (gethash "scope" info) (string-downcase scope))
                     "identity" "Interface provenance belongs to a different scope.")))

(defun %installed-interface-review (dir info)
  ;; An unsafe path or failed probe is not a missing, repairable member.
  (let* ((path (han.path:join-path dir "review.json"))
         (entry (han.json:get-json (gethash "catalog" info) "entry"))
         (cwl (han.json:get-json entry "interface")))
    (when (and (%catalog-safe-file path t) (hash-table-p cwl)
               (equal (gethash "sha256" cwl) (gethash "interface_sha256" info))
               (eql (gethash "bytes" cwl) (gethash "interface_bytes" info)))
      (handler-case
          (let ((raw (%catalog-read-bytes path +catalog-member-limit+)))
            (%catalog-check-review-bytes entry raw)
            raw)
        (%catalog-error (e)
          (when (equal (%catalog-reason e) "io") (error e))
          nil)))))

(defun %installed-interface-pair (dir digest)
  ;; An unsafe path is never a missing or repairable member. Check both paths
  ;; even when one is missing, before opening anything in the generation.
  (let* ((record (han.path:join-path dir "provenance.json"))
         (cwl (han.path:join-path dir "interface.cwl"))
         (record-p (%catalog-safe-file record t))
         (cwl-p (%catalog-safe-file cwl t))
         (raw (and record-p (%catalog-read-bytes record +catalog-manifest-limit+))))
    (unless (and raw (equal digest (han.digest:sha256-octets raw)))
      (return-from %installed-interface-pair (values nil nil :damaged)))
    (let* ((info (%installed-interface-json raw "provenance.json"))
           (bytes (and cwl-p (%catalog-read-bytes cwl +installed-interface-limit+))))
      (%catalog-ensure (hash-table-p info) "receipt" "Invalid interface provenance.")
      (let* ((required (%installed-interface-review-p info))
             (review (and required (%installed-interface-review dir info))))
        (if (and (or (not required) review) bytes (plusp (length bytes))
                 (eql (length bytes) (gethash "interface_bytes" info))
                 (equal (han.digest:sha256-octets bytes) (gethash "interface_sha256" info)))
            (values bytes info nil raw review)
            (values nil info :damaged))))))

(defun %installed-interface-unsupported-p (info)
  (let ((profile (and (hash-table-p info) (gethash "profile" info))))
    (and (stringp profile) (not (%help-profile-p profile))
         (equal (gethash "schema" info) "taffish.interface-provenance/v1")
         (equal (gethash "static_check" info) "ready")
         (%catalog-hex-p (gethash "interface_sha256" info) 64)
         (typep (gethash "interface_bytes" info) `(integer 1 ,+installed-interface-limit+)))))

(defun %installed-interface-blocked-digest (dir)
  (let ((path (han.path:join-path dir "blocked.json")))
    (when (%catalog-safe-file path t)
      (let* ((marker (%installed-interface-json
                      (%catalog-read-bytes path +catalog-manifest-limit+) "interfaces/blocked.json"))
             (digest (and (hash-table-p marker) (gethash "provenance_sha256" marker)))
             (text (and digest (gethash "unsupported_provenance" marker))))
        (%catalog-ensure (%catalog-hex-p digest 64)
                         "damaged" "Check interfaces/blocked.json and the installation backup.")
        ;; Only the exact, previously pinned receipt can carry a revision
        ;; across a rebuild. Otherwise retain the digest-only recovery rule.
        (if (and (stringp text) (equal digest (han.digest:sha256-string text)))
            (let ((record (handler-case (%catalog-parse text) (%catalog-error () nil))))
              (if (%installed-interface-unsupported-p record)
                  (values digest record text)
                  digest))
            digest)))))

(defun %installed-interface-orphans-p (dir)
  ;; Ignore only the private, non-published staging directories. Never infer
  ;; which generation was current from a directory name, timestamp or record.
  (let ((generations (han.path:join-path dir "generations/")))
    (when (%catalog-path-present-p generations "directory" t)
      (let ((out (%hub-path-probe-output
                  "test -r \"$1\" && test -x \"$1\" || exit 1
                   for p in \"$1\"/*; do
                     [ -e \"$p\" ] || [ -L \"$p\" ] || continue
                     case \"${p##*/}\" in taf-update-????????) continue;; esac
                     printf found; break
                   done"
                  "taf-interface-generations" (list (%catalog-native-name generations)) 5)))
        (%catalog-ensure (member out '("" "found") :test #'equal)
                         "inspection-failed" "Incomplete generation probe.")
        (equal out "found")))))

(defun %hub-interface-read (root &key with-provenance-digest)
  "Return the original bytes and provenance, NIL if absent, or :DAMAGED as
the third value for missing or mismatched members. The fourth value, when
present, pins the only provenance that can restore a lost record.
With WITH-PROVENANCE-DIGEST the fifth value identifies the verified provenance of a healthy pair.
An unsupported record preserved without a document returns :UNSUPPORTED.
The sixth value is the exact unsupported provenance text for a rebuild, never a document.
The seventh is the verified original review of a healthy v2 Catalog generation."
  (let* ((dir (han.path:join-path root "interfaces/"))
         (pointer (%installed-interface-pointer (han.path:join-path dir "current.json"))))
    (if pointer
        (let ((digest (gethash "provenance_sha256" pointer)))
          (multiple-value-bind (bytes info damaged raw review)
              (%installed-interface-pair
               (%installed-interface-generation dir (gethash "generation" pointer)) digest)
            (cond ((and raw (%installed-interface-unsupported-p info))
                   (values bytes info nil nil digest (%catalog-decode raw)))
                  (review (values bytes info nil nil (and with-provenance-digest digest) nil review))
                  ((and with-provenance-digest info (not damaged))
                   (values bytes info nil nil digest))
                  (t (values bytes info damaged (unless info digest))))))
        (multiple-value-bind (digest record text) (%installed-interface-blocked-digest dir)
          (cond (record (values nil record :unsupported nil nil text))
                (digest (values nil nil :damaged digest))
                ((%installed-interface-orphans-p dir)
                 (%catalog-fail "damaged" "Missing interfaces/current.json for existing generations.")))))))

(defun %installed-interface-new-json (file object)
  (han.host:with-open-utf8-file (out file :direction :output
                                          :if-exists :error :if-does-not-exist :create)
    (han.json:write-json object out :indent 2)))

(defun %installed-interface-recovery-pin (old)
  ;; NIL means provably absent. An unreadable file or a wrong node type is
  ;; unknown and must survive an App rebuild as a non-restorable guard.
  (handler-case
      (let ((pointer (%installed-interface-pointer (han.path:join-path old "current.json"))))
        (or (and pointer (gethash "provenance_sha256" pointer))
            (%installed-interface-blocked-digest old)
            (and (%installed-interface-orphans-p old) :null)))
    (%catalog-error () :null)
    (file-error () :null)
    (stream-error () :null)))

(defun %installed-interface-preserve-block (previous-root root scope &optional unsupported-provenance)
  ;; Only current.json publishes a generation. Preserve the old revision
  ;; protection even if the new App itself can be repaired successfully.
  (let ((old (han.path:join-path previous-root "interfaces/"))
        (dir (han.path:join-path root "interfaces/")))
    (unless (%catalog-safe-file (han.path:join-path dir "current.json") t)
      (let ((pin (%installed-interface-recovery-pin old)))
        (when pin
          (%catalog-ensure-directory dir)
          (%catalog-access scope "755" dir)
          (%call-with-catalog-temp-directory
           dir (lambda (stage)
                 (let ((guard (han.path:join-path stage "blocked.json"))
                       (marker (han.json:json-object (cons "provenance_sha256" pin))))
                   (when (and unsupported-provenance
                              (equal pin (han.digest:sha256-string unsupported-provenance)))
                     (setf (gethash "unsupported_provenance" marker) unsupported-provenance))
                   (%installed-interface-new-json guard marker)
                   ;; Escaping the original receipt as a JSON string can grow
                   ;; it. Fall back to the pin instead of publishing an
                   ;; oversized, unreadable marker.
                   (when (with-open-file (in guard :element-type '(unsigned-byte 8))
                           (> (file-length in) +catalog-manifest-limit+))
                     (setf guard (han.path:join-path stage "pin.json"))
                     (remhash "unsupported_provenance" marker)
                     (%installed-interface-new-json guard marker))
                   (%catalog-access scope "644" guard)
                   (%catalog-replace guard (han.path:join-path dir "blocked.json"))))))))))

(defun %installed-interface-write-member (file bytes)
  (with-open-file (stream file :direction :output :element-type '(unsigned-byte 8)
                               :if-exists :error :if-does-not-exist :create)
    (write-sequence bytes stream)))

(defun %installed-interface-stage (stage scope id bytes info review)
  (let* ((pair (%catalog-ensure-directory (han.path:join-path stage "files/")))
         (cwl (han.path:join-path pair "interface.cwl"))
         (review-file (and review (han.path:join-path pair "review.json")))
         (record (han.path:join-path pair "provenance.json"))
         (pointer (han.path:join-path stage "current.json")))
    (%installed-interface-write-member cwl bytes)
    (when review-file (%installed-interface-write-member review-file review))
    (%installed-interface-new-json record info)
    (let ((digest (han.digest:sha256-file record)))
      (multiple-value-bind (saved record-info damage raw saved-review)
          (%installed-interface-pair pair digest)
        (declare (ignore record-info raw))
        (%catalog-ensure (and (not damage) (equalp saved bytes) (equalp saved-review review))
                         "digest" "Installed interface failed read-back."))
      (%installed-interface-new-json
       pointer (han.json:json-object
                (cons "schema" "taffish.installed-interface/v1")
                (cons "generation" id)
                (cons "provenance_sha256" digest)))
      (apply #'%catalog-access scope "644" cwl record pointer (when review-file (list review-file)))
      (%catalog-access scope "755" pair)
      (values pair pointer digest))))

(defun %hub-interface-write (root scope bytes provenance &key review publish)
  "Stage and verify all files. PUBLISH, when supplied, guards only the final switch."
  (%catalog-check-directory root)
  (%catalog-ensure (member scope '(:user :system)) "interface" "Invalid installation scope.")
  (%installed-interface-check-scope provenance scope)
  (%catalog-ensure (if (%installed-interface-review-p provenance)
                       (and review (<= 1 (length review) +catalog-member-limit+))
                       (null review))
                   "review" "Missing, oversized or unexpected review.json.")
  (%check-installed-interface-size (length bytes))
  (let* ((dir (han.path:join-path root "interfaces/"))
         (generations (han.path:join-path dir "generations/"))
         (current (han.path:join-path dir "current.json"))
         (blocked (han.path:join-path dir "blocked.json"))
         (prior (nth-value 1 (%installed-interface-pointer current)))
         (pin (unless prior (%installed-interface-blocked-digest dir))))
    (dolist (path (list dir generations))
      (unless (%catalog-path-present-p path "directory" t)
        (%catalog-ensure-directory path)
        (%catalog-access scope "755" path)))
    (%call-with-catalog-temp-directory
     generations
     (lambda (stage)
       (let* ((id (han.digest:sha256-string (%catalog-native-name stage)))
              (final (%installed-interface-generation dir id)))
         (multiple-value-bind (pair pointer digest)
             (%installed-interface-stage stage scope id bytes provenance review)
           (%catalog-ensure (not (%catalog-path-present-p final "directory" t))
                            "generation" "Interface generation already exists.")
           ;; Pin exactly this validated provenance before the first externally
           ;; visible rename. A lost pointer can never authorize a lower revision.
           (let ((guard (han.path:join-path stage "blocked.json")))
             (%installed-interface-new-json guard (han.json:json-object (cons "provenance_sha256" digest)))
             (%catalog-access scope "644" guard)
             (flet ((switch ()
                      (%catalog-ensure
                       (and (equal prior (nth-value 1 (%installed-interface-pointer current)))
                            (or prior (equal pin (%installed-interface-blocked-digest dir))))
                       "superseded" "Installed interface pointer or recovery pin changed.")
                      (%catalog-replace guard blocked)
                      (%rename-to-exact-path pair final t)
                      (%catalog-check-directory final)
                      (%catalog-replace pointer current)))
               (if publish (funcall publish #'switch) (switch))))))))))
