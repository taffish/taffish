(in-package :taf.core)

;;;; ============================================================
;;;; project / digest.lisp
;;;; ============================================================

(defun %project-sha256-string (string)
  ;; Keep the localized project diagnostic without scanning valid input twice.
  (handler-case (han.digest:sha256-string string)
    (simple-error (condition)
      (let ((invalid (find-if-not #'han.host:char-unicode-scalar string)))
        (if invalid
            (%project-error "publish-utf8" :value (%project-repr invalid))
            (error condition))))))

(defun %project-sha256-file (path)
  (han.digest:sha256-file path))
