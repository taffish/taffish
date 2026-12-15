;; Build a real, minimal Han executable. The Python driver selects a fresh
;; working directory, sets HAN_CLI_ROOT, and invokes the implementation.
(require :asdf)
#+ecl (require :cmp)
(asdf:load-asd (truename (merge-pathnames "han.asd" (uiop:parse-native-namestring (uiop:getenv "HAN_CLI_ROOT")))))
(asdf:load-system :han)

#+(and linux (or x86-64 x86_64))
(when (equal (uiop:getenv "HAN_CLI_FIXTURE") "supervision")
  ;; Inspect the exact module included in this build. Test that an
  ;; unavailable module fails before exec and leaves no token to reap.
  (with-open-file (out "launcher.so" :direction :output :if-exists :error
                                     :element-type '(unsigned-byte 8))
    (write-sequence han.host::*linux-launcher* out))
  (let ((han.host::*linux-launcher* (make-array 0 :element-type '(unsigned-byte 8))))
    (handler-case (progn (han.host:start-child '("/usr/bin/true"))
                         (error "Started without a launcher"))
      (han.host:child-process-error (e)
        (assert (eq :launcher (han.host:child-error-operation e)))
        (assert (null (han.host:child-error-token e)))))))

#+(and linux lispworks (or x86-64 x86_64))
(when (equal (uiop:getenv "HAN_CLI_FIXTURE") "supervision")
  ;; Widen the gap before registration in just this launch. An unregistered
  ;; short-lived child can otherwise lose its status to the runtime.
  (flet ((launch (cmd register)
           (han.host::%p-launch (make-instance 'han.host::%child)
                                (list "/bin/sh" "-c" cmd) nil :inherit nil
                                '(:null :null :null) nil register)))
    (loop for (cmd expected) in '(("kill -TERM $$" (:signaled 15 nil))
                                  ("exit 127" (:exited 127 nil))
                                  ("exit 15" (:exited 15 nil)))
          for child = (launch cmd (lambda (token pid pipes)
                                    (sleep 1/40)
                                    (han.host::%p-register token pid pipes)))
          do (unwind-protect
                 (assert (equal expected (multiple-value-list
                                           (han.host:child-status child :timeout 5))))
               (han.host:close-child child)))
    ;; A nonlocal exit before registration must cancel the command.
    (assert (eq :cancelled
                (catch 'cancel
                  (launch ": > unexpected-launch" (lambda (&rest args)
                                                     (declare (ignore args))
                                                     (throw 'cancel :cancelled))))))
    (assert (not (probe-file "unexpected-launch")))))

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
