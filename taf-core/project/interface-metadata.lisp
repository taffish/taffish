(in-package :taf.core)

;;;; Shared checks for the JSON-encoded CWL help profile.

(defun %help-profile-p (profile)
  "Match only the exact JSON string of the supported App help profile."
  (equal profile "help-v1"))

(defun %cwl-at (location key)
  (%project-format-character-string "~A/~A" location key))

(defun %cwl-present-p (object key)
  (nth-value 1 (gethash key object)))

(defun %cwl-required (object key location)
  (multiple-value-bind (value present-p) (gethash key object)
    (unless present-p (%interface-invalid (%cwl-at location key) "missing required field"))
    value))

(defun %cwl-array (value location &key nonempty)
  (unless (and (han.json:json-array-p value) (or (not nonempty) (plusp (length value))))
    (%interface-invalid location "expected ~:[an array~;a nonempty array~]" nonempty))
  value)

(defun %cwl-nonblank-p (value)
  (and (stringp value)
       (find-if-not (lambda (c) (member c '(#\Space #\Tab #\Newline #\Return))) value)))

;; Unicode White_Space applies to help prose and binding prefixes. JSON
;; syntax, identifiers, paths and literal values keep their own rules.
(defun %help-whitespace-p (char)
  (let ((code (han.host:char-unicode-scalar char)))
    (and code (or (<= #x09 code #x0d) (<= #x2000 code #x200a)
                  (member code '(#x20 #x85 #xa0 #x1680 #x2028 #x2029 #x202f #x205f #x3000))))))

(defun %help-prose-p (value)
  (and (stringp value) (find-if-not #'%help-whitespace-p value)))

(defun %cwl-string (value location &key prose)
  (unless (if prose (%help-prose-p value) (%cwl-nonblank-p value))
    (%interface-invalid location "expected nonempty text"))
  value)

(defun %cwl-choice (value choices location)
  (unless (member value choices :test #'equal)
    (%interface-invalid location "expected one of ~{~A~^, ~}" choices))
  value)

(defun %cwl-strings (value location &key nonempty prose)
  (%cwl-array value location :nonempty nonempty)
  (loop for item across value for i from 0 do (%cwl-string item (%cwl-at location i) :prose prose))
  value)

(defun %cwl-ascii-digit-p (ch) (char<= #\0 ch #\9))

(defun %cwl-id-p (text &key simple)
  (and (stringp text) (plusp (length text))
       (or (char= (char text 0) #\_) (%ascii-alpha-char-p (char text 0)))
       (every (lambda (ch) (or (%ascii-alpha-char-p ch) (%cwl-ascii-digit-p ch)
                               (char= ch #\_) (and (not simple) (find ch ".-")))) text)))

(defun %cwl-parts (text delimiter)
  (loop for start = 0 then (1+ end) for end = (position delimiter text :start start)
        collect (subseq text start end) while end))

(defun %cwl-object (node keys location &key standard)
  (unless (hash-table-p node) (%interface-invalid location "expected an object"))
  (dolist (key (%interface-members node))
    (unless (member key keys :test #'equal)
      (let ((path (%cwl-at location key)))
        (cond ((and standard
                    (member key '("class" "requirements" "hints" "arguments" "$graph" "$base"
                                  "$include" "$import" "$schemas" "streamable" "loadContents"
                                  "loadListing" "inputBinding" "outputBinding" "successCodes"
                                  "temporaryFailCodes" "permanentFailCodes" "outputEval"
                                  "shellQuote" "workReuse" "intent") :test #'equal))
               (%interface-unsupported path "field outside this CWL profile"))
              (t (%interface-invalid path "unknown or misplaced field"))))))
  node)

(defun %cwl-date-p (text)
  (when (and (stringp text) (= (length text) 10)
             (char= (char text 4) #\-) (char= (char text 7) #\-)
             (every #'%cwl-ascii-digit-p (remove #\- text)) (= 2 (count #\- text)))
    (let* ((year (parse-integer text :end 4))
           (month (parse-integer text :start 5 :end 7))
           (day (parse-integer text :start 8))
           (leap (and (zerop (mod year 4)) (or (plusp (mod year 100)) (zerop (mod year 400))))))
      (and (plusp year) (<= 1 month 12)
           (<= 1 day (case month (2 (if leap 29 28)) ((4 6 9 11) 30) (t 31)))))))
