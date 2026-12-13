(in-package :han.test)

;; These fixtures were written and read back with Python zipfile. All names
;; take five octets, so malformed variants can change one field at a time.
(defun %zip-test-single ()
  ;; Local header 0, data 35, central header 38, end record 89.
  (han.digest:hex-to-octets
   (concatenate 'string
    "504b030414000000000000002100c2412435030000000300000005000000612e747874616263"
    "504b0102140314000000000000002100c24124350300000003000000050000000000000000000000a48100000000612e747874"
    "504b0506000000000100010033000000260000000000")))

(defun %zip-test-mixed ()
  ;; Local headers 0, 38, 79 and 120. Directory 155..358, end record 359.
  (han.digest:hex-to-octets
   (concatenate 'string
    "504b030414000000000000002100c2412435030000000300000005000000612e747874616263"
    "504b030414000000080000002100bfaee44f060000000301000005000000412e74787473741cf10000"
    "504b030414000008080000002100a27ca7ca060000000400000005000000e6b1892e6363f8cfcb0500"
    "504b03041400000000000000210000000000000000000000000005000000656d707479"
    "504b0102140314000000000000002100c24124350300000003000000050000000000000000000000a48100000000612e747874"
    "504b0102140314000000080000002100bfaee44f0600000003010000050000000000000000000000a48126000000412e747874"
    "504b0102140314000008080000002100a27ca7ca0600000004000000050000000000000000000000a4814f000000e6b1892e63"
    "504b0102140314000000000000002100000000000000000000000000050000000000000000000000a48178000000656d707479"
    "504b05060000000004000400cc0000009b0000000000")))

