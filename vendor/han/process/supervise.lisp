(in-package :han.process)

(defun start-background-program (command &key directory (environment-mode :inherit) environment)
  "Start a separate session with all three standard streams on the null device."
  (multiple-value-bind (child pid)
      (han.host:start-child command :directory directory :environment-mode environment-mode
                            :environment environment :new-session t
                            :input :null :output :null :error-output :null)
    (han.host:close-child child)
    pid))

(defun %reason (state drained limit cancelled expired drain-expired)
  ;; A final oversized block cannot turn into success just because wait
  ;; returned an exit in the same iteration.
  (cond (limit :output-limit)
        ((eq state :unknown) :error)
        ((and (not (eq state :running)) drained) :completed)
        (cancelled :cancelled)
        (expired :timeout)
        (drain-expired :drain-timeout)))

(defun %deadline (now interval)
  ;; Convert the duration first. Coercing long uptimes to single floats
  ;; loses small intervals (including fractions of a second).
  (+ now (rational interval)))

(defun %remaining (now deadline)
  (if deadline (max 0 (- deadline now)) 1/50))

(defun %settle (child grace record-failure
                &key (read-events #'han.host:read-child-events)
                     (terminate #'han.host:terminate-child))
  ;; Once the caller stops collecting, allow a graceful exit without
  ;; retaining more bytes. Do not wait indefinitely even after KILL.
  (when (eq :running (han.host:child-status child))
    (funcall terminate child)
    (loop with deadline = (%deadline (han.host:monotonic-time) grace)
          for remaining = (- deadline (han.host:monotonic-time))
          while (and (plusp remaining) (eq :running (han.host:child-status child)))
          do (handler-case
                 (funcall read-events child :timeout (min remaining 1/50))
               (han.host:child-process-error (e)
                 ;; Record the first I/O error. Waiting for exit and enforcing
                 ;; the remaining deadline must not require working pipes.
                 (funcall record-failure e)
                 (let ((left (- deadline (han.host:monotonic-time))))
                   (when (plusp left)
                     (han.host:child-status child :timeout left)))
                 (return))))
    (when (eq :running (han.host:child-status child))
      (funcall terminate child :force t)
      (han.host:child-status child :timeout 1))))

(defun %drive (child out err total timeout cancel-p drain-timeout)
  (let* ((deadline (when timeout (%deadline (han.host:monotonic-time) timeout)))
         (tail nil) (limit nil) (delay 0))
    (flet ((budget () (when total (- total (%sink-size out) (%sink-size err)))))
      (loop
        (multiple-value-bind (a b) (han.host:read-child-events child :timeout delay)
          (let* ((first (%accept out a (budget) :stdout))
                 (second (%accept err b (budget) :stderr)))
            (setf limit (or first second))))
        (let* ((state (han.host:child-status child))
               (drained (not (or (eq :incomplete (%sink-status out))
                                 (eq :incomplete (%sink-status err)))))
               (done (%reason state drained limit nil nil nil)))
          (when done (return (values done limit)))
          (let* ((cancelled (and cancel-p (funcall cancel-p)))
                 (now (han.host:monotonic-time)))
            (unless (or tail (eq state :running)) (setf tail (%deadline now drain-timeout)))
            (let ((reason (%reason state drained limit cancelled
                                   (and deadline (>= now deadline))
                                   (and tail (>= now tail)))))
              (when reason (return (values reason limit))))
            (setf delay (min 1/50 (%remaining now deadline) (%remaining now tail)))))))))

(defun %supervise (child out err max-output-bytes timeout cancel-p grace-period drain-timeout
                   &key (drive #'%drive) (settle #'%settle) (close-child #'han.host:close-child))
  (let ((state :unknown) (value nil) (reason nil) (limit nil) (cause nil)
        (cleanup nil) (close-error nil) (in-callback nil))
    (flet ((cancelled-p ()
             (setf in-callback t)
             (prog1 (funcall cancel-p) (setf in-callback nil)))
           (record-failure (condition) (unless cleanup (setf cleanup condition))))
      (unwind-protect
           (handler-case
               (multiple-value-setq (reason limit)
                 (funcall drive child out err max-output-bytes timeout (and cancel-p #'cancelled-p) drain-timeout))
             (han.host:child-process-error (e)
               (when in-callback (error e))
               (setf cause e reason :error)))
        ;; Preserve an error/throw from the caller, including during cleanup.
        (unwind-protect
             (progn
               (unless (eq reason :completed)
                 (handler-case (funcall settle child grace-period #'record-failure)
                   (error (e) (record-failure e))))
               (handler-case (multiple-value-setq (state value) (han.host:child-status child))
                 (error (e) (record-failure e))))
          ;; A callback throw/error unwinds without returning a result.
          ;; In that case the host, not the escaping caller, owns a failed wait.
          (handler-case
              (if reason
                  (funcall close-child child)
                  (funcall close-child child :defer-on-error t))
            (error (e)
              (setf close-error e)
              (record-failure e))))))
    (let ((result (%result :state state :code (when (eq state :exited) value)
                           :signal (when (eq state :signaled) value)
                           :reason reason :limit limit
                           :stdout (%contents out) :stderr (%contents err)
                           :stdout-status (%sink-status out) :stderr-status (%sink-status err)
                           :reaped-p (and (member state '(:exited :signaled)) t)
                           :cleanup-error cleanup :close-error close-error)))
      (when (or cause cleanup)
        (error 'supervision-error :result result :cause (or cause cleanup)))
      result)))

(defun run-program-supervised
    (command &key directory (environment-mode :inherit) environment
               (input :null) (output :pipe) (error-output :pipe)
               max-output-bytes max-stdout-bytes max-stderr-bytes
               timeout cancel-p (grace-period 1) (drain-timeout 1))
  "Run one direct child, returning its outcome and bounded binary output.
Every captured channel requires a finite limit, either individual or shared.
TIMEOUT covers collection after launch. Cleanup has a separate grace period."
  (check-type timeout (or null (real 0)))
  (check-type grace-period (real 0))
  (check-type drain-timeout (real 0))
  (check-type max-output-bytes (or null (integer 0)))
  (check-type cancel-p (or null function))
  (let* ((out (%capture output max-stdout-bytes max-output-bytes))
         (err (%capture error-output max-stderr-bytes max-output-bytes))
         (child (han.host:start-child
                 command :directory directory :environment-mode environment-mode
                 :environment environment :input input :output output :error-output error-output)))
    (%supervise child out err max-output-bytes timeout cancel-p grace-period drain-timeout)))
