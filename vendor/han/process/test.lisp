(in-package :han.test)

(defun %supervised (argv &rest options)
  (let ((r (apply #'han.process:run-program-supervised argv
                  (append options '(:timeout 10 :max-output-bytes 1048576)))))
    (check-true (typep r 'han.process:result))
    (check-true (han.process:result-reaped-p r))
    (check-false (han.process:result-cleanup-error r))
    r))

(defun %output-bytes (argv &rest options)
  (let ((r (apply #'%supervised argv options)))
    (check-equal :completed (han.process:result-reason r))
    (check-equal 0 (han.process:result-code r))
    (check-equal :complete (han.process:result-stdout-status r))
    (han.process:result-stdout r)))

(deftest test-process-help-and-version ()
  (check-equal "0.5.1" (han.process:version nil))
  (check-true (search "run-program-supervised" (han.process:help nil)))
  (check-true (plusp (length (with-output-to-string (s) (han.process:version s))))))

(deftest test-process-status-and-close ()
  (multiple-value-bind (p pid)
      (han.host:start-child '("/bin/sh" "-c" "exit 127") :output :null :error-output :null)
    (unwind-protect
         (progn
           (check-true (plusp pid))
           (check-equal '(:exited 127 nil) (multiple-value-list (han.host:child-status p :timeout 5)))
           (check-false (han.host:terminate-child p :force t))
           (check-equal '(:exited 127 nil) (multiple-value-list (han.host:child-status p))))
      (han.host:close-child p))
    (check-false (han.host:close-child p))
    (check-error (han.host:child-process-error) (han.host:child-status p))))

(deftest test-process-start-errors ()
  (dolist (cmd '(("/han-missing/program") ("/") ("relative") ("/bin/echo" 2)))
    (check-error (han.host:child-process-error) (han.host:start-child cmd)))
  (check-error (han.host:child-process-error)
    (han.host:start-child '("/bin/echo") :directory "/han-missing/cwd"))
  (check-error (han.host:child-process-error)
    (han.host:start-child (list "/bin/echo" (string (code-char 0)))))
  (check-error (type-error)
    (han.host:terminate-child (han.host:make-host-process :pid 0)))
  (check-error (type-error) (han.host:terminate-child 0))
  (handler-case (han.host:start-child '("/han-missing/program"))
    (han.host:child-process-error (e)
      (check-equal :spawn (han.host:child-error-operation e))
      (check-true (plusp (han.host:child-error-errno e))))))

(deftest test-process-session-start-and-exit ()
  ;; A session request must not mask chdir or exec errors. A real 127
  ;; still has a token, a PID and a waitable status.
  (let ((before (han.host:cwd)))
    (dolist (bad '(("/bin/sh" "/han-missing/cwd") ("/han-missing/program" "/")))
      (handler-case
          (progn (han.host:start-child (list (first bad) "-c" "exit 127")
                                       :directory (second bad) :new-session t)
                 (error "Expected a launch failure"))
        (han.host:child-process-error (e)
          (check-equal :spawn (han.host:child-error-operation e))
          (check-equal 2 (han.host:child-error-errno e)) ; ENOENT
          (check-false (han.host:child-error-token e)))))
    (multiple-value-bind (child pid)
        (han.host:start-child '("/bin/sh" "-c" "exit 127")
                              :directory "/" :new-session t :environment-mode :replace)
      (unwind-protect
           (progn
             (check-true (plusp pid))
             (check-equal '(:exited 127 nil) (multiple-value-list (han.host:child-status child :timeout 5))))
        (han.host:close-child child)))
    (check-equal before (han.host:cwd))))

(deftest test-process-argv-and-directory ()
  (let ((before (han.host:cwd))
        (args '("/usr/bin/printf" "<%s>" "汉🙂" "[] *" "" "a\\b" "$HOME")))
    (check-equal '(60 230 177 137 240 159 153 130 62 60 91 93 32 42 62 60 62
                   60 97 92 98 62 60 36 72 79 77 69 62)
                 (coerce (%output-bytes args :directory "/") 'list))
    (check-equal '(47 10) (coerce (%output-bytes '("/bin/pwd") :directory "/") 'list))
    (check-equal before (han.host:cwd))))

(deftest test-process-exact-environment ()
  (let* ((cmd '("/usr/bin/env")) (old (han.host:getenv "PATH"))
         (inherited (%output-bytes cmd)))
    (check-true (plusp (length inherited)))
    (check-true (equalp inherited (%output-bytes cmd :environment-mode :merge)))
    (check-equal 0 (length (%output-bytes cmd :environment-mode :replace)))
    (check-equal '(65 61 10 66 61 230 177 137 32 61 36 10)
                 (coerce (%output-bytes cmd :environment-mode :replace
                                        :environment '(("A" . "") ("B" . "汉 =$"))) 'list))
    (check-equal '(120 61 121)
                 (coerce (%output-bytes '("/bin/sh" "-c" "printf %s \"$PATH\"")
                                       :environment-mode :merge :environment '(("PATH" . "x=y")))
                         'list))
    (check-equal old (han.host:getenv "PATH"))))

(deftest test-process-invalid-environment ()
  (dolist (table (list '(("" . "no")) '(("X=" . "x")) '(("Y" . 12))
                       '(("A" . "x") ("A" . "y")) '("A=1")
                       (list (cons "A" (string (code-char 0))))))
    (check-error (han.host:child-process-error)
      (han.host:start-child '("/bin/echo") :environment-mode :replace :environment table)))
  (check-error (han.host:child-process-error)
    (han.host:start-child '("/bin/echo") :environment '(("X" . "1")))))

(deftest test-process-observe-timeout-and-terminate ()
  (let ((p (han.host:start-child '("/bin/sleep" "10"))))
    (unwind-protect
         (progn
           (check-equal '(:running nil nil) (multiple-value-list (han.host:child-status p)))
           (check-equal '(:running nil t) (multiple-value-list (han.host:child-status p :timeout 1/100)))
           (check-true (han.host:terminate-child p))
           (check-equal '(:signaled 15 nil) (multiple-value-list (han.host:child-status p :timeout 3)))
           (check-false (han.host:terminate-child p)))
      (han.host:close-child p))))

(deftest test-process-signal-and-number ()
  (let ((s (%supervised '("/bin/sh" "-c" "kill -TERM $$")))
        (n (%supervised '("/bin/sh" "-c" "exit 143"))))
    (check-equal :signaled (han.process:result-state s))
    (check-equal 15 (han.process:result-signal s))
    (check-false (han.process:result-code s))
    (check-equal :exited (han.process:result-state n))
    (check-equal 143 (han.process:result-code n))
    (check-false (han.process:result-signal n))))

(deftest test-process-binary-tail ()
  (let ((r (%supervised '("/bin/sh" "-c" "printf '\\000\\377A'; printf '\\376\\001' >&2; exit 9"))))
    (check-equal 9 (han.process:result-code r))
    (check-equal '(0 255 65) (coerce (han.process:result-stdout r) 'list))
    (check-equal '(254 1) (coerce (han.process:result-stderr r) 'list))
    (check-equal :complete (han.process:result-stderr-status r))))

(deftest test-process-dual-pipe-capacity ()
  ;; Each side can exceed a pipe while the other stays open.
  (let* ((cmd '("/bin/sh" "-c" "(dd if=/dev/zero bs=4096 count=80 2>/dev/null) &
(dd if=/dev/zero bs=4096 count=75 2>/dev/null) >&2
wait; printf z; printf y >&2"))
         (r (%supervised cmd)))
    (check-equal 0 (han.process:result-code r))
    (loop for channel in (list (han.process:result-stdout r) (han.process:result-stderr r))
          for n in '(327680 307200) for last in '(122 121)
          do (let ((expected (make-array (1+ n) :element-type '(unsigned-byte 8) :initial-element 0)))
               (setf (aref expected n) last)
               (check-true (equalp expected channel))
               (check-equal (han.digest:sha256-octets expected) (han.digest:sha256-octets channel))))))

(deftest test-process-output-limit-boundaries ()
  (dolist (max '(0 2 3 4))
    (dolist (which '(:stdout :stderr :combined))
      (let ((r (%supervised
                (if (eq which :stderr) '("/bin/sh" "-c" "printf xyz >&2") '("/usr/bin/printf" "xyz"))
                :max-stdout-bytes (when (eq which :stdout) max)
                :max-stderr-bytes (when (eq which :stderr) max)
                :max-output-bytes (if (eq which :combined) max 100))))
        (check-equal (if (< max 3) :output-limit :completed) (han.process:result-reason r))
        (check-equal (and (< max 3) which) (han.process:result-limit r))
        (check-equal (min max 3) (+ (length (han.process:result-stdout r))
                                    (length (han.process:result-stderr r)))))))
  (let ((r (%supervised '("/bin/sh" "-c" "printf ab; printf cd >&2") :max-output-bytes 3)))
    (check-equal :combined (han.process:result-limit r))
    (check-equal 3 (+ (length (han.process:result-stdout r)) (length (han.process:result-stderr r))))))

(deftest test-process-no-capture ()
  (let ((r (han.process:run-program-supervised '("/bin/sh" "-c" "printf hi; printf err >&2")
                                              :output :null :error-output :null :timeout 5)))
    (check-false (han.process:result-stdout r))
    (check-false (han.process:result-stderr r))
    (check-equal :uncaptured (han.process:result-stdout-status r))
    (check-equal :completed (han.process:result-reason r)))
  (check-error (simple-error) (han.process:run-program-supervised '("/usr/bin/true")))
  (check-error (type-error) (han.process:run-program-supervised '("/usr/bin/true") :max-output-bytes -1)))

(deftest test-process-deadlines-and-eof ()
  (let* ((start (han.host:monotonic-time))
         (r (%supervised '("/bin/sh" "-c" "exec 1>&- 2>&-; exec /bin/sleep 10") :timeout 1/10)))
    (check-equal :timeout (han.process:result-reason r))
    (check-true (< start (han.host:monotonic-time))))
  (let ((r (%supervised '("/bin/sh" "-c" "/bin/sleep 1 & exit 0") :drain-timeout 1/20)))
    (check-equal :drain-timeout (han.process:result-reason r))
    (check-equal 0 (han.process:result-code r))
    (check-equal :incomplete (han.process:result-stdout-status r))))

(deftest test-process-cancel-idle-busy-and-unwind ()
  (dolist (cmd '(("/bin/sleep" "10") ("/usr/bin/yes")))
    (let* ((checks 0) (r (%supervised cmd :cancel-p (lambda () (>= (incf checks) 3)))))
      (check-equal :cancelled (han.process:result-reason r))))
  (check-equal :left
               (catch 'leave
                 (%supervised '("/bin/sleep" "10") :cancel-p (lambda () (throw 'leave :left)))))
  (let ((original (make-condition 'simple-error :format-control "callback")))
    (check-true (eq original
                    (handler-case
                        (%supervised '("/bin/sleep" "10") :cancel-p (lambda () (error original)))
                      (simple-error (e) e))))))

(deftest test-process-stop-priority ()
  (check-equal :completed (han.process::%reason :exited t nil t t t))
  (check-equal :output-limit (han.process::%reason :exited t :combined nil nil nil))
  (check-equal :cancelled (han.process::%reason :running nil nil t t nil))
  (check-equal :timeout (han.process::%reason :exited nil nil nil t t))
  (check-equal :error (han.process::%reason :unknown nil nil nil nil nil))
  (check-equal 0 (han.process::%remaining 12 9)))

(deftest test-process-float-deadlines ()
  (let ((now (* 90 86400)))
    (dolist (interval '(0.001 0.1 0.005d0 1/20))
      (check-equal (rational interval)
                   (han.process::%remaining now (han.process::%deadline now interval))))))

(deftest test-process-callback-host-condition ()
  (let ((original (make-condition 'han.host:child-process-error :operation :callback :errno 12)))
    (check-true (eq original
                    (handler-case
                        (%supervised '("/bin/sleep" "10") :cancel-p (lambda () (error original)))
                      (han.host:child-process-error (e) e))))))

(deftest test-process-wait-transfer-failure ()
  (let ((child (han.host:start-child '("/usr/bin/true") :output :null :error-output :null)))
    (unwind-protect
         (let ((condition
                 (handler-case
                     (han.host::%p-transfer child (lambda () (error "no waiting thread")))
                   (han.host:child-process-error (e) e))))
           (check-equal :reaper (han.host:child-error-operation condition))
           (check-true (eq child (han.host:child-error-token condition)))
           (check-equal :exited (han.host:child-status (han.host:child-error-token condition)
                                                       :timeout 5)))
      (han.host:close-child child))))

(deftest test-process-ready-pipe-large-finite-waits ()
  (dolist (seconds (list 0 1/3 (ash 1 90) most-positive-single-float most-positive-double-float))
    (let ((p (han.host:start-child '("/usr/bin/printf" "a") :error-output :null)))
      (unwind-protect
           (progn
             (check-equal :exited (han.host:child-status p :timeout 5))
             (check-equal '(97) (coerce (han.host:read-child-events p :timeout seconds) 'list)))
        (han.host:close-child p)))))

;; Keep fault injection local to a single call, even in a shared Listener.
(defun %test-supervision (child drive settle &optional (close #'han.host:close-child))
  (handler-case
      (han.process::%supervise
       child (han.process::%capture :pipe 0 nil) (han.process::%capture :pipe 0 nil)
       0 5 nil 1/10 1 :drive drive :settle settle :close-child close)
    (han.process:supervision-error (e) e)))

(deftest test-process-pipe-failure-during-stop ()
  (dolist (why '(:cancelled :timeout :output-limit :error))
    (let ((primary (make-condition 'han.host:child-process-error :operation :read :errno 5))
          (secondary (make-condition 'han.host:child-process-error :operation :poll :errno 5))
          (requests nil)
          (child (han.host:start-child '("/bin/sleep" "5"))))
      (unwind-protect
           (flet ((drive (&rest args)
                    (declare (ignore args))
                    (if (eq why :error) (error primary) why))
                  (settle (p grace record)
                    (han.process::%settle
                     p grace record
                     :read-events (lambda (&rest args) (declare (ignore args)) (error secondary))
                     :terminate (lambda (c &key force)
                                  ;; Model an ignored TERM. The forced request is real.
                                  (push force requests)
                                  (when force (han.host:terminate-child c :force t))))))
             (let* ((e (%test-supervision child #'drive #'settle))
                    (r (han.process:supervision-error-result e)))
               (check-equal '(t nil) requests)
               (check-true (eq (if (eq why :error) primary secondary)
                               (han.process:supervision-error-cause e)))
               (check-true (eq secondary (han.process:result-cleanup-error r)))
               (check-false (han.process:result-close-error r))
               (check-equal why (han.process:result-reason r))
               (check-equal :signaled (han.process:result-state r))
               (check-equal 9 (han.process:result-signal r))
               (check-true (han.process:result-reaped-p r))))
        (han.host:close-child child)))))

(deftest test-process-recovery-after-multiple-failures ()
  (dolist (read-failed '(nil t))
    (let* ((child (han.host:start-child '("/bin/sleep" "5")))
           (primary (make-condition 'han.host:child-process-error :operation :read))
           (stop (make-condition 'han.host:child-process-error :operation :terminate))
           (last (make-condition 'han.host:child-process-error :operation :reaper :token child)))
      (unwind-protect
           (let* ((e (%test-supervision
                      child
                      (lambda (&rest args) (declare (ignore args))
                        (if read-failed (error primary) :cancelled))
                      (lambda (&rest args) (declare (ignore args)) (error stop))
                      (lambda (p) (check-true (eq p child)) (error last))))
                  (r (han.process:supervision-error-result e))
                  (token (han.host:child-error-token (han.process:result-close-error r))))
             (check-true (eq (if read-failed primary stop) (han.process:supervision-error-cause e)))
             (check-true (eq stop (han.process:result-cleanup-error r)))
             (check-true (eq last (han.process:result-close-error r)))
             (check-false (han.process:result-reaped-p r))
             (check-true (eq token child))
             (han.host:terminate-child token :force t)
             (check-equal :signaled (han.host:child-status token :timeout 3)))
        (han.host:close-child child)))))

(deftest test-process-close-during-nonlocal-exit ()
  (let ((child (han.host:start-child '("/usr/bin/true")))
        (deferred nil))
    (unwind-protect
         (progn
           (check-equal
            :left
            (catch 'leave
              (%test-supervision
               child (lambda (&rest args) (declare (ignore args)) (throw 'leave :left))
               (lambda (&rest args) (declare (ignore args)) (error "cleanup"))
               (lambda (p &key defer-on-error)
                 (setf deferred defer-on-error)
                 (han.host:close-child p :defer-on-error defer-on-error)))))
           (check-true deferred)
           (check-error (han.host:child-process-error) (han.host:child-status child))
           (check-true (typep (han.host:reap-pending-children) '(integer 0))))
      (han.host:close-child child))))

#-lispworks
(deftest test-process-deferred-wait-sweep ()
  ;; The test owns this pending list. No waiter is actually started.
  (let* ((han.host::*pending-waits* nil)
         (child (han.host:start-child '("/bin/sleep" "1") :output :null :error-output :null)))
    (unwind-protect
         (progn
           (han.host::%close-child child t (lambda (fn) (declare (ignore fn)) nil))
           (check-error (han.host:child-process-error) (han.host:child-status child))
           (check-equal 1 (han.host:reap-pending-children))
           (loop repeat 300 while (plusp (han.host:reap-pending-children)) do (sleep 1/50))
           (check-equal 0 (han.host:reap-pending-children))
           (check-equal 0 (han.host:reap-pending-children)))
      (han.host:close-child child))))
