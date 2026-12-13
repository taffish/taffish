(in-package :taf.core)

;;;; Closed, three-valued help-v1 conditions. Normalize NOT as we descend.
;;;; Reasons are grouped by their logical connective. An unknown item must
;;;; never be promoted to an error, or hide a different, known failure.

(defun %iv-flag (iv op path)
  (let ((v (%iv-fact iv op path))) (if (hash-table-p v) :unknown v)))

(defun %iv-in-range (n expr)
  (<= (gethash "min" expr 0) n (gethash "max" expr n)))

(defun %iv-array-test (op value expr pending)
  (let ((test (gethash "value" expr)) (index (gethash "index" expr)))
    (cond ((not (han.json:json-array-p value)) :unknown)
          ((and pending (or (null index) (>= index pending))) :unknown)
          ((equal op "count") (%iv-in-range (length value) expr))
          ((equal op "itemEquals")
           (and (< index (length value)) (%form-equal (aref value index) test)))
          ((equal op "occurrences") (%iv-in-range (count test value :test #'%form-equal) expr))
          ((equal op "contains") (not (null (position test value :test #'%form-equal))))
          (t :unknown))))

(defun %iv-value (iv path)
  (setf (gethash path (%iv-dependencies iv)) t)
  (gethash path (%iv-values iv) :unknown))

(defun %iv-atomic (iv expr op path zero-guard)
  ;; Omitting a default never changes supplied. If no words were emitted
  ;; it cannot change emitted either. Only the other operators depend on
  ;; the actual value and need another pass in the default audit.
  (when (member op '("supplied" "emitted") :test #'equal)
    (return-from %iv-atomic (%iv-flag iv op path)))
  (let* ((v (%iv-value iv path))
         (refs (gethash "refs" expr))
         (other (and refs (%iv-ref (aref refs 1))))
         (test (if other (%iv-value iv other) (gethash "value" expr)))
         (pending (and (equal path (%iv-pending iv)) (%iv-option iv "pendingIndex"))))
    (cond ((equal op "defined") (%iv-flag iv op path))
          ((or (member v '(:missing :unknown)) (member test '(:missing :unknown))) :unknown)
          ((equal op "eq") (%form-equal v test))
          ((member op '("ne" "different") :test #'equal) (not (%form-equal v test)))
          ((member op '("le" "lt" "ge" "gt") :test #'equal)
           (cond ((not (and (numberp v) (numberp test))) :unknown)
                 ((equal op "le") (<= v test)) ((equal op "lt") (< v test))
                 ((equal op "ge") (>= v test)) (t (> v test))))
          ((equal op "sameLength")
           (if (and (han.json:json-array-p v) (han.json:json-array-p test)
                    (not pending) (not (equal other (%iv-pending iv))))
               (= (length v) (length test)) :unknown))
          ((and zero-guard (equal op "count") (eql (gethash "max" expr) 0)
                (member path (%iv-option iv "omitEmpty") :test #'equal)) t)
          (t (%iv-array-test op v expr pending)))))

(defun %iv-needed-p (iv path op negate target)
  (or (and (not negate) (member op '("defined" "supplied") :test #'equal))
      (and (member (%iv-value iv path) '(:missing :null))
           (or (and (equal op "emitted") (not negate))
               (and (member op '("eq" "ne") :test #'equal)
                    (eq (if negate (equal op "ne") (equal op "eq")) (not (eq target :null))))))))

(defun %iv-all (states)
  (cond ((member nil states) nil) ((member :unknown states) :unknown) (t t)))

(defun %iv-any (states)
  (cond ((member t states) t) ((member :unknown states) :unknown) (t nil)))

(declaim (ftype function %iv-test))

(defun %iv-group (iv args all-p negate zero-guard)
  (let ((truth nil) (problems nil) (unresolved nil) (alternatives nil))
    (loop for expr across args do
      (multiple-value-bind (state reasons pending)
          (%iv-test iv expr negate (and all-p zero-guard))
        (push state truth)
        (when (and (null state) (every #'cdr reasons)) (push reasons alternatives))
        (setf problems (nconc problems reasons) unresolved (nconc unresolved pending))))
    (cond (all-p (values (%iv-all truth) problems unresolved))
          ((member t truth) t)
          ((member :unknown truth) (values :unknown nil unresolved))
          ;; Disjunctions are a group, not a request to fill every option.
          (t (values nil (list (cons (map 'vector #'car problems) (not (null alternatives)))))))))

(defun %iv-test (iv expr &optional negate zero-guard)
  (unless expr (return-from %iv-test t))
  (let ((op (gethash "op" expr)))
    (cond ((equal op "not") (%iv-test iv (gethash "arg" expr) (not negate) nil))
          ((member op '("all" "any") :test #'equal)
           (%iv-group iv (gethash "args" expr)
                      (if negate (equal op "any") (equal op "all")) negate zero-guard))
          (t
           (let* ((ref (or (gethash "ref" expr) (aref (gethash "refs" expr) 0)))
                  (path (%iv-ref ref))
                  (state (%iv-atomic iv expr op path zero-guard)))
             (cond ((eq state :unknown) (values :unknown nil (list path)))
                   ((if negate (not state) state) t)
                   (t (values nil (list (cons path (%iv-needed-p iv path op negate
                                                                (gethash "value" expr))))))))))))

(defun %iv-rule (iv rule layer)
  (let* ((key (gethash "key" rule))
         (hard (equal (gethash "severity" rule) "error"))
         (doc (gethash "doc" rule))
         (when-form (gethash "when" rule)))
    (multiple-value-bind (applies reason dependencies) (%iv-test iv when-form)
      (declare (ignore reason))
      ;; F AND U is false. Only an applicable assertion can leave pending
      ;; obligations when its other conjuncts have already failed.
      (when (null applies) (setf dependencies nil))
      (multiple-value-bind (truth issues unresolved)
          (when (eq applies t)
            (%iv-test iv (gethash "assert" rule) nil (and hard (null when-form))))
        (let* ((status (cond ((null applies) "inactive")
                             ((or (eq applies :unknown) (eq truth :unknown)) "unknown")
                             (truth "pass") (t "fail")))
               (id (%iv-at layer key)))
          (%iv-save iv "ruleStates" id status)
          (setf (gethash id (%iv-comparisons iv))
                (vector status (map 'vector #'car issues)
                        (coerce (append dependencies unresolved) 'vector)))
          (when (and hard (equal status "fail") (equal layer "use"))
            (push key (%iv-unmet iv)))
          (when (and hard (equal status "unknown")) (push key (%iv-unknown iv)))
          (loop for path in (append dependencies unresolved) do
            (%iv-note iv (if hard "unknown" "pending_warning") layer path doc rule "unknown"))
          (loop for (field . missing) in issues
                for code = (cond ((not hard) "warning") (missing "needs_input") (t "invalid")) do
            (when (and hard missing (stringp field))
              (pushnew field (%iv-missing iv) :test #'equal))
            (%iv-note iv code layer (if (stringp field) field key) doc rule status)
            (unless (stringp field)
              (setf (gethash "alternatives" (first (%iv-diagnostics iv))) field))))))))

(defun %iv-find (key items)
  (find key items :key (lambda (item) (gethash "key" item)) :test #'equal))

(defun %iv-marker (state) (if (eq state :unknown) "possible" "active"))

(defun %iv-target (iv ref)
  (let ((v (if ref (%iv-value iv (%iv-ref ref)) :unknown)))
    (cond ((stringp v) v) ((hash-table-p v) (gethash "path" v :null)) (t :null))))

(defun %iv-card (iv item effect-p)
  (let* ((key (gethash "key" item)) (layer (if effect-p "effect" "result"))
         (status (if item (%iv-test iv (gethash "when" item)) :unknown))
         (ref (gethash (if effect-p "target" "pathFrom") item))
         (target (%iv-target iv ref)))
    ;; An effect can apply before its target path is known.
    (when (and (not effect-p) ref status (eq target :null)) (setf status :unknown))
    (setf (gethash (%iv-at layer key) (%iv-comparisons iv))
          (vector (%iv-truth status) (if status target :null)))
    (unless effect-p (%iv-save iv "resultStates" key (%iv-truth status)))
    (when (and (eq status t) ref (stringp target))
      ;; A string directory designated as a destination is not, by
      ;; itself, a second resource being read from the very same path.
      (let ((dir (assoc (%iv-ref ref) (%iv-directories iv) :test #'equal)))
        (when dir
          (setf (%iv-directories iv) (delete dir (%iv-directories iv)))
          (push target (%iv-writes iv)))))
    (when status
      (let ((card (han.json:json-object
                   (cons "key" key) (cons "kind" (gethash "kind" item))
                   (cons "condition" (%iv-marker status))
                   (cons "doc" (gethash "doc" item))
                   (cons "evidence" (gethash "evidence" item #())))))
        (cond (effect-p
               (setf (gethash "target" card) target)
               (push card (%iv-risks iv)))
              (t
               (setf (gethash "quantity" card) (gethash "quantity" item))
               (when ref (setf (gethash "path" card) target))
               (when (gethash "output" item) (setf (gethash "output" card) (gethash "output" item)))
               (push card (%iv-cards iv))))))))

(defun %iv-gap-match (iv gap)
  (let ((uses (gethash "uses" gap)) (slots (gethash "slots" gap))
        (results (gethash "results" gap)))
    (%iv-all
     (list (%iv-test iv (gethash "when" gap))
           (or (not uses) (not (null (find (gethash "key" (%iv-scene iv)) uses :test #'equal))))
           (or (not slots)
               (cond ((%iv-option iv "slot")
                      (not (null (find (%iv-option iv "slot") slots :test #'equal))))
                     ((%iv-option iv "slots")
                      (some (lambda (s) (not (null (find s slots :test #'equal))))
                            (%iv-option iv "slots")))
                     (t :unknown)))
           (or (not results)
               (%iv-any (loop for key across results
                              collect (and (find key (gethash "results" (%iv-scene iv)) :test #'equal)
                                           (%iv-flag iv "resultStates" key)))))))))

(defun %iv-conditions (iv)
  (let* ((p (%iv-process iv)) (form (gethash "taffish:form" p))
         (scene (%iv-scene iv)) (coverage (gethash "taffish:coverage" p)))
    (loop for rule across (gethash "rules" form #()) do (%iv-rule iv rule "entry"))
    (loop for rule across (gethash "rules" scene #()) do (%iv-rule iv rule "use"))
    (loop for key across (gethash "results" scene) for card = (%iv-find key (gethash "results" form))
          do (if card (%iv-card iv card nil)
                 (%iv-note iv "descriptor_error" "result" key "Unknown result reference.")))
    (loop for item across (gethash "effects" form #()) do (%iv-card iv item t))
    (loop for gap across (if coverage (gethash "gaps" coverage #()) #()) for state = (%iv-gap-match iv gap)
          for key = (gethash "key" gap) do
      (setf (gethash (%iv-at "gap" key) (%iv-comparisons iv)) (%iv-truth state))
      (when state
        (push (han.json:json-object
               (cons "key" key) (cons "condition" (%iv-marker state))
               (cons "doc" (gethash "doc" gap)) (cons "impact" (gethash "impact" gap))
               (cons "results" (gethash "results" gap #())))
              (%iv-gaps iv))
        (when (equal (gethash "impact" gap) "binding")
          (%iv-fail iv "unsupported" key (gethash "doc" gap)))))))
