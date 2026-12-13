(in-package :han.test)

;; Expected binary digests below were computed independently with Python's
;; hashlib.sha256 and zlib.crc32. No external program runs during the tests.
(defun %digest-ramp (length)
  (let ((buffer (make-array length :element-type '(unsigned-byte 8))))
    (dotimes (i length buffer)
      (setf (aref buffer i) (mod i 256)))))

(deftest test-han-digest-help-and-version ()
  (let ((help (han.digest:help nil)))
    (check-true (search "han.digest" help))
    (check-true (search "sha256" help :test #'char-equal))
    (check-true (search "crc32" help :test #'char-equal))
    (check-equal help (with-output-to-string (out) (han.digest:help out))))
  (check-equal (han.host:version nil) (han.digest:version nil)))

(deftest test-digest-standard-vectors ()
  (check-equal "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
               (han.digest:sha256-string ""))
  (check-equal "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
               (han.digest:sha256-string "abc"))
  (check-equal "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"
               (han.digest:sha256-string
                "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"))
  (check-equal #xcbf43926
               (han.digest:crc32-octets (han.digest:hex-to-octets "313233343536373839"))))

(deftest test-digest-million-a ()
  (let ((chunk (make-array 1000 :element-type '(unsigned-byte 8) :initial-element 97))
        (sha (han.digest:make-sha256-context))
        (crc (han.digest:make-crc32-context)))
    (dotimes (i 1000)
      (han.digest:sha256-update sha chunk)
      (han.digest:crc32-update crc chunk))
    (check-equal "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0"
                 (han.digest:sha256-finalize sha))
    (check-equal #xdc25bfbc (han.digest:crc32-finalize crc))))

(deftest test-digest-every-split-around-padding ()
  ;; Both the final length field and the block boundary move when the
  ;; existing partial block is completed by the next update.
  (loop for (n expected-sha expected-crc) in
          '((0   "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855" #x00000000)
            (1   "6e340b9cffb37a989ca544e6bb780a2c78901d3fb33738768511a30617afa01d" #xd202ef8d)
            (55  "463eb28e72f82e0a96c0a4cc53690c571281131f672aa229e0d45ae59b598b59" #xfd4fdad4)
            (56  "da2ae4d6b36748f2a318f23e7ab1dfdf45acdc9d049bd80e59de82a60895f562" #xebfc1395)
            (57  "2fe741af801cc238602ac0ec6a7b0c3a8a87c7fc7d7f02a3fe03d1c12eac4d8f" #x7a8ecccb)
            (63  "29af2686fd53374a36b0846694cc342177e428d1647515f078784d69cdb9e488" #xdbdea683)
            (64  "fdeab9acf3710362bd2658cdc9a29e8f9c757fcf9811603a8c447cd1d9151108" #x100ece8c)
            (65  "4bfd2c8b6f1eec7a2afeb48b934ee4b2694182027e6d0fc075074f2fabb31781" #x40c06fd8)
            (119 "da18797ed7c3a777f0847f429724a2d8cd5138e6ed2895c3fa1a6d39d18f7ec6" #x9353a1a6)
            (120 "f52b23db1fbb6ded89ef42a23ce0c8922c45f25c50b568a93bf1c075420bbb7c" #x23455e6e)
            (127 "92ca0fa6651ee2f97b884b7246a562fa71250fedefe5ebf270d31c546bfea976" #xdec481aa)
            (128 "471fb943aa23c511f6f72f8d1652d9c880cfa392ad80503120547703e56a2be5" #x24650d57)
            (129 "5099c6a56203f9687f7d33f4bfdf576d31dc91f6b695ecea38b2770c87631135" #xca91cdf7))
        for bytes = (%digest-ramp n)
        do (check-equal expected-sha (han.digest:sha256-octets bytes))
           (check-equal expected-crc (han.digest:crc32-octets bytes))
           (loop for split from 0 to n
                 do (let ((sha (han.digest:make-sha256-context))
                          (crc (han.digest:make-crc32-context)))
                      (han.digest:sha256-update sha bytes :end split)
                      (han.digest:crc32-update crc bytes :end split)
                      (han.digest:sha256-update sha bytes :start split)
                      (han.digest:crc32-update crc bytes :start split)
                      (unless (and (equal expected-sha (han.digest:sha256-finalize sha))
                                   (= expected-crc (han.digest:crc32-finalize crc)))
                        (error "Digest mismatch for ~D octets split at ~D." n split))))))

(deftest test-digest-mixed-chunk-sizes ()
  (let ((bytes (%digest-ramp 4097)))
    (dolist (seed '(1 17 91 255))
      (let ((sha (han.digest:make-sha256-context))
            (crc (han.digest:make-crc32-context)))
        (loop with pos = 0
              while (< pos (length bytes))
              do (setf seed (mod (+ (* 13 seed) 17) 256))
                 (let ((end (min (length bytes) (+ pos 1 seed))))
                   (han.digest:sha256-update sha bytes :start pos :end end)
                   (han.digest:crc32-update crc bytes :start pos :end end)
                   (setf pos end)))
        (check-equal "1e973d029df2b2c66cb42a942c5edb45966f02abaff29fe99410e44d271d0efc"
                     (han.digest:sha256-finalize sha))
        (check-equal #xd1169ca1 (han.digest:crc32-finalize crc))))))

(deftest test-digest-displaced-vector-and-fill-pointer ()
  (let* ((backing (%digest-ramp 256))
         (view (make-array 200 :element-type '(unsigned-byte 8)
                               :displaced-to backing :displaced-index-offset 9
                               :fill-pointer 184))
         (expected "4b329abfae225b87bebff782b8216db872c20e38659b43445a5bdee0bbbfcd20")
         (sha (han.digest:make-sha256-context))
         (crc (han.digest:make-crc32-context)))
    (check-equal expected (han.digest:sha256-octets backing :start 9 :end 193))
    (check-equal #xdab7684d (han.digest:crc32-octets backing :start 9 :end 193))
    (check-equal expected (han.digest:sha256-octets view))
    (check-equal #xdab7684d (han.digest:crc32-octets view))
    (check-error (error) (han.digest:sha256-update sha view :end 185))
    (check-error (error) (han.digest:crc32-update crc view :end 185))
    (han.digest:sha256-update sha view)
    (han.digest:crc32-update crc view)
    ;; Once an update returns, its caller can refill the input buffer.
    (fill backing 0)
    (check-equal expected (han.digest:sha256-finalize sha))
    (check-equal #xdab7684d (han.digest:crc32-finalize crc))))

(deftest test-digest-utf8-verbatim ()
  (loop for (scalars expected) in
          '(((#x6c49 #x1f600) "94536cd36bb00462798f699884adf627ef37eeae4b760d62ad52e449c768a5ba")
            ((#xe9) "4a99557e4033c3539de2eb65472017cad5f9557f7a0625a09f1c3f6e2ba69c4c")
            ((#x65 #x301) "bf12767b0f2a56b2190075bae8169f656e3ce8d6357d4aff184bc6c7ea48f9f6")
            ((#xfeff 65 13 10 66 0) "af6319e327cb877fa6aae4368509798c2013e8a7fb5896118d1247709a765129")
            ((65 13 10 66 0) "7f51d6fa9951f1875ef1ea7a5c1a0c6fa56225058cc505eec7eed902ffd42fb1")
            ((65 10 66 0) "8e2462bfa068bbb0e0d0b8ec42f4aadf7c4a0e46b1c1b1fc43d2acf0dba62e99"))
        for text = (map 'string #'han.host:unicode-scalar-char scalars)
        do (check-equal expected (han.digest:sha256-string text))
           (check-equal expected (han.digest:octets-to-hex
                                  (han.digest:sha256-string text :format :octets)))))

(deftest test-digest-utf8-buffer-boundary ()
  (let ((tail (map 'string #'han.host:unicode-scalar-char '(#x6c49 #x1f600 0))))
    (loop for n from 4093
          for expected in '("7b9ed391e60541dd7d14beedd02a2ec2f8c54dceaca58d7e9862d9d3d1ef444c"
                            "250157d1d1210ce3bd5dca21639605b6970183a58813ec52d86851af3f2f9a69"
                            "a6a9f7754c6d927571f5779c92f6cc4b6e98a4e7b000e85d39def7407613b094"
                            "92d89a128ffa490c12f6341a4a7cbd9d8374201cf0a7bb056483b8013debef9c")
          for text = (concatenate 'string (make-string n :initial-element #\A) tail)
          do (check-equal expected (han.digest:sha256-string text)))))

(deftest test-digest-strict-hex ()
  (let ((*print-base* 8) (*print-radix* t)
        (bytes (han.digest:hex-to-octets "007F80fFaA09")))
    (check-true (typep bytes '(vector (unsigned-byte 8))))
    (check-equal '(0 127 128 255 170 9) (coerce bytes 'list))
    (check-equal "007f80ffaa09" (han.digest:octets-to-hex bytes))
    (check-equal "" (han.digest:octets-to-hex (han.digest:hex-to-octets "")))
    (let ((ramp (%digest-ramp 256)))
      (check-true (equalp ramp (han.digest:hex-to-octets (han.digest:octets-to-hex ramp))))))
  (dolist (bad '("f" "abc" "0x00" " 1" "1 " "+1" "0g" "ff:0"))
    (check-error (error) (han.digest:hex-to-octets bad)))
  (check-error (error)
    (han.digest:hex-to-octets (map 'string #'han.host:unicode-scalar-char '(48 #x661)))))

(deftest test-digest-context-lifecycle ()
  (let ((bytes (han.digest:hex-to-octets "616263"))
        (expected "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        (sha (han.digest:make-sha256-context))
        (crc (han.digest:make-crc32-context)))
    (check-true (eq sha (han.digest:sha256-update sha bytes)))
    (check-true (eq crc (han.digest:crc32-update crc bytes)))
    (let ((raw (han.digest:sha256-finalize sha :format :octets)))
      (check-true (typep raw '(vector (unsigned-byte 8) 32)))
      (check-equal expected (han.digest:octets-to-hex raw))
      (fill raw 0))
    (let ((hex (han.digest:sha256-finalize sha :format :hex)))
      (check-equal expected hex)
      (fill hex #\0))
    (check-equal expected (han.digest:sha256-finalize sha))
    (check-equal expected (han.digest:octets-to-hex
                           (han.digest:sha256-finalize sha :format :octets)))
    (check-equal #x352441c2 (han.digest:crc32-finalize crc))
    (dolist (end '(0 1))
      (check-error (error) (han.digest:sha256-update sha bytes :end end))
      (check-error (error) (han.digest:crc32-update crc bytes :end end)))
    (check-equal #x352441c2 (han.digest:crc32-finalize crc))
    (check-equal expected (han.digest:sha256-finalize sha))))

(deftest test-digest-invalid-updates-leave-context-intact ()
  (let ((bytes (han.digest:hex-to-octets "616263"))
        (sha (han.digest:make-sha256-context))
        (crc (han.digest:make-crc32-context)))
    (han.digest:sha256-update sha bytes :end 1)
    (han.digest:crc32-update crc bytes :end 1)
    (loop for (start end) in '((-1 1) (2 1) (1 4) (1/2 2) (0 :bad))
          do (check-error (error) (han.digest:sha256-octets bytes :start start :end end))
             (check-error (error) (han.digest:crc32-octets bytes :start start :end end))
             (check-error (error) (han.digest:sha256-update sha bytes :start start :end end))
             (check-error (error) (han.digest:crc32-update crc bytes :start start :end end)))
    (han.digest:sha256-update sha bytes :start 1)
    (han.digest:crc32-update crc bytes :start 1)
    (check-equal "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
                 (han.digest:sha256-finalize sha))
    (check-equal #x352441c2 (han.digest:crc32-finalize crc))))

(deftest test-digest-invalid-inputs ()
  (check-error (error) (han.digest:sha256-octets (%digest-ramp 1) :format :unknown))
  (check-error (error) (han.digest:sha256-string 123))
  (check-error (error) (han.digest:sha256-octets "abc"))
  (check-error (error) (han.digest:crc32-octets '(0 1 2)))
  (check-error (error) (han.digest:sha256-update (han.digest:make-crc32-context)
                                                (%digest-ramp 1)))
  (check-error (error) (han.digest:crc32-update (han.digest:make-sha256-context)
                                               (%digest-ramp 1)))
  (with-input-from-string (in "abc")
    (check-error (error) (han.digest:sha256-stream in))
    (check-error (error) (han.digest:crc32-stream in))))

(deftest test-digest-empty-file ()
  (let ((path (%han-host-temp-file "han-digest-empty" "bin")))
    (unwind-protect
         (progn
           (with-open-file (out path :direction :output :if-exists :error
                                     :element-type '(unsigned-byte 8))
             (finish-output out))
           (check-equal "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
                        (han.digest:sha256-file path))
           (check-equal 0 (han.digest:crc32-file path)))
      (when (probe-file path) (delete-file path)))))

(deftest test-digest-file-and-stream ()
  (let ((path (%han-host-temp-file "han-digest" "bin"))
        (expected "59143c73fbc669c18bdeb36c7cfa13888c03a2d935b18d939c628692360c16ff"))
    (check-error (file-error) (han.digest:sha256-file path))
    (check-error (file-error) (han.digest:crc32-file path))
    (unwind-protect
         (progn
           (with-open-file (out path :direction :output :if-exists :error
                                     :element-type '(unsigned-byte 8))
             (write-sequence (%digest-ramp 131073) out))
           (check-equal expected (han.digest:sha256-file path))
           (check-equal expected (han.digest:octets-to-hex
                                  (han.digest:sha256-file (namestring path) :format :octets)))
           (check-equal #xf6961394 (han.digest:crc32-file path))
           (with-open-file (in path :element-type '(unsigned-byte 8))
             ;; Skip 511 ramps so that 257 octets starting at zero remain.
             (check-true (file-position in 130816))
             (check-equal "54acfbfedc4d8da40f76f275e1a98f10af8ef1fb9fb39e5a67a00aabcbe6597c"
                          (han.digest:octets-to-hex (han.digest:sha256-stream in :format :octets)))
             (check-true (open-stream-p in))
             (check-equal 131073 (file-position in))
             (check-equal 0 (han.digest:crc32-stream in))
             (check-true (file-position in 130816))
             (check-equal #x1b27ca87 (han.digest:crc32-stream in))
             (check-true (open-stream-p in))
             (check-equal "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
                          (han.digest:sha256-stream in))))
      (when (probe-file path) (delete-file path)))))

(deftest test-digest-narrow-stream-elements ()
  ;; A stream of four-bit elements is not a stream of octets. If the
  ;; implementation widens the stream on OPEN, its actual type prevails.
  (let ((path (%han-host-temp-file "han-digest-width" "bin")))
    (unwind-protect
         (progn
           (with-open-file (out path :direction :output :if-exists :error
                                     :element-type '(unsigned-byte 8))
             (write-byte 3 out))
           (with-open-file (in path :element-type '(unsigned-byte 4))
             (when (and (subtypep (stream-element-type in) '(unsigned-byte 4))
                        (not (subtypep '(unsigned-byte 8) (stream-element-type in))))
               (check-error (error) (han.digest:sha256-stream in))
               (check-error (error) (han.digest:crc32-stream in))
               (check-equal 0 (file-position in)))))
      (when (probe-file path) (delete-file path)))))
