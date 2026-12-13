(defpackage :han.deflate
  (:use :cl)
  (:export :help :version :deflate-error :deflate-limit-error
           :inflate-octets :inflate-stream :map-inflated-chunks))

(in-package :han.deflate)

(defun help (&optional (stream *standard-output*))
  (let ((text "han.deflate v0.5.0
Decode one exact raw DEFLATE range with inflate-octets, inflate-stream or
map-inflated-chunks. The maximum output defaults to 64 MiB. Stream output
is provisional until decoding and length checks finish.
"))
    (when stream (write-string text stream))
    text))

(defun version (&optional (stream *standard-output*))
  (let ((version "0.5.0"))
    (when stream (format stream "han.deflate v~A~%" version))
    version))

(define-condition deflate-error (simple-error) ())
(define-condition deflate-limit-error (deflate-error) ())

(defun %invalid (message &rest args)
  (error 'deflate-error :format-control message :format-arguments args))

(defun %too-large (maximum)
  (error 'deflate-limit-error :format-control "DEFLATE output exceeds ~D bytes."
                              :format-arguments (list maximum)))
