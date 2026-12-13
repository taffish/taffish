(in-package :han.args)

;;;; ============================================================
;;;; query.lisp
;;;; ============================================================

(defun %eval-arg-expression (expr args-result history)
  (cond
    ((null expr)
     (values nil :default))
    ((stringp expr)
     (values expr :default))
    ((and (consp expr)
          (eql :query (car expr)))
     (get-arg (second expr) args-result history))
    ((and (consp expr)
          (eql :concat (car expr)))
     (values
      (with-output-to-string (out)
        (dolist (part (cdr expr))
          (multiple-value-bind (value status)
              (%eval-arg-expression part args-result history)
            (declare (ignore status))
            (when value
              (princ value out)))))
      :default))
    (t
     (values expr :default))))

(defun get-arg (name-or-spec args-result &optional (history nil))
  (let ((name (%query-name name-or-spec)))
    (when (member name history :test #'equalp)
      (error "Cyclic query detected [~A] in: ~A -> ~{~A~^ -> ~}"
             (if (stringp name) (string-upcase name) name) name history))
    (%lookup-arg name args-result
                 (lambda (expression)
                   (%eval-arg-expression expression args-result (cons name history))))))
