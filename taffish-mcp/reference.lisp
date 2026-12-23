(in-package :taffish.mcp)

;; Capture the same revision as the compiler. Never read a checkout (or a
;; namesake file in an untrusted project) on behalf of a reference request.
(defmacro %embed-standard (filename)
  (let* ((file (or *compile-file-truename* *load-truename*))
         (root (make-pathname :directory (butlast (pathname-directory file))
                              :name nil :type nil :version nil :defaults file)))
    (han.host:with-open-utf8-file
        (stream (han.path:join-path root "docs" "standards" "en" filename))
      (han.host:with-character-output-to-string (out)
        (loop for ch = (read-char stream nil) while ch do (write-char ch out))))))

(defun %reference-sections (text)
  ;; Pairs of visible heading and character offset. Ignore headings in examples.
  (loop with fenced = nil
        for start = 0 then (1+ end)
        for end = (or (position #\Newline text :start start) (length text))
        for line = (subseq text start end)
        when (eql 0 (search "```" line)) do (setf fenced (not fenced))
        when (and (not fenced) (eql 0 (search "## " line)))
          collect (cons (subseq line 3) start)
        until (= end (length text))))

(defun %reference-section (text title)
  (let* ((sections (%reference-sections text))
         (matches (loop for (heading . offset) in sections
                        when (search title heading :test #'char-equal) collect offset))
         (exact (assoc title sections :test #'string-equal))
         (start (or (cdr exact) (and (null (rest matches)) (first matches)))))
    (unless start
      (error "Select a unique section from ~{~A~^, ~}." (mapcar #'car sections)))
    (subseq text start (find-if (lambda (n) (> n start)) (mapcar #'cdr sections)))))

(defun %flow-reference (arguments project)
  (format nil "# Writing a Flow~%~%~A~%## Flow project~%~%
Create a new Flow with `taf new <name> --flow` or, when available,
taffish_create_project with kind=flow. Keep exact dependency versions.
Check the source, then check the project. If the only issue is unsynchronized
dependencies, request permission for a command build to update the manifest
and wrapper, then check again. Compilation does not run the Flow. Prepare
docs/help.md and a ready docs/interface.cwl before sharing. Check the installed
parent and each child separately with taffish_get_app_interface. Keep both
interfaceSha256 and provenanceSha256 per release. Slot help cannot prove
that arguments or streams reach the child.~%~%~A~%~A~%~A"
          (%reference-section arguments "Quick start")
          (%reference-section arguments "Parent And Child Flows")
          (%reference-section project "[dependencies]")
          (%reference-section project "Build Artifacts")))

(defparameter *mcp-references*
  (let ((arguments (%embed-standard "argument-passing.md"))
        (project (%embed-standard "taffish-project-spec.md")))
    (list
     (list "language" "taffish://docs/taf-language" (%embed-standard "taf-language-spec.md"))
     (list "arguments" "taffish://docs/argument-passing" arguments)
     (list "project-spec" "taffish://docs/project" project)
     (list "flow" "taffish://docs/flow" (%flow-reference arguments project))
     (list "shell" "taffish://docs/shell" (%embed-standard "generated-shell-contract.md"))
     (list "containers" "taffish://docs/containers" (%embed-standard "runtime-container-spec.md")))))

(defun %reference-index ()
  (han.host:with-character-output-to-string (out)
    (format out "# ~A offline reference~%~%Use taffish_get_help with topic and optional section. For more, pass nextOffset as offset with the same topic and section.~%" *taffish-mcp-version*)
    (loop for (topic uri text) in *mcp-references* do
      (format out "~%## ~A~%~A~%~{~A~^, ~}~%"
              topic uri (mapcar #'car (%reference-sections text))))))

(defparameter *reference-records*
  (cons (list "reference" "taffish://docs/reference" (%reference-index))
        *mcp-references*))

(defun %reference-topic-p (topic)
  (and (stringp topic)
       (or (string-equal topic "reference")
           (assoc topic *mcp-references* :test #'string-equal))))

(defun %call-reference-help (arguments)
  (let* ((topic (%json-get arguments "topic"))
         (record (assoc topic *reference-records* :test #'string-equal))
         (section (%json-get arguments "section" ""))
         (offset (%json-get arguments "offset" 0))
         (limit (%json-get arguments "limit" 4096)))
    (unless (and record (stringp section) (typep offset '(integer 0 *))
                 (typep limit '(integer 1 8192)))
      (error "Expected a reference topic, optional section, offset >= 0 and limit 1..8192."))
    (let* ((text (if (zerop (length section))
                     (third record)
                     (%reference-section (third record) section)))
           (total (length text))
           (end (min total (+ offset limit))))
      (unless (< offset total)
        (error "Reference offset must be smaller than ~D characters." total))
      (let ((page (subseq text offset end)))
        (%tool-success
         (if (< end total)
             (format nil "~A~%~%[More available. Continue with offset ~D.]" page end)
             page)
         (%json-object
          (cons "topic" (first record)) (cons "uri" (second record))
          (cons "version" *taffish-mcp-version*) (cons "source" "embedded")
          (cons "section" section) (cons "offset" offset) (cons "total" total)
          (cons "nextOffset" (if (< end total) end :null))
          (cons "text" page)))))))
