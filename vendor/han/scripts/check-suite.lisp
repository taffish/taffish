;;;; Run via sbcl --script, ecl -norc -shell, or CCL --no-init --batch --load.
(require :asdf)

(let ((checkout (uiop:pathname-parent-directory-pathname
                 (uiop:pathname-directory-pathname *load-truename*))))
  (load (merge-pathnames "load-han.dev.lisp" checkout)))

(multiple-value-bind (passed failed) (han.test:run-all-tests)
  (uiop:quit (if (and (plusp passed) (zerop failed)) 0 1)))
