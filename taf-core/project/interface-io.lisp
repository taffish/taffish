(in-package :taf.core)

;;;; Standard CWL parameter declarations in the help profile.

(defun %cwl-tag-p (shape tag) (and (consp shape) (eq (first shape) tag)))

(defun %interface-type-shape (raw &optional (depth 0))
  ;; Keep schemas and symbols separate from Lisp type specifiers.
  ;; More than nullable/array/element can never be a supported shorthand.
  (when (> depth 2) (return-from %interface-type-shape :unsupported))
  (cond ((stringp raw)
         (let ((end (length raw)))
           (cond ((and (> end 1) (char= (char raw (1- end)) #\?))
                  (list :nullable (%interface-type-shape (subseq raw 0 (1- end)) (1+ depth))))
                 ((and (> end 2) (string= raw "[]" :start1 (- end 2)))
                  (list :array (%interface-type-shape (subseq raw 0 (- end 2)) (1+ depth))))
                 (t raw))))
        ((han.json:json-array-p raw)
         (if (and (= (length raw) 2) (= (count "null" raw :test #'equal) 1))
             (list :nullable (%interface-type-shape (find-if-not (lambda (x) (equal x "null")) raw)
                                                     (1+ depth)))
             :union))
        ((hash-table-p raw)
         (let ((kind (gethash "type" raw)))
           (cond ((equal kind "array") (list :array (%interface-type-shape (gethash "items" raw)
                                                                          (1+ depth))))
                 ((equal kind "record") (list :record raw))
                 ((equal kind "enum") (list :enum (gethash "symbols" raw)))
                 (t :unsupported))))
        (t :invalid)))

(defun %cwl-nonnull (shape) (if (%cwl-tag-p shape :nullable) (second shape) shape))

(defun %cwl-item (shape)
  (let ((base (%cwl-nonnull shape)))
    (if (%cwl-tag-p base :array) (second base) base)))

(defun %cwl-resource-list-p (items)
  (and (han.json:json-array-p items)
       (every (lambda (item)
                (and (hash-table-p item)
                     (%cwl-resource-value-p item (gethash "class" item))))
              items)))

(defun %cwl-resource-value-p (object kind)
  ;; Literal resources in suggestions and examples remain descriptions. Use
  ;; only their JSON fields, including nested directory and companion members.
  (and (hash-table-p object)
       (member kind '("File" "Directory") :test #'equal)
       (equal kind (gethash "class" object))
       (or (%cwl-nonblank-p (gethash "location" object))
           (%cwl-nonblank-p (gethash "path" object)))
       (loop for key in (%interface-members object)
             for value = (gethash key object)
             always
               (cond ((equal key "class") t)
                     ((member key '("path" "location") :test #'equal)
                      (or (eq value :null) (%cwl-nonblank-p value)))
                     ((equal key "basename")
                      (or (eq value :null) (and (%cwl-nonblank-p value) (not (find #\/ value)))))
                     ((and (equal kind "File")
                           (member key '("dirname" "nameroot" "nameext" "contents") :test #'equal))
                      (or (eq value :null) (stringp value)))
                     ((and (equal kind "File") (equal key "size"))
                      (or (eq value :null) (typep value '(unsigned-byte 63))))
                     ((and (equal kind "File") (equal key "checksum"))
                      (or (eq value :null)
                          (and (stringp value) (= (length value) 45)
                               (string= value "sha1$" :end1 5)
                               (every (lambda (ch) (find ch "0123456789abcdefABCDEF"))
                                      (subseq value 5)))))
                     ((and (equal kind "File") (equal key "format"))
                      (or (eq value :null) (%cwl-iri-p value)))
                     ((or (and (equal kind "File") (equal key "secondaryFiles"))
                          (and (equal kind "Directory") (equal key "listing")))
                      (or (eq value :null) (%cwl-resource-list-p value)))
                     (t (%cwl-metadata-key-p key))))))

(defun %cwl-shape-accepts-p (shape value default-p)
  (cond ((%cwl-tag-p shape :nullable)
         (or (eq value :null) (%cwl-shape-accepts-p (second shape) value default-p)))
        ((%cwl-tag-p shape :array)
         (and (han.json:json-array-p value)
              (every (lambda (item) (%cwl-shape-accepts-p (second shape) item default-p)) value)))
        ((%cwl-tag-p shape :enum) (find value (second shape) :test #'equal))
        ((%cwl-tag-p shape :record)
         (let ((fields (gethash "fields" (second shape))))
           (and (not default-p) (hash-table-p value)
                (every (lambda (key) (find key fields :key (lambda (f) (gethash "name" f)) :test #'equal))
                       (%interface-members value))
                (every (lambda (f)
                         (let ((ft (%interface-type-shape (gethash "type" f))))
                           (multiple-value-bind (v present) (gethash (gethash "name" f) value)
                             (if present (%cwl-shape-accepts-p ft v nil) (%cwl-tag-p ft :nullable)))))
                       fields))))
        ((member shape '("File" "Directory") :test #'equal)
         (and (not default-p) (%cwl-resource-value-p value shape)))
        ((equal shape "string") (stringp value))
        ((equal shape "boolean") (typep value 'boolean))
        ((equal shape "int") (typep value '(signed-byte 32)))
        ((equal shape "long") (typep value '(signed-byte 64)))
        ((member shape '("float" "double") :test #'equal)
         (and (realp value)
              (<= (abs value) (if (equal shape "float") most-positive-single-float most-positive-double-float))))))

(defun %interface-type-accepts-p (raw-type value)
  (when (or (hash-table-p value) (han.json:json-array-p value))
    (%cwl-forbid-directives value "value"))
  (%cwl-shape-accepts-p (%interface-type-shape raw-type) value nil))

(defvar *interface-v1-p* nil)
(declaim (ftype function %help-input))

(defun %cwl-type (raw location &key output leaf element)
  (let* ((shape (%interface-type-shape raw))
         (base (%cwl-nonnull shape))
         (core (if (and (han.json:json-array-p raw) (%cwl-tag-p shape :nullable))
                   (find-if-not (lambda (v) (equal v "null")) raw)
                   raw)))
    (when (eq shape :invalid) (%interface-invalid location "invalid type"))
    (when (and element (%cwl-tag-p shape :nullable))
      (%interface-unsupported location "nullable array elements are unsupported"))
    (cond ((%cwl-tag-p base :array)
           (when (or (and leaf (not *interface-v1-p*)) element) (%interface-unsupported location "nested arrays are unsupported"))
           (when (hash-table-p core) (%cwl-object core '("type" "items") location :standard t))
           (let ((items (if (hash-table-p core) (%cwl-required core "items" location)
                            ;; A nullable shorthand can wrap an array shorthand.
                            (let* ((end (if (char= (char core (1- (length core))) #\?)
                                            (1- (length core)) (length core))))
                              (subseq core 0 (- end 2))))))
             (%cwl-type items (%cwl-at location "items") :output output :element t :leaf leaf)))
          ((%cwl-tag-p base :enum)
           (when output (%interface-unsupported location "only File or Directory outputs are supported"))
           (%cwl-object core (if *interface-v1-p* '("type" "symbols") '("type" "name" "symbols")) location :standard t)
           (let ((syms (%cwl-array (%cwl-required core "symbols" location) location :nonempty t)))
             (unless (and (every #'%cwl-id-p syms)
                          (= (length syms) (length (remove-duplicates syms :test #'equal))))
               (%interface-invalid location "enum requires distinct local symbols"))))
          ((%cwl-tag-p base :record)
           (when (or output leaf) (%interface-unsupported location "record outside top-level input"))
           (%cwl-object core (if *interface-v1-p* '("type" "fields") '("type" "name" "fields")) location :standard t)
           (let ((seen (make-hash-table :test #'equal)))
             (loop for field across (%cwl-array (%cwl-required core "fields" location) location :nonempty *interface-v1-p*)
                   for i from 0 for path = (%cwl-at (%cwl-at location "fields") i) do
                     (unless (hash-table-p field) (%interface-invalid path "expected record field"))
                     (let ((name (%cwl-required field "name" path)))
                       (unless (and (%cwl-id-p name) (not (gethash name seen)))
                         (%interface-invalid path "invalid or repeated record field name"))
                       (setf (gethash name seen) t)
                       (%cwl-input field path :leaf t)))))
          ((not (member base (if output '("File" "Directory")
                                 '("int" "long" "float" "double" "string" "boolean" "File" "Directory"))
                        :test #'equal))
           (%interface-unsupported location "type outside this CWL profile")))
    (when (and (hash-table-p core) (%cwl-present-p core "name")
               (not (%cwl-id-p (gethash "name" core))))
      (%interface-invalid location "expected a local schema name"))
    shape))

(defun %cwl-expression-p (s) (and (stringp s) (or (search "$(" s) (search "${" s))))

(defun %cwl-iri-p (s)
  (and (%cwl-nonblank-p s) (not (%cwl-expression-p s))
       (not (some (lambda (c) (or (<= (char-code c) 32) (find c "<>\"{}|^`\\"))) s))
       (let ((colon (position #\: s)))
         (and colon (plusp colon) (< (1+ colon) (length s)) (%ascii-alpha-char-p (char s 0))
              (every (lambda (c) (or (%ascii-alpha-char-p c) (%cwl-ascii-digit-p c) (find c "+.-")))
                     (subseq s 1 colon))))))

(defun %cwl-format-fields (object shape location &key output)
  (when (%cwl-present-p object "format")
    (let* ((fmt (gethash "format" object)) (path (%cwl-at location "format")))
      (unless (equal (%cwl-item shape) "File") (%interface-invalid path "format requires File type"))
      (cond ((%cwl-expression-p fmt) (%interface-unsupported path "dynamic format"))
            ((and (han.json:json-array-p fmt) (not output))
             (unless (and (plusp (length fmt)) (every #'%cwl-iri-p fmt))
               (%interface-invalid path "expected static format IRIs")))
            ((not (%cwl-iri-p fmt)) (%interface-invalid path "expected static format IRI")))))
  (when (%cwl-present-p object "secondaryFiles")
    (let ((path (%cwl-at location "secondaryFiles")))
      (unless (equal (%cwl-item shape) "File") (%interface-invalid path "secondaryFiles requires File type"))
      (loop for file across (%cwl-array (gethash "secondaryFiles" object) path)
            for i from 0 for p = (%cwl-at path i) do
              (%cwl-object file '("required" "pattern") p :standard t)
              (unless (typep (%cwl-required file "required" p) 'boolean)
                (%interface-unsupported p "only explicit boolean required is supported"))
              (let* ((pattern (%cwl-string (%cwl-required file "pattern" p) p))
                     (suffix (string-left-trim "^" pattern)))
                (unless (and (plusp (length suffix)) (not (%cwl-expression-p pattern))
                             (not (some (lambda (ch) (or (< (char-code ch) 32)
                                                         (find ch "/\\*?[]^"))) suffix)))
                  (%interface-unsupported p "unsupported secondary file pattern")))))))

(defvar *interface-draft* 5)
(defvar *cwl-encoded-inputs* 0)

(defun %cwl-binding (binding shape path leaf)
  (%cwl-object binding '("position" "prefix" "separate" "itemSeparator" "valueFrom") path :standard t)
  (when (%cwl-present-p binding "prefix")
    (unless (stringp (gethash "prefix" binding)) (%interface-invalid path "prefix must be a string")))
  (when (%cwl-present-p binding "position")
    (let ((v (gethash "position" binding)))
      (if (%cwl-expression-p v) (%interface-unsupported path "dynamic position")
          (unless (typep v '(signed-byte 32))
            (%interface-invalid (%cwl-at path "position") "position must be a signed 32-bit integer")))))
  (when (%cwl-present-p binding "separate")
    (unless (typep (gethash "separate" binding) 'boolean)
      (%interface-invalid path "separate must be boolean")))
  (when (%cwl-present-p binding "itemSeparator")
    (unless (and (%cwl-tag-p (%cwl-nonnull shape) :array) (stringp (gethash "itemSeparator" binding)))
      (%interface-invalid path "itemSeparator requires array type and a string separator")))
  (when (%cwl-present-p binding "valueFrom")
    (let* ((call (gethash "valueFrom" binding)) (base (%cwl-nonnull shape))
           (expected (assoc call
                         '(("$(tf_csv_v1(self))" (:array "string"))
                           ("$(tf_csv_word_v1(self))" (:array "string"))
                           ("$(tf_word_v1(self))" "string")
                           ("$(tf_words_v1(self))" (:array "string"))
                           ("$(tf_word_v1(self.path))" "File" "Directory")
                           ("$(tf_paths_v1(self))" (:array "File") (:array "Directory")))
                         :test #'equal)))
      (unless (and (or *interface-v1-p* (>= *interface-draft* 4)) (not leaf) expected)
        (%interface-unsupported (%cwl-at path "valueFrom") "unsupported CWL expression"))
      (unless (and (member base (cdr expected) :test #'equal)
                   (not (%cwl-present-p binding "itemSeparator"))
                   (gethash "separate" binding t))
        (%interface-invalid path "encoding has incompatible type or binding options"))
      (incf *cwl-encoded-inputs*))))

(defun %cwl-input-metadata (param shape path)
  (when (%cwl-present-p param "taffish:nativeDefault")
    (let* ((p (%cwl-at path "taffish:nativeDefault")) (d (gethash "taffish:nativeDefault" param)))
      (%cwl-object d '("doc" "source" "taffish:textRevision" "taffish:i18n") p)
      (%cwl-required d "doc" p)
      (%interface-check-localization d p)
      (when (%cwl-present-p d "source") (%cwl-string (gethash "source" d) p))))
  (let ((role (gethash "taffish:role" param)) (input-role (gethash "taffish:inputRole" param)))
    (when (%cwl-present-p param "taffish:role") (%cwl-choice role '("output-path") path))
    (when (%cwl-present-p param "taffish:inputRole")
      (%cwl-choice input-role '("value" "input-path" "input-path-or-stdin" "output-path" "directory-path") path)
      (unless (or (equal input-role "value") (member (%cwl-item shape) '("File" "Directory" "string") :test #'equal))
        (%interface-invalid path "path role incompatible with type")))
    (when (or role (equal input-role "output-path"))
      (unless (and (equal (%cwl-nonnull shape) "string") (or (not role) (not input-role) (equal role input-role)))
        (%interface-invalid path "inconsistent output-path role"))))
  (when (%cwl-present-p param "taffish:cli")
    (let ((cli (gethash "taffish:cli" param)) (p (%cwl-at path "taffish:cli")))
      (%cwl-object cli '("long" "short" "origin") p)
      (%cwl-choice (%cwl-required cli "origin" p) '("local" "shared" "automatic") p)
      (unless (or (%cwl-present-p cli "long") (%cwl-present-p cli "short"))
        (%interface-invalid p "missing CLI option spelling"))
      (dolist (key '("long" "short"))
        (when (%cwl-present-p cli key) (%cwl-string (gethash key cli) (%cwl-at p key)))))))

(defun %cwl-input (param location &key leaf)
  (when *interface-v1-p* (return-from %cwl-input (%help-input param location leaf)))
  (%cwl-object param (append (if leaf '("name") '("id" "default"))
                             '("type" "format" "secondaryFiles" "inputBinding" "taffish:nativeDefault" "taffish:role")
                             (when (>= *interface-draft* 3) '("taffish:cli" "taffish:inputRole"))
                             +cwl-text-fields+) location :standard t)
  (%interface-check-localization param location)
  (let ((shape (%cwl-type (%cwl-required param "type" location) (%cwl-at location "type") :leaf leaf)))
    (when (%cwl-present-p param "default")
      (unless (%cwl-shape-accepts-p shape (gethash "default" param) t)
        (%interface-invalid (%cwl-at location "default") "default incompatible with the declared type or profile")))
    (when (%cwl-present-p param "inputBinding")
      (when (%cwl-tag-p (%cwl-item shape) :record)
        (%interface-unsupported location "record inputs use leaf bindings"))
      (%cwl-binding (gethash "inputBinding" param) shape (%cwl-at location "inputBinding") leaf))
    (%cwl-format-fields param shape location)
    (%cwl-input-metadata param shape location)))

;; The embedded draft4/5 expressionLib is compared as decoded text.
;; It is never loaded or evaluated. SHA256 6faa8c40116941a8794722d1e99ccc252e8924612c162fefe32ec298a2b612a1.
(defparameter +cwl-encoding-library-v1+
  "function tf_string_v1(value) {
  if (typeof value !== \"string\") { throw new Error(\"TF_ENCODING_TYPE\"); }
  if (/[\\u0000\\r\\n]/.test(value)) { throw new Error(\"TF_ENCODING_UNSUPPORTED_CONTROL\"); }
  for (var i = 0; i < value.length; i++) {
    var c = value.charCodeAt(i);
    if (c >= 55296 && c <= 56319) {
      i++;
      if (i >= value.length || value.charCodeAt(i) < 56320 || value.charCodeAt(i) > 57343) { throw new Error(\"TF_ENCODING_UNPAIRED_SURROGATE\"); }
    } else if (c >= 56320 && c <= 57343) { throw new Error(\"TF_ENCODING_UNPAIRED_SURROGATE\"); }
  }
  return value;
}
function tf_csv_v1(values) {
  if (!Array.isArray(values)) { throw new Error(\"TF_ENCODING_TYPE\"); }
  if (values.length === 0) { return null; }
  var out = [];
  for (var i = 0; i < values.length; i++) { out.push('\"' + tf_string_v1(values[i]).replace(/\"/g, '\"\"') + '\"'); }
  return out.join(\",\");
}
function tf_word_v1(value) {
  value = tf_string_v1(value);
  if (/[;&|<>`]/.test(value) || value.indexOf(\"$(\") !== -1) { throw new Error(\"TF_ENCODING_UNSUPPORTED_TRANSPORT\"); }
  return \"'\" + value.replace(/'/g, \"'\\\"'\\\"'\") + \"'\";
}
function tf_words_v1(values) {
  if (!Array.isArray(values)) { throw new Error(\"TF_ENCODING_TYPE\"); }
  if (values.length === 0) { return null; }
  var out = [];
  for (var i = 0; i < values.length; i++) { out.push(tf_word_v1(values[i])); }
  return out;
}
function tf_csv_word_v1(values) {
  var csv = tf_csv_v1(values);
  return csv === null ? null : tf_word_v1(csv);
}
function tf_paths_v1(values) {
  if (!Array.isArray(values)) { throw new Error(\"TF_ENCODING_TYPE\"); }
  if (values.length === 0) { return null; }
  var out = [];
  for (var i = 0; i < values.length; i++) { out.push(tf_word_v1(values[i].path)); }
  return out;
}
")

(defun %cwl-check-encoding (process path)
  (let ((present (%cwl-present-p process "requirements")))
    (when present
      (let* ((p (%cwl-at path "requirements"))
             (reqs (gethash "requirements" process))
             (r (and (han.json:json-array-p reqs) (= (length reqs) 1) (aref reqs 0)))
             (lib (and (hash-table-p r) (gethash "expressionLib" r))))
        (unless (and (or *interface-v1-p* (>= *interface-draft* 4)) (hash-table-p r) (= (hash-table-count r) 2)
                     (equal (gethash "class" r) "InlineJavascriptRequirement")
                     (han.json:json-array-p lib) (= (length lib) 1)
                     (equal (aref lib 0) +cwl-encoding-library-v1+))
          (%interface-unsupported p "only the fixed TAFFISH encoding library is supported"))))
    (unless (eq present (plusp *cwl-encoded-inputs*))
      (%interface-invalid path "encoding calls and their requirement must occur together"))))

(defun %cwl-ref (text inputs location use)
  (unless (and (%repository-url-prefix-p "$(inputs." text)
               (> (length text) 10) (char= (char text (1- (length text))) #\)))
    (%interface-unsupported location "unsupported CWL input reference"))
  (let* ((parts (%cwl-parts (subseq text 9 (1- (length text))) #\.))
         (id (car parts)) (property (second parts))
         (param (gethash id inputs)))
    (unless (and (%cwl-id-p id :simple t) (<= (length parts) 2)
                 (or (null property) (%cwl-id-p property :simple t)))
      (%interface-unsupported location "expected a supported whole-field reference"))
    (unless param (%interface-invalid location "unknown input ~A" id))
    (let ((shape (%interface-type-shape (gethash "type" param))))
      (unless (cond ((eq use :stdin) (and (equal shape "File") (equal property "path")))
                    (property (and (equal shape "File") (member property '("basename" "nameroot" "nameext")
                                                               :test #'equal)))
                    (t (or (equal shape "string") (and (eq use :glob) (equal shape '(:array "string"))))))
        (%interface-invalid location "input type or property is incompatible with this reference")))))

(defun %cwl-output (param path inputs)
  (%cwl-object param (append '("id" "type" "format" "secondaryFiles" "outputBinding") +cwl-text-fields+)
               path :standard t)
  (%interface-check-localization param path)
  (let ((shape (%cwl-type (%cwl-required param "type" path) (%cwl-at path "type") :output t)))
    (%cwl-format-fields param shape path :output t))
  (let* ((b (%cwl-at path "outputBinding"))
         (binding (%cwl-object (%cwl-required param "outputBinding" path) '("glob") b :standard t))
         (p (%cwl-at b "glob")) (glob (%cwl-required binding "glob" b)))
    (loop for value across (if (stringp glob) (vector glob) (%cwl-array glob p :nonempty t)) do
      (%cwl-string value p)
      (if (%cwl-expression-p value)
          (%cwl-ref value inputs p (if (stringp glob) :glob :glob-item))
          (when (or (char= (char value 0) #\/) (member ".." (%cwl-parts value #\/) :test #'equal))
            (%interface-invalid p "glob must be a relative path without parent traversal"))))))

(defun %cwl-check-streams (process inputs path)
  (when (%cwl-present-p process "stdin")
    (let ((loc (%cwl-at path "stdin")))
      (%cwl-ref (%cwl-string (gethash "stdin" process) loc) inputs loc :stdin)))
  (dolist (name '("stdout" "stderr"))
    (when (%cwl-present-p process name)
      (let ((v (%cwl-string (gethash name process) (%cwl-at path name))))
        (when (or (find #\/ v) (%cwl-expression-p v) (member v '("." "..") :test #'equal))
          (%interface-unsupported (%cwl-at path name) "capture must be a fixed basename")))))
  (when (%cwl-present-p process "taffish:streams")
    (let* ((p (%cwl-at path "taffish:streams"))
           (streams (%cwl-object (gethash "taffish:streams" process) '("stdin" "stdout" "stderr") p)))
      (dolist (name (%interface-members streams))
        (let* ((loc (%cwl-at p name))
               (stream (%cwl-object (gethash name streams)
                                    (if *interface-v1-p* '("role" "formatHint" "doc")
                                        '("role" "format" "doc" "taffish:textRevision" "taffish:i18n")) loc)))
          (when *interface-v1-p*
            (%cwl-string (%cwl-required stream "doc" loc) (%cwl-at loc "doc"))
            (when (%cwl-present-p stream "formatHint")
              (%cwl-string (gethash "formatHint" stream) (%cwl-at loc "formatHint"))))
          (%cwl-choice (%cwl-required stream "role" loc) '("data" "diagnostic" "mixed" "unknown") loc)
          (when (and (%cwl-present-p stream "format") (not (%cwl-iri-p (gethash "format" stream))))
            (%interface-invalid loc "invalid stream format IRI"))
          (%interface-check-localization stream loc))))))
