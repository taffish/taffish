(in-package :han.digest)

;; FIPS 180-4, sections 4.2.2, 5.3.3 and 6.2. Keep full precision until
;; reducing each word modulo 2^32. No assumption about MOST-POSITIVE-FIXNUM.
(defparameter *round-constants*
  (make-array 64 :element-type '(unsigned-byte 32)
    :initial-contents
    '(#x428a2f98 #x71374491 #xb5c0fbcf #xe9b5dba5 #x3956c25b #x59f111f1 #x923f82a4 #xab1c5ed5
      #xd807aa98 #x12835b01 #x243185be #x550c7dc3 #x72be5d74 #x80deb1fe #x9bdc06a7 #xc19bf174
      #xe49b69c1 #xefbe4786 #x0fc19dc6 #x240ca1cc #x2de92c6f #x4a7484aa #x5cb0a9dc #x76f988da
      #x983e5152 #xa831c66d #xb00327c8 #xbf597fc7 #xc6e00bf3 #xd5a79147 #x06ca6351 #x14292967
      #x27b70a85 #x2e1b2138 #x4d2c6dfc #x53380d13 #x650a7354 #x766a0abb #x81c2c92e #x92722c85
      #xa2bfe8a1 #xa81a664b #xc24b8b70 #xc76c51a3 #xd192e819 #xd6990624 #xf40e3585 #x106aa070
      #x19a4c116 #x1e376c08 #x2748774c #x34b0bcb5 #x391c0cb3 #x4ed8aa4a #x5b9cca4f #x682e6ff3
      #x748f82ee #x78a5636f #x84c87814 #x8cc70208 #x90befffa #xa4506ceb #xbef9a3f7 #xc67178f2)))

(defstruct (sha256-context (:constructor make-sha256-context ()) (:copier nil))
  (state (make-array 8 :element-type '(unsigned-byte 32)
                      :initial-contents '(#x6a09e667 #xbb67ae85 #x3c6ef372 #xa54ff53a
                                          #x510e527f #x9b05688c #x1f83d9ab #x5be0cd19))
         :type (simple-array (unsigned-byte 32) (8)))
  (words (make-array 64 :element-type '(unsigned-byte 32))
         :type (simple-array (unsigned-byte 32) (64)))
  (buffer (make-array 64 :element-type '(unsigned-byte 8))
          :type (simple-array (unsigned-byte 8) (64)))
  (count 0 :type (unsigned-byte 61))
  result)

(defmacro %rotr (word bits)
  ;; Mask before shifting so rotations never need a wider intermediate.
  (let ((x (gensym)))
    `(let ((,x (the (unsigned-byte 32) ,word)))
       (the (unsigned-byte 32)
            (logior (ash ,x ,(- bits))
                    (ash (logand ,x ,(1- (ash 1 bits))) ,(- 32 bits)))))))

(defmacro %word-sum (&rest terms)
  ;; Every use adds at most seven 32-bit terms, counting nested sums.
  `(logand #xffffffff (the (unsigned-byte 35) (+ ,@terms))))

(defmacro %xor32 (&rest terms)
  `(the (unsigned-byte 32) (logxor ,@terms)))

(defun %compress (context bytes start)
  (declare (type sha256-context context) (type (simple-array (unsigned-byte 8) (*)) bytes)
           (type (integer 0 #.array-dimension-limit) start)
           (optimize (speed 3) (debug 1) (space 0) (safety 2)))
  (let ((w (sha256-context-words context)) (state (sha256-context-state context))
        (k *round-constants*))
    (declare (type (simple-array (unsigned-byte 32) (64)) k))
    (loop for i below 16 for j from start by 4 do
      (setf (aref w i)
            (logior (ash (aref bytes j) 24) (ash (aref bytes (+ j 1)) 16)
                    (ash (aref bytes (+ j 2)) 8) (aref bytes (+ j 3)))))
    (loop for i from 16 below 64
          for x = (aref w (- i 15)) for y = (aref w (- i 2)) do
      (setf (aref w i)
            (%word-sum (aref w (- i 16)) (aref w (- i 7))
                       (%xor32 (%rotr x 7) (%rotr x 18) (ash x -3))
                       (%xor32 (%rotr y 17) (%rotr y 19) (ash y -10)))))
    (let ((a (aref state 0)) (b (aref state 1)) (c (aref state 2)) (d (aref state 3))
          (e (aref state 4)) (f (aref state 5)) (g (aref state 6)) (h (aref state 7)))
      (declare (type (unsigned-byte 32) a b c d e f g h))
      (dotimes (i 64)
        (let ((t1 (+ h (%xor32 (%rotr e 6) (%rotr e 11) (%rotr e 25))
                     (%xor32 g (logand e (%xor32 f g))) (aref k i) (aref w i)))
              (t2 (+ (%xor32 (%rotr a 2) (%rotr a 13) (%rotr a 22))
                     (the (unsigned-byte 32) (logior (logand a b) (logand c (%xor32 a b)))))))
          (declare (type (unsigned-byte 35) t1) (type (unsigned-byte 33) t2))
          (setf h g g f f e e (%word-sum d t1)
                d c c b b a a (%word-sum t1 t2))))
      (flet ((add (index value)
               (setf (aref state index) (%word-sum (aref state index) value))))
        (declare (inline add))
        (add 0 a) (add 1 b) (add 2 c) (add 3 d)
        (add 4 e) (add 5 f) (add 6 g) (add 7 h)))))

(defun sha256-update (context bytes &key (start 0) end)
  (check-type context sha256-context)
  (when (sha256-context-result context) (error "SHA-256 context has been finalized."))
  (let* ((limit (%end bytes start end))
         (total (+ (sha256-context-count context) (- limit start)))
         (used (mod (sha256-context-count context) 64))
         (buffer (sha256-context-buffer context)))
    (unless (< total (ash 1 61)) (error "SHA-256 message length exceeds the 64-bit bit count."))
    (when (plusp used)
      (let ((take (min (- 64 used) (- limit start))))
        (replace buffer bytes :start1 used :start2 start :end2 (+ start take))
        (incf start take)
        (when (= (+ used take) 64) (%compress context buffer 0))))
    (loop while (<= (+ start 64) limit) do
      (if (typep bytes '(simple-array (unsigned-byte 8) (*)))
          (%compress context bytes start)
          (progn
            (replace buffer bytes :start2 start :end2 (+ start 64))
            (%compress context buffer 0)))
      (incf start 64))
    (when (< start limit) (replace buffer bytes :start2 start :end2 limit))
    (setf (sha256-context-count context) total))
  context)

(defun %seal (context)
  (let* ((n (sha256-context-count context)) (i (mod n 64))
         (buffer (sha256-context-buffer context))
         (out (make-array 32 :element-type '(unsigned-byte 8))))
    (setf (aref buffer i) #x80)
    (fill buffer 0 :start (1+ i))
    (when (>= i 56)
      (%compress context buffer 0)
      (fill buffer 0))
    (dotimes (j 8)
      (setf (aref buffer (- 63 j)) (ldb (byte 8 (* 8 j)) (ash n 3))))
    (%compress context buffer 0)
    (dotimes (j 32 out)
      (setf (aref out j) (ldb (byte 8 (* 8 (- 3 (mod j 4))))
                               (aref (sha256-context-state context) (ash j -2)))))))

(defun sha256-finalize (context &key (format :hex))
  (check-type context sha256-context)
  (check-type format (member :hex :octets))
  (let ((result (or (sha256-context-result context)
                    (setf (sha256-context-result context) (%seal context)))))
    (ecase format (:hex (octets-to-hex result)) (:octets (copy-seq result)))))

(defun sha256-octets (bytes &key (start 0) end (format :hex))
  (sha256-finalize (sha256-update (make-sha256-context) bytes :start start :end end)
                   :format format))

(defun sha256-stream (stream &key (format :hex))
  (check-type format (member :hex :octets))
  (sha256-finalize (%consume stream (make-sha256-context) #'sha256-update) :format format))

(defun sha256-file (path &key (format :hex))
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (sha256-stream in :format format)))

(defun sha256-string (string &key (format :hex))
  "Hash the exact UTF-8 encoding of STRING, without a signature or normalization."
  (check-type string string)
  (let ((ctx (make-sha256-context)) (n 0)
        (buf (make-array 4096 :element-type '(unsigned-byte 8))))
    (flet ((emit (b)
             (setf (aref buf n) b)
             (when (= (incf n) (length buf))
               (sha256-update ctx buf)
               (setf n 0))))
      (loop for ch across string
            for u = (or (han.host:char-unicode-scalar ch)
                        (error "Character cannot be encoded as a Unicode scalar.")) do
        (let ((continuations (cond ((< u #x80) 0) ((< u #x800) 1)
                                   ((< u #x10000) 2) (t 3))))
          (emit (logior (aref #(0 #xc0 #xe0 #xf0) continuations)
                        (ash u (* -6 continuations))))
          (loop for j downfrom (1- continuations) to 0 do
            (emit (logior #x80 (ldb (byte 6 (* 6 j)) u)))))))
    (sha256-update ctx buf :end n)
    (sha256-finalize ctx :format format)))
