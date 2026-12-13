(in-package :han.test)

;; Small raw streams assembled from RFC 1951 codewords and independently
;; checked with zlib in raw mode. Hex keeps the header and final bits visible.
(defun %deflate-check (hex clear)
  (let ((compressed (han.digest:hex-to-octets hex)))
    (multiple-value-bind (bytes consumed)
        (han.deflate:inflate-octets compressed :max-output-size (length clear)
                                               :expected-output-size (length clear))
      (check-true (typep bytes '(vector (unsigned-byte 8))))
      (check-true (equalp bytes clear))
      (check-equal (length compressed) consumed))))

(defun %call-with-deflate-input (bytes function)
  (let ((path (%han-host-temp-file "han-deflate" "bin")))
    (unwind-protect
         (progn
           (with-open-file (out path :direction :output :if-exists :error
                                     :element-type '(unsigned-byte 8))
             (write-sequence bytes out))
           (with-open-file (in path :element-type '(unsigned-byte 8))
             (funcall function in)))
      (when (probe-file path) (delete-file path)))))

(deftest test-han-deflate-help-and-version ()
  (let ((help (han.deflate:help nil)))
    (check-true (search "han.deflate" help))
    (check-true (search "inflate-octets" help))
    (check-equal help (with-output-to-string (out) (han.deflate:help out))))
  (check-equal (han.host:version nil) (han.deflate:version nil)))

(deftest test-deflate-empty-and-final-byte-padding ()
  ;; The last six bits of this fixed block are padding, including when nonzero.
  (dolist (hex '("0300" "03fc" "010000ffff" "05c0b709000000c0a0ffbf16"))
    (%deflate-check hex #()))
  (check-error (han.deflate:deflate-error)
    (han.deflate:inflate-octets (han.digest:hex-to-octets ""))))

(deftest test-deflate-stored-fixed-and-cross-block-reference ()
  (%deflate-check "010300fcff414243" #(65 66 67))
  ;; A short final code must not require another full lookup word.
  (%deflate-check "9b3071d2e4295301" #(#x90 #x91 #x92 #x93 #x94 #x95))
  ;; The second block refers to the three octets in the first stored block.
  (%deflate-check "000300fcff000102032200" #(0 1 2 0 1 2))
  ;; A single literal followed by a match of length 258 and distance one.
  (%deflate-check "731c0500" (make-array 259 :initial-element 65)))

(deftest test-deflate-length-code-boundary ()
  ;; Interoperate with zlib: 284 plus all five extra bits set decodes
  ;; to the same length as 285. Both obey exactly the same output limit.
  (%deflate-check "731cf10000" (make-array 258 :initial-element 65))
  (dolist (raw '("731cf90000" "731c0500"))
    (%deflate-check raw (make-array 259 :initial-element 65))
    (check-error (han.deflate:deflate-limit-error)
      (han.deflate:inflate-octets (han.digest:hex-to-octets raw) :max-output-size 258))))

(deftest test-deflate-sparse-dynamic-trees ()
  ;; No distance codes, one distance code, and code length repeat 16
  ;; spanning the boundary between the literal and distance alphabets.
  (%deflate-check "05c0b709000000c0a0dbfcff2921" #(65 65))
  (%deflate-check "0dc0b709000000c0a0dbfcffa9440b" #(65 65 65 65))
  (%deflate-check "05c3b709000000c0a0e4ffa353b101" #(0 1 255))
  ;; Literal widths 1 through 15, then a 15-bit end code.
  (%deflate-check
   "05e0819224499224c922b1a87964f5ecbdffffdc07dabdeff7f7efbffffddffffbfffe7fff7f"
   #(0 1 2 3 4 5 6 7 8 9 10 11 12 13 14)))

(defun %deflate-distant-match (n)
  ;; Nonfinal stored block followed by a fixed length-258 distance-32768
  ;; match. A period of 251 makes off-by-one window errors visible.
  (let ((raw (make-array (+ n 10) :element-type '(unsigned-byte 8))))
    (setf (aref raw 0) 0)
    (dotimes (j 2)
      (setf (aref raw (+ 1 j)) (ldb (byte 8 (* 8 j)) n)
            (aref raw (+ 3 j)) (ldb (byte 8 (* 8 j)) (lognot n))))
    (dotimes (i n) (setf (aref raw (+ 5 i)) (mod i 251)))
    (replace raw #(#x1b #xbd #xff #x1f #x00) :start1 (+ n 5))
    raw))

(deftest test-deflate-full-window-and-wraparound ()
  (dolist (n '(32768 65535))
    (let ((raw (%deflate-distant-match n)))
      (multiple-value-bind (result consumed)
          (han.deflate:inflate-octets raw :max-output-size (+ n 258))
        (check-equal (length raw) consumed)
        (check-equal (+ n 258) (length result))
        (check-false (mismatch result raw :end1 n :start2 5 :end2 (+ 5 n)))
        (check-false (mismatch result raw :start1 n
                                          :start2 (- (+ n 5) 32768)
                                          :end2 (- (+ n 5 258) 32768))))))
  (check-error (han.deflate:deflate-error)
    (han.deflate:inflate-octets (%deflate-distant-match 32767))))

(deftest test-deflate-invalid-codes-and-blocks ()
  (dolist (hex '("07"          ; reserved block type
                 "010300fdff414243" ; LEN and NLEN disagree
                 "030200"      ; reference before any history
                 "1b0300" "1b0700" ; reserved length codes 286 and 287
                 "73043e00" "73047e00" ; reserved distance codes 30 and 31
                 "f500000000" "fd00000000")) ; HLIT would exceed 286
    (check-error (han.deflate:deflate-error)
      (han.deflate:inflate-octets (han.digest:hex-to-octets hex)))))

(deftest test-deflate-invalid-dynamic-trees ()
  (dolist (hex '("05009204" "05002400" "05000000" ; code length alphabet
                 "05c0b709000000c0a0f2ffd1" ; repeat without previous length
                 "05c0b709000000c0a0ffff07" ; repeat exceeds both tables
                 "05c0b709000000c020fdff6b00" ; no end-of-block code
                 "05c0b709000000c020fdff690100" ; oversubscribed literal tree
                 "05c0b709000000c0a0fc7f750000" ; incomplete literal tree
                 "05c1b709000000c020ffbfda0400" ; incomplete distance tree
                 "05c2b709000000c020ffbf5a1500" ; oversubscribed distance tree
                 "0dc0b709000000c0a0dbfcffa9040b")) ; match without distances
    (check-error (han.deflate:deflate-error)
      (han.deflate:inflate-octets (han.digest:hex-to-octets hex)))))

(deftest test-deflate-proper-prefixes-and-trailing-data ()
  (dolist (hex '("010300fcff414243" "9b3071d2e4295301" "000300fcff000102032200"
                 "0dc0b709000000c0a0dbfcffa9440b" "05c3b709000000c0a0e4ffa353b101"))
    (let ((raw (han.digest:hex-to-octets hex)))
      (dotimes (end (length raw))
        (check-error (han.deflate:deflate-error)
          (han.deflate:inflate-octets raw :end end))))
    (dolist (suffix '("00" "0300"))
      (check-error (han.deflate:deflate-error)
        (han.deflate:inflate-octets
         (han.digest:hex-to-octets (concatenate 'string hex suffix)))))))

(deftest test-deflate-octet-range ()
  (let ((packet (han.digest:hex-to-octets "ff9b3071d2e4295301cafe")))
    (multiple-value-bind (out consumed)
        (han.deflate:inflate-octets packet :start 1 :end 9)
      (check-equal 8 consumed)
      (check-equal "909192939495" (han.digest:octets-to-hex out)))
    (check-error (han.deflate:deflate-error)
      (han.deflate:inflate-octets packet :start 1 :end 8))
    (check-error (han.deflate:deflate-error)
      (han.deflate:inflate-octets packet :start 1 :end 10))
    (check-error (error) (han.deflate:inflate-octets packet :start -1))
    (check-error (error) (han.deflate:inflate-octets packet :end 12))
    (check-error (error) (han.deflate:inflate-octets packet :start 5 :end 4))))

(deftest test-deflate-separate-limit-and-exact-size ()
  ;; Stored data, literal output and match copying each have to enforce the cap.
  (loop for (hex n) in '(("010300fcff414243" 3) ("9b3071d2e4295301" 6)
                         ("731c0500" 259) ("0dc0b709000000c0a0dbfcffa9440b" 4))
        for raw = (han.digest:hex-to-octets hex)
        do (check-error (han.deflate:deflate-limit-error)
             (han.deflate:inflate-octets raw :max-output-size (1- n)))
           (check-error (han.deflate:deflate-limit-error)
             (han.deflate:inflate-octets raw :max-output-size n :expected-output-size (1+ n)))
           (check-error (han.deflate:deflate-error)
             (han.deflate:inflate-octets raw :expected-output-size (1- n)))
           (check-error (han.deflate:deflate-error)
             (han.deflate:inflate-octets raw :expected-output-size (1+ n)))))

(deftest test-deflate-stream-input-boundary ()
  (let ((path (%han-host-temp-file "han-deflate-out" "bin")))
    (unwind-protect
         (progn
           (%call-with-deflate-input
            (han.digest:hex-to-octets "ff9b3071d2e4295301cafe")
            (lambda (in)
              (check-equal 255 (read-byte in))
              (with-open-file (out path :direction :output :if-exists :error
                                        :element-type '(unsigned-byte 8))
                (check-equal '(6 8) (multiple-value-list
                                     (han.deflate:inflate-stream in out 8
                                                                 :max-output-size 6
                                                                 :expected-output-size 6)))
                (check-true (open-stream-p out)))
              (check-true (open-stream-p in))
              (check-equal #xca (read-byte in))
              (check-equal #xfe (read-byte in))))
           (with-open-file (in path :element-type '(unsigned-byte 8))
             (check-equal '(144 145 146 147 148 149)
                          (loop for b = (read-byte in nil nil) while b collect b))))
      (when (probe-file path) (delete-file path)))))

(deftest test-deflate-truncated-stored-stream ()
  ;; The block declares three bytes. Only one is in range, even if the
  ;; underlying stream contains a suffix that could complete the block.
  (dolist (hex '("010300fcff41" "010300fcff414243"))
    (%call-with-deflate-input
     (han.digest:hex-to-octets hex)
     (lambda (in)
       (check-error (han.deflate:deflate-error)
         (han.deflate:map-inflated-chunks (constantly nil) in 6))
       (check-true (open-stream-p in))
       (check-true (<= (file-position in) 6)))))
  ;; A short underlying file must also fail if the claimed slice is longer.
  (%call-with-deflate-input
   (han.digest:hex-to-octets "010300fcff41")
   (lambda (in)
     (check-error (han.deflate:deflate-error)
       (han.deflate:map-inflated-chunks (constantly nil) in 8)))))

(defun %deflate-compressed-run ()
  ;; zlib level 9, raw mode, 100001 copies of byte 65.
  (let ((raw (make-array 115 :element-type '(unsigned-byte 8) :initial-element 0)))
    (replace raw (han.digest:hex-to-octets "edc13101000000c2a06ceb5fca1a1e4001"))
    (replace raw #(#xb7 #x06) :start1 113)
    raw))

(deftest test-deflate-chunks-and-expansion-limit ()
  (let ((raw (%deflate-compressed-run)))
    (%call-with-deflate-input
     raw
     (lambda (in)
       (let ((seen 0))
         (flet ((consume (buffer start end)
                  (check-true (<= 0 start end (length buffer)))
                  (check-true (loop for i from start below end always (= 65 (aref buffer i))))
                  (incf seen (- end start))))
           (check-equal '(100001 115)
                        (multiple-value-list
                         (han.deflate:map-inflated-chunks #'consume in (length raw)
                                                           :max-output-size 100001)))
           (check-equal 100001 seen)
           (check-true (file-position in 0))
           (setf seen 0)
           (check-error (han.deflate:deflate-limit-error)
             (han.deflate:map-inflated-chunks #'consume in (length raw)
                                               :max-output-size 65537))
           (check-true (<= seen 65537))))))))

(deftest test-deflate-callback-error-propagates ()
  (%call-with-deflate-input
   (han.digest:hex-to-octets "731c0500")
   (lambda (in)
     (let ((problem (make-condition 'simple-error :format-control "Stop receiving data.")))
       (check-true
        (eq problem
            (handler-case
                (han.deflate:map-inflated-chunks
                 (lambda (buffer start end)
                   (declare (ignore buffer start end))
                   (error problem))
                 in 4)
              (error (e) e)))))
     (check-true (open-stream-p in)))))

(deftest test-deflate-empty-output-callback ()
  (%call-with-deflate-input
   (han.digest:hex-to-octets "0300ee")
   (lambda (in)
     (check-error (error) (han.deflate:map-inflated-chunks nil in 2))
     (check-error (type-error)
       (han.deflate:map-inflated-chunks '(lambda (&rest ignored) ignored) in 2))
     (check-equal 0 (file-position in))
     (check-equal '(0 2) (multiple-value-list
                          (han.deflate:map-inflated-chunks 'list in 2)))
     (check-equal #xee (read-byte in)))))

(deftest test-deflate-narrow-stream-elements ()
  (%call-with-deflate-input
   (han.digest:hex-to-octets "0300")
   (lambda (in)
     ;; Some implementations upgrade a requested nibble to an octet.
     (let ((path (%han-host-temp-file "han-deflate-width" "bin")))
       (unwind-protect
            (with-open-file (out path :direction :output :if-exists :error
                                      :element-type '(unsigned-byte 4))
              (when (and (subtypep (stream-element-type out) '(unsigned-byte 4))
                         (not (subtypep '(unsigned-byte 8) (stream-element-type out))))
                (check-error (error) (han.deflate:inflate-stream in out 2))
                (check-equal 0 (file-position in))))
         (when (probe-file path) (delete-file path)))))))
