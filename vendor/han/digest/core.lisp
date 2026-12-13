(in-package :han.digest)

(deftype octets () '(vector (unsigned-byte 8)))

(defun %end (bytes start end)
  (check-type bytes octets)
  (let ((limit (or end (length bytes))))
    (unless (and (integerp start) (integerp limit) (<= 0 start limit (length bytes)))
      (error "Invalid octet interval [~S, ~S) for length ~D." start end (length bytes)))
    limit))

(defun octets-to-hex (bytes)
  "Return two lowercase ASCII hex digits per octet, in input order."
  (check-type bytes octets)
  (let ((out (make-string (* 2 (length bytes))))
        (digits "0123456789abcdef"))
    (loop for b across bytes for j from 0 by 2 do
      (setf (char out j) (char digits (ash b -4))
            (char out (1+ j)) (char digits (logand b 15))))
    out))

(defun hex-to-octets (text)
  "Decode pairs of ASCII hex digits. Whitespace and prefixes are invalid."
  (check-type text string)
  (when (oddp (length text)) (error "Missing hexadecimal digit."))
  (flet ((digit (i)
           (let ((ch (char text i)))
             (or (position ch "0123456789abcdef")
                 (position ch "0123456789ABCDEF")
                 (error "Invalid hexadecimal digit at position ~D." i)))))
    (let ((out (make-array (ash (length text) -1) :element-type '(unsigned-byte 8))))
      (loop for i below (length out) for j from 0 by 2 do
        (setf (aref out i) (+ (ash (digit j) 4) (digit (1+ j)))))
      out)))

(defun %consume (stream context update)
  (unless (and (input-stream-p stream)
               (let ((type (stream-element-type stream)))
                 (and (subtypep type '(unsigned-byte 8))
                      (subtypep '(unsigned-byte 8) type))))
    (error "Expected an octet input stream."))
  (let ((buffer (make-array 65536 :element-type '(unsigned-byte 8))))
    (loop for n = (read-sequence buffer stream) while (plusp n) do
      (funcall update context buffer :end n)))
  context)

;; CRC-32/ISO-HDLC, reflected polynomial, initial and final XOR all ones.
(defparameter *crc32-table*
  ;; Four slices of the same polynomial advance one, two, three and
  ;; four bytes respectively. The recurrence uses only 32-bit values.
  (let ((table (make-array 1024 :element-type '(unsigned-byte 32))))
    (dotimes (i 256)
      (let ((r i))
        (dotimes (bit 8)
          (setf r (logxor (ash r -1) (if (oddp r) #xedb88320 0))))
        (setf (aref table i) r)))
    (loop for i from 256 below 1024 for r = (aref table (- i 256)) do
      (setf (aref table i) (logxor (ash r -8) (aref table (logand r #xff)))))
    table))

(defun %crc32-range (bytes start end r)
  (declare (type (simple-array (unsigned-byte 8) (*)) bytes) (type (unsigned-byte 32) r)
           (type (integer 0 #.array-dimension-limit) start end)
           (optimize (speed 3) (debug 1) (safety 2)))
  (let ((table *crc32-table*))
    (declare (type (simple-array (unsigned-byte 32) (1024)) table))
    (loop while (<= (+ start 4) end) do
      (setf r (logxor
               (aref table (+ 768 (logxor (ldb (byte 8 0) r) (aref bytes start))))
               (aref table (+ 512 (logxor (ldb (byte 8 8) r) (aref bytes (+ start 1)))))
               (aref table (+ 256 (logxor (ldb (byte 8 16) r) (aref bytes (+ start 2)))))
               (aref table (logxor (ash r -24) (aref bytes (+ start 3))))))
      (incf start 4))
    (loop for i from start below end do
      (setf r (logxor (ash r -8) (aref table (logand #xff (logxor r (aref bytes i)))))))
    r))

(defstruct (crc32-context (:constructor make-crc32-context ()) (:copier nil))
  (state #xffffffff :type (unsigned-byte 32))
  sealed)

(defun crc32-update (context bytes &key (start 0) end)
  (check-type context crc32-context)
  (when (crc32-context-sealed context) (error "CRC-32 context has been finalized."))
  (let ((limit (%end bytes start end)))
    (setf (crc32-context-state context)
          (if (typep bytes '(simple-array (unsigned-byte 8) (*)))
              (%crc32-range bytes start limit (crc32-context-state context))
              (loop with r = (crc32-context-state context)
                    for i from start below limit
                    do (setf r (logxor (ash r -8)
                                      (aref *crc32-table* (logand #xff (logxor r (aref bytes i))))))
                    finally (return r)))))
  context)

(defun crc32-finalize (context)
  (check-type context crc32-context)
  (setf (crc32-context-sealed context) t)
  (logxor #xffffffff (crc32-context-state context)))

(defun crc32-octets (bytes &key (start 0) end)
  (crc32-finalize (crc32-update (make-crc32-context) bytes :start start :end end)))

(defun crc32-stream (stream)
  (crc32-finalize (%consume stream (make-crc32-context) #'crc32-update)))

(defun crc32-file (path)
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (crc32-stream in)))
