;; Build a real, minimal Han executable. The Python driver selects a fresh
;; working directory, sets HAN_CLI_ROOT, and invokes the implementation.
(require :asdf)
#+ecl (require :cmp)
(asdf:load-asd (truename (merge-pathnames "han.asd" (uiop:parse-native-namestring (uiop:getenv "HAN_CLI_ROOT")))))
(asdf:load-system :han)

(defparameter *cli-fixture*
  (merge-pathnames (if (equal (uiop:getenv "HAN_CLI_FIXTURE") "supervision")
                       "supervision-demo.lisp" "probe-cli-boundaries.lisp")
                   *load-truename*))
#-(or ecl lispworks) (load *cli-fixture*)
#+lispworks
;; Compile the entire fixture. Delivery removes the Lisp interpreter.
(load (compile-file *cli-fixture* :output-file (compile-file-pathname "fixture.lisp")))

#+sbcl
(sb-ext:save-lisp-and-die "probe" :toplevel #'cli-probe-main :executable t)
#+ccl
(ccl:save-application "probe" :toplevel-function #'cli-probe-main
                      :init-file nil :prepend-kernel t)
#+lispworks
(progn (compile 'cli-probe-main) (lw:deliver 'cli-probe-main "probe" 5))
#+ecl
(progn
  (asdf:operate 'asdf:monolithic-lib-op :han)
  (multiple-value-bind (object warnings failure)
      (compile-file *cli-fixture* :output-file "probe.o" :system-p t)
    (declare (ignore warnings))
    (assert (not failure))
    (c:build-program "probe"
                     :lisp-files (append (asdf:output-files 'asdf:monolithic-lib-op :han)
                                         (list object))
                     :epilogue-code '(cli-probe-main)))
  (ext:quit 0))
