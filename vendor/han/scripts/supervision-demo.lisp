;;; This file uses only Common Lisp and the public Han API. Load it after
;;; Han and call (run-supervision-demo), or build it with build-cli-probe.
(in-package :cl-user)

(defun demo-run (command &rest options)
  (let ((r (apply #'han.process:run-program-supervised command options)))
    (assert (han.process:result-reaped-p r))
    (assert (null (han.process:result-cleanup-error r)))
    r))

(defun run-supervision-demo ()
  (let* ((root (han.host:make-private-directory (han.host:temporary-directory)))
         (input (concatenate 'string root "input"))
         (receipt (concatenate 'string root "receipt"))
         (expected (make-array 262144 :element-type '(unsigned-byte 8))))
    (unwind-protect
         (progn
           (dotimes (i (length expected)) (setf (aref expected i) (mod i 256)))
           (han.host:write-file-octets-exclusive input expected :mode #o400 :sync t)
           (assert (equalp expected
                           (han.host:read-regular-file-octets
                            input :max-bytes (length expected)
                            :check (lambda (info) (= 1 (getf info :nlink))))))
           ;; The static fixture writes both channels concurrently. No
           ;; untrusted data is interpolated into a command string.
           (let ((r (demo-run '("/bin/sh" "-c" "/bin/cat input & /bin/cat input >&2; wait")
                              :directory root :environment-mode :replace :environment nil
                              :max-output-bytes (* 2 (length expected)) :timeout 10)))
             (assert (eq :completed (han.process:result-reason r)))
             (assert (eql 0 (han.process:result-code r)))
             (assert (eq :complete (han.process:result-stdout-status r)))
             (assert (eq :complete (han.process:result-stderr-status r)))
             (dolist (bytes (list (han.process:result-stdout r) (han.process:result-stderr r)))
               (assert (equalp expected bytes))
               (assert (equal (han.digest:sha256-octets expected) (han.digest:sha256-octets bytes))))
             (let ((nonce (han.host:secure-random-bytes 32)))
               (assert (= 32 (length nonce)))
               (han.host:write-file-octets-exclusive receipt nonce)
               (han.host:write-file-octets-atomically receipt (han.process:result-stdout r))
               (assert (equalp expected (han.host:read-regular-file-octets
                                         receipt :max-bytes (length expected))))))
           (let ((r (demo-run '("/usr/bin/env") :environment-mode :replace
                              :environment '(("HAN_DEMO" . "1")) :max-output-bytes 64)))
             (assert (equalp (han.process:result-stdout r) #(72 65 78 95 68 69 77 79 61 49 10))))
           (assert (eq :output-limit
                       (han.process:result-reason
                        (demo-run '("/bin/cat" "input") :directory root
                                  :max-output-bytes 37 :timeout 5))))
           (assert (eq :timeout
                       (han.process:result-reason
                        (demo-run '("/bin/sleep" "5") :max-output-bytes 0 :timeout 1/20))))
           ;; No race with the installation of the TERM trap: the marker
           ;; is created after the handler change, before exec.
           (let ((r (demo-run '("/bin/sh" "-c" "trap '' TERM; : > ready; exec /bin/sleep 5")
                              :directory root :max-output-bytes 0 :timeout 3 :grace-period 1/20
                              :cancel-p (lambda () (probe-file (concatenate 'string root "ready"))))))
             (assert (eq :cancelled (han.process:result-reason r)))
             (assert (eql 9 (han.process:result-signal r))))
           t)
      (han.host:delete-directory-tree-checked root))))

(defun demo-line (message)
  (write-line message)
  (finish-output))

(defun demo-worker ()
  ;; Handshake with an external observer, even after the parent exits.
  (let ((deadline (+ 30 (han.host:monotonic-time))))
    (han.host:write-file-octets-exclusive "ready" (han.host:secure-random-bytes 16))
    (loop until (probe-file "release")
          do (assert (< (han.host:monotonic-time) deadline)) (sleep 1/50))
    (han.host:write-file-octets-atomically "finished" (han.host:secure-random-bytes 16))))

(defun demo-parent ()
  (let ((pid (han.process:start-background-program
              (list (han.host:getenv "HAN_DEMO_SELF"))
              :environment-mode :merge :environment '(("HAN_DEMO_ACTION" . "worker")))))
    (demo-line (format nil "started ~D" pid))
    (loop for line = (read-line *standard-input* nil)
          while line do (cond ((string= line "ping") (demo-line "pong"))
                              ((string= line "exit") (return))
                              (t (error "Unexpected protocol input."))))))

(defun demo-compatibility ()
  ;; This mode can run in a read-only installation on another Linux
  ;; distribution. It uses no build paths, scratch files or test framework.
  (dolist (n '(0 1 255 256 257 513))
    (assert (= n (length (han.host:secure-random-bytes n)))))
  (let* ((before (han.host:cwd))
         (r (demo-run '("/bin/pwd") :directory "/" :environment-mode :replace
                      :max-output-bytes 2 :timeout 5)))
    (assert (and (eql 0 (han.process:result-code r))
                 (equalp #(47 10) (han.process:result-stdout r))
                 (equal before (han.host:cwd)))))
  (handler-case (progn (han.host:start-child '("/han-missing/command") :new-session t)
                       (error "Expected failed exec"))
    (han.host:child-process-error (e)
      (assert (and (eq :spawn (han.host:child-error-operation e))
                   (eql 2 (han.host:child-error-errno e))))))
  (let ((r (demo-run '("/bin/sh" "-c" "exit 127") :timeout 5 :max-output-bytes 0)))
    (assert (eql 127 (han.process:result-code r))))
  (demo-line "PASS Han compatibility"))

(defun demo-repeat ()
  (demo-line "start")
  (read-line)
  (dotimes (i 24)
    (let ((r (demo-run '("/usr/bin/true") :max-output-bytes 0 :timeout 5)))
      (assert (eql 0 (han.process:result-code r))))
    (assert (eq :cancelled
                (han.process:result-reason
                 (demo-run '("/bin/sleep" "5") :cancel-p (constantly t) :max-output-bytes 0))))
    (assert (eq :output-limit
                (han.process:result-reason
                 (demo-run '("/usr/bin/printf" "AB") :max-output-bytes 1 :timeout 5)))))
  (demo-line "done")
  (read-line))

(defun cli-probe-main ()
  (han.host:with-cli-error-boundary ("[HAN-DEMO]")
    (han.host:prepare-runtime-io)
    (han.host:configure-runtime-io)
    (let ((action (han.host:getenv "HAN_DEMO_ACTION")))
      (cond ((equal action "worker") (demo-worker))
            ((equal action "parent") (demo-parent))
            ((equal action "compatibility") (demo-compatibility))
            ((equal action "repeat") (demo-repeat))
            ((equal action "tty")
             (demo-line (format nil "~D~D~D"
                                (if (han.host:standard-input-terminal-p) 1 0)
                                (if (han.host:standard-output-terminal-p) 1 0)
                                (if (han.host:standard-error-terminal-p) 1 0))))
            (t (assert (run-supervision-demo)) (demo-line "PASS Han demo"))))
    (han.host:quit 0)))
