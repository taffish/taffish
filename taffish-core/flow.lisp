(in-package :taffish.core)

;; Read source occurrences, never a generated script. Keep parameter references
;; opaque at both stages, even when their spelling contains quotes or operators.
(defun %flow-reference (part table)
  (let* ((spec (han.args:parse-arg-spec (taf-token-value (getf part :token))))
         (name (han.args:arg-spec-name spec)))
    (values name (cond ((and (stringp name) (string-equal name "*ARGV*")) "argv")
                       ((eq (han.args:arg-spec-arity (gethash name table spec)) :block) "block")
                       (t "parameter")))))

(defun %flow-operator (text start boundary)
  (flet ((at (op)
           (and (<= (+ start (length op)) (length text))
                (string= op text :start2 start :end2 (+ start (length op))))))
    (or (and boundary (find-if #'at '("2>&1" "1>&2" "2>>" "1>>" "2>" "1>" "0<")))
        (find-if #'at '("&&" "||" ">>" "<<" ">&" "<&" "|" ";" "<" ">" "&" "(" ")")))))

(defun %flow-words (parts table)
  "Recognize a small shell subset. Strings denote operators, plists denote
words or precompiled steps. The second value disclaims unproven structure."
  (let ((tokens nil) (chars nil) (quoted nil) (styles nil) (reference nil)
        (kind "literal") (uncertain nil))
    (labels ((style () (case quoted (#\' "single") (#\" "double") (t "none")))
             (begin () (pushnew (style) styles :test #'equal))
             (add (c)
               (begin)
               (when reference (setf kind "dynamic"))
               (push c chars))
             (finish ()
               (when styles
                 (push (append (list :kind kind :value (%character-list-string (nreverse chars))
                                     :quote (if (cdr styles) "mixed" (car styles)))
                               (when reference (list :name reference)))
                       tokens)
                 (setf chars nil styles nil reference nil kind "literal")))
             (parameter (part)
               (multiple-value-bind (name type) (%flow-reference part table)
                 (begin)
                 (setf kind (if (or reference chars) "dynamic" type)
                       reference name)
                 (map nil (lambda (c) (push c chars)) (getf part :text))))
             (scan (text rest)
               (loop with n = (length text)
                     for i from 0 below n for c = (char text i)
                     for next = (when (< (1+ i) n) (char text (1+ i)))
                     for op = (and (not quoted) (find c "012&|;()<>")
                                   (%flow-operator text i (null styles)))
                     do (cond
                          ((eql quoted c) (setf quoted nil))
                          ((eql quoted #\') (add c))
                          ((eql c #\\)
                           (cond ((null next) (setf uncertain t) (add c))
                                 ((and quoted (not (find next "$`\"\\"))) (add c))
                                 (t (incf i) (add next))))
                          ((and (not quoted) (find c "\"'")) (setf quoted c) (begin))
                          ((and (not quoted) (%space-or-tab-p c)) (finish))
                          ((and (not quoted) (not styles) (eql c #\#))
                           (return-from %flow-words (values (nreverse tokens) (or uncertain rest))))
                          (op (finish) (push op tokens) (incf i (1- (length op))))
                          (t (when (or (find c "$`")
                                       (and (not quoted) (find c "*?[~")))
                               (setf kind "dynamic"))
                             (when (or (eql c #\`) (and (eql c #\$) (eql next #\()))
                               (setf uncertain t))
                             (add c))))))
      (loop for (part . rest) on parts
            do (case (getf part :kind)
                 (:step
                  (when (or quoted styles) (setf uncertain t))
                  (finish)
                  (push part tokens))
                 (:arg (parameter part))
                 (:text (scan (getf part :text) rest))))
      (finish)
      (values (nreverse tokens) (or quoted uncertain)))))

(defun %flow-literal-p (word)
  (and (equal (getf word :kind) "literal") (equal (getf word :quote) "none")))

(defun %flow-step (node id table)
  (multiple-value-bind (tokens partial) (%flow-words (getf node :parts) table)
    (let* ((text (%trim-space-tab (taffish.emitter.builtins.taffish::%inline-parts-string
                                   (getf node :parts))))
           (words (loop for x in tokens until (stringp x) collect x))
           (cmd (first words))
           (name (and (%flow-literal-p cmd)
                      (equal (getf cmd :value) (taffish.emitter.builtins.taffish::%split-first-word text))
                      (%string-prefix-p "taf-" (getf cmd :value) :test #'char=)
                      (> (length (getf cmd :value)) 4)
                      (getf cmd :value)))
           (control (and name (%flow-literal-p (second words))
                         (equal (taffish.emitter.builtins.taffish::%split-first-word
                                 (%trim-space-tab (subseq text (length name))))
                                "--compile"))))
      (list :id id :line (getf node :line-number) :column (getf node :line-column)
            :command (or name :null) :explicit-compile control
            :arguments (coerce (if control (cddr words) (cdr words)) 'vector)
            :redirects #() :control :null :before :null :after :null :pipe-to :null :pipe-from :null
            :shell (if (or partial (not name) (some #'stringp tokens)
                           (some (lambda (word) (not (equal (getf word :kind) "literal"))) words))
                       "partial" "simple")))))

(defun %flow-redirect (op word)
  (let ((dup (member op '("2>&1" "1>&2") :test #'equal)))
    (when (or dup (and word (not (stringp word)) (not (eq (getf word :kind) :step))
                       (member op '("<" "0<" ">" "1>" "2>" ">>" "1>>" "2>>") :test #'equal)))
      (list :operator op :target (if dup (subseq op 3) (getf word :value))
            :kind (if dup "descriptor" (getf word :kind))
            :effect (cond (dup "duplicate")
                          ((find #\< op) "read")
                          ((search ">>" op) "append")
                          (t "truncate"))))))

(defun %flow-segment (tokens before after)
  ;; A compiled step can be an argument of some other shell command. Only
  ;; assert a connection where it occupies the command position by itself.
  (let* ((calls nil) (others nil) (redirs nil)
         ;; "if [[taf: ... ]] > log; then" is a common Flow idiom. The
         ;; prefix is local context, not a prediction of which branch runs.
         (control (and (listp (car tokens)) (%flow-literal-p (car tokens))
                       (member (getf (car tokens) :value)
                               '("if" "elif" "then" "else" "while" "until" "do")
                               :test #'equal)
                       (getf (pop tokens) :value))))
    (loop for item = (pop tokens) while item
          do (cond
               ((stringp item)
                (let ((r (%flow-redirect item (first tokens))))
                  (if r
                      (progn
                        (unless (equal (getf r :effect) "duplicate") (pop tokens))
                        (push r redirs))
                      (setf others t))))
               ((eq (getf item :kind) :step) (push (getf item :step) calls))
               (t (setf others t))))
    (cond
      ((or others (cdr calls))
       (dolist (call calls) (setf (getf call :shell) "partial"))
       nil)
      (calls
       (let ((step (car calls)))
         (when control (setf (getf step :control) control))
         (when (some (lambda (r)
                       (not (member (getf r :kind) '("literal" "descriptor") :test #'equal)))
                     redirs)
           (setf (getf step :shell) "partial"))
         (setf (getf step :redirects) (coerce (nreverse redirs) 'vector))
         (when before (setf (getf step :before) before))
         (when after (setf (getf step :after) after))
         step)))))

(defun %flow-rerouted (step operators)
  (some (lambda (r) (member (getf r :operator) operators :test #'equal))
        (getf step :redirects)))

(defun %flow-connect (parts calls table)
  (multiple-value-bind (words partial) (%flow-words parts table)
    (when partial
      (dolist (step calls) (setf (getf step :shell) "partial"))
      (return-from %flow-connect nil))
    (loop with prev = nil with before = nil with segment = nil
          for token = (pop words)
          do (cond
               ((and token (not (member token '("|" "||" "&&" ";") :test #'equal)))
                (push token segment))
               (t
                (let ((step (%flow-segment (nreverse segment) before token)))
                  (when (and prev step (equal before "|")
                             (not (%flow-rerouted prev '(">" "1>" ">>" "1>>" "1>&2")))
                             (not (%flow-rerouted step '("<" "0<"))))
                    (setf (getf prev :pipe-to) (getf step :id)
                          (getf step :pipe-from) (getf prev :id)))
                  (setf segment nil before token prev step))))
          while token)))

(defun %flow-line (line id table)
  (let* ((nodes (taffish.emitter.builtins.taffish::%scan-inline-parts
                 (taffish.emitter.builtins.taffish::%source-inline-parts line)
                 (taf-line-line-number line) (taf-line-raw-string line)))
         (calls nil)
         (parts (loop for node in nodes
                      if (eq (getf node :kind) :taf-app)
                        collect (let ((step (%flow-step node (incf id) table)))
                                  (push step calls)
                                  (list :kind :step :step step))
                      else append (getf node :parts))))
    (when calls (%flow-connect parts calls table))
    (nreverse calls)))

(defun analyze-taf-flow (program)
  "Return static inline calls in source order. No binding, I/O or execution.
Step numbers denote occurrences, not scheduled actions or runtime order."
  (let ((steps nil) (issues nil) (id 0)
        (table (han.args:args-spec-args-table (taf-program-args-spec program))))
    (dolist (block (taf-program-body program))
      (when (and (every (lambda (tok) (eq :text (taf-token-kind tok)))
                        (taf-line-tokens (car block)))
                 (string-equal (%subtag-head-string (car block)) "taffish"))
        (dolist (line (cdr block))
          (when (and (eq :code (taf-line-kind line)) (search "[[taf:" (taf-line-raw-string line)))
            (handler-case
                (dolist (step (%flow-line line id table))
                  (incf id)
                  (push step steps))
              (taffish-error (e)
                (push (list :line (taffish-error-line e) :column (taffish-error-column e)
                            :message (taffish-error-message e))
                      issues)))))))
    (list :phase "compile-before-body" :steps (coerce (nreverse steps) 'vector)
          :issues (coerce (nreverse issues) 'vector))))
