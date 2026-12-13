(in-package :han.args)

;;;; ============================================================
;;;; bind.lisp
;;;; ============================================================

(defstruct arg-binding
  name
  spec
  value
  status) ;; :input | :default | :missing | :conflict

(defstruct args-result
  spec
  input
  builtin-bindings  ;; $0 | *argv* | ...?
  bindings          ;; hash-table: name -> arg-binding
  diagnostics)

(defstruct binding-candidate
  kind          ;; :long | :short | :slot | :position
  spec
  value
  position)

(defun %make-bind-diagnostic (kind code message &optional position)
  (make-arg-diagnostic
   :kind kind
   :code code
   :message message
   :position position))

(defun %push-bind-diagnostic (diagnostic diagnostics)
  (push diagnostic diagnostics))

(defun %token-at (args-input position)
  (aref (args-input-tokens args-input) position))

(defun %segment-tokens (args-input segment)
  (mapcar (lambda (pos) (%token-at args-input pos))
          (arg-segment-positions segment)))

(defun %slot-entry-name (slot-entry)
  "Convert a slot-entry string like \"@blast:\" into the inner slot name \"blast\".
Returns NIL for invalid input or the default slot entry \"@:\"."
  (when slot-entry
    (let ((len (length slot-entry)))
      (when (and (>= len 2)
                 (char= #\@ (char slot-entry 0))
                 (char= #\: (char slot-entry (1- len))))
        (if (= len 2)
            nil
            (subseq slot-entry 1 (1- len)))))))

(defun %token-entry-string (token)
  (case (arg-token-kind token)
    (:long-option
     (format nil "--~A" (arg-token-value token)))
    (:short-option
     (format nil "-~A" (arg-token-value token)))
    (:slot-switch
     (if (arg-token-value token)
         (format nil "@~A:" (arg-token-value token))
         "@:"))
    (otherwise
     nil)))

(defun %spec-matches-long-token-p (spec token)
  (and (arg-spec-long-entry spec)
       (eql :long-option (arg-token-kind token))
       (arg-key-equal (arg-spec-long-entry spec)
                      (%token-entry-string token))))

(defun %spec-matches-short-token-p (spec token)
  (and (arg-spec-short-entry spec)
       (eql :short-option (arg-token-kind token))
       (arg-key-equal (arg-spec-short-entry spec)
                      (%token-entry-string token))))

(defun %spec-matches-slot-segment-p (spec segment)
  (and (arg-spec-slot-entry spec)
       (eql :block (arg-spec-arity spec))
       (arg-key-equal (%slot-entry-name (arg-spec-slot-entry spec))
                      (arg-segment-slot segment))))

(defun %find-spec-by-option-token (args-spec token)
  "Find the single spec matched by TOKEN as a long/short option.
Returns NIL if none matched. Signals an error if multiple specs match."
  (let ((matched nil))
    (maphash
     (lambda (name spec)
       (declare (ignore name))
       (when (or (%spec-matches-long-token-p spec token)
                 (%spec-matches-short-token-p spec token))
         (if matched
             (error "Internal spec ambiguity: token ~S matched multiple specs."
                    (arg-token-text token))
             (setf matched spec))))
     (args-spec-args-table args-spec))
    matched))

(defun %find-spec-by-slot-segment (args-spec segment)
  "Find the single block spec matched by SEGMENT.
Returns NIL if none matched. Signals an error if multiple specs match."
  (let ((matched nil))
    (maphash
     (lambda (name spec)
       (declare (ignore name))
       (when (%spec-matches-slot-segment-p spec segment)
         (if matched
             (error "Internal spec ambiguity: slot segment ~S matched multiple specs."
                    (arg-segment-slot segment))
             (setf matched spec))))
     (args-spec-args-table args-spec))
    matched))

(defun %candidate-map-push (candidate-map candidate)
  (let* ((spec (binding-candidate-spec candidate))
         (name (arg-spec-name spec))
         (old (gethash name candidate-map)))
    (setf (gethash name candidate-map) (cons candidate old)))
  candidate-map)

(defun %spec-position-base (args-spec)
  "Return the minimum positional spec index, or NIL if no positional specs exist."
  (let ((min-pos nil))
    (maphash
     (lambda (name spec)
       (when (eql :position (arg-spec-arity spec))
         (unless (numberp name)
           (error "Internal spec error: positional arg-spec name ~S is not a number."
                  name))
         (if min-pos
             (setf min-pos (min min-pos name))
             (setf min-pos name))))
     (args-spec-args-table args-spec))
    min-pos))

(defun %collect-input-candidates (args-spec args-input)
  "Phase 1:
Scan ARGS-INPUT and build:
1. candidate-map : spec-name -> list[binding-candidate]
2. positional-pool : list of top-level free value tokens
3. diagnostics : list[arg-diagnostic]

Only values in NIL-slot segments that are not consumed by options are added to
the positional pool."
  (let ((candidate-map (make-hash-table :test #'equalp))
        (positional-pool nil)
        (diagnostics nil))
    (dolist (segment (args-input-segments args-input))
      (if (null (arg-segment-slot segment))
          ;; NIL-slot: handle long/short options and collect free values.
          (let ((positions (arg-segment-positions segment)))
            (labels ((scan (rest-positions)
                       (when rest-positions
                         (let* ((pos (car rest-positions))
                                (token (%token-at args-input pos)))
                           (case (arg-token-kind token)
                             (:long-option
                              (let ((spec (%find-spec-by-option-token args-spec token)))
                                (if spec
                                    (case (arg-spec-arity spec)
                                      (:flag
                                       (%candidate-map-push
                                        candidate-map
                                        (make-binding-candidate
                                         :kind :long
                                         :spec spec
                                         :value t
                                         :position pos))
                                       (scan (cdr rest-positions)))
                                      (:single
                                       (cond
                                         ((arg-token-extra token)
                                          (%candidate-map-push
                                           candidate-map
                                           (make-binding-candidate
                                            :kind :long
                                            :spec spec
                                            :value (arg-token-extra token)
                                            :position pos))
                                          (scan (cdr rest-positions)))
                                         ((and (cdr rest-positions)
                                               (eql :value
                                                    (arg-token-kind
                                                     (%token-at args-input
                                                                (cadr rest-positions)))))
                                          (%candidate-map-push
                                           candidate-map
                                           (make-binding-candidate
                                            :kind :long
                                            :spec spec
                                            :value (arg-token-value
                                                    (%token-at args-input
                                                               (cadr rest-positions)))
                                            :position pos))
                                          ;; consume option token + its value token
                                          (scan (cddr rest-positions)))
                                         (t
                                          (setf diagnostics
                                                (%push-bind-diagnostic
                                                 (%make-bind-diagnostic
                                                  :error
                                                  :missing-option-value
                                                  (format nil "Option ~A is missing its value."
                                                          (arg-token-text token))
                                                  pos)
                                                 diagnostics))
                                          (scan (cdr rest-positions)))))
                                      (t
                                       (error "Internal bind error: long token ~S matched non-option arity ~S."
                                              (arg-token-text token)
                                              (arg-spec-arity spec))))
                                    (progn
                                      (setf diagnostics
                                            (%push-bind-diagnostic
                                             (%make-bind-diagnostic
                                              :warning
                                              :undefined-option
                                              (format nil "Undefined option ~A will be ignored."
                                                      (arg-token-text token))
                                              pos)
                                             diagnostics))
                                      (scan (cdr rest-positions))))))
                             (:short-option
                              (let ((spec (%find-spec-by-option-token args-spec token)))
                                (if spec
                                    (case (arg-spec-arity spec)
                                      (:flag
                                       (%candidate-map-push
                                        candidate-map
                                        (make-binding-candidate
                                         :kind :short
                                         :spec spec
                                         :value t
                                         :position pos))
                                       (scan (cdr rest-positions)))
                                      (:single
                                       (cond
                                         ((arg-token-extra token)
                                          (%candidate-map-push
                                           candidate-map
                                           (make-binding-candidate
                                            :kind :short
                                            :spec spec
                                            :value (arg-token-extra token)
                                            :position pos))
                                          (scan (cdr rest-positions)))
                                         ((and (cdr rest-positions)
                                               (eql :value
                                                    (arg-token-kind
                                                     (%token-at args-input
                                                                (cadr rest-positions)))))
                                          (%candidate-map-push
                                           candidate-map
                                           (make-binding-candidate
                                            :kind :short
                                            :spec spec
                                            :value (arg-token-value
                                                    (%token-at args-input
                                                               (cadr rest-positions)))
                                            :position pos))
                                          (scan (cddr rest-positions)))
                                         (t
                                          (setf diagnostics
                                                (%push-bind-diagnostic
                                                 (%make-bind-diagnostic
                                                  :error
                                                  :missing-option-value
                                                  (format nil "Option ~A is missing its value."
                                                          (arg-token-text token))
                                                  pos)
                                                 diagnostics))
                                          (scan (cdr rest-positions)))))
                                      (t
                                       (error "Internal bind error: short token ~S matched non-option arity ~S."
                                              (arg-token-text token)
                                              (arg-spec-arity spec))))
                                    (progn
                                      (setf diagnostics
                                            (%push-bind-diagnostic
                                             (%make-bind-diagnostic
                                              :warning
                                              :undefined-option
                                              (format nil "Undefined option ~A will be ignored."
                                                      (arg-token-text token))
                                              pos)
                                             diagnostics))
                                      (scan (cdr rest-positions))))))
                             (:value
                              (push token positional-pool)
                              (scan (cdr rest-positions)))
                             (otherwise
                              (error "Internal bind error: unexpected token kind ~S in NIL-slot."
                                     (arg-token-kind token))))))))
              (scan positions)))
          ;; Non-NIL slot: treat as a block candidate.
          (let* ((slot-name (arg-segment-slot segment))
                 (spec (%find-spec-by-slot-segment args-spec segment))
                 (positions (arg-segment-positions segment))
                 (first-pos (and positions (car positions))))
            (if spec
                (%candidate-map-push
                 candidate-map
                 (make-binding-candidate
                  :kind :slot
                  :spec spec
                  :value (%segment-tokens args-input segment)
                  :position first-pos))
                (setf diagnostics
                      (%push-bind-diagnostic
                       (%make-bind-diagnostic
                        :warning
                        :undefined-option
                        (format nil "Undefined slot block @~A: will be ignored."
                                slot-name)
                        first-pos)
                       diagnostics))))))
    (values candidate-map
            (nreverse positional-pool)
            diagnostics)))

(defun %unprovided-binding (spec)
  (let ((default (arg-spec-default spec)))
    (make-arg-binding :name (arg-spec-name spec) :spec spec
                      :value default :status (if default :default :missing))))

(defun %resolve-option-binding (spec candidates diagnostics)
  (let ((name (arg-spec-name spec))
        (arity (arg-spec-arity spec)))
    (cond
      ((null candidates)
       (values (%unprovided-binding spec) diagnostics))
      ((or (eq arity :flag) (null (cdr candidates)))
       (values (make-arg-binding :name name :spec spec
                                 :value (binding-candidate-value (car candidates))
                                 :status :input)
               diagnostics))
      (t
       (values (make-arg-binding :name name :spec spec :value nil :status :conflict)
               (%push-bind-diagnostic
                (%make-bind-diagnostic
                 :error :conflict
                 (format nil "~A argument ~A was provided multiple times."
                         (if (eq arity :block) "Block" "Single") name)
                 (binding-candidate-position (car candidates)))
                diagnostics))))))

(defun %resolve-position-binding (spec positional-pool position-base)
  (let* ((index (arg-spec-name spec))
         (offset (- index position-base)))
    (if (< offset (length positional-pool))
        (make-arg-binding :name index :spec spec
                          :value (arg-token-value (aref positional-pool offset))
                          :status :input)
        (%unprovided-binding spec))))

(defun %query-name (name-or-spec)
  "Resolve a query key without formatting an integer through the Lisp printer."
  (typecase name-or-spec
    (arg-spec (arg-spec-name name-or-spec))
    (string (arg-spec-name (parse-arg-spec name-or-spec)))
    (integer name-or-spec)
    (t (error "NAME-OR-SPEC must be STRING/ARG-SPEC/INTEGER but: ~A"
              (type-of name-or-spec)))))

(defun %lookup-arg (name result evaluate)
  "Share built-in precedence between required checks and value queries."
  (flet ((lookup (table)
           (let* ((binding (gethash name table))
                  (value (and binding (arg-binding-value binding))))
             (cond ((null binding) (values nil nil))
                   ((and (consp value) (member (car value) '(:query :concat)))
                    (funcall evaluate value))
                   (t (values value (arg-binding-status binding)))))))
    (multiple-value-bind (value status) (lookup (args-result-builtin-bindings result))
      (if status
          (values value status)
          (lookup (args-result-bindings result))))))

(defun %required-missing-p (name result)
  "Follow direct references only. Leave concatenation and cycle errors for GET-ARG."
  (labels ((status-of (key history)
             (if (member key history :test #'equalp)
                 (values nil :deferred)
                 (%lookup-arg key result
                              (lambda (expression)
                                (case (car expression)
                                  (:query (status-of (%query-name (second expression))
                                                     (cons key history)))
                                  (:concat (values nil :default))))))))
    (eq :missing (nth-value 1 (status-of name nil)))))

(defun %missing-diagnostic (spec)
  (%make-bind-diagnostic
   :error :missing-required
   (format nil (ecase (arg-spec-arity spec)
                 (:flag "Required flag argument ~A is missing.")
                 (:single "Required argument ~A is missing.")
                 (:block "Required block argument ~A is missing.")
                 (:position "Required positional argument $~D is missing."))
           (arg-spec-name spec))))

(defun %diagnostic-before-p (left right)
  ;; Empty blocks may lack a position. Keep those in generation order last.
  (let ((a (arg-diagnostic-position left))
        (b (arg-diagnostic-position right)))
    (and a (or (not b) (< a b)))))

(defun bind-args (args-spec args-input &optional (builtin-table nil builtin-table-p))
  "Bind ARGS-INPUT against ARGS-SPEC and return an ARGS-RESULT."
  ;; The caller owns this table and its key test. A merged declaration
  ;; must not pick a built-in merely because its spelling occurred first.
  (when builtin-table-p
    (loop for (merged a b) in (args-spec-merged-spellings args-spec)
          when (and (eq merged (gethash (arg-spec-name merged) (args-spec-args-table args-spec)))
                    (not (eq (gethash a builtin-table) (gethash b builtin-table))))
            do (error "Merged keys ~S and ~S have different built-in bindings. Use one spelling or an EQUALP table."
                      a b)))
  (multiple-value-bind (candidate-map positional-list diagnostics)
      (%collect-input-candidates args-spec args-input)
    (let* ((bindings (make-hash-table :test #'equalp))
           (table (args-spec-args-table args-spec))
           (names (%ordered-arg-names args-spec))
           (positional-pool (coerce positional-list 'vector))
           (position-base (%spec-position-base args-spec))
           (used-count 0)
           (result (make-args-result
                    :spec args-spec :input args-input :bindings bindings
                    :builtin-bindings (if builtin-table-p builtin-table
                                          (make-hash-table :test #'equalp)))))
      (dolist (name names)
        (let ((spec (gethash name table)))
          (ecase (arg-spec-arity spec)
            ((:flag :single :block)
             (multiple-value-bind (binding updated)
                 (%resolve-option-binding spec (nreverse (gethash name candidate-map))
                                          diagnostics)
               (setf (gethash name bindings) binding
                     diagnostics updated)))
            (:position
             (setf used-count (max used-count (1+ (- name position-base)))
                   (gethash name bindings)
                   (%resolve-position-binding spec positional-pool position-base))))))
      (loop for i from used-count below (length positional-pool)
            for token = (aref positional-pool i)
            do (push (%make-bind-diagnostic
                      :warning :unused-option
                      (format nil "Unused positional input ~A will be ignored."
                              (arg-token-text token))
                      (arg-token-position token))
                     diagnostics))
      ;; All targets now exist, including those declared after their users.
      (setf (args-result-diagnostics result)
            (append (args-input-diagnostics args-input)
                    (stable-sort (nreverse diagnostics) #'%diagnostic-before-p)
                    (loop for name in names
                          for spec = (gethash name table)
                          when (and (arg-spec-required spec)
                                    (%required-missing-p name result))
                            collect (%missing-diagnostic spec))))
      result)))
