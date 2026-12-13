(in-package :han.deflate)

;; Output doubles as the 32 KiB sliding window. Reuse it after each
;; callback, including when a single copy crosses the ring boundary.
(defstruct (sink (:copier nil))
  function
  (window (make-array 32768 :element-type '(unsigned-byte 8))
          :type (simple-array (unsigned-byte 8) (32768)))
  (count 0 :type (integer 0 *))
  maximum expected)

(declaim (inline reserve-output))
(defun reserve-output (sink amount)
  (declare (type sink sink) (type (integer 0 65535) amount))
  (let ((end (+ (sink-count sink) amount)))
    (when (> end (sink-maximum sink)) (%too-large (sink-maximum sink)))
    (when (and (sink-expected sink) (> end (sink-expected sink)))
      (%invalid "Output exceeds the expected length."))))

(defun flush-window (sink n)
  (funcall (sink-function sink) (sink-window sink) 0 n))

(declaim (inline emit-octet))
(defun emit-octet (sink octet)
  (declare (type sink sink) (type (unsigned-byte 8) octet))
  (let ((index (logand #x7fff (sink-count sink))))
    (setf (aref (sink-window sink) index) octet)
    (incf (sink-count sink))
    (when (= index #x7fff) (flush-window sink 32768))))

(defun copy-history (sink distance length)
  (declare (type sink sink) (type (integer 1 32768) distance)
           (type (integer 3 258) length) (optimize (speed 3) (safety 2) (debug 1)))
  (when (> distance (sink-count sink)) (%invalid "Distance exceeds available history."))
  (reserve-output sink length)
  (let ((window (sink-window sink))
        (index (logand #x7fff (sink-count sink))))
    ;; Copy forwards. A match may refer to bytes produced by this same match.
    (dotimes (i length)
      (setf (aref window index) (aref window (logand #x7fff (- index distance))))
      (when (= (incf index) 32768)
        (flush-window sink 32768)
        (setf index 0)))
    (incf (sink-count sink) length)))

(defun stored-block (s sink)
  (take-bits s (mod (source-width s) 8))
  (let* ((size (take-bits s 16)) (inverse (take-bits s 16)))
    (unless (= #xffff (logxor size inverse)) (%invalid "Invalid stored block length."))
    (reserve-output sink size)
    (dotimes (i size) (emit-octet sink (take-bits s 8)))))

(defun compressed-block (s sink literals distances)
  (declare (type source s) (type sink sink) (optimize (speed 3) (safety 2) (debug 1)))
  (loop for code = (read-symbol-code s literals) do
    (cond
      ((< code 256) (reserve-output sink 1) (emit-octet sink code))
      ((= code 256) (return))
      ((> code 285) (%invalid "Reserved literal/length code ~D." code))
      (t
       (unless distances (%invalid "Length with no distance alphabet."))
       (let* ((i (- code 257))
              (length (+ (aref #(3 4 5 6 7 8 9 10 11 13 15 17 19 23 27 31
                                 35 43 51 59 67 83 99 115 131 163 195 227 258) i)
                         (take-bits s (aref #(0 0 0 0 0 0 0 0 1 1 1 1 2 2 2 2
                                             3 3 3 3 4 4 4 4 5 5 5 5 0) i))))
              (d (read-symbol-code s distances)))
         (when (> d 29) (%invalid "Reserved distance code ~D." d))
         (copy-history sink
                       (+ (aref #(1 2 3 4 5 7 9 13 17 25 33 49 65 97 129 193
                                  257 385 513 769 1025 1537 2049 3073 4097 6145
                                  8193 12289 16385 24577) d)
                          (take-bits s (max 0 (1- (ash d -1)))))
                       length))))))

(defun decode (s consumer maximum expected)
  (check-type maximum (integer 0 *))
  (check-type expected (or null (integer 0 *)))
  (when (and expected (> expected maximum)) (%too-large maximum))
  (let ((sink (make-sink :function consumer :maximum maximum :expected expected)))
    (loop for final = (take-bits s 1) do
      (case (take-bits s 2)
        (0 (stored-block s sink))
        (1 (compressed-block s sink *fixed-literals* *fixed-distances*))
        (2 (multiple-value-bind (literals distances) (dynamic-codes s)
             (compressed-block s sink literals distances)))
        (3 (%invalid "Reserved DEFLATE block type.")))
      (when (= final 1) (return)))
    (unless (and (< (source-width s) 8) (= (source-index s) (source-end s))
                 (zerop (source-remaining s)))
      (%invalid "Trailing bytes in DEFLATE range."))
    (let ((n (sink-count sink)))
      (when (and expected (/= expected n)) (%invalid "Expected ~D bytes, decoded ~D." expected n))
      (unless (zerop (mod n 32768)) (flush-window sink (mod n 32768)))
      n)))

(defun octet-stream-p (stream)
  ;; A narrower element type cannot represent arbitrary octets.
  (let ((type (stream-element-type stream)))
    (and (subtypep type '(unsigned-byte 8))
         (subtypep '(unsigned-byte 8) type))))

(defun map-inflated-chunks (function input input-size
                            &key (max-output-size 67108864) expected-output-size)
  "Call FUNCTION with a borrowed, read-only buffer, start and exclusive end."
  (check-type function (or function symbol))
  (check-type input-size (integer 0 *))
  (unless (and (input-stream-p input) (octet-stream-p input))
    (error "Expected an octet input stream."))
  (let ((s (make-source :stream input :remaining input-size
                        :buffer (make-array (min input-size 16384) :element-type '(unsigned-byte 8)))))
    (values (decode s (coerce function 'function) max-output-size expected-output-size) input-size)))

(defun inflate-stream (input output input-size &key (max-output-size 67108864) expected-output-size)
  "Decode INPUT-SIZE bytes into OUTPUT. Return written and consumed byte counts."
  (unless (and (output-stream-p output) (octet-stream-p output))
    (error "Expected an octet output stream."))
  (map-inflated-chunks (lambda (buf start end) (write-sequence buf output :start start :end end))
                       input input-size :max-output-size max-output-size
                       :expected-output-size expected-output-size))

(defun inflate-octets (bytes &key (start 0) end (max-output-size 67108864) expected-output-size)
  "Decode one exact raw DEFLATE interval. Return fresh octets and compressed size."
  (check-type bytes (vector (unsigned-byte 8)))
  (setf end (or end (length bytes)))
  (unless (and (integerp start) (integerp end) (<= 0 start end (length bytes)))
    (error "Invalid DEFLATE input interval."))
  (let ((result (make-array 0 :element-type '(unsigned-byte 8) :adjustable t))
        (used 0))
    (flet ((collect-output (buffer first last)
             (let ((needed (+ used (- last first))))
               (when (> needed (length result))
                 (setf result (adjust-array result (min max-output-size
                                                        (max needed (* 2 (length result)))))))
               (replace result buffer :start1 used :start2 first :end2 last)
               (setf used needed))))
      (decode (make-source :buffer bytes :index start :end end)
              #'collect-output max-output-size expected-output-size))
    (values (adjust-array result used) (- end start))))
