(defpackage :han.process
  (:use :cl)
  (:export
   :help :version
   :run-program-supervised :start-background-program
   :result :result-state :result-code :result-signal :result-reason
   :result-limit :result-stdout :result-stderr
   :result-stdout-status :result-stderr-status
   :result-reaped-p :result-cleanup-error :result-close-error
   :supervision-error :supervision-error-result :supervision-error-cause))

(in-package :han.process)

(defun help (&optional (stream *standard-output*))
  (let ((text "han.process v0.5.1
Run an absolute command with bounded, separate binary output.
  (han.process:run-program-supervised '(\"/usr/bin/true\") :max-output-bytes 1024)
Inspect result-reason, result-state, result-code and both output statuses.
Use start-background-program for an independent session without pipes.
"))
    (when stream (write-string text stream))
    text))

(defun version (&optional (stream *standard-output*))
  (when stream (format stream "han.process v0.5.1~%"))
  "0.5.1")
