(defpackage :han.zip
  (:use :cl)
  (:export :help :version
           :zip-error :zip-format-error :zip-integrity-error
           :unsupported-zip-feature :zip-limit-error
           :zip-limit-kind :zip-limit-value :zip-limit-maximum
           :zip-entry-not-found :zip-state-error :zip-state-error-reason
           :open-archive :close-archive :with-open-archive
           :archive-comment-length :list-entries :find-entry
           :entry-name :entry-method :entry-external-attributes
           :entry-compressed-size :entry-size :entry-crc32
           :read-entry :map-entry-chunks :verify-archive))

(in-package :han.zip)

(defun help (&optional (stream *standard-output*))
  (let ((text "han.zip v0.5.1
Read regular STORE and DEFLATE members in a single-disk classic ZIP.
Use with-open-archive, list-entries and find-entry for metadata.
Check archive-comment-length and entry-external-attributes for stricter policies.
read-entry and map-entry-chunks validate one member. verify-archive checks all.
Use zip-limit-kind to identify the exceeded option. zip-state-error-reason
distinguishes a closed archive from a read already in progress.
"))
    (when stream (write-string text stream))
    text))

(defun version (&optional (stream *standard-output*))
  (let ((version "0.5.1"))
    (when stream (format stream "han.zip v~A~%" version))
    version))

(define-condition zip-error (simple-error) ())
(define-condition zip-format-error (zip-error) ())
(define-condition zip-integrity-error (zip-error) ())
(define-condition unsupported-zip-feature (zip-error) ())
(define-condition zip-entry-not-found (zip-error) ())
(define-condition zip-state-error (zip-error)
  ((reason :initarg :reason :reader zip-state-error-reason)))
(define-condition zip-limit-error (zip-error)
  ((kind :initarg :kind :reader zip-limit-kind)
   (value :initarg :value :reader zip-limit-value)
   (maximum :initarg :maximum :reader zip-limit-maximum)))

(defun fail (kind message &rest args)
  (error kind :format-control message :format-arguments args))

(defun malformed (message &rest args)
  (apply #'fail 'zip-format-error message args))

(defun unsupported (feature)
  (fail 'unsupported-zip-feature "Unsupported ZIP feature: ~A." feature))

(defun check-limit (value maximum kind)
  (when (> value maximum)
    (let ((label (ecase kind
                   (:max-archive-size "archive bytes")
                   (:max-directory-size "central directory bytes")
                   (:max-entries "member count")
                   (:max-entry-size "uncompressed member bytes")
                   (:max-total-size "total uncompressed bytes"))))
      (error 'zip-limit-error :kind kind :value value :maximum maximum
             :format-control "ZIP ~A (~D) exceeds the limit (~D)."
             :format-arguments (list label value maximum)))))
