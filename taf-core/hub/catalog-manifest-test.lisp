(in-package :han.test)

;;;; Independent Index and directory examples. The repository name differs
;;;; from the App, the version includes "-r" and "+", and the two commits differ.

(defun %manifest-index ()
  (taf.core::%catalog-parse
   "{\"interface_source\": {
      \"repository\":\"https://github.com/taffish/interface-catalog\",
      \"schema_version\":2, \"profile\":\"help-v1\",
      \"commit\":\"5eedab41bf3009706cc4a8d1b089c0dab97c5a70\",
      \"manifest\":{\"path\":\"catalog.json\", \"bytes\":9275,
                    \"sha256\":\"18511dae69c109b31437417f00b42d2add07f2539dd8ddbe8abc29334d640976\"}}}"))

(defun %manifest-release ()
  (taf.core::%catalog-parse
   "{\"name\":\"demo\", \"version\":\"1+3-r2\", \"release\":10, \"version_id\":\"1+3-r2-r10\",
     \"repository_url\":\"https://github.com/taffish/demo-repo\",
     \"command\":{\"name\":\"taf-demo\"},
     \"source\":{\"repository\":\"taffish/demo-repo\",\"commit\":\"df1cddbd3a79b2ca80512f98673f5c69ec2f5b75\"},
     \"interface\":{\"source\":\"catalog\",\"revision\":2,
       \"path\":\"entries/bio/tools/family/demo/1+3-r2-r10/rev-2/interface.zip\",
       \"bytes\":720796,\"sha256\":\"0d236fca95a2c13bd0a7b1c5a1a176dfe055490c2bf26b5ae73cc156d1c01434\",
       \"members\":{
         \"interface.cwl\":{\"bytes\":4910237,\"sha256\":\"2d8442946819f0d3be30c9b1cbddd2e27c4ccaee98c32a699ffdc64c198d06ed\"},
         \"review.json\":{\"bytes\":3081,\"sha256\":\"f76b2afae10b5dd7a3c675ba42474a7fb9b10995ecf38abaad3db1ff5b50e263\"}}}}"))

(defun %manifest-row ()
  (taf.core::%catalog-parse
   "{\"repository\":\"https://github.com/taffish/demo-repo\", \"app\":\"demo\",
     \"version_id\":\"1+3-r2-r10\", \"command\":\"taf-demo\",
     \"source\":{\"commit\":\"df1cddbd3a79b2ca80512f98673f5c69ec2f5b75\"}, \"description_revision\":2,
     \"archive\":{\"path\":\"entries/bio/tools/family/demo/1+3-r2-r10/rev-2/interface.zip\",
                \"bytes\":720796,\"sha256\":\"0d236fca95a2c13bd0a7b1c5a1a176dfe055490c2bf26b5ae73cc156d1c01434\"},
     \"interface\":{\"path\":\"entries/bio/tools/family/demo/1+3-r2-r10/rev-2/interface.cwl\",
                  \"bytes\":4910237,\"sha256\":\"2d8442946819f0d3be30c9b1cbddd2e27c4ccaee98c32a699ffdc64c198d06ed\"},
     \"review\":{\"path\":\"entries/bio/tools/family/demo/1+3-r2-r10/rev-2/review.json\",
               \"bytes\":3081,\"sha256\":\"f76b2afae10b5dd7a3c675ba42474a7fb9b10995ecf38abaad3db1ff5b50e263\"}}"))

