(in-package :han.test)

(defun %catalog-test-hex (n &optional (c #\a))
  (make-string n :initial-element c))

(defun %catalog-test-ref (raw)
  (han.json:json-object (cons "bytes" (length raw)) (cons "sha256" (han.digest:sha256-octets raw))))

(defun %catalog-test-public-review ()
  (taf.core::%catalog-parse
   "{\"repository\":\"https://github.com/taffish/demo-repo\", \"app\":\"demo\",
     \"version_id\":\"1+3-r2-r10\", \"command\":\"taf-demo\",
     \"source\":{\"commit\":\"df1cddbd3a79b2ca80512f98673f5c69ec2f5b75\"}, \"description_revision\":2,
     \"interface\":{\"sha256\":\"2d8442946819f0d3be30c9b1cbddd2e27c4ccaee98c32a699ffdc64c198d06ed\"},
     \"verification\":\"Checked locally.\", \"limitations\":\"Only one version.\",
     \"attribution\":\"Test author.\"}"))

(deftest test-taf-catalog-v2-review-binds-identity-and-original-bytes ()
  (let ((entry (%manifest-row)) (review (%catalog-test-public-review)))
    (check-true (taf.core::%catalog-check-review entry review))
    (dolist (field '("verification" "limitations" "attribution"))
      (dolist (bad (list nil :null #() "" " " (string #\Tab)
                         (string (han.host:unicode-scalar-char 0))
                         (string (han.host:unicode-scalar-char #x2007))
                         (string (han.host:unicode-scalar-char #x3000))))
        (setf (gethash field review) bad)
        (check-error (taf.core::%catalog-error) (taf.core::%catalog-check-review entry review)))
      (setf (gethash field review) "Valid"))
    (dolist (change (list (list review "repository" "https://github.com/taffish/other")
                          (list review "app" "Demo") (list review "version_id" "1+3-r2-r9")
                          (list review "command" "other") (list review "description_revision" 1)
                          (list review "description_revision" 2.0)
                          (list (gethash "source" review) "commit" (%catalog-test-hex 40))
                          (list (gethash "interface" review) "sha256" (%catalog-test-hex 64))))
      (destructuring-bind (object key value) change
        (let ((original (gethash key object)))
          (setf (gethash key object) value)
          (check-error (taf.core::%catalog-error) (taf.core::%catalog-check-review entry review))
          (setf (gethash key object) original))))
    (let ((raw (map '(vector (unsigned-byte 8)) #'char-code (han.json:encode-json review))))
      (setf (gethash "review" entry) (%catalog-test-ref raw))
      (check-true (taf.core::%catalog-check-review-bytes entry raw))
      ;; A whitespace edit must fail before interpretation, even if the JSON is equivalent.
      (setf (aref raw (position 32 raw)) 9)
      (check-error (taf.core::%catalog-error) (taf.core::%catalog-check-review-bytes entry raw)))
    (dolist (raw (list (han.digest:hex-to-octets "ff")
                       (han.digest:hex-to-octets "7b2261223a312c2261223a327d")))
      (setf (gethash "review" entry) (%catalog-test-ref raw))
      (check-equal "json-or-utf8"
                   (handler-case (taf.core::%catalog-check-review-bytes entry raw)
                     (taf.core::%catalog-error (e)
                       (when (member (taf.core::%catalog-reason e) '("json" "utf8") :test #'equal)
                         "json-or-utf8")))))))

(deftest test-taf-catalog-v2-project-and-cwl ()
  (let* ((entry (%manifest-row))
         (project (taf.core::%catalog-entry-project entry))
         (path (asdf:system-relative-pathname :taffish.dev "test/taf-project/interface-v1.cwl"))
         (raw (taf.core::%read-interface-octets path)))
    (check-equal "1+3-r2" (getf project :version))
    (check-equal 10 (getf project :release))
    (check-equal "df1cddbd3a79b2ca80512f98673f5c69ec2f5b75" (getf project :commit))
    (setf (gethash "interface" entry) (%catalog-test-ref raw)
          (gethash "description_revision" entry) 1)
    ;; A valid ready description for the wrong project is still unusable.
    (check-error (taf.core::%catalog-error) (taf.core::%catalog-check-cwl entry project raw))
    (setf (gethash "repository" entry) "https://github.com/taffish/contract-demo"
          (gethash "app" entry) "contract-demo" (gethash "version_id" entry) "0.1.0-r1"
          (gethash "command" entry) "taf-contract-demo"
          project (taf.core::%catalog-entry-project entry))
    (let ((summary (taf.core::%catalog-check-cwl entry project raw)))
      (check-equal :ready (getf summary :interface-status))
      (check-equal "help-v1" (getf summary :interface-profile))
      (check-equal "complete" (getf summary :interface-entry-coverage))
      (check-equal (han.digest:sha256-octets raw) (getf summary :interface-sha256)))
    (check-error (taf.core::%catalog-error)
      (taf.core::%catalog-check-cwl entry (list* :commit (%catalog-test-hex 40) project) raw))
    (setf (gethash "description_revision" entry) 2)
    (check-error (taf.core::%catalog-error) (taf.core::%catalog-check-cwl entry project raw))
    (setf (gethash "description_revision" entry) 1)
    (dolist (text '("help-v1" "\"en\"" "\"ready\""))
      (let* ((bytes (copy-seq raw)) (start (search (map 'vector #'char-code text) bytes)))
        (setf (aref bytes (1+ start)) (char-code #\x)
              (gethash "interface" entry) (%catalog-test-ref bytes))
        (check-error (taf.core::%catalog-error) (taf.core::%catalog-check-cwl entry project bytes))))))

(defun %catalog-test-tiny-zip ()
  ;; Python zipfile, DEFLATE, regular 0600 files, noncanonical timestamp.
  ;; The tiny payloads exercise transport independently of CWL and review validation.
  ;; Local headers 0 and 47, directory records 93 and 152, end record 209.
  (han.digest:hex-to-octets
   (concatenate 'string
    "504b03041400000008002575965d43bfa6a304000000020000000d000000696e746572666163652e63776cabae0500"
    "504b03041400000008002575965d06b0a1dd05000000030000000b0000007265766965772e6a736f6eabaee50200"
    "504b010214031400000008002575965d43bfa6a304000000020000000d0000000000000000000000808100000000696e746572666163652e63776c"
    "504b010214031400000008002575965d06b0a1dd05000000030000000b000000000000000000000080812f0000007265766965772e6a736f6e"
    "504b05060000000002000200740000005d0000000000")))

(deftest test-taf-catalog-v2-zip-layout-and-integrity ()
  (with-taf-hub-temp-dir (root)
    (let ((file (han.path:join-path root "item.zip"))
          (entry (%manifest-row))
          (cwl (han.digest:hex-to-octets "7b7d"))
          (review (han.digest:hex-to-octets "7b7d0a")))
      (setf (gethash "interface" entry) (%catalog-test-ref cwl)
            (gethash "review" entry) (%catalog-test-ref review))
      (flet ((stage (raw)
               (with-open-file (out file :direction :output :if-exists :supersede
                                     :element-type '(unsigned-byte 8))
                 (write-sequence raw out))
               (setf (gethash "archive" entry) (%catalog-test-ref raw))))
        (stage (%catalog-test-tiny-zip))
        (multiple-value-bind (a b) (taf.core::%catalog-read-archive entry file)
          (check-true (equalp a cwl))
          (check-true (equalp b review)))
        (check-error (taf.core::%catalog-error) (taf.core::%catalog-verify entry file))
        (setf (gethash "sha256" (gethash "archive" entry)) (%catalog-test-hex 64))
        (check-error (taf.core::%catalog-error) (taf.core::%catalog-read-archive entry file))
        ;; Recompute the outer digest for each structural or integrity failure.
        (dolist (changes '(((6 1) (101 1))     ; encryption
                           ((6 2) (101 2))     ; unsupported compression flags
                           ((134 161))         ; symlink
                           ((43 255))          ; corrupt compressed data
                           ((30 65))           ; disagreeing headers
                           ((30 65) (139 65))  ; wrong member name
                           ((25 3) (120 3))))  ; declared member > 32 MiB
          (let ((zip (%catalog-test-tiny-zip)))
            (loop for (position value) in changes do (setf (aref zip position) value))
            (stage zip)
            (check-error (taf.core::%catalog-error) (taf.core::%catalog-read-archive entry file))))
        (let ((zip (%catalog-test-tiny-zip)))
          ;; Swap the physical members without changing central directory order.
          (replace zip (%catalog-test-tiny-zip) :start1 0 :start2 47 :end2 93)
          (replace zip (%catalog-test-tiny-zip) :start1 46 :end2 47)
          (setf (aref zip 135) 46 (aref zip 194) 0)
          (stage zip)
          (check-error (taf.core::%catalog-error) (taf.core::%catalog-read-archive entry file)))
        (let ((zip (%catalog-test-tiny-zip)))
          (setf (aref zip 229) 1)
          (stage (concatenate '(vector (unsigned-byte 8)) zip #(88)))
          (check-error (taf.core::%catalog-error) (taf.core::%catalog-read-archive entry file)))))))
