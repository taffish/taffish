(in-package :taffish.mcp)

;; Fixed script executed only *inside* the selected image. No values or
;; fragments supplied by a client are interpolated into this driver.
(defparameter *run-container-driver*
  "set -eu
for file in /job/data/*; do
    [ -f \"$file\" ] && ln -s \"$file\" \"./${file##*/}\"
done
rc=0
/bin/sh /job/program </job/stdin >.stdout || rc=$?
printf '%s\\n' \"$rc\"
for file in .stdout \"$@\"; do
    if [ -f \"$file\" ] && [ ! -L \"$file\" ]; then
        wc -c <\"$file\"
        cat \"$file\"
    else
        printf '%s\\n' -1
    fi
done
")

(defun %run-exists (path)
  ;; Only ENOENT means absent on both supported POSIX hosts. Never treat an
  ;; unreadable reservation, permission error or broken link as a vacant slot.
  (handler-case (han.host:file-info path)
    (han.host:file-operation-error (e)
      (unless (eql 2 (han.host:file-operation-error-errno e)) (error e)))))

(defun %run-stage (dir snapshot)
  (let* ((plan (gethash "plan" snapshot))
         (files (gethash "inputs" snapshot))
         (data (%run-path dir "data"))
         (stdin (%run-bytes "")))
    (han.host:create-directory data :mode #o755)
    (flet ((stage (parent name octets)
             (han.host:write-file-octets-exclusive (%run-path parent name) octets :mode #o444)))
      (%run-map-inputs
       (gethash "inputs" plan) (gethash "resources" snapshot)
       (lambda (name raw)
         (unless (equal (han.digest:sha256-octets raw) (gethash name files))
           (error "Input changed after review."))
         (when (equal name (gethash "stdin" plan)) (setf stdin raw))
         (stage data name raw)))
      (stage dir "stdin" stdin)
      (stage dir "program" (%run-bytes (gethash "program" plan)))
      (stage dir "driver" (%run-bytes *run-container-driver*)))
    ;; Only the mount point inside the private 0700 run folder is traversable.
    (han.host:set-file-permissions dir #o755)))

(defun %run-command (engine dir snapshot name)
  (let ((limits (gethash "resources" snapshot)))
    (append engine
            (list "run" "--pull=never" "--rm" "--name" name
                  "--network=none" "--read-only" "--cap-drop=ALL"
                  "--security-opt=no-new-privileges" "--user=65534:65534"
                  (format nil "--pids-limit=~D" (gethash "pids" limits))
                  (format nil "--memory=~Dm" (gethash "memoryMiB" limits))
                  (format nil "--cpus=~D" (gethash "cpus" limits))
                  "--tmpfs=/tmp:rw,noexec,nosuid,nodev,size=16m,mode=1777"
                  (format nil "--tmpfs=/work:rw,noexec,nosuid,nodev,size=~Dm,mode=1777"
                          (gethash "scratchMiB" limits))
                  "--workdir=/work" "--mount"
                  (concatenate 'string "type=bind,src=" (string-right-trim "/" dir)
                               ",dst=/job,readonly")
                  "--entrypoint=/bin/sh" (gethash "image" snapshot) "/job/driver")
            (coerce (gethash "outputs" (gethash "plan" snapshot)) 'list))))

(defun %run-parse-frames (data outputs &optional (limit +run-limit+))
  ;; The frames are binary. A newline in an artifact is data, not a separator.
  ;; Validate the entire response before creating a results directory.
  (when (> (length data) limit) (error "Framed output exceeds the approved limit."))
  (let ((pos 0) (files nil) (missing nil))
    (labels ((number ()
               (let ((end (position 10 data :start pos :end (min (length data) (+ pos 24)))))
                 (unless end (error "Incomplete output frame."))
                 (prog1 (parse-integer (map 'string #'code-char (subseq data pos end)))
                   (setf pos (1+ end))))))
      (let ((code (number)))
        (unless (<= 0 code 255) (error "Invalid program status."))
        (dolist (name (cons ".stdout" (coerce outputs 'list)))
          (let ((size (number)))
            (cond ((= size -1) (push name missing))
                  ((or (not (<= 0 size limit)) (> (+ pos size) (length data)))
                   (error "Invalid or truncated artifact."))
                  (t (push (cons name (subseq data pos (+ pos size))) files)
                     (incf pos size)))))
        (unless (= pos (length data)) (error "Unexpected trailing output."))
        (values code (nreverse files) (coerce (nreverse missing) 'vector))))))

(defun %run-collect (folder outputs data receipt limit)
  (multiple-value-bind (code files missing) (%run-parse-frames data outputs limit)
    (let ((results (%run-path folder "results")) (artifacts nil))
      (han.host:create-directory results)
      (loop for (name . body) in files
            do (han.host:write-file-octets-exclusive (%run-path results name) body)
               (push (%json-object (cons "name" name) (cons "bytes" (length body))
                                   (cons "sha256" (han.digest:sha256-octets body))) artifacts))
      (setf (gethash "executionStatus" receipt) (if (zerop code) "completed" "failed")
            (gethash "exitCode" receipt) code
            (gethash "artifactStatus" receipt)
            (cond ((plusp code) "partial") ((plusp (length missing)) "missing") (t "collected"))
            (gethash "missing" receipt) missing
            (gethash "artifacts" receipt) (coerce (nreverse artifacts) 'vector)
            (gethash "resultDirectory" receipt) results))))

(defun %run-cleanup (engine env name)
  ;; Reaping the CLI process proves nothing about the container. Reuse the
  ;; *same* pinned endpoint. An unconfirmed cleanup leaves the slot occupied.
  (ignore-errors (%run-supervised (append engine (list "rm" "-f" name)) env))
  (let ((r (%run-supervised
            (append engine (list "ps" "-a" "--filter" (concatenate 'string "name=" name)
                                 "--format" "{{.Names}}")) env)))
    (and (%run-command-ok-p r) (zerop (length (han.process:result-stdout r))))))

(defun %run-supervise-container (folder snapshot engine env dir receipt)
  (let* ((name (gethash "container" receipt))
         (limit (gethash "maxOutputBytes" snapshot))
         (cancel (%run-path folder "cancel"))
         (stderr (%run-path folder "stderr"))
         (r nil) (removed nil))
    (when (%run-exists cancel)
      (setf (gethash "executionStatus" receipt) "cancelled"
            (gethash "artifactStatus" receipt) "not_started")
      (return-from %run-supervise-container))
    (unwind-protect
         (setf r (%run-supervised (%run-command engine dir snapshot name) env
                                  :timeout (gethash "timeout" snapshot)
                                  :output-limit limit
                                  :cancel-p (lambda () (%run-exists cancel))))
      (unless (and r (%run-command-ok-p r))
        (setf removed (%run-cleanup engine env name))))
    (han.host:write-file-octets-exclusive stderr (han.process:result-stderr r))
    (setf (gethash "stderrPath" receipt) stderr)
    (if (%run-command-ok-p r)
        (%run-collect folder (gethash "outputs" (gethash "plan" snapshot))
                      (han.process:result-stdout r) receipt
                      (- limit (length (han.process:result-stderr r))))
        (setf (gethash "executionStatus" receipt)
              (if (and removed (han.process:result-reaped-p r)
                       (not (han.process:result-cleanup-error r))
                       (not (han.process:result-close-error r)))
                  (case (han.process:result-reason r)
                    (:cancelled "cancelled") (:timeout "timeout") (:output-limit "output_limit")
                    (:completed "failed") (t "unknown"))
                  "unknown")
              (gethash "artifactStatus" receipt) "unverified"
              (gethash "engineExitCode" receipt) (or (han.process:result-code r) :null)))))
