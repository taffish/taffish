(in-package :han.test)

(deftest test-taf-project-publish-progress-keeps-query-policy ()
  (let ((original (symbol-function 'taf.core::%publish-run-program))
        (calls 0)
        (taf.core::*publish-query-attempts* 3)
        (taf.core::*publish-query-delay-seconds* 0))
    (unwind-protect
         (progn
           (setf (symbol-function 'taf.core::%publish-run-program)
                 (lambda (&rest args)
                   (declare (ignore args))
                   (incf calls)
                   (if (< calls 3) (values "" "connection reset" 128)
                       (values "result" "" 0))))
           (let ((text (%operation-test-display
                        (lambda ()
                          (check-equal '("result" "" 0)
                                       (multiple-value-list
                                        (taf.core::%publish-query-run-program "git" '("status"))))))))
             (check-true (search "2/3" text))
             (check-true (search "3/3" text))
             (check-equal 2 (count #\Newline text)))
           (check-equal 3 calls))
      (setf (symbol-function 'taf.core::%publish-run-program) original))))

(deftest test-taf-project-publish-progress-keeps-reconciliation-policy ()
  (let* ((calls 0)
         (taf.core::*publish-repository-readiness-delays* '(0 0))
         (taf.core::*publish-operation-adapter*
           (lambda (operation context)
             (check-equal :inspect-repository operation)
             (check-equal "v1.0.0-r1" (getf context :tag))
             (incf calls)
             (list :state (if (< calls 3) :missing :matching)))))
    (check-true
     (search "Confirming remote result"
             (%operation-test-display
              (lambda ()
                (check-equal :matching
                             (getf (taf.core::%publish-reconcile-inspection
                                    (list :tag "v1.0.0-r1") :inspect-repository :create-repository)
                                   :state))))))
    (check-equal 3 calls)))

;;;; ============================================================
;;;; taf.core project tests
;;;; ============================================================

(defun %taf-project-signal-error-p (thunk)
  (handler-case
      (progn
        (funcall thunk)
        nil)
    (error () t)))

(defun %taf-project-string-contains-p (string substring)
  (and (stringp string)
       (stringp substring)
       (not (null (search substring string :test #'char=)))))

(defun %taf-project-replace-substring (string old new)
  (let ((pos (search old string :test #'char=)))
    (unless pos
      (error "Substring not found: ~S" old))
    (concatenate 'string
                 (subseq string 0 pos)
                 new
                 (subseq string (+ pos (length old))))))

(defun %taf-project-set-version (project-name version)
  (let* ((path (%taf-project-path project-name "taffish.toml"))
         (toml (han.os:load-string path)))
    (%taf-project-write-string
     path
     (%taf-project-replace-substring
      toml
      "version = \"0.1.0\""
      (format nil "version = \"~A\"" version)))))

(defun %taf-project-build-residue-p (target-dir)
  (some (lambda (path)
          (let ((name (han.path:->namestring path)))
            (or (%taf-project-string-contains-p name "build-tmp-")
                (%taf-project-string-contains-p name "wrapper-tmp-")
                (%taf-project-string-contains-p name "build-backup-")
                (%taf-project-string-contains-p name "wrapper-backup-"))))
        (append (han.path:directory-files target-dir)
                (han.path:subdirectories target-dir))))

(defun %taf-project-realize-smoke (project-name)
  (let* ((path (%taf-project-path project-name "taffish.toml"))
         (toml (han.os:load-string path)))
    (%taf-project-write-string
     path
     (%taf-project-replace-substring
      (%taf-project-replace-substring toml
                                      "exist = [\"TODO\"]"
                                      "exist = [\"sh\"]")
      "test = [\"TODO --help\"]"
      "test = [\"sh -c true\"]"))))

(defmacro %with-taf-project-env ((name value) &body body)
  (let ((old-getenv (gensym "OLD-GETENV"))
        (env-name (gensym "ENV-NAME"))
        (env-value (gensym "ENV-VALUE")))
    `(let ((,old-getenv (symbol-function 'han.host:getenv))
           (,env-name ,name)
           (,env-value ,value))
       (unwind-protect
            (progn
              (setf (symbol-function 'han.host:getenv)
                    (lambda (name)
                      (if (string= name ,env-name)
                          ,env-value
                          (funcall ,old-getenv name))))
              ,@body)
         (setf (symbol-function 'han.host:getenv) ,old-getenv)))))

(defmacro %with-taf-project-available-backends (backends &body body)
  (let ((old-function (gensym "OLD-FUNCTION"))
        (backend-list (gensym "BACKEND-LIST")))
    `(let ((,old-function
             (symbol-function 'taf.core::%get-available-backends))
           (,backend-list ,backends))
       (unwind-protect
            (progn
              (setf (symbol-function 'taf.core::%get-available-backends)
                    (lambda () ,backend-list))
              ,@body)
         (setf (symbol-function 'taf.core::%get-available-backends)
               ,old-function)))))

(defun %taf-project-error-string (thunk)
  (handler-case
      (progn
        (funcall thunk)
        nil)
    (error (condition)
      (princ-to-string condition))))

(defun %taf-project-publish-fake-state (&key repository-p)
  (list :repository-p repository-p
        :repository-readiness-misses 0
        :policy-p nil
        :commit nil
        :branch nil
        :local-tag nil
        :remote-tag nil
        :release-intent nil
        :latest-tag nil
        :operations nil
        :outage-operation nil))

(defun %taf-project-publish-fake-result (state evidence &rest fields)
  (append (list :state state :evidence evidence) fields))

(defun %taf-project-publish-fake-adapter (state &key interrupt-after)
  (setf (getf state :outage-operation) nil)
  (labels ((record (operation)
             (push operation (getf state :operations)))
           (target (context)
             (getf context :target-commit))
           (matching-commit-result (context key label)
             (let ((actual (getf state key))
                   (expected (target context)))
               (cond
                 ((null actual)
                  (%taf-project-publish-fake-result :missing
                                                    (format nil "~A missing" label)))
                 ((or (null expected) (string= actual expected))
                  (%taf-project-publish-fake-result :matching label
                                                    :commit actual))
                 (t
                  (%taf-project-publish-fake-result
                   :conflicting
                   (format nil "~A points to ~A, expected ~A"
                           label actual expected)
                   :actual actual
                   :expected expected)))))
           (interrupt (mutation inspection)
             (when (eql interrupt-after mutation)
               (setf (getf state :outage-operation) inspection)
               (error "injected publish interruption after ~A" mutation)))
           (outage-p (operation)
             (eql operation (getf state :outage-operation))))
    (lambda (operation context)
      (record operation)
      (if (outage-p operation)
          (%taf-project-publish-fake-result
           :unavailable "injected remote inspection outage")
          (case operation
        (:inspect-repository
         (cond
           ((not (getf state :repository-p))
            (%taf-project-publish-fake-result :missing "repository missing"))
           ((plusp (getf state :repository-readiness-misses))
            (decf (getf state :repository-readiness-misses))
            (%taf-project-publish-fake-result
             :missing "repository creation is still propagating"))
           (t
            (%taf-project-publish-fake-result :matching "repository exists"))))
        (:create-repository
         (setf (getf state :repository-p) t)
         (interrupt operation :inspect-repository)
         nil)
        (:inspect-policy
         (if (not (getf context :policy-required-p))
             (%taf-project-publish-fake-result
              :not-applicable "repository policy not requested")
             (if (getf state :policy-p)
                 (%taf-project-publish-fake-result :matching "policy matches")
                 (%taf-project-publish-fake-result :missing "policy missing"))))
        (:create-policy
         (setf (getf state :policy-p) t)
         (interrupt operation :inspect-policy)
         nil)
        (:inspect-commit
         (matching-commit-result context :commit "commit"))
        (:create-commit
         (setf (getf state :commit) "commit-a")
         (interrupt operation :inspect-commit)
         nil)
        (:verify-commit-interface
         (check-equal (getf state :commit) (target context))
         t)
        (:inspect-branch
         (matching-commit-result context :branch "remote branch"))
        (:create-branch
         (setf (getf state :branch) (target context))
         (interrupt operation :inspect-branch)
         nil)
        (:inspect-local-tag
         (matching-commit-result context :local-tag "local tag"))
        (:create-local-tag
         (setf (getf state :local-tag) (target context))
         (interrupt operation :inspect-local-tag)
         nil)
        (:inspect-remote-tag
         (matching-commit-result context :remote-tag "remote tag"))
        (:create-remote-tag
         (setf (getf state :remote-tag) (target context))
         (interrupt operation :inspect-remote-tag)
         nil)
        (:inspect-release
         (cond
           ((not (getf context :release-requested-p))
            (%taf-project-publish-fake-result
             :not-applicable "GitHub Release not requested"))
           ((null (getf state :release-intent))
            (%taf-project-publish-fake-result :missing "GitHub Release missing"))
           ((equal (getf state :release-intent)
                   (list (getf context :release-title)
                         (getf context :release-notes-sha256)
                         (eql (getf context :channel) :pre)))
            (%taf-project-publish-fake-result :matching "GitHub Release matches"))
           (t
            (%taf-project-publish-fake-result
             :conflicting "GitHub Release intent differs"))))
        (:create-release
         (setf (getf state :release-intent)
               (list (getf context :release-title)
                     (getf context :release-notes-sha256)
                     (eql (getf context :channel) :pre)))
         (when (eql (getf context :channel) :latest)
           (setf (getf state :latest-tag) (getf context :tag)))
         (interrupt operation :inspect-release)
         nil)
            (otherwise
             (error "unknown fake publish operation: ~S" operation)))))))

(defun %taf-project-offline-release-plan (root tags &optional (channel :latest))
  ;; Supplying tags alone still lets dry-run inspect a release using gh.
  (let* ((state (%taf-project-publish-fake-state :repository-p t))
         (taf.core::*publish-operation-adapter* (%taf-project-publish-fake-adapter state))
         (result (taf.core:project-publish :start-dir root :dry-run t :release-p t
                                           :channel channel :remote-tags tags :verbose nil)))
    (check-true (member :inspect-release (getf state :operations)))
    (check-false (member :create-release (getf state :operations)))
    result))

(defmacro with-taf-project-publish-fake
    ((project-name state journal-home &key interrupt-after) &body body)
  `(let* ((,state (%taf-project-publish-fake-state))
          (,journal-home (%taf-project-dir "publish-journal-home"))
          (taf.core::*publish-operation-adapter*
            (%taf-project-publish-fake-adapter
             ,state :interrupt-after ,interrupt-after))
          (taf.core::*publish-journal-user-home* ,journal-home))
     (%taf-new-publishable-project ,project-name
                                   '("--version" "1.2.3" "--release" "2"))
     (%taf-project-write-string
      (%taf-project-path ,project-name "release.md")
      "# publish recovery test\n\nDeterministic release notes.\n")
     ,@body))

(defun %taf-project-temp-dir ()
  (let ((name (format nil "taf-project-test-~A/" (gensym "DIR"))))
    (merge-pathnames name (uiop:temporary-directory))))

(defmacro with-taf-project-temp-dir ((dir) &body body)
  `(let ((,dir (%taf-project-temp-dir)))
     (declare (ignorable ,dir))
     (ensure-directories-exist ,dir)
     (unwind-protect
          (uiop:with-current-directory (,dir)
            ,@body)
       (uiop:delete-directory-tree ,dir :validate t :if-does-not-exist :ignore))))

(defun %taf-project-path (&rest parts)
  (apply #'han.path:join-path (han.os:current-directory) parts))

(defun %taf-project-dir (&rest parts)
  (han.path:directory-pathname (apply #'%taf-project-path parts)))

(defun %taf-project-write-string (path string)
  (with-open-file (out path :direction :output
                            :if-exists :supersede
                            :if-does-not-exist :create)
    (format out "~A" string)))

(defun %taf-project-publish-init-git-repository (root)
  (taf.core::%publish-run-git/checked root '("init"))
  (taf.core::%publish-run-git/checked
   root '("config" "user.name" "TAFFISH Test"))
  (taf.core::%publish-run-git/checked
   root '("config" "user.email" "taffish-test@example.invalid"))
  (%taf-project-write-string
   (han.path:join-path root "tracked.txt") "tracked\n")
  (taf.core::%publish-run-git/checked root '("add" "tracked.txt"))
  (taf.core::%publish-run-git/checked root '("commit" "-m" "initial"))
  (taf.core::%publish-head-commit root))

(defun %taf-project-write-bytes (path bytes)
  (with-open-file (out path :direction :output
                            :if-exists :supersede
                            :if-does-not-exist :create
                            :element-type '(unsigned-byte 8))
    (write-sequence bytes out)))

(defun %taf-project-publish-phase (result id)
  (find id (getf result :phases)
        :key (lambda (phase) (getf phase :id))
        :test #'eql))

(defun %taf-project-chmod-executable (path)
  (multiple-value-bind (out err code)
      (han.os:run-shell-command
       (format nil "chmod +x ~A"
               (uiop:escape-sh-token (han.path:->namestring path)))
       :wait t
       :lines nil)
    (declare (ignore out err))
    (check-equal code 0)))

(defun %taf-project-write-current-index (home object)
  (han.json:write-json-file
   (han.path:join-path home "index" "current.json")
   object
   :indent 2))

(defun %taf-project-local-dependency-index (source-root)
  (let ((record (han.json:json-object
                 (cons "name" "dep-tool")
                 (cons "kind" "tool")
                 (cons "version" "0.1.0")
                 (cons "release" 1)
                 (cons "version_id" "0.1.0-r1")
                 (cons "tag" "v0.1.0-r1")
                 (cons "license" "Apache-2.0")
                 (cons "repository_url"
                       "https://github.com/taffish/dep-tool")
                 (cons "repository_slug" "taffish/dep-tool")
                 (cons "command"
                       (han.json:json-object
                        (cons "name" "taf-dep-tool")))
                 (cons "runtime"
                       (han.json:json-object
                        (cons "pipe" t)
                        (cons "command_mode" t)))
                 (cons "paths"
                       (han.json:json-object
                        (cons "main" "src/main.taf")
                        (cons "help" "docs/help.md")))
                 (cons "container" :null)
                 (cons "source"
                       (han.json:json-object
                        (cons "repository" "taffish/dep-tool")
                        (cons "ref" "v0.1.0-r1")
                        (cons "local_path"
                              (han.path:->namestring source-root)))))))
    (han.json:json-object
     (cons "schema_version" "taffish.index/v1")
     (cons "generated_at" "2026-05-07T00:00:00Z")
     (cons "packages"
           (han.json:json-object
            (cons "dep-tool"
                  (han.json:json-object
                   (cons "name" "dep-tool")
                   (cons "latest" "0.1.0-r1")
                   (cons "repository_url"
                         "https://github.com/taffish/dep-tool")
                   (cons "command"
                         (han.json:json-object
                          (cons "name" "taf-dep-tool")))
                   (cons "versions"
                         (han.json:json-object
                          (cons "0.1.0-r1" record)))))))
     (cons "commands"
           (han.json:json-object
            (cons "taf-dep-tool"
                  (han.json:json-object
                   (cons "package" "dep-tool")
                   (cons "version" "0.1.0-r1"))))))))

(defun %check-project-interface-template (name version &optional repository)
  (let* ((document (han.json:read-json-file (%taf-project-path name "docs" "interface.cwl")))
         (app (gethash "taffish:app" document))
         (command (format nil "taf-~A" name)))
    (check-equal "v1.2" (gethash "cwlVersion" document))
    (check-equal "CommandLineTool" (gethash "class" document))
    (check-equal "help-v1" (gethash "taffish:profile" document))
    (check-equal "template" (gethash "taffish:status" document))
    (check-equal "unknown" (gethash "taffish:entryCoverage" document))
    (check-true (plusp (length (gethash "taffish:entryBasis" document))))
    (check-false (gethash "taffish:coverage" document))
    (check-false (gethash "taffish:verification" document))
    (check-equal name (gethash "appName" app))
    (check-equal command (gethash "command" app))
    (check-equal (list command) (coerce (gethash "baseCommand" document) 'list))
    (check-equal version (gethash "version" app))
    (when repository
      (check-equal repository (gethash "repository" app)))))

(deftest test-taf-project-new-default-flow ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "demo-flow" nil)
    (let ((toml (han.os:load-string (%taf-project-path "demo-flow" "taffish.toml")))
          (main (han.os:load-string (%taf-project-path "demo-flow" "src" "main.taf")))
          (license (han.os:load-string (%taf-project-path "demo-flow" "LICENSE")))
          (gitignore (han.os:load-string (%taf-project-path "demo-flow" ".gitignore")))
          (release (han.os:load-string (%taf-project-path "demo-flow" "release.md"))))
      (check-true (probe-file (%taf-project-dir "demo-flow" "target")))
      (check-true (probe-file (%taf-project-path "demo-flow" "target" ".gitkeep")))
      (check-true (probe-file (%taf-project-dir "demo-flow" "docs")))
      (check-true (probe-file (%taf-project-path "demo-flow" "docs" "help.md")))
      (%check-project-interface-template "demo-flow" "0.1.0-r1")
      (check-equal (%taf-project-string-contains-p toml "kind = \"flow\"") t)
      (check-equal (%taf-project-string-contains-p toml "license = \"Apache-2.0\"") t)
      (check-equal (%taf-project-string-contains-p
                    toml
                    "url = \"https://github.com/taffish/demo-flow\"")
                   t)
      (check-equal (%taf-project-string-contains-p toml "command_mode = false") t)
      (check-equal (%taf-project-string-contains-p toml "[smoke]") nil)
      (check-equal (%taf-project-string-contains-p main "<taffish>") t)
      (check-equal (%taf-project-string-contains-p license "Apache License") t)
      (check-equal (%taf-project-string-contains-p license "Version 2.0, January 2004") t)
      (check-equal (%taf-project-string-contains-p license "placeholder") nil)
      (check-true (%taf-project-string-contains-p gitignore "/target/*"))
      (check-true (%taf-project-string-contains-p gitignore "!/target/.gitkeep"))
      (check-equal (%taf-project-string-contains-p gitignore "release.md") t)
      (check-equal (%taf-project-string-contains-p release "# TODO: release summary") t))))

(deftest test-taf-project-new-tool-with-docker ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new
     "demo_docker"
     '("--tool" "--docker" "--version" "1.2.3" "--release" "2"
       "--repo" "https://github.com/taffish/custom-demo-docker"))
    (let ((toml (han.os:load-string (%taf-project-path "demo_docker" "taffish.toml")))
          (main (han.os:load-string (%taf-project-path "demo_docker" "src" "main.taf")))
          (dockerfile (han.os:load-string (%taf-project-path "demo_docker" "docker" "Dockerfile")))
          (workflow (han.os:load-string
                     (%taf-project-path "demo_docker" ".github" "workflows"
                                        "build-image.yml"))))
      (%check-project-interface-template
       "demo_docker" "1.2.3-r2" "https://github.com/taffish/custom-demo-docker")
      (check-equal (%taf-project-string-contains-p toml "kind = \"tool\"") t)
      (check-equal (%taf-project-string-contains-p toml "license = \"Apache-2.0\"") t)
      (check-equal (%taf-project-string-contains-p
                    toml
                    "url = \"https://github.com/taffish/custom-demo-docker\"")
                   t)
      (check-equal (%taf-project-string-contains-p toml "image = \"ghcr.io/taffish/demo-docker:1.2.3-r2\"") t)
      (check-equal (%taf-project-string-contains-p toml "dockerfile = \"docker/Dockerfile\"") t)
      (check-equal (%taf-project-string-contains-p toml "build_platforms = \"linux/amd64,linux/arm64\"") t)
      (check-equal (%taf-project-string-contains-p toml "[smoke]") t)
      (check-equal (%taf-project-string-contains-p toml "backend = \"docker\"") t)
      (check-equal (%taf-project-string-contains-p toml "timeout = 60") t)
      (check-equal (%taf-project-string-contains-p toml "exist = [\"TODO\"]") t)
      (check-equal (%taf-project-string-contains-p toml "test = [\"TODO --help\"]") t)
      (check-equal (%taf-project-string-contains-p main "<taf-app:container:ghcr.io/taffish/demo-docker:1.2.3-r2>") t)
      (check-equal (%taf-project-string-contains-p dockerfile "FROM debian:12-slim") t)
      (check-equal (%taf-project-string-contains-p dockerfile "ENV DEBIAN_FRONTEND=noninteractive") t)
      (check-equal (%taf-project-string-contains-p dockerfile "--no-install-recommends") t)
      (check-equal (%taf-project-string-contains-p dockerfile "build-essential") t)
      (check-equal (%taf-project-string-contains-p dockerfile "rm -rf /var/lib/apt/lists/*") t)
      (check-equal (%taf-project-string-contains-p dockerfile "ENV TAFFISH_NAME=demo_docker") t)
      (check-equal (%taf-project-string-contains-p workflow "actions/checkout@v6") t)
      (check-equal (%taf-project-string-contains-p workflow "docker/setup-buildx-action@v4") t)
      (check-equal (%taf-project-string-contains-p workflow "docker/login-action@v4") t)
      (check-equal (%taf-project-string-contains-p workflow "docker/build-push-action@v7") t)
      (check-equal (%taf-project-string-contains-p workflow "taffish.toml") t)
      (check-equal (%taf-project-string-contains-p workflow "ghcr.io") t)
      (check-equal (%taf-project-string-contains-p workflow "ubuntu-24.04-arm") t)
      (check-equal (%taf-project-string-contains-p workflow "source_ref:") t)
      (check-equal (%taf-project-string-contains-p workflow "platforms:") t)
      (check-equal (%taf-project-string-contains-p workflow "fromJSON(needs.prepare.outputs.matrix)") t)
      (check-equal (%taf-project-string-contains-p workflow "scope=build-${{ matrix.arch }}") t)
      (check-equal (%taf-project-string-contains-p workflow "docker buildx imagetools create") t)
      (check-equal (%taf-project-string-contains-p
                    workflow
                    "org.opencontainers.image.source=https://github.com/${{ github.repository }}")
                   t)
      (check-equal (%taf-project-string-contains-p
                    workflow
                    "GHCR packages are private by default")
                   t)
      (check-equal (%taf-project-string-contains-p workflow "${{ needs.prepare.outputs.image }}") t)
      (check-equal (%taf-project-string-contains-p workflow "docker/setup-qemu-action") nil)
      (check-equal (%taf-project-string-contains-p workflow "continue-on-error: true") nil)
      (check-equal (%taf-project-string-contains-p
                    workflow
                    "publishing amd64-only manifest")
                   nil))))

(deftest test-taf-project-new-stages-interface-and-keeps-build-local ()
  (dolist (kind '("--flow" "--tool"))
    (with-taf-project-temp-dir (dir)
      (taf.core:project-new "staged-app" (list kind))
      (let* ((root (han.path:->namestring (%taf-project-dir "staged-app")))
             (build (taf.core:project-build :start-dir root :verbose nil))
             (command (getf build :command)))
        (taf.core::%publish-run-git/checked root '("init"))
        (taf.core::%publish-run-git/checked root '("add" "-A"))
        (check-equal '("docs/interface.cwl" "target/.gitkeep")
                     (taf.core::%publish-string-lines
                      (taf.core::%publish-run-git/checked
                       root '("ls-files" "--" "docs/interface.cwl" "target/"))))
        (check-true (probe-file (getf command :command-file)))
        (check-true (probe-file (getf command :snapshot-dir)))))))

(deftest test-taf-project-new-workflow-native-matrix-contract ()
  (let ((workflow (taf.core::%make-github-actions-build-image-workflow-string)))
    (dolist (required '("workflow_dispatch:"
                        "source_ref:"
                        "platforms:"
                        "SOURCE_REF: ${{ inputs.source_ref || github.ref }}"
                        "REQUESTED_PLATFORMS: ${{ inputs.platforms || '' }}"
                        "ref: ${{ env.SOURCE_REF }}"
                        "jobs:"
                        "prepare:"
                        "build:"
                        "manifest:"
                        "linux/amd64\": \"ubuntu-24.04"
                        "linux/arm64\": \"ubuntu-24.04-arm"
                        "{label} must be non-empty and unique"
                        "requested platforms are not declared"
                        "source tag"
                        "does not match"
                        "container image tag must be"
                        "source_commit="
                        "taffish-{arch}-{source_commit}"
                        "matrix={json.dumps(matrix"
                        "runs-on: ${{ matrix.runner }}"
                        "ref: ${{ needs.prepare.outputs.source_commit }}"
                        "platforms: ${{ matrix.platform }}"
                        "tags: ${{ matrix.image }}"
                        "cache-from: type=gha,scope=build-${{ matrix.arch }}"
                        "cache-to: type=gha,mode=max,scope=build-${{ matrix.arch }}"
                        "org.opencontainers.image.revision=${{ needs.prepare.outputs.source_commit }}"
                        "group: build-container-image-${{ needs.prepare.outputs.image }}"
                        "queue: max"
                        "docker buildx imagetools inspect"
                        "final manifest is missing declared platforms"
                        "final manifest has unexpected platforms"
                        "architecture == \"unknown\""))
      (check-true (%taf-project-string-contains-p workflow required)))
    (dolist (forbidden '("docker/setup-qemu-action"
                         "continue-on-error: true"
                         "publishing amd64-only manifest"
                         "Build and push amd64 image"
                         "Build and push arm64 image"
                         "signac"))
      (check-false (%taf-project-string-contains-p workflow forbidden)))))

(deftest test-taf-project-new-docker-no-actions ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "demo-no-actions" '("--tool" "--docker" "--no-actions"))
    (let ((toml (han.os:load-string (%taf-project-path "demo-no-actions" "taffish.toml"))))
      (check-equal (%taf-project-string-contains-p toml "dockerfile = \"docker/Dockerfile\"") t)
      (check-equal (%taf-project-string-contains-p toml "build_platforms = \"linux/amd64,linux/arm64\"") t)
      (check-equal (%taf-project-string-contains-p toml "[smoke]") t)
      (check-equal (probe-file (%taf-project-path "demo-no-actions"
                                                  ".github" "workflows"
                                                  "build-image.yml"))
                   nil))))

(deftest test-taf-project-new-invalid-name-error ()
  (check-equal
   (%taf-project-signal-error-p
    (lambda ()
      (taf.core:project-new "-bad" nil)))
   t))

(deftest test-taf-project-new-invalid-repo-error ()
  (with-taf-project-temp-dir (dir)
    (check-equal
     (%taf-project-signal-error-p
      (lambda ()
        (taf.core:project-new "demo-bad-repo"
                              '("--repo" "https://example.com"))))
     t)))

(deftest test-taf-project-new-generic-repository-url ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new
     "demo-gitlab-repo"
     '("--repo" "https://gitlab.example.org/group/demo-gitlab-repo"))
    (let ((project (taf.core:project-check
                    (%taf-project-dir "demo-gitlab-repo")
                    nil)))
      (check-equal (getf project :repository-url)
                   "https://gitlab.example.org/group/demo-gitlab-repo"))))

(deftest test-taf-project-new-invalid-license-error ()
  (with-taf-project-temp-dir (dir)
    (check-equal
     (%taf-project-signal-error-p
      (lambda ()
        (taf.core:project-new "demo-bad-license"
                              '("--license" "GPL-3.0"))))
     t)))

(defun %taf-project-help-v1 ()
  (han.os:load-string (asdf:system-relative-pathname
                       :taffish.dev "test/taf-project/interface-v1.cwl")))

(defun %taf-new-publishable-project (name options)
  (taf.core:project-new name options)
  (let* ((file (%taf-project-path name "docs" "interface.cwl"))
         (template (han.json:read-json-file file))
         (document (han.json:parse-json (%taf-project-help-v1))))
    (dolist (key '("taffish:app" "baseCommand"))
      (setf (gethash key document) (gethash key template)))
    (han.json:write-json-file file document)))

(deftest test-taf-project-interface-author-states ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "contract-demo" '("--tool"))
    (let ((root (%taf-project-dir "contract-demo"))
          (file (%taf-project-path "contract-demo" "docs" "interface.cwl")))
      (flet ((expect (status)
               (check-equal ""
                            (with-output-to-string (*standard-output*)
                              (let ((project (taf.core:project-check root nil)))
                                (check-equal status (getf project :interface-status))
                                (check-equal "contract-demo" (getf project :name)))))))
        (expect :template)
        (%taf-project-write-string file (%taf-project-help-v1))
        (expect :ready)
        (check-error (error) (taf.core:project-new "contract-demo" nil))
        (expect :ready)
        (delete-file file)
        (expect :missing)))))

(deftest test-taf-project-interface-digest-preserves-original-bytes ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "contract-demo" nil)
    (let ((root (%taf-project-dir "contract-demo"))
          (file (%taf-project-path "contract-demo" "docs" "interface.cwl")))
      (flet ((checked-digest ()
               (let ((result (taf.core:project-check root nil)))
                 (check-equal :ready (getf result :interface-status))
                 (getf result :interface-sha256))))
        (%taf-project-write-string file (%taf-project-help-v1))
        (let ((original (checked-digest)))
          (check-equal (taf.core::%project-sha256-file file) original)
          ;; JSON whitespace changes the original bytes, not the description.
          (with-open-file (out file :direction :output :if-exists :append
                                    :element-type '(unsigned-byte 8))
            (write-sequence #(32 13 10) out))
          (let ((modified (checked-digest)))
            (check-equal (taf.core::%project-sha256-file file) modified)
            (check-true (not (string= original modified)))))
        (delete-file file)
        (let ((missing (taf.core:project-check root nil)))
          (check-equal :missing (getf missing :interface-status))
          (check-equal nil (getf missing :interface-sha256)))))))

(deftest test-taf-project-interface-rejects-invalid-descriptions ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "contract-demo" nil)
    (let ((root (%taf-project-dir "contract-demo"))
          (file (%taf-project-path "contract-demo" "docs" "interface.cwl"))
          (valid (%taf-project-help-v1)))
      (dolist (change '(("help-v1" "help-v1-future")
                        ("0.1.0-r1" "0.1.0-r2")
                        ("\"class\": \"CommandLineTool\""
                         "\"cl\\u0061ss\": \"Workflow\", \"class\": \"CommandLineTool\"")
                        ("\"default\": 1" "\"default\": 01")
                        ("\"default\": 1" "\"default\": \"1\"")
                        ("\"default\": 1" "\"default\": 2147483648")
                        ("\"default\": 1" "\"default\": null")
                        ("\"default\": 1" "\"default\": []")
                        ("\"default\": 1" "\"default\": \"\"")))
        (%taf-project-write-string file (apply #'%taf-project-replace-substring valid change))
        (unless (%taf-project-signal-error-p (lambda () (taf.core:project-check root nil)))
          (error "Invalid interface accepted after mutation ~S" change)))
      (%taf-project-write-string file (%taf-project-replace-substring valid "help-v1" "help-\\u00761"))
      (check-equal :ready (getf (taf.core:project-check root nil) :interface-status))
      ;; Keep the rest of the ready document well-formed. Only the UTF-8
      ;; sequence within its free-text label is invalid.
      (let ((bytes (map '(vector (unsigned-byte 8)) #'char-code valid)))
        (setf (aref bytes (search "Interface validation fixture" valid)) #xff)
        (%taf-project-write-bytes file bytes)
        (check-error (error) (taf.core:project-check root nil))))))

(deftest test-taf-project-interface-packed-and-missing-form ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "contract-demo" nil)
    (let* ((root (%taf-project-dir "contract-demo"))
           (file (%taf-project-path "contract-demo" "docs" "interface.cwl"))
           (document (han.json:parse-json (%taf-project-help-v1)))
           (process (han.json:json-object)))
      (dolist (key '("class" "id" "label" "doc" "baseCommand" "inputs" "outputs"
                     "taffish:coverage" "taffish:form"))
        (setf (gethash key process) (gethash key document))
        (remhash key document))
      (let ((second (han.json:parse-json (han.json:encode-json process))))
        (setf (gethash "id" second) "#extra"
              (gethash "baseCommand" second) #("taf-contract-demo" "extra")
              (gethash "$graph" document) (vector process second))
        (han.json:write-json-file file document)
        (check-equal :ready (getf (taf.core:project-check root nil) :interface-status))
        (setf (gethash "id" second) "#main")
        (han.json:write-json-file file document)
        (check-error (error) (taf.core:project-check root nil))
        (setf (gethash "$graph" document) (vector process))
        (han.json:write-json-file file document)
        (check-equal :ready (getf (taf.core:project-check root nil) :interface-status))
        (remhash "taffish:form" process)
        (han.json:write-json-file file document)
        (check-error (error) (taf.core:project-check root nil))))))

(deftest test-taf-project-interface-rejects-nonstandard-fields ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "contract-demo" nil)
    (let* ((root (%taf-project-dir "contract-demo"))
           (file (%taf-project-path "contract-demo" "docs" "interface.cwl"))
           (document (han.json:parse-json (%taf-project-help-v1)))
           (input (aref (gethash "inputs" document) 0)))
      (dolist (key '("taffish:textRevision" "taffish:i18n" "taffish:nativeDefault" "taffish:role"))
        (setf (gethash key input) 1)
        (han.json:write-json-file file document)
        (check-true (search key (%taf-project-error-string (lambda () (taf.core:project-check root nil)))))
        (remhash key input))
      (let ((app (gethash "taffish:app" document)))
        (setf (gethash "name" app) (gethash "appName" app))
        (remhash "appName" app)
        (han.json:write-json-file file document)
        (check-true (search "/taffish:app/name"
                            (%taf-project-error-string (lambda () (taf.core:project-check root nil)))))))))

(deftest test-taf-project-interface-conditional-range ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "contract-demo" nil)
    (let* ((root (%taf-project-dir "contract-demo"))
           (file (%taf-project-path "contract-demo" "docs" "interface.cwl"))
           (document (han.json:parse-json (%taf-project-help-v1)))
           (count (aref (gethash "inputs" document) 0))
           (form (gethash "taffish:form" document))
           (scenario (aref (gethash "scenarios" form) 0))
           (rule (aref (gethash "rules" form) 0)))
      (setf (gethash "default" count) -1
            (gethash "suggestions" scenario)
            (han.json:parse-json "[{\"ref\":{\"input\":\"sample_count\"},\"value\":-1,\"doc\":\"For ordinary mode.\"}]")
            (gethash "when" rule)
            (han.json:parse-json "{\"op\":\"eq\",\"ref\":{\"input\":\"quiet\"},\"value\":true}"))
      (han.json:write-json-file file document)
      (check-equal :ready (getf (taf.core:project-check root nil) :interface-status))
      ;; A default or suggestion can be legal in one use and fail in another.
      (check-equal "ready" (getf (%invocation-test-plan document "{}") :status))
      (%invocation-test-blocked (%invocation-test-plan document "{\"quiet\":true}") "invalid")
      (setf (gethash "value" (aref (gethash "suggestions" scenario) 0)) "wrong type")
      (han.json:write-json-file file document)
      (check-error (error) (taf.core:project-check root nil)))))

(deftest test-taf-project-interface-file-leaf-needs-parent ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "contract-demo" nil)
    (let* ((root (%taf-project-dir "contract-demo"))
           (file (%taf-project-path "contract-demo" "docs" "interface.cwl"))
           (document (han.json:parse-json (%taf-project-help-v1)))
           (form (gethash "taffish:form" document))
           (scenario (aref (gethash "scenarios" form) 0))
           (example (aref (gethash "examples" scenario) 0))
           (schema (han.json:parse-json "{\"id\":\"opt\",\"type\":{\"type\":\"record\",\"fields\":[{\"name\":\"read.path\",\"type\":\"File\",\"inputBinding\":{\"position\":3}}]}}"))
           (leaf (aref (gethash "fields" (gethash "type" schema)) 0))
           (record-ref (han.json:parse-json "{\"input\":\"opt\"}"))
           (field-ref (han.json:parse-json "{\"input\":\"opt\",\"segments\":[\"read.path\"]}"))
           (field (han.json:parse-json "{\"resourceHint\":\"fixtures/input.fa\"}"))
           (record (han.json:json-object (cons "read.path" field))))
      (dolist (node (list schema leaf))
        (setf (gethash "label" node) "Input"
              (gethash "doc" node) (gethash "doc" (aref (gethash "inputs" document) 0))))
      (setf (gethash "inputs" document) (concatenate 'vector (gethash "inputs" document) (vector schema))
            (gethash "inputs" scenario) (concatenate 'vector (gethash "inputs" scenario) (vector record-ref field-ref))
            (gethash "values" example)
            (concatenate 'vector (gethash "values" example)
                         (vector (han.json:json-object (cons "ref" record-ref) (cons "value" record)))))
      (flet ((check () (han.json:write-json-file file document) (taf.core:project-check root nil)))
        (check-equal :ready (getf (check) :interface-status))
        ;; Examples assign top-level values only, even when leaf values match.
        (setf (gethash "values" example)
              (concatenate 'vector (gethash "values" example)
                           (vector (han.json:json-object (cons "ref" field-ref) (cons "value" field)))))
        (check-error (error) (check))
        (setf (gethash "values" example) (subseq (gethash "values" example) 0 2)
              (gethash "inputs" scenario) (remove record-ref (gethash "inputs" scenario)))
        (check-error (error) (check))))))

(deftest test-taf-project-interface-document-size-boundaries ()
  (let ((limit taf.core::+interface-document-limit+))
    (check-equal 33554432 limit)
    (dolist (size (list 1 limit))
      (check-equal size (taf.core::%check-interface-document-size size)))
    (dolist (size (list nil 0 (1+ limit)))
      (check-error (error) (taf.core::%check-interface-document-size size)))
    (check-equal :missing
                 (getf (taf.core::%project-interface-summary-from-octets nil nil)
                       :interface-status))
    (check-true
     (search "33554432"
             (%taf-project-error-string
              (lambda () (taf.core::%project-interface-summary-from-octets nil #())))))))

(deftest test-taf-project-interface-file-kind-before-open ()
  (with-taf-project-temp-dir (dir)
    (let ((path (%taf-project-path "docs" "interface.cwl")))
      (ensure-directories-exist path)
      (check-equal nil (taf.core::%read-interface-octets path))
      (%taf-project-write-bytes path #(65 66))
      (check-true (equalp #(65 66) (taf.core::%read-interface-octets path)))
      (delete-file path)
      (ensure-directories-exist (han.path:directory-pathname path))
      (check-true
       (search "regular file" (%taf-project-error-string
                               (lambda () (taf.core::%read-interface-octets path))))))))

(deftest test-taf-project-interface-complete-bindings-check-record-leaves ()
  (let* ((field (han.json:parse-json "{\"name\":\"opt.count\",\"type\":\"int\"}"))
         (record (han.json:json-object (cons "type" "record") (cons "fields" (vector field))))
         (array (han.json:json-object (cons "type" "array") (cons "items" record)))
         (cli (han.json:parse-json "{\"origin\":\"local\",\"long\":\"--count\"}"))
         (binding (han.json:parse-json "{\"prefix\":\"--count\"}")))
    (dolist (type (list record array (vector "null" record) (vector array "null")))
      (let ((param (han.json:json-object (cons "type" type))))
        (flet ((validate () (taf.core::%help-complete-binding param "inputs/sample")))
          (remhash "taffish:cli" field)
          (remhash "inputBinding" field)
          (check-error (error) (validate))
          (setf (gethash "taffish:cli" field) cli)
          (check-true (search "inputs/sample/opt.count" (%taf-project-error-string #'validate)))
          (setf (gethash "inputBinding" field) binding)
          (validate))))))

(deftest test-taf-project-interface-rules-on-one-known-value ()
  (flet ((state (type raw expr)
           (let* ((param (format nil "{\"id\":\"x\",\"type\":\"~A\",\"inputBinding\":{\"prefix\":\"--x\"}}" type))
                  (doc (%iv-test-one param expr))
                  (report (%iv-test-assess raw :doc doc)))
             (gethash "use/guard" (gethash "ruleStates" report)))))
    (dolist (case '(("int?" "{\"x\":0}" "{\"op\":\"eq\",\"ref\":{\"input\":\"x\"},\"value\":0}" "pass")
                    ("int?" "{\"x\":0}" "{\"op\":\"ne\",\"ref\":{\"input\":\"x\"},\"value\":0}" "fail")
                    ("int?" "{\"x\":null}" "{\"op\":\"eq\",\"ref\":{\"input\":\"x\"},\"value\":null}" "pass")
                    ("int?" "{\"x\":null}" "{\"op\":\"defined\",\"ref\":{\"input\":\"x\"}}" "fail")
                    ("boolean" "{\"x\":false}" "{\"op\":\"supplied\",\"ref\":{\"input\":\"x\"}}" "pass")
                    ("boolean" "{\"x\":false}" "{\"op\":\"emitted\",\"ref\":{\"input\":\"x\"}}" "fail")
                    ("boolean" "{\"x\":false}" "{\"op\":\"eq\",\"ref\":{\"input\":\"x\"},\"value\":false}" "pass")
                    ("string[]" "{\"x\":[\"a\"]}" "{\"op\":\"contains\",\"ref\":{\"input\":\"x\"},\"value\":\"a\"}" "pass")
                    ("string[]" "{\"x\":[\"a\"]}" "{\"op\":\"contains\",\"ref\":{\"input\":\"x\"},\"value\":\"b\"}" "fail")))
      (destructuring-bind (type raw expr expected) case
        (check-equal expected (state type raw expr))))))

(deftest test-taf-project-interface-nullable-record-states ()
  (let* ((doc (%iv-test-one "{\"id\":\"options\",\"type\":[\"null\",{\"type\":\"record\",\"fields\":[{\"name\":\"note\",\"type\":\"string?\",\"inputBinding\":{}}]}]}"))
         (param (aref (gethash "inputs" doc) 0))
         (record (aref (gethash "type" param) 1))
         (scene (%iv-test-scene doc)))
    (setf (gethash "inputs" scene)
          (han.json:parse-json "[{\"input\":\"options\"},{\"input\":\"options\",\"segments\":[\"note\"]}]"))
    (dolist (case '(("{}" nil :missing)
                    ("{\"options\":null}" nil :missing)
                    ("{\"options\":{}}" nil :null)
                    ("{\"options\":{\"note\":null}}" t :null)
                    ("{\"options\":{\"note\":\"\"}}" t "")))
      (destructuring-bind (json supplied effective) case
        (let* ((report (%iv-test-assess json :doc doc))
               (options (gethash "options" (gethash "effective" report))))
          (check-equal supplied (gethash "options/note" (gethash "supplied" report)))
          (check-equal effective (han.json:get-json options "note" :missing)))))
    (setf (gethash "type" param) (han.json:json-object (cons "type" "array") (cons "items" record)))
    (let* ((raw (han.json:parse-json "{\"options\":[{}, {\"note\":\"given\"}]}"))
           (report (taf.core:evaluate-interface-invocation doc "main" "count" raw))
           (items (gethash "options" (gethash "effective" report))))
      (check-false (nth-value 1 (gethash "note" (aref (gethash "options" raw) 0))))
      (check-equal :null (gethash "note" (aref items 0)))
      (check-equal "given" (gethash "note" (aref items 1))))))

(deftest test-taf-project-interface-boolean-transport-uses-declared-spellings ()
  (let* ((doc (%iv-test-document))
         (param (aref (gethash "inputs" doc) 1)))
    (setf (gethash "taffish:cli" param)
          (han.json:parse-json "{\"origin\":\"local\",\"long\":\"--quiet\",\"short\":\"-q\"}"))
    (dolist (prefix '(nil "--other" "-q" "--quiet"))
      (let ((binding (gethash "inputBinding" param)))
        (if prefix (setf (gethash "prefix" binding) prefix) (remhash "prefix" binding)))
      (let ((plan (%invocation-test-plan doc "{\"quiet\":true}")))
        (if (member prefix '("-q" "--quiet") :test #'equal)
            (check-equal (list "taf-contract-demo" "--count" "1" prefix) (coerce (getf plan :argv) 'list))
            (%invocation-test-blocked plan "unsupported"))))))

(deftest test-taf-project-interface-reader-order-and-unicode ()
  (let* ((taf.core::*interface-member-order* (make-hash-table :test #'eq))
         (data (taf.core::%parse-interface-json
                "{\"z\":false,\"a\":null,\"\\u0072\":\"\\ud83d\\udc1f\"}")))
    (check-equal '("z" "a" "r") (taf.core::%interface-members data))
    (check-true (nth-value 1 (gethash "z" data)))
    (check-false (gethash "z" data))
    (check-equal :null (gethash "a" data))
    (check-false (nth-value 1 (gethash "missing" data)))
    (check-equal #x1f41f (han.host:char-unicode-scalar (char (gethash "r" data) 0)))
    (check-error (error) (taf.core::%parse-interface-json "{\"\\u0062\":1,\"b\":2}"))
    (check-error (error) (taf.core::%parse-interface-json "\"\\ud83d\""))))

(deftest test-taf-project-interface-resource-example-members ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "contract-demo" nil)
    (let* ((root (%taf-project-dir "contract-demo"))
           (file (%taf-project-path "contract-demo" "docs" "interface.cwl"))
           (document (han.json:parse-json (%taf-project-help-v1)))
           (input (aref (gethash "inputs" document) 1))
           (form (gethash "taffish:form" document))
           (scene (aref (gethash "scenarios" form) 0))
           (example (aref (gethash "examples" scene) 0))
           (assignment (han.json:parse-json "{\"ref\":{\"input\":\"quiet\"}}")))
      (remhash "default" input)
      (setf (gethash "values" example)
            (concatenate 'vector (gethash "values" example) (vector assignment)))
      (dolist (kind '("File" "Directory"))
        (setf (gethash "type" input) kind)
        (dolist (case '((t "{\"resourceHint\":\"Select an example resource.\"}")
                        (nil "{\"resourceHint\":\" \"}")
                        (nil "{\"resourceHint\":\"Example\",\"path\":\"resource\"}")
                        (nil "{\"class\":\"File\",\"location\":\"example.fa\"}")
                        (nil "{\"class\":\"Directory\",\"location\":\"data\"}")))
          (setf (gethash "value" assignment) (han.json:parse-json (second case)))
          (han.json:write-json-file file document)
          (if (first case)
              (check-equal :ready (getf (taf.core:project-check root nil) :interface-status))
              (check-error (error) (taf.core:project-check root nil))))))))

(deftest test-taf-project-interface-complete-example-input-states ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "contract-demo" nil)
    (let* ((root (%taf-project-dir "contract-demo"))
           (file (%taf-project-path "contract-demo" "docs" "interface.cwl"))
           (document (han.json:parse-json (%taf-project-help-v1)))
           (quiet (aref (gethash "inputs" document) 1))
           (form (gethash "taffish:form" document))
           (scenario (aref (gethash "scenarios" form) 0))
           (example (aref (gethash "examples" scenario) 0))
           (count-value (aref (gethash "values" example) 0))
           (rule (aref (gethash "rules" form) 0))
           (ref (han.json:json-object (cons "input" "quiet"))))
      ;; The predicate and its inverse must distinguish each state. An
      ;; implementation which only type-checks rules cannot pass both.
      (dolist (case '(("boolean?" nil :absent "defined")
                      ("string?" :absent :null "supplied")
                      ("string?" :absent :absent "omitted")
                      ("int" 0 :absent "defined")
                      ("string" "" :absent "defined")
                      ("string[]" #() :absent "defined")))
        (destructuring-bind (type default value op) case
          (setf (gethash "type" quiet) type)
          (if (eq default :absent)
              (remhash "default" quiet)
              (setf (gethash "default" quiet) default))
          (setf (gethash "values" example)
                (if (eq value :absent)
                    (vector count-value)
                    (vector count-value (han.json:json-object (cons "ref" ref)
                                                               (cons "value" value)))))
          (let* ((omitted (string= op "omitted"))
                 (predicate (han.json:json-object (cons "op" (if omitted "supplied" op))
                                                  (cons "ref" ref)))
                 (inverse (han.json:json-object (cons "op" "not") (cons "arg" predicate))))
            (setf (gethash "assert" rule) (if omitted inverse predicate))
            (han.json:write-json-file file document)
            (check-equal :ready (getf (taf.core:project-check root nil) :interface-status))
            (setf (gethash "assert" rule) (if omitted predicate inverse))
            (han.json:write-json-file file document)
            (check-error (error) (taf.core:project-check root nil))))))))

(deftest test-taf-project-check-default-flow-from-nested-dir ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "demo-check" nil)
    (let ((expected-root (han.path:->namestring
                          (%taf-project-dir "demo-check"))))
      (uiop:with-current-directory ((%taf-project-dir "demo-check" "src"))
        (let ((project (taf.core:project-check (han.os:current-directory) nil)))
          (check-equal (getf (taf.core:project-check "." nil) :root-dir)
                       expected-root)
          (check-equal (getf project :root-dir) expected-root)
          (check-equal (getf project :name) "demo-check")
          (check-equal (getf project :kind) :flow)
          (check-equal (getf project :version) "0.1.0")
          (check-equal (getf project :release) 1)
          (check-equal (getf project :license) "Apache-2.0")
          (check-equal (getf project :repository-url)
                       "https://github.com/taffish/demo-check")
          (check-equal (getf project :command-name) "taf-demo-check")
          (check-equal (getf project :main-path) "src/main.taf")
          (check-equal (%taf-project-string-contains-p
                        (getf project :help-file)
                        "docs/help.md")
                       t)
          (check-equal (getf project :target-exists-p) t)
          (check-equal (getf project :runtime-pipe) nil)
          (check-equal (getf project :runtime-command-mode) nil))))))

(deftest test-taf-project-check-tool-with-docker ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new
     "demo_check_docker"
     '("--tool" "--docker" "--version" "1.2.3" "--release" "2"))
    (%taf-project-realize-smoke "demo_check_docker")
    (uiop:with-current-directory ((%taf-project-dir "demo_check_docker"))
      (let ((project (taf.core:project-check (han.os:current-directory) nil)))
        (check-equal (getf project :name) "demo_check_docker")
        (check-equal (getf project :kind) :tool)
        (check-equal (getf project :version) "1.2.3")
        (check-equal (getf project :release) 2)
        (check-equal (getf project :runtime-pipe) t)
        (check-equal (getf project :runtime-command-mode) t)
        (check-equal (getf project :container-image)
                     "ghcr.io/taffish/demo-check-docker:1.2.3-r2")
        (check-equal (getf project :main-container-images)
                     '("ghcr.io/taffish/demo-check-docker:1.2.3-r2"))
        (check-equal (getf project :dockerfile) "docker/Dockerfile")
        (check-equal (getf project :container-build-platforms)
                     "linux/amd64,linux/arm64")
        (let ((smoke (getf project :smoke)))
          (check-equal (getf smoke :backend) "docker")
          (check-equal (getf smoke :timeout) 60)
          (check-equal (getf smoke :exist) '("sh"))
          (check-equal (getf smoke :test) '("sh -c true")))))))

(deftest test-taf-project-check-smoke-todo-placeholder-error ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "demo_smoke_todo" '("--tool" "--docker"))
    (uiop:with-current-directory ((%taf-project-dir "demo_smoke_todo"))
      (check-equal
       (%taf-project-signal-error-p
        (lambda ()
          (taf.core:project-check (han.os:current-directory) nil)))
       t)
      (let* ((path "taffish.toml")
             (toml (han.os:load-string path)))
        (%taf-project-write-string
         path
         (%taf-project-replace-substring toml
                                         "exist = [\"TODO\"]"
                                         "exist = [\"sh\"]")))
      (check-equal
       (%taf-project-signal-error-p
        (lambda ()
          (taf.core:project-check (han.os:current-directory) nil)))
       t))))

(deftest test-taf-project-check-smoke-todo-substring-allowed ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "autodock4" '("--tool" "--docker"))
    (let* ((path (%taf-project-path "autodock4" "taffish.toml"))
           (toml (han.os:load-string path)))
      (%taf-project-write-string
       path
       (%taf-project-replace-substring
        (%taf-project-replace-substring toml
                                        "exist = [\"TODO\"]"
                                        "exist = [\"autodock4\"]")
        "test = [\"TODO --help\"]"
        "test = [\"autodock4 --help\"]")))
    (uiop:with-current-directory ((%taf-project-dir "autodock4"))
      (let ((smoke (getf (taf.core:project-check
                          (han.os:current-directory) nil)
                         :smoke)))
        (check-equal (getf smoke :exist) '("autodock4"))
        (check-equal (getf smoke :test) '("autodock4 --help"))))))

(deftest test-taf-project-check-smoke-placeholder-message-is-multiline ()
  (let ((message
          (taffish.i18n:with-language ("en")
            (taf.core::%project-message
             "error.check-smoke-placeholder"
             :field "[smoke].exist"
             :value "\"TODO\""))))
    (check-true
     (search
      (format nil
              "contains TODO placeholder: \"TODO\".~%  Replace default smoke checks")
      message
      :test #'char=))
    (check-equal (search ".n  Replace default smoke checks"
                         message
                         :test #'char=)
                 nil)))

(deftest test-taf-project-check-container-requires-smoke ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new
     "demo_check_missing_smoke"
     '("--tool" "--docker" "--version" "1.2.3" "--release" "2"))
    (let ((toml (han.os:load-string
                 (%taf-project-path "demo_check_missing_smoke"
                                    "taffish.toml"))))
      (%taf-project-write-string
       (%taf-project-path "demo_check_missing_smoke" "taffish.toml")
       (subseq toml 0 (search "[smoke]" toml :test #'char=))))
    (uiop:with-current-directory ((%taf-project-dir "demo_check_missing_smoke"))
      (check-equal
       (%taf-project-signal-error-p
        (lambda ()
          (taf.core:project-check (han.os:current-directory) nil)))
       t))))

(deftest test-taf-project-check-smoke-invalid-backend-error ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "demo_bad_smoke_backend" '("--tool" "--docker"))
    (let ((toml (han.os:load-string
                 (%taf-project-path "demo_bad_smoke_backend"
                                    "taffish.toml"))))
      (%taf-project-write-string
       (%taf-project-path "demo_bad_smoke_backend" "taffish.toml")
       (%taf-project-replace-substring toml
                                       "backend = \"docker\""
                                       "backend = \"bad\"")))
    (uiop:with-current-directory ((%taf-project-dir "demo_bad_smoke_backend"))
      (check-equal
       (%taf-project-signal-error-p
        (lambda ()
          (taf.core:project-check (han.os:current-directory) nil)))
       t))))

(deftest test-taf-project-check-smoke-invalid-timeout-error ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "demo_bad_smoke_timeout" '("--tool" "--docker"))
    (let ((toml (han.os:load-string
                 (%taf-project-path "demo_bad_smoke_timeout"
                                    "taffish.toml"))))
      (%taf-project-write-string
       (%taf-project-path "demo_bad_smoke_timeout" "taffish.toml")
       (%taf-project-replace-substring toml
                                       "timeout = 60"
                                       "timeout = 0")))
    (uiop:with-current-directory ((%taf-project-dir "demo_bad_smoke_timeout"))
      (check-equal
       (%taf-project-signal-error-p
        (lambda ()
          (taf.core:project-check (han.os:current-directory) nil)))
       t))))

(deftest test-taf-project-check-smoke-empty-error ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "demo_empty_smoke" '("--tool" "--docker"))
    (let ((toml (han.os:load-string
                 (%taf-project-path "demo_empty_smoke" "taffish.toml"))))
      (%taf-project-write-string
       (%taf-project-path "demo_empty_smoke" "taffish.toml")
       (%taf-project-replace-substring
        (%taf-project-replace-substring toml
                                        "exist = [\"TODO\"]"
                                        "exist = []")
        "test = [\"TODO --help\"]"
        "test = []")))
    (uiop:with-current-directory ((%taf-project-dir "demo_empty_smoke"))
      (check-equal
       (%taf-project-signal-error-p
        (lambda ()
          (taf.core:project-check (han.os:current-directory) nil)))
       t))))

(deftest test-taf-project-check-container-image-main-mismatch-error ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new
     "demo_check_image_mismatch"
     '("--tool" "--docker" "--version" "1.2.3" "--release" "2"))
    (%taf-project-realize-smoke "demo_check_image_mismatch")
    (%taf-project-write-string
     (%taf-project-path "demo_check_image_mismatch" "src" "main.taf")
     (format nil "<taf-app:container:ghcr.io/taffish/demo-check-image-mismatch:1.2.3-r3>~%echo mismatch"))
    (uiop:with-current-directory ((%taf-project-dir "demo_check_image_mismatch"))
      (check-equal
       (%taf-project-signal-error-p
        (lambda ()
          (taf.core:project-check (han.os:current-directory) nil)))
       t))))

(deftest test-taf-project-check-container-image-tag-release-mismatch-error ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new
     "demo_check_release_mismatch"
     '("--tool" "--docker" "--version" "1.2.3" "--release" "2"))
    (%taf-project-write-string
     (%taf-project-path "demo_check_release_mismatch" "taffish.toml")
     (format nil "~{~A~%~}"
             '("[package]"
               "name = \"demo_check_release_mismatch\""
               "kind = \"tool\""
               "version = \"1.2.3\""
               "release = 3"
               "license = \"Apache-2.0\""
               "main = \"src/main.taf\""
               ""
               "[repository]"
               "url = \"https://github.com/taffish/demo-check-release-mismatch\""
               ""
               "[command]"
               "name = \"taf-demo-check-release-mismatch\""
               ""
               "[runtime]"
               "pipe = true"
               "command_mode = true"
               ""
               "[container]"
               "image = \"ghcr.io/taffish/demo-check-release-mismatch:1.2.3-r2\""
               "dockerfile = \"docker/Dockerfile\""
               "build_platforms = \"linux/amd64,linux/arm64\""
               ""
               "[smoke]"
               "backend = \"docker\""
               "timeout = 60"
               "exist = [\"sh\"]"
               "test = [\"sh -c true\"]")))
    (uiop:with-current-directory ((%taf-project-dir "demo_check_release_mismatch"))
      (check-equal
       (%taf-project-signal-error-p
        (lambda ()
          (taf.core:project-check (han.os:current-directory) nil)))
       t))))

(deftest test-taf-project-check-missing-target-still-ok ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "demo-no-target" nil)
    (uiop:delete-directory-tree
     (%taf-project-dir "demo-no-target" "target")
     :validate t
     :if-does-not-exist :ignore)
    (uiop:with-current-directory ((%taf-project-dir "demo-no-target"))
      (let ((project (taf.core:project-check (han.os:current-directory) nil)))
        (check-equal (getf project :name) "demo-no-target")
        (check-equal (getf project :target-exists-p) nil)))))

(deftest test-taf-project-check-no-root-error ()
  (with-taf-project-temp-dir (dir)
    (check-equal
     (%taf-project-signal-error-p
      (lambda ()
        (taf.core:project-check dir nil)))
     t)))

(deftest test-taf-project-check-missing-main-error ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "demo-missing-main" nil)
    (delete-file (%taf-project-path "demo-missing-main" "src" "main.taf"))
    (uiop:with-current-directory ((%taf-project-dir "demo-missing-main"))
      (check-equal
       (%taf-project-signal-error-p
        (lambda ()
          (taf.core:project-check (han.os:current-directory) nil)))
       t))))

(deftest test-taf-project-check-missing-help-error ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "demo-missing-help" nil)
    (delete-file (%taf-project-path "demo-missing-help" "docs" "help.md"))
    (uiop:with-current-directory ((%taf-project-dir "demo-missing-help"))
      (check-equal
       (%taf-project-signal-error-p
        (lambda ()
          (taf.core:project-check (han.os:current-directory) nil)))
       t))))

(deftest test-taf-project-check-missing-flow-dependency-error ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "demo-missing-flow-dep" nil)
    (%taf-project-write-string
     (%taf-project-path "demo-missing-flow-dep" "src" "main.taf")
     "<taffish>
echo before
[[taf: taf-dep-tool --help]]
echo after")
    (uiop:with-current-directory ((%taf-project-dir "demo-missing-flow-dep"))
      (check-equal
       (%taf-project-signal-error-p
        (lambda ()
          (taf.core:project-check (han.os:current-directory) nil)))
       t))))

(deftest test-taf-project-dependencies-share-source-inline-boundaries ()
  (dolist (entry '(("[[taf: taf-a 'x]] [[taf: taf-fake]]' ]] | [[taf: taf-b \"y]]\" ]]"
                    ("taf-a" "taf-b"))
                   ("[[taf: taf-a ::(--/-i)input='x]] [[taf: taf-fake]]':: ]]" ("taf-a"))
                   ("::(--/-i)input='[[taf: taf-fake]]'::" nil)
                   ("[::(--/-i)input::[taf: taf-fake]]" nil)
                   ("echo \\[[taf: taf-fake]]; [[taf: taf-a a\\]]b ]]" ("taf-a"))
                   ("[[taf: taf-a '\"$threads\"' ]]" ("taf-a"))
                   ("" nil)))
    (destructuring-bind (line expected) entry
      (check-equal expected (taf.core::%scan-taf-dependency-queries-in-line line))
      (check-equal expected
                   (taf.core::%flow-dependency-queries-from-program
                    (taffish.core:parse-taf (format nil "<taffish>~%~A~%echo end~%" line)))))))

(deftest test-taf-project-dependency-errors-are-still-rejected ()
  (dolist (line '("[[taf: ]]" "[[taf: not-an-app ]]" "[[taf: taf-a 'x]]'"
                  "[[taf: taf-a ::(--/-i)input=']] '::"))
    (check-true (%taf-project-signal-error-p
                 (lambda () (taf.core::%scan-taf-dependency-queries-in-line line))))))

(deftest test-taf-project-inline-comments-and-tabs-match-compilation ()
  (let* ((source (format nil "<taffish>~%# [[taf: taf-hidden ignored]]~%~C# [[taf: ]]~%# [[taf: unfinished~%[[taf: taf-live~Carg]]~%"
                         #\Tab #\Tab))
         (program (taffish.core:parse-taf source))
         (shell (taffish.core:taffish-to-shell source '("taf-demo") nil)))
    (check-equal (taf.core::%flow-dependency-queries-from-program program) '("taf-live"))
    (check-true (search "if taf-live --compile arg" shell))
    (check-equal (search "if taf-hidden" shell) nil)
    (check-equal (search "taffish_step_2=" shell) nil)))

(deftest test-taf-project-flow-dependency-identity ()
  (let ((query "taf-demo-v1-v2-r1")
        (inner '("taf-demo" . "1-v2-r1"))
        (outer '("taf-demo-v1" . "2-r1")))
    (flet ((resolve (&rest declarations)
             (first (taf.core::%normalized-flow-dependencies
                     (list query) declarations))))
      (dolist (pair (list inner outer))
        (check-equal (list :command (car pair) :version (cdr pair)
                           :query query :exact-p t)
                     (resolve '("taf-demo" . "1-r2") pair)))
      (check-equal (resolve outer) (resolve))
      (check-error (error) (resolve outer inner))
      (check-error (error) (resolve inner outer))
      (check-false (getf (resolve (cons query "latest")) :exact-p))
      (check-error (error) (resolve (cons query "latest") inner)))))

(deftest test-taf-project-flow-dependency-bare-and-exact ()
  (let ((latest '("taf-demo" . "latest"))
        (pinned '("taf-demo" . "1.0-r1")))
    (flet ((versions (queries declarations)
             (mapcar (lambda (dep) (getf dep :version))
                     (taf.core::%normalized-flow-dependencies queries declarations))))
      (check-equal (versions '("taf-demo") (list pinned)) '("1.0-r1"))
      (dolist (declared (list (list latest pinned) (list pinned latest)))
        (check-equal (versions '("taf-demo" "taf-demo-v1.0-r1") declared)
                     '("latest" "1.0-r1"))
        (check-equal (versions '("taf-demo-v1.0-r1" "taf-demo") declared)
                     '("1.0-r1" "latest"))))))

(deftest test-taf-project-check-flow-dependency-version-mismatch-error ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "demo-flow-dep-mismatch" nil)
    (%taf-project-write-string
     (%taf-project-path "demo-flow-dep-mismatch" "taffish.toml")
     (format nil "~{~A~%~}"
             '("[package]"
               "name = \"demo-flow-dep-mismatch\""
               "kind = \"flow\""
               "version = \"0.1.0\""
               "release = 1"
               "license = \"Apache-2.0\""
               "main = \"src/main.taf\""
               ""
               "[repository]"
               "url = \"https://github.com/taffish/demo-flow-dep-mismatch\""
               ""
               "[command]"
               "name = \"taf-demo-flow-dep-mismatch\""
               ""
               "[runtime]"
               "pipe = false"
               "command_mode = false"
               ""
               "[dependencies]"
               "taf-dep-tool = \"0.1.0-r1\"")))
    (%taf-project-write-string
     (%taf-project-path "demo-flow-dep-mismatch" "src" "main.taf")
     "<taffish>
[[taf: taf-dep-tool-v0.2.0-r1 --help]]")
    (uiop:with-current-directory ((%taf-project-dir "demo-flow-dep-mismatch"))
      (check-equal
       (%taf-project-signal-error-p
        (lambda ()
          (taf.core:project-check (han.os:current-directory) nil)))
       t))))

(deftest test-taf-project-check-flow-dependency-version-match ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "demo-flow-dep-match" nil)
    (%taf-project-write-string
     (%taf-project-path "demo-flow-dep-match" "taffish.toml")
     (format nil "~{~A~%~}"
             '("[package]"
               "name = \"demo-flow-dep-match\""
               "kind = \"flow\""
               "version = \"0.1.0\""
               "release = 1"
               "license = \"Apache-2.0\""
               "main = \"src/main.taf\""
               ""
               "[repository]"
               "url = \"https://github.com/taffish/demo-flow-dep-match\""
               ""
               "[command]"
               "name = \"taf-demo-flow-dep-match\""
               ""
               "[runtime]"
               "pipe = false"
               "command_mode = false"
               ""
               "[dependencies]"
               "taf-dep-tool = \"0.2.0-r1\"")))
    (%taf-project-write-string
     (%taf-project-path "demo-flow-dep-match" "src" "main.taf")
     "<taffish>
[[taf: taf-dep-tool-v0.2.0-r1 --help]]")
    (uiop:with-current-directory ((%taf-project-dir "demo-flow-dep-match"))
      (let ((project (taf.core:project-check (han.os:current-directory) nil)))
        (check-equal (getf (first (getf project :dependencies)) :command)
                     "taf-dep-tool")
        (check-equal (getf (first (getf project :dependencies)) :version)
                     "0.2.0-r1")))))

(deftest test-taf-project-check-flow-dependency-version-array-match ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "demo-flow-dep-array" nil)
    (%taf-project-write-string
     (%taf-project-path "demo-flow-dep-array" "taffish.toml")
     (format nil "~{~A~%~}"
             '("[package]"
               "name = \"demo-flow-dep-array\""
               "kind = \"flow\""
               "version = \"0.1.0\""
               "release = 1"
               "license = \"Apache-2.0\""
               "main = \"src/main.taf\""
               ""
               "[repository]"
               "url = \"https://github.com/taffish/demo-flow-dep-array\""
               ""
               "[command]"
               "name = \"taf-demo-flow-dep-array\""
               ""
               "[runtime]"
               "pipe = false"
               "command_mode = false"
               ""
               "[dependencies]"
               "taf-dep-tool = [\"0.1.0-r1\", \"0.2.0-r1\"]")))
    (%taf-project-write-string
     (%taf-project-path "demo-flow-dep-array" "src" "main.taf")
     "<taffish>
[[taf: taf-dep-tool-v0.1.0-r1 --help]]
[[taf: taf-dep-tool-v0.2.0-r1 --help]]")
    (uiop:with-current-directory ((%taf-project-dir "demo-flow-dep-array"))
      (let ((project (taf.core:project-check (han.os:current-directory) nil)))
        (check-equal (length (getf project :dependencies)) 2)
        (check-equal (getf (first (getf project :dependencies)) :command)
                     "taf-dep-tool")
        (check-equal (getf (second (getf project :dependencies)) :command)
                     "taf-dep-tool")))))

(deftest test-taf-project-compile-default-flow-from-nested-dir ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "demo-compile" nil)
    (uiop:with-current-directory ((%taf-project-dir "demo-compile" "src"))
      (let ((shell (taf.core:project-compile nil (han.os:current-directory))))
        (check-equal (%taf-project-string-contains-p shell "#!/bin/sh") t)
        (check-equal (%taf-project-string-contains-p
                      shell
                      "echo '<flow>[demo-compile: 0.1.0] Hello, World!'")
                     t)))))

(deftest test-taf-project-compile-forwards-args-and-project-context ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "demo-context-compile" nil)
    (%taf-project-write-string
     (%taf-project-path "demo-context-compile" "src" "main.taf")
     (format nil "ARGS~%<!(--/-n)name=world>~%RUN~%<taffish>~%echo 'name: ::name::'~%echo 'cmd: ::*CMD*::'~%echo 'argv: ::*ARGV*::'"))
    (uiop:with-current-directory ((%taf-project-dir "demo-context-compile" "src"))
      (let ((shell (taf.core:project-compile
                    '("--name" "alice")
                    (han.os:current-directory))))
        (check-equal (%taf-project-string-contains-p shell "echo 'name: alice'") t)
        (check-equal (%taf-project-string-contains-p shell "echo 'cmd: taf-demo-context-compile'") t)
        (check-equal (%taf-project-string-contains-p shell "echo 'argv: --name alice'") t)))))

(deftest test-taf-project-compile-container-backend-env ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "demo-env-backend" nil)
    (%taf-project-write-string
     (%taf-project-path "demo-env-backend" "src" "main.taf")
     (format nil "RUN~%<container:ghcr.io/taffish/demo-env-backend:0.1.0-r1>~%echo hi"))
    (uiop:with-current-directory ((%taf-project-dir "demo-env-backend"))
      (%with-taf-project-env ("TAFFISH_CONTAINER_BACKEND" "docker")
        (%with-taf-project-available-backends (list :apptainer :podman :docker)
          (let ((shell (taf.core:project-compile
                        nil
                        (han.os:current-directory))))
            (check-equal (%taf-project-string-contains-p
                          shell
                          "# CHOSEN BACKEND: DOCKER")
                         t)
            (check-equal (%taf-project-string-contains-p
                          shell
                          "# FORCE BACKEND: :DOCKER")
                         t)))))))

(deftest test-taf-project-compile-backend-option-overrides-env ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "demo-option-backend" nil)
    (%taf-project-write-string
     (%taf-project-path "demo-option-backend" "src" "main.taf")
     (format nil "RUN~%<container:ghcr.io/taffish/demo-option-backend:0.1.0-r1>~%echo hi"))
    (uiop:with-current-directory ((%taf-project-dir "demo-option-backend"))
      (%with-taf-project-env ("TAFFISH_CONTAINER_BACKEND" "apptainer")
        (%with-taf-project-available-backends (list :apptainer :podman :docker)
          (let ((shell (taf.core:project-compile
                        nil
                        (han.os:current-directory)
                        :container-backend "podman")))
            (check-equal (%taf-project-string-contains-p
                          shell
                          "# CHOSEN BACKEND: PODMAN")
                         t)
            (check-equal (%taf-project-string-contains-p
                          shell
                          "# FORCE BACKEND: :PODMAN")
                         t)))))))

(deftest test-taf-project-run-backend-only-for-explicit-run ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "flow-request" nil)
    (%taf-project-write-string
     (%taf-project-path "flow-request" "src" "main.taf")
     (format nil "<taffish>~%[[taf: taf-child --compile token ]]~%"))
    (let ((root (%taf-project-dir "flow-request")))
      (taf.core:project-build :start-dir root :verbose nil)
      (%with-taf-project-env ("TAFFISH_CONTAINER_BACKEND" "docker")
        (check-true (search "if TAFFISH_INTERNAL_FLOW_BACKEND=podman taf-child --compile token >"
                            (taf.core::%compile-project nil root " PoDmaN " :run-p t)))
        (dolist (shell (list (taf.core::%compile-project nil root nil :run-p t)
                             (taf.core:project-compile nil root :container-backend "podman")))
          (check-true (search "if taf-child --compile token >" shell))
          (check-equal (search "TAFFISH_INTERNAL_FLOW_BACKEND" shell) nil))))))

(deftest test-taf-project-compile-container-env-run-args ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "demo-env-run-args" nil)
    (%taf-project-write-string
     (%taf-project-path "demo-env-run-args" "src" "main.taf")
     (format nil "RUN~%<container:ghcr.io/taffish/demo-env-run-args:0.1.0-r1$@[docker: --ipc host]>~%echo hi"))
    (uiop:with-current-directory ((%taf-project-dir "demo-env-run-args"))
      (%with-taf-project-env ("TAFFISH_CONTAINER_BACKEND" "docker")
        (%with-taf-project-env ("TAFFISH_DOCKER_RUN_ARGS" "--gpus all")
          (%with-taf-project-available-backends (list :apptainer :podman :docker)
            (let ((shell (taf.core:project-compile
                          nil
                          (han.os:current-directory))))
              (check-equal (%taf-project-string-contains-p
                            shell
                            "# CHOSEN BACKEND: DOCKER")
                           t)
              (check-equal (%taf-project-string-contains-p
                            shell
                            "--ipc host --gpus all")
                           t))))))))

(deftest test-taf-project-build-command-wrapper-and-frozen-snapshot ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "demo-build" nil)
    (%taf-project-write-string
     (%taf-project-path "demo-build" "src" "helper.txt")
     "helper-v1")
    (%taf-project-write-string
     (%taf-project-path "demo-build" "docs" "help.md")
     "frozen help v1")
    (uiop:with-current-directory ((%taf-project-dir "demo-build" "src"))
      (let* ((result (taf.core:project-build
                      :start-dir (han.os:current-directory)
                      :verbose nil))
             (command (getf result :command))
             (command-file (getf command :command-file))
             (snapshot-dir (getf command :snapshot-dir))
             (wrapper (han.os:load-string command-file))
             (snapshot-main (han.os:load-string
                             (han.path:join-path snapshot-dir "src" "main.taf")))
             (snapshot-helper (han.os:load-string
                               (han.path:join-path snapshot-dir "src" "helper.txt")))
             (snapshot-help (han.os:load-string
                             (han.path:join-path snapshot-dir "docs" "help.md"))))
        (check-equal (getf command :artifact-name) "taf-demo-build-v0.1.0-r1")
        (check-true (probe-file command-file))
        (check-true (probe-file (han.path:join-path snapshot-dir "taffish.toml")))
        (check-equal (%taf-project-string-contains-p
                      wrapper
                      "snapshot_root=\"$script_dir/.taf-demo-build-v0.1.0-r1\"")
                     t)
        (check-equal (%taf-project-string-contains-p
                      wrapper
                      "taf_main=\"$snapshot_root/src/main.taf\"")
                     t)
        (check-equal (%taf-project-string-contains-p wrapper "taf_help=") t)
        (check-equal (%taf-project-string-contains-p wrapper "[ \"${1:-}\" = \"--\" ]") t)
        (check-equal (%taf-project-string-contains-p wrapper "[ \"${1:-}\" = \"-h\" ]") t)
        (check-equal (%taf-project-string-contains-p wrapper "${TAFFISH:-taffish}") t)
        (check-equal (%taf-project-string-contains-p wrapper "TAF_HISTORY_MODE") t)
        (check-equal (%taf-project-string-contains-p wrapper "TAF_HISTORY_FILE") t)
        (check-equal (%taf-project-string-contains-p wrapper "history.jsonl") t)
        (check-equal (%taf-project-string-contains-p wrapper "taf_record_history_call") t)
        (check-equal (%taf-project-string-contains-p wrapper "taf_record_history()") t)
        (check-equal (%taf-project-string-contains-p wrapper "history --record-exec") nil)
        (check-equal (%taf-project-string-contains-p wrapper "exec \"$taf_shell\"") nil)
        (check-equal (%taf-project-string-contains-p wrapper "exit \"$taf_exit\"") t)
        (check-equal (%taf-project-string-contains-p wrapper (han.path:->namestring dir)) nil)
        (check-equal (%taf-project-string-contains-p snapshot-main "demo-build") t)
        (check-equal snapshot-helper "helper-v1")
        (check-equal (%taf-project-string-contains-p snapshot-help "frozen help v1") t)
        (%taf-project-write-string
         (han.path:join-path dir "demo-build" "src" "main.taf")
         "<taffish>
echo changed")
        (%taf-project-write-string
         (han.path:join-path dir "demo-build" "docs" "help.md")
         "changed help")
        (check-equal
         (%taf-project-string-contains-p
          (han.os:load-string (han.path:join-path snapshot-dir "src" "main.taf"))
          "changed")
         nil)
        (multiple-value-bind (out err code)
            (han.os:run-shell-command
             (format nil "~A --help" (uiop:escape-sh-token command-file))
             :lines nil)
          (declare (ignore err))
          (check-equal code 0)
          (check-equal (%taf-project-string-contains-p out "frozen help v1") t))
        (multiple-value-bind (out err code)
            (han.os:run-shell-command
             (format nil "~A --version" (uiop:escape-sh-token command-file))
             :lines nil)
          (declare (ignore err))
          (check-equal code 0)
          (check-equal (%taf-project-string-contains-p
                        out
                        "taf-demo-build-v0.1.0-r1")
                       t)
          (check-equal (%taf-project-string-contains-p
                        out
                        "version: 0.1.0-r1")
                       t))))))

(deftest test-taf-project-build-sha256-binary-file-known-vector ()
  (with-taf-project-temp-dir (dir)
    (let ((file (%taf-project-path "sha256.bin")))
      (%taf-project-write-bytes file #(0 1 2 3 254 255))
      (check-equal
       "7ea646958715ed687aa9ac2f5d785feb1a93411f4f25fdd6c7fcc6ab07fdf0e3"
       (taf.core::%project-sha256-file file)))))

(deftest test-taf-project-digest-distinguishes-missing-and-empty-files ()
  (with-taf-project-temp-dir (dir)
    (let ((file (%taf-project-path "empty.bin")))
      (check-error (file-error) (taf.core::%project-sha256-file file))
      (%taf-project-write-bytes file #())
      (check-equal
       "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
       (taf.core::%project-sha256-file file)))))

(deftest test-taf-project-build-rename-to-extensionless-launcher ()
  (with-taf-project-temp-dir (dir)
    (let ((staged (han.path:join-path dir "staged.wrapper.tmp"))
          (target (han.path:join-path dir "launcher")))
      (%taf-project-write-string staged "new")
      (taf.core::%chmod-executable staged)
      (taf.core::%build-rename-path staged target nil)
      (check-equal "new" (han.os:load-string target))
      (check-true (taf.core::%build-executable-p target))
      (check-equal '("launcher") (mapcar #'file-namestring (han.path:directory-files dir))))))

(deftest test-taf-project-build-is-idempotent-and-cleans-numbered-residue ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "demo-build-idempotent" nil)
    (%taf-project-set-version "demo-build-idempotent" "492")
    (uiop:with-current-directory ((%taf-project-dir "demo-build-idempotent"))
      (let* ((first (taf.core:project-build
                     :start-dir (han.os:current-directory)
                     :verbose nil))
             (first-command (getf first :command))
             (artifact (getf first-command :artifact-name))
             (command-file (getf first-command :command-file))
             (snapshot-dir (getf first-command :snapshot-dir))
             (manifest-file (getf first-command :manifest-file))
             (target-dir (%taf-project-dir "target"))
             (legacy-tmp
               (han.path:join-path
                target-dir (format nil "~A.wrapper-tmp-legacy" artifact)))
             (legacy-backup
               (han.path:join-path
                target-dir (format nil "~A.wrapper-backup-legacy" artifact)))
             (wrapper-digest (taf.core::%project-sha256-file command-file))
             (snapshot-digest (taf.core::%build-snapshot-digest snapshot-dir))
             (checkpoints 0))
        (check-equal (getf first-command :status) :rebuilt)
        (check-equal artifact "taf-demo-build-idempotent-v492-r1")
        (check-equal (file-namestring command-file) artifact)
        (check-false (pathname-type (pathname command-file)))
        (check-false (%taf-project-build-residue-p target-dir))
        (check-true (han.path:file-exists-p manifest-file))
        (check-equal (taf.core::%project-sha256-file command-file)
                     wrapper-digest)
        (check-equal (taf.core::%build-snapshot-digest snapshot-dir)
                     snapshot-digest)
        (%taf-project-write-string legacy-tmp "legacy tmp")
        (%taf-project-write-string legacy-backup "legacy backup")
        (let* ((taf.core::*build-transaction-test-hook*
                 (lambda (stage)
                   (declare (ignore stage))
                   (incf checkpoints)))
               (second (taf.core:project-build
                        :start-dir (han.os:current-directory)
                        :verbose nil)))
          (check-equal (getf (getf second :command) :status) :up-to-date))
        (check-equal checkpoints 0)
        (check-false (han.path:file-exists-p legacy-tmp))
        (check-false (han.path:file-exists-p legacy-backup))
        (check-false (%taf-project-build-residue-p target-dir))
        (rename-file command-file legacy-backup)
        (let ((restored (taf.core:project-build
                         :start-dir (han.os:current-directory)
                         :verbose nil)))
          (check-equal (getf (getf restored :command) :status) :up-to-date))
        (check-true (han.path:file-exists-p command-file))
        (check-false (han.path:file-exists-p legacy-backup))
        (check-false (%taf-project-build-residue-p target-dir))
        (%taf-project-write-string
         (han.path:join-path snapshot-dir "help2.md") "residue")
        (ensure-directories-exist
         (han.path:join-path snapshot-dir "docs2" "nested" "placeholder"))
        (ensure-directories-exist
         (han.path:join-path snapshot-dir "src2" "placeholder"))
        (let ((third (taf.core:project-build
                      :start-dir (han.os:current-directory)
                      :verbose nil)))
          (check-equal (getf (getf third :command) :status) :rebuilt)
          (check-false (han.path:file-exists-p
                        (han.path:join-path snapshot-dir "help2.md")))
          (check-false (han.path:directory-exists-p
                        (han.path:join-path snapshot-dir "docs2")))
          (check-false (han.path:directory-exists-p
                        (han.path:join-path snapshot-dir "src2"))))))))

(deftest test-taf-project-regular-input-batches ()
  (with-taf-project-temp-dir (dir)
    (let ((valid (%taf-project-path "one regular file"))
          (missing (%taf-project-path "missing file")))
      (%taf-project-write-string valid "content")
      (check-equal nil (taf.core::%project-nonregular-input (make-list 120 :initial-element valid)))
      (check-equal (namestring missing)
                   (taf.core::%project-nonregular-input
                    (append (make-list 109 :initial-element valid) (list missing valid)))))))

(deftest test-taf-project-build-batches-files-across-directories ()
  (with-taf-project-temp-dir (dir)
    (let ((source (%taf-project-dir "docs"))
          (target (%taf-project-dir "copy"))
          (original (symbol-function 'han.os:run-program))
          (probes 0))
      (dotimes (n 24)
        (let ((file (han.path:join-path source (format nil "guide-~D/chapter.txt" n))))
          (ensure-directories-exist file)
          (%taf-project-write-string file (write-to-string n))))
      (ensure-directories-exist (han.path:join-path source "empty/"))
      (unwind-protect
           (progn
             (setf (symbol-function 'han.os:run-program)
                   (lambda (command &rest options)
                     (when (and (listp command) (member "taf-inputs" command :test #'equal))
                       (incf probes))
                     (apply original command options)))
             (let ((entries (taf.core::%build-directory-inventory source "docs")))
               (check-equal 24 (count :file entries :key #'first))
               (check-equal 26 (count :directory entries :key #'first))
               (check-true (<= probes 2)))
             (setf probes 0)
             (taf.core::%copy-directory-tree/supersede source target)
             (check-true (<= probes 2)))
        (setf (symbol-function 'han.os:run-program) original))
      (check-true (han.path:directory-exists-p (han.path:join-path target "empty/")))
      (dotimes (n 24)
        (check-equal (write-to-string n)
                     (han.os:load-string
                      (han.path:join-path target (format nil "guide-~D/chapter.txt" n))))))))

(deftest test-taf-project-build-literal-document-paths ()
  (with-taf-project-temp-dir (dir)
    (let* ((source (%taf-project-dir "docs"))
           (target (%taf-project-dir "snapshot"))
           ;; Build the pathname with literal components rather than parsing a glob.
           (relative (make-pathname :directory '(:relative "[draft]")
                                    :name "notes[1]" :type "md"))
           (input (han.path:join-path source relative))
           (copy (han.path:join-path target relative)))
      (ensure-directories-exist input)
      (%taf-project-write-string input "literal brackets")
      (check-equal nil (taf.core::%project-nonregular-input (list input)))
      (taf.core::%copy-directory-tree/supersede source target)
      (check-equal "literal brackets" (han.os:load-string copy))
      (delete-file input)
      (check-true (taf.core::%project-nonregular-input (list input))))))

(deftest test-taf-project-build-rebuilds-source-and-invalid-manifest ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "demo-build-refresh" nil)
    (uiop:with-current-directory ((%taf-project-dir "demo-build-refresh"))
      (let* ((first (taf.core:project-build
                     :start-dir (han.os:current-directory)
                     :verbose nil))
             (command (getf first :command))
             (snapshot-dir (getf command :snapshot-dir))
             (manifest-file (getf command :manifest-file)))
        (%taf-project-write-string
         (%taf-project-path "src" "main.taf")
         "<taffish>\necho source-v2")
        (let ((second (taf.core:project-build
                       :start-dir (han.os:current-directory)
                       :verbose nil)))
          (check-equal (getf (getf second :command) :status) :rebuilt)
          (check-true
           (%taf-project-string-contains-p
            (han.os:load-string
             (han.path:join-path snapshot-dir "src" "main.taf"))
            "source-v2")))
        (%taf-project-write-string
         (%taf-project-path "docs" "help.md")
         "# refreshed help")
        (check-equal
         (getf (getf (taf.core:project-build
                      :start-dir (han.os:current-directory)
                      :verbose nil)
                     :command)
               :status)
         :rebuilt)
        (%taf-project-write-string
         (%taf-project-path "taffish.toml")
         (format nil "~A~%# build digest refresh~%"
                 (han.os:load-string (%taf-project-path "taffish.toml"))))
        (check-equal
         (getf (getf (taf.core:project-build
                      :start-dir (han.os:current-directory)
                      :verbose nil)
                     :command)
               :status)
         :rebuilt)
        (%taf-project-write-string manifest-file "{")
        (check-equal
         (getf (getf (taf.core:project-build
                      :start-dir (han.os:current-directory)
                      :verbose nil)
                     :command)
               :status)
         :rebuilt)
        (delete-file manifest-file)
        (check-equal
         (getf (getf (taf.core:project-build
                      :start-dir (han.os:current-directory)
                      :verbose nil)
                     :command)
               :status)
         :rebuilt)
        (han.path:delete-directory-tree
         (han.path:directory-pathname snapshot-dir)
         :validate t
         :if-does-not-exist :ignore)
        (check-equal
         (getf (getf (taf.core:project-build
                      :start-dir (han.os:current-directory)
                      :verbose nil)
                     :command)
               :status)
         :rebuilt)
        (delete-file (getf command :command-file))
        (check-equal
         (getf (getf (taf.core:project-build
                      :start-dir (han.os:current-directory)
                      :verbose nil)
                     :command)
               :status)
         :rebuilt)))))

(deftest test-taf-project-build-transaction-rolls-back-and-cleans-stale-files ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "demo-build-rollback" nil)
    (%taf-project-set-version "demo-build-rollback" "492")
    (uiop:with-current-directory ((%taf-project-dir "demo-build-rollback"))
      (let* ((first (taf.core:project-build
                     :start-dir (han.os:current-directory)
                     :verbose nil))
             (command (getf first :command))
             (artifact (getf command :artifact-name))
             (target (%taf-project-dir "target"))
             (command-file (getf command :command-file))
             (snapshot-dir (getf command :snapshot-dir))
             (old-wrapper (taf.core::%project-sha256-file command-file))
             (old-snapshot (taf.core::%build-snapshot-digest snapshot-dir))
             (other-file (han.path:join-path target "taf-other-v9-r9")))
        (check-equal artifact "taf-demo-build-rollback-v492-r1")
        (check-equal (file-namestring command-file) artifact)
        (check-false (pathname-type (pathname command-file)))
        (%taf-project-write-string other-file "keep")
        (%taf-project-write-string
         (han.path:join-path target
                             (format nil ".~A.wrapper-tmp-stale" artifact))
         "stale")
        (ensure-directories-exist
         (han.path:join-path target
                             (format nil ".~A.build-tmp-stale" artifact)
                             "placeholder"))
        (%taf-project-write-string
         (%taf-project-path "src" "main.taf")
         "<taffish>\necho must-rollback")
        (dolist (failure-stage '(:staged :backed-up :snapshot-installed
                                 :wrapper-installed :validated))
          (let* ((reached-p nil)
                 (taf.core::*build-transaction-test-hook*
                   (lambda (stage)
                     (when (eql stage failure-stage)
                       (setf reached-p t)
                       (error "injected build transaction failure")))))
            (check-error (error)
              (taf.core:project-build
               :start-dir (han.os:current-directory)
               :verbose nil))
            (check-true reached-p))
          (check-equal (taf.core::%project-sha256-file command-file)
                       old-wrapper)
          (check-equal (taf.core::%build-snapshot-digest snapshot-dir)
                       old-snapshot)
          (check-true (han.path:file-exists-p other-file))
          (check-false (%taf-project-build-residue-p target)))))))

(deftest test-taf-project-build-wrapper-records-exec-history-hook ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "demo-build-history" nil)
    (uiop:with-current-directory ((%taf-project-dir "demo-build-history"))
      (let* ((result (taf.core:project-build
                      :start-dir (han.os:current-directory)
                      :verbose nil))
             (command-file (getf (getf result :command) :command-file))
             (fake-taffish (han.path:join-path dir "fake-taffish"))
             (record-file (han.path:join-path dir "history.jsonl")))
        (%taf-project-write-string
         fake-taffish
         "#!/bin/sh
if [ \"${1:-}\" = --taffish-wrapper-history ]; then
    exec cat > \"$TAFFISH_INTERNAL_HISTORY_FILE.fields\"
fi
cat <<'EOF'
#!/bin/sh
echo fake-app-output
exit 0
EOF
")
        (%taf-project-chmod-executable fake-taffish)
        (multiple-value-bind (out err code)
            (han.os:run-shell-command
             (format nil "TAFFISH=~A TAF_HISTORY_MODE=off ~A -- --version"
                     (uiop:escape-sh-token (han.path:->namestring fake-taffish))
                     (uiop:escape-sh-token command-file))
             :lines nil)
          (declare (ignore err))
          (check-equal code 0)
          (check-equal (%taf-project-string-contains-p out "fake-app-output") t)
          (check-equal (%taf-project-string-contains-p out "version: 0.1.0-r1") nil))
        (multiple-value-bind (out err code)
            (han.os:run-shell-command
             (format nil "TAFFISH=~A TAF_HISTORY_MODE=sync TAF_HISTORY_FILE=~A ~A --alpha beta"
                     (uiop:escape-sh-token (han.path:->namestring fake-taffish))
                     (uiop:escape-sh-token (han.path:->namestring record-file))
                     (uiop:escape-sh-token command-file))
             :lines nil)
          (declare (ignore err))
          ;; Capture the actual private pipe from the generated wrapper and
          ;; hand it to the same reader used by the delivered taffish command.
          (with-open-file (fields (concatenate 'string (namestring record-file) ".fields")
                                  :direction :input :external-format :utf-8)
            (taf.core:system-record-wrapper-history record-file fields))
          (let ((record (han.os:load-string record-file)))
            (check-equal code 0)
            (check-equal (%taf-project-string-contains-p out "fake-app-output") t)
            (check-equal (%taf-project-string-contains-p record "\"event\":\"exec\"") t)
            (check-equal (%taf-project-string-contains-p record "\"history_backend\":\"shell-wrapper\"") t)
            (check-equal (%taf-project-string-contains-p record "\"status\"") t)
            (check-equal (%taf-project-string-contains-p record "success") t)
            (check-equal (%taf-project-string-contains-p record "\"command\"") t)
            (check-equal (%taf-project-string-contains-p record
                                                         "taf-demo-build-history-v0.1.0-r1")
                         t)
            (check-equal (%taf-project-string-contains-p record "\"project_name\"") t)
            (check-equal (%taf-project-string-contains-p record "demo-build-history") t)
            (check-equal (%taf-project-string-contains-p record "\"exit_code\":0") t)
            (check-equal (%taf-project-string-contains-p record "--alpha") t)
            (check-equal (%taf-project-string-contains-p record "beta") t)))))))

(deftest test-taf-project-async-history-releases-wrapper-output ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "async-history" nil)
    (let* ((build (taf.core:project-build :start-dir (%taf-project-dir "async-history")
                                         :verbose nil))
           (wrapper (getf (getf build :command) :command-file))
           (fake-taffish (han.path:join-path dir "fake-taffish"))
           (result (han.path:join-path dir "recorder-result")))
      (%taf-project-write-string
       fake-taffish
       "#!/bin/sh
if [ \"${1:-}\" != --taffish-wrapper-history ]; then
    printf '%s\\n' '#!/bin/sh' 'echo tool-output'
    exit 0
fi
cat >/dev/null
outcome=timeout
attempts=0
while [ \"$attempts\" -lt 200 ]; do
    if [ -f \"$TAFFISH_INTERNAL_HISTORY_FILE.eof\" ]; then
        outcome=received-eof
        break
    fi
    sleep 0.05
    attempts=$((attempts + 1))
done
printf '%s' \"$outcome\" > \"$TAFFISH_INTERNAL_HISTORY_FILE.tmp\"
mv \"$TAFFISH_INTERNAL_HISTORY_FILE.tmp\" \"$TAFFISH_INTERNAL_HISTORY_FILE\"
")
      (%taf-project-chmod-executable fake-taffish)
      ;; cat keeps the caller waiting until both wrapper output descriptors close.
      (multiple-value-bind (out err code)
          (han.os:run-shell-command
           (format nil "TAFFISH=~A TAF_HISTORY_MODE=async TAF_HISTORY_FILE=~A ~A 2>&1 | cat"
                   (uiop:escape-sh-token (han.path:->namestring fake-taffish))
                   (uiop:escape-sh-token (han.path:->namestring result))
                   (uiop:escape-sh-token wrapper)))
        (declare (ignore err))
        (%taf-project-write-string (han.path:join-path dir "recorder-result.eof") "")
        (check-equal 0 code)
        (check-equal '("tool-output") out))
      (loop repeat 200 until (probe-file result) do (sleep 0.05))
      (check-true (probe-file result))
      (check-equal "received-eof" (han.os:load-string result)))))

(deftest test-taf-project-truncated-wrapper-history-is-not-appended ()
  (with-taf-project-temp-dir (dir)
    (let ((file (han.path:join-path dir "history.jsonl")))
      (dolist (input (list "unterminated"
                           (with-output-to-string (out)
                             (dolist (field '("42" "/tmp" "taf-tool" "tool" "tool" "1.0" "1"
                                              "taf-tool" "/root" "/main" "" "" "success"
                                              "0" "run" "2" "only-one-argument"))
                               (write-string field out)
                               (write-char (code-char 0) out)))))
        (check-true (handler-case
                        (with-input-from-string (stream input)
                          (taf.core:system-record-wrapper-history file stream)
                          nil)
                      (error () t)))
        (check-false (probe-file file))))))

(deftest test-taf-project-flow-preserves-unchanged-declarations ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "steady" nil)
    (let* ((file (%taf-project-path "steady" "taffish.toml"))
           (text (format nil "~A~%~%[dependencies]~%# keep~%taf-demo = [\"1-r1\"]"
                         (han.os:load-string file))))
      (%taf-project-write-string file text)
      (%taf-project-write-string (%taf-project-path "steady" "src" "main.taf")
                                 (format nil "<taffish>~%[[taf: taf-demo-v1-r1 ]]~%"))
      (let ((before (han.host:file-info file)))
        (taf.core:project-build :start-dir (%taf-project-dir "steady") :verbose nil)
        (check-equal text (han.os:load-string file))
        (check-equal before (han.host:file-info file))))))

(deftest test-taf-project-flow-manifest-survives-failed-write ()
  (with-taf-project-temp-dir (dir)
    (let ((path (%taf-project-path "taffish.toml")))
      (%taf-project-write-string path "original")
      (dolist (failure '(:writing-dependencies :dependencies-staged))
        (let* ((reached nil)
               (taf.core::*build-transaction-test-hook*
                 (lambda (step)
                   (when (eq step failure)
                     (setf reached t)
                     (if (eq step :writing-dependencies)
                         (error "injected write failure")
                         ;; Exercise a real failed rename after successful close.
                         (delete-file (find "tmp" (han.path:directory-files dir)
                                            :key #'pathname-type :test #'equal)))))))
          (check-error (error)
            (taf.core::%build-write-dependencies path (han.host:file-info path) "changed"))
          (check-true reached)
          (check-equal "original" (han.os:load-string path))
          (check-equal 1 (length (han.path:directory-files dir)))))
      ;; A save by another writer must survive the stale update.
      (let ((original (han.host:file-info path)))
        (%taf-project-write-string path "newer edit")
        (check-error (error)
          (taf.core::%build-write-dependencies path original "stale"))
        (check-equal "newer edit" (han.os:load-string path))
        (check-equal 1 (length (han.path:directory-files dir)))))))

(deftest test-taf-project-build-flow-syncs-toml-dependencies ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "flow-deps" nil)
    (%taf-project-write-string
     (%taf-project-path "flow-deps" "taffish.toml")
     (format nil "~{~A~%~}"
             '("[package]"
               "name = \"flow-deps\""
               "kind = \"flow\""
               "version = \"0.1.0\""
               "release = 1"
               "license = \"Apache-2.0\""
               "main = \"src/main.taf\""
               ""
               "[repository]"
               "url = \"https://github.com/taffish/flow-deps\""
               ""
               "[command]"
               "name = \"taf-flow-deps\""
               ""
               "[runtime]"
               "pipe = false"
               "command_mode = false"
               ""
               "[dependencies]"
               "taf-dep-tool = \"0.1.0-r1\""
               "taf-stale-tool = \"9.9.9-r9\"")))
    (%taf-project-write-string
     (%taf-project-path "flow-deps" "src" "main.taf")
     "<taffish>
echo before
[[taf: taf-dep-tool --help]]
[[taf: taf-new-tool-v1.2.3-r4 --foo]]
echo after")
    (uiop:with-current-directory ((%taf-project-dir "flow-deps"))
      (let* ((result (taf.core:project-build
                      :start-dir (han.os:current-directory)
                      :verbose nil))
             (command (getf result :command))
             (dependencies (getf command :dependencies))
             (wrapper (han.os:load-string (getf command :command-file)))
             (source-toml (han.os:load-string
                           (han.path:join-path dir
                                               "flow-deps"
                                               "taffish.toml")))
             (snapshot-toml (han.os:load-string
                             (han.path:join-path (getf command :snapshot-dir)
                                                 "taffish.toml")))
             (project (taf.core:project-check (han.os:current-directory) nil)))
        (check-equal (length dependencies) 2)
        (check-equal (getf (first dependencies) :command) "taf-dep-tool")
        (check-equal (getf (first dependencies) :version) "0.1.0-r1")
        (check-equal (getf (second dependencies) :command) "taf-new-tool")
        (check-equal (getf (second dependencies) :version) "1.2.3-r4")
        (check-equal (%taf-project-string-contains-p
                      source-toml
                      "[dependencies]")
                     t)
        (check-equal (%taf-project-string-contains-p
                      source-toml
                      "taf-dep-tool = \"0.1.0-r1\"")
                     t)
        (check-equal (%taf-project-string-contains-p
                      source-toml
                      "taf-new-tool = \"1.2.3-r4\"")
                     t)
        (check-equal (%taf-project-string-contains-p
                      source-toml
                      "taf-stale-tool")
                     nil)
        (check-equal source-toml snapshot-toml)
        (check-equal (%taf-project-string-contains-p
                      wrapper
                      ".taf-deps")
                     nil)
        (check-equal (getf (first (getf project :dependencies)) :command)
                     "taf-dep-tool")))))

(deftest test-taf-project-build-flow-syncs-multiple-dependency-versions ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "flow-multi-deps" nil)
    (%taf-project-write-string
     (%taf-project-path "flow-multi-deps" "src" "main.taf")
     "<taffish>
echo 'step-1' | [[taf: taf-my-test-tool-v0.1.0-r1 cat]]
[[taf: taf-my-test-tool-v0.1.0-r1 uname -a]]
[[taf: taf-my-test-tool-v0.1.0-r1 echo 'END']] | [[taf: taf-my-test-tool-v0.1.0-r2 cat]]")
    (uiop:with-current-directory ((%taf-project-dir "flow-multi-deps"))
      (let* ((result (taf.core:project-build
                      :start-dir (han.os:current-directory)
                      :verbose nil))
             (command (getf result :command))
             (dependencies (getf command :dependencies))
             (source-toml (han.os:load-string
                           (han.path:join-path dir
                                               "flow-multi-deps"
                                               "taffish.toml")))
             (project (taf.core:project-check (han.os:current-directory) nil)))
        (check-equal (length dependencies) 2)
        (check-equal (getf (first dependencies) :command)
                     "taf-my-test-tool")
        (check-equal (getf (first dependencies) :version)
                     "0.1.0-r1")
        (check-equal (getf (second dependencies) :command)
                     "taf-my-test-tool")
        (check-equal (getf (second dependencies) :version)
                     "0.1.0-r2")
        (check-equal (%taf-project-string-contains-p
                      source-toml
                      "taf-my-test-tool = [\"0.1.0-r1\", \"0.1.0-r2\"]")
                     t)
        (check-equal (length (getf project :dependencies)) 2)))))

(deftest test-taf-project-build-recreates-missing-target ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "demo-build-no-target" nil)
    (uiop:delete-directory-tree
     (%taf-project-dir "demo-build-no-target" "target")
     :validate t
     :if-does-not-exist :ignore)
    (uiop:with-current-directory ((%taf-project-dir "demo-build-no-target"))
      (let* ((result (taf.core:project-build
                      :start-dir (han.os:current-directory)
                      :verbose nil))
             (command (getf result :command)))
        (check-true (probe-file (getf command :command-file)))
        (check-true (probe-file (getf command :snapshot-dir)))))))

(deftest test-taf-project-run-forwards-args-and-captures-output ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "demo-run" nil)
    (%taf-project-write-string
     (%taf-project-path "demo-run" "src" "main.taf")
     (format nil "ARGS~%<!(--/-n)name=world>~%RUN~%<shell>~%echo 'run: ::name::'~%"))
    (uiop:with-current-directory ((%taf-project-dir "demo-run" "src"))
      (let ((result (taf.core:project-run
                     :args '("--name" "alice")
                     :start-dir (han.os:current-directory)
                     :input nil
                     :output :string
                     :error-output :string)))
        (check-equal (getf result :exit-code) 0)
        (check-equal (%taf-project-string-contains-p
                      (getf result :stdout)
                      "run: alice")
                     t)))))

(deftest test-taf-project-run-readable-shell-file-preserves-streams-and-status ()
  (with-taf-project-temp-dir (dir)
    (let ((file (%taf-project-path "script ' $ example.sh"))
          (input (format nil "input~%")))
      (%taf-project-write-string file "test ! -x \"$0\" || exit 99
cat
echo diagnostic >&2
exit 29")
      (multiple-value-bind (out err status)
          (taf.core::%run-shell-file file (make-string-input-stream input) :string :string)
        (check-equal input out)
        (check-equal (format nil "diagnostic~%") err)
        (check-equal 29 status)))))

(deftest test-taf-project-run-descriptor-modes ()
  (check-equal :inherit (taf.core::%run-descriptor-mode 1))
  (check-equal :inherit (taf.core::%run-descriptor-mode 2))
  (check-equal :null (taf.core::%run-descriptor-mode 999999)))

(deftest test-taf-project-run-inherited-output-preserves-status ()
  (with-taf-project-temp-dir (dir)
    (let ((file (%taf-project-path "script.sh")))
      (dolist (case '(("exit 29" 29) ("kill -TERM $$" 143)))
        (%taf-project-write-string file (first case))
        (multiple-value-bind (out err code)
            (taf.core::%run-shell-file file nil :inherit :inherit)
          (check-equal (second case) code)
          (check-equal nil out)
          (check-equal nil err))))))

(deftest test-taf-project-run-default-does-not-inherit-stdin ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "demo-run-no-stdin" nil)
    (%taf-project-write-string
     (%taf-project-path "demo-run-no-stdin" "src" "main.taf")
     "RUN
<shell>
cat")
    (uiop:with-current-directory ((%taf-project-dir "demo-run-no-stdin"))
      (let ((result (taf.core:project-run
                     :start-dir (han.os:current-directory)
                     :output :string
                     :error-output :string)))
        (check-equal (getf result :exit-code) 0)
        (check-equal (getf result :stdout) "")))))

(deftest test-taf-project-run-keeps-stdin-for-runtime ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "demo-run-stdin" nil)
    (%taf-project-write-string
     (%taf-project-path "demo-run-stdin" "src" "main.taf")
     "RUN
<shell>
cat")
    (uiop:with-current-directory ((%taf-project-dir "demo-run-stdin"))
      (let* ((input (make-string-input-stream (format nil "pipe-data~%")))
             (result (taf.core:project-run
                      :start-dir (han.os:current-directory)
                      :input input
                      :output :string
                      :error-output :string)))
        (check-equal (getf result :exit-code) 0)
        (check-equal (getf result :stdout) (format nil "pipe-data~%"))))))

(deftest test-taf-project-publish-requires-ready-interface-before-mutations ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "contract-demo" '("--tool"))
    (let* ((root (%taf-project-dir "contract-demo"))
           (file (%taf-project-path "contract-demo" "docs" "interface.cwl"))
           (template (han.os:load-string file))
           (ready (%taf-project-help-v1))
           (state (%taf-project-publish-fake-state))
           (taf.core::*publish-journal-user-home* (%taf-project-dir "journal-home"))
           (taf.core::*publish-operation-adapter* (%taf-project-publish-fake-adapter state)))
      (flet ((reject (text expected)
               (if text
                   (%taf-project-write-string file text)
                   (delete-file file))
               (dolist (dry-run '(t nil))
                 (let ((message (%taf-project-error-string
                                 (lambda ()
                                   (taf.core:project-publish
                                    :start-dir root :dry-run dry-run :create-repo-p t
                                    :build-p t :verbose nil)))))
                   (unless (%taf-project-string-contains-p message expected)
                     (error "Expected publish failure containing ~S, got ~S (dry-run ~S)"
                            expected message dry-run))
                   (check-false (getf state :commit))
                   (check-false (getf state :repository-p))
                   (check-false (getf state :remote-tag))
                   (check-false (probe-file (%taf-project-path
                                             "contract-demo" "target" "taf-contract-demo-v0.1.0-r1")))))))
        (taffish.i18n:with-language ("en")
          (reject nil "missing docs/interface.cwl")
          (reject template "template")
          (reject (%taf-project-replace-substring template "\"template\"" "\"ready\"")
                  "docs/interface.cwl")
          (reject "{" "docs/interface.cwl")
          (dolist (change '(("help-v1" "help-v1-future" "/taffish:profile")
                            ("\"appName\": \"contract-demo\"" "\"appName\": \"wrong\"" "/taffish:app/appName")
                            ("\"command\": \"taf-contract-demo\"" "\"command\": \"other\"" "/taffish:app/command")
                            ("0.1.0-r1" "0.1.0-r2" "/taffish:app/version")
                            ("github.com/taffish/contract-demo" "github.com/other/contract-demo" "/taffish:app/repository")
                            ("\"completeness\": \"complete\"" "\"completeness\": \"partial\"" "requires a complete example")))
            (destructuring-bind (from to expected) change
              (reject (%taf-project-replace-substring ready from to) expected))))))))

(deftest test-taf-project-publish-requires-frozen-profile ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "contract-demo" '("--tool"))
    (let* ((root (%taf-project-dir "contract-demo"))
           (file (%taf-project-path "contract-demo" "docs" "interface.cwl"))
           (document (han.json:parse-json (%taf-project-help-v1)))
           (taf.core::*publish-operation-adapter*
             (%taf-project-publish-fake-adapter
              (%taf-project-publish-fake-state :repository-p t))))
      (dolist (profile '("help-v1-draft2" "help-v1-draft3" "help-v1-draft4" "help-v1-draft5" "help-v2"))
        (setf (gethash "taffish:profile" document) profile)
        (han.json:write-json-file file document)
        (check-error (error) (taf.core:project-check root nil))
        (check-error (error) (taf.core:project-publish :start-dir root :verbose nil)))
      (%taf-project-write-string file (%taf-project-help-v1))
      (check-equal :planned
                   (getf (taf.core:project-publish :start-dir root :verbose nil) :outcome)))))

(deftest test-taf-project-publish-dry-run-latest ()
  (with-taf-project-temp-dir (dir)
    (%taf-new-publishable-project
     "demo-publish"
     '("--version" "1.2.3" "--release" "2"))
    (uiop:with-current-directory ((%taf-project-dir "demo-publish"))
      (let ((result (taf.core:project-publish
                     :start-dir (han.os:current-directory)
                     :dry-run t
                     :remote-tags '("refs/tags/v1.2.3-r1")
                     :verbose nil)))
        (check-equal (getf result :dry-run) t)
        (check-equal (getf result :published-p) nil)
        (check-equal (getf result :tag) "v1.2.3-r2")
        (check-equal (getf result :channel) :latest)
        (check-equal (getf (getf result :remote-latest) :tag)
                     "v1.2.3-r1")
        (check-equal (%taf-project-string-contains-p
                      (format nil "~S" (getf result :commands))
                      "git")
                     t)))))

(deftest test-taf-project-publish-rejects-non-github-repository ()
  (with-taf-project-temp-dir (dir)
    (%taf-new-publishable-project
     "demo-publish-gitlab"
     '("--repo" "https://gitlab.example.org/group/demo-publish-gitlab"))
    (uiop:with-current-directory ((%taf-project-dir "demo-publish-gitlab"))
      (check-equal
       (%taf-project-signal-error-p
        (lambda ()
          (taf.core:project-publish
           :start-dir (han.os:current-directory)
           :dry-run t
           :remote-tags nil
           :verbose nil)))
       t))))

(deftest test-taf-project-publish-existing-tag-error ()
  (with-taf-project-temp-dir (dir)
    (%taf-new-publishable-project
     "demo-publish-existing"
     '("--version" "1.2.3" "--release" "2"))
    (uiop:with-current-directory ((%taf-project-dir "demo-publish-existing"))
      (check-equal
       (%taf-project-signal-error-p
        (lambda ()
          (taf.core:project-publish
           :start-dir (han.os:current-directory)
           :dry-run t
           :remote-tags '("refs/tags/v1.2.3-r2")
           :verbose nil)))
       t))))

(deftest test-taf-project-publish-latest-allows-older-version ()
  (with-taf-project-temp-dir (dir)
    (%taf-new-publishable-project
     "demo-publish-old"
     '("--version" "1.2.3" "--release" "2"))
    (uiop:with-current-directory ((%taf-project-dir "demo-publish-old"))
      (check-equal :planned
       (getf (taf.core:project-publish
           :start-dir (han.os:current-directory)
           :dry-run t
           :remote-tags '("refs/tags/v1.3.0-r1")
           :verbose nil)
             :outcome)))))

(deftest test-taf-project-publish-pre-allows-non-latest-version ()
  (with-taf-project-temp-dir (dir)
    (%taf-new-publishable-project
     "demo-publish-pre"
     '("--version" "1.2.3" "--release" "2"))
    (uiop:with-current-directory ((%taf-project-dir "demo-publish-pre"))
      (let ((result (taf.core:project-publish
                     :start-dir (han.os:current-directory)
                     :dry-run t
                     :channel :pre
                     :remote-tags '("refs/tags/v1.3.0-r1")
                     :verbose nil)))
        (check-equal (getf result :tag) "v1.2.3-r2")
        (check-equal (getf result :channel) :pre)
        (check-equal (getf (getf result :remote-latest) :tag)
                     "v1.3.0-r1")))))

(deftest test-taf-project-publish-dry-run-build-has-no-side-effect ()
  (with-taf-project-temp-dir (dir)
    (%taf-new-publishable-project
     "demo-publish-dry-build"
     '("--version" "1.2.3" "--release" "2"))
    (uiop:delete-directory-tree
     (%taf-project-dir "demo-publish-dry-build" "target")
     :validate t
     :if-does-not-exist :ignore)
    (uiop:with-current-directory ((%taf-project-dir "demo-publish-dry-build"))
      (let ((result (taf.core:project-publish
                     :start-dir (han.os:current-directory)
                     :dry-run t
                     :build-p t
                     :remote-tags '("refs/tags/v1.2.3-r1")
                     :verbose nil)))
        (check-equal (getf result :build) nil)
        (check-equal (getf result :build-status) :planned)
        (check-equal
         (getf (%taf-project-publish-phase result :build-ready) :status)
         :pending)
        (check-equal (probe-file (%taf-project-dir
                                  "demo-publish-dry-build" "target"))
                     nil)))))

(deftest test-taf-project-publish-rejects-placeholder-license ()
  (with-taf-project-temp-dir (dir)
    (%taf-new-publishable-project
     "demo-publish-placeholder-license"
     '("--version" "1.2.3" "--release" "2"))
    (%taf-project-write-string
     (%taf-project-path "demo-publish-placeholder-license" "LICENSE")
     "Apache License 2.0 placeholder.
Please replace this file before publishing.")
    (uiop:with-current-directory ((%taf-project-dir
                                   "demo-publish-placeholder-license"))
      (check-equal
       (%taf-project-signal-error-p
        (lambda ()
          (taf.core:project-publish
           :start-dir (han.os:current-directory)
           :dry-run t
           :remote-tags '("refs/tags/v1.2.3-r1")
           :verbose nil)))
       t))))

(deftest test-taf-project-publish-repository-not-found-output ()
  (check-equal
   (taf.core::%publish-repository-not-found-output-p
    nil
    "remote: Repository not found.")
   t)
  (check-equal
   (taf.core::%publish-repository-not-found-output-p
    "GraphQL: Could not resolve to a Repository"
    nil)
   t)
  (check-equal
   (taf.core::%publish-repository-not-found-output-p
    "fatal: Authentication failed"
    nil)
   nil))

(deftest test-taf-project-publish-normalize-repo-visibility ()
  (check-equal (taf.core::%normalize-publish-repo-visibility nil) :public)
  (check-equal (taf.core::%normalize-publish-repo-visibility :public) :public)
  (check-equal (taf.core::%normalize-publish-repo-visibility "private") :private)
  (check-equal
   (%taf-project-signal-error-p
    (lambda ()
      (taf.core::%normalize-publish-repo-visibility :internal)))
   t))

(deftest test-taf-project-publish-plan-create-repo ()
  (let ((commands
          (taf.core::%publish-plan-commands
           "https://github.com/taffish/demo-publish-plan"
           "v1.2.3-r4"
           "Publish demo"
           t
           :private
           nil
           t)))
    (check-equal (fourth commands) '("git" "commit" "-m" "Publish demo" "[if changed]"))
    (check-equal
     (fifth commands)
     '("gh" "repo" "create" "taffish/demo-publish-plan"
       "--private" "[if missing]"))
    (check-equal
     (sixth commands)
     '("gh" "api" "-X" "PUT"
       "repos/taffish/demo-publish-plan/immutable-releases"
       "[if creating repo]"))
    (check-equal
     (seventh commands)
     '("gh" "api" "-X" "POST"
       "repos/taffish/demo-publish-plan/rulesets"
       "--input" "taffish-release-tag-ruleset.json"
       "[if creating repo]"))))

(deftest test-taf-project-publish-plan-create-repo-no-lock ()
  (let ((commands
          (taf.core::%publish-plan-commands
           "https://github.com/taffish/demo-publish-plan"
           "v1.2.3-r4"
           "Publish demo"
           t
           :public
           nil
           nil)))
    (check-equal 8 (length commands))
    (check-equal (first commands) '("git" "init" "[if needed]"))
    (check-equal
     (fifth commands)
     '("gh" "repo" "create" "taffish/demo-publish-plan"
       "--public" "[if missing]"))
    (check-equal
     (subseq commands 5)
     '(("git" "push" "--no-follow-tags" "origin" "<release-commit>:refs/heads/<branch>")
       ("git" "tag" "v1.2.3-r4" "<release-commit>")
       ("git" "push" "--no-follow-tags" "origin" "<tag-object>:refs/tags/v1.2.3-r4")))))

(deftest test-taf-project-publish-release-tag-ruleset-json ()
  (let* ((ruleset (taf.core::%publish-release-tag-ruleset))
         (conditions (han.json:get-json ruleset "conditions"))
         (ref-name (han.json:get-json conditions "ref_name"))
         (include (han.json:get-json ref-name "include"))
         (rules (han.json:get-json ruleset "rules")))
    (check-equal (han.json:get-json ruleset "name") "TAFFISH release tag lock")
    (check-equal (han.json:get-json ruleset "target") "tag")
    (check-equal (han.json:get-json ruleset "enforcement") "active")
    (check-equal (aref include 0) "refs/tags/v*")
    (check-equal (length rules) 2)
    (check-equal (han.json:get-json (aref rules 0) "type") "update")
    (check-equal (han.json:get-json (aref rules 1) "type") "deletion")))

(deftest test-taf-project-publish-release-file-dry-run ()
  (with-taf-project-temp-dir (dir)
    (%taf-new-publishable-project
     "demo-publish-release"
     '("--version" "1.2.3" "--release" "2"))
    (%taf-project-write-string
     (%taf-project-path "demo-publish-release" "release.md")
     "# fix image mismatch

This release fixes the container image tag.")
    (uiop:with-current-directory ((%taf-project-dir "demo-publish-release"))
      (let* ((result (%taf-project-offline-release-plan
                      (han.os:current-directory) '("refs/tags/v1.2.3-r1")))
             (release (getf result :release))
             (commands (format nil "~S" (getf result :commands))))
        (check-equal (getf release :message) "fix image mismatch")
        (check-equal (getf release :file-display) "release.md")
        (check-equal (%taf-project-string-contains-p
                      (getf release :notes)
                      "container image tag")
                     t)
        (check-equal (%taf-project-string-contains-p
                      (getf result :commit-message)
                      ": fix image mismatch")
                     t)
        (check-equal (%taf-project-string-contains-p
                      commands
                      "release")
                     t)
        (check-equal (%taf-project-string-contains-p
                      commands
                      "release.md")
                     t)
        (check-equal (%taf-project-string-contains-p
                      commands
                      "rm")
                     t)))))

(deftest test-taf-project-publish-release-file-allows-todo-word ()
  (with-taf-project-temp-dir (dir)
    (%taf-new-publishable-project
     "demo-publish-release-todo-word"
     '("--version" "1.2.3" "--release" "2"))
    (%taf-project-write-string
     (%taf-project-path "demo-publish-release-todo-word" "release.md")
     "# autodock-vina todo wording

This release mentions a todo-like upstream word, but it is not the default template.")
    (uiop:with-current-directory ((%taf-project-dir "demo-publish-release-todo-word"))
      (let* ((result (%taf-project-offline-release-plan
                      (han.os:current-directory) '("refs/tags/v1.2.3-r1")))
             (release (getf result :release)))
        (check-equal (getf release :message) "autodock-vina todo wording")
        (check-equal (%taf-project-string-contains-p
                      (getf release :notes)
                      "todo-like upstream word")
                     t)))))

(deftest test-taf-project-publish-release-file-missing-error ()
  (with-taf-project-temp-dir (dir)
    (%taf-new-publishable-project "demo-publish-release-missing" nil)
    (delete-file (%taf-project-path "demo-publish-release-missing" "release.md"))
    (uiop:with-current-directory ((%taf-project-dir "demo-publish-release-missing"))
      (check-equal
       (%taf-project-signal-error-p
        (lambda ()
          (taf.core:project-publish
           :start-dir (han.os:current-directory)
           :dry-run t
           :release-p t
           :remote-tags nil
           :verbose nil)))
       t))))

(deftest test-taf-project-publish-release-template-error ()
  (with-taf-project-temp-dir (dir)
    (%taf-new-publishable-project "demo-publish-release-template" nil)
    (uiop:with-current-directory ((%taf-project-dir "demo-publish-release-template"))
      (check-equal
       (%taf-project-signal-error-p
        (lambda ()
          (taf.core:project-publish
           :start-dir (han.os:current-directory)
           :dry-run t
           :release-p t
           :remote-tags nil
           :verbose nil)))
       t))))

(deftest test-taf-project-publish-release-empty-error ()
  (with-taf-project-temp-dir (dir)
    (%taf-new-publishable-project "demo-publish-release-empty" nil)
    (%taf-project-write-string
     (%taf-project-path "demo-publish-release-empty" "release.md")
     "")
    (uiop:with-current-directory ((%taf-project-dir "demo-publish-release-empty"))
      (check-equal
       (%taf-project-signal-error-p
        (lambda ()
          (taf.core:project-publish
           :start-dir (han.os:current-directory)
           :dry-run t
           :release-p t
           :remote-tags nil
           :verbose nil)))
       t))))

(deftest test-taf-project-publish-noninteractive-git-env ()
  (let ((env (taf.core::%publish-noninteractive-env-args)))
    (dolist (item '("LC_ALL=C"
                    "LANG=C"
                    "LANGUAGE=C"
                    "GIT_TERMINAL_PROMPT=0"
                    "GIT_ASKPASS="
                    "SSH_ASKPASS="
                    "GH_PROMPT_DISABLED=1"
                    "GH_NO_UPDATE_NOTIFIER=1"
                    "GIT_SSH_COMMAND=ssh -o BatchMode=yes"))
      (check-equal (not (null (member item env :test #'string=))) t))))

(deftest test-taf-project-publish-env-program-is-executable ()
  (let ((env-program (taf.core::%publish-env-program)))
    (check-true (stringp env-program))
    (check-equal (han.path:->namestring (uiop:file-exists-p env-program))
                 env-program)))

(deftest test-taf-project-publish-digest-preserves-utf8-and-line-endings ()
  ;; The BOM, CRLF, embedded NUL and decomposed accent all affect the journal key.
  (let ((text (map 'string #'han.host:unicode-scalar-char
                   '(#xfeff #x6c49 #x1f41f 13 10 65 0 101 #x301))))
    (check-equal
     "c937472e19df9c2aa9e6589970220ee97cf9eedff939eaa1e418b3a2d915026e"
     (taf.core::%publish-sha256 text))))

(deftest test-taf-project-publish-sha256-portable-known-vectors ()
  (check-equal
   (taf.core::%publish-sha256 "")
   "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
  (check-equal
   (taf.core::%publish-sha256 "abc")
   "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
  (check-equal
   (taf.core::%publish-sha256 "中文")
   "72726d8818f693066ceb69afa364218b692e62ea92b385782363780f47529c21")
  (check-equal
   (taf.core::%publish-sha256 "A😀Z")
   "0cfdf4f787538630ab2f98a43b709fb744c6380b0cf350ef895d270a04eecd83"))

(deftest test-taf-project-publish-normalizes-release-note-transport-newlines ()
  (let ((canonical (format nil "# Release title~%~%Release body.")))
    (dolist (equivalent
             (list canonical
                   (format nil "~A~%" canonical)
                   (format nil "~A~%~%" canonical)
                   (format nil
                           "# Release title~C~C~C~CRelease body.~C~C"
                           #\Return #\Newline #\Return #\Newline
                           #\Return #\Newline)))
      (check-equal (taf.core::%publish-normalize-notes equivalent)
                   canonical))
    (check-false
     (string= (taf.core::%publish-normalize-notes canonical)
              (taf.core::%publish-normalize-notes
               (format nil "# Release title~%~%Release body. "))))
    (check-false
     (string= (taf.core::%publish-normalize-notes canonical)
              (taf.core::%publish-normalize-notes
               (format nil "# Release title~%~%Changed body."))))))

(deftest test-taf-project-publish-finds-remote-ref-pairs-portably ()
  (let* ((branch-commit "1111111111111111111111111111111111111111")
         (tag-object "2222222222222222222222222222222222222222")
         (tag-commit "3333333333333333333333333333333333333333")
         (refs (list
                (cons branch-commit "refs/heads/main")
                (cons tag-object "refs/tags/v1.2.3-r2")
                (cons tag-commit "refs/tags/v1.2.3-r2^{}"))))
    (check-equal
     (taf.core::%publish-find-ref "refs/heads/main" refs)
     (cons branch-commit "refs/heads/main"))
    (check-equal
     (taf.core::%publish-remote-tag-commit-from-refs refs "v1.2.3-r2")
     tag-commit)
    (check-equal
     (taf.core::%publish-remote-tag-commit-from-refs refs "v9.9.9-r9")
     nil)))

(deftest test-taf-project-publish-requires-own-git-worktree ()
  (with-taf-project-temp-dir (dir)
    (with-taf-project-publish-fake ("nested-app" state journal-home)
      (let ((app (%taf-project-dir "nested-app"))
            (src (%taf-project-dir "nested-app" "src")))
        (flet ((publish (dry-run)
                 (taf.core:project-publish :start-dir src :dry-run dry-run
                                           :create-repo-p t :verbose nil)))
          (check-equal :planned (getf (publish t) :outcome))
          (let ((parent-head (%taf-project-publish-init-git-repository
                              (han.path:->namestring dir))))
            (setf (getf state :operations) nil)
            (taffish.i18n:with-language ("en")
              (dolist (dry-run '(t nil))
                (let ((message (%taf-project-error-string (lambda () (publish dry-run)))))
                  (check-true (%taf-project-string-contains-p message "enclosing Git worktree"))
                  (check-true (%taf-project-string-contains-p message "git init"))
                  (check-false (getf state :operations))
                  (check-false (probe-file journal-home)))))
            (check-equal parent-head (taf.core::%publish-head-commit (han.path:->namestring dir))))
          (taf.core::%publish-run-git/checked (han.path:->namestring app) '("init"))
          (check-equal :planned (getf (publish t) :outcome)))))))

(deftest test-taf-project-publish-allows-linked-worktree ()
  (with-taf-project-temp-dir (dir)
    (with-taf-project-publish-fake ("linked-app" state journal-home)
      (let ((app (han.path:->namestring (%taf-project-dir "linked-app")))
            (linked (han.path:->namestring (%taf-project-dir "linked-checkout"))))
        (%taf-project-publish-init-git-repository app)
        (taf.core::%publish-run-git/checked app '("add" "-A"))
        (taf.core::%publish-run-git/checked app '("commit" "-m" "Add app sources"))
        (taf.core::%publish-run-git/checked
         app (list "worktree" "add" "-b" "publish-test" linked "HEAD"))
        (check-equal :planned
                     (getf (taf.core:project-publish
                            :start-dir (%taf-project-dir "linked-checkout" "src")
                            :dry-run t :create-repo-p t :verbose nil)
                           :outcome))))))

(deftest test-taf-project-publish-rejects-unreadable-worktree ()
  (with-taf-project-temp-dir (dir)
    (with-taf-project-publish-fake ("broken-app" state journal-home)
      (let ((start (%taf-project-dir "broken-app" "src")))
        (%taf-project-write-string (%taf-project-path "broken-app" ".git")
                                   (format nil "gitdir: missing-worktree~%"))
        (taffish.i18n:with-language ("en")
          (dolist (dry-run '(t nil))
            (let ((message (%taf-project-error-string
                            (lambda ()
                              (taf.core:project-publish :start-dir start :dry-run dry-run
                                                        :create-repo-p t :verbose nil)))))
              (check-true (%taf-project-string-contains-p message "Could not determine the Git worktree"))
              (check-false (getf state :operations))
              (check-false (probe-file journal-home)))))))))

(deftest test-taf-project-publish-local-tag-is-missing-before-git-init ()
  (with-taf-project-temp-dir (dir)
    (let ((state
            (taf.core::%publish-local-tag-commit
             (han.path:->namestring dir) "v0.1.0-r1")))
      (check-equal (getf state :state) :missing)
      (check-true
       (%taf-project-string-contains-p
        (getf state :evidence) "not a Git worktree")))))

(deftest test-taf-project-publish-local-tag-is-missing-after-git-init ()
  (with-taf-project-temp-dir (dir)
    (let* ((root (han.path:->namestring dir))
           (head (%taf-project-publish-init-git-repository root))
           (state (taf.core::%publish-local-tag-commit root "v0.1.0-r1")))
      (check-true (not (null head)))
      (check-equal (getf state :state) :missing)
      (check-true
       (%taf-project-string-contains-p
        (getf state :evidence) "local tag v0.1.0-r1 is missing")))))

(deftest test-taf-project-publish-local-tag-resolves-exact-commit ()
  (with-taf-project-temp-dir (dir)
    (let* ((root (han.path:->namestring dir))
           (head (%taf-project-publish-init-git-repository root))
           (tag "v0.1.0-r1"))
      (taf.core::%publish-run-git/checked root (list "tag" tag "HEAD"))
      (let ((state (taf.core::%publish-local-tag-commit root tag)))
        (check-equal (getf state :state) :matching)
        (check-equal (getf state :commit) head)))))

(deftest test-taf-project-publish-annotated-tag-uses-original-object ()
  (with-taf-project-temp-dir (dir)
    (let* ((root (han.path:->namestring dir))
           (original (%taf-project-publish-init-git-repository root))
           (tag "v0.1.0-r1"))
      (flet ((git (&rest args) (taf.core::%publish-run-git/checked root args)))
        (git "tag" "-a" tag "-m" "Original release" original)
        (git "commit" "--allow-empty" "-m" "Later revision")
        (git "tag" "-a" "alternate" "-m" "Alternate tag" "HEAD")
        (git "replace" "refs/tags/v0.1.0-r1" "refs/tags/alternate")
        (multiple-value-bind (out err status)
            (han.os:run-program
             (list (taf.core::%publish-env-program) "-u" "GIT_NO_REPLACE_OBJECTS"
                   (taf.core::%publish-git-program) "-C" root "-c" "core.useReplaceRefs=true"
                   "rev-parse" "refs/tags/v0.1.0-r1^{commit}")
             :output :string :error-output :string)
          (declare (ignore err))
          (check-equal status 0)
          (check-equal (taf.core::%publish-trim-output out) (taf.core::%publish-head-commit root)))
        (let ((state (taf.core::%publish-local-tag-commit root tag)))
          (check-equal (getf state :state) :matching)
          (check-equal (getf state :commit) original))))))

(deftest test-taf-project-publish-local-noncommit-tag-is-conflicting ()
  (with-taf-project-temp-dir (dir)
    (let* ((root (han.path:->namestring dir))
           (tag "v0.1.0-r1")
           (blob-file (han.path:join-path root "blob.txt")))
      (%taf-project-publish-init-git-repository root)
      (%taf-project-write-string blob-file "not a commit\n")
      (multiple-value-bind (out err code)
          (taf.core::%publish-run-git
           root (list "hash-object" "-w" (han.path:->namestring blob-file)))
        (declare (ignore err))
        (check-equal code 0)
        (taf.core::%publish-run-git/checked
         root
         (list "update-ref"
               (format nil "refs/tags/~A" tag)
               (taf.core::%publish-trim-output out))))
      (let ((state (taf.core::%publish-local-tag-commit root tag)))
        (check-equal (getf state :state) :conflicting)
        (check-true
         (%taf-project-string-contains-p
          (getf state :evidence) "does not resolve to a commit")))
      (taf.core::%publish-run-git/checked
       root '("remote" "add" "origin"
              "https://github.com/taffish/local-tag-conflict"))
      (let ((state
              (taf.core::%publish-default-inspect-commit
               (list :root root
                     :repository-url
                     "https://github.com/taffish/local-tag-conflict"
                     :tag tag
                     :remote-tags-override '("v9.9.9-r1")
                     :prompt-p nil
                     :target-commit nil))))
        (check-equal (getf state :state) :conflicting)
        (check-true
         (%taf-project-string-contains-p
          (getf state :evidence) "does not resolve to a commit"))))))

(deftest test-taf-project-publish-state-machine-first-run-and-safe-noop ()
  (with-taf-project-temp-dir (dir)
    (with-taf-project-publish-fake
        ("publish-state-machine" state journal-home)
      (let* ((project-dir (%taf-project-dir "publish-state-machine"))
             (first (taf.core:project-publish
                     :start-dir project-dir
                     :dry-run nil
                     :create-repo-p t
                     :release-p t
                     :verbose nil))
             (journal (taf.core::%publish-journal-file
                       "https://github.com/taffish/publish-state-machine"
                       "v1.2.3-r2")))
        (check-equal (getf first :published-p) t)
        (check-equal (getf first :outcome) :created)
        (check-equal (getf first :complete-p) t)
        (let ((operations (reverse (getf state :operations))))
          (check-true (< (position :create-commit operations)
                         (position :verify-commit-interface operations)
                         (position :create-repository operations)
                         (position :create-policy operations)
                         (position :create-branch operations))))
        (check-equal
         (mapcar (lambda (phase) (getf phase :id)) (getf first :phases))
         '(:project-validated
           :commit-ready
           :repository-ready
           :repository-policy-ready
           :branch-pushed
           :local-tag-ready
           :remote-tag-ready
           :github-release-ready
           :publish-complete))
        (check-true (han.path:file-exists-p journal))
        (setf (getf state :operations) nil)
        (let* ((taf.core::*publish-operation-adapter*
                 (%taf-project-publish-fake-adapter state))
               (second (taf.core:project-publish
                        :start-dir project-dir
                        :dry-run nil
                        :create-repo-p t
                        :release-p t
                        :verbose nil)))
          (check-equal (getf second :outcome) :skipped)
          (check-equal (getf second :complete-p) t)
          (check-true (member :verify-commit-interface (getf state :operations)))
          (dolist (mutation '(:create-repository
                              :create-policy
                              :create-commit
                              :create-branch
                              :create-local-tag
                              :create-remote-tag
                              :create-release))
            (check-false (member mutation (getf state :operations)))))))))

(deftest test-taf-project-publish-rejects-unverified-commit-before-remote-write ()
  (with-taf-project-temp-dir (dir)
    (with-taf-project-publish-fake ("publish-unverified" state journal-home)
      (let* ((adapter taf.core::*publish-operation-adapter*)
             (taf.core::*publish-operation-adapter*
               (lambda (operation context)
                 (if (eq operation :verify-commit-interface)
                     (progn
                       (check-equal "commit-a" (getf context :target-commit))
                       (error "invalid interface in candidate commit"))
                     (funcall adapter operation context)))))
        (let ((message (%taf-project-error-string
                        (lambda ()
                          (taf.core:project-publish :start-dir (%taf-project-dir "publish-unverified")
                                                    :dry-run nil :create-repo-p t
                                                    :release-p t :verbose nil)))))
          (check-true (%taf-project-string-contains-p message "invalid interface in candidate commit"))
          (check-equal "commit-a" (getf state :commit))
          (dolist (mutation '(:create-repository :create-policy :create-branch
                              :create-local-tag :create-remote-tag :create-release))
            (check-false (member mutation (getf state :operations)))))))))

(deftest test-taf-project-publish-waits-for-new-repository-readiness ()
  (with-taf-project-temp-dir (dir)
    (with-taf-project-publish-fake
        ("publish-repository-readiness" state journal-home)
      (setf (getf state :repository-readiness-misses) 2)
      (let* ((project-dir (%taf-project-dir "publish-repository-readiness"))
             (taf.core::*publish-repository-readiness-delays* '(0 0))
             (result (taf.core:project-publish
                      :start-dir project-dir
                      :dry-run nil
                      :create-repo-p t
                      :release-p t
                      :verbose nil))
             (journal-file
               (taf.core::%publish-journal-file
                "https://github.com/taffish/publish-repository-readiness"
                "v1.2.3-r2"))
             (journal (han.json:read-json-file journal-file)))
        (check-equal (getf result :complete-p) t)
        (check-equal
         (count :create-repository (getf state :operations) :test #'eql)
         1)
        (check-equal
         (count :inspect-repository (getf state :operations) :test #'eql)
         4)
        (check-equal
         (han.json:get-json journal "repository_created") t)))))

(deftest test-taf-project-publish-repository-readiness-wait-is-bounded ()
  (with-taf-project-temp-dir (dir)
    (with-taf-project-publish-fake
        ("publish-repository-not-ready" state journal-home)
      (setf (getf state :repository-readiness-misses) 99)
      (let* ((project-dir (%taf-project-dir "publish-repository-not-ready"))
             (taf.core::*publish-repository-readiness-delays* '(0 0))
             (message
               (%taf-project-error-string
                (lambda ()
                  (taf.core:project-publish
                   :start-dir project-dir
                   :dry-run nil
                   :create-repo-p t
                   :release-p t
                   :verbose nil)))))
        (check-true
         (%taf-project-string-contains-p
          message "CREATE-REPOSITORY did not reach the required state"))
        (check-equal
         (count :create-repository (getf state :operations) :test #'eql)
         1)
        (check-equal
         (count :inspect-repository (getf state :operations) :test #'eql)
         4)))))

(deftest test-taf-project-publish-missing-repository-without-create-does-not-wait ()
  (with-taf-project-temp-dir (dir)
    (with-taf-project-publish-fake
        ("publish-repository-no-create" state journal-home)
      (let* ((project-dir (%taf-project-dir "publish-repository-no-create"))
             (taf.core::*publish-repository-readiness-delays* '(0 0 0))
             (message
               (%taf-project-error-string
                (lambda ()
                  (taf.core:project-publish
                   :start-dir project-dir
                   :dry-run nil
                   :create-repo-p nil
                   :release-p t
                   :verbose nil)))))
        (check-true
         (%taf-project-string-contains-p message "does not exist"))
        (check-equal
         (count :inspect-repository (getf state :operations) :test #'eql)
         1)
        (check-equal
         (count :create-repository (getf state :operations) :test #'eql)
         0)))))

(deftest test-taf-project-publish-preflight-allows-correction-before-build ()
  (with-taf-project-temp-dir (dir)
    (with-taf-project-publish-fake ("publish-correct" state journal-home)
      (let* ((root (%taf-project-dir "publish-correct"))
             (file (taf.core::%publish-journal-file
                    "https://github.com/taffish/publish-correct" "v1.2.3-r2"))
             (history (han.path:join-path journal-home "logs" "history.jsonl"))
             (at-build nil)
             (taf.core::*publish-build-runner*
               (lambda (&rest args)
                 (declare (ignore args))
                 (setf at-build (han.json:parse-json-file file))
                 (error "stop at build"))))
        (flet ((attempt (&rest options)
                 (%taf-project-error-string
                  (lambda ()
                    (apply #'taf.core:project-publish :start-dir root
                           :dry-run nil :verbose nil options)))))
          (check-true (search "--create-repo" (attempt)))
          (check-false (probe-file file))
          (check-true (search "\"status\":\"failed\"" (han.os:load-string history)))
          (setf (getf state :outage-operation) :inspect-repository)
          (check-true (search "[publish:unavailable]" (attempt :create-repo-p t :build-p t)))
          (check-false (or at-build (probe-file file)))
          (setf (getf state :outage-operation) nil)
          (check-true (search "stop at build"
                              (attempt :create-repo-p t :build-p t :release-p t
                                       :channel :pre :repo-visibility :private :lock-repo-p nil)))
          (check-equal "project-validated" (han.json:get-json at-build "last_confirmed_stage"))
          (check-equal "private" (han.json:get-json at-build "visibility"))
          (check-equal "pre" (han.json:get-json at-build "channel"))
          (check-true (han.json:get-json at-build "build_requested"))
          (check-false (member :create-commit (getf state :operations)))
          (check-true (search "[publish:conflict]" (attempt))))))))

(deftest test-taf-project-publish-preflight-preserves-ambiguous-journal ()
  (with-taf-project-temp-dir (dir)
    (with-taf-project-publish-fake ("publish-ambiguous" state journal-home)
      (let* ((root (%taf-project-dir "publish-ambiguous"))
             (file (taf.core::%publish-journal-file
                    "https://github.com/taffish/publish-ambiguous" "v1.2.3-r2"))
             (adapter taf.core::*publish-operation-adapter*)
             (taf.core::*publish-operation-adapter*
               (lambda (op context)
                 (when (eq op :create-commit)
                   (check-true (probe-file file)))
                 (when (eq op :verify-commit-interface)
                   (error "candidate rejected"))
                 (funcall adapter op context))))
        (flet ((attempt (&rest options)
                 (%taf-project-error-string
                  (lambda ()
                    (apply #'taf.core:project-publish :start-dir root
                           :verbose nil :release-p t options)))))
          (setf (getf state :repository-p) t)
          (check-true (search "candidate rejected" (attempt :dry-run nil)))
          (check-equal "commit-a" (getf state :commit))
          ;; A real local commit can precede its confirmation in a v1 journal.
          (let ((record (han.json:parse-json-file file)))
            (check-equal :null (han.json:get-json record "commit"))
            (check-equal "project-validated" (han.json:get-json record "last_confirmed_stage"))
            (han.json:write-json-file file record :indent 4))
          (let ((before (han.os:load-string file)))
            (setf taf.core::*publish-operation-adapter* adapter
                  (getf state :repository-p) nil)
            (let ((message (attempt :dry-run nil)))
              (check-true (search "[publish:failed]" message))
              (check-false (search "--create-repo" message)))
            (let* ((preview (taf.core:project-publish :start-dir root :dry-run t
                                                      :verbose nil :release-p t))
                   (phase (%taf-project-publish-phase preview :repository-ready)))
              (check-equal :pending (getf phase :status))
              (check-false (search "--create-repo" (getf phase :evidence))))
            (setf (getf state :operations) nil)
            (dolist (dry '(t nil))
              (check-true (search "create_repository"
                                  (attempt :dry-run dry :create-repo-p t))))
            (check-false (getf state :operations))
            (check-equal before (han.os:load-string file))))))))

(deftest test-taf-project-publish-build-runs-once-and-skips-after-release-identity ()
  (with-taf-project-temp-dir (dir)
    (with-taf-project-publish-fake
        ("publish-build-once" state journal-home)
      (let* ((project-dir (%taf-project-dir "publish-build-once"))
             (build-count 0)
             (taf.core::*publish-build-runner*
               (lambda (&key command-p image-p start-dir verbose)
                 (declare (ignore command-p image-p verbose))
                 (incf build-count)
                 (taf.core:project-build
                  :start-dir start-dir :verbose nil)))
             (first (taf.core:project-publish
                     :start-dir project-dir
                     :dry-run nil
                     :build-p t
                     :create-repo-p t
                     :release-p t
                     :verbose nil)))
        (check-equal build-count 1)
        (check-equal (getf first :build-status) :rebuilt)
        (check-equal
         (getf (%taf-project-publish-phase first :build-ready) :status)
         :ready)
        (let* ((command (getf (getf first :build) :command))
               (wrapper (getf command :command-file))
               (snapshot (getf command :snapshot-dir))
               (wrapper-digest (taf.core::%project-sha256-file wrapper))
               (snapshot-digest (taf.core::%build-snapshot-digest snapshot))
               (taf.core::*publish-operation-adapter*
                 (%taf-project-publish-fake-adapter state))
               (second (taf.core:project-publish
                        :start-dir project-dir
                        :dry-run nil
                        :build-p t
                        :create-repo-p t
                        :release-p t
                        :verbose nil)))
          (check-equal build-count 1)
          (check-equal (getf second :build) nil)
          (check-equal (getf second :build-status) :release-established)
          (check-equal
           (getf (%taf-project-publish-phase second :build-ready) :status)
           :skipped)
          (check-equal (taf.core::%project-sha256-file wrapper)
                       wrapper-digest)
          (check-equal (taf.core::%build-snapshot-digest snapshot)
                       snapshot-digest))))))

(deftest test-taf-project-publish-build-dirty-release-identity-fails-before-build ()
  (with-taf-project-temp-dir (dir)
    (with-taf-project-publish-fake
        ("publish-build-dirty" state journal-home)
      (let* ((project-dir (%taf-project-dir "publish-build-dirty"))
             (build-count 0)
             (taf.core::*publish-build-runner*
               (lambda (&key command-p image-p start-dir verbose)
                 (declare (ignore command-p image-p verbose))
                 (incf build-count)
                 (taf.core:project-build
                  :start-dir start-dir :verbose nil)))
             (first (taf.core:project-publish
                     :start-dir project-dir
                     :dry-run nil
                     :build-p t
                     :create-repo-p t
                     :release-p t
                     :verbose nil))
             (command (getf (getf first :build) :command))
             (wrapper (getf command :command-file))
             (wrapper-digest (taf.core::%project-sha256-file wrapper)))
        (check-equal build-count 1)
        (%taf-project-write-string
         (%taf-project-path "publish-build-dirty" "src" "main.taf")
         "<taffish>\necho dirty-after-release")
        (let* ((base-adapter (%taf-project-publish-fake-adapter state))
               (taf.core::*publish-operation-adapter*
                 (lambda (operation context)
                   (if (eql operation :inspect-commit)
                       (%taf-project-publish-fake-result
                        :conflicting
                        "project changed after the release commit was established")
                       (funcall base-adapter operation context))))
               (message
                 (%taf-project-error-string
                  (lambda ()
                    (taf.core:project-publish
                     :start-dir project-dir
                     :dry-run nil
                     :build-p t
                     :create-repo-p t
                     :release-p t
                     :verbose nil)))))
          (check-true
           (%taf-project-string-contains-p
            message "project changed after the release commit"))
          (check-equal build-count 1)
          (check-equal (taf.core::%project-sha256-file wrapper)
                       wrapper-digest))))))

(deftest test-taf-project-publish-build-resume-never-runs-build-twice ()
  (with-taf-project-temp-dir (dir)
    (loop for mutation in '(:create-commit
                            :create-branch
                            :create-local-tag
                            :create-remote-tag
                            :create-release)
          for index from 1
          for project-name = (format nil "publish-build-resume-~D" index)
          do
             (with-taf-project-publish-fake
                 (project-name state journal-home :interrupt-after mutation)
               (let* ((project-dir (%taf-project-dir project-name))
                      (build-count 0)
                      (taf.core::*publish-build-runner*
                        (lambda (&key command-p image-p start-dir verbose)
                          (declare (ignore command-p image-p verbose))
                          (incf build-count)
                          (taf.core:project-build
                           :start-dir start-dir :verbose nil))))
                 (check-true
                  (%taf-project-error-string
                   (lambda ()
                     (taf.core:project-publish
                      :start-dir project-dir
                      :dry-run nil
                      :build-p t
                      :create-repo-p t
                      :release-p t
                      :verbose nil))))
                 (check-equal build-count 1)
                 (let* ((taf.core::*publish-operation-adapter*
                          (%taf-project-publish-fake-adapter state))
                        (result (taf.core:project-publish
                                 :start-dir project-dir
                                 :dry-run nil
                                 :build-p t
                                 :create-repo-p t
                                 :release-p t
                                 :verbose nil)))
                   (check-equal (getf result :outcome) :resumed)
                   (check-equal build-count 1)
                   (check-equal (getf result :build-status)
                                :release-established)))))))

(deftest test-taf-project-publish-build-intent-must-match-journal ()
  (with-taf-project-temp-dir (dir)
    (with-taf-project-publish-fake
        ("publish-build-intent" state journal-home
         :interrupt-after :create-commit)
      (let* ((project-dir (%taf-project-dir "publish-build-intent"))
             (build-count 0)
             (taf.core::*publish-build-runner*
               (lambda (&key command-p image-p start-dir verbose)
                 (declare (ignore command-p image-p verbose))
                 (incf build-count)
                 (taf.core:project-build
                  :start-dir start-dir :verbose nil))))
        (%taf-project-error-string
         (lambda ()
           (taf.core:project-publish
            :start-dir project-dir
            :dry-run nil
            :build-p t
            :create-repo-p t
            :release-p t
            :verbose nil)))
        (check-equal build-count 1)
        (let ((taf.core::*publish-operation-adapter*
                (%taf-project-publish-fake-adapter state))
              (message
                (%taf-project-error-string
                 (lambda ()
                   (taf.core:project-publish
                    :start-dir project-dir
                    :dry-run nil
                    :build-p nil
                    :create-repo-p t
                    :release-p t
                    :verbose nil)))))
          (check-true
           (%taf-project-string-contains-p message "build_requested"))
          (check-equal build-count 1))))))

(deftest test-taf-project-publish-resumes-after-every-side-effect-boundary ()
  (with-taf-project-temp-dir (dir)
    (loop for mutation in '(:create-commit
                            :create-repository
                            :create-policy
                            :create-branch
                            :create-local-tag
                            :create-remote-tag
                            :create-release)
          for expected-last-confirmed in '(:project-validated
                                            :commit-ready
                                            :repository-ready
                                            :repository-policy-ready
                                            :branch-pushed
                                            :local-tag-ready
                                            :remote-tag-ready)
          for index from 1
          for project-name = (format nil "publish-resume-~D" index)
          do
             (with-taf-project-publish-fake
                 (project-name state journal-home :interrupt-after mutation)
               (let* ((project-dir (%taf-project-dir project-name))
                      (first-error
                        (%taf-project-error-string
                         (lambda ()
                           (taf.core:project-publish
                            :start-dir project-dir
                            :dry-run nil
                            :create-repo-p t
                            :release-p t
                            :verbose nil)))))
                 (check-true first-error)
                 (check-true
                  (%taf-project-string-contains-p
                   first-error (string expected-last-confirmed)))
                 (let* ((journal-file
                          (taf.core::%publish-journal-file
                           (format nil "https://github.com/taffish/~A"
                                   project-name)
                           "v1.2.3-r2"))
                        (journal (han.json:read-json-file journal-file)))
                   (check-equal
                    (han.json:get-json journal "last_confirmed_stage")
                    (string-downcase (string expected-last-confirmed))))
                 (let* ((taf.core::*publish-operation-adapter*
                          (%taf-project-publish-fake-adapter state))
                        (result (taf.core:project-publish
                                 :start-dir project-dir
                                 :dry-run nil
                                 :create-repo-p t
                                 :release-p t
                                 :verbose nil)))
                   (check-equal (getf result :outcome) :resumed)
                   (check-equal (getf result :complete-p) t)
                   (check-equal (getf state :remote-tag) "commit-a")
                   (check-true (getf state :release-intent))))))))

(deftest test-taf-project-publish-branch-reconcile-conflicts-with-remote-ref ()
  (let* ((context (list :dry-run t
                        :target-commit "commit-a"
                        :last-confirmed-stage :commit-ready
                        :phases nil
                        :mutation-count 0
                        :resume-evidence-p nil))
         (taf.core::*publish-operation-adapter*
           (lambda (operation ignored-context)
             (declare (ignore ignored-context))
             (case operation
               (:create-branch
                (error "non-fast-forward"))
               (:inspect-branch
                (list :state :missing
                      :evidence "remote branch main is at commit-b, target is commit-a"
                      :actual "commit-b"
                      :commit "commit-a"
                      :branch "main"))
               (otherwise
                (error "unexpected operation: ~S" operation))))))
    (let ((message
            (%taf-project-error-string
             (lambda ()
               (taf.core::%publish-reconcile-mutation
                context :branch-pushed :inspect-branch :create-branch)))))
      (check-true (%taf-project-string-contains-p
                   message "[publish:conflict]"))
      (check-equal (getf (first (getf context :phases)) :status)
                   :conflict)
      (check-equal (getf context :last-confirmed-stage) :commit-ready))))

(deftest test-taf-project-publish-unavailable-inspection-gives-resume-guidance ()
  (with-taf-project-temp-dir (dir)
    (%taf-new-publishable-project "publish-unavailable" nil)
    (labels ((message-for (language journal-name)
               (let ((taf.core::*publish-journal-user-home*
                       (%taf-project-dir journal-name))
                     (taf.core::*publish-operation-adapter*
                       (lambda (operation context)
                         (declare (ignore context))
                         (case operation
                           (:inspect-repository
                            (list :state :unavailable
                                  :evidence
                                  "GitHub repository inspection is unavailable"))
                           (otherwise
                            (error "unexpected publish operation: ~S"
                                   operation))))))
                 (taffish.i18n:with-language (language)
                   (%taf-project-error-string
                    (lambda ()
                      (taf.core:project-publish
                       :start-dir (%taf-project-dir "publish-unavailable")
                       :dry-run nil
                       :create-repo-p t
                       :verbose nil)))))))
      (let ((english (message-for "en" "publish-unavailable-journal-en"))
            (chinese (message-for "zh" "publish-unavailable-journal-zh")))
        (check-true
         (%taf-project-string-contains-p
          english "rerun the same taf publish command"))
        (check-true
         (%taf-project-string-contains-p
          chinese "网络恢复后，请重新运行完全相同的 taf publish 命令"))
        (dolist (message (list english chinese))
          (check-true
           (%taf-project-string-contains-p message "[publish:unavailable]"))
          (check-true
           (%taf-project-string-contains-p message "PROJECT-VALIDATED")))))))

(deftest test-taf-project-human-output-localized-and-shell-invariant ()
  (with-taf-project-temp-dir (dir)
    (with-output-to-string (*standard-output* nil :element-type 'character)
      (taf.core:project-new "i18n-project" nil))
    (let* ((project-dir (%taf-project-dir "i18n-project"))
           (english
             (taffish.i18n:with-language ("en")
               (with-output-to-string
                   (*standard-output* nil :element-type 'character)
                 (taf.core:project-check project-dir t))))
           (chinese
             (taffish.i18n:with-language ("zh")
               (with-output-to-string
                   (*standard-output* nil :element-type 'character)
                 (taf.core:project-check project-dir t))))
           (english-shell
             (taffish.i18n:with-language ("en")
               (taf.core:project-compile nil project-dir)))
           (chinese-shell
             (taffish.i18n:with-language ("zh")
               (taf.core:project-compile nil project-dir))))
      (check-true (search "[TAF] project ok: i18n-project" english
                          :test #'char=))
      (check-true (search "[TAF] 项目检查通过：i18n-project" chinese
                          :test #'char=))
      (check-true (search (han.path:->namestring project-dir) english
                          :test #'char=))
      (check-true (search (han.path:->namestring project-dir) chinese
                          :test #'char=))
      (check-equal chinese-shell english-shell))))

(deftest test-taf-project-error-localized-with-stable-path ()
  (with-taf-project-temp-dir (dir)
    (with-output-to-string (*standard-output*)
      (taf.core:project-new "i18n-project-error" nil))
    (let* ((project-dir (%taf-project-dir "i18n-project-error"))
           (main-file (%taf-project-path "i18n-project-error" "src" "main.taf")))
      (delete-file main-file)
      (let ((english
              (taffish.i18n:with-language ("en")
                (%taf-project-error-string
                 (lambda () (taf.core:project-check project-dir nil)))))
            (chinese
              (taffish.i18n:with-language ("zh")
                (%taf-project-error-string
                 (lambda () (taf.core:project-check project-dir nil))))))
        (check-true (search "main TAF file does not exist" english
                            :test #'char=))
        (check-true (search "main TAF 文件不存在" chinese
                            :test #'char=))
        (check-true (search (han.path:->namestring main-file) english
                            :test #'char=))
        (check-true (search (han.path:->namestring main-file) chinese
                            :test #'char=))))))

(deftest test-taf-project-publish-conflicting-tag-hard-fails ()
  (with-taf-project-temp-dir (dir)
    (with-taf-project-publish-fake
        ("publish-identity" state journal-home)
      (setf (getf state :repository-p) t
            (getf state :commit) "commit-a"
            (getf state :branch) "commit-a"
            (getf state :local-tag) "commit-a"
            (getf state :remote-tag) "commit-b")
      (let ((message
              (%taf-project-error-string
               (lambda ()
                 (taf.core:project-publish
                  :start-dir (%taf-project-dir "publish-identity")
                  :dry-run nil
                  :release-p t
                  :verbose nil)))))
        (check-true (%taf-project-string-contains-p
                     message "[publish:conflict]"))
        (check-false (member :create-release (getf state :operations)))))))

(deftest test-taf-project-publish-corrupt-or-missing-journal-defers-to-facts ()
  (with-taf-project-temp-dir (dir)
    (with-taf-project-publish-fake
        ("publish-journal" state journal-home)
      (let* ((project-dir (%taf-project-dir "publish-journal"))
             (repository "https://github.com/taffish/publish-journal")
             (tag "v1.2.3-r2")
             (journal (taf.core::%publish-journal-file repository tag)))
        (taf.core:project-publish
         :start-dir project-dir
         :dry-run nil
         :create-repo-p t
         :release-p t
         :verbose nil)
        (%taf-project-write-string journal "{")
        (let ((taf.core::*publish-operation-adapter*
                (%taf-project-publish-fake-adapter state)))
          (check-equal
           (getf (taf.core:project-publish
                  :start-dir project-dir
                  :dry-run nil
                  :create-repo-p t
                  :release-p t
                  :verbose nil)
                 :outcome)
           :skipped))
        (delete-file journal)
        (let ((taf.core::*publish-operation-adapter*
                (%taf-project-publish-fake-adapter state)))
          (check-equal
           (getf (taf.core:project-publish
                  :start-dir project-dir
                  :dry-run nil
                  :create-repo-p t
                  :release-p t
                  :verbose nil)
                 :outcome)
           :skipped))))))

(deftest test-taf-project-publish-dry-run-has-no-journal-or-mutations ()
  (with-taf-project-temp-dir (dir)
    (with-taf-project-publish-fake
        ("publish-dry-state" state journal-home)
      (let* ((repository "https://github.com/taffish/publish-dry-state")
             (tag "v1.2.3-r2")
             (journal (taf.core::%publish-journal-file repository tag))
             (result (taf.core:project-publish
                      :start-dir (%taf-project-dir "publish-dry-state")
                      :dry-run t
                      :create-repo-p t
                      :release-p t
                      :verbose nil)))
        (check-equal (getf result :published-p) nil)
        (check-false (han.path:file-exists-p journal))
        (dolist (mutation '(:create-repository
                            :create-policy
                            :create-commit
                            :create-branch
                            :create-local-tag
                            :create-remote-tag
                            :create-release))
          (check-false (member mutation (getf state :operations))))))))

(deftest test-taf-project-publish-lock-protects-one-journal ()
  (with-taf-project-temp-dir (dir)
    (with-taf-project-publish-fake ("publish-busy" state journal-home)
      (let* ((root (%taf-project-dir "publish-busy"))
             (repo "https://github.com/taffish/publish-busy")
             (journal (taf.core::%publish-journal-file repo "v1.2.3-r2")))
        (flet ((lock-path (tag)
                 (concatenate 'string (han.host:native-namestring
                                       (taf.core::%publish-journal-file repo tag)) ".lock"))
               (attempt (dry-run)
                 (taf.core:project-publish :start-dir root :dry-run dry-run
                                           :create-repo-p t :release-p t :verbose nil)))
          (check-equal :planned (getf (attempt t) :outcome))
          (check-false (probe-file (lock-path "v1.2.3-r2")))
          (han.host:call-with-exclusive-file-lock
           (lock-path "v1.2.3-r2")
           (lambda ()
             (check-equal :planned (getf (attempt t) :outcome))
             (let ((message (%taf-project-error-string (lambda () (attempt nil)))))
               (check-true (search "[publish:conflict]" message)))
             (check-false (probe-file journal))
             (check-false (member :create-repository (getf state :operations)))))
          (han.host:call-with-exclusive-file-lock
           (lock-path "v1.2.3-r3")
           (lambda () (check-true (getf (attempt nil) :complete-p)))))))))

(deftest test-taf-project-publish-release-intent-change-conflicts ()
  (with-taf-project-temp-dir (dir)
    (with-taf-project-publish-fake
        ("publish-intent" state journal-home)
      (let ((project-dir (%taf-project-dir "publish-intent")))
        (taf.core:project-publish
         :start-dir project-dir
         :dry-run nil
         :create-repo-p t
         :release-p t
         :verbose nil)
        (%taf-project-write-string
         (%taf-project-path "publish-intent" "release.md")
         "# changed release intent\n\nDifferent immutable notes.\n")
        (setf (getf state :operations) nil)
        (let* ((taf.core::*publish-operation-adapter*
                 (%taf-project-publish-fake-adapter state))
               (message
                 (%taf-project-error-string
                  (lambda ()
                    (taf.core:project-publish
                     :start-dir project-dir
                     :dry-run nil
                     :create-repo-p t
                     :release-p t
                     :verbose nil)))))
          (check-true (%taf-project-string-contains-p message "intent"))
          (dolist (mutation '(:create-repository
                              :create-policy
                              :create-commit
                              :create-branch
                              :create-local-tag
                              :create-remote-tag
                              :create-release))
            (check-false (member mutation (getf state :operations)))))))))

(deftest test-taf-project-publish-history-distinguishes-outcomes ()
  (with-taf-project-temp-dir (dir)
    (with-taf-project-publish-fake
        ("publish-history" state journal-home)
      (let* ((project-dir (%taf-project-dir "publish-history"))
             (history-file (han.path:join-path
                            journal-home "logs" "history.jsonl")))
        (taf.core:project-publish
         :start-dir project-dir
         :dry-run nil
         :create-repo-p t
         :release-p t
         :verbose nil)
        (let ((taf.core::*publish-operation-adapter*
                (%taf-project-publish-fake-adapter state)))
          (taf.core:project-publish
           :start-dir project-dir
           :dry-run nil
           :create-repo-p t
           :release-p t
           :verbose nil))
        (setf (getf state :remote-tag) "conflicting-commit")
        (let ((taf.core::*publish-operation-adapter*
                (%taf-project-publish-fake-adapter state)))
          (%taf-project-error-string
           (lambda ()
             (taf.core:project-publish
              :start-dir project-dir
              :dry-run nil
              :create-repo-p t
              :release-p t
              :verbose nil))))
        (let ((history (han.os:load-string history-file)))
          (check-true (%taf-project-string-contains-p
                       history "\"status\":\"created\""))
          (check-true (%taf-project-string-contains-p
                       history "\"status\":\"skipped\""))
          (check-true (%taf-project-string-contains-p
                       history "\"status\":\"conflict\"")))))))

;;;; Publish channel policy: identity, not version ordering, gates publication.

(defmacro %with-taf-publish-function ((name replacement) &body body)
  (let ((original (gensym "ORIGINAL")))
    `(let ((,original (symbol-function ',name)))
       (unwind-protect
            (progn (setf (symbol-function ',name) ,replacement) ,@body)
         (setf (symbol-function ',name) ,original)))))

(deftest test-taf-project-publish-version-independent-admission ()
  (dolist (case '(("2.0.0-a.7.10" "v2.0.0-a.7.3-r1")
                  ("2.0.0-rc.10" "v2.0.0-rc.2-r1")
                  ("1.9.0" "v2.0.0-r1")
                  ("2.0.3" "v2.0.10-r1")
                  ("2.0.0" "v2.0.0-r10")
                  ("2026.09-custom" "vnext-r1")))
    (with-taf-project-temp-dir (dir)
      (%taf-new-publishable-project "publish-order" (list "--version" (first case)))
      (dolist (channel '(:latest :pre :no-latest))
        (let ((result (taf.core:project-publish
                       :start-dir (%taf-project-dir "publish-order")
                       :dry-run t :channel channel
                       :remote-tags (list (second case)) :verbose nil)))
          (check-equal :planned (getf result :outcome))
          (check-false (getf result :published-p)))))))

(deftest test-taf-project-publish-channel-create-args-match-plan ()
  (dolist (channel '(:latest :pre :no-latest))
    (with-taf-project-temp-dir (dir)
      (%taf-new-publishable-project "publish-args" '("--version" "3.0.0"))
      (%taf-project-write-string (%taf-project-path "publish-args" "release.md")
                                 "# A release")
      (let* ((result (%taf-project-offline-release-plan
                      (%taf-project-dir "publish-args") '("v1.0.0-r1") channel))
             (planned (cdr (car (last (getf result :commands)))))
             (release (copy-list (getf result :release)))
             (captured nil))
        (setf (getf release :file) (pathname (getf release :file-display)))
        (%with-taf-publish-function (taf.core::%publish-gh-program (lambda () "gh"))
          (%with-taf-publish-function
              (taf.core::%publish-run-program
               (lambda (program args &rest options)
                 (declare (ignore options))
                 (check-equal "gh" program)
                 (setf captured args)
                 (values "created" "" 0)))
            (taf.core::%publish-default-create-release
             (list :repository-url (getf result :repository-url)
                   :tag (getf result :tag) :release-info release
                   :channel channel :verbose nil))))
        (check-equal planned captured)
        (check-true (member "--verify-tag" captured :test #'string=))
        (check-equal (eq channel :pre)
                     (not (null (member "--prerelease" captured :test #'string=))))
        (check-true (member (if (eq channel :latest) "--latest" "--latest=false")
                            captured :test #'string=))))))

(defun %taf-publish-release-response (channel object &optional (code 0))
  (%with-taf-publish-function
      (taf.core::%publish-gh-query
       (lambda (context args)
         (declare (ignore context args))
         (values (han.json:encode-json object) "network unavailable" code)))
    (taf.core::%publish-default-inspect-release
     (list :release-requested-p t :repository-url "https://github.com/taffish/demo"
           :tag "v1.0.0-r1" :release-title "A release" :channel channel
           :release-notes-sha256 (taf.core::%publish-sha256 "notes")))))

(defun %taf-publish-release-object ()
  (han.json:json-object (cons "tagName" "v1.0.0-r1")
                        (cons "name" "A release") (cons "body" "notes")
                        (cons "isDraft" nil) (cons "isPrerelease" nil)))

(deftest test-taf-project-publish-release-type-inspection ()
  (dolist (channel '(:latest :pre :no-latest))
    (let ((object (%taf-publish-release-object)))
      (setf (gethash "isPrerelease" object) (eq channel :pre))
      (check-equal :matching
                   (getf (%taf-publish-release-response channel object) :state))
      (setf (gethash "isPrerelease" object) (not (eq channel :pre)))
      (check-equal :conflicting
                   (getf (%taf-publish-release-response channel object) :state))))
  (dolist (field '("isDraft" "tagName" "name" "body"))
    (let ((object (%taf-publish-release-object)))
      (setf (gethash field object) (if (string= field "isDraft") t "different"))
      (check-equal :conflicting
                   (getf (%taf-publish-release-response :latest object) :state)))))

(deftest test-taf-project-publish-release-incomplete-response-is-unavailable ()
  (dolist (field '("isDraft" "isPrerelease" "tagName" "name" "body"))
    (let ((object (%taf-publish-release-object)))
      (remhash field object)
      (check-equal :unavailable
                   (getf (%taf-publish-release-response :latest object) :state)))
    (dolist (bad '(:null 0 "false"))
      (let ((object (%taf-publish-release-object)))
        (setf (gethash field object) bad)
        ;; Strings are valid for the text fields, but not for JSON booleans.
        (unless (and (stringp bad)
                     (member field '("tagName" "name" "body") :test #'string=))
          (check-equal :unavailable
                       (getf (%taf-publish-release-response :latest object) :state))))))
  (dolist (object (list :null #() "not an object"))
    (check-equal :unavailable
                 (getf (%taf-publish-release-response :latest object) :state)))
  (check-equal :unavailable
               (getf (%taf-publish-release-response
                      :latest (%taf-publish-release-object) 1) :state)))

(deftest test-taf-project-publish-channel-journal-resume-and-noop ()
  (dolist (channel '(:latest :pre :no-latest))
    (with-taf-project-temp-dir (dir)
      (with-taf-project-publish-fake
          ("publish-channel" state journal-home :interrupt-after :create-release)
        (let* ((root (%taf-project-dir "publish-channel"))
               (options (list :start-dir root :dry-run nil :create-repo-p t
                              :release-p t :channel channel :verbose nil))
               (journal (taf.core::%publish-journal-file
                         "https://github.com/taffish/publish-channel" "v1.2.3-r2")))
          (check-true (%taf-project-signal-error-p
                       (lambda () (apply #'taf.core:project-publish options))))
          (let ((object (han.json:parse-json-file journal)))
            (check-equal (string-downcase (string channel)) (gethash "channel" object))
            (check-equal (if (eq channel :latest) "promote" "preserve")
                         (gethash "latest_policy" object)))
          (check-equal (and (eq channel :latest) "v1.2.3-r2")
                       (getf state :latest-tag))
          (setf (getf state :operations) nil)
          (let ((taf.core::*publish-operation-adapter*
                  (%taf-project-publish-fake-adapter state)))
            (check-equal :resumed
                         (getf (apply #'taf.core:project-publish options) :outcome))
            (setf (getf state :latest-tag) "v99.0.0-r1")
            (check-equal :skipped
                         (getf (apply #'taf.core:project-publish options) :outcome))
            (check-equal "v99.0.0-r1" (getf state :latest-tag))
            (check-false (member :create-release (getf state :operations)))))))))

(deftest test-taf-project-publish-channel-journal-conflict ()
  (with-taf-project-temp-dir (dir)
    (with-taf-project-publish-fake ("publish-policy" state journal-home)
      (let* ((options (list :start-dir (%taf-project-dir "publish-policy")
                            :dry-run nil :create-repo-p t :release-p t :verbose nil))
             (first (apply #'taf.core:project-publish options))
             (journal-file (getf first :journal-file))
             (journal-before (han.os:load-string journal-file)))
        (dolist (channel '(:pre :no-latest))
          (setf (getf state :operations) nil)
          (check-true (%taf-project-string-contains-p
                       (%taf-project-error-string
                        (lambda () (apply #'taf.core:project-publish
                                           :channel channel options)))
                       "[publish:conflict]"))
          (check-false (getf state :operations))
          (check-equal journal-before (han.os:load-string journal-file)))
        (check-equal :skipped
                     (getf (apply #'taf.core:project-publish options) :outcome))))))

(deftest test-taf-project-publish-legacy-channel-journal ()
  (dolist (release-exists '(nil t))
    (with-taf-project-temp-dir (dir)
      (with-taf-project-publish-fake ("publish-legacy" state journal-home)
        (let* ((options (list :start-dir (%taf-project-dir "publish-legacy")
                             :dry-run nil :create-repo-p t :release-p t :verbose nil))
               (result (apply #'taf.core:project-publish options))
               (file (getf result :journal-file))
               (journal (han.json:parse-json-file file)))
          (remhash "channel" journal)
          (remhash "latest_policy" journal)
          (han.json:write-json-file file journal)
          (unless release-exists (setf (getf state :release-intent) nil))
          (let ((taf.core::*publish-operation-adapter*
                  (%taf-project-publish-fake-adapter state)))
            (if release-exists
                (progn
                  (check-true (%taf-project-string-contains-p
                               (%taf-project-error-string
                                (lambda () (apply #'taf.core:project-publish
                                                   :channel :pre options)))
                               "[publish:conflict]"))
                  (check-false (nth-value 1
                                (han.json:get-json
                                 (han.json:parse-json-file file) "channel")))
                  (check-true (getf (apply #'taf.core:project-publish options)
                                    :complete-p)))
                (check-true (getf (apply #'taf.core:project-publish
                                         :channel :pre options) :complete-p)))))))))

(deftest test-taf-project-publish-all-channels-dry-run-and-tag-only ()
  (dolist (channel '(:latest :pre :no-latest))
    (with-taf-project-temp-dir (dir)
      (with-taf-project-publish-fake ("publish-tag-only" state journal-home)
        (let* ((options (list :start-dir (%taf-project-dir "publish-tag-only")
                              :create-repo-p t :channel channel :verbose nil))
               (dry (apply #'taf.core:project-publish :release-p t options)))
          (check-equal :planned (getf dry :outcome))
          (check-false (han.path:directory-exists-p journal-home))
          (check-false (some (lambda (op) (search "CREATE-" (symbol-name op)))
                             (getf state :operations)))
          (let ((result (apply #'taf.core:project-publish :dry-run nil options)))
            (check-true (getf result :complete-p))
            (check-false (getf result :release))
            (check-false (getf state :release-intent))
            (check-false (member :create-release (getf state :operations)))
            (check-equal "not-applicable"
                         (gethash "latest_policy"
                                  (han.json:parse-json-file
                                   (getf result :journal-file))))))))))

(deftest test-taf-project-build-progress-preserves-snapshot-and-quiet-api ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "progress-build" nil)
    (let* ((start (%taf-project-dir "progress-build"))
           (result nil)
           (text (%operation-test-display
                  (lambda ()
                    (decf (taf.core::%operation-display-started taf.core::*operation-display*)
                          (* 2 internal-time-units-per-second))
                    (setf result (taf.core:project-build :start-dir start :verbose nil)))
                  :terminal-p t))
           (wrapper (getf (getf result :command) :command-file))
           (bytes (han.os:load-string wrapper)))
      (check-true (search "Copying project snapshot" text))
      (check-true (search "Writing command wrapper" text))
      (check-true (search "Checking build and installation" text))
      (check-equal "" (han.host:with-character-output-to-string (*error-output*)
                        (let ((taf.core::*operation-display* nil))
                          (setf result (taf.core:project-build :start-dir start :verbose nil)))))
      (check-equal :up-to-date (getf (getf result :command) :status))
      (check-equal bytes (han.os:load-string wrapper)))))

(deftest test-taf-project-image-build-yields-status-before-native-output ()
  (with-taf-project-temp-dir (dir)
    (taf.core:project-new "image-test" '("--tool"))
    (let ((build (symbol-function 'taf.core::%build-container-image))
          (calls 0))
      (unwind-protect
          (progn
            (setf (symbol-function 'taf.core::%build-container-image)
                 (lambda (project backend &key verbose)
                   (declare (ignore verbose))
                   (incf calls)
                   (check-equal "image-test" (getf project :name))
                   (check-equal :podman backend)
                   (check-equal nil (taf.core::%operation-display-active-p taf.core::*operation-display*))
                   (write-line "native build output" *standard-output*)
                   (list :image "fixture-image" :backend backend)))
           (let ((stdout (han.host:with-character-output-to-string (*standard-output*)
                           (%operation-test-display
                            (lambda ()
                              (taf.core::%operation-stage "build")
                              (let ((result (taf.core:project-build :start-dir (%taf-project-dir "image-test")
                                                                  :image-p t :command-p nil
                                                                  :backend :podman :verbose nil)))
                                (check-equal "fixture-image" (getf (getf result :image) :image))))
                            :terminal-p t))))
             (check-equal (format nil "native build output~%") stdout))
           (check-equal 1 calls))
        (setf (symbol-function 'taf.core::%build-container-image) build)))))

(deftest test-taf-project-interface-boolean-array-emission ()
  ;; No automatic boolean-list encoding, even for empty or omitted lists.
  (let* ((doc (%iv-test-one "{\"id\":\"features\",\"type\":\"boolean[]\",\"inputBinding\":{}}"))
         (param (aref (gethash "inputs" doc) 0))
         (array (han.json:parse-json "{\"type\":\"array\",\"items\":\"boolean\"}")))
    (dolist (type (list "boolean[]" array (vector "null" array)))
      (setf (gethash "type" param) type)
      (dolist (binding '("{\"position\":5}" "{\"prefix\":\"--features\"}" "{\"itemSeparator\":\",\"}"))
        (setf (gethash "inputBinding" param) (han.json:parse-json binding))
        (dolist (raw '("{\"features\":[false,true]}" "{\"features\":[]}" "{}"))
          (let ((report (%iv-test-assess raw :doc doc)))
            (check-false (gethash "fullWords" report))
            (check-equal :null (gethash "words" report))))))
    (setf (gethash "type" param) "string[]"
          (gethash "inputBinding" param) (han.json:make-json-object))
    (check-true (gethash "features" (gethash "emitted" (%iv-test-assess "{\"features\":[\"\"]}" :doc doc))))))
