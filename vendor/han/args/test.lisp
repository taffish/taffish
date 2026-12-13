(in-package :han.test)

;;;; ============================================================
;;;; han.args tests
;;;; ============================================================

(unless (fboundp 'signal-error-p)
  (defun signal-error-p (thunk)
    (handler-case
        (progn
          (funcall thunk)
          nil)
      (error () t))))

(deftest test-han-args-help-and-version ()
  (let ((help-string (han.args:help nil)))
    (check-true (stringp help-string))
    (check-true (search "han.args" help-string))
    (check-true (search "parse-args-input" help-string)))
  (check-equal "0.5.0" (han.args:version nil)))

(defun arg-binding-status-of (name result)
  (multiple-value-bind (value status)
      (han.args:get-arg name result)
    (declare (ignore value))
    status))

(defun make-test-input (&rest argv)
  (han.args:parse-args-input argv))

(defun make-test-specs (&rest spec-strings)
  (han.args:parse-args-spec
   (mapcar #'han.args:parse-arg-spec spec-strings)
   "test-app"))

(defun bind-test (specs &rest argv)
  (han.args:bind-args specs (apply #'make-test-input argv)))

(defun arg-default-of (spec-string)
  (han.args:arg-spec-default
   (han.args:parse-arg-spec spec-string)))

(defun %han-diagnostic-code-exists-p (diagnostics kind code)
  (not
   (null
    (find-if #'(lambda (d)
                 (and (eql (han.args:arg-diagnostic-kind d) kind)
                      (eql (han.args:arg-diagnostic-code d) code)))
             diagnostics))))

;;;; ------------------------------------------------------------
;;;; parse-args-input
;;;; ------------------------------------------------------------

(deftest test-args-empty-token-is-a-value ()
  (check-equal (multiple-value-list (han.args::parse-token "")) '(:value ""))
  (let ((tokens (han.args:args-input-tokens
                 (make-test-input "taf-demo" "" "@step:" ""))))
    (check-equal (length tokens) 3)
    (dolist (index '(0 2))
      (check-equal (han.args:arg-token-kind (aref tokens index)) :value)
      (check-equal (han.args:arg-token-text (aref tokens index)) ""))))

(deftest test-args-empty-option-value-is-not-missing ()
  (let ((specs (make-test-specs "!(--/-i)input")))
    (dolist (argv '(("taf-demo" "--input" "") ("taf-demo" "--input=")))
      (let ((result (apply #'bind-test specs argv)))
        (check-equal (han.args:get-arg "input" result) "")
        (check-equal (han.args:args-result-diagnostics result) nil)))))

(deftest test-args-parse-args-input-basic ()
  (let* ((input (make-test-input "taf-demo"
                                 "--threads=8"
                                 "-v"
                                 "@align:"
                                 "--db" "nt"
                                 "sample.fa"))
         (tokens (han.args:args-input-tokens input))
         (segments (han.args:args-input-segments input)))
    ;; tokens
    (check-equal (length tokens) 6)

    (check-equal (han.args:arg-token-kind (aref tokens 0)) :long-option)
    (check-equal (han.args:arg-token-text (aref tokens 0)) "--threads=8")
    (check-equal (han.args:arg-token-value (aref tokens 0)) "threads")
    (check-equal (han.args:arg-token-extra (aref tokens 0)) "8")

    (check-equal (han.args:arg-token-kind (aref tokens 1)) :short-option)
    (check-equal (han.args:arg-token-value (aref tokens 1)) "v")

    (check-equal (han.args:arg-token-kind (aref tokens 2)) :slot-switch)
    (check-equal (han.args:arg-token-value (aref tokens 2)) "align")

    ;; segments
    (check-equal (length segments) 2)
    (check-equal (han.args:arg-segment-slot (first segments)) nil)
    (check-equal (han.args:arg-segment-positions (first segments)) '(0 1))
    (check-equal (han.args:arg-segment-slot (second segments)) "align")
    (check-equal (han.args:arg-segment-positions (second segments)) '(3 4 5))))

;;;; ------------------------------------------------------------
;;;; parse-arg-spec
;;;; ------------------------------------------------------------

(deftest test-parse-arg-spec-default-escaped-at ()
  (let ((arg (han.args:parse-arg-spec "(--/-x)x=\\@name")))
    (check-equal
     (han.args:arg-spec-default arg)
     "@name")))

(deftest test-parse-arg-spec-default-escaped-at-with-query ()
  (let ((arg (han.args:parse-arg-spec "(--/-x)x=hello, \\@name @{real}")))
    (check-equal
     (han.args:arg-spec-default arg)
     '(:concat "hello, @name " (:query "real")))))

(deftest test-parse-arg-spec-preserves-unicode-default ()
  (let ((arg (han.args:parse-arg-spec "(--/-m)message=你好，世界")))
    (check-equal (han.args:arg-spec-default arg) "你好，世界")))

(deftest test-parse-arg-spec-basic ()
  (let ((arg (han.args:parse-arg-spec "(--/-t)threads=8")))
    (check-equal (han.args:arg-spec-name arg) "threads")
    (check-equal (han.args:arg-spec-long-entry arg) "--threads")
    (check-equal (han.args:arg-spec-short-entry arg) "-t")
    (check-equal (han.args:arg-spec-slot-entry arg) nil)
    (check-equal (han.args:arg-spec-arity arg) :single)
    (check-equal (han.args:arg-spec-default arg) "8")
    (check-equal (han.args:arg-spec-required arg) nil)))

(deftest test-parse-arg-spec-flag ()
  (let ((arg (han.args:parse-arg-spec "!(--/-v)verbose?")))
    (check-equal (han.args:arg-spec-name arg) "verbose")
    (check-equal (han.args:arg-spec-arity arg) :flag)
    ;; flag 最终应被强制 optional
    (check-equal (han.args:arg-spec-required arg) nil)
    (check-equal (han.args:arg-spec-default arg) nil)))

(deftest test-parse-arg-spec-block ()
  (let ((arg (han.args:parse-arg-spec "(@:)align")))
    (check-equal (han.args:arg-spec-name arg) "align")
    (check-equal (han.args:arg-spec-slot-entry arg) "@align:")
    (check-equal (han.args:arg-spec-arity arg) :block)))

(deftest test-parse-arg-spec-position ()
  (let ((arg (han.args:parse-arg-spec "$1")))
    (check-equal (han.args:arg-spec-name arg) 1)
    (check-equal (han.args:arg-spec-arity arg) :position)
    (check-equal (han.args:arg-spec-required arg) t)))

(deftest test-parse-arg-spec-query-default ()
  (let ((arg (han.args:parse-arg-spec "(--/-w)who=@name")))
    (check-equal (han.args:arg-spec-name arg) "who")
    (check-equal (han.args:arg-spec-default arg) '(:query "name"))))

(deftest test-parse-arg-spec-concat-default-basic ()
  (check-equal
   (arg-default-of "(--/-m)msg=hello, @name !")
   '(:concat "hello, " (:query "name") " !")))

(deftest test-parse-arg-spec-concat-default-braced ()
  (check-equal
   (arg-default-of "(--/-m)msg=hello,@{name}!")
   '(:concat "hello," (:query "name") "!")))

(deftest test-parse-arg-spec-query-default-braced-only ()
  (check-equal
   (arg-default-of "(--/-w)who=@{name}")
   '(:query "name")))

(deftest test-parse-arg-spec-concat-default-multi-query ()
  (check-equal
   (arg-default-of "(--/-x)x=--db @{db} --query @{query}")
   '(:concat "--db " (:query "db") " --query " (:query "query"))))

(deftest test-parse-arg-spec-default-empty-braced-name-error ()
  (check-equal
   (signal-error-p
    (lambda ()
      (han.args:parse-arg-spec "(--/-x)x=@{}")))
   t))

(deftest test-parse-arg-spec-default-space-in-braced-name-error ()
  (check-equal
   (signal-error-p
    (lambda ()
      (han.args:parse-arg-spec "(--/-x)x=@{na me}")))
   t))

;;;; ------------------------------------------------------------
;;;; parse-args-spec
;;;; ------------------------------------------------------------

(deftest test-parse-args-spec-merge ()
  (let* ((specs (han.args:parse-args-spec
                 (list (han.args:parse-arg-spec "(--/-t)threads")
                       (han.args:parse-arg-spec "threads=8"))
                 "test-app"))
         (arg (gethash "threads" (han.args:args-spec-args-table specs))))
    (check-equal (han.args:arg-spec-name arg) "threads")
    (check-equal (han.args:arg-spec-long-entry arg) "--threads")
    (check-equal (han.args:arg-spec-short-entry arg) "-t")
    (check-equal (han.args:arg-spec-default arg) "8")))

(deftest test-parse-args-spec-duplicate-entry-error ()
  (check-equal
   (signal-error-p
    (lambda ()
      (han.args:parse-args-spec
       (list (han.args:parse-arg-spec "(--/-)input=xxx")
             (han.args:parse-arg-spec "(--/-)info?"))
       "test-app")))
   t))

;;;; ------------------------------------------------------------
;;;; bind + get-arg : single / flag / default / missing
;;;; ------------------------------------------------------------

(deftest test-bind-single-from-extra ()
  (let* ((specs (make-test-specs "(--/-t)threads=1"))
         (result (bind-test specs "taf-demo" "--threads=8")))
    (multiple-value-bind (value status)
        (han.args:get-arg "threads" result)
      (check-equal value "8")
      (check-equal status :input))))

(deftest test-bind-single-from-next-token ()
  (let* ((specs (make-test-specs "(--/-t)threads=1"))
         (result (bind-test specs "taf-demo" "--threads" "16")))
    (multiple-value-bind (value status)
        (han.args:get-arg "threads" result)
      (check-equal value "16")
      (check-equal status :input))))

(deftest test-bind-single-default ()
  (let* ((specs (make-test-specs "(--/-t)threads=4"))
         (result (bind-test specs "taf-demo")))
    (multiple-value-bind (value status)
        (han.args:get-arg "threads" result)
      (check-equal value "4")
      (check-equal status :default))))

(deftest test-bind-required-single-missing ()
  (let* ((specs (make-test-specs "!(--/-i)input"))
         (result (bind-test specs "taf-demo")))
    (multiple-value-bind (value status)
        (han.args:get-arg "input" result)
      (check-equal value nil)
      (check-equal status :missing))
    (check-equal
     (not (null (han.args:args-result-diagnostics result)))
     t)))

(deftest test-bind-flag-present ()
  (let* ((specs (make-test-specs "(--/-v)verbose?"))
         (result (bind-test specs "taf-demo" "-v")))
    (multiple-value-bind (value status)
        (han.args:get-arg "verbose" result)
      (check-equal value t)
      (check-equal status :input))))

(deftest test-bind-flag-absent ()
  (let* ((specs (make-test-specs "(--/-v)verbose?"))
         (result (bind-test specs "taf-demo")))
    (multiple-value-bind (value status)
        (han.args:get-arg "verbose" result)
      (check-equal value nil)
      (check-equal status :missing))))

(deftest test-bind-single-conflict ()
  (let* ((specs (make-test-specs "(--/-t)threads"))
         (result (bind-test specs "taf-demo" "--threads=8" "-t" "16")))
    (multiple-value-bind (value status)
        (han.args:get-arg "threads" result)
      (check-equal value nil)
      (check-equal status :conflict))
    (check-equal
     (not (null (han.args:args-result-diagnostics result)))
     t)))

;;;; ------------------------------------------------------------
;;;; block
;;;; ------------------------------------------------------------

(deftest test-bind-block ()
  (let* ((specs (make-test-specs "(@:)align"))
         (result (bind-test specs
                            "taf-demo"
                            "@align:" "--db" "nt" "sample.fa")))
    (multiple-value-bind (value status)
        (han.args:get-arg "align" result)
      (check-equal status :input)
      ;; block value 是 token list
      (check-equal (length value) 3)
      (check-equal (mapcar #'han.args:arg-token-text value)
                   '("--db" "nt" "sample.fa")))))

(deftest test-bind-required-block-missing ()
  (let* ((specs (make-test-specs "!(@:)align"))
         (result (bind-test specs "taf-demo")))
    (multiple-value-bind (value status)
        (han.args:get-arg "align" result)
      (check-equal value nil)
      (check-equal status :missing))
    (check-equal
     (not (null (han.args:args-result-diagnostics result)))
     t)))

;;;; ------------------------------------------------------------
;;;; position
;;;; ------------------------------------------------------------

(deftest test-bind-position-basic ()
  (let* ((specs (make-test-specs "$1" "$2"))
         (result (bind-test specs "taf-demo" "a.txt" "b.txt")))
    (multiple-value-bind (value status)
        (han.args:get-arg 1 result)
      (check-equal value "a.txt")
      (check-equal status :input))
    (multiple-value-bind (value status)
        (han.args:get-arg 2 result)
      (check-equal value "b.txt")
      (check-equal status :input))))

(deftest test-bind-position-ignore-options ()
  (let* ((specs (make-test-specs "$1"))
         (result (bind-test specs "taf-demo" "--threads=8" "sample.fa")))
    (multiple-value-bind (value status)
        (han.args:get-arg 1 result)
      (check-equal value "sample.fa")
      (check-equal status :input))))

(deftest test-bind-extra-positional-warning ()
  (let* ((specs (make-test-specs "$1"))
         (result (bind-test specs "taf-demo" "a.txt" "b.txt")))
    (multiple-value-bind (value status)
        (han.args:get-arg 1 result)
      (check-equal value "a.txt")
      (check-equal status :input))
    (check-equal
     (not (null (han.args:args-result-diagnostics result)))
     t)))

;;;; ------------------------------------------------------------
;;;; builtin bindings
;;;; ------------------------------------------------------------
#|
(deftest test-builtin-argv ()
(let* ((specs (make-test-specs))
(result (bind-test specs "taf-demo" "--threads=8" "sample.fa")))
(multiple-value-bind (value status)
(han.args:get-arg "*ARGV*" result)
(check-equal value "--threads=8 sample.fa")
(check-equal status :input))))

(deftest test-builtin-zero ()
(let* ((specs (make-test-specs))
(result (bind-test specs "taf-demo" "--threads=8")))
(multiple-value-bind (value status)
(han.args:get-arg 0 result)
(check-equal value "taf-demo")
(check-equal status :input))))
|#

;;;; ------------------------------------------------------------
;;;; query default
;;;; ------------------------------------------------------------

(deftest test-query-default-basic ()
  (let* ((specs (make-test-specs
                 "(--/-n)name=alice"
                 "(--/-w)who=@name"))
         (result (bind-test specs "taf-demo")))
    (multiple-value-bind (value status)
        (han.args:get-arg "who" result)
      (check-equal value "alice")
      ;; 最终状态应沿着被引用目标返回
      (check-equal status :default))))

(deftest test-query-default-chain ()
  (let* ((specs (make-test-specs
                 "a=@b"
                 "b=@c"
                 "c=ok"))
         (result (bind-test specs "taf-demo")))
    (multiple-value-bind (value status)
        (han.args:get-arg "a" result)
      (check-equal value "ok")
      (check-equal status :default))))

(deftest test-query-default-cyclic ()
  (let* ((specs (make-test-specs
                 "a=@b"
                 "b=@a"))
         (result (bind-test specs "taf-demo")))
    (check-equal
     (signal-error-p
      (lambda ()
        (han.args:get-arg "a" result)))
     t)))

(deftest test-query-default-concat-basic ()
  (let* ((specs (make-test-specs
                 "(--/-n)name=alice"
                 "(--/-m)msg=hello, @name !"))
         (result (bind-test specs "taf-demo")))
    (multiple-value-bind (value status)
        (han.args:get-arg "msg" result)
      (check-equal value "hello, alice !")
      (check-equal status :default))))

(deftest test-query-default-concat-braced ()
  (let* ((specs (make-test-specs
                 "(--/-n)name=alice"
                 "(--/-m)msg=hello,@{name}!"))
         (result (bind-test specs "taf-demo")))
    (multiple-value-bind (value status)
        (han.args:get-arg "msg" result)
      (check-equal value "hello,alice!")
      (check-equal status :default))))

(deftest test-query-default-concat-multi-query ()
  (let* ((specs (make-test-specs
                 "db=nt"
                 "query=sample.fa"
                 "cmd=--db @{db} --query @{query}"))
         (result (bind-test specs "taf-demo")))
    (multiple-value-bind (value status)
        (han.args:get-arg "cmd" result)
      (check-equal value "--db nt --query sample.fa")
      (check-equal status :default))))

(deftest test-query-default-concat-with-input-reference ()
  (let* ((specs (make-test-specs
                 "(--/-t)threads"
                 "cpus=-@{threads}"))
         (result (bind-test specs "taf-demo" "--threads" "16")))
    (multiple-value-bind (value status)
        (han.args:get-arg "cpus" result)
      (check-equal value "-16")
      ;; 当前设计下，表达式求值整体按 default 处理
      (check-equal status :default))))

(deftest test-query-default-concat-chain ()
  (let* ((specs (make-test-specs
                 "name=alice"
                 "hello=hello, @{name}"
                 "msg=@{hello}!"))
         (result (bind-test specs "taf-demo")))
    (multiple-value-bind (value status)
        (han.args:get-arg "msg" result)
      (check-equal value "hello, alice!")
      (check-equal status :default))))

(deftest test-query-default-concat-cyclic ()
  (let* ((specs (make-test-specs
                 "a=hello @{b}"
                 "b=world @{a}"))
         (result (bind-test specs "taf-demo")))
    (check-equal
     (signal-error-p
      (lambda ()
        (han.args:get-arg "a" result)))
     t)))

;;;; ------------------------------------------------------------
;;;; undefined input diagnostics
;;;; ------------------------------------------------------------

(deftest test-undefined-option-warning ()
  (let* ((specs (make-test-specs "(--/-t)threads=4"))
         (result (bind-test specs "taf-demo" "--unknown" "123")))
    (check-equal
     (not (null (han.args:args-result-diagnostics result)))
     t)))

(deftest test-undefined-slot-warning ()
  (let* ((specs (make-test-specs))
         (result (bind-test specs "taf-demo" "@unknown:" "--x" "1")))
    (check-equal
     (not (null (han.args:args-result-diagnostics result)))
     t)))

;;;; ============================================================
;;;; han.args diagnostic-code tests
;;;; ============================================================

(deftest test-han-args-bind-missing-required-code ()
  (let* ((spec (han.args:parse-args-spec
                (list (han.args:parse-arg-spec "!(--/-i)input"))))
         (input (han.args:parse-args-input '("demo")))
         (result (han.args:bind-args spec input))
         (diagnostics (han.args:args-result-diagnostics result)))
    (check-equal
     (%han-diagnostic-code-exists-p diagnostics :error :missing-required)
     t)))

(deftest test-han-args-bind-conflict-code ()
  (let* ((spec (han.args:parse-args-spec
                (list (han.args:parse-arg-spec "(--/-t)threads"))))
         (input (han.args:parse-args-input
                 '("demo" "--threads" "8" "-t" "16")))
         (result (han.args:bind-args spec input))
         (diagnostics (han.args:args-result-diagnostics result)))
    (check-equal
     (%han-diagnostic-code-exists-p diagnostics :error :conflict)
     t)))

(deftest test-han-args-bind-missing-option-value-code ()
  (let* ((spec (han.args:parse-args-spec
                (list (han.args:parse-arg-spec "(--/-i)input"))))
         (input (han.args:parse-args-input
                 '("demo" "--input")))
         (result (han.args:bind-args spec input))
         (diagnostics (han.args:args-result-diagnostics result)))
    (check-equal
     (%han-diagnostic-code-exists-p diagnostics :error :missing-option-value)
     t)))

(deftest test-han-args-bind-undefined-option-code ()
  (let* ((spec (han.args:parse-args-spec
                (list (han.args:parse-arg-spec "(--/-i)input"))))
         (input (han.args:parse-args-input
                 '("demo" "--xxx" "1")))
         (result (han.args:bind-args spec input))
         (diagnostics (han.args:args-result-diagnostics result)))
    (check-equal
     (%han-diagnostic-code-exists-p diagnostics :warning :undefined-option)
     t)))

(deftest test-han-args-bind-unused-positional-code ()
  (let* ((spec (han.args:parse-args-spec
                (list (han.args:parse-arg-spec "$0"))))
         (input (han.args:parse-args-input
                 '("demo" "a.txt" "b.txt")))
         (result (han.args:bind-args spec input))
         (diagnostics (han.args:args-result-diagnostics result)))
    (check-equal
     (%han-diagnostic-code-exists-p diagnostics :warning :unused-option)
     t)))

(deftest test-bind-option-value-stops-at-slot-boundary ()
  (let* ((specs (make-test-specs "(--/-o)output=fallback" "(@:)run" "$1"))
         (result (bind-test specs "demo" "-o" "@run:" "--output=inner" "x" "@:" "tail"))
         (diagnostics (han.args:args-result-diagnostics result))
         (block (han.args:get-arg "run" result)))
    (check-equal '("fallback" :default) (multiple-value-list (han.args:get-arg "output" result)))
    (check-equal '("tail" :input) (multiple-value-list (han.args:get-arg 1 result)))
    (check-equal '("--output=inner" "x") (mapcar #'han.args:arg-token-text block))
    (check-equal '(2 3) (mapcar #'han.args:arg-token-position block))
    (check-equal '(:missing-option-value) (mapcar #'han.args:arg-diagnostic-code diagnostics))
    (check-equal 0 (han.args:arg-diagnostic-position (first diagnostics)))))

(deftest test-bind-explicit-empty-block-and-repeated-block ()
  (let* ((specs (make-test-specs "!(@:)run"))
         (empty (bind-test specs "demo" "@run:"))
         (twice (bind-test specs "demo" "@run:" "@:" "@run:" "second")))
    (check-equal '(nil :input) (multiple-value-list (han.args:get-arg "run" empty)))
    (check-equal nil (han.args:args-result-diagnostics empty))
    (check-equal '(nil :conflict) (multiple-value-list (han.args:get-arg "run" twice)))
    (check-equal '(:conflict)
                 (mapcar #'han.args:arg-diagnostic-code (han.args:args-result-diagnostics twice)))))

(deftest test-positional-declaration-order-and-gaps ()
  (check-error (simple-error) (make-test-specs "$0" "$2"))
  (check-error (simple-error) (make-test-specs "$2" "$3"))
  (let ((result (bind-test (make-test-specs "$2" "$0" "$1") "demo" "a" "b" "c")))
    (check-equal '("a" "b" "c")
                 (loop for position from 0 to 2 collect (han.args:get-arg position result)))
    (check-equal nil (han.args:args-result-diagnostics result))))

(deftest test-builtins-override-a-query-for-one-bind ()
  (let* ((specs (make-test-specs "(--)name" "alias=@name"))
         (input (make-test-input "demo" "--name=local"))
         (table (make-hash-table :test #'equalp)))
    (setf (gethash "name" table)
          (han.args:make-arg-binding :name "name" :value nil :status :input))
    (let ((custom (han.args:bind-args specs input table))
          (plain (han.args:bind-args specs input)))
      (check-equal '(nil :input) (multiple-value-list (han.args:get-arg "alias" custom)))
      (check-equal '("local" :input) (multiple-value-list (han.args:get-arg "alias" plain)))
      (check-equal "local" (han.args:arg-binding-value
                            (gethash "name" (han.args:args-result-bindings custom)))))))

;;;; Declaration identity, required references and stable diagnostics

(deftest test-han-args-merge-default-literal-case ()
  (dolist (pair '(("q=In/A" "q=in/a")
                  ("q=@x.TXT" "q=@X.txt")
                  ("q=@x" "q=@y")
                  ("q=@x" "q=@x.txt")
                  ("q=@{x}.txt" "q=@{x}.txt@{y}")))
    (check-error (simple-error) (apply #'make-test-specs pair))
    (check-error (simple-error) (apply #'make-test-specs (reverse pair))))
  (check-true (han.args:arg-key-equal "Q" "q"))
  (check-equal "In/A" (han.args:get-arg
                       "q" (bind-test (make-test-specs "Q=In/A" "q=In/A") "demo"))))

(deftest test-han-args-merge-equivalent-references ()
  (let* ((specs (make-test-specs "(--)q=@x" "(--Q)Q=@{X}" "q=@x" "x=In/A"
                                 "report=@{q}.txt" "report=@Q.txt"))
         (table (han.args:args-spec-args-table specs))
         (result (bind-test specs "demo")))
    (check-equal 3 (hash-table-count table))
    (check-equal '(:query "x") (han.args:arg-spec-default (gethash "q" table)))
    (check-equal '(:concat (:query "q") ".txt")
                 (han.args:arg-spec-default (gethash "report" table)))
    (check-equal '("In/A.txt" :default)
                 (multiple-value-list (han.args:get-arg "report" result)))))

(deftest test-han-args-merged-builtin-spellings ()
  (let ((input (make-test-input "demo"))
        (value (han.args:make-arg-binding :name "input" :value "given" :status :input)))
    (dolist (pair '(("!(--)q=@input" "!(--)q=@INPUT")
                    ("q=before-@{input}.txt" "q=before-@{INPUT}.txt")
                    ("q=@x/@input" "q=@X/@INPUT")
                    ("!(--)input" "!(--)INPUT")))
      (dolist (order (list pair (reverse pair)))
        (let ((specs (apply #'make-test-specs (append order '("(--)input"))))
              (table (make-hash-table :test #'equal)))
          ;; A single hit or distinct records would make the first spelling win.
          (setf (gethash "input" table) value)
          (check-error (simple-error) (han.args:bind-args specs input table))
          (setf (gethash "INPUT" table)
                (han.args:make-arg-binding :name "INPUT" :value "other" :status :input))
          (check-error (simple-error) (han.args:bind-args specs input table))
          (check-equal 2 (hash-table-count table))
          (check-true (eq value (gethash "input" table))))))))

(deftest test-han-args-merged-builtin-agreement ()
  (let ((input (make-test-input "demo"))
        (value (han.args:make-arg-binding :name "input" :value "given" :status :input)))
    (dolist (order '(("!(--)q=@input" "!(--)q=@INPUT")
                     ("!(--)q=@INPUT" "!(--)q=@input")))
      (let ((specs (apply #'make-test-specs
                          (append order '("(--)input" "path=@input.txt" "path=@INPUT.txt")))))
        (dolist (test '(equal equalp))
          (let* ((table (make-hash-table :test test))
                 (missing (han.args:bind-args specs input table)))
            (check-equal '(:missing-required)
                         (mapcar #'han.args:arg-diagnostic-code
                                 (han.args:args-result-diagnostics missing)))
            (setf (gethash "input" table) value)
            (when (eq test 'equal) (setf (gethash "INPUT" table) value))
            (let ((result (han.args:bind-args specs input table)))
              (check-true (eq table (han.args:args-result-builtin-bindings result)))
              (check-equal nil (han.args:args-result-diagnostics result))
              (check-equal '("given" :input) (multiple-value-list (han.args:get-arg "q" result)))
              (check-equal '("given.txt" :default)
                           (multiple-value-list (han.args:get-arg "path" result))))))))))

(deftest test-han-args-distinct-builtin-spellings ()
  ;; Distinct references in different defaults are not a merge.
  (let ((specs (make-test-specs "a=@input" "b=@INPUT" "b=@{INPUT}" "(--)input"))
        (table (make-hash-table :test #'equal)))
    (dolist (name '("input" "INPUT"))
      (setf (gethash name table)
            (han.args:make-arg-binding :name name :value name :status :input)))
    (let ((result (han.args:bind-args specs (make-test-input "demo") table)))
      (check-equal "input" (han.args:get-arg "a" result))
      (check-equal "INPUT" (han.args:get-arg "b" result)))))

(deftest test-han-args-merged-spellings-spec-reuse ()
  (let ((specs (make-test-specs "(--)q" "q=@input" "q=@INPUT" "q=@input"))
        (table (make-hash-table :test #'equal))
        (input (make-test-input "demo" "--q=local")))
    (setf (gethash "input" table)
          (han.args:make-arg-binding :name "input" :value "given" :status :input))
    ;; Validate the schema and table independently of this invocation's argv.
    (check-error (simple-error) (han.args:bind-args specs input table))
    (check-equal "local" (han.args:get-arg "q" (han.args:bind-args specs input)))
    ;; Removing the merged record also retires its spelling constraints.
    (setf (gethash "q" (han.args:args-spec-args-table specs))
          (han.args:parse-arg-spec "(--)q=@input"))
    (check-equal "given"
                 (han.args:get-arg "q" (han.args:bind-args specs (make-test-input "demo") table)))))

(deftest test-han-args-required-query-follows-final-status ()
  (let* ((specs (make-test-specs "!(--)q=@alias" "alias=@x" "(--)x"))
         (result (bind-test specs "demo"))
         (diagnostics (han.args:args-result-diagnostics result)))
    (check-equal '(:missing-required) (mapcar #'han.args:arg-diagnostic-code diagnostics))
    (check-equal :error (han.args:arg-diagnostic-kind (first diagnostics)))
    (check-equal "Required argument q is missing."
                 (han.args:arg-diagnostic-message (first diagnostics)))
    (check-equal '(nil :missing) (multiple-value-list (han.args:get-arg "q" result)))
    (let ((binding (gethash "q" (han.args:args-result-bindings result))))
      (check-equal '(:query "alias") (han.args:arg-binding-value binding))
      (check-equal :default (han.args:arg-binding-status binding)))
    (dolist (option '("--q=" "--x="))
      (let ((overridden (bind-test specs "demo" option)))
        (check-equal nil (han.args:args-result-diagnostics overridden))
        (check-equal '("" :input) (multiple-value-list (han.args:get-arg "q" overridden)))))))

(deftest test-han-args-required-query-block-and-builtins ()
  (let* ((specs (make-test-specs "!(--)q=@x" "(@:)x"))
         (plain (bind-test specs "demo"))
         (empty (bind-test specs "demo" "@x:"))
         (builtins (make-hash-table :test #'equalp)))
    (check-equal '(:missing-required)
                 (mapcar #'han.args:arg-diagnostic-code (han.args:args-result-diagnostics plain)))
    (check-equal nil (han.args:args-result-diagnostics empty))
    (check-equal '(nil :input) (multiple-value-list (han.args:get-arg "q" empty)))
    (dolist (name '("q" "x"))
      (clrhash builtins)
      (setf (gethash name builtins)
            (han.args:make-arg-binding :name name :value nil :status :input))
      (let ((result (han.args:bind-args specs (make-test-input "demo") builtins)))
        (check-equal nil (han.args:args-result-diagnostics result))
        (check-equal '(nil :input) (multiple-value-list (han.args:get-arg "q" result)))))))

(deftest test-han-args-required-block-reference ()
  (let* ((specs (make-test-specs "!(@:)items=@source" "(@:)source"))
         (missing (bind-test specs "demo"))
         (empty (bind-test specs "demo" "@source:")))
    (check-equal '("Required block argument items is missing.")
                 (mapcar #'han.args:arg-diagnostic-message
                         (han.args:args-result-diagnostics missing)))
    (check-equal nil (han.args:args-result-diagnostics empty))
    (check-equal '(nil :input) (multiple-value-list (han.args:get-arg "items" empty)))))

(deftest test-han-args-required-query-retains-conflicts ()
  (let* ((specs (make-test-specs "!(--)q=@x" "(--)x" "!(--)other"))
         (result (bind-test specs "demo" "--x=A" "--x=B")))
    (check-equal '(nil :conflict) (multiple-value-list (han.args:get-arg "q" result)))
    (check-equal '(:conflict :missing-required)
                 (mapcar #'han.args:arg-diagnostic-code
                         (han.args:args-result-diagnostics result)))))

(deftest test-han-args-required-query-preserves-laziness ()
  (let* ((specs (make-test-specs "!(--)a=@b" "b=@A" "!(--)q=@x.txt" "(--)x"
                                 "unknown=@absent" "nested=@{a}.txt"))
         (result (bind-test specs "demo")))
    (check-equal nil (han.args:args-result-diagnostics result))
    (check-equal '(nil nil) (multiple-value-list (han.args:get-arg "unknown" result)))
    (check-equal '(".txt" :default) (multiple-value-list (han.args:get-arg "q" result)))
    (check-error (simple-error) (han.args:get-arg "a" result))
    (check-error (simple-error) (han.args:get-arg "nested" result))))

(deftest test-han-args-missing-in-first-declaration-order ()
  (let* ((specs (make-test-specs "!(--)input" "!(--)out=@maybe" "!(--)mode"
                                 "!(--)x" "(--)maybe" "!(--)z" "INPUT"))
         (result (bind-test specs "demo")))
    (check-equal (loop for name in '("input" "out" "mode" "x" "z")
                       collect (format nil "Required argument ~A is missing." name))
                 (mapcar #'han.args:arg-diagnostic-message
                         (han.args:args-result-diagnostics result)))))

(deftest test-han-args-explicit-table-order ()
  (let* ((table (make-hash-table :test #'equalp))
         (specs (han.args:make-args-spec :command "demo" :args-table table)))
    (dolist (declaration '("!(--)z" "$1" "!(--)a" "$0"))
      (let ((spec (han.args:parse-arg-spec declaration)))
        (setf (gethash (han.args:arg-spec-name spec) table) spec)))
    (check-equal '("Required positional argument $0 is missing."
                   "Required positional argument $1 is missing."
                   "Required argument a is missing."
                   "Required argument z is missing.")
                 (mapcar #'han.args:arg-diagnostic-message
                         (han.args:args-result-diagnostics (bind-test specs "demo"))))))

(deftest test-han-args-diagnostics-stage-and-token-order ()
  (let* ((input (make-test-input "demo" "--" "-" "p" "--x=A" "--x=B" "--unknown" "--y"))
         (specs (make-test-specs "!(--)q" "(--)y" "(--)x"))
         (expected '((nil 0) (nil 1) (:unused-option 0) (:unused-option 1)
                     (:unused-option 2) (:conflict 3) (:undefined-option 5)
                     (:missing-option-value 6) (:missing-required nil))))
    (dotimes (iteration 2)
      (let ((result (han.args:bind-args specs input)))
        (check-equal expected
                     (loop for d in (han.args:args-result-diagnostics result)
                           collect (list (han.args:arg-diagnostic-code d)
                                         (han.args:arg-diagnostic-position d))))))
    (check-equal '(0 1) (mapcar #'han.args:arg-diagnostic-position
                                (han.args:args-input-diagnostics input)))))

(deftest test-han-args-integer-position-independent-of-printer ()
  (let* ((specs (apply #'make-test-specs (loop for i from 0 to 10 collect (format nil "$~D" i))))
         (result (apply #'bind-test specs "demo" (loop for i from 0 to 10 collect (format nil "~D" i)))))
    (let ((*print-base* 16) (*print-radix* t))
      (dolist (n '(0 1 10))
        (check-equal (list (format nil "~D" n) :input)
                     (multiple-value-list (han.args:get-arg n result))))
      (check-equal '(nil nil) (multiple-value-list (han.args:get-arg -1 result))))
    (check-error (simple-error) (make-test-specs "$-1"))))

(deftest test-han-args-lexer-splits-only-first-equals ()
  (let* ((name (make-string 65536 :initial-element #\a))
         (text (concatenate 'string "--" name "=left=right"))
         (token (aref (han.args:args-input-tokens (make-test-input "demo" text)) 0)))
    (check-equal name (han.args:arg-token-value token))
    (check-equal "left=right" (han.args:arg-token-extra token))))
