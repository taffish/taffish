(in-package :taf.core)

;;;; ============================================================
;;;; project / check.lisp
;;;; ============================================================

(defun %string-prefix-p (prefix string &key (test #'char=))
  (and (stringp prefix)
       (stringp string)
       (<= (length prefix) (length string))
       (loop for i from 0 below (length prefix)
             always (funcall test (char prefix i) (char string i)))))

(defun %blank-string-p (string)
  (or (null string)
      (and (stringp string)
           (string= "" (string-trim '(#\Space #\Tab #\Newline #\Return)
                                    string)))))

(defun %trim-string (string)
  (string-trim '(#\Space #\Tab #\Newline #\Return) string))

(defun %toml-section-line-p (line)
  (let ((clean (%trim-string line)))
    (and (>= (length clean) 3)
         (char= #\[ (char clean 0))
         (char= #\] (char clean (1- (length clean)))))))

(defun %toml-section-name (line)
  (let ((clean (%trim-string line)))
    (string-downcase (subseq clean 1 (1- (length clean))))))

(defun %split-once (string split-char)
  (let ((len (length string)))
    (labels ((scan (index)
               (cond
                 ((>= index len)
                  (values string nil))
                 ((char= split-char (char string index))
                  (values (subseq string 0 index)
                          (subseq string (1+ index))))
                 (t
                  (scan (1+ index))))))
      (scan 0))))

(defun %parse-toml-quoted-string-at (string pos)
  (unless (and (< pos (length string))
               (char= #\" (char string pos)))
    (%project-error "check-toml-string-position"
                    :position pos
                    :value (%project-repr string)))
  (incf pos)
  (let ((out (make-string-output-stream)))
    (loop
      (when (>= pos (length string))
        (%project-error "check-toml-string-unterminated"
                        :value (%project-repr string)))
      (let ((char (char string pos)))
        (incf pos)
        (cond
          ((char= char #\")
           (return (values (get-output-stream-string out) pos)))
          ((char= char #\\)
           (when (>= pos (length string))
             (%project-error "check-toml-escape-unterminated"
                             :value (%project-repr string)))
           (let ((escape (char string pos)))
             (incf pos)
             (case escape
               (#\" (write-char #\" out))
               (#\\ (write-char #\\ out))
               (#\n (write-char #\Newline out))
               (#\r (write-char #\Return out))
               (#\t (write-char #\Tab out))
               (otherwise
                (%project-error "check-toml-escape"
                                :escape escape
                                :value (%project-repr string))))))
          (t
           (write-char char out)))))))

(defun %toml-array-skip-ws (string pos)
  (loop while (and (< pos (length string))
                   (member (char string pos)
                           '(#\Space #\Tab #\Newline #\Return)
                           :test #'char=))
        do (incf pos)
        finally (return pos)))

(defun %parse-toml-string-array (value)
  (let ((pos 1)
        (items nil)
        (len (length value)))
    (setf pos (%toml-array-skip-ws value pos))
    (when (and (< pos len) (char= #\] (char value pos)))
      (return-from %parse-toml-string-array nil))
    (loop
      (multiple-value-bind (item next-pos)
          (%parse-toml-quoted-string-at value pos)
        (push item items)
        (setf pos (%toml-array-skip-ws value next-pos)))
      (cond
        ((>= pos len)
         (%project-error "check-toml-array-unterminated"
                         :value (%project-repr value)))
        ((char= #\, (char value pos))
         (setf pos (%toml-array-skip-ws value (1+ pos))))
        ((char= #\] (char value pos))
         (setf pos (%toml-array-skip-ws value (1+ pos)))
         (unless (= pos len)
           (%project-error "check-toml-array-trailing"
                           :value (%project-repr value)))
         (return (nreverse items)))
       (t
        (%project-error "check-toml-array-separator"
                        :value (%project-repr value)))))))

(defun %parse-toml-value (raw-value)
  (let* ((value (%trim-string raw-value))
         (len (length value)))
    (cond
      ((and (>= len 2)
            (char= #\[ (char value 0))
            (char= #\] (char value (1- len))))
       (%parse-toml-string-array value))
      ((and (>= len 2)
            (char= #\" (char value 0))
            (char= #\" (char value (1- len))))
       (multiple-value-bind (string pos)
           (%parse-toml-quoted-string-at value 0)
         (unless (= pos len)
           (%project-error "check-toml-string-trailing"
                           :value (%project-repr value)))
         string))
      ((string-equal value "true")
       t)
      ((string-equal value "false")
       nil)
      ((and (> len 0)
            (every #'digit-char-p value))
       (parse-integer value))
      (t
       (%project-error "check-toml-value"
                       :value (%project-repr raw-value))))))

(defvar *project-regular-input-p* nil
  "Optional regular-file probe for a caller which already checks this operation's paths.")

(defun %project-nonregular-input (paths)
  ;; Probe exactly the members the caller intends to open. Keep argv bounded
  ;; and use the exit status to identify the first non-regular path in a batch.
  (when *project-regular-input-p*
    (return-from %project-nonregular-input (find-if-not *project-regular-input-p* paths)))
  (loop while paths do
    (let* ((batch (loop with size = 0 repeat 100 while (and paths (< size 60000))
                        collect (let ((name (%project-posix-filename (pop paths))))
                                  (incf size (+ 16 (* 4 (length name))))
                                  name)))
           (code (nth-value 2
                   (han.os:run-program
                    (list* "/bin/sh" "-c"
                           "i=0; for p do i=$((i+1)); test -f \"$p\" || exit \"$i\"; done"
                           "taf-inputs" batch)
                    :output nil :error-output nil :ignore-error-status t))))
      (unless (eql code 0)
        (return (or (and (typep code '(integer 1 100)) (nth (1- code) batch))
                    (first batch)))))))

(defun %require-project-inputs (paths)
  (let ((invalid (%project-nonregular-input paths)))
    (when invalid (%project-error "input-file-type" :path invalid)))
  paths)

(defun %require-project-input (path)
  (%require-project-inputs (list path))
  path)

(defun %parse-taffish-toml (toml-path)
  "Parse the small taffish.toml subset generated by `taf new`."
  (let ((table (make-hash-table :test #'equal))
        (section nil))
    (dolist (line (han.os:load-lines (%require-project-input toml-path)))
      (let ((clean (%trim-string line)))
        (cond
          ((or (%blank-string-p clean)
               (char= #\# (char clean 0)))
           nil)
          ((%toml-section-line-p clean)
           (setf section (%toml-section-name clean))
           (when (gethash section table)
             (%project-error "check-toml-section-duplicate"
                             :section section))
           (setf (gethash section table)
                 (make-hash-table :test #'equal)))
          (section
           (multiple-value-bind (raw-key raw-value)
               (%split-once clean #\=)
             (unless raw-value
               (%project-error "check-toml-line" :line line))
             (let* ((key (%trim-string raw-key))
                    (section-table (gethash section table)))
               (when (%blank-string-p key)
                 (%project-error "check-toml-key-empty" :section section))
               (when (gethash key section-table)
                 (%project-error "check-toml-key-duplicate"
                                 :section section
                                 :key key))
               (setf (gethash key section-table)
                     (%parse-toml-value raw-value)))))
          (t
           (%project-error "check-toml-key-before-section" :line line)))))
    table))

(defun %toml-section (toml section-name)
  (or (gethash section-name toml)
      (%project-error "check-toml-section-missing"
                      :section section-name)))

(defun %toml-ref (toml section-name key &key required)
  (let ((section (%toml-section toml section-name)))
    (multiple-value-bind (value found-p)
        (gethash key section)
      (cond
        (found-p value)
        (required
         (%project-error "check-toml-field-missing"
                         :section section-name
                         :key key))
        (t nil)))))

(defun %toml-optional-ref (toml section-name key)
  (let ((section (gethash section-name toml)))
    (when section
      (gethash key section))))

(defun %toml-optional-section-alist (toml section-name)
  (let ((section (gethash section-name toml))
        (items nil))
    (when section
      (maphash
       (lambda (key value)
         (push (cons key value) items))
       section)
      (sort items #'string< :key #'car))))

(defun %toml-optional-section (toml section-name)
  (gethash section-name toml))

(defun %ensure-string-field (value field-name)
  (when (%blank-string-p value)
    (%project-error "check-field-empty" :field field-name))
  (unless (stringp value)
    (%project-error "check-field-string"
                    :field field-name
                    :value (%project-repr value)))
  value)

(defun %ensure-boolean-field (value field-name)
  (unless (or (eql value t) (eql value nil))
    (%project-error "check-field-boolean"
                    :field field-name
                    :value (%project-repr value)))
  value)

(defun %ensure-project-relative-path (path field-name)
  (%ensure-string-field path field-name)
  (let ((p (han.path:->pathname path)))
    (when (han.path:absolute-pathname-p p)
      (%project-error "check-path-relative"
                      :field field-name
                      :value (%project-repr path)))
    (when (member :up (pathname-directory p) :test #'eql)
      (%project-error "check-path-escape"
                      :field field-name
                      :value (%project-repr path))))
  path)

(defun %ensure-kind (kind)
  (cond
    ((string= kind "tool") :tool)
    ((string= kind "flow") :flow)
    (t
     (%project-error "check-kind" :value (%project-repr kind)))))

(defun %ensure-release (release)
  (unless (and (integerp release)
               (> release 0))
    (%project-error "check-release" :value (%project-repr release)))
  release)

(defun %ensure-main-path (main)
  (%ensure-project-relative-path main "[package].main")
  (unless (string-equal (pathname-type (pathname main)) "taf")
    (%project-error "check-main-path" :value (%project-repr main)))
  main)

(defun %split-string-on-char (string split-char)
  (let ((start 0)
        (parts nil)
        (len (length string)))
    (loop for index from 0 below len
          do (when (char= split-char (char string index))
               (push (subseq string start index) parts)
               (setf start (1+ index))))
    (push (subseq string start) parts)
    (nreverse parts)))

(defun %ensure-container-build-platforms (build-platforms)
  (%ensure-string-field build-platforms "[container].build_platforms")
  (let ((items (%split-string-on-char build-platforms #\,)))
    (dolist (raw-item items)
      (let* ((item (%trim-string raw-item))
             (slash (position #\/ item)))
        (when (%blank-string-p item)
          (%project-error "check-platform-empty"
                          :value (%project-repr build-platforms)))
        (when (or (find #\Space item)
                  (find #\Tab item)
                  (null slash)
                  (= slash 0)
                  (= slash (1- (length item))))
          (%project-error "check-platform"
                          :value (%project-repr item))))))
  build-platforms)

(defparameter *default-smoke-backend*
  "docker")

(defun %ensure-smoke-backend (value)
  (let ((backend (or value *default-smoke-backend*)))
    (%ensure-string-field backend "[smoke].backend")
    (unless (member backend '("docker" "podman" "apptainer")
                    :test #'string-equal)
      (%project-error "check-smoke-backend"
                      :value (%project-repr backend)))
    (string-downcase backend)))

(defun %ensure-smoke-timeout (value)
  (let ((timeout (or value *default-smoke-timeout*)))
    (unless (and (integerp timeout)
                 (> timeout 0))
      (%project-error "check-smoke-timeout"
                      :value (%project-repr timeout)))
    timeout))

(defun %ensure-smoke-string-list (value field-name)
  (cond
    ((null value)
     nil)
    ((listp value)
     (dolist (item value)
       (%ensure-string-field item field-name))
     value)
    (t
     (%project-error "check-string-array"
                     :field field-name
                     :value (%project-repr value)))))

(defun %smoke-placeholder-string-p (value)
  (and (stringp value)
       (let ((trimmed (%trim-string value)))
         (or (string-equal trimmed "TODO")
             (string-equal trimmed "TODO --help")))))

(defun %ensure-smoke-no-placeholders (items field-name)
  (dolist (item items)
    (when (%smoke-placeholder-string-p item)
      (%project-error "check-smoke-placeholder"
                      :field field-name
                      :value (%project-repr item)))))

(defun %ensure-smoke (smoke-section containerized-p)
  (cond
    ((null smoke-section)
     (when containerized-p
       (%project-error "check-smoke-required"))
     nil)
    (t
     (let* ((backend (%ensure-smoke-backend
                      (gethash "backend" smoke-section)))
            (timeout (%ensure-smoke-timeout
                      (gethash "timeout" smoke-section)))
            (exist (%ensure-smoke-string-list
                    (gethash "exist" smoke-section)
                    "[smoke].exist"))
            (test (%ensure-smoke-string-list
                   (gethash "test" smoke-section)
                   "[smoke].test")))
       (when (and (null exist)
                  (null test))
         (%project-error "check-smoke-empty"))
       (%ensure-smoke-no-placeholders exist "[smoke].exist")
       (%ensure-smoke-no-placeholders test "[smoke].test")
       (list :backend backend
             :timeout timeout
             :exist exist
             :test test)))))

(defun %ensure-dependencies (dependencies)
  (let ((results nil))
    (dolist (dependency dependencies (nreverse results))
      (let ((command (car dependency))
            (versions (cdr dependency)))
        (%ensure-string-field command "[dependencies] key")
        (unless (%string-prefix-p "taf-" command)
          (%project-error "check-dependency-command"
                          :prefix "[check]"
                          :value (%project-repr command)))
        (unless (listp versions)
          (setf versions (list versions)))
        (when (null versions)
          (%project-error "check-dependency-empty"
                          :prefix "[check]"
                          :command command))
        (dolist (version versions)
          (%ensure-string-field version
                                (format nil "[dependencies].~A" command))
          (pushnew (list :command command :version version)
                   results
                   :test (lambda (left right)
                           (and (string= (getf left :command)
                                         (getf right :command))
                                (string= (getf left :version)
                                         (getf right :version))))))))))

(defun %check-taf-main-file (main-file)
  (unless (%project-file-exists-p main-file)
    (%project-error "check-main-missing"
                    :path (han.path:->namestring main-file)))
  (taffish.core:parse-taf (han.os:load-string (%require-project-input main-file))))

(defun %static-subtag-head-string (line)
  (when (and (taffish.core:taf-line-p line)
             (eql (taffish.core:taf-line-kind line) :tag)
             (eql (taffish.core:taf-line-subkind line) :subtag))
    (let ((parts nil))
      (dolist (token (taffish.core:taf-line-tokens line)
               (format nil "~{~A~}" (nreverse parts)))
        (unless (eql (taffish.core:taf-token-kind token) :text)
          (return-from %static-subtag-head-string nil))
        (push (taffish.core:taf-token-value token) parts)))))

(defun %dependency-ws-char-p (char)
  (member char '(#\Space #\Tab #\Newline #\Return) :test #'char=))

(defun %dependency-first-word (string)
  (let* ((clean (%trim-string string))
         (len (length clean)))
    (when (> len 0)
      (let ((end (or (position-if #'%dependency-ws-char-p clean)
                     len)))
        (subseq clean 0 end)))))

(defun %scan-taf-dependency-queries-in-line
    (line &key (error-prefix "[check]") source-line)
  (let* ((source (or source-line (first (taffish.core:lex-taf line))))
         (nodes
           (when source (handler-case
               (taffish.emitter.builtins.taffish::%scan-inline-parts
                (taffish.emitter.builtins.taffish::%source-inline-parts source)
                (taffish.core:taf-line-line-number source) line)
             (taffish.core:taffish-error (problem)
               (unless (equal (taffish.core::taffish-error-hint problem) '("call-close"))
                 (error problem))
               (taffish.core:signal-taffish-error
                (%project-message "error.check-flow-ref-unclosed" :prefix error-prefix :line line)
                :line (taffish.core:taffish-error-line problem)
                :column (taffish.core:taffish-error-column problem)
                :source-string line :hint '("call-close"))))))
         (deps nil))
    (dolist (node nodes (nreverse deps))
      (when (eq (getf node :kind) :taf-app)
        (let ((command
                (%dependency-first-word
                 (taffish.emitter.builtins.taffish::%inline-parts-string
                  (getf node :parts)))))
          (unless (%string-prefix-p "taf-" command)
            (taffish.core:signal-taffish-error
             (if (%blank-string-p command)
                 (%project-message "error.check-flow-ref-empty" :prefix error-prefix :line line)
                 (%project-message "error.check-flow-command" :prefix error-prefix
                                   :value (%project-repr command)))
             :line (taffish.core:taf-line-line-number source)
             :column (getf node :line-column) :source-string line :hint '("call")))
          (push command deps))))))

(defun %taffish-block-p (block)
  (let ((head (car block)))
    (and head
         (let ((tag (%static-subtag-head-string head)))
           (and tag (string-equal (%trim-string tag) "taffish"))))))

(defun %flow-dependency-queries-from-program (taf-program &key (error-prefix "[check]"))
  (let ((deps nil))
    (dolist (block (taffish.core:taf-program-body taf-program))
      (when (%taffish-block-p block)
        (dolist (line (cdr block))
          (when (eql (taffish.core:taf-line-kind line) :code)
            (dolist (dep (%scan-taf-dependency-queries-in-line
                          (taffish.core:taf-line-raw-string line)
                          :source-line line
                          :error-prefix error-prefix))
              (pushnew dep deps :test #'string=))))))
    (nreverse deps)))

(defun %flow-dependency-queries (project &key taf-program (error-prefix "[check]"))
  (let ((deps nil))
    (when (eql (getf project :kind) :flow)
      (let ((program (or taf-program
                         (taffish.core:parse-taf
                          (han.os:load-string (getf project :main-file))))))
        (setf deps
              (%flow-dependency-queries-from-program
               program
               :error-prefix error-prefix))))
    deps))

(defun %dependency-last-search (needle haystack)
  (let ((needle-len (length needle))
        (haystack-len (length haystack))
        (found nil))
    (when (<= needle-len haystack-len)
      (loop for index from 0 to (- haystack-len needle-len)
            do (when (string= needle haystack
                              :start2 index
                              :end2 (+ index needle-len))
                 (setf found index))))
    found))

(defun %parse-dependency-version-tag (tag)
  (let ((split (%dependency-last-search "-r" tag)))
    (when (and split
               (> split 1)
               (char= #\v (char tag 0)))
      (let* ((version (subseq tag 1 split))
             (release-string (subseq tag (+ split 2)))
             (release (ignore-errors
                        (parse-integer release-string :junk-allowed nil))))
        (when (and release (> release 0))
          (list :version version :release release))))))

(defun %parse-artifact-dependency-query (query)
  (let ((split (%dependency-last-search "-v" query)))
    (when split
      (let* ((command (subseq query 0 split))
             (version-tag (subseq query (1+ split)))
             (info (%parse-dependency-version-tag version-tag)))
        (when (and (%string-prefix-p "taf-" command)
                   info)
          (values command
                  (format nil "~A-r~A"
                          (getf info :version)
                          (getf info :release))
                  t))))))

(defun %normalize-dependency-query (query existing error-prefix)
  ;; Both command names and versions can contain "-v". Resolve a declared
  ;; command or artifact before inferring a split for a new dependency.
  ;; A bare call and an exact call can coexist. Don't lose an explicit
  ;; "latest" when re-reading the same declarations in a different order.
  (let ((declared (or (find (cons query "latest") existing :test #'equal)
                      (assoc query existing :test #'string=)))
        (exact-p nil))
    (loop for split = (search "-v" query) then (search "-v" query :start2 (+ split 2))
          while split
          do (let ((pair (cons (subseq query 0 split) (subseq query (+ split 2)))))
               (when (and (member pair existing :test #'equal)
                          (%parse-dependency-version-tag (subseq query (1+ split))))
                 (when declared
                   (%project-error "check-dependency-ambiguous"
                                   :prefix error-prefix :query query))
                 (setf declared pair exact-p t))))
    (multiple-value-bind (command version exact)
        (if declared
            (values (car declared) (cdr declared) exact-p)
            (%parse-artifact-dependency-query query))
      (list :command (or command query)
            :version (or version "latest")
            :query query
            :exact-p exact))))

(defun %add-normalized-dependency (dependency dependencies
                                   &key (error-prefix "[check]"))
  (declare (ignore error-prefix))
  (let* ((command (getf dependency :command))
         (version (getf dependency :version))
         (old (find-if (lambda (dep)
                         (and (string= command (getf dep :command))
                              (string= version (getf dep :version))))
                       dependencies)))
    (cond
      ((null old)
       (cons dependency dependencies))
      (t
       (when (and (getf dependency :exact-p)
                  (not (getf old :exact-p)))
         (setf (getf old :exact-p) t
               (getf old :query) (getf dependency :query)))
       dependencies))))

(defun %normalized-flow-dependencies (queries existing
                                      &key (error-prefix "[check]"))
  (let ((dependencies nil))
    (dolist (query queries)
      (setf dependencies
            (%add-normalized-dependency
             (%normalize-dependency-query query existing error-prefix)
             dependencies
             :error-prefix error-prefix)))
    (nreverse dependencies)))

(defun %dependency-alist-from-plists (dependencies)
  (mapcar (lambda (dependency)
            (cons (getf dependency :command)
                  (getf dependency :version)))
          dependencies))

(defun %dependency-alist-from-toml-file (toml-path &key (error-prefix "[check]"))
  (let* ((toml (%parse-taffish-toml toml-path))
         (section (gethash "dependencies" toml))
         (deps nil))
    (when section
      (maphash
       (lambda (command version)
         (unless (%string-prefix-p "taf-" command)
           (%project-error "check-dependency-command"
                           :prefix error-prefix
                           :value (%project-repr command)))
         (let ((versions version))
           (unless (listp versions)
             (setf versions (list versions)))
           (when (null versions)
             (%project-error "check-dependency-empty"
                             :prefix error-prefix
                             :command command))
           (dolist (item versions)
             (unless (stringp item)
               (%project-error "check-dependency-type"
                               :prefix error-prefix
                               :command command
                               :value (%project-repr version)))
             (pushnew (cons command item)
                      deps
                      :test (lambda (left right)
                              (and (string= (car left) (car right))
                                   (string= (cdr left) (cdr right))))))))
       section))
    deps))

(defun %dependency-versions-by-command (command dependencies)
  (let ((versions nil))
    (dolist (dependency dependencies (nreverse versions))
      (when (string= command (getf dependency :command))
        (pushnew (getf dependency :version)
                 versions
                 :test #'string=)))))

(defun %dependency-version-declared-p (command version dependencies)
  (member version
          (%dependency-versions-by-command command dependencies)
          :test #'string=))

(defun %ensure-main-flow-dependencies-declared (taf-program dependencies main-file)
  (let* ((declared (%dependency-alist-from-plists dependencies))
         (queries (%flow-dependency-queries-from-program
                   taf-program
                   :error-prefix "[check]"))
         (required (%normalized-flow-dependencies
                    queries
                    declared
                    :error-prefix "[check]"))
         (missing nil))
    (dolist (dependency required)
      (let* ((command (getf dependency :command))
             (declared-versions (%dependency-versions-by-command
                                 command dependencies)))
        (cond
          ((null declared-versions)
           (push command missing))
          ((and (getf dependency :exact-p)
                (not (%dependency-version-declared-p
                      command
                      (getf dependency :version)
                      dependencies)))
           (%project-error
            "check-dependency-version"
            :command command
            :required (getf dependency :version)
            :actual (format nil "~{~A~^, ~}" declared-versions)
            :main (han.path:->namestring main-file))))))
    (when missing
      (%project-error
       "check-dependencies-missing"
       :dependencies (format nil "~{~A~^, ~}" (nreverse missing))
       :main (han.path:->namestring main-file)))))

(defun %main-container-image-refs (taf-program)
  (let ((refs nil))
    (dolist (block (taffish.core:taf-program-body taf-program))
      (let* ((head (car block))
             (line-number (and head
                               (taffish.core:taf-line-line-number head)))
             (raw-tag (and head (%static-subtag-head-string head))))
        (when raw-tag
          (let* ((taf-app (taffish.emitter.builtins.taf-app:match-taf-app-tag
                           raw-tag line-number))
                 (container-tag (if taf-app
                                    (getf taf-app :next-tag)
                                    raw-tag))
                 (container (taffish.emitter.builtins.container:match-container-tag
                             container-tag line-number)))
            (when container
              (push (list :line line-number
                          :tag raw-tag
                          :image (getf container :image))
                    refs))))))
    (nreverse refs)))

(defun %container-image-tag (image)
  (let* ((digest-start (position #\@ image))
         (image-without-digest (if digest-start
                                   (subseq image 0 digest-start)
                                   image))
         (tag-colon (position #\: image-without-digest :from-end t))
         (last-slash (position #\/ image-without-digest :from-end t)))
    (when (and tag-colon
               (or (null last-slash)
                   (> tag-colon last-slash))
               (< tag-colon (1- (length image-without-digest))))
      (subseq image-without-digest (1+ tag-colon)))))

(defun %expected-container-image-tag (version release)
  (format nil "~A-r~A" version release))

(defun %ensure-container-image-tag-current (image version release)
  (let ((actual-tag (%container-image-tag image))
        (expected-tag (%expected-container-image-tag version release)))
    (unless (and actual-tag
                 (string= actual-tag expected-tag))
      (%project-error "check-image-tag"
                      :image image
                      :tag (or actual-tag "<missing>")
                      :expected expected-tag))))

(defun %ensure-main-container-images-match (image refs main-file)
  (unless refs
    (%project-error "check-image-unused"
                    :image image
                    :main (han.path:->namestring main-file)))
  (dolist (ref refs)
    (unless (string= (getf ref :image) image)
      (%project-error "check-image-mismatch"
                      :line (getf ref :line)
                      :toml image
                      :main (getf ref :image)))))

(defun %print-project-check-summary (project)
  (%project-print-message "check.header" :name (getf project :name))
  (%project-print-field "check" "root" (getf project :root-dir))
  (%project-print-field "check" "kind"
                        (string-downcase (string (getf project :kind))))
  (%project-print-field "check" "version"
                        (format nil "~A-r~A"
                                (getf project :version)
                                (getf project :release)))
  (when (getf project :license)
    (%project-print-field "check" "license" (getf project :license)))
  (%project-print-field "check" "repo" (getf project :repository-url))
  (%project-print-field "check" "command" (getf project :command-name))
  (%project-print-field "check" "main" (getf project :main-path))
  (%project-print-field
   "check" "interface"
   (ecase (getf project :interface-status)
     (:missing (%project-message "check.interface.missing"))
     (:template (%project-message "check.interface.template"))
     (:ready (%project-message "check.interface.ready"
                               :profile (getf project :interface-profile)
                               :coverage (getf project :interface-entry-coverage)))))
  (when (getf project :dependencies)
    (%project-print-field
     "check" "deps"
     (format nil "~{~A~^, ~}"
             (mapcar (lambda (dep)
                       (format nil "~A=~A"
                               (getf dep :command)
                               (getf dep :version)))
                     (getf project :dependencies)))))
  (%project-print-field
   "check" "target"
   (%project-message
    (if (getf project :target-exists-p)
        "check.value.exists"
        "check.value.missing")))
  (when (or (getf project :container-image)
            (getf project :dockerfile))
    (%project-print-field "check" "image"
                          (or (getf project :container-image) ""))
    (when (getf project :dockerfile)
      (%project-print-field "check" "docker" (getf project :dockerfile)))
    (when (getf project :container-build-platforms)
      (%project-print-field "check" "build"
                            (getf project :container-build-platforms))))
  (when (getf project :smoke)
    (let ((smoke (getf project :smoke)))
      (%project-print-field
       "check" "smoke"
       (%project-message "check.smoke"
                         :backend (getf smoke :backend)
                         :timeout (getf smoke :timeout)
                         :exist (length (getf smoke :exist))
                         :test (length (getf smoke :test)))))))

(defun %read-checked-project (start-dir &optional (dependency-check-p t))
  "Read and check the executable project's metadata independently of author documentation."
  (let* ((root (%find-project-root start-dir))
         (root-string (han.path:->namestring root))
         (toml-path (han.path:join-path root "taffish.toml"))
         (toml (%parse-taffish-toml toml-path))
         (name (%ensure-string-field
                (%toml-ref toml "package" "name" :required t)
                "[package].name"))
         (kind (%ensure-kind
                (%ensure-string-field
                 (%toml-ref toml "package" "kind" :required t)
                 "[package].kind")))
         (version (%ensure-string-field
                   (%toml-ref toml "package" "version" :required t)
                   "[package].version"))
         (release (%ensure-release
                   (%toml-ref toml "package" "release" :required t)))
         (license (%toml-optional-ref toml "package" "license"))
         (main-path (%ensure-main-path
                     (%toml-ref toml "package" "main" :required t)))
         (repository-url (%ensure-string-field
                          (%toml-ref toml "repository" "url" :required t)
                          "[repository].url"))
         (command-name (%ensure-string-field
                        (%toml-ref toml "command" "name" :required t)
                        "[command].name"))
         (runtime-pipe (%ensure-boolean-field
                        (%toml-ref toml "runtime" "pipe" :required t)
                        "[runtime].pipe"))
         (runtime-command-mode (%ensure-boolean-field
                                (%toml-ref toml "runtime" "command_mode" :required t)
                                "[runtime].command_mode"))
         (image (%toml-optional-ref toml "container" "image"))
        (dockerfile (%toml-optional-ref toml "container" "dockerfile"))
        (raw-build-platforms (%toml-optional-ref toml "container" "build_platforms"))
        (legacy-platforms (%toml-optional-ref toml "container" "platforms"))
         (build-platforms (or raw-build-platforms legacy-platforms))
         (dependencies
          (%ensure-dependencies
           (%toml-optional-section-alist toml "dependencies")))
         (smoke-section (%toml-optional-section toml "smoke"))
         (main-file (%project-file-path root main-path))
         (help-file (%project-file-path root "docs/help.md"))
         (target-dir (%project-file-path root "target"))
         (main-container-image-refs nil)
         (smoke nil)
         (project nil))
    (unless (%valid-project-name-p name)
      (%project-error "check-name" :value (%project-repr name)))
    (unless (%valid-version-string-p version)
      (%project-error "check-version" :value (%project-repr version)))
    (when license
      (%ensure-string-field license "[package].license"))
    (%ensure-repository-url repository-url "[check] [repository].url")
    (unless (%string-prefix-p "taf-" command-name)
      (%project-error "check-command" :value (%project-repr command-name)))
    (when image
      (%ensure-string-field image "[container].image"))
    (when dockerfile
      (setf dockerfile
            (%ensure-project-relative-path dockerfile "[container].dockerfile"))
      (unless (%project-file-exists-p (%project-file-path root dockerfile))
        (%project-error "check-dockerfile" :path dockerfile)))
    (when (and raw-build-platforms
               legacy-platforms
               (not (equal raw-build-platforms legacy-platforms)))
      (%project-error "check-platform-conflict"))
    (when build-platforms
      (setf build-platforms
            (%ensure-container-build-platforms build-platforms)))
    (setf smoke
          (%ensure-smoke smoke-section (or image dockerfile)))
    (let ((main-program (%check-taf-main-file main-file)))
      (setf main-container-image-refs
            (%main-container-image-refs main-program))
      (when (and dependency-check-p
                 (eql kind :flow))
        (%ensure-main-flow-dependencies-declared main-program
                                                 dependencies
                                                 main-file))
      (when image
        (%ensure-container-image-tag-current image version release)
        (%ensure-main-container-images-match image
                                             main-container-image-refs
                                             main-file)))
    (unless (%project-file-exists-p help-file)
      (%project-error "check-help-missing"))
    (setf project
          (list :root-dir root-string
                :toml-file (han.path:->namestring toml-path)
                :name name
                :kind kind
                :version version
                :release release
                :license license
                :repository-url repository-url
                :command-name command-name
                :main-path main-path
                :main-file (han.path:->namestring main-file)
                :help-file (han.path:->namestring help-file)
                :target-dir (han.path:->namestring target-dir)
                :target-exists-p (%project-dir-exists-p target-dir)
                :runtime-pipe runtime-pipe
                :runtime-command-mode runtime-command-mode
                :container-image image
                :smoke smoke
                :dependencies dependencies
                :main-container-images (mapcar #'(lambda (ref)
                                                   (getf ref :image))
                                               main-container-image-refs)
                :dockerfile dockerfile
                :container-build-platforms build-platforms
                :container-platforms build-platforms))
    project))

(defun %project-interface-summary-from-octets (project bytes)
  (when bytes (%check-interface-document-size (length bytes)))
  (if (null bytes)
      (list :interface-status :missing)
      (let* ((*interface-member-order* (make-hash-table :test 'eq))
             (*interface-number-tokens* (make-hash-table :test 'eq))
             (document (%parse-interface-json (%interface-decode-utf8 bytes))))
        (multiple-value-bind (status details) (%check-interface-document document project)
          (list :interface-status status
                :interface-profile (gethash "taffish:profile" document)
                :interface-revision (gethash "taffish:revision" document)
                :interface-entry-coverage (getf details :entry-coverage)
                ;; Keep the documented project-check result shape.
                :interface-stale-translations 0
                :interface-binding-notes nil
                :interface-sha256 (han.digest:sha256-octets bytes))))))

(defun %project-interface-summary (project)
  (%project-interface-summary-from-octets
   project (%read-interface-octets
            (%project-file-path (getf project :root-dir) "docs/interface.cwl"))))

(defun %require-publish-interface-ready (project summary)
  (ecase (getf summary :interface-status)
    (:missing (%project-error "publish-interface-missing" :name (getf project :name)))
    (:template (%project-error "publish-interface-template" :name (getf project :name)))
    (:ready
     (unless (%help-profile-p (getf summary :interface-profile))
       (%interface-unsupported "/taffish:profile" "publishing requires a ready help-v1 description"))
     summary)))

(defun project-check (&optional (start-dir (han.os:current-directory))
                        (verbose t) (dependency-check-p t))
  (let* ((project (%read-checked-project start-dir dependency-check-p))
         (result (append project (%project-interface-summary project))))
    (when verbose (%print-project-check-summary result))
    result))
