(defpackage :han.host
  (:use :cl)
  (:export
   :help
   :version

   ;; condition
   :unsupported-host-function
   :file-lock-error
   :file-lock-timeout
   :file-lock-error-path
   :file-lock-error-operation
   :file-lock-error-errno
   :atomic-replacement-error
   :atomic-replacement-error-reason

   ;; parameters
   :*supported-implementations*

   ;; common functions
	   :argv
	   :getenv
	   :quit
	   :prepare-runtime-io
	   :configure-runtime-io
	   :standard-input-terminal-p
	   :standard-error-terminal-p
	   :current-process-id
	   :working-directory-pathname
	   :pathname-directory-list
	   :current-user
	   :home-directory
	   :find-executable
	   :shell-command-argv
	   :unicode-scalar-char
	   :char-unicode-scalar
	   :with-open-utf8-file
	   :append-utf8-line
   :native-namestring
   :with-cli-error-boundary
	   :atomic-replace-file
	   :call-with-exclusive-file-lock
	   :cwd
	   :file-exists-p
	   :directory-exists-p
	   :directory-files
	   :subdirectories
	   :copy-file
	   :delete-directory-tree
   :delete-directory-tree-checked
	   :temporary-directory
	   :escape-sh-token
	   :with-character-output-to-string

	   ;; process handle
   :host-process
   :make-host-process
   :host-process-backend
   :host-process-native-handle
   :host-process-pid
   :host-process-input-stream
   :host-process-output-stream
   :host-process-error-stream

	   ;; process api
	   :run-program
	   :run-program-sync
	   :process-status
	   :process-exit-code
	   :process-wait
   :process-close

   ;; Verified file operations, identities and system services
   :standard-output-terminal-p
   :user-id
   :secure-random-bytes
   :file-info
   :read-regular-file-octets
   :write-file-octets-exclusive
   :write-file-octets-atomically
   :create-directory
   :make-private-directory
   :set-file-permissions
   :file-operation-error
   :file-operation-error-operation
   :file-operation-error-errno

   ;; Owned POSIX children. Legacy host-process handles stay separate.
   :child-process-error
   :child-error-operation
   :child-error-errno
   :child-error-token
   :monotonic-time
   :start-child
   :child-status
   :read-child-events
   :terminate-child
   :close-child
   :reap-pending-children))

(in-package :han.host)

(defun %get-help-string ()
  "han.host v0.5.0

Purpose:
  Adapt process, file and system operations to SBCL, LispWorks, ECL and CCL.
  Use han.process for bounded output and automatic child cleanup.

Common usage:
  (han.host:delete-directory-tree-checked private-directory)
  (han.host:native-namestring pathname)
  (han.host:with-cli-error-boundary (\"[ERROR]\") (main))
  (han.host:argv)
	  (han.host:getenv \"HOME\")
	  (han.host:cwd)
	  (han.host:working-directory-pathname)
	  (han.host:find-executable \"sh\")
	  (han.host:with-open-utf8-file (in path) (read-line in))
	  (han.host:quit 0)
	  (han.host:prepare-runtime-io)
	  (han.host:configure-runtime-io)
	  (han.host:standard-input-terminal-p)
	  (han.host:standard-error-terminal-p)
	  (han.host:current-process-id)
	  (han.host:append-utf8-line path line)
	  (han.host:atomic-replace-file staged-name target-name)
	  (han.host:call-with-exclusive-file-lock lock-path function :timeout 5)
	  (han.host:file-exists-p path)
	  (han.host:escape-sh-token token)
	  (han.host:run-program \"/bin/sh\" :arguments '(\"-c\" \"echo hi\"))
	  (han.host:run-program-sync '(\"git\" \"status\") :output :string)

Terminal query:
  standard-error-terminal-p  true only when process stderr (fd 2) is a terminal
  This read-only query does not inspect a rebound *error-output*, read stdin,
  or start a subprocess. A non-terminal or closed stderr returns NIL.

Process API:
	  append-utf8-line    append UTF-8 bytes and one newline
	  call-with-exclusive-file-lock  serialize cooperating processes on one lock file
	  run-program          start a child process
	  run-program-sync     run a command and wait for output/status
	  process-wait         wait for process completion
  process-exit-code    read process exit code
  process-status       read implementation-specific status
  process-close        close process streams/resources

Process handle accessors:
  host-process-pid
  host-process-input-stream
  host-process-output-stream
  host-process-error-stream

Note:
  Prefer han.os for higher-level shell helpers. Use han.host when you need
  implementation-level process control.
")

(defun help (&optional (stream *standard-output*))
  (let ((text (%get-help-string)))
    (when stream
      (write-string text stream))
    text))

(defun version (&optional (stream *standard-output*))
  (let ((version "0.5.0"))
    (when stream
      (format stream "han.host v~A~%" version))
    version))
