(in-package :han.deflate)

;; RFC 1951 section 3.1.1. PENDING holds only the low WIDTH bits. Physical
;; reads stop at the caller's boundary, even for a short final Huffman code.
(defstruct (source (:copier nil))
  stream
  (remaining 0 :type (integer 0 *))
  (buffer (error "Missing input.") :type (vector (unsigned-byte 8)))
  (index 0 :type (integer 0 *))
  (end 0 :type (integer 0 *))
  (pending 0 :type (unsigned-byte 24))
  (width 0 :type (integer 0 24)))

(defun refill-source (s)
  (when (plusp (source-remaining s))
    (let* ((buf (source-buffer s))
           (n (read-sequence buf (source-stream s)
                             :end (min (length buf) (source-remaining s)))))
      (when (zerop n) (%invalid "Truncated DEFLATE input."))
      (decf (source-remaining s) n)
      (setf (source-index s) 0 (source-end s) n))))

(defun gather (s needed)
  (declare (type source s) (type (integer 0 16) needed) (optimize (speed 3) (safety 2)))
  (loop while (< (source-width s) needed) do
    (when (= (source-index s) (source-end s))
      (unless (refill-source s) (return)))
    (setf (source-pending s)
          (logior (source-pending s)
                  (ash (aref (source-buffer s) (source-index s)) (source-width s))))
    (incf (source-width s) 8)
    (incf (source-index s))))

(declaim (inline take-bits))
(defun take-bits (s n)
  (declare (type source s) (type (integer 0 16) n) (optimize (speed 3) (safety 2)))
  (when (< (source-width s) n)
    (gather s n)
    (when (< (source-width s) n) (%invalid "Truncated DEFLATE code.")))
  (prog1 (ldb (byte n 0) (source-pending s))
    (setf (source-pending s) (ash (source-pending s) (- n)))
    (decf (source-width s) n)))

;; A code up to nine bits needs one lookup. For a longer code the first
;; nine bits select a small binary subtree. Zero means an absent branch,
;; positive values pack a symbol and width, negative values point to nodes.
(defstruct (codebook (:copier nil))
  (table (error "Missing codes.") :type (simple-array (signed-byte 16) (*))))

(defun reverse-code (code width)
  (let ((result 0))
    (dotimes (i width result)
      (setf result (+ (ash result 1) (ldb (byte 1 i) code))))))

(defun build-codes (lengths kind)
  ;; Canonical codes are assigned most significant bit first (section 3.2.2).
  (let ((counts (make-array 16 :initial-element 0))
        (next (make-array 16 :initial-element 0))
        (space 1) (used 0))
    (loop for len across lengths when (plusp len) do
      (incf (aref counts len)) (incf used))
    (when (and (zerop used) (eq kind :distance))
      (return-from build-codes nil))
    (loop for n from 1 to 15 do
      (setf space (- (* 2 space) (aref counts n)))
      (when (minusp space) (%invalid "Oversubscribed ~A tree." kind))
      (setf (aref next n) (* 2 (+ (aref next (1- n)) (aref counts (1- n))))))
    (unless (or (zerop space)
                (and (not (eq kind :code-length)) (= used 1) (= (aref counts 1) 1)))
      (%invalid "Incomplete ~A tree." kind))
    ;; Each extra internal node consumes two slots. A binary tree with
    ;; USED leaves has at most USED-1 internal nodes.
    (let ((table (make-array (+ 512 (* 2 used)) :element-type '(signed-byte 16)
                             :initial-element 0))
          (free 512))
      (loop for len across lengths for symbol from 0 when (plusp len) do
        (let ((bits (reverse-code (aref next len) len))
              (leaf (logior (ash symbol 4) len)))
          (incf (aref next len))
          (if (<= len 9)
              (loop for slot from bits below 512 by (ash 1 len) do
                (setf (aref table slot) leaf))
              (let ((slot (logand bits 511)))
                (loop for i from 9 below len do
                  (when (zerop (aref table slot))
                    (setf (aref table slot) (- free))
                    (incf free 2))
                  (setf slot (- (ldb (byte 1 i) bits) (aref table slot))))
                (setf (aref table slot) leaf)))))
      (make-codebook :table table))))

(declaim (inline read-symbol-code))
(defun read-symbol-code (s book)
  (declare (type source s) (type codebook book) (optimize (speed 3) (safety 2) (debug 1)))
  (when (< (source-width s) 9) (gather s 9))
  (let* ((table (codebook-table book))
         (entry (aref table (logand 511 (source-pending s)))))
    (cond ((minusp entry)
           (take-bits s 9)
           (loop while (minusp entry) do
             (setf entry (aref table (- (take-bits s 1) entry)))))
          ((plusp entry)
           ;; Short input was zero-extended for the table lookup only.
           (take-bits s (logand entry 15))))
    (when (zerop entry) (%invalid "Invalid Huffman code."))
    (ash entry -4)))

(defparameter *fixed-literals*
  (let ((lens (make-array 288 :initial-element 8)))
    (fill lens 9 :start 144 :end 256)
    (fill lens 7 :start 256 :end 280)
    (build-codes lens :literal)))

(defparameter *fixed-distances* (build-codes (make-array 32 :initial-element 5) :distance))

(defun dynamic-codes (s)
  (let* ((literals (+ 257 (take-bits s 5)))
         (distances (+ 1 (take-bits s 5)))
         (n (+ 4 (take-bits s 4)))
         (lengths (make-array 19 :initial-element 0))
         (order #(16 17 18 0 8 7 9 6 10 5 11 4 12 3 13 2 14 1 15)))
    (when (> literals 286) (%invalid "Too many literal codes."))
    (dotimes (i n)
      (setf (aref lengths (aref order i)) (take-bits s 3)))
    ;; Runs can cross from the literal alphabet into the distance alphabet.
    (let* ((book (build-codes lengths :code-length))
           (size (+ literals distances))
           (all (make-array size)) (i 0))
      (loop while (< i size) do
        (let ((code (read-symbol-code s book)))
          (if (< code 16)
              (progn (setf (aref all i) code) (incf i))
              (let* ((value (if (= code 16)
                                (if (zerop i) (%invalid "Missing previous code length.")
                                    (aref all (1- i)))
                                0))
                     (end (+ i (ecase code (16 (+ 3 (take-bits s 2)))
                                            (17 (+ 3 (take-bits s 3)))
                                            (18 (+ 11 (take-bits s 7)))))))
                (when (> end size) (%invalid "Code-length run exceeds alphabet."))
                (fill all value :start i :end end)
                (setf i end)))))
      (when (zerop (aref all 256)) (%invalid "Missing end-of-block code."))
      (values (build-codes (subseq all 0 literals) :literal)
              (build-codes (subseq all literals) :distance)))))
