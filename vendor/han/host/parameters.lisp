(in-package :han.host)

(defparameter *supported-implementations*
  '("SBCL" "LispWorks" "ECL" "CCL"))

(defun supported-implementations-string ()
  (format nil "~{~A~^, ~}" *supported-implementations*))

(define-condition unsupported-host-function (error)
  ((function-name :initarg :function-name :reader unsupported-host-function-name)
   (implementation :initarg :implementation :reader unsupported-host-implementation))
  (:report (lambda (c s)
             (format s
                     "han.host: ~A is not implemented for Lisp implementation ~A.~%~
                      Supported implementations currently include[~A]: ~A."
                     (unsupported-host-function-name c)
                     (unsupported-host-implementation c)
                     (length *supported-implementations*)
                     (supported-implementations-string)))))
