;;;; Run as a stand-alone script in a fresh Lisp process.
(require :asdf)

(defpackage #:han-loading-check (:use #:cl))
(in-package #:han-loading-check)

(defparameter *checkout*
  (uiop:pathname-parent-directory-pathname
   (uiop:pathname-directory-pathname *load-truename*)))

(defun load-here (name)
  (let ((registry asdf:*central-registry*))
    (load (merge-pathnames name *checkout*))
    (assert (eq registry asdf:*central-registry*)))
  (dolist (system (if (string= name "load-han.lisp") '("han") '("han" "han.dev")))
    (let ((expected (merge-pathnames (concatenate 'string system ".asd") *checkout*)))
      (assert (equal (truename expected) (truename (asdf:system-source-file system)))))))

(load-here "load-han.lisp")
(assert (null han.test:*tests*))
(han.test:deftest caller-before-dev () t)
(load-here "load-han.dev.lisp")
(han.test:deftest caller-after-dev () t)

(defun registered-names ()
  (mapcar #'han.test::test-case-name han.test:*tests*))

(defparameter *expected* (registered-names))
(defun check-registry ()
  (let ((names (registered-names)))
    (assert (member 'caller-before-dev names))
    (assert (member 'caller-after-dev names))
    (assert (member 'han.test::test-cli-config-path-through-child-output names))
    (assert (= (length names) (length (remove-duplicates names))))
    (assert (null (set-exclusive-or names *expected*)))))

(check-registry)
(asdf:load-system "han")
(asdf:load-system "han.dev")
(check-registry)
(load-here "load-han.lisp")
(check-registry)
(let ((han.test:*tests* nil))
  (assert (equal '(0 0) (multiple-value-list (han.test:run-all-tests)))))
(check-registry)
(han.test:reset-tests)
(assert (null han.test:*tests*))
(load-here "load-han.dev.lisp")
(assert (null (set-exclusive-or (registered-names)
                                (set-difference *expected* '(caller-before-dev caller-after-dev)))))
(assert (= (length han.test:*tests*) (- (length *expected*) 2)))
(format t "~&Verified loading and re-registration of ~D tests.~%" (length han.test:*tests*))

;; The development system may add tests, never a second copy of the runtime.
(defun sources (component)
  (typecase component
    (asdf:cl-source-file (list (truename (asdf:component-pathname component))))
    (asdf:module (mapcan #'sources (asdf:component-children component)))))

(let* ((runtime (asdf:find-system "han"))
       (development (asdf:find-system "han.dev"))
       (tests (sources development)))
  (assert (equal (asdf:component-version runtime) (asdf:component-version development)))
  (assert (member "han" (asdf:system-depends-on development) :test #'equal))
  (assert (null (intersection tests (sources runtime) :test #'equal)))
  (dolist (package (asdf:component-children runtime))
    (let ((test (merge-pathnames "test.lisp" (asdf:component-pathname package))))
      (assert (member (truename test) tests :test #'equal)))))

;; Re-select this checkout after another path has been registered.
(let ((other (uiop:getenv "HAN_TEST_OTHER_CHECKOUT")))
  (when (and other (plusp (length other)))
    (let ((*checkout* (uiop:ensure-directory-pathname (truename (uiop:parse-native-namestring other)))))
      (load-here "load-han.dev.lisp"))
    (load-here "load-han.dev.lisp")))
(format t "~&Verified ASDF source selection and disjoint component lists.~%")
