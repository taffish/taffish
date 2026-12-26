(in-package :taffish.core)

;;;; ============================================================
;;;; parser.lisp
;;;; ============================================================

(defun %get-first-effective-line (taf-lines &optional (skip-kinds '(:empty :comment)))
  (let ((line (car taf-lines)))
    (when line
      (if (member (taf-line-kind line) skip-kinds :test #'eql)
          (%get-first-effective-line (cdr taf-lines) skip-kinds)
          line))))

(defun %make-tag-line (tag)
  (%make-taf-line-from-raw tag 0))

(defun %make-<>-line (value)
  (%make-taf-line-from-raw (%format-character-string "<~A>" value) 0))

(defun %normalize-taf-lines (taf-lines)
  "Normalize RAW-TAF-LINES into normalized TAF-LINES
- ARGS/RUN -> do nothing, must have subtag;
- <...>    -> add \"RUN\" before lines, must ignore ARGS;
- ...      -> add \"RUN\" and \"<taffish>\" before lines.
"
  (let ((first-effective-line (%get-first-effective-line taf-lines)))
    (cond
      ((null first-effective-line)
       (error "You can't compile an empty taf file!"))
      ((eql :tag (taf-line-kind first-effective-line))
       (case (taf-line-subkind first-effective-line)
         (:subtag (cons (%make-tag-line "RUN") taf-lines))
         (t taf-lines)))
      ((eql :code (taf-line-kind first-effective-line))
       (append (list (%make-tag-line "RUN")
                     (%make-<>-line "taffish"))
               taf-lines))
      (t
       ;;(error "Unknown TAF-LINE kind: ~A" (taf-line-kind first-effective-line))
       (signal-taffish-error
        (%format-character-string "Unknown TAF-LINE kind: ~A" (taf-line-kind first-effective-line))
        :line (taf-line-line-number first-effective-line)
        :column nil
        :source-string (taf-line-raw-string first-effective-line))))))

(defun %normalize-block-subtags (args-or-run-block)
  (let ((block-list nil)
        (subtag-list nil))
    (dolist (line args-or-run-block)
      (case (taf-line-kind line)
        (:tag
         (unless (eql :subtag (taf-line-subkind line))
           ;;(error "[line: ~A] Unexpected primary tag inside block: ~A"
           ;;       (taf-line-line-number line)
           ;;       (taf-line-raw-string line))
           (signal-taffish-error
            "Unexpected primary tag inside block."
            :line (taf-line-line-number line)
            :column nil
            :source-string (taf-line-raw-string line)))
         (when subtag-list
           (push (nreverse subtag-list) block-list))
         (setf subtag-list (list line)))
        ((:empty :comment)
         (when subtag-list (push line subtag-list)))
        (:code
         (unless subtag-list
           ;;(error "[line: ~A] Code appears before any SUB-TAG: ~A"
           ;;       (taf-line-line-number line)
           ;;       (taf-line-raw-string line))
           (signal-taffish-error
            "Code appears before any SUB-TAG." :hint '("tag")
            :line (taf-line-line-number line)
            :column nil
            :source-string (taf-line-raw-string line)))
         (push line subtag-list))))
    (when subtag-list (push (nreverse subtag-list) block-list))
    (nreverse block-list)))

(defun %split-args-run (taf-lines)
  (let ((args-or-run :not-start)
        (args-block nil)
        (run-block nil))
    (dolist (line taf-lines)
      (let ((kind (taf-line-kind line))
            (subkind (taf-line-subkind line)))
        (case kind
          ((:empty :comment :code)
           (case args-or-run
             (:args (push line args-block))
             (:run  (push line run-block))))
          (:tag
           (case subkind
             (:args
              (case args-or-run
                (:not-start
                 (setf args-or-run :args))
                (:args
                 ;;(error "[line: ~A] Duplicate ARGS block."
                 ;;       (taf-line-line-number line))
                 (signal-taffish-error
                  "Duplicate ARGS block." :hint '("duplicate-args")
                  :line (taf-line-line-number line)
                  :column nil
                  :source-string (taf-line-raw-string line)))
                (:run
                 ;;(error "[line: ~A] You can't set ARGS after RUN block."
                 ;;       (taf-line-line-number line))
                 (signal-taffish-error
                  "You can't set ARGS after RUN block." :hint '("args-first")
                  :line (taf-line-line-number line)
                  :column nil
                  :source-string (taf-line-raw-string line)))))
             (:run
              (case args-or-run
                (:not-start
                 (setf args-or-run :run))
                (:args
                 (setf args-or-run :run))
                (:run
                 ;;(error "[line: ~A] Duplicate RUN block."
                 ;;       (taf-line-line-number line))
                 (signal-taffish-error
                  "Duplicate RUN block." :hint '("duplicate-run")
                  :line (taf-line-line-number line)
                  :column nil
                  :source-string (taf-line-raw-string line)))))
             (t
              (case args-or-run
                (:args (push line args-block))
                (:run  (push line run-block))))))
          (t
           ;;(error "Unknown TAF-LINE kind: ~A" kind)
           (signal-taffish-error
            "Unknown TAF-LINE kind."
            :line (taf-line-line-number line)
            :column nil
            :source-string (taf-line-raw-string line))))))
    (values (%normalize-block-subtags (nreverse args-block))
            (%normalize-block-subtags (nreverse run-block)))))

(defun %parse-declaration (text line column)
  (handler-case (han.args:parse-arg-spec text)
    (simple-error (problem)
      (signal-taffish-error
       (%format-character-string "~A" problem)
       :line (taf-line-line-number line) :column column
       :source-string (taf-line-raw-string line) :hint '("spec")))))

(defun %combine-args-value-lines-to-default (args-value-lines)
  (let ((parts nil))
    (dolist (line args-value-lines)
      (when (eq :code (taf-line-kind line))
        (dolist (token (taf-line-tokens line))
          (let ((value (taf-token-value token)))
            (push (if (eq :arg (taf-token-kind token))
                      (%format-character-string
                       "@{~A}" (han.args:arg-spec-name
                                (%parse-declaration value line (taf-token-column token))))
                      value)
                  parts)))
        (push " " parts)))
    (%format-character-string "~{~A~}" (nreverse (cdr parts)))))

(defun %subtag-head-p (line)
  (and line
       (eql :tag (taf-line-kind line))
       (eql :subtag (taf-line-subkind line))))

(defun %subtag-head-string (head)
  (unless (%subtag-head-p head)
    ;;(error "ARGS block does not start with SUB-TAG.")
    (signal-taffish-error
     "ARGS block does not start with SUB-TAG."
     :line (taf-line-line-number head)
     :column nil
     :source-string (taf-line-raw-string head)))
  (dolist (token (taf-line-tokens head))
    (unless (eql :text (taf-token-kind token))
      ;;(error "[line: ~A, column: ~A] ARGS SUB-TAG head can't contain arg token: ~A"
      ;;       (taf-token-line token)
      ;;       (taf-token-column token)
      ;;       (taf-token-raw-string token))
      (signal-taffish-error
       "ARGS SUB-TAG head can't contain arg token" :hint '("args-head")
       :line (taf-token-line token)
       :column (taf-token-column token)
       :source-string (taf-line-raw-string head))))
  (%format-character-string "~{~A~}" (mapcar #'taf-token-value (taf-line-tokens head))))

(defun %map-declarations (function args-block lines)
  "Visit ARGS headers first, then inline tokens, in Han declaration order."
  (flet ((visit (text line column)
           (funcall function (%parse-declaration text line column) line column)))
    (dolist (block args-block)
      (let ((head (car block)))
        (visit (%format-character-string "~A=~A" (%subtag-head-string head)
                                         (%combine-args-value-lines-to-default (cdr block)))
               head (1+ (%first-non-space-tab-index (taf-line-raw-string head))))))
    (dolist (line lines)
      (dolist (token (taf-line-tokens line))
        (when (eq :arg (taf-token-kind token))
          (visit (taf-token-value token) line (taf-token-column token)))))))

(defun %build-args-spec (args-block lines)
  (let ((specs nil))
    (%map-declarations (lambda (spec line column)
                         (declare (ignore line column))
                         (push spec specs))
                       args-block lines)
    (han.args:parse-args-spec (nreverse specs))))

(defun %singlep (list)
  (and list (null (cdr list))))

(defun %effective-lines (lines)
  (remove-if #'(lambda (line)
                 (member (taf-line-kind line) '(:empty :comment) :test #'eql))
             lines))

(defun %validate-no-empty-subtag (blocks)
  (dolist (a-block blocks)
    (let ((effective-lines (%effective-lines a-block)))
      (when (%singlep effective-lines)
        (let* ((line (car effective-lines))
               (line-string (taf-line-raw-string line)))
          ;;(error "[line: ~A] There is no content under your SUB-TAG [~A]"
          ;;       (taf-line-line-number line)
          ;;       (string-trim '(#\Space #\Tab) (taf-line-raw-string line)))
          (signal-taffish-error
           (%format-character-string "There is no content under your SUB-TAG [~A]."
                   (string-trim '(#\Space #\Tab) line-string))
           :line (taf-line-line-number line)
           :column (1+ (%first-non-space-tab-index line-string))
           :hint '("empty-tag")
           :source-string line-string))))))

(defun %validate-run-block (run-block)
  (unless run-block
    (error "Your TAF CODE must have RUN block!"))
  (%validate-no-empty-subtag run-block)
  run-block)

(defun %validate-args-block (args-block)
  ;; allow ARGS has empty subtag
  ;;(%validate-no-empty-subtag args-block)
  args-block)

(defun %builtin-arg-name-p (arg-name)
  (and (stringp arg-name)
       (member (string-upcase arg-name)
               '("*USER*" "*HOMEDIR*" "*WORKDIR*" "*LOADDIR*"
                 "*ARGV*" "*CMD*" "*CPUS*" "*CONTAINER*")
               :test #'string=)))

(defun %dead-arg-p (arg-name args-spec)
  (multiple-value-bind (arg arg-p)
      (gethash arg-name (han.args:args-spec-args-table args-spec))
    (unless arg-p
      (error "Can't find arg <~A> in all args' spec, it's impossible!"
             arg-name))
    (let ((arity (han.args:arg-spec-arity arg))
          (long  (han.args:arg-spec-long-entry  arg))
          (short (han.args:arg-spec-short-entry arg))
          (slot  (han.args:arg-spec-slot-entry  arg))
          (default (han.args:arg-spec-default   arg)))
      (cond
        ((and (eql :single arity)
              (null long) (null short) (null default))
         t)
        ((and (eql :block arity)
              (null slot) (null default))
         t)
        (t
         nil)))))

(defun %validate-args-used (args-spec taf-lines)
  (dolist (line taf-lines)
    (let ((tokens (taf-line-tokens line)))
      (dolist (token tokens)
        (when (eql :arg (taf-token-kind token))
          (let ((arg-name (han.args:arg-spec-name
                           (han.args:parse-arg-spec
                            (taf-token-value token)))))
            (unless (%builtin-arg-name-p arg-name)
              (when (%dead-arg-p arg-name args-spec)
                ;;(error "[line: ~A, column: ~A] ~A arg can't be set and no default!"
                ;;       (taf-token-line token) (taf-token-column token) arg-name)
                (signal-taffish-error
                 (%format-character-string "[~A] arg can't be set and no default!" arg-name)
                 :hint '("entry")
                 :line (taf-token-line token)
                 :column (taf-token-column token)
                 :source-string (taf-line-raw-string line))))))))))

(defun parse-taf (taf-code)
  "Parse TAF-CODE string into a TAF-PROGRAM."
  (let* ((taf-lines (lex-taf taf-code))
         (lines (%normalize-taf-lines taf-lines)))
    (multiple-value-bind (raw-args-block raw-run-block)
        (%split-args-run lines)
      (let ((args-block (%validate-args-block raw-args-block))
            (run-block (%validate-run-block raw-run-block)))
        (let ((args-spec (%build-args-spec args-block lines)))
          (%validate-args-used args-spec lines)
          (make-taf-program
           :source-string taf-code
           :lines lines
           :args-spec args-spec
           :body run-block
           :metadata nil))))))