(defun %zip-test-run ()
  ;; One tiny compressed member spanning several output windows.
  (han.digest:hex-to-octets
   (concatenate 'string
    "504b03041400000008000000210063536bcb73000000a186010005000000722e62696e"
    "edc13101000000c2a06ceb5fca1a1e4001" (make-string 192 :initial-element #\0) "b706"
    "504b010214031400000008000000210063536bcb73000000a1860100050000000000000000000000a48100000000722e62696e"
    "504b0506000000000100010033000000960000000000")))

(defmacro %with-zip-fixture ((path octets) &body body)
  (let ((out (gensym "OUT")))
    `(let ((,path (%han-host-temp-file "han-zip" "zip")))
       (unwind-protect
            (progn
              (with-open-file (,out ,path :direction :output :if-exists :error
                                           :element-type '(unsigned-byte 8))
                (write-sequence ,octets ,out))
              ,@body)
         (when (probe-file ,path) (delete-file ,path))))))

(defun %zip-test-patch (data &rest changes)
  (loop for (offset value) on changes by #'cddr
        do (if (integerp value)
               (setf (aref data offset) value)
               (replace data value :start1 offset)))
  data)

(defun %zip-test-opening-error (octets type)
  (%with-zip-fixture (path octets)
    (handler-case (han.zip:with-open-archive (archive path)
                    (han.zip:list-entries archive))
      (han.zip:zip-error (condition)
        (unless (typep condition type)
          (error "Expected ~S, received ~S (~A)." type (type-of condition) condition)))
      (:no-error (&rest values)
        (declare (ignore values))
        (error "Invalid archive accepted, expected ~S." type)))))

(deftest test-han-zip-help-and-version ()
  (let ((help (han.zip:help nil)))
    (check-true (search "han.zip" help))
    (check-true (search "read-entry" help))
    (check-equal help (with-output-to-string (out) (han.zip:help out))))
  (check-equal (han.host:version nil) (han.zip:version nil)))

(deftest test-zip-empty-archive ()
  (%with-zip-fixture (path (han.digest:hex-to-octets "504b0506000000000000000000000000000000000000"))
    (han.zip:with-open-archive (archive path :max-archive-size 22 :max-directory-size 0
                                             :max-entries 0 :max-entry-size 0 :max-total-size 0)
      (check-equal nil (han.zip:list-entries archive))
      (check-equal nil (han.zip:find-entry archive "absent"))
      (check-equal '(0 0) (multiple-value-list (han.zip:verify-archive archive)))))
  (%zip-test-opening-error (han.digest:hex-to-octets "") 'han.zip:zip-format-error))

(deftest test-zip-metadata-and-exact-lookup ()
  (%with-zip-fixture (path (%zip-test-mixed))
    (han.zip:with-open-archive (archive (namestring path))
      (let* ((unicode (map 'string #'han.host:unicode-scalar-char '(#x6c49 46 99)))
             (entries (han.zip:list-entries archive)))
        (check-equal (list "a.txt" "A.txt" unicode "empty")
                     (mapcar #'han.zip:entry-name entries))
        (check-equal '(0 8 8 0) (mapcar #'han.zip:entry-method entries))
        (check-equal '(3 259 4 0) (mapcar #'han.zip:entry-size entries))
        (check-equal '(3 6 6 0) (mapcar #'han.zip:entry-compressed-size entries))
        (check-equal '(#x352441c2 #x4fe4aebf #xcaa77ca2 0) (mapcar #'han.zip:entry-crc32 entries))
        (check-equal unicode (han.zip:entry-name (han.zip:find-entry archive unicode)))
        (check-false (han.zip:find-entry archive "A.TXT"))
        (check-error (han.zip:zip-error) (han.zip:read-entry archive "missing"))
        (check-error (han.zip:zip-error)
          (han.zip:map-entry-chunks (constantly nil) archive "missing"))
        (check-error (error) (han.zip:find-entry archive #p"a.txt"))
        (check-error (error) (han.zip:read-entry archive #p"a.txt"))))))

(deftest test-zip-read-in-arbitrary-order ()
  (%with-zip-fixture (path (%zip-test-mixed))
    (han.zip:with-open-archive (archive path :max-total-size 266)
      (let ((unicode (map 'string #'han.host:unicode-scalar-char '(#x6c49 46 99))))
        (dotimes (i 3)
          (check-true (equalp #(0 255 13 10) (han.zip:read-entry archive unicode)))
          (check-true (equalp #(97 98 99) (han.zip:read-entry archive "a.txt")))
          (check-true (typep (han.zip:read-entry archive "empty")
                             '(vector (unsigned-byte 8) 0)))
          (let ((run (han.zip:read-entry archive "A.txt")))
            (check-true (typep run '(vector (unsigned-byte 8) 259)))
            (check-true (every (lambda (b) (= b 65)) run))
            (fill run 0)))
        (check-equal '(4 266) (multiple-value-list (han.zip:verify-archive archive)))))))

(deftest test-zip-directory-isolation ()
  (%with-zip-fixture (path (%zip-test-single))
    (han.zip:with-open-archive (archive path)
      (let ((entries (han.zip:list-entries archive)))
        (setf (char (han.zip:entry-name (first entries)) 0) #\Z)
        (setf (first entries) nil))
      (check-false (han.zip:find-entry archive "Z.txt"))
      (check-equal "a.txt" (han.zip:entry-name (han.zip:find-entry archive "a.txt")))
      (check-equal '("a.txt") (mapcar #'han.zip:entry-name (han.zip:list-entries archive))))))

(deftest test-zip-close-and-unwind ()
  (%with-zip-fixture (path (%zip-test-single))
    (let ((handle (han.zip:open-archive path)))
      (check-equal t (han.zip:close-archive handle))
      (check-equal t (han.zip:close-archive handle))
      (check-error (han.zip:zip-error) (han.zip:list-entries handle))
      (check-error (han.zip:zip-error) (han.zip:find-entry handle "a.txt"))
      (check-error (han.zip:zip-error) (han.zip:read-entry handle "a.txt"))
      (check-error (han.zip:zip-error) (han.zip:verify-archive handle))
      (check-equal '(1 3) (multiple-value-list
                           (han.zip:with-open-archive (archive path)
                             (han.zip:verify-archive archive))))
      (check-equal :escaped
                   (catch 'leave
                     (han.zip:with-open-archive (archive path)
                       (setf handle archive)
                       (throw 'leave :escaped))))
      (check-error (han.zip:zip-error) (han.zip:list-entries handle)))))

(deftest test-zip-streaming-a-large-entry ()
  (%with-zip-fixture (path (%zip-test-run))
    (han.zip:with-open-archive (archive path)
      (let ((seen 0))
        (flet ((consume (buffer start end)
                 (check-true (<= 0 start end (length buffer)))
                 (check-true (loop for j from start below end always (= (aref buffer j) 65)))
                 (incf seen (- end start))))
          (check-equal 100001 (han.zip:map-entry-chunks #'consume archive "r.bin"))
          (check-equal 100001 seen)))
      (check-equal '(1 100001) (multiple-value-list (han.zip:verify-archive archive))))))

(deftest test-zip-callback-unwind-and-reuse ()
  (%with-zip-fixture (path (%zip-test-mixed))
    (han.zip:with-open-archive (archive path)
      (dolist (name '("a.txt" "A.txt"))
        (let ((problem (make-condition 'simple-error :format-control "Consumer aborted.")))
          (check-true
           (eq problem
               (handler-case
                   (han.zip:map-entry-chunks
                    (lambda (buffer start end)
                      (declare (ignore buffer start end))
                      (error problem))
                    archive name)
                 (error (c) c))))))
      (check-equal '(4 266) (multiple-value-list (han.zip:verify-archive archive))))))

(deftest test-zip-exact-and-exceeded-limits ()
  (%with-zip-fixture (path (%zip-test-mixed))
    (han.zip:with-open-archive (archive path :max-archive-size 381 :max-directory-size 204
                                             :max-entries 4 :max-entry-size 259 :max-total-size 266)
      (check-equal '(4 266) (multiple-value-list (han.zip:verify-archive archive))))
    (loop for (keyword limit) in '((:max-archive-size 380) (:max-directory-size 203)
                                  (:max-entries 3) (:max-entry-size 258) (:max-total-size 265))
          do (check-error (han.zip:zip-limit-error)
               (han.zip:with-open-archive (archive path keyword limit)
                 (han.zip:list-entries archive))))))

(deftest test-zip-limit-details ()
  (%with-zip-fixture (path (%zip-test-mixed))
    ;; max-total-size reports the running total at the first failure, even
    ;; when the directory declares additional nonempty members.
    (loop for (kind limit actual) in '((:max-archive-size 12 381)
                                       (:max-directory-size 203 204)
                                       (:max-entries 3 4)
                                       (:max-entry-size 258 259)
                                       (:max-total-size 261 262)
                                       (:max-total-size 265 266))
          do (let ((failure
                     (handler-case
                         (han.zip:with-open-archive (archive path kind limit)
                           (han.zip:list-entries archive))
                       (simple-error (e) e))))
               (check-true (typep failure 'han.zip:zip-error))
               (check-true (typep failure 'han.zip:zip-limit-error))
               (check-equal kind (han.zip:zip-limit-kind failure))
               (check-equal actual (han.zip:zip-limit-value failure))
               (check-equal limit (han.zip:zip-limit-maximum failure))))))

(deftest test-zip-missing-and-closed-conditions ()
  (%with-zip-fixture (path (%zip-test-single))
    (han.zip:with-open-archive (archive path)
      (check-false (han.zip:find-entry archive "absent"))
      (check-error (han.zip:zip-entry-not-found) (han.zip:read-entry archive "absent"))
      (check-error (han.zip:zip-entry-not-found)
        (han.zip:map-entry-chunks (constantly nil) archive "absent"))
      (check-equal t (han.zip:close-archive archive))
      (check-equal :closed
                   (handler-case (han.zip:read-entry archive "absent")
                     (han.zip:zip-state-error (e) (han.zip:zip-state-error-reason e))))
      (check-error (han.zip:zip-state-error) (han.zip:archive-comment-length archive))
      (check-error (han.zip:zip-state-error) (han.zip:find-entry archive "a.txt"))
      (check-error (han.zip:zip-state-error) (han.zip:verify-archive archive)))))

(deftest test-zip-busy-condition-and-unwind ()
  (%with-zip-fixture (path (%zip-test-mixed))
    (han.zip:with-open-archive (archive path)
      (dolist (name '("a.txt" "A.txt"))
        (dolist (operation (list (lambda () (han.zip:close-archive archive))
                                 (lambda () (han.zip:read-entry archive name))
                                 (lambda () (han.zip:verify-archive archive))))
          (check-equal :busy
                       (handler-case
                           (han.zip:map-entry-chunks
                            (lambda (buffer start end)
                              (declare (ignore buffer start end))
                              (funcall operation))
                            archive name)
                         (han.zip:zip-state-error (e) (han.zip:zip-state-error-reason e))))
          (check-equal '(4 266) (multiple-value-list (han.zip:verify-archive archive))))))))

(deftest test-zip-on-demand-and-integrity-errors ()
  ;; The second entry is corrupt. Indexing and reading other entries still
  ;; work. Both reading that entry and a full verification must signal.
  (dolist (change '((73 7)               ; invalid DEFLATE block
                    (73 #(3 0 0 0 0 0))  ; early end with trailing data
                    (60 2 230 2)         ; declared 258 bytes, actually 259
                    (60 4 230 4)         ; declared 260 bytes, actually 259
                    (52 0 222 0)))       ; matching but incorrect CRC fields
    (%with-zip-fixture (path (apply #'%zip-test-patch (%zip-test-mixed) change))
      (han.zip:with-open-archive (archive path)
        (check-true (equalp #(97 98 99) (han.zip:read-entry archive "a.txt")))
        (check-error (han.zip:zip-integrity-error) (han.zip:read-entry archive "A.txt"))
        (check-error (han.zip:zip-integrity-error)
          (han.zip:map-entry-chunks (constantly nil) archive "A.txt"))
        (check-error (han.zip:zip-integrity-error) (han.zip:verify-archive archive))
        (check-equal 0 (length (han.zip:read-entry archive "empty")))))))

(deftest test-zip-store-checks-crc-and-lengths ()
  (%with-zip-fixture (path (%zip-test-patch (%zip-test-single) 35 0))
    (han.zip:with-open-archive (archive path)
      (check-error (han.zip:zip-integrity-error) (han.zip:read-entry archive "a.txt"))
      (check-error (han.zip:zip-integrity-error) (han.zip:verify-archive archive))))
  (%zip-test-opening-error (%zip-test-patch (%zip-test-single) 22 2 62 2)
                           'han.zip:zip-format-error))

(deftest test-zip-local-header-disagreement ()
  ;; Signature, flags, method, CRC, lengths, name length, extra length, name.
  (dolist (change '((0 0) (7 8) (8 8) (14 0) (18 4) (22 4) (26 4) (28 1) (30 90)))
    (%zip-test-opening-error (apply #'%zip-test-patch (%zip-test-single) change)
                             'han.zip:zip-format-error)))

(deftest test-zip-invalid-directory-and-end-record ()
  (dolist (change '((38 0)             ; central signature
                    (66 255) (68 255) (70 255) ; lengths exceed directory
                    (80 255)           ; local offset beyond file
                    (89 0)             ; end signature
                    (97 2 99 2)        ; too few central records
                    (101 50) (101 52)  ; inconsistent directory size
                    (105 39)           ; directory overlaps end record
                    (109 1)))          ; promised comment is absent
    (%zip-test-opening-error (apply #'%zip-test-patch (%zip-test-single) change)
                             'han.zip:zip-format-error))
  (%zip-test-opening-error (subseq (%zip-test-single) 0 110) 'han.zip:zip-format-error))

(deftest test-zip-overlap-and-duplicate-name ()
  ;; Grow the first stored member by one byte into the next local header.
  (%zip-test-opening-error (%zip-test-patch (%zip-test-mixed) 18 4 22 4 175 4 179 4)
                           'han.zip:zip-format-error)
  ;; Change A.txt in both headers to a.txt.
  (%zip-test-opening-error (%zip-test-patch (%zip-test-mixed) 68 97 252 97)
                           'han.zip:zip-format-error)
  ;; A member cannot occupy the first byte of the central directory.
  (%zip-test-opening-error (%zip-test-patch (%zip-test-single) 18 4 22 4 58 4 62 4)
                           'han.zip:zip-format-error))

(deftest test-zip-invalid-member-paths ()
  (dolist (name '("/file" "../ab" "a/../" "a/./b" "a//bc" "a\\bcd" "C:/ab" "aa/.."))
    (let ((wire (map '(vector (unsigned-byte 8)) #'han.host:char-unicode-scalar name)))
      (%zip-test-opening-error (%zip-test-patch (%zip-test-single) 30 wire 84 wire)
                               'han.zip:zip-error)))
  (%zip-test-opening-error (%zip-test-patch (%zip-test-single) 32 0 86 0)
                           'han.zip:zip-format-error))

(deftest test-zip-strict-name-encoding ()
  (dolist (wire '(#(#xc0 #xaf 46 46 46)       ; overlong slash
                  #(#xed #xa0 #x80 46 46)    ; surrogate
                  #(#xf4 #x90 #x80 #x80 46)  ; beyond Unicode
                  #(97 98 99 100 #xc2)       ; truncated
                  #(#xe6 65 #x89 46 46)))    ; invalid continuation
    (%zip-test-opening-error (%zip-test-patch (%zip-test-single) 7 8 47 8 30 wire 84 wire)
                             'han.zip:zip-format-error))
  ;; Even valid non-ASCII UTF-8 requires bit 11 in this profile.
  (%zip-test-opening-error (%zip-test-patch (%zip-test-mixed) 86 0 266 0)
                           'han.zip:zip-error))

(deftest test-zip-rejects-nonregular-entries ()
  ;; High 16 bits of the external attributes are a Unix mode.
  (dolist (mode-high '(#xa1 #x41 #x11 #x21 #x61 #xc1))
    (%zip-test-opening-error (%zip-test-patch (%zip-test-single) 79 mode-high)
                             'han.zip:zip-error))
  (%zip-test-opening-error (%zip-test-patch (%zip-test-single) 34 47 88 47)
                           'han.zip:zip-error)
  (%zip-test-opening-error (%zip-test-patch (%zip-test-single) 76 #x10)
                           'han.zip:zip-error))

(deftest test-zip-rejects-unsupported-features ()
  (dolist (change '((6 1 46 1)       ; encryption
                    (6 8 46 8)       ; data descriptor
                    (8 9 48 9)       ; Deflate64
                    (93 1)           ; multiple disks
                    (72 1)           ; member starts on another disk
                    (101 #(255 255 255 255)) ; ZIP64 directory marker
                    (80 #(255 255 255 255)))) ; ZIP64 local offset marker
    (%zip-test-opening-error (apply #'%zip-test-patch (%zip-test-single) change)
                             'han.zip:unsupported-zip-feature)))

(deftest test-zip-utf8-and-nested-member-names ()
  (dolist (pair '(((#x1f600 120) "f09f988078")
                  ((97 47 98 46 99) "612f622e63")
                  ((#xe9 46 97 98) "c3a92e6162")))
    (let* ((name (map 'string #'han.host:unicode-scalar-char (first pair)))
           (wire (han.digest:hex-to-octets (second pair)))
           (data (%zip-test-patch (%zip-test-single) 7 8 47 8 30 wire 84 wire)))
      (%with-zip-fixture (path data)
        (han.zip:with-open-archive (archive path)
          (check-equal name (han.zip:entry-name (first (han.zip:list-entries archive))))
          (check-true (equalp #(97 98 99) (han.zip:read-entry archive name))))))))

(deftest test-zip-end-record-comments ()
  ;; The real end record is at the start of the longest legal search
  ;; interval. A signature inside the comment has the wrong comment length.
  (let ((comment (make-array 65535 :element-type '(unsigned-byte 8) :initial-element 65)))
    (replace comment #(80 75 5 6))
    (%with-zip-fixture
        (path (concatenate '(vector (unsigned-byte 8))
                           (%zip-test-patch (%zip-test-single) 109 255 110 255) comment))
      (han.zip:with-open-archive (archive path)
        (check-equal 65535 (han.zip:archive-comment-length archive))
        (check-equal '(1 3) (multiple-value-list (han.zip:verify-archive archive))))))
  ;; Two signatures whose comment lengths both agree with EOF are ambiguous.
  (%zip-test-opening-error
   (concatenate '(vector (unsigned-byte 8))
                (%zip-test-patch (%zip-test-single) 109 22)
                (han.digest:hex-to-octets "504b0506000000000000000000000000000000000000"))
   'han.zip:zip-format-error))

(defun %zip-test-extra-field (local field)
  ;; The only record has a five-byte name. Inserting a local extra shifts
  ;; the whole directory, while a central extra grows the directory itself.
  (let* ((size (length field)) (at (if local 35 89))
         (bytes (if local
                    (%zip-test-patch (%zip-test-single) 28 size 105 (+ 38 size))
                    (%zip-test-patch (%zip-test-single) 68 size 101 (+ 51 size)))))
    (concatenate '(vector (unsigned-byte 8)) (subseq bytes 0 at) field (subseq bytes at))))

(deftest test-zip-extra-field-framing ()
  (dolist (local '(t nil))
    (%with-zip-fixture (path (%zip-test-extra-field local #(#x55 #x54 1 0 0)))
      (han.zip:with-open-archive (archive path)
        (check-equal '(1 3) (multiple-value-list (han.zip:verify-archive archive)))))
    (dolist (field '(#(1 0 0 0) #(#x75 #x70 0 0)))
      (%zip-test-opening-error (%zip-test-extra-field local field)
                               'han.zip:unsupported-zip-feature))
    (dolist (field '(#(1 0 0) #(#x55 #x54 2 0 0)))
      (%zip-test-opening-error (%zip-test-extra-field local field)
                               'han.zip:zip-format-error))))

(deftest test-zip-callback-ownership ()
  (%with-zip-fixture (path (%zip-test-mixed))
    (han.zip:with-open-archive (archive path)
      (let ((problem (make-condition 'han.deflate:deflate-error
                                     :format-control "Error from the caller.")))
        (flet ((consume (bytes start end)
                 (declare (ignore bytes start end))
                 (check-error (han.zip:zip-error) (han.zip:close-archive archive))
                 (check-error (han.zip:zip-error) (han.zip:read-entry archive "a.txt"))
                 (error problem)))
          ;; A callback's own DEFLATE condition must not be translated into
          ;; a claim that this ZIP member failed its integrity check.
          (check-true
           (eq problem (handler-case (han.zip:map-entry-chunks #'consume archive "A.txt")
                         (han.deflate:deflate-error (c) c))))))
      (check-equal '(4 266) (multiple-value-list (han.zip:verify-archive archive))))))

(deftest test-zip-policy-metadata ()
  (let ((bytes (concatenate '(vector (unsigned-byte 8))
                            (%zip-test-patch (%zip-test-single) 109 3) #(255 0 255)))
        (entry nil) (handle nil))
    (%with-zip-fixture (path bytes)
      (han.zip:with-open-archive (a path)
        (setf handle a entry (han.zip:find-entry a "a.txt"))
        (check-equal 3 (han.zip:archive-comment-length a))
        (check-equal #x81a40000 (han.zip:entry-external-attributes entry)))
      (check-error (han.zip:zip-error) (han.zip:archive-comment-length handle))
      (check-equal 8 (ldb (byte 4 28) (han.zip:entry-external-attributes entry)))))
  (%with-zip-fixture (path (%zip-test-patch (%zip-test-single) 78 0 79 0))
    (han.zip:with-open-archive (a path)
      (check-equal 0 (han.zip:archive-comment-length a))
      (check-equal 0 (han.zip:entry-external-attributes (han.zip:find-entry a "a.txt"))))))

(deftest test-zip-conflicting-type-metadata ()
  ;; Changing the creator byte must not hide an explicit special-file mode.
  (dolist (creator '(0 3 10 19 99))
    (dolist (change '((79 #xa1) (79 #x41) (79 #x21) (79 #x11)
                      (76 #x40) (77 #x04)))
      (%zip-test-opening-error
       (apply #'%zip-test-patch (%zip-test-single) 43 creator change)
       'han.zip:unsupported-zip-feature)))
  ;; A DOS creator, no explicit file type and basic permissions are common.
  (dolist (upper '(0 1 #x81))
    (%with-zip-fixture (path (%zip-test-patch (%zip-test-single) 43 0 79 upper))
      (han.zip:with-open-archive (a path)
        (check-equal '(1 3) (multiple-value-list (han.zip:verify-archive a)))))))

(deftest test-zip-consistent-version-and-timestamps ()
  (dolist (change '((4 0 44 0) (10 1) (12 22) (50 1) (52 22)))
    (%zip-test-opening-error (apply #'%zip-test-patch (%zip-test-single) change)
                             'han.zip:zip-format-error))
  ;; The second central record starts at 206. DEFLATE needs version 2.0.
  (%zip-test-opening-error (%zip-test-patch (%zip-test-mixed) 42 10 212 10)
                           'han.zip:zip-format-error)
  (%with-zip-fixture (path (%zip-test-patch (%zip-test-single) 4 10 44 10))
    (han.zip:with-open-archive (a path)
      (check-equal '(1 3) (multiple-value-list (han.zip:verify-archive a))))))

(deftest test-zip-empty-entry-callback ()
  (%with-zip-fixture (path (%zip-test-mixed))
    (han.zip:with-open-archive (a path)
      (check-error (error) (han.zip:map-entry-chunks nil a "empty"))
      (check-error (type-error)
        (han.zip:map-entry-chunks '(lambda (&rest ignored) ignored) a "empty"))
      (check-equal 0 (han.zip:map-entry-chunks (lambda (&rest args)
                                                (declare (ignore args))
                                                (error "Unexpected empty callback."))
                                              a "empty"))
      (check-equal 3 (han.zip:map-entry-chunks 'list a "a.txt")))))

(deftest test-zip-provisional-chunks-on-late-failure ()
  ;; Corrupt the CRC in both headers. All chunks can already have arrived
  ;; by the time the checksum failure prevents a successful return.
  (let* ((data (%zip-test-run)) (directory (- (length data) 22 46 5)))
    (%with-zip-fixture (path (%zip-test-patch data 14 0 (+ directory 16) 0))
      (han.zip:with-open-archive (a path)
        (let ((seen 0))
          (check-error (han.zip:zip-integrity-error)
            (han.zip:map-entry-chunks (lambda (buffer start end)
                                        (declare (ignore buffer))
                                        (incf seen (- end start)))
                                      a "r.bin"))
          (check-equal 100001 seen))
        (check-error (han.zip:zip-integrity-error) (han.zip:verify-archive a))))))
