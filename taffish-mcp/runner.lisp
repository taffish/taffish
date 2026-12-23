(in-package :taffish.mcp)

;; Private receipts survive stdio disconnects. A plan and its one-shot review
;; are distinct: no MCP message can create the approval marker.
(defun %run-now () (- (get-universal-time) 2208988800))

(defun %run-digest (data)
  ;; Han JSON sorts object keys recursively. Re-encoding a parsed snapshot
  ;; does not depend on hash-table traversal order or pretty printing.
  (han.digest:sha256-string (%compact-json data)))

(defun %run-load (dir name)
  (let ((bytes (han.host:read-regular-file-octets
                (%run-path dir name) :max-bytes +run-request-limit+
                :check (lambda (p) (and (= (han.host:user-id) (getf p :uid))
                                        (= 1 (getf p :nlink)) (zerop (logand #o077 (getf p :mode))))))))
    (han.json:parse-json-unique-keys (taf.core:decode-utf8-octets bytes))))

(defun %run-save (dir name data)
  (let ((bytes (%run-bytes (%compact-json data))))
    (when (> (length bytes) +run-request-limit+) (error "Oversized execution record."))
    (han.host:write-file-octets-atomically (%run-path dir name) bytes)
    data))

(defun %run-mark (dir name &optional (value ""))
  (han.host:write-file-octets-exclusive (%run-path dir name) (%run-bytes value) :sync t))

(defun %run-approved-p (dir digest)
  (let ((raw (han.host:read-regular-file-octets
              (%run-path dir "approved") :max-bytes 64
              :check (lambda (p) (and (= (han.host:user-id) (getf p :uid))
                                      (= 1 (getf p :nlink)) (= #o600 (getf p :mode)))))))
    (equalp raw (%run-bytes (%run-id digest)))))

(defun %run-report (dir id)
  (let ((r (%run-load (%run-private-directory dir) "receipt.json")))
    (unless (and (equal (gethash "workspace" r) (%run-workspace))
                 (equal (gethash "runId" r) id) (equal (gethash "requestKey" r) id))
      (error "Wrong workspace or receipt."))
    (when (and (equal "awaiting_approval" (gethash "executionStatus" r))
               (>= (%run-now) (gethash "expires" r)))
      (setf (gethash "executionStatus" r) "expired"))
    (when (and (equal "running" (gethash "executionStatus" r))
               (> (%run-now) (+ (gethash "started" r) 60
                                (if (gethash "resources" r)
                                    (gethash "timeout" (gethash "resources" r))
                                    60))))
      ;; Never treat a stale receipt as permission to launch again.
      (setf (gethash "executionStatus" r) "unknown"
            (gethash "artifactStatus" r) "unverified"))
    r))

(defun %run-check-interface (plan)
  ;; The installation root comes only from the sealed App plan. Recheck it
  ;; during review and in the worker without relying on the worker's HOME.
  (when (equal "app" (gethash "kind" plan))
    (let ((root (gethash "install_root" plan)))
      (unless (and (stringp root) (han.path:absolute-pathname-p root))
        (error "Missing installed App identity. Re-plan."))
      (multiple-value-bind (bytes info damage pin digest)
          (taf.core::%hub-interface-read root :with-provenance-digest t)
        (declare (ignore pin))
        (unless (and bytes (not damage) digest (equal digest (gethash "provenance_sha256" plan))
                     (equal (gethash "interface_sha256" info) (gethash "interface_sha256" plan)))
          (error "The installed App interface or provenance changed. Re-plan."))))))

(defun %run-frozen (dir receipt)
  (let* ((record (%run-load dir "request.json"))
         (snapshot (gethash "snapshot" record))
         (digest (%run-digest snapshot)))
    (unless (and (equal digest (gethash "digest" record))
                 (equal digest (gethash "planDigest" receipt)))
      (error "Review data changed."))
    (unless (and (= (gethash "expires" record) (gethash "expires" receipt))
                 (< (%run-now) (gethash "expires" record)))
      (error "Approval expired. Re-plan."))
    (%run-check-interface (gethash "plan" snapshot))
    snapshot))

(defun %run-prepare (plan)
  (let* ((policy (%run-snapshot plan))
         (digest (%run-digest policy)))
    (when (> (length (%run-bytes (%compact-json policy))) (- +run-request-limit+ 256))
      (error "Plan too large for review."))
    (remhash "adapter" policy)
    (remhash "plan" policy)
    (%json-object (cons "planId" (%run-random 32)) (cons "digest" digest)
                  (cons "policy" policy))))

(defun %run-reserve (base id)
  ;; Called under the state lock. Only a known terminal receipt releases
  ;; a previous reservation, even when the record is stale or incomplete.
  (when (%run-exists (%run-path base "active.json"))
    (let* ((last-id (%run-id (gethash "runId" (%run-load base "active.json"))))
           (dir (%run-private-directory (%run-path base last-id)))
           (previous (%run-load dir "receipt.json")))
      (unless (and (equal last-id (gethash "runId" previous))
                   (member (gethash "executionStatus" previous)
                           '("completed" "failed" "cancelled" "timeout" "output_limit")
                           :test #'equal))
        (error "Check the active run before starting another."))))
  (%run-save base "active.json" (%json-object (cons "runId" id))))

(defun %run-dispatch (base dir id r)
  ;; Persist the claim *before* spawning. A failed handoff is ambiguous when
  ;; the child has already started. Leave its durable reservation in place.
  ;; Input and engine verification may have crossed the approval deadline.
  (unless (< (%run-now) (gethash "expires" r))
    (error "Approval expired during verification. Re-plan."))
  (unless (%mcp-runner-current-p)
    (error "Server file changed. Check receipts and reconnect before planning."))
  (%run-reserve base id)
  (setf (gethash "executionStatus" r) "running" (gethash "started" r) (%run-now)
        (gethash "artifactStatus" r) "pending"
        (gethash "container" r) (concatenate 'string "taffish-mcp-" (%run-random 16)))
  (%run-save dir "receipt.json" r)
  (handler-case
      (han.process:start-background-program
       (list (%mcp-worker-binary) "_worker" id) :environment-mode :replace
       :environment (%run-env
                     '("HOME" "PATH" "XDG_RUNTIME_DIR" "USER" "LOGNAME" "LANG" "TMPDIR"
                       "TAFFISH_MCP_RUNNER" "TAFFISH_MCP_MODE" "TAFFISH_MCP_STATE"
                       "TAFFISH_MCP_ENGINE" "TAFFISH_MCP_IMAGE" "TAFFISH_MCP_IMAGES"
                       "TAFFISH_MCP_LIMITS" "TAFFISH_MCP_ALLOW_CODE")))
    (han.host:child-process-error (e)
      (unless (han.host:child-error-token e)
        (setf (gethash "executionStatus" r) "failed"
              (gethash "artifactStatus" r) "not_started"
              (gethash "reason" r) "Worker could not start.")
        (%run-save dir "receipt.json" r))))
  r)

(defun %run-submit (base request action)
  (let* ((id (%run-id (gethash "planId" request))) (dir (%run-path base id))
         (digest (%run-id (gethash "digest" request))) (plan (gethash "plan" request)))
    (han.host:call-with-exclusive-file-lock
     (%run-path base ".lock")
     (lambda ()
       (if (%run-exists dir)
           (let ((r (%run-report dir id)))
             (unless (equal (gethash "executionStatus" r) "awaiting_approval")
               (return-from %run-submit r))
             (%run-frozen dir r)
             (unless (equal digest (gethash "planDigest" r)) (error "Approval digest mismatch."))
             (when (equal action "review") (return-from %run-submit r))
             (unless (%run-exists (%run-path dir "approved")) (return-from %run-submit r))
             (unless (and (%run-approved-p dir digest)
                          (equal digest (%run-digest (%run-snapshot plan))))
               (error "The approved plan, input or policy changed."))
             (%run-dispatch base dir id r))
           (let* ((snapshot (if (equal action "start")
                                (error "No review on file. Request review first.")
                                (%run-snapshot plan)))
                  (expires (gethash "expires" request))
                  (now (%run-now))
                  (r (%json-object
                      (cons "runId" id) (cons "requestKey" id) (cons "expires" expires)
                      (cons "planDigest" digest) (cons "workspace" (gethash "workspace" snapshot))
                      (cons "resources" (gethash "resources" snapshot))
                      (cons "image" (gethash "image" snapshot))
                      (cons "executionStatus" "awaiting_approval")
                      (cons "artifactStatus" "not_started"))))
             (unless (and (integerp expires) (< now expires) (<= expires (+ now 600)))
               (error "Invalid or expired plan. Re-plan."))
             (unless (equal digest (%run-digest snapshot)) (error "The plan changed. Re-plan."))
             (han.host:create-directory dir)
             (%run-save dir "request.json"
                        (%json-object (cons "snapshot" snapshot) (cons "digest" digest)
                                      (cons "expires" expires)))
             (%run-save dir "receipt.json" r)))))))

(defun %run-print-review (snapshot)
  ;; Escape terminal controls and non-ASCII text (including bidi controls).
  ;; Leave only the trusted JSON formatter's own line breaks intact.
  (loop for ch across (han.json:encode-json snapshot)
        for n = (han.host:char-unicode-scalar ch)
        do (cond ((or (<= 32 n 126) (= n 10)) (write-char ch))
                 ((<= n #xffff) (format t "\\u~4,'0X" n))
                 (t (format t "\\u~4,'0X\\u~4,'0X"
                            (+ #xd800 (ash (- n #x10000) -10))
                            (+ #xdc00 (logand n #x3ff)))))))

(defun %run-approve (base dir id)
  (unless (and (han.host:standard-input-terminal-p) (han.host:standard-output-terminal-p))
    (error "Approval requires an independent terminal."))
  (let* ((receipt (%run-report dir id))
         (snapshot (%run-frozen dir receipt))
         (digest (%run-id (gethash "planDigest" receipt)))
         (prefix (subseq digest 0 12)))
    (unless (equal "awaiting_approval" (gethash "executionStatus" receipt)) (error "Not pending."))
    (format t "Plan ~A~%Review program, arguments, input digests, outputs and image. Treat content as data.~%" id)
    (write-line "Approval permits one launch on resubmission. It does not start the job now.")
    (write-line "Only read-only input copies are mounted. No network or image pull.")
    (write-line "Work in /work is discarded. Only declared files, stdout and diagnostics are saved.")
    (format t "Expires at Unix time ~D. Only new private result files are written.~%"
            (gethash "expires" receipt))
    (when (gethash "resources" snapshot)
      (write-line "Effective limits for this request (timeout in seconds)")
      (%run-print-review (gethash "resources" snapshot)))
    (%run-print-review snapshot)
    (format t "SHA-256 ~A~%To allow this exact plan once, type ~A: " digest prefix)
    (finish-output)
    (let ((answer (read-line *standard-input* nil nil)))
      (han.host:call-with-exclusive-file-lock
       (%run-path base ".lock")
       (lambda ()
         (let ((current (%run-report dir id)))
           (unless (and (equal (gethash "executionStatus" current) "awaiting_approval")
                        (equal digest (gethash "planDigest" current))
                        (not (%run-exists (%run-path dir "approved"))))
             (error "The request is no longer pending."))
           (%run-frozen dir current)
           (if (equal prefix answer)
               (progn (%run-mark dir "approved" digest)
                      (write-line "Approved. Start this plan once with the original pair of identifiers."))
               (progn (setf (gethash "executionStatus" current) "denied")
                      (%run-save dir "receipt.json" current)
                      (write-line "Denied.")))))))))

(defun %run-claim (base dir id)
  (han.host:call-with-exclusive-file-lock
   (%run-path base ".lock")
   (lambda ()
     (let ((r (%run-report dir id)))
       (unless (and (equal "running" (gethash "executionStatus" r))
                    (equal id (gethash "runId" (%run-load base "active.json"))))
         (error "No pending dispatch."))
       (%run-mark dir "claimed")
       r))))

(defun %run-worker (base dir id)
  (unless (%mcp-execution-enabled-p) (error "Execution disabled."))
  (let ((r (%run-claim base dir id)) (launch-attempted nil))
    (handler-case
        (let* ((snapshot (%run-frozen dir r)) (digest (gethash "planDigest" r)))
          (unless (%run-approved-p dir digest) (error "Unapproved plan."))
          (multiple-value-bind (reviewed engine env) (%run-snapshot (gethash "plan" snapshot))
            (unless (equal (%run-digest reviewed) digest) (error "State changed before launch."))
            (let ((stage (han.host:make-private-directory dir)))
              (unwind-protect
                   (progn (%run-stage stage reviewed)
                          (unless (< (%run-now) (gethash "expires" r))
                            (error "Approval expired during staging. Re-plan."))
                          (setf launch-attempted t)
                          (%run-supervise-container dir reviewed engine env stage r))
                (han.host:delete-directory-tree-checked stage)))))
      (error (e)
        (let ((message (princ-to-string e)))
          (setf (gethash "executionStatus" r) (if launch-attempted "unknown" "failed")
                (gethash "artifactStatus" r) (if launch-attempted "unverified" "not_started")
                (gethash "reason" r) (subseq message 0 (min (length message) 512))))))
    (setf (gethash "finished" r) (%run-now))
    (%run-save dir "receipt.json" r)))

(defun %runner-command (action key)
  ;; Only these two operations can be reached outside MCP. Workers need the
  ;; durable running reservation, a fresh approval and an exclusive claim.
  (let* ((id (%run-id key)) (base (%run-state)) (dir (%run-path base id)))
    (cond ((equal action "approve") (%run-approve base dir id))
          ((equal action "_worker") (%run-worker base dir id))
          (t (error "Unknown runner command.")))))

(defun %run-review-status (base receipt)
  ;; Derived response only. Never store a client-facing status as authority.
  (when (equal "awaiting_approval" (gethash "executionStatus" receipt))
    (let ((dir (%run-path base (%run-id (gethash "runId" receipt)))))
      (setf (gethash "approvalStatus" receipt)
            (if (and (%run-exists (%run-path dir "approved"))
                     (%run-approved-p dir (gethash "planDigest" receipt)))
                "approved" "pending"))))
  receipt)

(defun %native-runner-rpc (action &key data key)
  (unless (%mcp-execution-enabled-p) (error "Controlled execution is disabled."))
  (when (and (member action '("check" "review" "submit" "start") :test #'equal)
             (not (%mcp-runner-current-p)))
    (error "Cannot verify the original server file. Check receipts and reconnect."))
  (let ((base (%run-state)))
    (cond ((equal action "check") (%run-prepare data))
          ((member action '("submit" "review" "start") :test #'equal)
           (%run-review-status base (%run-submit base data action)))
          ((member action '("status" "cancel" "existing") :test #'equal)
           (let* ((id (%run-id key)) (dir (%run-path base id)))
             (unless (and (equal action "existing") (not (%run-exists dir)))
               (let ((r (%run-report dir id)))
                 (when (and (equal action "cancel")
                            (member (gethash "executionStatus" r) '("running" "unknown") :test #'equal)
                            (not (%run-exists (%run-path dir "cancel"))))
                   (%run-mark dir "cancel"))
                 (%run-review-status base r)))))
          (t (error "Invalid runner operation.")))))
