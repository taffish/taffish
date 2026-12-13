(in-package :taf.core)

(defconstant +interface-document-limit+ (* 32 1024 1024))

(define-condition %interface-problem (simple-error)
  ((issue :initarg :issue :reader %interface-issue-name)
   (location :initarg :location :reader %interface-issue-location)))

(defun %signal-interface-problem (issue location control args)
  ;; Keep the CLI rendering. Consumers need a category and a path even when
  ;; the human message is localized or the descriptor cannot be adopted.
  (error '%interface-problem
         :issue issue :location location :format-control "~A"
         :format-arguments
         (list (%project-message (concatenate 'string "error.interface-" issue)
                                 :location location
                                 :reason (apply #'%project-format-character-string control args)))))

(defun %interface-invalid (location control &rest args)
  (%signal-interface-problem "invalid" location control args))

(defun %interface-unsupported (location control &rest args)
  (%signal-interface-problem "unsupported" location control args))

;; Bound for one document only. Its maps retain ordinary Han JSON semantics.
(defvar *interface-member-order* nil)
(defvar *interface-number-tokens* nil)

(defmacro with-interface-number-tokens (&body body)
  "Keep original numeric spelling for one read/plan transaction only."
  `(let ((*interface-number-tokens* (make-hash-table :test #'eq))) ,@body))

(defun %interface-collect-tokens (parent key value path tokens)
  (cond
    ((numberp value)
     (let* ((row (gethash parent *interface-number-tokens*))
            (token (and row (gethash key row))))
       (when token (setf (gethash path tokens) token))))
    ((hash-table-p value)
     (maphash (lambda (k v)
                (%interface-collect-tokens value k v (if path (format nil "~A/~A" path k) k)
                                           tokens))
              value))
    ((han.json:json-array-p value)
     (loop for v across value for i from 0 do
       (%interface-collect-tokens value i v (format nil "~A/~D" path i) tokens)))))

(defun interface-number-lexemes (values)
  (let ((tokens (han.json:make-json-object)))
    (when *interface-number-tokens*
      (%interface-collect-tokens nil nil values nil tokens))
    tokens))

(defun interface-default-lexemes (process)
  (let ((tokens (han.json:make-json-object)))
    (when (and *interface-number-tokens* process
               (han.json:json-array-p (gethash "inputs" process)))
      (loop for item across (gethash "inputs" process) do
        (%interface-collect-tokens item "default" (gethash "default" item)
                                   (gethash "id" item) tokens)))
    tokens))

(defun %interface-members (object)
  (multiple-value-bind (keys recorded-p)
      (when *interface-member-order* (gethash object *interface-member-order*))
    (if recorded-p keys (han.json:json-keys object))))

(defun %interface-decode-utf8 (bytes)
  ;; Preserve the exact input bytes for the digest. Reject invalid encodings
  ;; even on hosts whose text stream would substitute a replacement character.
  (let ((end (length bytes)) (index 0))
    (labels ((bad (at)
               (%interface-invalid "UTF-8" "Invalid byte sequence at offset ~D." at))
             (continuation ()
               (when (= index end) (bad index))
               (let ((b (aref bytes index)))
                 (unless (<= #x80 b #xbf) (bad index))
                 (incf index)
                 (logand b #x3f))))
      (han.host:with-character-output-to-string (out)
        (loop while (< index end)
              for start = index
              for first = (aref bytes index)
              do (incf index)
                 (multiple-value-bind (prefix rest minimum)
                     (cond ((< first #x80) (values first 0 0))
                           ((<= #xc2 first #xdf) (values (logand first #x1f) 1 #x80))
                           ((<= #xe0 first #xef) (values (logand first #xf) 2 #x800))
                           ((<= #xf0 first #xf4) (values (logand first 7) 3 #x10000))
                           (t (bad start)))
                   (loop repeat rest do (setf prefix (+ (ash prefix 6) (continuation))))
                   (when (or (< prefix minimum) (> prefix #x10ffff)
                             (<= #xd800 prefix #xdfff))
                     (bad start))
                   (write-char (or (han.host:unicode-scalar-char prefix) (bad start))
                               out)))))))

(defun decode-utf8-octets (bytes)
  "Decode one strict UTF-8 byte sequence without substitution."
  (%interface-decode-utf8 bytes))

(defun %parse-interface-json (text)
  ;; Han parses leaf values (including escapes, surrogate pairs and numbers).
  ;; Read containers here so duplicates and member order are still observable.
  (let ((pos 0) (end (length text)))
    (labels ((peek () (and (< pos end) (char text pos)))
             (whitespace-p (ch)
               (member ch '(#\Space #\Tab #\Return #\Newline)))
             (skip-space () (loop while (whitespace-p (peek)) do (incf pos)))
             (fail (reason)
               (%interface-invalid "JSON" "~A at character ~D." reason pos))
             (consume (ch)
               (skip-space)
               (when (eql (peek) ch) (incf pos) t))
             (require-char (ch)
               (unless (consume ch) (fail (format nil "Expected ~C" ch))))
             (scalar (start)
               (handler-case (han.json:parse-json (subseq text start pos))
                 (han.json:json-error (e)
                   (%interface-invalid "JSON" "At character ~D: ~A" start e))
                 (arithmetic-error ()
                   (%interface-unsupported "JSON" "Number out of range at character ~D." start))))
             (read-string-token ()
               (let ((start pos))
                 (require-char #\")
                 (loop for ch = (peek) while ch do
                   (incf pos)
                   (case ch
                     (#\\ (unless (peek) (fail "Unterminated escape")) (incf pos))
                     (#\" (return-from read-string-token (scalar start)))))
                 (fail "Unterminated string")))
             (read-object (depth)
               (let ((object (han.json:make-json-object)) (keys nil))
                 (unless (consume #\})
                   (loop
                     (skip-space)
                     (let* ((start pos) (key (read-string-token)))
                       (when (nth-value 1 (gethash key object))
                         (%interface-invalid "JSON" "Duplicate key ~S at character ~D." key start))
                       (push key keys)
                       (require-char #\:)
                       (setf (gethash key object) (read-value (1+ depth) object key)))
                     (when (consume #\}) (return))
                     (require-char #\,)))
                 (setf (gethash object *interface-member-order*) (nreverse keys))
                 object))
             (read-array (depth)
               (let ((items nil) (marker (when *interface-number-tokens* (list nil))))
                 (unless (consume #\])
                   (loop for i from 0 do (push (read-value (1+ depth) marker i) items)
                         (when (consume #\]) (return))
                         (require-char #\,)))
                 (let ((array (coerce (nreverse items) 'simple-vector)))
                   (when (and marker (gethash marker *interface-number-tokens*))
                     (setf (gethash array *interface-number-tokens*)
                           (gethash marker *interface-number-tokens*))
                     (remhash marker *interface-number-tokens*))
                   array)))
             (read-value (depth &optional parent key)
               (skip-space)
               (when (> depth 256)
                 (%interface-unsupported "JSON" "Nesting exceeds 256 containers."))
               (cond ((consume #\{) (read-object depth))
                     ((consume #\[) (read-array depth))
                     ((eql (peek) #\") (read-string-token))
                     (t (let ((start pos))
                          (loop for ch = (peek)
                                while (and ch (not (whitespace-p ch))
                                           (not (find ch ",]}")))
                                do (incf pos))
                          (when (= pos start) (fail "Expected a JSON value"))
                          (let ((v (scalar start)))
                            (when (and *interface-number-tokens* parent (numberp v))
                              (let ((row (or (gethash parent *interface-number-tokens*)
                                             (setf (gethash parent *interface-number-tokens*)
                                                   (make-hash-table :test #'equal)))))
                                (setf (gethash key row) (subseq text start pos))))
                            v))))))
      (let ((document (read-value 0)))
        (skip-space)
        (unless (= pos end) (fail "Trailing content"))
        document))))

(defun parse-unique-json (text)
  "Parse JSON without silently overwriting duplicate object keys."
  (let ((*interface-member-order* (make-hash-table :test #'eq)))
    (%parse-interface-json text)))

(defun %check-interface-document-size (size)
  (unless (and (integerp size) (<= 1 size +interface-document-limit+))
    (%interface-invalid "file" "Expected 1 to ~D bytes, got ~S."
                        +interface-document-limit+ size))
  size)

(defun %interface-file-present-p (path)
  ;; PROBE-FILE follows links and OPEN can block indefinitely on a FIFO.
  ;; Pass the literal path as data. Only absence may use the legacy path.
  (let ((name (%project-posix-filename path)))
    (case (nth-value 2
            (han.os:run-program
             (list "/bin/sh" "-c"
                   "dir=${1%/*}
if { [ -e \"$dir\" ] || [ -L \"$dir\" ]; } && { [ ! -d \"$dir\" ] || [ ! -x \"$dir\" ]; }; then exit 2; fi
if [ -L \"$1\" ]; then exit 2; fi
if [ ! -e \"$1\" ]; then exit 1; fi
[ ! -L \"$dir\" ] && [ -f \"$1\" ] || exit 2"
                   "taf-interface" name)))
      (0 t)
      (1 nil)
      (otherwise
       (%interface-invalid "file" "Expected a regular file without symbolic links.")))))

(defun %read-interface-octets (path)
  (handler-case
      (when (%interface-file-present-p path)
        (with-open-file (in path :direction :input :element-type '(unsigned-byte 8))
          (let* ((size (%check-interface-document-size (file-length in)))
                 (data (make-array size :element-type '(unsigned-byte 8))))
            (unless (and (= (read-sequence data in) (length data))
                         (null (read-byte in nil nil)))
              (%interface-invalid "file" "File length changed while reading."))
            data)))
    (file-error (e) (%interface-invalid "file" "~A" e))))
