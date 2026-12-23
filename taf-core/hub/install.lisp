(in-package :taf.core)

;;;; ============================================================
;;;; hub / install.lisp
;;;; ============================================================

(defparameter *hub-install-stack* nil)
(defvar *hub-install-index* nil
  "The local Index snapshot shared by one install and its dependencies.")
(defvar *hub-batch-dependency-installs* nil
  "New dependency installs in this locked batch, keyed by exact receipt path.")
(defvar *hub-write-lock-token* nil)

(defun %hub-install-safe-path-part (value label)
  (unless (%hub-non-empty-string-p value)
    (%hub-error "install-non-empty" :label label))
  (when (or (find #\/ value)
            (find #\\ value)
            (string= value ".")
            (string= value ".."))
    (%hub-error "install-path-separator"
                :label label
                :value (%hub-repr value)))
  value)

(defun %hub-install-command-name (record)
  (let ((command (%hub-json-ref record "command")))
    (unless (han.json:json-object-p command)
      (%hub-error "install-record-command"))
    (let ((name (%hub-json-string command "name")))
      (unless (%hub-non-empty-string-p name)
        (%hub-error "install-record-command-name"))
      name)))

(defun %hub-install-record-version-id (record fallback)
  (or (%hub-json-string record "version_id")
      fallback
      (let ((version (%hub-json-string record "version"))
            (release (%hub-json-integer-string record "release")))
        (when (and version release)
          (format nil "~A-r~A" version release)))))

(defun %hub-install-tag (record version-id)
  (or (%hub-json-string record "tag")
      (format nil "v~A" version-id)))

(defun %hub-install-artifact-name (record version-id)
  (declare (ignore version-id))
  (let ((command-name (%hub-install-command-name record))
        (version (%hub-json-string record "version"))
        (release (%hub-json-integer-string record "release")))
    (unless (and version release)
      (%hub-error "install-record-version"))
    (format nil "~A-v~A-r~A" command-name version release)))

(defun %hub-install-source-object (record)
  (let ((source (%hub-json-ref record "source")))
    (and (han.json:json-object-p source) source)))

(defun %hub-install-source-url (record)
  (let ((source (%hub-install-source-object record)))
    (or (and source (%hub-json-string source "local_path"))
        (and source (%hub-json-string source "clone_url"))
        (and source (%hub-json-string source "repository_url"))
        (%hub-json-string record "repository_url"))))

(defun %hub-install-source-ref (record version-id)
  (let ((source (%hub-install-source-object record)))
    (or (and source (%hub-json-string source "ref"))
        (%hub-install-tag record version-id))))

(defun %hub-install-source-commit (record)
  (let ((source (%hub-install-source-object record)))
    (and source (%hub-json-string source "commit"))))

(defun %hub-install-origin-kind-string (origin-kind)
  (cond
    ((keywordp origin-kind)
     (string-downcase (string origin-kind)))
    ((stringp origin-kind)
     origin-kind)
    ((null origin-kind)
     nil)
    (t
     (string-downcase (princ-to-string origin-kind)))))

(defun %hub-install-origin-display (origin-kind origin)
  (let ((kind (%hub-install-origin-kind-string origin-kind)))
    (cond
      ((and (%hub-non-empty-string-p kind)
            (%hub-non-empty-string-p origin))
       (format nil "[~A] ~A" kind origin))
      ((%hub-non-empty-string-p kind)
       (format nil "[~A]" kind))
      ((%hub-non-empty-string-p origin)
       origin)
      (t nil))))

(defun %hub-install-file-url-path (source)
  (and source (%hub-file-url-path source)))

(defun %hub-install-git-source-p (source)
  (and (%hub-non-empty-string-p source)
       (or (%hub-http-url-p source)
           (%hub-string-prefix-p "git@" source)
           (%hub-string-prefix-p "ssh://" source))))

(defun %hub-install-local-source-dir (source)
  (let ((path (or (%hub-install-file-url-path source) source)))
    (when (and (%hub-non-empty-string-p path)
               (not (%hub-install-git-source-p path)))
      (han.path:directory-exists-p (han.path:directory-pathname path)))))

(defun %hub-install-run-program
    (program args &key (noninteractive t) (prompt nil) (verbose nil))
  (when verbose (%operation-progress-yield))
  (han.os:run-program
   (if noninteractive
       (cons (%publish-env-program)
             (append (%publish-noninteractive-env-args)
                     (cons (%publish-program-argument program) args)))
       (cons program args))
   :input (and prompt t)
   :output (if verbose t :string)
   :error-output (if verbose t :string)
   :ignore-error-status t))

(defun %hub-install-run-git-clone
    (source ref target-dir &key prompt-p (verbose t))
  (let ((args (append (list "-c" "advice.detachedHead=false" "clone" "--depth" "1")
                      (when (%hub-non-empty-string-p ref)
                        (list "--branch" ref "--single-branch"))
                      (list source (han.path:->namestring target-dir)))))
    (when verbose
      (%hub-print-message "install.cloning"
                          :source source
                          :ref (or ref "default"))
      (finish-output))
    (multiple-value-bind (out err code)
        (%hub-install-run-program
         (%publish-git-program)
         args
         :noninteractive (not prompt-p)
         :prompt prompt-p
         :verbose verbose)
      (unless (and (integerp code) (= code 0))
        (%hub-error
         "install-clone"
         :code code
         :command (format nil "~{~A~^ ~}" args)
         :detail (format nil "~A~A~@[~%~A~]"
                         out err
                         (and (not prompt-p)
                              (%publish-noninteractive-auth-hint)))))
      (values out err code))))

(defun %hub-install-copy-local-source (source target-dir &key (verbose t))
  (let ((local-dir (%hub-install-local-source-dir source)))
    (unless local-dir
      (%hub-error "install-local-source" :source source))
    (when verbose
      (%hub-print-message "install.copying"
                          :source (han.path:->namestring local-dir)))
    (%copy-directory-tree/supersede local-dir target-dir)))

(defun %hub-install-copy-or-clone-source
    (source ref target-dir &key prompt-p (verbose t))
  (cond
    ((%hub-install-local-source-dir source)
     (%hub-install-copy-local-source source target-dir :verbose verbose))
    ((%hub-install-git-source-p source)
     (%hub-install-run-git-clone source ref target-dir
                                 :prompt-p prompt-p
                                 :verbose verbose))
    (t
     (%hub-error "install-source" :source source))))

(defun %hub-install-trim-output (string)
  (string-trim '(#\Space #\Tab #\Newline #\Return)
               (or string "")))

(defun %hub-install-git-head-commit (source-dir)
  (multiple-value-bind (out err code)
      (%hub-install-run-program
       (%publish-git-program)
       (list "-C"
             (han.path:->namestring
              (han.path:directory-pathname source-dir))
             "rev-parse"
             "HEAD")
       :noninteractive t
       :prompt nil
       :verbose nil)
    (unless (and (integerp code) (= code 0))
      (%hub-error "install-inspect-commit"
                  :source (han.path:->namestring source-dir)
                  :detail (format nil "~A~A" out err)))
    (%hub-install-trim-output out)))

(defun %hub-install-git-status (source-dir)
  (multiple-value-bind (out err code)
      (%hub-install-run-program
       (%publish-git-program)
       (list "-C"
             (han.path:->namestring
              (han.path:directory-pathname source-dir))
             "status"
             "--porcelain"
             "--untracked-files=all")
       :noninteractive t
       :prompt nil
       :verbose nil)
    (unless (and (integerp code) (= code 0))
      (%hub-error "install-inspect-status"
                  :source (han.path:->namestring source-dir)
                  :detail (format nil "~A~A" out err)))
    (%hub-install-trim-output out)))

(defun %hub-install-verify-source-commit
    (source-dir expected-commit &key source-url source-ref)
  (when (%hub-non-empty-string-p expected-commit)
    (let ((actual-commit (%hub-install-git-head-commit source-dir))
          (source-status (%hub-install-git-status source-dir)))
      (unless (string-equal actual-commit expected-commit)
        (%hub-error "install-commit-mismatch"
                    :source (or source-url "<unknown>")
                    :ref (or source-ref "<unknown>")
                    :expected expected-commit
                    :actual actual-commit))
      (unless (string= source-status "")
        (%hub-error "install-dirty"
                    :source (or source-url "<unknown>")
                    :ref (or source-ref "<unknown>")
                    :status source-status))
      actual-commit)))

(defun %hub-install-source-verification-dir (source target-dir)
  (or (%hub-install-local-source-dir source)
      (han.path:directory-pathname target-dir)))

(defun %hub-install-metadata-json (result record)
  (let* ((origin-kind (getf result :origin-kind))
         (origin (getf result :origin))
         (origin-display (%hub-install-origin-display origin-kind origin)))
    (apply #'han.json:json-object
     (cons "schema_version" "taffish.install/v1")
     (cons "installed_at" (%hub-timestamp))
     (cons "scope" (string-downcase (string (getf result :scope))))
     (cons "name" (getf result :package-name))
     (cons "version_id" (getf result :version-id))
     (cons "kind" (or (%hub-json-string record "kind") :null))
     (cons "artifact_name" (getf result :artifact-name))
     (cons "command_name" (or (getf result :command-name) :null))
     (cons "command_file" (getf result :command-file))
     (cons "launcher_file" (getf result :launcher-file))
     (cons "command_launcher_file"
           (or (getf result :command-launcher-file) :null))
     (cons "bin_dir" (getf result :bin-dir))
     (cons "install_root" (getf result :install-root))
     (cons "source_dir" (getf result :source-dir))
     (cons "repository_url" (or (%hub-json-string record "repository_url")
                                :null))
     (cons "source_url" (or (getf result :source-url) :null))
     (cons "resolved_source_url"
           (or (getf result :resolved-source-url) :null))
     (cons "source_ref" (or (getf result :source-ref) :null))
     (cons "source_commit" (or (getf result :source-commit) :null))
     (cons "source_commit_actual"
           (or (getf result :actual-source-commit) :null))
     (cons "source_commit_verified"
           (if (getf result :source-commit-verified-p) t nil))
     (cons "origin_kind"
           (or (%hub-install-origin-kind-string origin-kind) :null))
     (cons "origin" (or origin :null))
     (cons "origin_display" (or origin-display :null))
     (when (getf result :linked-blob)
       (list (cons "linked_worktree_interface_blob" (getf result :linked-blob)))))))

(defun %hub-install-write-json-file (path object)
  (ensure-directories-exist path)
  (han.json:write-json-file path object :indent 2))

(defun %hub-install-launcher-string
    (command-file &key launcher-name artifact-name)
  (format nil "#!/bin/sh
TAF_LAUNCHER_NAME=~A
TAF_LAUNCHER_ARTIFACT=~A
export TAF_LAUNCHER_NAME TAF_LAUNCHER_ARTIFACT
exec ~A \"$@\"
"
          (%build-shell-token (or launcher-name artifact-name))
          (%build-shell-token (or artifact-name launcher-name))
          (%build-shell-token command-file)))

(defun %hub-install-write-launcher
    (launcher-file command-file &key launcher-name artifact-name)
  (ensure-directories-exist launcher-file)
  (han.host:with-open-utf8-file (out launcher-file :direction :output
                                                   :if-exists :supersede
                                                   :if-does-not-exist :create)
    (write-string (%hub-install-launcher-string
                   command-file
                   :launcher-name launcher-name
                   :artifact-name artifact-name)
                  out))
  (%chmod-executable launcher-file))

(defun %hub-install-delete-file-if-exists (path)
  (when (han.path:file-exists-p path)
    (delete-file path)))

(defun %hub-install-delete-dir-if-exists (path)
  (when (han.path:directory-exists-p (han.path:directory-pathname path))
    (han.path:delete-directory-tree (han.path:directory-pathname path)
                                :validate t
                                :if-does-not-exist :ignore)))

(defun %hub-install-metadata-files (home)
  (let ((apps-dir (%taffish-home-dir home "apps")))
    (when (han.path:directory-exists-p apps-dir)
      (loop for package-dir in (han.path:subdirectories apps-dir)
            append
            (loop for version-dir in (han.path:subdirectories package-dir)
                  for metadata-file = (han.path:join-path version-dir
                                                          "install.json")
                  when (han.path:file-exists-p metadata-file)
                    collect metadata-file)))))

(defun %hub-install-read-entry (metadata-file)
  (handler-case
      (let* ((metadata (han.json:read-json-file metadata-file))
             (package-name (%hub-json-string metadata "name"))
             (version-id (%hub-json-string metadata "version_id"))
             (artifact-name (%hub-json-string metadata "artifact_name"))
             (command-name (%hub-json-string metadata "command_name"))
             (command-file (%hub-json-string metadata "command_file"))
             (bin-dir (%hub-json-string metadata "bin_dir"))
             (command-launcher-file
               (%hub-json-string metadata "command_launcher_file")))
        (when (and (han.json:json-object-p metadata)
                   (%hub-non-empty-string-p package-name)
                   (%hub-non-empty-string-p version-id)
                   (%hub-non-empty-string-p artifact-name)
                   (%hub-non-empty-string-p command-name)
                   (%hub-non-empty-string-p command-file)
                   (%hub-non-empty-string-p bin-dir))
          (list :metadata metadata
                :metadata-file (han.path:->namestring metadata-file)
                :package-name package-name
                :version-id version-id
                :artifact-name artifact-name
                :command-name command-name
                :command-file command-file
                :bin-dir bin-dir
                :command-launcher-file command-launcher-file)))
    (error ()
      nil)))

(defun %hub-install-entry-bin-matches-p (home entry bin-dir)
  (let ((recorded (han.path:directory-pathname (getf entry :bin-dir))))
    (or (equal (%directory-namestring bin-dir) (%directory-namestring recorded))
        ;; 0.12.0 stored the selected home alias in the receipt. Only accept
        ;; another spelling after checking its paths against the installed App.
        (and (ignore-errors (equal (%hub-installed-path-key bin-dir t)
                                   (%hub-installed-path-key recorded t)))
             (let ((installed (%hub-uninstall-read-entry home (getf entry :metadata-file)
                                                         (getf entry :metadata))))
               (and installed (null (%hub-installed-path-problem installed))))))))

(defun %hub-install-command-entries (home command-name command-bin-dir)
  (let ((bin-dir (han.path:directory-pathname command-bin-dir)))
    (remove-if-not
     (lambda (entry)
       (and (string= command-name (getf entry :command-name))
            (%hub-install-entry-bin-matches-p home entry bin-dir)
            (han.path:file-exists-p (getf entry :command-file))))
     (loop for metadata-file in (%hub-install-metadata-files home)
           for entry = (%hub-install-read-entry metadata-file)
           when entry
             collect entry))))

(defun %hub-install-latest-command-entry (entries)
  (first
   (sort (copy-list entries)
         #'%hub-version-id-newer-p
         :key (lambda (entry) (getf entry :version-id)))))

(defun %hub-install-refresh-command-alias (home command-name command-bin-dir package)
  (when (%hub-non-empty-string-p command-name)
    (let* ((bin-dir (han.path:directory-pathname command-bin-dir))
           (alias-file (han.path:join-path bin-dir command-name))
           (latest (%hub-install-latest-command-entry
                    (remove-if-not (lambda (entry) (equal package (getf entry :package-name)))
                                   (%hub-install-command-entries home command-name bin-dir)))))
      (cond
        (latest
         (%hub-install-write-launcher
          alias-file
          (getf latest :command-file)
          :launcher-name command-name
          :artifact-name (getf latest :artifact-name))
         (list :alias-file (han.path:->namestring alias-file)
               :alias-version-id (getf latest :version-id)
               :alias-artifact-name (getf latest :artifact-name)))
        (t
         (%hub-install-delete-file-if-exists alias-file)
         (list :alias-file (han.path:->namestring alias-file)
               :alias-version-id nil
               :alias-artifact-name nil))))))

(defun %hub-check-install-spelling (path existing)
  ;; --force can replace this version, not a different version reached
  ;; through case folding. Check the leaf, not aliases of the selected home.
  (when existing
    (let ((wanted (%directory-leaf-name path))
          (found (%directory-leaf-name existing)))
      (when (and (string-equal wanted found) (string/= wanted found))
        (%hub-error "batch-conflict" :command "install" :path path)))))

(defun %hub-install-ensure-free-paths
    (install-root launcher-file force-p dry-run-p)
  (let ((install-exists-p
          (han.path:directory-exists-p (han.path:directory-pathname install-root)))
        (launcher-exists-p
          (han.path:file-exists-p launcher-file)))
    (when force-p
      (%hub-check-install-spelling install-root install-exists-p)
      (%hub-check-install-spelling launcher-file launcher-exists-p))
    (cond
      ((and force-p install-exists-p (not dry-run-p))
       (%hub-install-delete-dir-if-exists install-root))
      (install-exists-p
       (unless force-p
         (%hub-error "install-already"
                     :path (han.path:->namestring install-root)))))
    (cond
      ((and force-p launcher-exists-p (not dry-run-p))
       (%hub-install-delete-file-if-exists launcher-file))
      (launcher-exists-p
       (unless force-p
         (%hub-error "install-command-exists"
                     :path (han.path:->namestring launcher-file)))))))

(defun %hub-reinstall-same-release-p (result)
  ;; Do not inherit an old pin merely because a private project or another
  ;; repository used this package name and version.
  (let ((file (getf result :metadata-file)) (record (getf result :record)))
    (when (and (eq (getf result :origin-kind) :hub-index) (%catalog-safe-file file t))
      (let ((old (handler-case (%catalog-bounded-json file +catalog-manifest-limit+)
                   (%catalog-error () nil) (file-error () nil) (stream-error () nil))))
        (and (equal "taffish.install/v1" (han.json:get-json old "schema_version"))
             (equal (gethash "scope" old) (string-downcase (getf result :scope)))
             (equal (gethash "name" old) (getf result :package-name))
             (equal (gethash "command_name" old) (getf result :command-name))
             (equal (gethash "version_id" old) (getf result :version-id))
             (%hub-non-empty-string-p (gethash "repository_url" old))
             (equal (gethash "repository_url" old) (gethash "repository_url" record))
             (%hub-interface-verified-commit record old))))))

(defun %hub-reinstall-preserves-interfaces-p (result)
  (and (getf result :force-p)
       (%catalog-path-present-p (han.path:join-path (getf result :install-root) "interfaces/")
                                "directory" t)
       (%hub-reinstall-same-release-p result)))

(defun %hub-call-with-reinstall (result install)
  ;; Under the installation lock, move the old root aside on its own
  ;; filesystem. Keep it recoverable until the new App has been built.
  (let ((root (getf result :install-root)))
    (unless (%hub-reinstall-preserves-interfaces-p result)
      (return-from %hub-call-with-reinstall (funcall install nil)))
    (let* ((stage (%catalog-private-directory
                   (han.path:join-path (getf result :home) "apps/" (getf result :package-name))))
           (previous (han.path:join-path stage "previous/"))
           (finished nil))
      (unwind-protect
           (progn
             (%hub-repair-rename root previous t)
             (multiple-value-prog1 (funcall install previous) (setf finished t)))
        ;; A failed rebuild may still have removed the old launcher. Never
        ;; destroy the backup if its root cannot safely be put back.
        (unless finished
          (when (and (%catalog-path-present-p previous "directory" t)
                     (not (%catalog-path-present-p root "directory" t)))
            (%hub-repair-rename previous root t)))
        (when (or finished (not (%catalog-path-present-p previous "directory" t)))
          (%hub-install-delete-dir-if-exists stage))))))

(defun %hub-install-print-result (result)
  (%operation-progress-yield)
  (%hub-print-message
   "install.header"
   :action (%hub-status-display
            (if (getf result :dry-run-p) :install-dry-run :installed))
   :app (getf result :package-name)
   :version (getf result :version-id))
  (%print-hub-info-field "scope"
                         (string-downcase (string (getf result :scope))))
  (%print-hub-info-field "source" (getf result :source-url))
  (%print-hub-info-field
   "origin"
   (%hub-install-origin-display (getf result :origin-kind)
                                (getf result :origin)))
  (when (and (getf result :resolved-source-url)
             (not (string= (getf result :source-url)
                           (getf result :resolved-source-url))))
    (%print-hub-info-field "resolved source"
                           (getf result :resolved-source-url)))
  (%print-hub-info-field "ref" (getf result :source-ref))
  (%print-hub-info-field "app" (getf result :install-root))
  (%print-hub-info-field "command" (getf result :launcher-file))
  (when (and (getf result :command-launcher-file)
             (not (string= (getf result :command-name)
                           (getf result :artifact-name))))
    (%print-hub-info-field "alias" (getf result :command-launcher-file)))
  (when (getf result :dependency-results)
    (%print-hub-info-field "deps"
                           (length (getf result :dependency-results))))
  (%print-hub-info-field "bin" (getf result :bin-dir))
  (%print-hub-info-field "path"
                         (if (getf result :bin-in-path-p)
                             (%hub-message "value.ok")
                             (%hub-message "value.not-in-path")))
  (unless (getf result :bin-in-path-p)
    (%print-hub-info-field
     "hint"
     (%taffish-bin-path-export-command (getf result :bin-dir))))
  (when (getf result :dry-run-p)
    (%print-hub-info-field "action" (%hub-message "install.apply-hint")))
  (when (getf result :interface)
    (%hub-print-interface (getf result :interface)))
  nil)

(defun %hub-install-paths
    (home package-name version-id artifact-name &key bin-dir command-name)
  (let* ((install-root
           (%taffish-home-dir
            home
            (format nil "apps/~A/~A/" package-name version-id)))
         (source-dir (han.path:join-path install-root "source"))
         (command-bin-dir
           (han.path:directory-pathname
            (or bin-dir (%taffish-home-dir home "bin"))))
         (launcher-file (han.path:join-path command-bin-dir artifact-name))
         (command-launcher-file
           (and command-name
                (han.path:join-path command-bin-dir command-name)))
         (metadata-file (han.path:join-path install-root "install.json")))
    (list :install-root (han.path:->namestring install-root)
          :source-dir (han.path:->namestring source-dir)
          :bin-dir (han.path:->namestring command-bin-dir)
          :launcher-file (han.path:->namestring launcher-file)
          :command-launcher-file
          (and command-launcher-file
               (han.path:->namestring command-launcher-file))
          :metadata-file (han.path:->namestring metadata-file))))

(defun %hub-install-dependency-version-id (value)
  (cond
    ((or (null value) (eq value :null)) nil)
    ((and (stringp value)
          (or (string= value "")
              (string-equal value "latest")
              (string= value "*")))
     nil)
    ((stringp value) value)
    (t
     (%hub-error "install-dependency-string" :value (%hub-repr value)))))

(defun %hub-install-dependency-version-ids (value)
  (cond
    ((han.json:json-array-p value)
     (let ((items nil))
       (loop for item across value
             do (push (%hub-install-dependency-version-id item) items))
       (when (null items)
         (%hub-error "install-dependency-empty"))
       (nreverse items)))
    (t
     (list (%hub-install-dependency-version-id value)))))

(defun %hub-install-record-dependencies (record)
  (let ((dependencies (%hub-json-ref record "dependencies")))
    (cond
      ((or (null dependencies) (eq dependencies :null))
       nil)
      ((han.json:json-object-p dependencies)
       (mapcan
        (lambda (query)
          (mapcar (lambda (version-id)
                    (list :query query
                          :version-id version-id))
                  (%hub-install-dependency-version-ids
                   (han.json:get-json dependencies query))))
        (han.json:json-keys dependencies)))
      (t
       (%hub-error "install-dependencies-object")))))

(defun %hub-install-key (package-name version-id)
  (format nil "~A@~A" package-name version-id))

(defun %hub-install-matching-receipt-p (plan)
  ;; The filesystem may resolve several spellings to the same directory.
  ;; Compare the stored identity literally, including the App name.
  (let* ((home (getf plan :home))
         (file (getf plan :metadata-file))
         (entry (and (eq :present (%hub-install-path-state file :regular))
                     (%hub-uninstall-read-entry home file))))
    (and entry
         (every (lambda (key) (equal (getf plan key) (getf entry key)))
                '(:package-name :version-id :artifact-name))
         (equal (%hub-installed-path-key (getf plan :bin-dir) t)
                (%hub-installed-path-key (getf entry :bin-dir) t))
         (null (%hub-installed-path-problem entry)))))

(defun %hub-install-resolve-dependency (dependency index home bin)
  (let* ((query (getf dependency :query))
         (version-id (getf dependency :version-id))
         (resolved (%hub-resolve-info-target index query (%hub-version-selector version-id) "install"))
         (record (getf resolved :record))
         (package-name (%hub-install-safe-path-part
                        (getf resolved :package-name)
                        "dependency package name"))
         (resolved-version-id
           (%hub-install-safe-path-part
            (%hub-install-record-version-id record (getf resolved :version-id))
            "dependency version id"))
         (artifact-name
           (%hub-install-safe-path-part
            (%hub-install-artifact-name record resolved-version-id)
            "dependency artifact name")))
    (let ((command (%hub-install-command-name record)))
      (list* :home home :package-name package-name :version-id resolved-version-id
             :command-name command :artifact-name artifact-name :record record
             :origin-kind :hub-index
             (%hub-install-paths home package-name resolved-version-id artifact-name
                                 :bin-dir bin :command-name command)))))

(defun %hub-install-path-state (path expected-type)
  ;; Only ENOENT establishes absence. A link or an unexpected type is
  ;; not evidence that the installer would create a new file.
  (handler-case
      (if (eq (getf (han.host:file-info path) :type) expected-type)
          :present :unverified)
    (han.host:file-operation-error (e)
      (if (eql 2 (han.host:file-operation-error-errno e)) :missing :unverified))
    (error () :unverified)))

(defun %hub-install-path-effects (paths)
  (flet ((effect (key type)
           (ecase (%hub-install-path-state (getf paths key) type)
             (:missing :create) (:present :replace) (:unverified :unverified))))
    (list :install-root (effect :install-root :directory)
          :launcher-file (effect :launcher-file :regular)
          :command-launcher-file (effect :command-launcher-file :regular))))

(defun %hub-install-dependency-state (paths)
  ;; The real install check may refresh an alias. Observe only the evidence
  ;; it uses, without claiming that the installed package is healthy.
  (let ((root (%hub-install-path-state (getf paths :install-root) :directory))
        (launcher (%hub-install-path-state (getf paths :launcher-file) :regular)))
    (cond ((and (eq root :missing) (eq launcher :missing)) :missing)
          ((and (eq root :present) (eq launcher :present)
                (%hub-install-matching-receipt-p paths))
           :present)
          (t :unverified))))

(defun %hub-install-preview-dependency (dependency enabled index home bin-dir)
  (let ((requested (list :query (getf dependency :query)
                         :version-id (or (getf dependency :version-id) :null))))
    (cond
      ((not enabled) (list* :status :skipped requested))
      ((not index) (list* :status :unverified requested))
      (t
       (let ((plan (handler-case (%hub-install-resolve-dependency dependency index home bin-dir)
                     (error () (return-from %hub-install-preview-dependency
                                 (list* :status :unresolved requested))))))
         (list* :status (%hub-install-dependency-state plan)
                :package-name (getf plan :package-name) :resolved-version-id (getf plan :version-id)
                :artifact-name (getf plan :artifact-name) requested))))))

(defun %hub-check-dependency (plan preview-p)
  (let ((state (%hub-install-dependency-state plan)))
    (if (eq state :unverified)
        (progn
          ;; A known path collision also blocks previews. Incomplete evidence
          ;; remains visible as unverified and cannot authorize an install.
          (let ((root (getf plan :install-root)))
            (%hub-check-install-spelling root (han.path:directory-exists-p root)))
          (unless preview-p
            (%hub-error "installed-invalid" :command "install" :query (getf plan :package-name)
                        :version (format nil " ~A" (getf plan :version-id)))))
        (%hub-check-managed-launchers (getf plan :home) (getf plan :package-name)
                                      (getf plan :command-name) (getf plan :artifact-name)
                                      (getf plan :bin-dir)))
    state))

(defun %hub-prepare-install-interfaces (plans index dependencies-p &optional preview-p)
  ;; Reserve the whole set before fetching or replacing anything. Direct
  ;; plans carry the original receipt and force flag for interface reuse.
  (let ((seen (make-hash-table :test #'equal)) (pending nil))
    (labels ((visit (plan)
               (let ((key (list (getf plan :package-name) (getf plan :version-id))))
                 (when (gethash key seen) (return-from visit))
                 (setf (gethash key seen) t))
               (push plan pending)
               (when (and index dependencies-p)
                 (dolist (dep (%hub-install-record-dependencies (getf plan :record)))
                   (let ((child (handler-case
                                    (%hub-install-resolve-dependency
                                     dep index (getf plan :home) (getf plan :bin-dir))
                                  (error (e) (unless preview-p (error e))))))
                     (when (and child (eq :missing (%hub-check-dependency child preview-p)))
                       (visit (list* :scope (getf plan :scope) child))))))))
      (mapc #'visit plans))
    (%hub-check-batch-paths pending "install")
    (unless preview-p (mapc #'%hub-prepare-interface (nreverse pending)))))

(defun %hub-install-dependency
    (dependency index scope home user-home system-home system-bin-dir prompt-p verbose)
  (let* ((query (getf dependency :query))
         (bin (%taffish-command-bin-dir scope home system-bin-dir))
         (plan (%hub-install-resolve-dependency dependency index home bin))
         (id (getf plan :version-id)))
    (if (eq :present (%hub-check-dependency plan nil))
        (progn
          (%hub-install-refresh-command-alias home (getf plan :command-name) bin
                                              (getf plan :package-name))
          (list :query query :version-id id :package-name (getf plan :package-name)
                :artifact-name (getf plan :artifact-name) :installed-p t :skipped-p t))
        (hub-install :query query :version-id (%hub-version-selector id)
                     :scope scope :user-home user-home :system-home system-home
                     :system-bin-dir system-bin-dir :prompt-p prompt-p :verbose verbose))))

(defun hub-install (&key
                      repair-p
                      query
                      version-id
                      (scope :user)
                      user-home
                      system-home
                      system-bin-dir
                      force-p
                      dry-run-p
                      prompt-p
                      (install-dependencies-p t)
                      (verbose t)
                      record
                      package-name
                      query-kind
                      origin-kind
                      origin)
  (%with-operation-progress (verbose)
  (when repair-p
    (when (or force-p record) (%hub-error "repair-conflict"))
    (return-from hub-install
      (%hub-repair-install :targets (list (list :query query :version-id version-id))
                           :scope scope :user-home user-home :system-home system-home
                           :system-bin-dir system-bin-dir :dry-run-p dry-run-p
                           :prompt-p prompt-p :verbose verbose)))
  (let* ((normalized-scope (%normalize-taffish-scope scope))
         (user-home-path (%taffish-user-home user-home))
         (system-home-path (%taffish-system-home system-home))
         (system-bin-path (%taffish-system-bin-dir system-bin-dir))
         (home (%hub-selected-root
                (%taffish-home :scope normalized-scope
                               :user-home user-home-path
                               :system-home system-home-path)))
         (index (unless record
                  (or *hub-install-index* (%hub-load-index home "install"))))
         (resolved (and index
                        (%hub-resolve-info-target index
                                                  query
                                                  version-id
                                                  "install")))
         (record (or record (getf resolved :record)))
         (record-repository-url (%hub-json-string record "repository_url"))
         (package-name (%hub-install-safe-path-part
                        (or package-name
                            (getf resolved :package-name)
                            (%hub-json-string record "name"))
                        "package name"))
         (resolved-version-id
           (%hub-install-safe-path-part
            (%hub-install-record-version-id record
                                            (or (getf resolved :version-id)
                                                version-id))
            "version id"))
         (source-url (%hub-install-source-url record))
         (source-resolution
           (multiple-value-list
            (%resolve-taffish-source-url source-url
                                         :scope normalized-scope
                                         :user-home user-home-path
                                         :system-home system-home-path)))
         (resolved-source-url (first source-resolution))
         (source-rewrite-rule (second source-resolution))
         (source-ref (%hub-install-source-ref record resolved-version-id))
         (source-commit (%hub-install-source-commit record))
         (artifact-name
           (%hub-install-safe-path-part
            (%hub-install-artifact-name record resolved-version-id)
            "artifact name"))
         (command-name
           (%hub-install-safe-path-part
            (%hub-install-command-name record)
            "command name"))
         (command-bin-dir
           (if (eq normalized-scope :user) (%hub-checked-user-bin home)
               (%taffish-command-bin-dir normalized-scope home system-bin-path)))
         (paths (%hub-install-paths home
                                    package-name
                                    resolved-version-id
                                    artifact-name
                                    :bin-dir command-bin-dir
                                    :command-name command-name))
         (install-root (getf paths :install-root))
         (source-dir (getf paths :source-dir))
         (bin-dir (getf paths :bin-dir))
         (launcher-file (getf paths :launcher-file))
         (command-launcher-file (getf paths :command-launcher-file))
         (metadata-file (getf paths :metadata-file))
         (dependencies (%hub-install-record-dependencies record))
         (dependency-results nil)
         (install-key (%hub-install-key package-name resolved-version-id))
         (origin-kind (or origin-kind :hub-index))
         (origin (or origin record-repository-url source-url))
         (result (append
                  (list :scope normalized-scope
                        :home (%directory-namestring home)
                        :query (or query package-name)
                        :query-kind (or query-kind
                                        (getf resolved :query-kind))
                        :package-name package-name
                        :version-id resolved-version-id
                        :artifact-name artifact-name
                        :command-name command-name
                        :source-url source-url
                        :resolved-source-url resolved-source-url
                        :source-rewrite-rule source-rewrite-rule
                        :source-ref source-ref
                        :source-commit source-commit
                        :source-commit-verified-p nil
                        :actual-source-commit nil
                        :origin-kind origin-kind
                        :origin origin
                        :dependencies dependencies
                        :bin-in-path-p
                        (%taffish-command-bin-dir-in-path-p command-bin-dir)
                        :force-p force-p
                        :dry-run-p dry-run-p
                        :installed-p nil
                        :record record)
                  paths)))
    (unless (%hub-non-empty-string-p source-url)
      (%hub-error "install-no-source"))
    (when (member install-key *hub-install-stack* :test #'string=)
      (%hub-error "install-circular"
                  :chain (format nil "~{~A~^ -> ~}"
                                 (reverse *hub-install-stack*))
                  :package install-key))
    ;; A preceding Flow can already have installed a later direct target.
    ;; Keep its result without reinstalling or printing it twice. Existing
    ;; installations skipped by dependency lookup never enter this table.
    (let ((completed (and *hub-batch-dependency-installs* (null *hub-install-stack*)
                          (not dry-run-p) (gethash metadata-file *hub-batch-dependency-installs*))))
      (when completed
        (unless (and (equal launcher-file (getf completed :launcher-file))
                     (han.path:file-exists-p metadata-file) (han.path:file-exists-p launcher-file))
          (%hub-error "target-changed" :command "install" :query query))
        (let ((direct (copy-list completed)))
          (setf (getf direct :query) query
                (getf direct :query-kind) (getf result :query-kind)
                (getf direct :force-p) force-p)
          (return-from hub-install direct))))
    (flet ((check-bin ()
             (%hub-check-install-spelling command-launcher-file
                                          (han.path:file-exists-p command-launcher-file))
             ;; Check ownership while the original receipt is still in place.
             (when (and (eq normalized-scope :user)
                        (not (equal (%hub-installed-path-key (%hub-checked-user-bin home) t)
                                    (%hub-installed-path-key command-bin-dir t))))
               (%hub-error "unsafe-user-bin" :path bin-dir))
             (when (and force-p
                        (not (eq :missing (%hub-install-path-state install-root :directory)))
                        (not (%hub-install-matching-receipt-p result)))
               (%hub-error "batch-conflict" :command "install" :path install-root))
             (%hub-check-managed-launchers home package-name command-name artifact-name command-bin-dir))
           (perform-install (previous)
      (let ((*hub-install-stack* (cons install-key *hub-install-stack*))
            (*hub-install-index* index))
      (%hub-install-ensure-free-paths install-root
                                      launcher-file
                                      force-p
                                      dry-run-p)
      (cond
        (dry-run-p
         (setf (getf result :interface)
               (if (%hub-reinstall-preserves-interfaces-p result)
                   (%hub-post-install result :dry-run-p t)
                   (%hub-preview-interface result)))
         (when verbose
           (%hub-install-print-result result))
         (append result
                 (list :path-effects (%hub-install-path-effects paths)
                       :install-dependencies-p (not (null install-dependencies-p))
                       :dependency-preview
                       (map 'vector
                            (lambda (dep)
                              (%hub-install-preview-dependency
                               dep install-dependencies-p index home command-bin-dir))
                            dependencies))))
        (t
         (let ((success-p nil)
               (wrote-command-launcher-p nil)
               (alias-result nil))
           (handler-case
               (progn
                 (%ensure-directory (%taffish-home-dir home "apps"))
                 (%ensure-directory bin-dir)
                 (%ensure-directory install-root)
                 (%operation-stage "fetch" :target artifact-name)
                 (%operation-progress-yield)
                 (%hub-install-copy-or-clone-source
                  resolved-source-url
                  source-ref
                  source-dir
                  :prompt-p prompt-p
                  :verbose verbose)
                 (%operation-stage "verify-source" :target artifact-name)
                 (let ((actual-source-commit
                         (%hub-install-verify-source-commit
                          (%hub-install-source-verification-dir
                           resolved-source-url
                           source-dir)
                          source-commit
                          :source-url resolved-source-url
                          :source-ref source-ref)))
                   (when actual-source-commit
                     (setf (getf result :actual-source-commit) actual-source-commit
                           (getf result :source-commit-verified-p) t
                           result (%hub-install-linked-blob result
                                   (%hub-install-local-source-dir resolved-source-url) actual-source-commit))))
                 (%operation-stage "build" :target artifact-name)
                 (let* ((build (project-build :start-dir source-dir
                                              :command-p t
                                              :image-p nil
                                              :user-home user-home-path
                                              :system-home system-home-path
                                              :verbose nil))
                        (command (getf build :command))
                        (built-artifact (getf command :artifact-name))
                        (command-file (getf command :command-file)))
                   (unless (and built-artifact
                                (string= built-artifact artifact-name))
                     (%hub-error "install-command-mismatch"
                                 :expected artifact-name
                                 :actual (or built-artifact "<missing>")))
                   (%operation-stage "verify" :target artifact-name)
                   (%hub-install-write-launcher launcher-file
                                                command-file
                                                :launcher-name artifact-name
                                                :artifact-name artifact-name)
                   (setf (getf result :command-file) command-file
                         (getf result :dependency-results) dependency-results
                         (getf result :build) build
                         (getf result :installed-p) t)
                   (%hub-install-write-json-file
                    metadata-file
                    (%hub-install-metadata-json result record))
                   (when (and command-launcher-file
                              (not (string= command-name artifact-name)))
                     (setf alias-result
                           (%hub-install-refresh-command-alias
                            home
                            command-name
                            command-bin-dir package-name)
                           wrote-command-launcher-p t)
                     (setf result (append alias-result result)))
                   ;; Restore the exact previous generations and guards before
                   ;; comparing the new recommendation. No CWL is copied.
                   (when previous
                     (%hub-repair-rename (han.path:join-path previous "interfaces/")
                                         (han.path:join-path install-root "interfaces/") t))
                   ;; Optional resources must never trigger App rollback.
                   (setf success-p t)
                   (setf (getf result :interface) (%hub-post-install result))
                   (when (and *hub-batch-dependency-installs* (rest *hub-install-stack*))
                     (setf (gethash metadata-file *hub-batch-dependency-installs*) result))
                   (when verbose
                     (%hub-install-print-result result))
                   result))
             (error (c)
               (unless success-p
                 (%hub-install-delete-file-if-exists launcher-file)
                 (when wrote-command-launcher-p
                   (%hub-install-delete-file-if-exists command-launcher-file))
                 (%hub-install-delete-dir-if-exists install-root))
             (error c)))))))))
      (if dry-run-p
          (progn
            (check-bin)
            (when (and install-dependencies-p dependencies)
              (%hub-prepare-install-interfaces (list result) index t t))
            (perform-install nil))
          (%with-interface-catalog-cache ()
            (unless *hub-write-lock-token*
              (check-bin)
              (%hub-install-ensure-free-paths install-root launcher-file force-p t)
              (%hub-prepare-install-interfaces (list result) index install-dependencies-p))
            (%hub-call-with-write-locks
             home command-bin-dir
             (lambda ()
               (check-bin)
               ;; Resolve children before moving the parent or entering its
               ;; cleanup handler. A child can occupy a previously free path.
               (when (and install-dependencies-p dependencies)
                 (%hub-install-ensure-free-paths install-root launcher-file force-p t)
                 (let ((*hub-install-stack* (cons install-key *hub-install-stack*))
                       (*hub-install-index* index))
                   (setf dependency-results
                         (loop for dep in dependencies collect
                               (%hub-install-dependency dep index normalized-scope home
                                                        user-home-path system-home-path
                                                        system-bin-path prompt-p verbose))))
                 (check-bin))
               (%hub-call-with-reinstall result #'perform-install)))))))))

(defun %hub-install-project-version-id (project)
  (format nil "~A-r~A"
          (getf project :version)
          (getf project :release)))

(defun %hub-install-project-kind-string (project)
  (string-downcase (string (getf project :kind))))

(defun %hub-install-project-dependencies-json (dependencies)
  (when dependencies
    (let ((table (make-hash-table :test #'equal))
          (items nil))
      (dolist (dependency dependencies)
        (pushnew (getf dependency :version)
                 (gethash (getf dependency :command) table)
                 :test #'string=))
      (maphash
       (lambda (command versions)
         (let ((ordered (nreverse versions)))
           (push (cons command
                       (if (cdr ordered)
                           (coerce ordered 'vector)
                           (first ordered)))
                 items)))
       table)
      (apply #'han.json:json-object
             (sort items #'string< :key #'car)))))

(defun %hub-install-project-smoke-json (smoke)
  (when smoke
    (han.json:json-object
     (cons "backend" (getf smoke :backend))
     (cons "timeout" (getf smoke :timeout))
     (cons "exist" (coerce (or (getf smoke :exist) nil) 'vector))
     (cons "test" (coerce (or (getf smoke :test) nil) 'vector)))))

(defun %hub-install-project-record (project)
  (let* ((version-id (%hub-install-project-version-id project))
         (container-image (getf project :container-image))
         (dockerfile (getf project :dockerfile))
         (dependencies
           (%hub-install-project-dependencies-json
            (getf project :dependencies)))
         (smoke (%hub-install-project-smoke-json (getf project :smoke))))
    (han.json:json-object
     (cons "name" (getf project :name))
     (cons "kind" (%hub-install-project-kind-string project))
     (cons "version" (getf project :version))
     (cons "release" (getf project :release))
     (cons "version_id" version-id)
     (cons "tag" (format nil "v~A" version-id))
     (cons "license" (or (getf project :license) :null))
     (cons "repository_url" (or (getf project :repository-url) :null))
     (cons "command"
           (han.json:json-object
            (cons "name" (getf project :command-name))))
     (cons "runtime"
           (han.json:json-object
            (cons "pipe" (getf project :runtime-pipe))
            (cons "command_mode" (getf project :runtime-command-mode))))
     (cons "paths"
           (han.json:json-object
            (cons "main" (getf project :main-path))
            (cons "help" "docs/help.md")
            (cons "dockerfile" (or dockerfile :null))))
     (cons "container"
           (if container-image
               (han.json:json-object
                (cons "image" container-image)
                (cons "dockerfile" (or dockerfile :null))
                (cons "image_tag" version-id))
               :null))
     (cons "smoke" (or smoke :null))
     (cons "source"
           (han.json:json-object
            (cons "local_path" (getf project :root-dir))
            (cons "ref" "working-tree")))
     (cons "dependencies" (or dependencies :null)))))

(defun hub-install-from-project (&key
                                   (start-dir (han.os:current-directory))
                                   (scope :user)
                                   user-home
                                   system-home
                                   system-bin-dir
                                   force-p
                                   dry-run-p
                                   prompt-p
                                   (verbose t))
  (let* ((project (%read-checked-project start-dir))
         (version-id (%hub-install-project-version-id project))
         (record (%hub-install-project-record project)))
    (hub-install :query (getf project :name)
                 :version-id version-id
                 :scope scope
                 :user-home user-home
                 :system-home system-home
                 :system-bin-dir system-bin-dir
                 :force-p force-p
                 :dry-run-p dry-run-p
                 :prompt-p prompt-p
                 :install-dependencies-p nil
                 :verbose verbose
                 :record record
                 :package-name (getf project :name)
                 :query-kind :local-project
                 :origin-kind :local-project
                 :origin (getf project :root-dir))))

(defun %hub-install-print-many-summary (results)
  (%hub-print-message "install.batch" :count (length results))
  (%hub-print-message
   "install.batch-counts"
   :installed (count-if (lambda (result) (getf result :installed-p)) results)
   :skipped (count-if-not (lambda (result) (getf result :installed-p)) results))
  (%hub-print-message
   "batch.commands"
   :commands (format nil "~{~A~^, ~}"
                     (mapcar (lambda (result)
                               (or (getf result :artifact-name)
                                   (getf result :query)))
                             results))))

(defun %hub-path-folds-case-p (path)
  ;; Probe only possible collisions. A cold preview has no apps/ or bin/
  ;; yet, so try another spelling of an existing ancestor without writing.
  (loop for dir = (%parent-directory path) then (%parent-directory dir)
        for parent = (and dir (%parent-directory dir))
        for leaf = (and parent (%directory-leaf-name dir))
        while parent
        when (and (some #'both-case-p leaf) (han.path:directory-exists-p dir))
          do (let* ((alt (if (some #'lower-case-p leaf)
                             (string-upcase leaf) (string-downcase leaf)))
                    (other (han.path:join-path parent alt)))
               (return (and (han.path:directory-exists-p other)
                            (let ((a (han.host:file-info dir)) (b (han.host:file-info other)))
                              (and (= (getf a :device) (getf b :device))
                                   (= (getf a :inode) (getf b :inode)))))))))

(defun %hub-check-batch-paths (plans label)
  ;; Versions of the same package may share the unversioned command, but
  ;; every installation directory and exact launcher must be unique.
  (let ((seen (make-hash-table :test #'equal))
        (spelling (make-hash-table :test #'equalp)))
    (flet ((reserve (path &optional alias-owner)
             (when path
               (let ((owner (gethash path seen)) (prior (gethash path spelling)))
                 (when (or (and owner (not (equal owner alias-owner)))
                           (and prior (not (equal prior path)) (%hub-path-folds-case-p path)))
                   (%hub-error "batch-conflict" :command label :path path)))
               (setf (gethash path seen) (or alias-owner t)
                     (gethash path spelling) path))))
      (dolist (plan plans)
        (reserve (getf plan :install-root))
        (reserve (getf plan :launcher-file))
        (reserve (getf plan :command-launcher-file) (getf plan :package-name))))))

(defun %hub-apply-batch (home label items dry-run-p verbose action printer &optional prepare)
  "Check every direct target before taking any write lock. A later build or
network failure does not roll back earlier successful operations."
  (when (null (rest items))
    (incf *operation-item*)
    (return-from %hub-apply-batch (list (funcall action (first items) dry-run-p verbose))))
  (flet ((preview (item) (funcall action item t nil)))
    (let* ((plans (mapcar #'preview items))
           (bins (remove nil (mapcar (lambda (plan) (getf plan :bin-dir)) plans))))
      ;; Check explicit targets before dependency traversal coalesces shared nodes.
      (%hub-check-batch-paths plans label)
      (when prepare (funcall prepare plans dry-run-p))
      (cond
        ((or dry-run-p (null bins))
         (unless dry-run-p
           (dolist (plan plans) (setf (getf plan :dry-run-p) nil)))
         (when verbose (mapc printer plans))
         plans)
        (t
         (%hub-call-with-write-locks
          home bins
          (lambda ()
            ;; Recheck the whole selection together. In particular an alias
            ;; must not start pointing at a different uninstall target.
            (loop for item in items for plan in plans
                  for fresh = (preview item)
                  unless (every (lambda (key) (equal (getf plan key) (getf fresh key)))
                                '(:package-name :version-id :artifact-name :install-root
                                  :bin-dir :launcher-file :command-launcher-file))
                    do (%hub-error "target-changed" :command label :query (getf item :query)))
            (loop for item in items
                  do (incf *operation-item*)
                  collect (funcall action item nil verbose)))))))))

(defun %hub-install-batch (home index items scope user-home system-home system-bin-dir
                           force-p dry-run-p prompt-p dependencies-p verbose)
  (let ((*hub-install-index* index)
        (*hub-batch-dependency-installs* (and (rest items) (not dry-run-p)
                                              (make-hash-table :test #'equal)))
        (*operation-item* 0) (*operation-total* (length items)))
    (flet ((install (item preview-p print-p)
             (hub-install :query (getf item :query) :version-id (getf item :version-id)
                          :scope scope :user-home user-home :system-home system-home
                          :system-bin-dir system-bin-dir :force-p force-p
                          :dry-run-p preview-p :prompt-p prompt-p
                          :install-dependencies-p dependencies-p :verbose print-p))
           (prepare (plans preview-p)
             (%hub-prepare-install-interfaces plans index dependencies-p preview-p)))
      (%with-interface-catalog-cache ()
        (%hub-apply-batch home "install" items dry-run-p verbose
                          #'install #'%hub-install-print-result #'prepare)))))

(defun hub-install-many (&key
                           repair-p
                           targets
                           positionals-p
                           (scope :user)
                           user-home
                           system-home
                           system-bin-dir
                           force-p
                           dry-run-p
                           prompt-p
                           (install-dependencies-p t)
                           (verbose t))
  (%with-operation-progress (verbose)
  (when repair-p
    (when force-p (%hub-error "repair-conflict"))
    (return-from hub-install-many
      (%hub-repair-install :targets targets :positionals-p positionals-p
                           :scope scope
                           :user-home user-home :system-home system-home
                           :system-bin-dir system-bin-dir :dry-run-p dry-run-p
                           :prompt-p prompt-p :verbose verbose)))
  (let* ((normalized (%hub-normalize-targets targets "install" positionals-p))
         (home (%hub-selected-root (%taffish-home :scope scope :user-home user-home
                                                  :system-home system-home)))
         (index (%hub-load-index home "install"))
         (items (%hub-index-targets index normalized "install" positionals-p))
         (results (%hub-install-batch home index items scope user-home system-home system-bin-dir
                                      force-p dry-run-p prompt-p install-dependencies-p verbose)))
    (when (and verbose (> (length results) 1))
      (%hub-install-print-many-summary results))
    (list :scope scope :target-count (length results) :targets items
          :results results :dry-run-p dry-run-p :force-p force-p))))
