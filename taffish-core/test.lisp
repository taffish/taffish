(in-package :han.test)

;;;; ============================================================
;;;; taffish.core tests
;;;; ============================================================

(defun %taffish-signal-error-p (thunk)
  (handler-case
      (progn
        (funcall thunk)
        nil)
    (error () t)))

(defun %taf-token-values (line)
  (mapcar #'taffish.core:taf-token-value
          (taffish.core:taf-line-tokens line)))

(defun %taf-token-kinds (line)
  (mapcar #'taffish.core:taf-token-kind
          (taffish.core:taf-line-tokens line)))

(defun %taf-first-token-value (line)
  (taffish.core:taf-token-value
   (car (taffish.core:taf-line-tokens line))))

(defun %taf-block-head (block)
  (car block))

(defun %taf-block-head-value (block)
  (%taf-first-token-value (%taf-block-head block)))

(defun %taf-program-arg (program name)
  (gethash name
           (han.args:args-spec-args-table
            (taffish.core:taf-program-args-spec program))))

(defun %string-contains-p (string substring)
  (and (stringp string)
       (stringp substring)
       (not (null (search substring string :test #'char=)))))

(defun %line-containing (string substring)
  (with-input-from-string (in string)
    (loop for line = (read-line in nil nil)
          while line
          when (%string-contains-p line substring)
            return line)))

(defun %default-test-context (&optional container-config argv)
  (append
   `((:cmd . "taf-app-xxx")
     (:user . "alice")
     (:homedir . "/home/alice")
     (:workdir . "/home/alice/Desktop")
     ,@(when argv
         `((:argv . ,argv))))
   (when container-config
     (list (cons :container container-config)))))

(defun %default-test-input-args ()
  (list "my-cmd"
        "--name=alice"
        "-c" "blastp"
        "-of" "1"))

(defun %taffish-bind-signal-error-p (code input-args &optional context)
  (%taffish-signal-error-p
   (lambda ()
     (let ((program (taffish.core:parse-taf code)))
       (taffish.core:bind-taf program input-args context)))))

;;;; ------------------------------------------------------------
;;;; lexer
;;;; ------------------------------------------------------------

(deftest test-taffish-lexer-line-kinds-basic ()
  (let* ((code (format nil "ARGS~%# comment~%<docker:test>~%echo ::name::~%"))
         (lines (taffish.core:lex-taf code)))
    (check-equal (length lines) 4)

    (check-equal (taffish.core:taf-line-kind (first lines)) :tag)
    (check-equal (taffish.core:taf-line-subkind (first lines)) :args)

    (check-equal (taffish.core:taf-line-kind (second lines)) :comment)
    (check-equal (taffish.core:taf-line-subkind (second lines)) nil)

    (check-equal (taffish.core:taf-line-kind (third lines)) :tag)
    (check-equal (taffish.core:taf-line-subkind (third lines)) :subtag)
    (check-equal (%taf-first-token-value (third lines)) "docker:test")

    (check-equal (taffish.core:taf-line-kind (fourth lines)) :code)
    (check-equal (%taf-token-kinds (fourth lines)) '(:text :arg))
    (check-equal (%taf-token-values (fourth lines))
                 '("echo " "name"))))

(deftest test-taffish-lexer-newline-variants ()
  (let ((lf-lines   (taffish.core:lex-taf "a
b
c"))
        (crlf-lines (taffish.core:lex-taf (format nil "a~C~Cb~C~Cc"
                                                  #\Return #\Newline
                                                  #\Return #\Newline)))
        (cr-lines   (taffish.core:lex-taf (format nil "a~Cb~Cc"
                                                  #\Return
                                                  #\Return))))
    (check-equal (length lf-lines) 3)
    (check-equal (length crlf-lines) 3)
    (check-equal (length cr-lines) 3)

    (check-equal (mapcar #'taffish.core:taf-line-raw-string lf-lines)
                 '("a" "b" "c"))
    (check-equal (mapcar #'taffish.core:taf-line-raw-string crlf-lines)
                 '("a" "b" "c"))
    (check-equal (mapcar #'taffish.core:taf-line-raw-string cr-lines)
                 '("a" "b" "c"))))

(deftest test-taffish-lexer-code-arg-split ()
  (let* ((lines (taffish.core:lex-taf "echo ::name:: world ::x::"))
         (line (first lines)))
    (check-equal (taffish.core:taf-line-kind line) :code)
    (check-equal (%taf-token-kinds line)
                 '(:text :arg :text :arg))
    (check-equal (%taf-token-values line)
                 '("echo " "name" " world " "x"))))

(deftest test-taffish-lexer-subtag-arg-split ()
  (let* ((lines (taffish.core:lex-taf "<docker::image::>"))
         (line (first lines)))
    (check-equal (taffish.core:taf-line-kind line) :tag)
    (check-equal (taffish.core:taf-line-subkind line) :subtag)
    (check-equal (%taf-token-kinds line)
                 '(:text :arg))
    (check-equal (%taf-token-values line)
                 '("docker" "image"))))

(deftest test-taffish-lexer-escape-arg-marker ()
  (let* ((lines (taffish.core:lex-taf "echo :\\:name:\\:"))
         (line (first lines))
         (token (first (taffish.core:taf-line-tokens line))))
    (check-equal (taffish.core:taf-line-kind line) :code)
    (check-equal (length (taffish.core:taf-line-tokens line)) 1)
    (check-equal (taffish.core:taf-token-kind token) :text)
    (check-equal (taffish.core:taf-token-value token) "echo ::name::")))

(deftest test-taffish-lexer-escape-comment ()
  (let* ((lines (taffish.core:lex-taf "\\# hello"))
         (line (first lines))
         (token (first (taffish.core:taf-line-tokens line))))
    (check-equal (taffish.core:taf-line-kind line) :code)
    (check-equal (taffish.core:taf-token-kind token) :text)
    (check-equal (taffish.core:taf-token-value token) "# hello")))

(deftest test-taffish-lexer-escape-subtag ()
  (let* ((lines (taffish.core:lex-taf "\\<docker:test>"))
         (line (first lines))
         (token (first (taffish.core:taf-line-tokens line))))
    (check-equal (taffish.core:taf-line-kind line) :code)
    (check-equal (taffish.core:taf-token-kind token) :text)
    (check-equal (taffish.core:taf-token-value token) "<docker:test>")))

(deftest test-taffish-lexer-preserve-at-backslash ()
  (let* ((lines (taffish.core:lex-taf "echo \\@name"))
         (line (first lines))
         (token (first (taffish.core:taf-line-tokens line))))
    (check-equal (taffish.core:taf-line-kind line) :code)
    ;; @ is not TAF syntax, so \@ is preserved for han.args/default parser.
    (check-equal (taffish.core:taf-token-value token) "echo \\@name")))

(deftest test-taffish-lexer-preserve-normal-backslash ()
  (let* ((lines (taffish.core:lex-taf "echo a\\b"))
         (line (first lines))
         (token (first (taffish.core:taf-line-tokens line))))
    (check-equal (taffish.core:taf-line-kind line) :code)
    (check-equal (taffish.core:taf-token-value token) "echo a\\b")))

(deftest test-taffish-lexer-unclosed-arg-error ()
  (check-equal
   (%taffish-signal-error-p
    (lambda ()
      (taffish.core:lex-taf "echo ::name")))
   t))

;;;; ------------------------------------------------------------
;;;; parser
;;;; ------------------------------------------------------------

(deftest test-taffish-parser-empty-file-error ()
  (check-equal
   (%taffish-signal-error-p
    (lambda ()
      (taffish.core:parse-taf "")))
   t))

(deftest test-taffish-parser-naked-code-auto-run-taffish ()
  (let* ((program (taffish.core:parse-taf "echo hello"))
         (body (taffish.core:taf-program-body program))
         (block (first body))
         (head (%taf-block-head block))
         (code-line (second block)))
    (check-equal (taffish.core:taf-program-p program) t)
    (check-equal (length body) 1)

    ;; Auto inserted <taffish>
    (check-equal (taffish.core:taf-line-kind head) :tag)
    (check-equal (taffish.core:taf-line-subkind head) :subtag)
    (check-equal (%taf-block-head-value block) "taffish")

    ;; Original code preserved.
    (check-equal (taffish.core:taf-line-kind code-line) :code)
    (check-equal (%taf-token-values code-line) '("echo hello"))))

(deftest test-taffish-parser-leading-subtag-auto-run ()
  (let* ((program (taffish.core:parse-taf
                   (format nil "<docker:test>~%echo hello")))
         (body (taffish.core:taf-program-body program))
         (block (first body)))
    (check-equal (length body) 1)
    (check-equal (%taf-block-head-value block) "docker:test")
    (check-equal (%taf-token-values (second block))
                 '("echo hello"))))

(deftest test-taffish-parser-explicit-args-and-run ()
  (let* ((code (format nil
                       "ARGS~%<!(--/-i)input>~%RUN~%<taffish>~%cat ::input::~%"))
         (program (taffish.core:parse-taf code))
         (input-arg (%taf-program-arg program "input"))
         (body (taffish.core:taf-program-body program)))
    (check-equal (han.args:arg-spec-name input-arg) "input")
    (check-equal (han.args:arg-spec-long-entry input-arg) "--input")
    (check-equal (han.args:arg-spec-short-entry input-arg) "-i")
    (check-equal (han.args:arg-spec-required input-arg) t)

    (check-equal (length body) 1)
    (check-equal (%taf-block-head-value (first body)) "taffish")))

(deftest test-taffish-parser-builtin-args-allowed ()
  (let ((program
          (taffish.core:parse-taf
           (format nil "RUN~%<taffish>~%echo ::*USER*:: ::*WORKDIR*::~%"))))
    (check-equal (taffish.core:taf-program-p program) t)))

(deftest test-taffish-parser-args-empty-subtag-allowed ()
  (let* ((code (format nil
                       "ARGS~%<!(--/-i)input>~%RUN~%<taffish>~%cat ::input::~%"))
         (program (taffish.core:parse-taf code))
         (input-arg (%taf-program-arg program "input")))
    (check-equal (han.args:arg-spec-name input-arg) "input")
    (check-equal (han.args:arg-spec-default input-arg) nil)))

(deftest test-taffish-parser-args-block-default-with-inline-args ()
  (let* ((code (format nil
                       "ARGS~%<(@:)blast-step>~%  --cmd ::!(--/-)cmd::~%  --outfmt ::(--/-of)outfmt=6::~%RUN~%<taffish>~%echo ::(@:)blast-step::~%"))
         (program (taffish.core:parse-taf code))
         (blast-step (%taf-program-arg program "blast-step"))
         (cmd (%taf-program-arg program "cmd"))
         (outfmt (%taf-program-arg program "outfmt")))
    ;; ARGS subtag produces block arg.
    (check-equal (han.args:arg-spec-arity blast-step) :block)
    (check-equal (han.args:arg-spec-slot-entry blast-step) "@blast-step:")
    (check-equal (not (null (han.args:arg-spec-default blast-step))) t)

    ;; Inline args inside ARGS default are also extracted.
    (check-equal (han.args:arg-spec-name cmd) "cmd")
    (check-equal (han.args:arg-spec-long-entry cmd) "--cmd")
    (check-equal (han.args:arg-spec-short-entry cmd) "-c")
    (check-equal (han.args:arg-spec-required cmd) t)

    (check-equal (han.args:arg-spec-name outfmt) "outfmt")
    (check-equal (han.args:arg-spec-long-entry outfmt) "--outfmt")
    (check-equal (han.args:arg-spec-short-entry outfmt) "-of")
    (check-equal (han.args:arg-spec-default outfmt) "6")))

(deftest test-taffish-parser-args-block-preserves-escaped-at-for-han-args ()
  (let* ((code (format nil
                       "ARGS~%<message>~%  echo \\@name~%RUN~%<taffish>~%echo ::message::~%"))
         (program (taffish.core:parse-taf code))
         (message (%taf-program-arg program "message")))
    ;; \@ is not consumed by TAF lexer. It is preserved for han.args,
    ;; so han.args should keep it as literal @name instead of query name.
    (check-equal (han.args:arg-spec-default message) "echo @name")))

(deftest test-taffish-parser-args-block-at-query-default ()
  (let* ((code (format nil
                       "ARGS~%<name>~%  alice~%<message>~%  hello, @name~%RUN~%<taffish>~%echo ::message::~%"))
         (program (taffish.core:parse-taf code))
         (message (%taf-program-arg program "message")))
    (check-equal (han.args:arg-spec-default message)
                 '(:concat "hello, " (:query "name")))))

(deftest test-taffish-parser-args-subtag-head-arg-token-error ()
  (let ((code (format nil
                      "ARGS~%<message::name::>~%  hello~%RUN~%<taffish>~%echo hello~%")))
    (check-equal
     (%taffish-signal-error-p
      (lambda ()
        (taffish.core:parse-taf code)))
     t)))

(deftest test-taffish-parser-args-after-run-error ()
  (let ((code (format nil
                      "RUN~%<taffish>~%echo hello~%ARGS~%<name>~%")))
    (check-equal
     (%taffish-signal-error-p
      (lambda ()
        (taffish.core:parse-taf code)))
     t)))

(deftest test-taffish-parser-duplicate-args-error ()
  (let ((code (format nil
                      "ARGS~%<name>~%  alice~%ARGS~%<other>~%  bob~%RUN~%<taffish>~%echo hello~%")))
    (check-equal
     (%taffish-signal-error-p
      (lambda ()
        (taffish.core:parse-taf code)))
     t)))

(deftest test-taffish-parser-duplicate-run-error ()
  (let ((code (format nil
                      "RUN~%<taffish>~%echo hello~%RUN~%<other>~%echo world~%")))
    (check-equal
     (%taffish-signal-error-p
      (lambda ()
        (taffish.core:parse-taf code)))
     t)))

(deftest test-taffish-parser-missing-run-error ()
  (let ((code (format nil
                      "ARGS~%<name>~%  alice~%")))
    (check-equal
     (%taffish-signal-error-p
      (lambda ()
        (taffish.core:parse-taf code)))
     t)))

(deftest test-taffish-parser-code-before-subtag-error ()
  (let ((code (format nil
                      "RUN~%echo hello~%")))
    (check-equal
     (%taffish-signal-error-p
      (lambda ()
        (taffish.core:parse-taf code)))
     t)))

(deftest test-taffish-parser-empty-run-subtag-error ()
  (let ((code (format nil
                      "RUN~%<taffish>~%")))
    (check-equal
     (%taffish-signal-error-p
      (lambda ()
        (taffish.core:parse-taf code)))
     t)))

(deftest test-taffish-parser-dead-arg-error ()
  (let ((code (format nil
                      "RUN~%<taffish>~%echo ::name::~%")))
    (check-equal
     (%taffish-signal-error-p
      (lambda ()
        (taffish.core:parse-taf code)))
     t)))

(deftest test-taffish-parser-escaped-arg-marker-no-dead-arg ()
  (let* ((program (taffish.core:parse-taf "echo :\\:name:\\:"))
         (body (taffish.core:taf-program-body program))
         (line (second (first body))))
    (check-equal (%taf-token-kinds line) '(:text))
    (check-equal (%taf-token-values line) '("echo ::name::"))))

;;;; ------------------------------------------------------------
;;;; input
;;;; ------------------------------------------------------------

(deftest test-taffish-normalize-input-args-basic ()
  (let* ((input (taffish.core:normalize-input-args
                 '("--name" "alice")))
         (tokens (han.args:args-input-tokens input)))
    (check-equal (han.args:args-input-raw-cmd input) "taffish")
    (check-equal (han.args:args-input-raw-argv input)
                 '("--name" "alice"))
    (check-equal (length tokens) 2)
    (check-equal (han.args:arg-token-kind (aref tokens 0)) :long-option)
    (check-equal (han.args:arg-token-value (aref tokens 0)) "name")
    (check-equal (han.args:arg-token-kind (aref tokens 1)) :value)
    (check-equal (han.args:arg-token-value (aref tokens 1)) "alice")))

(deftest test-taffish-normalize-input-args-error ()
  (check-equal
   (%taffish-signal-error-p
    (lambda ()
      (taffish.core:normalize-input-args "not-a-list")))
   t))

(deftest test-taffish-normalize-input-context-basic ()
  (let ((context
          (taffish.core:normalize-input-context
           '((:workdir . "/tmp/work")
             (:loaddir . "/tmp/load")
             (:user . "alice")
             (:argv . ("taf-demo" "--x" "1"))
             (:cmd . "taf-demo")
             (:cpus . 8)))))
    (check-equal (taffish.core:taf-context-workdir context) "/tmp/work")
    (check-equal (taffish.core:taf-context-loaddir context) "/tmp/load")
    (check-equal (taffish.core:taf-context-user context) "alice")
    (check-equal (taffish.core:taf-context-argv context)
                 '("taf-demo" "--x" "1"))
    (check-equal (taffish.core:taf-context-cmd context) "taf-demo")
    (check-equal (taffish.core:taf-context-cpus context) 8)
    (check-equal (taffish.core:taf-context-extras context) nil)))

(deftest test-taffish-normalize-input-context-empty ()
  (let ((context (taffish.core:normalize-input-context nil)))
    (check-equal (taffish.core:taf-context-workdir context) nil)
    (check-equal (taffish.core:taf-context-loaddir context) nil)
    (check-equal (taffish.core:taf-context-user context) nil)
    (check-equal (taffish.core:taf-context-argv context) nil)
    (check-equal (taffish.core:taf-context-cmd context) nil)
    (check-equal (taffish.core:taf-context-cpus context) nil)
    (check-equal (taffish.core:taf-context-extras context) nil)))

(deftest test-taffish-normalize-input-context-extras ()
  (let ((context
          (taffish.core:normalize-input-context
           '((:workdir . "/tmp/work")
             (:backend . :docker)
             (:dry-run . t)))))
    (check-equal (taffish.core:taf-context-workdir context) "/tmp/work")
    (check-equal (taffish.core:taf-context-extras context)
                 '((:backend . :docker)
                   (:dry-run . t)))))

(deftest test-taffish-normalize-input-context-error-not-list ()
  (check-equal
   (%taffish-signal-error-p
    (lambda ()
      (taffish.core:normalize-input-context "not-a-context")))
   t))

(deftest test-taffish-normalize-input-context-error-bad-item ()
  (check-equal
   (%taffish-signal-error-p
    (lambda ()
      (taffish.core:normalize-input-context
       '((:workdir . "/tmp")
         :bad-item))))
   t))

;;;; ------------------------------------------------------------
;;;; binder
;;;; ------------------------------------------------------------

(deftest test-taffish-bind-basic-input ()
  (let* ((program (taffish.core:parse-taf
                   (format nil
                           "ARGS~%<!(--/-n)name>~%RUN~%<taffish>~%echo ::name::~%")))
         (result (taffish.core:bind-taf
                  program
                  '("taf-demo" "--name" "alice")))
         (args-result (taffish.core:taf-result-args-result result)))
    (multiple-value-bind (value status)
        (han.args:get-arg "name" args-result)
      (check-equal value "alice")
      (check-equal status :input))
    (check-equal (taffish.core:taf-result-program result) program)
    (check-equal (taffish.core:taf-result-body result)
                 (taffish.core:taf-program-body program))))

(deftest test-taffish-bind-default-value ()
  (let* ((program (taffish.core:parse-taf
                   (format nil
                           "ARGS~%<(--/-n)name>~%  alice~%RUN~%<taffish>~%echo ::name::~%")))
         (result (taffish.core:bind-taf
                  program
                  '("taf-demo")))
         (args-result (taffish.core:taf-result-args-result result)))
    (multiple-value-bind (value status)
        (han.args:get-arg "name" args-result)
      (check-equal value "alice")
      (check-equal status :default))))

(deftest test-taffish-bind-default-expression ()
  (let* ((program (taffish.core:parse-taf
                   (format nil
                           "ARGS~%<(--/-n)name>~%  alice~%<message>~%  hello, @name!~%RUN~%<taffish>~%echo ::message::~%")))
         (result (taffish.core:bind-taf
                  program
                  '("taf-demo")))
         (args-result (taffish.core:taf-result-args-result result)))
    (multiple-value-bind (value status)
        (han.args:get-arg "message" args-result)
      (check-equal value "hello, alice!")
      (check-equal status :default))))

(deftest test-taffish-bind-input-overrides-default ()
  (let* ((program (taffish.core:parse-taf
                   (format nil
                           "ARGS~%<(--/-n)name>~%  default-name~%RUN~%<taffish>~%echo ::name::~%")))
         (result (taffish.core:bind-taf
                  program
                  '("taf-demo" "--name" "input-name")))
         (args-result (taffish.core:taf-result-args-result result)))
    (multiple-value-bind (value status)
        (han.args:get-arg "name" args-result)
      (check-equal value "input-name")
      (check-equal status :input))))

(defun %check-taf-location (source args row column raw fragment)
  (let ((problem (handler-case (taffish.core:taffish-to-shell source args nil)
                   (taffish.core:taffish-error (c) c))))
    (check-equal (taffish.core:taffish-error-line problem) row)
    (check-equal (taffish.core:taffish-error-column problem) column)
    (check-equal (taffish.core:taffish-error-source-string problem) raw)
    (check-equal (%string-contains-p (princ-to-string problem) fragment) t)))

(deftest test-taffish-locations-before-and-after-binding ()
  (%check-taf-location (format nil "RUN~%  <shel::oops>~%echo ok") nil
                       2 8 "  <shel::oops>" "Unclosed arg token")
  (%check-taf-location (format nil "  <shel>~%# comment~%echo ok") nil
                       1 3 "  <shel>" "No emitter matched")
  (%check-taf-location (format nil "<shell>~%echo ::::") nil
                       2 6 "echo ::::" "SPEC-STRING")
  (let ((line "echo ::$1::; [[taf: wrong ::$1:: ]]"))
    (%check-taf-location (format nil "# prelude~%~A" line) '("expanded") 2
                         (1+ (search "[[taf:" line)) line "CMD must start")))

(deftest test-taffish-missing-argument-declaration-order ()
  ;; Han checks declarations before inline occurrences. Empty input is present.
  (let ((source (format nil "ARGS~%  <!(--/-a)alpha>~%<!(-b)beta>~%RUN~%<shell>~%echo ::beta:: ::alpha::")))
    (%check-taf-location source nil 2 3 "  <!(--/-a)alpha>" "alpha is missing")
    (%check-taf-location source '("--alpha" "") 3 1 "<!(-b)beta>" "beta is missing"))
  (%check-taf-location (format nil "echo ::$0:: ::$1::") '("x") 1 13
                       "echo ::$0:: ::$1::" "$1 is missing")
  (%check-taf-location (format nil "<shell>~%echo ::!(@:)step::") nil 2 6
                       "echo ::!(@:)step::" "block argument step"))

(deftest test-taffish-bind-required-missing-error ()
  (let ((program (taffish.core:parse-taf
                  (format nil
                          "ARGS~%<!(--/-i)input>~%RUN~%<taffish>~%cat ::input::~%"))))
    (check-equal
     (%taffish-signal-error-p
      (lambda ()
        (taffish.core:bind-taf program '("taf-demo"))))
     t)))

(deftest test-taffish-bind-conflict-error ()
  (let ((program (taffish.core:parse-taf
                  (format nil
                          "ARGS~%<(--/-t)threads>~%RUN~%<taffish>~%echo ::threads::~%"))))
    (check-equal
     (%taffish-signal-error-p
      (lambda ()
        (taffish.core:bind-taf
         program
         '("taf-demo" "--threads" "8" "-t" "16"))))
     t)))

(deftest test-taffish-bind-context-builtins ()
  (let* ((program (taffish.core:parse-taf
                   (format nil
                           "RUN~%<taffish>~%echo ::*USER*:: ::*HOMEDIR*:: ::*WORKDIR*:: ::*LOADDIR*:: ::*CPUS*::~%")))
         (context '((:user . "alice")
                    (:homedir . "/home/alice")
                    (:workdir . "/tmp/work")
                    (:loaddir . "/tmp/load")
                    (:cpus . 8)
                    (:cmd . "taf-demo")
                    (:argv . ("taf-demo" "--x" "1"))))
         (result (taffish.core:bind-taf
                  program
                  '("taf-demo" "--x" "1")
                  context))
         (args-result (taffish.core:taf-result-args-result result)))
    (multiple-value-bind (value status)
        (han.args:get-arg "*USER*" args-result)
      (check-equal value "alice")
      (check-equal status :input))
    (multiple-value-bind (value status)
        (han.args:get-arg "*HOMEDIR*" args-result)
      (check-equal value "/home/alice")
      (check-equal status :input))
    (multiple-value-bind (value status)
        (han.args:get-arg "*WORKDIR*" args-result)
      (check-equal value "/tmp/work")
      (check-equal status :input))
    (multiple-value-bind (value status)
        (han.args:get-arg "*LOADDIR*" args-result)
      (check-equal value "/tmp/load")
      (check-equal status :input))
    (multiple-value-bind (value status)
        (han.args:get-arg "*CPUS*" args-result)
      (check-equal value "8")
      (check-equal status :input))
    (multiple-value-bind (value status)
        (han.args:get-arg "*ARGV*" args-result)
      (check-equal value "taf-demo --x 1")
      (check-equal status :input))))

(deftest test-taffish-bind-context-object ()
  (let* ((program (taffish.core:parse-taf
                   (format nil
                           "RUN~%<taffish>~%echo ::*USER*::~%")))
         (context (taffish.core:make-taf-context
                   :user "alice"))
         (result (taffish.core:bind-taf
                  program
                  '("taf-demo")
                  context))
         (args-result (taffish.core:taf-result-args-result result)))
    (multiple-value-bind (value status)
        (han.args:get-arg "*USER*" args-result)
      (check-equal value "alice")
      (check-equal status :input))))

(deftest test-taffish-bind-invalid-program-error ()
  (check-equal
   (%taffish-signal-error-p
    (lambda ()
      (taffish.core:bind-taf
       "not-a-program"
       '("taf-demo"))))
   t))

;;;; ------------------------------------------------------------
;;;; taf-app bind / diagnostic tests
;;;; ------------------------------------------------------------

(deftest test-taffish-bind-no-taf-app-missing-required-still-errors ()
  (let ((code (format nil
                      "ARGS~%<!(--/-i)input>~%RUN~%<shell>~%  echo hello~%")))
    ;; 没有 taf-app，缺失 required 必须报错
    (check-equal
     (%taffish-bind-signal-error-p
      code
      '("demo")
      (%default-test-context nil '("blastp" "-db" "nt")))
     t)))

(deftest test-taffish-bind-taf-app-arg-mode-missing-required-still-errors ()
  (let ((code (format nil
                      "ARGS~%<!(--/-i)input>~%RUN~%<taf-app:shell>~%  echo hello~%")))
    ;; taf-app 存在，但 argv 第一个参数是 -- 开头，属于 arg-mode
    ;; 所以 missing-required 仍然必须报错
    (check-equal
     (%taffish-bind-signal-error-p
      code
      '("demo" "--name" "alice")
      (%default-test-context nil '("--name" "alice")))
     t)))

(deftest test-taffish-bind-taf-app-command-mode-ignores-missing-required ()
  (let* ((code (format nil
                       "ARGS~%<!(--/-i)input>~%RUN~%<taf-app:shell>~%  echo hello~%"))
         (program (taffish.core:parse-taf code))
         (result (taffish.core:bind-taf
                  program
                  '("demo" "blastp" "-db" "nt")
                  (%default-test-context nil '("blastp" "-db" "nt")))))
    ;; taf-app + command-mode 下，应忽略 missing-required，不报错
    (check-equal (taffish.core:taf-result-p result) t)))

(deftest test-taffish-bind-taf-app-command-mode-does-not-ignore-conflict ()
  (let ((code (format nil
                      "ARGS~%<(--/-t)threads>~%RUN~%<taf-app:shell>~%  echo hello~%")))
    ;; taf-app + command-mode 只应忽略 missing-required
    ;; conflict 仍然必须报错
    (check-equal
     (%taffish-bind-signal-error-p
      code
      '("demo" "blastp" "--threads" "8" "-t" "16")
      (%default-test-context nil '("blastp" "--threads" "8" "-t" "16")))
     t)))

(deftest test-taffish-bind-taf-app-command-mode-only-ignores-missing-required ()
  (let* ((code (format nil
                       "ARGS~%<!(--/-i)input>~%<(--/-t)threads>~%RUN~%<taf-app:shell>~%  echo hello~%"))
         (program (taffish.core:parse-taf code)))
    ;; 这里既缺 required input，又制造 conflict
    ;; missing-required 应忽略，但 conflict 不应忽略
    (check-equal
     (%taffish-signal-error-p
      (lambda ()
        (taffish.core:bind-taf
         program
         '("demo" "blastp" "--threads" "8" "-t" "16")
         (%default-test-context nil
                                '("blastp" "--threads" "8" "-t" "16")))))
     t)))

;;;; ============================================================
;;;; compiler / emitter integration tests
;;;; ============================================================

(deftest test-taffish-to-shell-shell-tag ()
  (let* ((code (format nil
                       "RUN~%<shell>~%  echo 'name: ::(--/-)name=hermit::'~%  echo 'info: ::(--/-)info=hello, @{name}::'~%"))
         (shell (taffish.core:taffish-to-shell
                 code
                 (%default-test-input-args)
                 (%default-test-context))))
    (check-equal (%string-contains-p shell "echo 'name: alice'") t)
    (check-equal (%string-contains-p shell "echo 'info: hello, alice'") t)
    ;; <shell> should not wrap code into bash heredoc
    (check-equal (%string-contains-p shell "bash <<'EOF'") nil)))

(deftest test-taffish-to-shell-is-language-invariant ()
  (let* ((code (format nil "RUN~%<shell>~%echo invariant~%"))
         (input (%default-test-input-args))
         (context (%default-test-context))
         (english
           (taffish.i18n:with-language ("en")
             (taffish.core:taffish-to-shell code input context)))
         (chinese
           (taffish.i18n:with-language ("zh")
             (taffish.core:taffish-to-shell code input context))))
    (check-equal chinese english)))

(deftest test-taffish-to-shell-preserves-unicode-literal ()
  (let* ((code "<shell>\nprintf '%s\\n' '你好，世界'")
         (shell (taffish.core:taffish-to-shell
                 code nil (%default-test-context))))
    (check-true (search "你好，世界" shell :test #'char=))))

(deftest test-taffish-to-shell-block-slot-args-render-as-shell-tokens ()
  (let* ((code (format nil
                       "ARGS~%<(@:)only-step>~%RUN~%<shell>~%echo ::(@:)only-step::~%"))
         (shell (taffish.core:taffish-to-shell
                 code
                 '("taf-demo" "@only-step:" "--xxx" "123")
                 (%default-test-context))))
    (check-equal (%string-contains-p shell "#S(ARG-TOKEN") nil)
    (check-equal (%string-contains-p shell "echo --xxx 123") t)))

(deftest test-taffish-to-shell-block-slot-args-quote-unsafe-shell-tokens ()
  (let* ((code (format nil
                       "ARGS~%<(@:)only-step>~%RUN~%<shell>~%printf '<%s>\\n' ::(@:)only-step::~%"))
         (shell (taffish.core:taffish-to-shell
                 code
                 '("taf-demo" "@only-step:" "--name" "hello world" "a'b")
                 (%default-test-context))))
    (check-equal (%string-contains-p shell "#S(ARG-TOKEN") nil)
    (check-equal (%string-contains-p shell "--name") t)
    (check-equal (%string-contains-p shell "'hello world'") t)
    (check-equal (%string-contains-p shell "'a'\\''b'") t)))

(deftest test-taffish-scalar-substitution-remains-text ()
  (let ((code (format nil "ARGS~%<!(--/-i)input>~%RUN~%<shell>~%arg-dump ::input::~%arg-dump ~S~%"
                      "::input::")))
    (dolist (value '("sample A.fa" "$HOME" "a'b" "say \"hello\""))
      (let ((shell (taffish.core:taffish-to-shell
                    code (list "taf-demo" "--input" value) (%default-test-context))))
        (check-true (%string-contains-p shell (format nil "arg-dump ~A~%" value)))
        (check-true (%string-contains-p shell (format nil "arg-dump \"~A\"~%" value)))))))

(deftest test-taffish-block-token-encoding-preserves-literal-quotes ()
  ;; Empty token encoding is a helper property, not CLI empty-argv support.
  (dolist (pair '(("--input" . "--input")
                  ("sample A.fa" . "'sample A.fa'")
                  ("$HOME" . "'$HOME'")
                  ("\"$threads\"" . "'\"$threads\"'")
                  ("a'b" . "'a'\\''b'")
                  ("both ' and \"" . "'both '\\'' and \"'")
                  ("$(printf marker)" . "'$(printf marker)'")
                  ("a;b*?" . "'a;b*?'")
                  ("back\\slash" . "'back\\slash'")
                  ("" . "''")))
    (let ((token (han.args:make-arg-token :kind :value :text (car pair))))
      (check-equal (taffish.core::%resolve-arg-value-for-shell (list token))
                   (cdr pair)))))

(deftest test-taffish-block-quoted-display-retains-encoding ()
  (let* ((code (format nil "ARGS~%<(@:)step>~%RUN~%<shell>~%arg-dump \"::(@:)step::\"~%"))
         (shell (taffish.core:taffish-to-shell
                 code '("taf-demo" "@step:" "--out" "hello world" "a'b")
                 (%default-test-context))))
    (check-equal (%line-containing shell "arg-dump")
                 "arg-dump \"--out 'hello world' 'a'\\''b'\"")))

(deftest test-taffish-argv-is-joined-text-in-both-quote-contexts ()
  (let* ((code (format nil "<shell>~%raw ::*ARGV*::~%display \"::*ARGV*::\"~%"))
         (argv '("sample A.fa" "out dir"))
         (shell (taffish.core:taffish-to-shell
                 code (cons "taf-demo" argv) (%default-test-context nil argv))))
    (check-equal (%line-containing shell "raw ") "raw sample A.fa out dir")
    (check-equal (%line-containing shell "display ") "display \"sample A.fa out dir\"")))

(deftest test-taffish-argv-explicit-shell-syntax-is-not-reencoded ()
  (let* ((argv '("'sample A.fa'" "\"$threads\"" "''"))
         (shell (taffish.core:taffish-to-shell
                 (format nil "<shell>~%arg-dump ::*ARGV*::~%")
                 (cons "taf-demo" argv) (%default-test-context nil argv))))
    (check-equal (%line-containing shell "arg-dump")
                 "arg-dump 'sample A.fa' \"$threads\" ''")))

(deftest test-taffish-empty-argv-text-differs-from-quoted-empty-text ()
  (let ((shell (taffish.core:taffish-to-shell
                (format nil "<shell>~%raw ::*ARGV*::~%display \"::*ARGV*::\"~%")
                '("taf-demo") (%default-test-context))))
    (check-equal (string-right-trim " " (%line-containing shell "raw")) "raw")
    (check-equal (%line-containing shell "display") "display \"\"")))

(deftest test-taffish-command-mode-remains-shell-text-without-argv-token ()
  (let ((code (format nil "<taf-app:shell>~%echo DEFAULT~%")))
    (dolist (argv '(("arg-dump" "sample A.fa")
                    ("arg-dump" "'sample A.fa'" "\"$threads\"" "''")))
      (let ((shell (taffish.core:taffish-to-shell
                    code (cons "taf-demo" argv) (%default-test-context nil argv))))
        (check-equal (%line-containing shell "arg-dump")
                     (format nil "~{~A~^ ~}" argv))
        (check-equal (%string-contains-p shell "DEFAULT") nil)))))

(deftest test-taffish-inline-command-retains-delayed-expression ()
  (let* ((code (format nil "<taffish>~%threads=7~%export threads~%[[taf: taf-child echo '\"$threads\"' ]]~%"))
         (shell (taffish.core:taffish-to-shell code '("taf-demo") (%default-test-context))))
    (check-true (%string-contains-p shell "taf-child --compile echo '\"$threads\"'"))
    (check-true (< (search "taf-child --compile" shell) (search "threads=7" shell)))))

(deftest test-taffish-inline-flow-backend-scoped-to-compilation ()
  (let ((code (format nil "<taffish>~%[[taf: taf-child 'two words' '' ]]~%"))
        (base (%default-test-context '((:force-backend . :docker)))))
    (check-true (search "if taf-child --compile"
                        (taffish.core:taffish-to-shell code nil base)))
    (dolist (backend '(:docker :podman :apptainer))
      (let* ((context (acons :flow-backend backend base))
             (shell (taffish.core:taffish-to-shell code nil context)))
        (check-true (search (format nil "if TAFFISH_INTERNAL_FLOW_BACKEND=~(~A~) taf-child --compile 'two words' '' >"
                                    backend)
                            shell))
        (check-equal (search "export TAFFISH" shell) nil)))))

(deftest test-taffish-inline-horizontal-whitespace-keeps-compile-first ()
  (let ((arguments "'sample A.fa' '' '\"$threads\"'"))
    (dolist (separator (list " " (string #\Tab) (format nil " ~C " #\Tab)))
      (dolist (explicit-compile '(nil t))
        (let* ((command (if explicit-compile
                            (format nil "taf-child~A--compile~A~A"
                                    separator separator arguments)
                            (format nil "taf-child~A~A" separator arguments)))
               (expected (if explicit-compile command
                             (format nil "taf-child --compile ~A" arguments)))
               (shell (taffish.core:taffish-to-shell
                       (format nil "<taffish>~%[[taf: ~A]]~%" command)
                       '("taf-demo") (%default-test-context))))
          (check-equal (%line-containing shell "if taf-child")
                       (format nil "if ~A > \"$taffish_step_1\" ; then" expected)))))))

(deftest test-taffish-inline-source-comments-are-inert ()
  (dolist (comment (list "# [[taf: taf-hidden ignored]]"
                         (format nil " ~C# [[taf: taf-hidden ignored]]" #\Tab)
                         "# [[taf: ]]"
                         "# [[taf: taf-hidden unfinished"
                         "# \\[[taf: ::unknown:: ]]"))
    (let ((shell (taffish.core:taffish-to-shell
                  (format nil "<taffish>~%~A~%[[taf: taf-live arg]]~%" comment)
                  '("taf-demo") (%default-test-context))))
      (check-equal (%line-containing shell comment) comment)
      (check-true (search "if taf-live --compile arg" shell))
      (check-equal (search "if taf-hidden" shell) nil)
      (check-equal (search "taffish_step_2=" shell) nil))))

(deftest test-taffish-inline-comment-classification-remains-source-based ()
  (let ((shell (taffish.core:taffish-to-shell
                (format nil "<taffish>~%::(--/-p)prefix::[[taf: taf-live arg]]~%")
                '("taf-demo" "--prefix" "#") (%default-test-context))))
    ;; A parameter's text cannot reclassify the source line as a comment.
    (check-true (search "if taf-live --compile arg" shell))
    (check-true (search "#\"$taffish_step_1\"" shell))))

(deftest test-taffish-inline-legacy-comments-are-inert ()
  (let ((result (taffish.core:bind-taf
                 (taffish.core:parse-taf (format nil "<shell>~%echo default~%"))
                 '("taf-demo") (%default-test-context))))
    (dolist (comment (list "# [[taf: taf-hidden ignored]]"
                           (format nil "~C# [[taf: ]]" #\Tab)
                           "# \\[[taf: unfinished"))
      (let ((shell (taffish.core:emit-block
                    "taffish" (list (list :line comment :number 1)) result)))
        (check-true (search comment shell))
        (check-equal (search "taffish_step_1=" shell) nil)))))

(deftest test-taffish-inline-comment-metadata-is-still-validated ()
  (let* ((program (taffish.core:parse-taf
                   (format nil "<taffish>~%# [[taf: unfinished~%echo done~%")))
         (result (taffish.core:bind-taf program '("taf-demo") (%default-test-context)))
         (line (taffish.core::%resolve-taf-line
                (second (first (taffish.core:taf-program-body program)))
                (taffish.core:taf-result-args-result result))))
    (dolist (key '(:source-line :resolved-parts))
      (let ((partial (copy-list line)))
        (remf partial key)
        (check-true (%taffish-signal-error-p
                     (lambda () (taffish.core:emit-block "taffish" (list partial) result))))))
    (setf (getf line :line) "# changed")
    (check-true (%taffish-signal-error-p
                 (lambda () (taffish.core:emit-block "taffish" (list line) result))))))

(deftest test-taffish-empty-input-does-not-change-text-contracts ()
  (dolist (entry '(("<shell>" "arg-dump ::*ARGV*::" (""))
                   ("<shell>" "arg-dump ::(--/-i)input::" ("--input" ""))
                   ("<shell>" "arg-dump ::(@:)step::" ("@step:" ""))
                   ("<taf-app:shell>" "arg-dump DEFAULT" ("arg-dump" ""))))
    (destructuring-bind (tag body argv) entry
      (let ((shell (taffish.core:taffish-to-shell
                    (format nil "~A~%~A~%" tag body) (cons "taf-demo" argv)
                    (%default-test-context nil argv))))
        (check-true (stringp shell))
        (check-equal (string-right-trim " " (%line-containing shell "arg-dump"))
                     (if (search "(@:)" body) "arg-dump ''" "arg-dump"))))))

(deftest test-taffish-resolved-parts-are-single-pass-and-read-only ()
  (let* ((program (taffish.core:parse-taf
                   (format nil "<shell>~%echo ::(--/-x)x:: ::(--/-y)y::~%# comment~%~%")))
         (line (second (first (taffish.core:taf-program-body program))))
         (original-values (%taf-token-values line))
         (resolver (symbol-function 'taffish.core::%resolve-taf-token))
         (calls 0))
    (unwind-protect
         (progn
           (setf (symbol-function 'taffish.core::%resolve-taf-token)
                 (lambda (token args)
                   (incf calls)
                   (funcall resolver token args)))
           (dolist (value '("a]]b" "other value"))
             (let* ((result (taffish.core:bind-taf
                            program (list "taf-demo" "--x" value "--y" "")
                            (%default-test-context)))
                    (resolved (taffish.core::%resolve-taf-line
                               line (taffish.core:taf-result-args-result result))))
               (check-true (eq line (getf resolved :source-line)))
               (check-equal (getf resolved :line) (format nil "echo ~A " value))
               (check-equal
                (format nil "~{~A~}" (mapcar (lambda (part) (getf part :text))
                                             (getf resolved :resolved-parts)))
                (getf resolved :line))))
           (check-equal calls (* 2 (length (taffish.core:taf-line-tokens line))))
           (check-equal (%taf-token-values line) original-values))
      (setf (symbol-function 'taffish.core::%resolve-taf-token) resolver))))

(deftest test-taffish-inline-parameter-delimiters-are-data ()
  (dolist (value '("sample]].fa" "[[taf: taf-fake hi]]" "a\"b" "a\\]b"))
    (let ((shell (taffish.core:taffish-to-shell
                  (format nil "<taffish>~%[[taf: taf-child ::(--/-i)input:: ]]~%")
                  (list "taf-demo" "--input" value) (%default-test-context))))
      (check-true (search (format nil "if taf-child --compile ~A " value) shell))
      (check-equal (search "taffish_step_2=" shell) nil))))

(deftest test-taffish-inline-parameters-cannot-create-markers ()
  (dolist (entry '(("::(--/-i)input::" "[[taf: taf-child hello]]")
                    ("[::(--/-i)input::[taf: taf-child hello]]" "")
                    ("::(--/-i)input::[[taf: taf-child hello]]" "\\")))
    (destructuring-bind (body value) entry
      (let ((shell (taffish.core:taffish-to-shell
                    (format nil "<taffish>~%~A~%" body)
                    (list "taf-demo" "--input" value) (%default-test-context))))
        (if (string= value "\\")
            (check-true (search "if taf-child --compile hello" shell))
            (check-equal (search "taffish_step_1=" shell) nil))))))

(deftest test-taffish-inline-source-quoted-close-and-multiple-calls ()
  (let ((shell (taffish.core:taffish-to-shell
                (format nil "<taffish>~%echo start | [[taf: taf-a 'x]] [[taf: taf-fake y]]' ]] | [[taf: taf-b \"z]]\" ]] > out~%")
                '("taf-demo") (%default-test-context))))
    (check-true (search "if taf-a --compile 'x]] [[taf: taf-fake y]]'" shell))
    (check-true (search "if taf-b --compile \"z]]\"" shell))
    (check-equal (search "taffish_step_3=" shell) nil)
    (check-true (search "echo start | \"$taffish_step_1\" | \"$taffish_step_2\" > out" shell))))

(deftest test-taffish-inline-default-is-opaque ()
  (let ((shell (taffish.core:taffish-to-shell
                (format nil "<taffish>~%[[taf: taf-child ::(--/-i)input='x]] [[taf: taf-fake y]]':: ]]~%")
                '("taf-demo") (%default-test-context))))
    (check-true (search "if taf-child --compile 'x]] [[taf: taf-fake y]]'" shell))
    (check-equal (search "taffish_step_2=" shell) nil)))

(deftest test-taffish-inline-text-escape-compatibility ()
  (dolist (entry '(("echo ::(--/-i)input::" "a\\]b" "echo a]b")
                    ("echo \\\\::(--/-i)input::" "]x" "echo ]x")))
    (destructuring-bind (body value expected) entry
      (let ((shell (taffish.core:taffish-to-shell
                    (format nil "<taffish>~%~A~%" body)
                    (list "taf-demo" "--input" value) (%default-test-context))))
        (check-true (search expected shell))))))

(deftest test-taffish-inline-legacy-lines-remain-supported ()
  (let* ((result (taffish.core:bind-taf
                  (taffish.core:parse-taf (format nil "<shell>~%echo default~%"))
                  '("taf-demo") (%default-test-context)))
         (shell (taffish.core:emit-block
                 "taffish" '((:line "[[taf: taf-child 'a]]b' ]]" :number 0)) result)))
    (check-true (search "if taf-child --compile 'a]]b'" shell))))

(deftest test-taffish-inline-rejects-stale-origin-metadata ()
  (let* ((program (taffish.core:parse-taf (format nil "<taffish>~%echo hello~%")))
         (result (taffish.core:bind-taf program '("taf-demo") (%default-test-context)))
         (line (taffish.core::%resolve-taf-line
                (second (first (taffish.core:taf-program-body program)))
                (taffish.core:taf-result-args-result result))))
    (setf (getf line :line) "echo changed")
    (check-true (%taffish-signal-error-p
                 (lambda () (taffish.core:emit-block "taffish" (list line) result))))))

(deftest test-taffish-inline-data-cannot-close-unclosed-source ()
  (dolist (body '("[[taf: taf-child ::(--/-i)input::"
                  "[[taf: taf-child 'unfinished ::(--/-i)input:: ]]"))
    (check-true
     (%taffish-signal-error-p
      (lambda ()
        (taffish.core:taffish-to-shell
         (format nil "<taffish>~%~A~%" body)
         '("taf-demo" "--input" "']] [[taf: taf-fake]]") (%default-test-context)))))))

(deftest test-taffish-inline-metadata-cannot-be-partial-or-forged ()
  (let* ((program (taffish.core:parse-taf (format nil "<taffish>~%echo hello~%")))
         (result (taffish.core:bind-taf program '("taf-demo") (%default-test-context)))
         (line (taffish.core::%resolve-taf-line
                (second (first (taffish.core:taf-program-body program)))
                (taffish.core:taf-result-args-result result))))
    (dolist (missing '(:source-line :resolved-parts))
      (let ((partial (copy-list line)))
        (remf partial missing)
        (check-true (%taffish-signal-error-p
                     (lambda () (taffish.core:emit-block "taffish" (list partial) result))))))
    (let ((forged (copy-list line)))
      (setf (getf forged :resolved-parts) (list (list :kind :arg :text "echo hello")))
      (check-true (%taffish-signal-error-p
                   (lambda () (taffish.core:emit-block "taffish" (list forged) result)))))))

(deftest test-taffish-inline-argument-command-is-still-resolved ()
  (dolist (value '("taf-child" "not-an-app" ""))
    (let ((code (format nil "<taffish>~%[[taf: ::(--/-c)command:: ]]~%")))
      (if (string= value "taf-child")
          (check-true (search "if taf-child --compile"
                              (taffish.core:taffish-to-shell
                               code (list "taf-demo" "--command" value)
                               (%default-test-context))))
          (check-true (%taffish-signal-error-p
                       (lambda () (taffish.core:taffish-to-shell
                                   code (list "taf-demo" "--command" value)
                                   (%default-test-context)))))))))

(deftest test-taffish-inline-source-escapes-and-diagnostics ()
  (let ((shell (taffish.core:taffish-to-shell
                (format nil "<taffish>~%[[taf: taf-child a\\]]b \"x\\\"y]]z\" ]]~%")
                '("taf-demo") (%default-test-context))))
    (check-true (search "if taf-child --compile a\\]]b \"x\\\"y]]z\"" shell))
    (check-true (search "printf '%s\\n' '[TAFFISH] failed to compile taf step:" shell))
    (check-equal nil (search "echo \"[TAFFISH] failed" shell))))

(deftest test-taffish-command-mode-keeps-legacy-dynamic-inline ()
  (let* ((argv '("[[taf:" "taf-child" "echo" "'\"$threads\"'" "]]"))
         (shell (taffish.core:taffish-to-shell
                 (format nil "<taf-app:taffish>~%echo default~%")
                 (cons "taf-demo" argv) (%default-test-context nil argv))))
    (check-true (search "if taf-child --compile echo '\"$threads\"'" shell))
    (check-equal nil (search "echo default" shell))))

(deftest test-taffish-to-shell-unknown-tag-error ()
  (let ((code (format nil
                      "RUN~%<unknown>~%  echo hello~%")))
    (check-equal
     (%taffish-signal-error-p
      (lambda ()
        (taffish.core:taffish-to-shell
         code
         '("my-cmd")
         (%default-test-context))))
     t)))

(deftest test-taffish-container-pull-redirects-only-the-pull ()
  (dolist (backend '(:docker :podman :apptainer))
    (let* ((shell (taffish.core:taffish-to-shell
                   (format nil "<container:demo:1>~%probe~%") nil
                   (%default-test-context
                    (list (list :available-backends backend)))))
           (sif-p (eq backend :apptainer))
           (pull (%line-containing shell (if sif-p " pull \"$taffish_sif_file\"" " pull \"demo:1\"")))
           (run (%line-containing shell (if sif-p " exec --pwd " " run --rm "))))
      (check-true (%string-contains-p pull ">&2"))
      (check-true (%string-contains-p run " probe"))
      (check-false (%string-contains-p run ">&2"))
      (unless sif-p
        (check-true (%string-contains-p shell " pull failed"))
        (check-true (%string-contains-p shell "exit \"$taffish_pull_status\""))))))

(deftest test-taffish-container-literal-automatic-paths ()
  (dolist (backend '(:docker :podman :apptainer))
    (let* ((context (list (cons :homedir "/home/taff$1")
                          (cons :workdir "/tmp/路径[1]$1\"")
                          (cons :container (list (list :available-backends backend)))))
           (shell (taffish.core:taffish-to-shell
                   (format nil "<container:demo:1>~%echo \"$HOME\"~%pwd~%") nil context))
           (sif-p (eq backend :apptainer))
           (run (%line-containing shell (if sif-p " exec --pwd " " run --rm "))))
      (check-true (%string-contains-p run "'/tmp/路径[1]$1\"'"))
      (check-true (%string-contains-p run "'/tmp/路径[1]$1\":/tmp/路径[1]$1\"'"))
      (check-true (%string-contains-p run "'/home/taff$1:/home/taff$1'"))
      (check-true (%string-contains-p run (if sif-p "HOME='/home/taff$1'" "'HOME=/home/taff$1'")))
      (check-true (%string-contains-p run "bash <<EOF"))
      (check-true (%string-contains-p shell "echo \"$HOME\"")))))

(deftest test-taffish-to-shell-podman-container-tag-single-command ()
  (let* ((code (format nil
                       "RUN~%<podman:ghcr.io/taffish/blast:2.16.0>~%  blastp -h~%"))
         (shell (taffish.core:taffish-to-shell
                 code
                 (%default-test-input-args)
                 (%default-test-context
                  '((:available-backends . (:docker :podman :apptainer)))))))
    (check-equal (%string-contains-p shell "# CHOSEN BACKEND: PODMAN") t)
    (check-equal (%string-contains-p shell "podman run --rm -i") t)
    (check-equal (%string-contains-p shell " blastp -h") t)
    (check-equal (%string-contains-p shell "bash <<EOF") nil)
    (check-equal (%string-contains-p shell "bash <<'EOF'") nil)
    (check-equal (%string-contains-p shell "# PAYLOAD LIMIT: command + heredoc") t)
    (check-equal (%string-contains-p shell "# HEREDOC QUOTED: no") t)))

(deftest test-taffish-to-shell-podman-container-tag-multiline ()
  (let* ((code (format nil
                       "RUN~%<podman:ghcr.io/taffish/blast:2.16.0>~%  echo \"HOME: $HOME\"~%  pwd~%"))
         (shell (taffish.core:taffish-to-shell
                 code
                 (%default-test-input-args)
                 (%default-test-context
                  '((:available-backends . (:docker :podman :apptainer)))))))
    (check-equal (%string-contains-p shell "# CHOSEN BACKEND: PODMAN") t)
    (check-equal (%string-contains-p shell "bash <<EOF") t)
    (check-equal (%string-contains-p shell "bash <<'EOF'") nil)
    (check-equal (%string-contains-p shell "# HEREDOC QUOTED: no") t)))

(deftest test-taffish-to-shell-docker-container-tag-quoted-heredoc ()
  (let* ((code (format nil
                       "RUN~%<'docker:ghcr.io/taffish/blast:2.16.0>~%  blastn -h~%"))
         (shell (taffish.core:taffish-to-shell
                 code
                 (%default-test-input-args)
                 (%default-test-context
                  '((:available-backends . (:docker :podman :apptainer)))))))
    (check-equal (%string-contains-p shell "# CHOSEN BACKEND: DOCKER") t)
    (check-equal (%string-contains-p shell "bash <<'EOF'") t)
    (check-equal (%string-contains-p shell "bash <<EOF") nil)
    (check-equal (%string-contains-p shell "# PAYLOAD LIMIT: heredoc") t)
    (check-equal (%string-contains-p shell "# HEREDOC QUOTED: yes") t)))

(deftest test-taffish-to-shell-docker-podman-order ()
  (let* ((code (format nil
                       "RUN~%<docker/podman:ghcr.io/taffish/blast:2.16.0>~%  blastn -h~%"))
         (shell (taffish.core:taffish-to-shell
                 code
                 (%default-test-input-args)
                 (%default-test-context
                  '((:available-backends . (:docker :podman :apptainer)))))))
    (check-equal (%string-contains-p shell "# CHOSEN BACKEND: DOCKER") t)
    (check-equal (%string-contains-p shell "docker run --rm -i") t)
    (check-equal (%string-contains-p shell "podman run --rm -i") nil)))

(deftest test-taffish-to-shell-generic-container-uses-default-order ()
  (let* ((code (format nil
                       "RUN~%<container:ghcr.io/taffish/blast:2.16.0>~%  tblastn -h~%"))
         (shell (taffish.core:taffish-to-shell
                 code
                 (%default-test-input-args)
                 (%default-test-context
                  '((:available-backends . (:docker :podman :apptainer)))))))
    (check-equal (%string-contains-p shell "# CHOSEN BACKEND: APPTAINER") t)
    (check-equal (%string-contains-p shell "apptainer --quiet exec --pwd") t)))

(deftest test-taffish-to-shell-generic-container-uses-forced-backend ()
  (let* ((code (format nil
                       "RUN~%<container:ghcr.io/taffish/blast:2.16.0>~%  tblastn -h~%"))
         (shell (taffish.core:taffish-to-shell
                 code
                 (%default-test-input-args)
                 (%default-test-context
                  '((:available-backends . (:docker :podman :apptainer))
                    (:force-backend . :docker))))))
    (check-equal (%string-contains-p shell "# CHOSEN BACKEND: DOCKER") t)
    (check-equal (%string-contains-p shell "# FORCE BACKEND: :DOCKER") t)
    (check-equal (%string-contains-p shell "docker run --rm -i") t)
    (check-equal (%string-contains-p shell "apptainer --quiet exec --pwd") nil)))

(deftest test-taffish-to-shell-container-legacy-run-args-still-work ()
  (let* ((code (format nil
                       "RUN~%<container:ghcr.io/taffish/blast:2.16.0$--network host>~%  tblastn -h~%"))
         (shell (taffish.core:taffish-to-shell
                 code
                 (%default-test-input-args)
                 (%default-test-context
                  '((:available-backends . (:docker))
                    (:force-backend . :docker))))))
    (check-equal (%string-contains-p shell "# CHOSEN BACKEND: DOCKER") t)
    (check-equal (%string-contains-p shell "--network host") t)))

(deftest test-taffish-to-shell-container-structured-run-args-docker ()
  (let* ((code (format nil
                       "RUN~%<container:ghcr.io/taffish/blast:2.16.0$@[all: --network host][docker: --gpus all][podman: --device nvidia.com/gpu=all][apptainer: --nv]>~%  tblastn -h~%"))
         (shell (taffish.core:taffish-to-shell
                 code
                 (%default-test-input-args)
                 (%default-test-context
                  '((:available-backends . (:docker))
                    (:force-backend . :docker))))))
    (let ((final-run-args (%line-containing shell "# FINAL RUN ARGS:")))
      (check-equal (%string-contains-p shell "# CHOSEN BACKEND: DOCKER") t)
      (check-equal (%string-contains-p final-run-args "--network host --gpus all") t)
      (check-equal (%string-contains-p final-run-args "nvidia.com/gpu") nil)
      (check-equal (%string-contains-p final-run-args "--nv") nil))))

(deftest test-taffish-to-shell-container-structured-run-args-apptainer ()
  (let* ((code (format nil
                       "RUN~%<container:ghcr.io/taffish/blast:2.16.0$@[all: --containall][docker: --gpus all][apptainer: --nv]>~%  tblastn -h~%"))
         (shell (taffish.core:taffish-to-shell
                 code
                 (%default-test-input-args)
                 (%default-test-context
                  '((:available-backends . (:apptainer))
                    (:force-backend . :apptainer))))))
    (let ((final-run-args (%line-containing shell "# FINAL RUN ARGS:")))
      (check-equal (%string-contains-p shell "# CHOSEN BACKEND: APPTAINER") t)
      (check-equal (%string-contains-p final-run-args "--containall --nv") t)
      (check-equal (%string-contains-p final-run-args "--gpus all") nil))))

(deftest test-taffish-to-shell-container-structured-run-args-combo-target ()
  (let* ((code (format nil
                       "RUN~%<container:ghcr.io/taffish/blast:2.16.0$@[docker/podman: --network host][apptainer: --nv]>~%  tblastn -h~%"))
         (shell (taffish.core:taffish-to-shell
                 code
                 (%default-test-input-args)
                 (%default-test-context
                  '((:available-backends . (:podman))
                    (:force-backend . :podman))))))
    (let ((final-run-args (%line-containing shell "# FINAL RUN ARGS:")))
      (check-equal (%string-contains-p shell "# CHOSEN BACKEND: PODMAN") t)
      (check-equal (%string-contains-p final-run-args "--network host") t)
      (check-equal (%string-contains-p final-run-args "--nv") nil))))

(deftest test-taffish-to-shell-container-structured-run-args-escaped-right-bracket ()
  (let* ((code (format nil
                       "RUN~%<container:ghcr.io/taffish/blast:2.16.0$@[docker: --label note=a\\]b]>~%  tblastn -h~%"))
         (shell (taffish.core:taffish-to-shell
                 code
                 (%default-test-input-args)
                 (%default-test-context
                  '((:available-backends . (:docker))
                    (:force-backend . :docker))))))
    (let ((final-run-args (%line-containing shell "# FINAL RUN ARGS:")))
      (check-equal (%string-contains-p shell "# CHOSEN BACKEND: DOCKER") t)
      (check-equal (%string-contains-p final-run-args "--label note=a]b") t))))

(deftest test-taffish-to-shell-container-structured-run-args-preserve-unicode ()
  (let* ((code "RUN
<container:ghcr.io/taffish/blast:2.16.0$@[docker: --label note=你好]>
  tblastn -h")
         (shell (taffish.core:taffish-to-shell
                 code
                 (%default-test-input-args)
                 (%default-test-context
                  '((:available-backends . (:docker))
                    (:force-backend . :docker))))))
    (check-true (search "--label note=你好" shell :test #'char=))))

(deftest test-taffish-to-shell-container-structured-run-args-bad-target-error ()
  (let ((code (format nil
                      "RUN~%<container:ghcr.io/taffish/blast:2.16.0$@[singularity: --nv]>~%  tblastn -h~%")))
    (check-equal
     (%taffish-signal-error-p
      (lambda ()
        (taffish.core:taffish-to-shell
         code
         (%default-test-input-args)
         (%default-test-context
          '((:available-backends . (:apptainer)))))))
     t)))

(deftest test-taffish-to-shell-container-structured-run-args-empty-error ()
  (let ((code (format nil
                      "RUN~%<container:ghcr.io/taffish/blast:2.16.0$@[docker: ]>~%  tblastn -h~%")))
    (check-equal
     (%taffish-signal-error-p
      (lambda ()
        (taffish.core:taffish-to-shell
         code
         (%default-test-input-args)
         (%default-test-context
          '((:available-backends . (:docker)))))))
     t)))

(deftest test-taffish-to-shell-forced-backend-keeps-explicit-backend ()
  (let* ((code (format nil
                       "RUN~%<podman:ghcr.io/taffish/blast:2.16.0>~%  tblastn -h~%"))
         (shell (taffish.core:taffish-to-shell
                 code
                 (%default-test-input-args)
                 (%default-test-context
                  '((:available-backends . (:docker :podman :apptainer))
                    (:force-backend . :docker))))))
    (check-equal (%string-contains-p shell "# CHOSEN BACKEND: PODMAN") t)
    (check-equal (%string-contains-p shell "# FORCE BACKEND: :DOCKER") t)
    (check-equal (%string-contains-p shell "podman run --rm -i") t)
    (check-equal (%string-contains-p shell "docker run --rm -i") nil)))

(deftest test-taffish-to-shell-apptainer-container-tag ()
  (let* ((code (format nil
                       "RUN~%<apptainer:ghcr.io/taffish/blast:2.16.0>~%  tblastn -h~%  echo 'workdir: ::*WORKDIR*::'~%"))
         (shell (taffish.core:taffish-to-shell
                 code
                 (%default-test-input-args)
                 (%default-test-context
                  '((:available-backends . (:docker :podman :apptainer)))))))
    (check-equal (%string-contains-p shell "# CHOSEN BACKEND: APPTAINER") t)
    (check-equal (%string-contains-p shell "mksquashfs not found") t)
    (check-equal (%string-contains-p shell "squashfs-tools") t)
    (check-equal (%string-contains-p shell "apptainer --quiet pull \"$taffish_sif_file\" \"$taffish_pull_ref\"") t)
    (check-equal (%string-contains-p shell "apptainer --quiet exec --pwd \"/home/alice/Desktop\"") t)
    (check-equal (%string-contains-p shell "--no-home") t)
    (check-equal (%string-contains-p shell "--bind \"/home/alice:/home/alice\"") t)
    (check-equal (%string-contains-p shell "--bind \"/home/alice/Desktop:/home/alice/Desktop\"") nil)
    (check-equal (%string-contains-p shell "HOME=\"/home/alice\" USER=\"alice\" apptainer --quiet exec") t)
    (check-equal (%string-contains-p shell "echo 'workdir: /home/alice/Desktop'") t)))

(deftest test-taffish-to-shell-apptainer-home-workdir-no-duplicate-bind ()
  (let* ((code (format nil
                       "RUN~%<apptainer:ghcr.io/taffish/blast:2.16.0>~%  pwd~%"))
         (context
           '((:cmd . "taf-demo")
             (:user . "someone")
             (:homedir . "/home/someone")
             (:workdir . "/home/someone")
             (:container . ((:available-backends . (:apptainer))))))
         (shell (taffish.core:taffish-to-shell
                 code
                 (%default-test-input-args)
                 context)))
    (check-equal
     (%string-contains-p
      shell
      "--bind \"/home/someone:/home/someone\" --bind \"/home/someone:/home/someone\"")
     nil)))

(deftest test-taffish-to-shell-apptainer-binds-workdir-outside-home ()
  (let* ((code (format nil
                       "RUN~%<apptainer:ghcr.io/taffish/blast:2.16.0>~%  pwd~%"))
         (context
           '((:cmd . "taf-demo")
             (:user . "someone")
             (:homedir . "/home/someone")
             (:workdir . "/tmp/taf-work")
             (:container . ((:available-backends . (:apptainer))))))
         (shell (taffish.core:taffish-to-shell
                 code
                 (%default-test-input-args)
                 context)))
    (check-equal (%string-contains-p shell "--bind \"/home/someone:/home/someone\"") t)
    (check-equal (%string-contains-p shell "--bind \"/tmp/taf-work:/tmp/taf-work\"") t)))

(deftest test-taffish-to-shell-apptainer-auto-pull-disabled ()
  (let* ((code (format nil
                       "RUN~%<apptainer:ghcr.io/taffish/blast:2.16.0>~%  tblastn -h~%"))
         (shell (taffish.core:taffish-to-shell
                 code
                 (%default-test-input-args)
                 (%default-test-context
                  '((:available-backends . (:apptainer))
                    (:apptainer-auto-pull-p . nil))))))
    (check-equal (%string-contains-p shell "apptainer image file not found and auto-pull disabled") t)
    (check-equal (%string-contains-p shell "mksquashfs not found") nil)
    (check-equal (%string-contains-p shell "apptainer --quiet pull \"$taffish_sif_file\" \"$taffish_pull_ref\"") nil)))

;;;; ------------------------------------------------------------
;;;; taf-app integration tests
;;;; ------------------------------------------------------------

(deftest test-taffish-to-shell-taf-app-shell-arg-mode ()
  (let* ((code (format nil
                       "RUN~%<taf-app:shell>~%  echo hello-from-lines~%"))
         (shell (taffish.core:taffish-to-shell
                 code
                 '("my-cmd" "--name" "alice")
                 (%default-test-context))))
    ;; argv 第一个参数是 -- 开头，所以应保留原始 lines
    (check-equal (%string-contains-p shell "echo hello-from-lines") t)
    (check-equal (%string-contains-p shell "--name alice") nil)))

(deftest test-taffish-to-shell-taf-app-shell-command-mode ()
  (let* ((code (format nil
                       "RUN~%<taf-app:shell>~%  echo hello-from-lines~%"))
         (shell (taffish.core:taffish-to-shell
                 code
                 '("blastp" "-query" "a.fa" "-db" "b")
                 '((:cmd . "taf-app-xxx")
                   (:user . "alice")
                   (:homedir . "/home/alice")
                   (:workdir . "/home/alice/Desktop")
                   (:argv . ("blastp" "-query" "a.fa" "-db" "b"))))))
    ;; argv 第一个参数不是 - 开头，所以应改用 argv-string 作为唯一 line
    (check-equal (%string-contains-p shell "echo hello-from-lines") nil)
    (check-equal (%string-contains-p shell "blastp -query a.fa -db b") t)))

(deftest test-taffish-to-shell-taf-app-podman-arg-mode ()
  (let* ((code (format nil
                       "RUN~%<taf-app:podman:ghcr.io/taffish/blast:2.16.0>~%  blastp -h~%"))
         (shell (taffish.core:taffish-to-shell
                 code
                 '("my-cmd" "--name" "alice")
                 (%default-test-context
                  '((:available-backends . (:docker :podman :apptainer)))))))
    ;; 参数模式，保留原始 lines
    (check-equal (%string-contains-p shell "# CHOSEN BACKEND: PODMAN") t)
    (check-equal (%string-contains-p shell " blastp -h") t)
    (check-equal (%string-contains-p shell "--name alice") nil)))

(deftest test-taffish-to-shell-taf-app-podman-command-mode ()
  (let* ((code (format nil
                       "RUN~%<taf-app:podman:ghcr.io/taffish/blast:2.16.0>~%  blastp -h~%"))
         (shell (taffish.core:taffish-to-shell
                 code
                 '("blastn" "-db" "nt" "-query" "in.fa")
                 (%default-test-context
                  '((:available-backends . (:docker :podman :apptainer)))
                  '("blastn" "-db" "nt" "-query" "in.fa")))))
    ;; 命令模式，改用 argv-string 作为唯一 line
    (check-equal (%string-contains-p shell "# CHOSEN BACKEND: PODMAN") t)
    (check-equal (%string-contains-p shell " blastp -h") nil)
    (check-equal (%string-contains-p shell " blastn -db nt -query in.fa") t)))

(deftest test-taffish-to-shell-taf-app-nil-context-fallback ()
  (let* ((code (format nil
                       "RUN~%<taf-app:shell>~%  echo hello-from-lines~%"))
         (shell (taffish.core:taffish-to-shell
                 code
                 '("blastp" "-query" "a.fa")
                 nil)))
    ;; context 为 NIL 时，不应因为 taf-app 访问 argv/context 报错
    ;; 当前实现应回退为保留原始 lines
    (check-equal (%string-contains-p shell "echo hello-from-lines") t)
    (check-equal (%string-contains-p shell "blastp -query a.fa") nil)))

;;;; ------------------------------------------------------------
;;;; new container edge tests
;;;; ------------------------------------------------------------

(deftest test-taffish-to-shell-container-quoted-tag-preserved ()
  (let* ((code (format nil
                       "RUN~%<'docker:ghcr.io/taffish/blast:2.16.0>~%  blastn -h~%"))
         (shell (taffish.core:taffish-to-shell
                 code
                 (%default-test-input-args)
                 (%default-test-context
                  '((:available-backends . (:docker :podman :apptainer)))))))
    ;; strict tag 的原始写法应保留在 prelude 中
    (check-equal (%string-contains-p shell "# TAG: <'docker:ghcr.io/taffish/blast:2.16.0>") t)
    (check-equal (%string-contains-p shell "# PAYLOAD LIMIT: heredoc") t)
    (check-equal (%string-contains-p shell "# HEREDOC QUOTED: yes") t)))

(deftest test-taffish-to-shell-container-single-line-with-pipe-falls-back-heredoc ()
  (let* ((code (format nil
                       "RUN~%<podman:ghcr.io/taffish/blast:2.16.0>~%  echo hello | cat~%"))
         (shell (taffish.core:taffish-to-shell
                 code
                 (%default-test-input-args)
                 (%default-test-context
                  '((:available-backends . (:docker :podman :apptainer)))))))
    ;; 虽然只有一行，但因为含 |，不能走 command-form，应回退 heredoc
    (check-equal (%string-contains-p shell "# CHOSEN BACKEND: PODMAN") t)
    (check-equal (%string-contains-p shell "bash <<EOF") t)
    (check-equal (%string-contains-p shell "bash <<'EOF'") nil)
    (check-equal (%string-contains-p shell "echo hello | cat") t)))

(deftest test-taffish-to-shell-container-quoted-single-line-forces-heredoc ()
  (let* ((code (format nil
                       "RUN~%<'podman:ghcr.io/taffish/blast:2.16.0>~%  blastp -h~%"))
         (shell (taffish.core:taffish-to-shell
                 code
                 (%default-test-input-args)
                 (%default-test-context
                  '((:available-backends . (:docker :podman :apptainer)))))))
    ;; strict 模式即使只有单行也必须走 quoted heredoc
    (check-equal (%string-contains-p shell "# CHOSEN BACKEND: PODMAN") t)
    (check-equal (%string-contains-p shell "bash <<'EOF'") t)
    (check-equal (%string-contains-p shell "bash <<EOF") nil)
    (check-equal (%string-contains-p shell "# PAYLOAD LIMIT: heredoc") t)
    (check-equal (%string-contains-p shell "# HEREDOC QUOTED: yes") t)))

(deftest test-taffish-to-shell-taffish-plain-lines ()
  (let* ((code (format nil "RUN~%<taffish>~%  echo hello~%"))
         (shell (taffish.core:taffish-to-shell
                 code
                 '("my-cmd")
                 (%default-test-context))))
    (check-equal (%string-contains-p shell "echo hello") t)
    (check-equal (%string-contains-p shell "mktemp -d") nil)
    (check-equal (%string-contains-p shell "taffish_step_1") nil)))

(deftest test-taffish-to-shell-taffish-one-taf-app ()
  (let* ((code (format nil
                       "RUN~%<taffish>~%  echo hello | [[taf: taf-blast cat ]]~%"))
         (shell (taffish.core:taffish-to-shell
                 code
                 '("my-cmd")
                 (%default-test-context))))
    (check-equal (%string-contains-p shell "taffish_tmpdir=$(mktemp -d") t)
    (check-equal (%string-contains-p shell "taf-blast --compile cat") t)
    (check-equal (%string-contains-p shell "if taf-blast --compile cat") t)
    (check-equal (%string-contains-p shell "chmod +x \"$taffish_step_1\" || exit 1") t)
    (check-equal (%string-contains-p shell "echo hello | \"$taffish_step_1\"") t)))

(deftest test-taffish-to-shell-taffish-two-taf-apps-pipe ()
  (let* ((code (format nil
                       "RUN~%<taffish>~%  [[taf: taf-a foo]] | [[taf: taf-b bar]]~%"))
         (shell (taffish.core:taffish-to-shell
                 code
                 '("my-cmd")
                 (%default-test-context))))
    (check-equal (%string-contains-p shell "taf-a --compile foo") t)
    (check-equal (%string-contains-p shell "taf-b --compile bar") t)
    (check-equal (%string-contains-p shell "\"$taffish_step_1\" | \"$taffish_step_2\"") t)))

(deftest test-taffish-to-shell-taffish-escaped-left-bracket ()
  (let* ((code (format nil
                       "RUN~%<taffish>~%  echo \\[[taf: taf-a foo]]~%"))
         (shell (taffish.core:taffish-to-shell
                 code
                 '("my-cmd")
                 (%default-test-context))))
    (check-equal (%string-contains-p shell "echo [[taf: taf-a foo]]") t)
    (check-equal (%string-contains-p shell "taffish_step_1") nil)
    (check-equal (%string-contains-p shell "mktemp -d") nil)))

(deftest test-taffish-to-shell-taffish-escaped-right-bracket ()
  (let* ((code (format nil
                       "RUN~%<taffish>~%  echo \\] literal~%"))
         (shell (taffish.core:taffish-to-shell
                 code
                 '("my-cmd")
                 (%default-test-context))))
    (check-equal (%string-contains-p shell "echo ] literal") t)
    (check-equal (%string-contains-p shell "taffish_step_1") nil)))

(deftest test-taffish-to-shell-taffish-empty-taf-error ()
  (check-equal
   (%taffish-signal-error-p
    (lambda ()
      (taffish.core:taffish-to-shell
       (format nil "RUN~%<taffish>~%  [[taf:    ]]~%")
       '("my-cmd")
       (%default-test-context))))
   t))

(deftest test-taffish-to-shell-taffish-unclosed-taf-error ()
  (check-equal
   (%taffish-signal-error-p
    (lambda ()
      (taffish.core:taffish-to-shell
       (format nil "RUN~%<taffish>~%  [[taf: taf-a foo~%")
       '("my-cmd")
       (%default-test-context))))
   t))

(deftest test-taffish-to-shell-taffish-non-taf-command-error ()
  (check-equal
   (%taffish-signal-error-p
    (lambda ()
      (taffish.core:taffish-to-shell
       (format nil "RUN~%<taffish>~%  [[taf: echo hello]]~%")
       '("my-cmd")
       (%default-test-context))))
   t))

;;; Read-only Flow analysis. The parser and emitter own inline boundaries.
(defun %taf-flow-summary (source)
  (taffish.core:analyze-taf-flow (taffish.core:parse-taf source)))

(deftest test-taffish-flow-source-occurrences ()
  (let* ((source (format nil "<shell>~%echo '[[taf: taf-shell ]]'~%<Taffish>~%  # [[taf: ]]~%\\[[taf: taf-escaped ]]~%  [[taf: taf-a 'x]] [[taf: taf-fake]]' ]] | [[taf: taf-a ]]"))
         (view (%taf-flow-summary source))
         (steps (getf view :steps)))
    (check-equal (getf view :phase) "compile-before-body")
    (check-equal (length (getf view :issues)) 0)
    (check-equal (length steps) 2)
    (check-equal (getf (aref steps 0) :line) 6)
    (check-equal (getf (aref steps 0) :column) 3)
    (check-equal (getf (aref steps 1) :command) "taf-a")
    (check-equal (getf (aref steps 0) :pipe-to) 2)
    (check-equal (getf (aref steps 1) :pipe-from) 1)
    (check-equal (getf (aref (getf (aref steps 0) :arguments) 0) :value) "x]] [[taf: taf-fake]]")))

(deftest test-taffish-flow-compile-inputs ()
  (let* ((source (format nil "ARGS~%<!(--/-i)input>~%<(@:)step>~%RUN~%<taffish>~%[[taf: taf-child~C--compile --in \"::input::\" 'a | b' ::(@:)step:: ::*ARGV*:: '$HOME' \"$HOME\" '' ]]" #\Tab))
         (step (aref (getf (%taf-flow-summary source) :steps) 0))
         (args (getf step :arguments)))
    (check-true (getf step :explicit-compile))
    (check-equal (getf step :shell) "partial")
    (check-equal (map 'list (lambda (v) (getf v :kind)) args)
                 '("literal" "parameter" "literal" "block" "argv" "literal" "dynamic" "literal"))
    (check-equal (getf (aref args 1) :name) "input")
    (check-equal (getf (aref args 1) :quote) "double")
    (check-equal (getf (aref args 2) :value) "a | b")
    (check-equal (getf (aref args 3) :name) "step")
    (check-equal (getf (aref args 7) :value) "")))

(deftest test-taffish-flow-redirect-order ()
  (let* ((view (%taf-flow-summary
                "[[taf: taf-a ]] < input >> 'out file' 2>&1 | [[taf: taf-b ]] > \"$OUT\" 2>> error"))
         (steps (getf view :steps)) (a (aref steps 0)) (b (aref steps 1))
         (redirects (getf a :redirects)))
    (check-equal (map 'list (lambda (r) (getf r :effect)) redirects) '("read" "append" "duplicate"))
    (check-equal (getf (aref redirects 1) :target) "out file")
    (check-equal (getf (aref redirects 2) :operator) "2>&1")
    (check-equal (getf a :pipe-to) :null)
    (check-equal (getf b :pipe-from) :null)
    (check-equal (getf a :after) "|")
    (check-equal (getf b :shell) "partial")
    (check-equal (getf (aref (getf b :redirects) 0) :effect) "truncate")
    (check-equal (getf (aref (getf b :redirects) 1) :operator) "2>>")))

(deftest test-taffish-flow-no-invented-edges ()
  (let* ((view (%taf-flow-summary
                "[[taf: taf-a ]] | [[taf: taf-b ]] < other && [[taf: taf-c ]] || [[taf: taf-d ]] ; echo [[taf: taf-x ]] | [[taf: taf-y ]]"))
         (steps (getf view :steps)))
    (check-equal (length steps) 6)
    (check-equal (map 'list (lambda (s) (getf s :before)) steps)
                 '(:null "|" "&&" "||" :null "|"))
    (check-true (every (lambda (s) (eq :null (getf s :pipe-from))) steps))
    (check-equal (getf (aref steps 4) :shell) "partial")))

(deftest test-taffish-flow-stream-duplication ()
  (let* ((view (%taf-flow-summary
                "[[taf: taf-a ]] 2>&1 >> log ; [[taf: taf-b ]] >> log 2>&1 ; [[taf: taf-c ]] 2> err 1>&2 2>> next"))
         (steps (getf view :steps))
         (a (getf (aref steps 0) :streams))
         (b (getf (aref steps 1) :streams))
         (c (getf (aref steps 2) :streams))
         (log-file '(:kind "file" :path "log" :effect "append")))
    (check-equal log-file (getf a :stdout))
    (check-equal '(:kind "inherited" :channel "stdout") (getf a :stderr))
    (check-equal log-file (getf b :stdout))
    (check-equal log-file (getf b :stderr))
    (check-equal '(:kind "file" :path "err" :effect "truncate") (getf c :stdout))
    (check-equal '(:kind "file" :path "next" :effect "append") (getf c :stderr))))

(deftest test-taffish-flow-stream-pipeline ()
  (let* ((view (%taf-flow-summary
                "[[taf: taf-a ]] 2>&1 1> out | [[taf: taf-b ]] 0< 'my input' | [[taf: taf-c ]]"))
         (steps (getf view :steps))
         (a (aref steps 0)) (b (aref steps 1)) (c (aref steps 2)))
    (check-equal :null (getf a :pipe-to))
    (check-equal :null (getf b :pipe-from))
    (check-equal 3 (getf b :pipe-to))
    (check-equal '(:kind "pipe") (getf (getf a :streams) :stderr))
    (check-equal '(:kind "file" :path "out" :effect "truncate") (getf (getf a :streams) :stdout))
    (check-equal '(:kind "file" :path "my input" :effect "read") (getf (getf b :streams) :stdin))
    (check-equal '(:kind "pipe") (getf (getf b :streams) :stdout))
    (check-equal '(:kind "pipe") (getf (getf c :streams) :stdin))))

(deftest test-taffish-flow-bracket-escapes ()
  (let* ((view (%taf-flow-summary
                "[[taf: taf-a 'arg\\[1\\]' ]] < 'in\\[1\\]' > \"log\\[1\\].txt\" 2>&1"))
         (step (aref (getf view :steps) 0))
         (streams (getf step :streams)))
    (check-equal "arg\\[1\\]" (getf (aref (getf step :arguments) 0) :value))
    (check-equal '("in[1]" "log[1].txt" "1")
                 (map 'list (lambda (r) (getf r :target)) (getf step :redirects)))
    (check-equal "in[1]" (getf (getf streams :stdin) :path))
    (check-equal "log[1].txt" (getf (getf streams :stdout) :path))
    (check-equal (getf streams :stderr) (getf streams :stdout)))
  ;; Decoding outside quotes can expose a glob.
  (let ((view (%taf-flow-summary "[[taf: taf-a ]] > log\\[1\\].txt")))
    (check-equal :null (getf (aref (getf view :steps) 0) :streams))))

(deftest test-taffish-flow-multiline-context ()
  (dolist (prefix '("[[taf: taf-a ]] |" "printf a | # input" "[[taf: taf-a ]] | \\"
                    "printf a |~%# comment~%" "cat <<'END'" "cat <<-END"))
    (let* ((view (%taf-flow-summary
                  (format nil "~?~%[[taf: taf-b ]] > ghost~%END~%[[taf: taf-c ]]>real"
                          prefix nil)))
           (steps (getf view :steps))
           (b (aref steps (- (length steps) 2)))
           (c (aref steps (1- (length steps)))))
      (check-equal "taf-b" (getf b :command))
      (check-equal "partial" (getf b :shell))
      (check-equal :null (getf b :streams))
      (check-equal 0 (length (getf b :redirects)))
      (check-equal "real" (getf (getf (getf c :streams) :stdout) :path))))
  (let* ((source (format nil "echo '<<' # |~%[[taf: taf-a ]] 2>err"))
         (step (aref (getf (%taf-flow-summary source) :steps) 0)))
    (check-equal "err" (getf (getf (getf step :streams) :stderr) :path))))

(deftest test-taffish-flow-heredoc-pipeline ()
  (let* ((source (format nil "cat <<'END' |~%data~%END~%[[taf: taf-b ]] > out~%[[taf: taf-c ]] > real"))
         (steps (getf (%taf-flow-summary source) :steps))
         (b (aref steps 0)))
    (check-equal 2 (length steps))
    (check-equal "partial" (getf b :shell))
    (check-equal :null (getf b :streams))
    (check-equal :null (getf b :pipe-from))
    (check-equal 0 (length (getf b :redirects)))
    (check-equal "real" (getf (getf (getf (aref steps 1) :streams) :stdout) :path))))

(deftest test-taffish-flow-heredoc-continuation ()
  ;; A quoted delimiter disables folding. TAF decodes four backslashes to two.
  (dolist (sample '(("END" "first \\" t) ("'END'" "first \\" nil) ("\\END" "first \\" nil)
                    ("END" "first \\\\" t) ("END" "first \\\\\\\\" nil)
                    ("END" "\\" nil) ("END" "first \\~%\\" t) ("END" "\\~%\\" nil)))
    (destructuring-bind (delimiter body joined) sample
      (let* ((source (format nil "cat <<~A~%~?~%END~%[[taf: taf-b ]] > out~%~:[~;END~%~][[taf: taf-c ]] > real"
                             delimiter body nil joined))
             (steps (getf (%taf-flow-summary source) :steps))
             (b (aref steps 0)))
        (check-equal (if joined "partial" "simple") (getf b :shell))
        (if joined
            (progn
              (check-equal :null (getf b :streams))
              (check-equal 0 (length (getf b :redirects))))
            (check-equal "out" (getf (getf (getf b :streams) :stdout) :path)))
        (check-equal "real" (getf (getf (getf (aref steps 1) :streams) :stdout) :path))))))

(deftest test-taffish-flow-stream-unknown ()
  (dolist (source '("[[taf: taf-a ]] > \"$OUT\"" "[[taf: taf-a ]] 2>&3"
                    "[[taf: taf-a ::$1:: ]] > out" "echo [[taf: taf-a ]]"
                    "[[taf: taf-a ]] > $(path)" "[[taf: taf-a ]]2>log"))
    (let ((step (aref (getf (%taf-flow-summary source) :steps) 0)))
      (check-equal "partial" (getf step :shell))
      (check-equal :null (getf step :streams))))
  (let ((steps (getf (%taf-flow-summary "[[taf: taf-a ]] |& [[taf: taf-b ]]") :steps)))
    (check-equal 2 (length steps))
    (check-true (every (lambda (s) (eq :null (getf s :streams))) steps))))

(deftest test-taffish-flow-unresolved-source ()
  (let* ((view (%taf-flow-summary
                (format nil "[[taf: taf-::suffix=alias:: ]]~%[[taf: taf-oops~%[[taf: taf-ok ]]")))
         (steps (getf view :steps)))
    (check-equal (length steps) 2)
    (check-equal (getf (aref steps 0) :command) :null)
    (check-equal (getf (aref steps 1) :command) "taf-ok")
    (check-equal (getf (aref (getf view :issues) 0) :line) 2)))

(deftest test-taffish-flow-conditional-redirects ()
  (let* ((view (%taf-flow-summary "if [[taf: taf-report ]] <input >> \"$log\" 2>&1; then echo done; fi"))
         (step (aref (getf view :steps) 0))
         (redirects (getf step :redirects)))
    (check-equal (getf step :control) "if")
    (check-equal (getf step :after) ";")
    (check-equal (map 'list (lambda (r) (getf r :target)) redirects) '("input" "$log" "1"))
    (check-equal (getf (aref redirects 1) :kind) "dynamic")
    (check-equal (getf (aref redirects 2) :effect) "duplicate")))
