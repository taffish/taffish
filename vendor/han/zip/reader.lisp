(in-package :han.zip)

(defun open-archive (path &key (max-archive-size 536870912) (max-directory-size 16777216)
                               (max-entries 32768) (max-entry-size 134217728)
                               (max-total-size 2147483648))
  "Validate the directory and local headers. Contents are checked on access."
  (dolist (n (list max-archive-size max-directory-size max-entries max-entry-size max-total-size))
    (unless (typep n '(integer 0 *)) (error 'type-error :datum n :expected-type '(integer 0 *))))
  (let ((in (open path :direction :input :element-type '(unsigned-byte 8))) (archive nil))
    (unwind-protect
         (let ((size (file-length in)))
           (unless size (unsupported "file without a known length"))
           (check-limit size max-archive-size :max-archive-size)
           (setf archive (parse-directory in size max-directory-size max-entries
                                          max-entry-size max-total-size)))
      (unless archive (close in)))))

(defun close-archive (archive)
  (when (archive-busy archive)
    (error 'zip-state-error :reason :busy
           :format-control "Cannot close an archive during a read."))
  (when (archive-stream archive)
    (close (archive-stream archive))
    (setf (archive-stream archive) nil))
  t)

(defmacro with-open-archive ((archive path &rest options) &body body)
  (let ((handle (gensym "ARCHIVE")))
    `(let ((,handle (open-archive ,path ,@options)))
       (unwind-protect (let ((,archive ,handle)) ,@body)
         (close-archive ,handle)))))

(defun require-open (archive)
  (or (archive-stream archive)
      (error 'zip-state-error :reason :closed :format-control "Archive has been closed.")))

(defun archive-comment-length (archive)
  "Return the archive comment length in bytes without interpreting its contents."
  (require-open archive)
  (archive-comment-bytes archive))

(defun list-entries (archive)
  (require-open archive)
  (copy-list (archive-entries archive)))

(defun find-entry (archive name)
  (require-open archive)
  (check-type name string)
  (values (gethash name (archive-index archive))))

(defun require-entry (archive name)
  (or (find-entry archive name) (fail 'zip-entry-not-found "No member named ~S." name)))

(defun map-stored (input length function)
  (let ((buffer (make-array (min length 32768) :element-type '(unsigned-byte 8))))
    (loop while (plusp length) do
      (let ((n (read-sequence buffer input :end (min length (length buffer)))))
        (when (zerop n) (fail 'zip-integrity-error "Truncated STORE member."))
        (funcall function buffer 0 n)
        (decf length n)))))

(defun consume-entry (archive entry function)
  (when (archive-busy archive)
    (error 'zip-state-error :reason :busy :format-control "Recursive read on one archive."))
  (let ((in (require-open archive)) (crc (han.digest:make-crc32-context))
        (count 0) (in-callback nil))
    (flet ((consume (buffer start end)
             (incf count (- end start))
             (han.digest:crc32-update crc buffer :start start :end end)
             (setf in-callback t)
             (unwind-protect (funcall function buffer start end)
               (setf in-callback nil))))
      (setf (archive-busy archive) t)
      (unwind-protect
           (progn
             (seek in (entry-offset entry))
             (ecase (entry-method entry)
               (0 (map-stored in (entry-size entry) #'consume))
               (8 (handler-bind
                      ((han.deflate:deflate-error
                         (lambda (problem)
                           (unless in-callback
                             (fail 'zip-integrity-error "Invalid DEFLATE member ~S: ~A"
                                   (entry-key entry) problem)))))
                    (han.deflate:map-inflated-chunks
                     #'consume in (entry-compressed-size entry)
                     :max-output-size (entry-size entry) :expected-output-size (entry-size entry)))))
             (unless (and (= count (entry-size entry))
                          (= (han.digest:crc32-finalize crc) (entry-crc32 entry)))
               (fail 'zip-integrity-error "Length or CRC mismatch for ~S." (entry-key entry)))
             count)
        (setf (archive-busy archive) nil)))))

(defun map-entry-chunks (function archive name)
  "Call FUNCTION on borrowed byte ranges. Treat all data as provisional until return."
  (check-type function (or function symbol))
  (consume-entry archive (require-entry archive name) (coerce function 'function)))

(defun read-entry (archive name)
  "Return a fresh byte vector only after checking the member's integrity."
  (let* ((entry (require-entry archive name)) (used 0)
         (out (make-array 0 :element-type '(unsigned-byte 8) :adjustable t)))
    (consume-entry archive entry
      (lambda (buffer start end)
        (let ((next (+ used (- end start))))
          (when (> next (length out))
            (setf out (adjust-array out (min (entry-size entry) (max next (* 2 used))))))
          (replace out buffer :start1 used :start2 start :end2 end)
          (setf used next))))
    out))

(defun verify-archive (archive)
  (require-open archive)
  (let ((count 0) (size 0))
    (flet ((discard (bytes start end) (declare (ignore bytes start end))))
      (dolist (entry (archive-entries archive))
        (incf size (consume-entry archive entry #'discard))
        (incf count)))
    (values count size)))
