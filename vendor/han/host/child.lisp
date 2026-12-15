(in-package :han.host)

(define-condition child-process-error (error)
  ((operation :initarg :operation :reader child-error-operation)
   (errno :initarg :errno :initform nil :reader child-error-errno)
   (token :initarg :token :initform nil :reader child-error-token))
  (:report (lambda (c stream)
             ;; Never include argv, environment entries or output in diagnostics.
             (format stream "Child operation ~S failed~@[ (errno ~D)~]."
                     (child-error-operation c) (child-error-errno c)))))

(defun %child-error (operation &optional errno)
  (error 'child-process-error :operation operation :errno errno))

;; One owner, no exported constructor, no PID-based signalling interface.
;; Unlike a structure, COPY-STRUCTURE cannot create a second wait owner.
(defclass %child ()
  (#+lispworks (info :initform nil :accessor %child-info)
   (pid :initform nil :accessor %child-pid)
   (out :initform nil :accessor %child-out)
   (err :initform nil :accessor %child-err)
   (state :initform :running :accessor %child-state)
   (value :initform nil :accessor %child-value)
   (closed :initform nil :accessor %child-closed)))

(defun %p-check (child)
  (check-type child %child)
  (when (%child-closed child) (%child-error :closed)))

(defun %p-observe (child)
  (when (eq :running (%child-state child))
    (multiple-value-bind (state value)
        (%p-collect-status #+lispworks (%child-info child) #-lispworks (%child-pid child))
      (setf (%child-state child) state (%child-value child) value)))
  (values (%child-state child) (%child-value child)))

(defun child-status (child &key (timeout 0))
  "Return state and code or signal. A finite wait also returns a timeout flag."
  (%p-check child)
  (check-type timeout (or null (real 0)))
  (let ((deadline (when (and timeout (plusp timeout)) (+ (monotonic-time) (rational timeout)))))
    (loop
      (multiple-value-bind (state value) (%p-observe child)
        (unless (eq state :running) (return (values state value nil))))
      (let ((left (when timeout (if deadline (- deadline (monotonic-time)) 0))))
        (when (and left (not (plusp left)))
          (return (values :running nil (plusp timeout))))
        (sleep (min 1/100 (or left 1/100)))))))

(defun terminate-child (child &key force)
  "Request TERM or, with FORCE, KILL. Only a running direct child is eligible."
  (%p-check child)
  (when (eq (%p-observe child) :running)
    (%p-send (%child-pid child) (if force 9 15))
    t))

(defun read-child-events (child &key (timeout 0))
  "Read at most one block from each captured pipe. Return two independent events."
  (%p-check child)
  (check-type timeout (real 0))
  (let ((out (%child-out child)) (err (%child-err child)))
    (multiple-value-bind (a b)
        (%p-events out err (min #x7fffffff (ceiling (* (rational timeout) 1000))))
      (when (eq a :eof) (setf (%child-out child) nil) (%close-lock-file out))
      (when (eq b :eof) (setf (%child-err child) nil) (%close-lock-file err))
      (values a b))))

;; If a caller leaves nonlocally there is no result to carry a failed
;; handoff. Keep the wait here until a nonblocking sweep observes exit.
;; LispWorks retains its own wait records without a waiting thread.
(defvar *pending-waits* nil)
#+(or sbcl ccl ecl)
(defvar *pending-lock*
  #+sbcl (sb-thread:make-mutex :name "Han pending waits")
  #+ccl (ccl:make-lock "Han pending waits")
  #+ecl (mp:make-lock :name "Han pending waits"))

(defmacro %with-pending-lock (&body body)
  #+sbcl `(sb-thread:with-mutex (*pending-lock*) ,@body)
  #+ccl `(ccl:with-lock-grabbed (*pending-lock*) ,@body)
  #+ecl `(mp:with-lock (*pending-lock*) ,@body)
  #-(or sbcl ccl ecl) `(progn ,@body))

#-lispworks
(defun %defer-wait (pid)
  (%with-pending-lock (push pid *pending-waits*)))

(defun reap-pending-children ()
  "Poll deferred waits once. Return the number still pending."
  #+lispworks 0
  #-lispworks
  (%with-pending-lock
    (setf *pending-waits*
          (delete-if (lambda (pid)
                       (handler-case (not (eq :running (%p-collect-status pid)))
                         (child-process-error () nil)))
                     *pending-waits*))
    (length *pending-waits*)))

#-lispworks
(defun %p-reap (pid)
  ;; The caller has already handed off the wait. Keep it even if the
  ;; waiting thread itself encounters a transient host error.
  (handler-case
      ;; ECL's shared waiter polls every live PID once per sweep.
      #+ecl (eq :running (%p-collect-status pid))
      #-ecl (loop while (eq :running (%p-collect-status pid)) do (sleep 1/20))
    (child-process-error () (%defer-wait pid) #+ecl nil)))

(defun %p-transfer (child start)
  ;; Failure here is *after* exec. Keep the token reachable even for
  ;; callers of START-BACKGROUND-PROGRAM that never saw START-CHILD.
  (unless (handler-case (funcall start) (error () nil))
    (error 'child-process-error :operation :reaper :token child)))

#-lispworks
(defun %handoff-wait (child defer-on-error start)
  (let ((pid (%child-pid child)))
    (handler-case
        (when (eq (%p-observe child) :running)
          (%p-transfer child (lambda () (funcall start (lambda () (%p-reap pid))))))
      (child-process-error (e)
        (cond (defer-on-error (%defer-wait pid))
              ((child-error-token e) (error e))
              ;; Even a failed status observation leaves a wait owner.
              (t (error 'child-process-error :operation (child-error-operation e)
                                             :errno (child-error-errno e) :token child)))))))

(defun %close-child (child defer-on-error start)
  #+lispworks (declare (ignore defer-on-error start))
  (check-type child %child)
  (unless (%child-closed child)
    (unwind-protect
         (progn
           #-lispworks (%handoff-wait child defer-on-error start)
           (setf (%child-closed child) t))
      (when (%child-out child) (%close-lock-file (%child-out child)))
      (when (%child-err child) (%close-lock-file (%child-err child)))
      (setf (%child-out child) nil (%child-err child) nil)))
  nil)

(defun close-child (child &key defer-on-error)
  "Close local pipes without signalling. Optionally retain a failed wait in the host."
  (%close-child child defer-on-error #-lispworks #'%p-start-reaper #+lispworks nil))

(defun %p-text-p (s)
  (and (stringp s) (not (find (code-char 0) s)) (every #'char-unicode-scalar s)))

(defun %p-validate-environment (mode pairs)
  (check-type mode (member :inherit :merge :replace))
  (when (and (eq mode :inherit) pairs) (%child-error :unexpected-environment))
  (let ((seen (make-hash-table :test 'equal)))
    (dolist (pair pairs)
      (unless (and (consp pair) (%p-text-p (car pair)) (plusp (length (car pair)))
                   (not (find #\= (car pair))) (%p-text-p (cdr pair)))
        (%child-error :invalid-environment))
      (when (gethash (car pair) seen) (%child-error :duplicate-key))
      (setf (gethash (car pair) seen) t))))

(defun start-child (command &key directory (environment-mode :inherit) environment
                              (input :null) (output :pipe) (error-output :pipe) new-session)
  "Start an absolute program with literal argv. Return an owned token and diagnostic PID."
  (check-type command cons)
  (check-type input (member :null :inherit))
  (check-type output (member :null :pipe :inherit))
  (check-type error-output (member :null :pipe :inherit))
  (%p-validate-environment environment-mode environment)
  (reap-pending-children)
  (let ((program (native-namestring (first command))))
    (unless (and (char= (char program 0) #\/)
                 (every #'%p-text-p (rest command)))
      (%child-error :invalid-command))
    (let ((child (make-instance '%child)))
      (%p-launch child (cons program (rest command))
                 (when directory (native-namestring directory))
                 environment-mode environment (list input output error-output) new-session)
      (values child (%child-pid child)))))
