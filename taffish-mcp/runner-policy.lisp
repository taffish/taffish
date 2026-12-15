(in-package :taffish.mcp)

;; A preview may inspect the trusted local engine, but never creates state,
;; pulls an image, starts a container, or reads the MCP transport as stdin.
(defconstant +run-mib+ (* 1024 1024))
(defconstant +run-limit+ (* 8 +run-mib+))
(defconstant +run-request-limit+ (* 4 1024 1024))

;; One source for schema, launch defaults, and validation. The process owner
;; selects ceilings. A request may only lower them, never change the launcher.
(defparameter *run-resource-specs*
  ;; Field             default   min    max
  '(("cpus"                  1     1     16)
    ("memoryMiB"           512    64  16384)
    ("pids"                 64     8    512)
    ("timeout"              60     1   3600)
    ("scratchMiB"           64     1   4096)
    ("maxFiles"             32     1    256)
    ("inputMiB"              8     1     64)
    ("totalInputMiB"        32     1    512)
    ("outputMiB"             8     1     64)))

(defun %run-resource-schema ()
  (let ((props (%json-object)))
    (loop for (key nil low high) in *run-resource-specs*
          do (setf (gethash key props)
                   (%json-object (cons "type" "integer")
                                 (cons "minimum" low) (cons "maximum" high))))
    (%json-object (cons "type" "object") (cons "properties" props)
                  (cons "additionalProperties" nil)
                  (cons "description"
                        "Optional lower limits. Omit to inherit the trusted limits. timeout is in seconds. maxFiles covers inputs and outputs. inputMiB is per file. outputMiB includes diagnostics and framing."))))

