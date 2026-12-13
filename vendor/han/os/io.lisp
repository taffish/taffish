(in-package :han.os)

(defun %keep-read-by (read-fun stream limit)
  ;; Decide before reading, so a stopped reader leaves the next item intact.
  (unless (or (null limit) (realp limit) (functionp limit))
    (error "LIMIT must be NIL, a real number or a function."))
  (let ((eof (gensym))
        (out nil))
    (loop for count from 0
          while (cond ((null limit) t)
                      ((realp limit) (< count limit))
                      (t (funcall limit out)))
          do (let ((item (funcall read-fun stream nil eof)))
               (when (eq item eof) (return))
               (push item out)))
    (nreverse out)))

(defun keep-read (&optional (stream *standard-input*) (limit nil))
  "Read Lisp objects into a list until EOF or LIMIT stops the next read."
  (%keep-read-by #'read stream limit))

(defun keep-read-char (&optional (stream *standard-input*) (limit nil))
  "Read characters into a list until EOF or LIMIT stops the next read."
  (%keep-read-by #'read-char stream limit))

(defun keep-read-line (&optional (stream *standard-input*) (limit nil))
  "Read lines into a list until EOF or LIMIT stops the next read."
  (%keep-read-by #'read-line stream limit))

(defun load-lines (input)
  (cond
    ((streamp input)
     (keep-read-line input))
    ((or (stringp input) (pathnamep input))
     (let ((file (han.host:file-exists-p input)))
       (if file
           (han.host:with-open-utf8-file (in file)
             (load-lines in))
           (error "INPUT file does not exist: ~S" input))))
    (t
     (error "INPUT must be STREAM or PATH(string or pathname), but got: ~S"
            (type-of input)))))

(defun load-string (input)
  (format nil "~{~A~^~%~}" (load-lines input)))
