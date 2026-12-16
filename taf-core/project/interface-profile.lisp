(in-package :taf.core)

;;;; Document identity, entry coverage and the shared static check.

(defparameter +cwl-document-fields+
  '("cwlVersion" "$namespaces" "taffish:profile" "taffish:app" "taffish:revision"
    "taffish:status" "taffish:entryCoverage" "taffish:entryBasis" "taffish:baseLanguage"))

(defparameter +cwl-process-keys+
  '("class" "id" "baseCommand" "inputs" "outputs" "requirements" "stdin" "stdout" "stderr"
    "taffish:coverage" "taffish:verification" "taffish:streams" "taffish:form"))

(defun %cwl-parameters (value location)
  (let ((table (make-hash-table :test #'equal)))
    (loop for param across (%cwl-array value location) for i from 0
          for path = (%cwl-at location i) do
      (unless (hash-table-p param) (%interface-invalid path "expected a CWL parameter object"))
      (let ((name (%cwl-required param "id" path)))
        (unless (%cwl-id-p name) (%interface-invalid (%cwl-at path "id") "invalid parameter id"))
        (when (gethash name table) (%interface-invalid path "duplicate parameter ~A" name))
        (setf (gethash name table) param)))
    table))

(defun %cwl-check-app (app status project)
  (let ((p "/taffish:app"))
    (%cwl-object app '("appName" "version" "command" "repository") p)
    (dolist (key '("appName" "command" "version" "repository"))
      (when (or (eq status :ready) (equal key "appName") (equal key "command") (%cwl-present-p app key))
        (%cwl-string (%cwl-required app key p) (%cwl-at p key))))
    (let ((expected (list (cons "appName" (getf project :name))
                          (cons "command" (getf project :command-name))
                          (cons "repository" (getf project :repository-url))
                          (cons "version" (format nil "~A-r~D" (getf project :version) (getf project :release))))))
      (dolist (pair expected)
        (when (and (%cwl-present-p app (car pair))
                   (not (equal (gethash (car pair) app) (cdr pair))))
          (%interface-invalid (%cwl-at p (car pair)) "does not match project ~A (~A)" (car pair) (cdr pair)))))
    (gethash "command" app)))

(defun %cwl-check-namespaces (table)
  (unless (and (hash-table-p table) (equal (gethash "taffish" table) "https://taffish.com/ns/cwl#"))
    (%interface-invalid "/$namespaces" "expected the TAFFISH CWL namespace"))
  (%cwl-object table '("taffish") "/$namespaces"))

(declaim (ftype function %help-document))

(defun %check-interface-document (document project)
  (unless (hash-table-p document) (%interface-invalid "/" "expected a CWL document object"))
  (multiple-value-bind (profile present-p) (gethash "taffish:profile" document)
    (unless present-p
      (%interface-invalid "/taffish:profile" "~A" (%project-message "check.interface.profile-missing")))
    (unless (stringp profile)
      (%interface-invalid "/taffish:profile" "~A" (%project-message "check.interface.profile-type")))
    (unless (%help-profile-p profile)
      (%interface-unsupported "/taffish:profile" "~A" (%project-message "check.interface.profile-unsupported"))))
  (%cwl-check-namespaces (%cwl-required document "$namespaces" ""))
  (let* ((state (%cwl-choice (%cwl-required document "taffish:status" "") '("template" "ready") "/taffish:status"))
         (status (if (equal state "ready") :ready :template))
         (command (%cwl-check-app (%cwl-required document "taffish:app" "") status project))
         (coverage (%cwl-choice (%cwl-required document "taffish:entryCoverage" "")
                                '("unknown" "partial" "complete") "/taffish:entryCoverage"))
         (packed (%cwl-present-p document "$graph"))
         (processes (if packed (%cwl-array (gethash "$graph" document) "/$graph" :nonempty t) (vector document)))
         (entry-ids nil))
    (unless (equal (%cwl-required document "cwlVersion" "") "v1.2")
      (%interface-unsupported "/cwlVersion" "expected CWL v1.2"))
    (unless (equal (%cwl-required document "taffish:baseLanguage" "") "en")
      (%interface-invalid "/taffish:baseLanguage" "expected en"))
    (when (or (eq status :ready) (%cwl-present-p document "taffish:revision"))
      (unless (typep (%cwl-required document "taffish:revision" "") '(integer 1 *))
        (%interface-invalid "/taffish:revision" "expected a positive integer")))
    (%cwl-string (%cwl-required document "taffish:entryBasis" "") "/taffish:entryBasis" :prose t)
    (loop for process across processes for i from 0 for path = (if packed (%cwl-at "/$graph" i) "") do
      (unless (hash-table-p process) (%interface-invalid path "expected process object"))
      (let ((id (%cwl-required process "id" path)))
        (unless (and (stringp id) (plusp (length id)) (char= (char id 0) #\#)
                     (%cwl-id-p (subseq id 1)) (not (member id entry-ids :test #'equal)))
          (%interface-invalid (%cwl-at path "id") "expected unique local #fragment"))
        (push id entry-ids)))
    (%help-document document processes entry-ids command status packed)
    (values status (list :entry-coverage coverage))))