(defun %manifest-doc (&rest rows)
  (han.json:json-object (cons "schema_version" 2) (cons "profile" "help-v1")
                        (cons "entries" (coerce rows 'vector))))

(deftest test-taf-catalog-v2-source ()
  (let* ((index (%manifest-index)) (source (gethash "interface_source" index)))
    (check-true (eq source (taf.core::%catalog-source index)))
    (setf (gethash "ref" source) "refs/heads/main" (gethash "version" source) :null
          (gethash "committed_at" source) "2026-12-21T11:32:59Z")
    (check-true (eq source (taf.core::%catalog-source index)))
    (setf (gethash "ref" source) "refs/tags/v2" (gethash "version" source) "v2")
    (check-true (eq source (taf.core::%catalog-source index)))
    (setf (gethash "version" source) "v3")
    (check-error (taf.core::%catalog-error) (taf.core::%catalog-source index)))
  (dolist (change '(("repository" "https://example.org/taffish/interface-catalog")
                    ("schema_version" 2.0) ("profile" "help-v2") ("commit" "main")
                    ("manifest" :null) ("unexpected" t)))
    (let ((index (%manifest-index)))
      (setf (gethash (first change) (gethash "interface_source" index)) (second change))
      (check-error (taf.core::%catalog-error) (taf.core::%catalog-source index))))
  (dolist (change '(("path" "catalog.json?x") ("bytes" 16777217) ("sha256" "bad")))
    (let ((index (%manifest-index)))
      (setf (gethash (first change) (gethash "manifest" (gethash "interface_source" index))) (second change))
      (check-error (taf.core::%catalog-error) (taf.core::%catalog-source index))))
  (let ((index (%manifest-index)))
    (setf (gethash "interface_catalog" index) "old")
    (check-error (taf.core::%catalog-error) (taf.core::%catalog-source index))
    (check-error (taf.core::%catalog-error) (taf.core::%catalog-choice index (%manifest-release)))
    (remhash "interface_source" index)
    (check-false (taf.core::%catalog-source index))
    (check-equal :legacy (taf.core::%catalog-choice index (han.json:json-object)))))

(deftest test-taf-catalog-v2-choice-states ()
  (let ((index (han.json:json-object)) (row (%manifest-release)))
    (check-error (taf.core::%catalog-error) (taf.core::%catalog-choice index row))
    (remhash "interface" row)
    (check-equal :legacy (taf.core::%catalog-choice index row))
    (setf (gethash "interface" row) :null)
    (check-equal :missing (taf.core::%catalog-choice index row))
    (dolist (pair '(("unknown" :unknown) ("conflict" :conflict)))
      (setf (gethash "interface" row) (han.json:json-object (cons "status" (first pair))))
      (check-equal (second pair) (taf.core::%catalog-choice index row)))
    (dolist (bad (list nil #() "catalog" (han.json:json-object (cons "status" "other"))
                       (han.json:json-object (cons "status" "unknown") (cons "source" "catalog"))))
      (setf (gethash "interface" row) bad)
      (check-error (taf.core::%catalog-error) (taf.core::%catalog-choice index row)))
    (let ((binding (han.json:json-object (cons "source" "bundled") (cons "revision" 3)
                                         (cons "path" "docs/interface.cwl") (cons "bytes" 33554432)
                                         (cons "sha256" (make-string 64 :initial-element #\a)))))
      (setf (gethash "interface" row) binding)
      (multiple-value-bind (kind choice) (taf.core::%catalog-choice index row)
        (check-equal :bundled kind)
        (check-true (eq choice binding)))
      (setf (gethash "path" binding) "interface.cwl")
      (check-error (taf.core::%catalog-error) (taf.core::%catalog-choice index row)))))

(deftest test-taf-catalog-v2-index-and-directory-match ()
  (let* ((row (%manifest-row)) (table (taf.core::%catalog-entries (%manifest-doc row))))
    (check-equal 0 (hash-table-count (taf.core::%catalog-entries (%manifest-doc))))
    (check-equal 1 (hash-table-count table))
    (multiple-value-bind (kind entry) (taf.core::%catalog-choice (%manifest-index) (%manifest-release))
      (check-equal :catalog kind)
      (check-true (eq row (gethash (taf.core::%catalog-identity entry) table)))
      (check-true (taf.core::%catalog-same-entry-p entry row))
      (dolist (file '("archive" "interface" "review"))
        (dolist (field '("path" "bytes" "sha256"))
          (let* ((other (%manifest-row)) (ref (gethash file other)))
            (setf (gethash field ref)
                  (cond ((equal field "path") (string-upcase (gethash field ref)))
                        ((equal field "bytes") (1+ (gethash field ref)))
                        (t (make-string 64 :initial-element #\a))))
            (check-false (taf.core::%catalog-same-entry-p entry other)))))
      (let ((other (%manifest-row)))
        (setf (gethash "command" other) "taf-DEMO")
        (check-false (taf.core::%catalog-same-entry-p entry other))
        (check-error (taf.core::%catalog-error) (taf.core::%catalog-entries (%manifest-doc row other)))))))

(deftest test-taf-catalog-v2-bad-directory-and-files ()
  (dolist (change '(("schema_version" 1) ("profile" "help-v1-draft5") ("entries" :null)))
    (let ((doc (%manifest-doc)))
      (setf (gethash (first change) doc) (second change))
      (check-error (taf.core::%catalog-error) (taf.core::%catalog-entries doc))))
  (dolist (change '(("repository" "https://github.com/other/demo") ("description_revision" 1)
                    ("version_id" "1+3-r2-r01") ("source" nil) ("archive" :null)))
    (let ((row (%manifest-row)))
      (setf (gethash (first change) row) (second change))
      (check-error (taf.core::%catalog-error) (taf.core::%catalog-entries (%manifest-doc row)))))
  (dolist (change '(("archive" "bytes" 8388609) ("review" "bytes" 33554433)
                    ("interface" "bytes" 0) ("review" "sha256" :null)
                    ("review" "path" "entries/bio/tools/demo/1+3-r2-r10/rev-2/review.json")))
    (let ((row (%manifest-row)))
      (setf (gethash (second change) (gethash (first change) row)) (third change))
      (check-error (taf.core::%catalog-error) (taf.core::%catalog-entries (%manifest-doc row))))))

(deftest test-taf-catalog-v2-binding-path-and-member-bounds ()
  (dolist (path '("entries/bio/tools/demo/1+3-r2-r10/rev-02/interface.zip"
                  "entries/bio/tools/demo/1+3-r2-r1/rev-2/interface.zip"
                  "entries/bio/tools/other/1+3-r2-r10/rev-2/interface.zip"
                  "entries/bio/../demo/1+3-r2-r10/rev-2/interface.zip"
                  "entries/bio/%2E%2E/demo/1+3-r2-r10/rev-2/interface.zip"
                  "entries/bio/demo/1+3-r2-r10/rev-2/interface.zip" nil))
    (let ((record (%manifest-release)))
      (setf (gethash "path" (gethash "interface" record)) path)
      (check-error (taf.core::%catalog-error) (taf.core::%catalog-choice (%manifest-index) record))))
  (dolist (change '(("source" "mirror") ("revision" 0) ("revision" 2.0)
                    ("bytes" 8388609) ("members" :null) ("sha256" nil)))
    (let ((record (%manifest-release)))
      (setf (gethash (first change) (gethash "interface" record)) (second change))
      (check-error (taf.core::%catalog-error) (taf.core::%catalog-choice (%manifest-index) record))))
  (let* ((record (%manifest-release))
         (members (gethash "members" (gethash "interface" record))))
    (setf (gethash "bytes" (gethash "review.json" members)) 33554433)
    (check-error (taf.core::%catalog-error) (taf.core::%catalog-choice (%manifest-index) record))
    (remhash "review.json" members)
    (check-error (taf.core::%catalog-error) (taf.core::%catalog-choice (%manifest-index) record))))

(deftest test-taf-catalog-manifest-change-before-publication ()
  (with-taf-hub-temp-dir (home)
    (let* ((index (%manifest-index))
           (state (taf.core::make-%catalog-state :index index :site :github :scope :user))
           (source (taf.core::%catalog-source index))
           (entry (%manifest-row))
           (refused (taf.core::%catalog-manifest-file home source ".rejected"))
           (file (taf.core::%catalog-manifest-file home source)))
      (check-equal "declared" (taf.core::%catalog-selection-evidence home state entry))
      (ensure-directories-exist refused)
      (%taf-hub-write-string refused "{}")
      (check-error (taf.core::%catalog-error)
        (taf.core::%catalog-selection-evidence home state entry :publishing-p t))
      ;; Even a newly available manifest must be checked outside the lock.
      (%taf-hub-write-string file "{}")
      (check-error (taf.core::%catalog-error)
        (taf.core::%catalog-selection-evidence home state entry :publishing-p t))
      (check-false (taf.core::%cs-entries state)))))