(defun %run-limits (&optional (requested (%json-object)) (raw (han.host:getenv "TAFFISH_MCP_LIMITS")))
  (let ((configured (cond ((null raw) (%json-object))
                          ((<= (length raw) 1024)
                           (handler-case (han.json:parse-json-unique-keys raw)
                             (error () (error "Invalid TAFFISH_MCP_LIMITS JSON."))))
                          (t (error "TAFFISH_MCP_LIMITS is too long."))))
        (limits (%json-object)) (ceiling (%json-object)))
    (dolist (obj (list configured requested))
      (unless (han.json:json-object-p obj) (error "Resource limits must be an object."))
      (maphash (lambda (key value)
                 (declare (ignore value))
                 (unless (assoc key *run-resource-specs* :test #'equal)
                   (error "Unknown resource limit: ~A." key))) obj))
    (loop for (key default low high) in *run-resource-specs*
          for cap = (gethash key configured default)
          for value = (gethash key requested cap)
          do (unless (and (integerp cap) (<= low cap high))
               (error "TAFFISH_MCP_LIMITS ~A must be an integer in ~D..~D." key low high))
             (unless (and (integerp value) (<= low value cap))
               (error "Requested ~A must be an integer in ~D..~D." key low cap))
             (setf (gethash key limits) value (gethash key ceiling) cap))
    (values limits ceiling)))

(defun %run-bytes (text)
  ;; Text crossing a binary boundary is UTF-8 without newline translation.
  (let ((bytes (make-array (length text) :element-type '(unsigned-byte 8)
                                         :adjustable t :fill-pointer 0)))
    (loop for ch across text
          for n = (or (han.host:char-unicode-scalar ch) (error "Invalid character."))
          for k = (cond ((< n #x80) 0) ((< n #x800) 1) ((< n #x10000) 2) (t 3))
          do (vector-push-extend (logior (aref #(0 #xc0 #xe0 #xf0) k)
                                          (ash n (* -6 k))) bytes)
             (loop for j downfrom (1- k) to 0
                   do (vector-push-extend (logior #x80 (ldb (byte 6 (* 6 j)) n)) bytes)))
    bytes))

(defun %run-id (value)
  (unless (and (stringp value) (= (length value) 64)
               (every (lambda (c) (find c "0123456789abcdef")) value))
    (error "Invalid request key or SHA-256."))
  value)

(defun %run-random (size)
  (han.digest:octets-to-hex (han.host:secure-random-bytes size)))

(defun %run-path (dir name)
  (concatenate 'string (string-right-trim "/" dir) "/" name))

(defun %run-workspace ()
  (let ((dir (han.host:native-namestring (han.host:working-directory-pathname))))
    (when (equal dir "/") (error "Use a separate workspace."))
    (string-right-trim "/" dir)))

(defun %run-private-directory (path)
  (let ((info (han.host:file-info path)))
    (unless (and (eq :directory (getf info :type)) (= (getf info :uid) (han.host:user-id))
                 (= #o700 (getf info :mode)))
      (error "Provide an existing private state directory owned by you (0700)."))
    path))

(defun %run-state ()
  ;; Require a literal, physical path. Compare identities as well as spellings
  ;; so case-insensitive filesystems cannot hide a state/workspace overlap.
  (let ((base (string-right-trim "/" (or (han.host:getenv "TAFFISH_MCP_STATE") "")))
        (work (%run-workspace)))
    (unless (and (plusp (length base)) (char= #\/ (char base 0))
                 (not (find-if (lambda (c) (or (< (char-code c) 32) (find c ",\""))) base)))
      (error "Set a canonical absolute TAFFISH_MCP_STATE suitable for a bind mount."))
    (labels ((lineage (path)
               (loop for i = 1 then (1+ end)
                     for end = (or (position #\/ path :start i) (length path))
                     for info = (han.host:file-info (subseq path 0 end))
                     unless (and (eq :directory (getf info :type))
                                 (not (member (subseq path i end) '("" "." "..") :test #'equal)))
                       do (error "State and workspace paths must be canonical.")
                     collect (list (getf info :device) (getf info :inode))
                     until (= end (length path)))))
      (let ((a (lineage base)) (b (lineage work)))
        (when (or (member (car (last a)) b :test #'equal)
                  (member (car (last b)) a :test #'equal))
          (error "Keep state and workspace separate."))))
    (%run-private-directory base)))

(defun %run-alphanumeric-p (c)
  (or (char<= #\a c #\z) (char<= #\A c #\Z) (char<= #\0 c #\9)))

(defun %run-simple-name-p (s)
  (and (stringp s) (<= 1 (length s) 128)
       (or (%run-alphanumeric-p (char s 0)) (char= #\_ (char s 0)))
       (every (lambda (c) (or (%run-alphanumeric-p c) (find c "_ .+-"))) s)))

(defun %run-map-inputs (names limits function)
  ;; Bound each read by *both* budgets before allocating or copying bytes.
  ;; Apply precisely the same checks at review time and while staging.
  (let ((per-file (* +run-mib+ (gethash "inputMiB" limits)))
        (remaining (* +run-mib+ (gethash "totalInputMiB" limits))))
    (loop for name across names
          do (unless (%run-simple-name-p name) (error "Expected a simple workspace filename."))
             (let ((data
                     (handler-case
                         (han.host:read-regular-file-octets
                          name :max-bytes (min per-file remaining)
                          :check (lambda (info) (= 1 (getf info :nlink))))
                       (han.host:file-operation-error (e)
                         (unless (eq :size-limit (han.host:file-operation-error-operation e))
                           (error e))
                         (if (< remaining per-file)
                             (error "Total input size exceeds ~D MiB." (gethash "totalInputMiB" limits))
                             (error "Input ~A exceeds ~D MiB." name (gethash "inputMiB" limits)))))))
               (decf remaining (length data))
               (funcall function name data)))))

(defun %run-files (plan &optional (limits (%run-limits)))
  (let ((inputs (gethash "inputs" plan)) (outputs (gethash "outputs" plan))
        (stdin (gethash "stdin" plan :null)) (files (%json-object))
        (count-limit (gethash "maxFiles" limits)))
    (unless (and (han.json:json-array-p inputs) (han.json:json-array-p outputs)
                 (<= (+ (length inputs) (length outputs)) count-limit)
                 (every #'%run-simple-name-p inputs) (every #'%run-simple-name-p outputs)
                 (= (+ (length inputs) (length outputs))
                    (length (remove-duplicates (concatenate 'list inputs outputs)
                                               :test #'string-equal))))
      (error "Use at most ~D distinct simple input and output filenames." count-limit))
    (unless (or (eq stdin :null) (find stdin inputs :test #'equal))
      (error "stdin must refer to a declared input."))
    (%run-map-inputs inputs limits
                     (lambda (name data) (setf (gethash name files) (han.digest:sha256-octets data))))
    files))

(defun %run-env (names)
  (loop for name in names for value = (han.host:getenv name)
        when value collect (cons name value)))

(defun %run-engine ()
  (let* ((path (or (han.host:getenv "TAFFISH_MCP_ENGINE") ""))
         (slash (position #\/ path :from-end t))
         (name (and slash (subseq path (1+ slash)))))
    (unless (and name (char= #\/ (char path 0))
                 (or (equal name "docker")
                     (and (equal name "podman") (string-equal "Linux" (software-type))))
                 (eq :regular (getf (han.host:file-info path :follow-links t) :type)))
      (error "Set the absolute path to local Docker or Linux Podman."))
    (when (some (lambda (s) (plusp (length (han.host:getenv s))))
                '("DOCKER_HOST" "DOCKER_CONTEXT" "CONTAINER_HOST" "CONTAINER_CONNECTION"))
      (error "Remote engine overrides are not supported."))
    (values (if (equal name "podman") (list path "--remote=false") (list path)) name)))

(defun %run-command-ok-p (r)
  (and (eq :completed (han.process:result-reason r))
       (eq :exited (han.process:result-state r)) (eql 0 (han.process:result-code r))
       (han.process:result-reaped-p r)
       (eq :complete (han.process:result-stdout-status r))
       (eq :complete (han.process:result-stderr-status r))
       (not (han.process:result-cleanup-error r)) (not (han.process:result-close-error r))))

(defun %run-supervised (argv env &key (timeout 12) (output-limit +run-limit+) cancel-p)
  (han.process:run-program-supervised
   argv :input :null :environment-mode :replace :environment env
   :timeout timeout :max-output-bytes output-limit :cancel-p cancel-p))

(defun %run-inspect (argv env)
  (let ((r (%run-supervised argv env)))
    (unless (%run-command-ok-p r)
      (error "Cannot inspect the local engine or image. No pull was attempted."))
    (let ((items (han.json:parse-json-unique-keys
                  (taf.core:decode-utf8-octets (han.process:result-stdout r)))))
      (unless (and (han.json:json-array-p items) (= 1 (length items))
                   (han.json:json-object-p (aref items 0)))
        (error "Expected one engine inspection record."))
      (aref items 0))))

(defun %run-environment (engine name)
  (let ((env (%run-env '("HOME" "PATH" "XDG_RUNTIME_DIR" "USER" "LOGNAME" "LANG" "TMPDIR"))))
    (if (equal name "docker")
        (let* ((info (%run-inspect (append engine '("context" "inspect")) env))
               (socket (gethash "Host" (gethash "docker" (gethash "Endpoints" info)))))
          (unless (and (stringp socket) (eql 0 (search "unix:///" socket)))
            (error "A local Docker socket is required."))
          (values (acons "DOCKER_HOST" socket env) socket))
        (values env :null))))

(defun %run-image-id (s)
  (%run-id (if (and (stringp s) (eql 0 (search "sha256:" s))) (subseq s 7) s)))

(defun %run-image-ids (&optional (fixed (han.host:getenv "TAFFISH_MCP_IMAGE"))
                                 (allowed (han.host:getenv "TAFFISH_MCP_IMAGES")))
  ;; The legacy pin doubles as an explicit default for code without a tag.
  ;; A list never supplies a default, even if it contains a single ID.
  (cond ((and fixed allowed) (error "Set TAFFISH_MCP_IMAGE or TAFFISH_MCP_IMAGES, not both."))
        (fixed (values (list (%run-image-id fixed)) t))
        ((not allowed) (error "Configure approved local image IDs."))
        (t
         (unless (<= 64 (length allowed) (* 64 72))
           (error "TAFFISH_MCP_IMAGES requires 1 to 64 full image IDs."))
         (let ((ids
                 (loop for start = 0 then (1+ end)
                       for end = (position #\, allowed :start start)
                       collect (%run-image-id (subseq allowed start end))
                       while end)))
           (unless (and (<= (length ids) 64)
                        (= (length ids) (length (remove-duplicates ids :test #'equal))))
             (error "TAFFISH_MCP_IMAGES requires 1 to 64 distinct image IDs."))
           (values ids nil)))))

(defun %run-check-image (info ids declared-p)
  (let* ((id (%run-image-id (or (gethash "Id" info) (gethash "ID" info))))
         (config (gethash "Config" info)))
    (unless (member id ids :test #'equal)
      (error "Selected local image is outside the configured image policy."))
    (unless (han.json:json-object-p config)
      (error "Cannot verify the local image configuration."))
    (let ((entry (gethash "Entrypoint" config :null))
          (volumes (gethash "Volumes" config :null)))
      (unless (or (not declared-p) (eq entry :null)
                  (and (han.json:json-array-p entry) (zerop (length entry))))
        (error "Cannot replace an App image entrypoint transparently."))
      (unless (or (eq volumes :null)
                  (and (hash-table-p volumes) (zerop (hash-table-count volumes))))
        (error "Implicit image volumes are not permitted.")))
    id))

(defun %run-inspect-image-id (engine env id)
  ;; Preliminary local check only. Planning must also resolve the actual
  ;; declaration and verify that the driver preserves its entrypoint.
  (let ((full (%run-image-id id)))
    (%run-check-image (%run-inspect (append engine (list "image" "inspect" full)) env)
                      (list full) nil)))

(defun %run-image (engine env reference)
  (multiple-value-bind (ids fixed) (%run-image-ids)
    (let ((id (cond ((eq reference :null)
                     (unless fixed (error "Undeclared images require a fixed TAFFISH_MCP_IMAGE."))
                     (%run-inspect-image-id engine env (first ids)))
                    (t
                     (unless (and (stringp reference) (<= 1 (length reference) 256)
                                  (%run-alphanumeric-p (char reference 0))
                                  (every (lambda (c) (or (%run-alphanumeric-p c)
                                                         (find c "_./:@-"))) reference))
                       (error "Invalid OCI image reference."))
                     (%run-check-image
                      (%run-inspect (append engine (list "image" "inspect" reference)) env)
                      ids t)))))
      (values id (%json-object (cons "fixed" fixed)
                               (cons "ids" (coerce (sort ids #'string<) 'vector)))))))

(defun %run-snapshot (plan)
  (let ((kind (gethash "kind" plan)) (app (gethash "app_kind" plan))
        (ref (gethash "image" plan :null)) (backend (gethash "backend" plan :null))
        (commit (gethash "commit" plan)) (program (gethash "program" plan))
        (allow-code (equal (han.host:getenv "TAFFISH_MCP_ALLOW_CODE") "1")))
    (unless (or (member kind '("file" "project") :test #'equal)
                (and (equal kind "app") (member app '("tool" "flow") :test #'equal)))
      (error "Unknown invocation kind."))
    (unless (or (and (equal kind "app") (equal app "tool")
                     (stringp commit) (plusp (length commit)) (stringp ref))
                allow-code)
      (error "Local code execution is disabled."))
    (unless (and (stringp program) (not (find (code-char 0) program))
                 (<= (length program) #x100000) (<= (length (%run-bytes program)) #x100000))
      (error "Invalid or oversized compiled program."))
    ;; Recompute in the worker as well. Changing a ceiling or the image policy
    ;; invalidates the snapshot even when this request used only a subset.
    (multiple-value-bind (limits ceiling) (%run-limits (gethash "resources" plan))
      (multiple-value-bind (engine name) (%run-engine)
        (unless (member backend (list :null "container" name) :test #'equal)
          (error "Container backend differs from the requested backend."))
        (multiple-value-bind (env socket) (%run-environment engine name)
          (multiple-value-bind (image policy) (%run-image engine env ref)
            (let ((hash (han.digest:sha256-string (%compact-json (vector ceiling policy allow-code)))))
              (values (%json-object
                       (cons "plan" plan) (cons "workspace" (%run-workspace))
                       (cons "engine" (first engine)) (cons "socket" socket)
                       (cons "image" image) (cons "policySha256" hash)
                       (cons "adapter" (han.digest:sha256-file (%mcp-worker-binary)))
                       (cons "inputs" (%run-files plan limits)) (cons "resources" limits)
                       (cons "timeout" (gethash "timeout" limits)) (cons "network" "none")
                       (cons "maxOutputBytes" (* +run-mib+ (gethash "outputMiB" limits))))
                      engine env))))))))
