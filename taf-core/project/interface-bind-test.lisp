(in-package :han.test)

(defun %iv-test-document ()
  (han.json:read-json-file
   (asdf:system-relative-pathname :taffish.dev "test/taf-project/interface-v1.cwl")))

(defun %iv-test-scene (doc)
  (aref (gethash "scenarios" (gethash "taffish:form" doc)) 0))

(defun %invocation-test-document (&optional parameter)
  (let ((doc (%iv-test-document)))
    (when parameter
      (let* ((extra (han.json:parse-json parameter))
             (scene (%iv-test-scene doc))
             (ref (han.json:json-object (cons "input" (gethash "id" extra))))
             (binding (gethash "inputBinding" extra)))
        (setf (gethash "inputs" doc) (concatenate 'vector (gethash "inputs" doc) (vector extra))
              (gethash "inputs" scene) (concatenate 'vector (gethash "inputs" scene) (vector ref)))
        (when (and binding (gethash "valueFrom" binding))
          (setf (gethash "requirements" doc)
                (vector (han.json:json-object
                         (cons "class" "InlineJavascriptRequirement")
                         (cons "expressionLib" (vector taf.core::+cwl-encoding-library-v1+))))))))
    doc))

(defun %invocation-test-plan (document raw &optional (entry "main") (scenario "count"))
  (taf.core:plan-interface-invocation document entry scenario
                                      (if (stringp raw) (han.json:parse-json raw) raw)))

(defun %invocation-test-blocked (plan expected)
  (check-equal expected (getf plan :status))
  (check-true (plusp (length (getf plan :diagnostics))))
  (check-true (zerop (length (getf plan :argv)))))

(deftest test-interface-plan-defaults-types-and-ids ()
  (let* ((d (%invocation-test-document))
         (raw (han.json:parse-json "{\"sample_count\":null,\"quiet\":false}"))
         (plan (%invocation-test-plan d raw "#main")))
    (check-equal "ready" (getf plan :status))
    (check-equal '("taf-contract-demo" "--count" "1") (coerce (getf plan :argv) 'list))
    (check-equal :null (gethash "sample_count" raw))
    (check-equal 1 (gethash "sample_count" (getf plan :effective)))
    (check-equal '("sample_count") (coerce (getf plan :emitted) 'list))
    (check-equal "stdout" (gethash "kind" (aref (getf plan :results) 0)))
    (check-equal '("taf-contract-demo" "--count" "0" "--quiet")
                 (coerce (getf (%invocation-test-plan d "{\"sample_count\":0,\"quiet\":true}")
                               :argv) 'list))
    (dolist (value '("[]" "{\"no_such_input\":true}" "{\"sample_count\":\"1\"}"
                     "{\"sample_count\":-1}" "{\"quiet\":0}" "{\"quiet\":[]}"))
      (%invocation-test-blocked (%invocation-test-plan d value) "invalid"))
    (%invocation-test-blocked (%invocation-test-plan d "{}" "not-here") "invalid")
    (%invocation-test-blocked (%invocation-test-plan d "{}" "#main" "missing") "invalid")
    (%invocation-test-blocked (%invocation-test-plan d "{}" "" "") "needs_input")))

(deftest test-interface-plan-scene-and-native-rules ()
  (let* ((d (%invocation-test-document))
         (scene (aref (gethash "scenarios" (gethash "taffish:form" d)) 0))
         (rule (han.json:parse-json
                "{\"key\":\"limit\",\"doc\":\"Choose at most two.\",\"severity\":\"error\",
                  \"when\":{\"op\":\"supplied\",\"ref\":{\"input\":\"quiet\"}},
                  \"assert\":{\"op\":\"le\",\"ref\":{\"input\":\"sample_count\"},\"value\":2},
                  \"evidence\":[\"fixture\"]}")))
    (setf (gethash "rules" scene) (vector rule))
    (check-equal "ready" (getf (%invocation-test-plan d "{\"sample_count\":3}") :status))
    (%invocation-test-blocked (%invocation-test-plan d "{\"sample_count\":3,\"quiet\":false}") "invalid")
    (setf (gethash "severity" rule) "warning")
    (let ((p (%invocation-test-plan d "{\"sample_count\":3,\"quiet\":true}")))
      (check-equal "ready" (getf p :status))
      (check-equal "warning" (gethash "severity" (aref (getf p :diagnostics) 0))))
    (%invocation-test-blocked (%invocation-test-plan d "{\"sample_count\":-1}") "invalid")))

(deftest test-interface-plan-fixed-encoding-and-order ()
  (let* ((d (%invocation-test-document
             "{\"id\":\"labels\",\"type\":\"string[]?\",\"inputBinding\":
              {\"prefix\":\"--labels\",\"valueFrom\":\"$(tf_csv_word_v1(self))\"}}"))
         (p (%invocation-test-plan d "{\"labels\":[\"A,B\",\"one two\",\"a\\\"b\",\"a'b\"]}")))
    (check-equal '("taf-contract-demo" "--labels" "'\"A,B\",\"one two\",\"a\"\"b\",\"a'\"'\"'b\"'"
                   "--count" "1")
                 (coerce (getf p :argv) 'list))
    (check-equal '("taf-contract-demo" "--count" "1")
                 (coerce (getf (%invocation-test-plan d "{\"labels\":[]}") :argv) 'list))
    (dolist (value '("a|b" "a;b" "$(" "a&b" "a<b" "a>b" "a`b"))
      (%invocation-test-blocked
       (%invocation-test-plan d (han.json:json-object (cons "labels" (vector value))))
       "unsupported"))
    (setf (gethash "expressionLib" (aref (gethash "requirements" d) 0)) #("not the fixed library"))
    (%invocation-test-blocked (%invocation-test-plan d "{\"labels\":[\"a\"]}") "unsupported")))

(deftest test-interface-plan-resource-paths-and-transport ()
  (let* ((d (%invocation-test-document
             "{\"id\":\"src\",\"type\":\"File?\",\"inputBinding\":
               {\"position\":1,\"valueFrom\":\"$(tf_word_v1(self.path))\"}}"))
         (p (%invocation-test-plan d "{\"src\":{\"class\":\"File\",\"path\":\"文件 A.txt\"}}")))
    (check-equal '("taf-contract-demo" "--count" "1" "'文件 A.txt'") (coerce (getf p :argv) 'list))
    (check-equal '("文件 A.txt") (coerce (getf p :input-paths) 'list))
    (%invocation-test-blocked
     (%invocation-test-plan d "{\"src\":{\"class\":\"File\",\"location\":\"path\"}}") "needs_resource")
    (dolist (raw '("{\"src\":{\"class\":\"File\",\"path\":\"-option\"}}"
                   "{\"src\":{\"class\":\"File\",\"path\":\"a\\nb\"}}"))
      (%invocation-test-blocked (%invocation-test-plan d raw) "unsupported"))
    (setf (gethash "baseCommand" d) #("taf-contract-demo" "static|fragment"))
    (%invocation-test-blocked (%invocation-test-plan d "{}") "unsupported")))

(deftest test-interface-plan-conditional-destination ()
  (let* ((d (%invocation-test-document
             "{\"id\":\"out\",\"type\":\"string?\",\"taffish:inputRole\":\"output-path\",
              \"inputBinding\":{\"prefix\":\"--out\",\"valueFrom\":\"$(tf_word_v1(self))\"}}"))
         (form (gethash "taffish:form" d))
         (to-file (han.json:parse-json
                   "{\"op\":\"all\",\"args\":[{\"op\":\"defined\",\"ref\":{\"input\":\"out\"}},
                     {\"op\":\"ne\",\"ref\":{\"input\":\"out\"},\"value\":\"-\"}]}"))
         (stream (aref (gethash "results" form) 0))
         (file (han.json:parse-json
                "{\"key\":\"table\",\"kind\":\"file\",\"quantity\":\"one\",\"label\":\"table\",
                  \"doc\":\"May truncate\",\"pathFrom\":{\"input\":\"out\"},\"evidence\":[\"fixture\"]}")))
    (setf (gethash "when" file) to-file
          (gethash "when" stream) (han.json:json-object (cons "op" "not") (cons "arg" to-file))
          (gethash "results" form) (vector stream file)
          (gethash "results" (aref (gethash "scenarios" form) 0)) #("text" "table"))
    (dolist (raw '("{}" "{\"out\":\"-\"}"))
      (let ((p (%invocation-test-plan d raw)))
        (check-equal nil (getf p :collection-restriction))
        (check-equal "stdout" (gethash "kind" (aref (getf p :results) 0)))
        (check-equal 0 (length (getf p :output-paths)))))
    (let ((p (%invocation-test-plan d "{\"out\":\"example table\"}")))
      (check-equal nil (getf p :collection-restriction))
      (check-equal "example table" (gethash "path" (aref (getf p :results) 0)))
      (check-equal '("example table") (coerce (getf p :output-paths) 'list)))
    (%invocation-test-blocked (%invocation-test-plan d "{\"out\":\"\"}") "invalid")))

(deftest test-interface-plan-uncollectable-results-keep-preview ()
  (let* ((d (%invocation-test-document
             "{\"id\":\"out\",\"type\":\"string?\",\"taffish:inputRole\":\"output-path\",
               \"inputBinding\":{\"prefix\":\"--out\"}}"))
         (card (aref (gethash "results" (gethash "taffish:form" d)) 0)))
    (flet ((preview (raw)
             (let ((p (%invocation-test-plan d raw)))
               (check-equal "ready" (getf p :status))
               (check-true (plusp (length (getf p :argv))))
               (check-true (plusp (length (getf p :collection-restriction)))))))
      (preview "{\"out\":\"uncatalogued\"}")
      (setf (gethash "kind" card) "stderr")
      (check-equal nil (getf (%invocation-test-plan d "{}") :collection-restriction))
      (setf (gethash "kind" card) "file")
      (preview "{}")
      (setf (gethash "pathFrom" card) (han.json:parse-json "{\"input\":\"out\"}"))
      (dolist (quantity '("one-or-more" "zero-or-more" "zero-or-one" "unknown"))
        (setf (gethash "quantity" card) quantity)
        (preview "{\"out\":\"derived\"}"))
      (setf (gethash "quantity" card) "one"
            (gethash "kind" card) "directory")
      (preview "{\"out\":\"dir\"}")
      (setf (gethash "inputs" d) (concatenate 'vector (gethash "inputs" d)
                                              (vector (han.json:parse-json
                                                       "{\"id\":\"threshold\",\"type\":\"int?\"}")))
            (gethash "kind" card) "file"
            (gethash "when" card) (han.json:parse-json
                                    "{\"op\":\"gt\",\"ref\":{\"input\":\"threshold\"},\"value\":0}"))
      (preview "{}")
      (let* ((plan (%invocation-test-plan d "{}"))
             (report (getf plan :assessment)))
        (check-equal 0 (length (getf plan :results)))
        (check-equal "withheld" (gethash "prediction" report))
        (check-true (gethash "unknown" (gethash "text" (gethash "resultStates" report))))))))

(deftest test-interface-plan-unbound-and-unknown-emission ()
  (let* ((d (%invocation-test-document "{\"id\":\"extra\",\"type\":\"string?\"}"))
         (form (gethash "taffish:form" d)))
    (check-equal "ready" (getf (%invocation-test-plan d "{}") :status))
    (%invocation-test-blocked (%invocation-test-plan d "{\"extra\":\"value\"}") "unsupported")
    (setf (gethash "rules" form)
          (vector (han.json:parse-json
                   "{\"key\":\"not-emitted\",\"doc\":\"No flag.\",\"severity\":\"error\",
                     \"assert\":{\"op\":\"not\",\"arg\":{\"op\":\"emitted\",\"ref\":{\"input\":\"extra\"}}},
                     \"evidence\":[\"fixture\"]}")))
    (%invocation-test-blocked (%invocation-test-plan d "{\"extra\":\"value\"}") "unsupported")))

(deftest test-interface-plan-limits-and-literal-positions ()
  (let* ((d (%invocation-test-document
             "{\"id\":\"nums\",\"type\":\"int[]?\",\"inputBinding\":
              {\"position\":-2,\"prefix\":\"--n=\",\"separate\":false,\"itemSeparator\":\",\"}}"))
         (values (han.json:json-object (cons "nums" #(3 7)))))
    ;; Logical words can be joined, but this wrapper transport is narrower.
    (let ((plan (%invocation-test-plan d values)))
      (%invocation-test-blocked plan "unsupported")
      (check-equal '("taf-contract-demo" "--n=3,7" "--count" "1")
                   (coerce (gethash "words" (getf plan :assessment)) 'list)))
    (setf (gethash "nums" values) (make-array 4097 :initial-element 1))
    (let ((plan (%invocation-test-plan d values)))
      (%invocation-test-blocked plan "unsupported")
      (check-false (gethash "fullWords" (getf plan :assessment))))
    (setf (gethash "nums" values) #(1 2 3)
          (gethash "itemSeparator" (gethash "inputBinding" (aref (gethash "inputs" d) 2)))
          (make-string 17000 :initial-element #\,))
    (let ((plan (%invocation-test-plan d values)))
      (%invocation-test-blocked plan "unsupported")
      (check-false (gethash "fullWords" (getf plan :assessment))))))

(deftest test-interface-plan-missing-file-vs-empty-array ()
  (let* ((d (%invocation-test-document
             "{\"id\":\"files\",\"type\":\"string[]\",\"default\":[],
               \"taffish:inputRole\":\"input-path-or-stdin\",
               \"inputBinding\":{\"position\":10,\"valueFrom\":\"$(tf_words_v1(self))\"}}"))
         (scene (aref (gethash "scenarios" (gethash "taffish:form" d)) 0))
         (example (aref (gethash "examples" scene) 0)))
    (setf (gethash "rules" scene)
          (vector (han.json:parse-json
                   "{\"key\":\"files\",\"doc\":\"At least one file.\",\"severity\":\"error\",
                     \"assert\":{\"op\":\"count\",\"ref\":{\"input\":\"files\"},\"min\":1},
                     \"evidence\":[\"fixture\"]}"))
          (gethash "common" scene) #()
          (gethash "values" example)
          (han.json:parse-json "[{\"ref\":{\"input\":\"files\"},\"value\":[\"data.txt\"]}]"))
    ;; The default is an empty array, which fails the hard count rule.
    (%invocation-test-blocked (%invocation-test-plan d "{}") "invalid")
    (remhash "default" (aref (gethash "inputs" d) 2))
    (%invocation-test-blocked (%invocation-test-plan d "{}") "needs_input")
    (%invocation-test-blocked (%invocation-test-plan d "{\"files\":[]}") "invalid")
    (%invocation-test-blocked (%invocation-test-plan d "{\"files\":[\"-\"]}") "unsupported")
    (let ((p (%invocation-test-plan d "{\"files\":[\"a b\",\"b c\"]}")))
      (check-equal '("a b" "b c") (coerce (getf p :input-paths) 'list))
      (check-equal '("taf-contract-demo" "--count" "1" "'a b'" "'b c'")
                   (coerce (getf p :argv) 'list)))))

(deftest test-interface-plan-no-implicit-input-stream ()
  (let* ((d (%invocation-test-document))
         (scene (aref (gethash "scenarios" (gethash "taffish:form" d)) 0))
         (example (aref (gethash "examples" scene) 0)))
    (setf (gethash "stdin" (gethash "context" scene)) "required"
          (gethash "stdin" (gethash "context" example))
          (han.json:parse-json "{\"provided\":true,\"sourceHint\":\"upstream\"}"))
    (let ((p (%invocation-test-plan d "{}")))
      (%invocation-test-blocked p "needs_resource")
      (check-true (gethash "streamMissing" (getf p :assessment)))
      (check-equal "stdin" (gethash "field" (aref (getf p :diagnostics) 0))))))

;;;; These cases exercise the logical evaluator independently of wrapper transport.

(defun %iv-test-assess (raw &key (doc (%iv-test-document)) context)
  (taf.core:with-interface-number-tokens
    (taf.core:evaluate-interface-invocation doc "main" "count"
                                             (taf.core:parse-unique-json raw)
                                             (when context (han.json:parse-json context)))))

(defun %iv-test-one (input &optional rule)
  (let* ((doc (%iv-test-document))
         (param (han.json:parse-json input))
         (form (gethash "taffish:form" doc))
         (scene (%iv-test-scene doc)))
    (setf (gethash "inputs" doc) (vector param)
          (gethash "rules" form) #()
          (gethash "inputs" scene) (vector (han.json:json-object (cons "input" (gethash "id" param)))))
    (when rule
      (setf (gethash "rules" scene)
            (vector (han.json:json-object
                     (cons "key" "guard") (cons "severity" "error") (cons "doc" "Check this value.")
                     (cons "assert" (han.json:parse-json rule))))))
    doc))

(deftest test-interface-plan-v1-values-and-transport ()
  (let* ((doc (%iv-test-document))
         (plan (%invocation-test-plan doc "{\"quiet\":false,\"sample_count\":null}"))
         (a (getf plan :assessment)))
    (check-equal "ready" (getf plan :status))
    (check-false (getf plan :collection-restriction))
    (check-equal '("taf-contract-demo" "--count" "1") (coerce (getf plan :argv) 'list))
    (check-equal '("explicit-null" t) (coerce (gethash "sample_count" (gethash "origins" a)) 'list))
    (check-true (gethash "quiet" (gethash "defined" a)))
    (check-false (gethash "quiet" (gethash "emitted" a)))
    (check-false (gethash "authorized" a))
    (check-equal "preview" (gethash "state" a))
    (check-equal "invalid" (gethash "state" (%iv-test-assess "{\"sample_count\":-1}")))
    (check-equal "invalid" (gethash "state" (%iv-test-assess "{\"quiet\":0}")))
    (check-equal :null (gethash "words" (%iv-test-assess "{}" :context "{\"complete\":false}")))
    (setf (gethash "baseCommand" doc) #("taf-contract-demo" "two words"))
    (let ((blocked (%invocation-test-plan doc "{}")))
      (%invocation-test-blocked blocked "unsupported")
      (check-true (gethash "fullWords" (getf blocked :assessment))))))

(deftest test-interface-plan-v1-equivalent-guards ()
  (dolist (expr '("{\"op\":\"eq\",\"ref\":{\"input\":\"n\"},\"value\":3}"
                  "{\"op\":\"not\",\"arg\":{\"op\":\"ne\",\"ref\":{\"input\":\"n\"},\"value\":3}}"))
    (let ((doc (%iv-test-one "{\"id\":\"n\",\"type\":\"int?\",\"inputBinding\":{}}" expr)))
      (check-equal "needs_input" (gethash "state" (%iv-test-assess "{}" :doc doc)))
      (check-equal "needs_input" (gethash "state" (%iv-test-assess "{\"n\":null}" :doc doc)))
      (check-equal "invalid" (gethash "state" (%iv-test-assess "{\"n\":0}" :doc doc)))
      (check-equal "preview" (gethash "state" (%iv-test-assess "{\"n\":3}" :doc doc)))
      (let ((r (%iv-test-assess "{\"n\":true}" :doc doc)))
        (check-equal "invalid" (gethash "state" r))
        (check-equal "unknown" (gethash "use/guard" (gethash "ruleStates" r)))))))

(deftest test-interface-plan-v1-omission-vs-outside ()
  (let* ((doc (%iv-test-document)) (scene (%iv-test-scene doc)))
    (setf (gethash "inputs" scene) (subseq (gethash "inputs" scene) 0 1))
    (check-equal "guided" (gethash "scope" (%iv-test-assess "{\"quiet\":false}" :doc doc)))
    (let ((a (%iv-test-assess "{\"quiet\":true}" :doc doc)))
      (check-equal "custom" (gethash "scope" a))
      (check-true (gethash "fullWords" a))
      (check-false (gethash "predict" a)))
    (setf (gethash "inputScope" scene) "open")
    (check-equal "unconfirmed" (gethash "scope" (%iv-test-assess "{\"quiet\":true}" :doc doc)))
    (setf (gethash "inputScope" scene) "closed"
          (gethash "inputs" scene) #())
    (check-equal "descriptor_error" (gethash "state" (%iv-test-assess "{}" :doc doc)))))

(deftest test-interface-plan-v1-array-pending-and-order ()
  (let ((doc (%iv-test-one
              "{\"id\":\"items\",\"type\":\"string[]\",\"inputBinding\":{}}"
              "{\"op\":\"all\",\"args\":[{\"op\":\"count\",\"ref\":{\"input\":\"items\"},\"min\":2,\"max\":2},
                {\"op\":\"itemEquals\",\"ref\":{\"input\":\"items\"},\"index\":1,\"value\":\"-\"},
                {\"op\":\"occurrences\",\"ref\":{\"input\":\"items\"},\"value\":\"-\",\"min\":1,\"max\":1},
                {\"op\":\"not\",\"arg\":{\"op\":\"itemEquals\",\"ref\":{\"input\":\"items\"},\"index\":0,\"value\":\"\"}}]}")))
    (dolist (raw '("{\"items\":[\"-\",\"a\"]}" "{\"items\":[\"-\",\"-\"]}" "{\"items\":[\"a\"]}"
                   "{\"items\":[\"a\",\"b\"]}" "{\"items\":[\"a\",\"-\",\"b\"]}"))
      (check-equal "invalid" (gethash "state" (%iv-test-assess raw :doc doc))))
    (check-true (gethash "predict" (%iv-test-assess "{\"items\":[\"a\",\"-\"]}" :doc doc)))
    (let ((a (%iv-test-assess "{\"items\":[\"a\"]}" :doc doc :context "{\"pendingIndex\":1}")))
      (check-equal "unknown" (gethash "state" a))
      (check-true (gethash "pending" a))
      (check-false (gethash "fullWords" a)))
    (check-true (gethash "invalid" (%iv-test-assess "{\"items\":[\"\"]}" :doc doc
                                                   :context "{\"pendingIndex\":1}")))))

(deftest test-interface-plan-v1-precise-number-spelling ()
  (let ((doc (%iv-test-one "{\"id\":\"n\",\"type\":\"double\",\"inputBinding\":{}}")))
    (dolist (token '("1.25" "61.0" "-0.0" "0.0001"))
      (let ((a (%iv-test-assess (format nil "{\"n\":~A}" token) :doc doc)))
        (check-equal token (gethash "n" (gethash "lexemes" a)))
        (check-equal token (aref (gethash "words" a) 1))))
    (dolist (token '("1.250" "1.250e-9" "1.2500000000000000001" "0.00001"))
      (let ((a (%iv-test-assess (format nil "{\"n\":~A}" token) :doc doc)))
        (check-equal "unsupported" (gethash "binding" a))
        (check-equal :null (gethash "words" a)))))
  (let ((doc (%iv-test-one "{\"id\":\"n\",\"type\":\"long\",\"inputBinding\":{}}")))
    (check-equal "9007199254740993"
                 (aref (gethash "words" (%iv-test-assess "{\"n\":9007199254740993}" :doc doc)) 1))
    (check-equal "invalid" (gethash "binding" (%iv-test-assess "{\"n\":9223372036854775808}" :doc doc)))))

(deftest test-interface-plan-v1-resource-stream-and-collision ()
  (let* ((doc (%iv-test-one "{\"id\":\"source\",\"type\":\"File\"}"))
         (scene (%iv-test-scene doc)))
    (setf (gethash "stdin" (gethash "context" scene)) "required"
          (gethash "stdin" doc) "$(inputs.source.path)")
    (check-equal "needs_input" (gethash "state" (%iv-test-assess "{}" :doc doc)))
    (let ((a (%iv-test-assess "{\"source\":{\"class\":\"File\",\"location\":\"x\"}}" :doc doc)))
      (check-equal "needs_resource" (gethash "state" a))
      (check-false (gethash "source" (gethash "emitted" a))))
    (let ((raw "{\"source\":{\"class\":\"File\",\"path\":\"x\"}}"))
      (check-equal "preview" (gethash "state" (%iv-test-assess raw :doc doc)))
      (check-equal "invalid" (gethash "state" (%iv-test-assess raw :doc doc :context "{\"stdin\":\"mapped\"}"))))
    (remhash "stdin" doc)
    (setf (gethash "inputs" doc) #())
    (let ((a (%iv-test-assess "{}" :doc doc)))
      (check-true (gethash "streamMissing" a))
      (check-true (gethash "fullWords" a))
      (check-false (gethash "predict" a)))))

(deftest test-interface-plan-v1-lossless-list-and-fixed-library ()
  (let ((doc (%iv-test-one
              "{\"id\":\"x\",\"type\":\"string[]\",\"inputBinding\":{\"itemSeparator\":\"::\"}}"))
        (context "{\"preserveElements\":true,\"listDecoder\":\"literal-left-preserve-empty\"}"))
    (check-equal "unsupported" (gethash "binding" (%iv-test-assess "{\"x\":[\"a:\",\"b\"]}"
                                                                   :doc doc :context context)))
    (check-equal "a:::b" (aref (gethash "words" (%iv-test-assess "{\"x\":[\"a\",\":b\"]}"
                                                               :doc doc :context context)) 1))
    (check-equal "" (aref (gethash "words" (%iv-test-assess "{\"x\":[\"\"]}" :doc doc :context context)) 1))
    (check-equal 1 (length (gethash "words" (%iv-test-assess "{\"x\":[]}" :doc doc :context context)))))
  (let ((doc (%iv-test-one
              "{\"id\":\"x\",\"type\":\"string[]\",\"inputBinding\":{\"valueFrom\":\"$(tf_words_v1(self))\"}}")))
    (check-equal "unsupported" (gethash "binding" (%iv-test-assess "{\"x\":[\"a\"]}" :doc doc)))
    (setf (gethash "requirements" doc)
          (vector (han.json:json-object
                   (cons "class" "InlineJavascriptRequirement")
                   (cons "expressionLib" (vector taf.core::+cwl-encoding-library-v1+)))))
    (check-equal '("taf-contract-demo" "'x y'" "'a'\"'\"'b'")
                 (coerce (gethash "words" (%iv-test-assess "{\"x\":[\"x y\",\"a'b\"]}" :doc doc)) 'list))
    (check-equal "unsupported" (gethash "binding" (%iv-test-assess "{\"x\":[\"x|y\"]}" :doc doc)))))

(deftest test-interface-plan-resource-diagnostic-location ()
  (flet ((check-input (param raw path &rest hints)
           (let* ((a (%iv-test-assess raw :doc (%iv-test-one param)))
                  (note (find "invalid" (gethash "diagnostics" a) :test #'equal
                              :key (lambda (n) (gethash "code" n)))))
             (check-equal "invalid" (gethash "state" a))
             (check-equal path (gethash "field" note))
             (check-false (search "private" (gethash "message" note)))
             (dolist (hint hints) (check-true (search hint (gethash "message" note)))))))
    (let ((files "{\"id\":\"x\",\"type\":\"File[]?\",\"inputBinding\":{}}"))
      (check-input files "{\"x\":\"private\"}" "x" "File[]" "or null" "string" "[{\"class\":\"File\"")
      (check-input files "{\"x\":[false]}" "x" "Item [0]" "boolean" "example.nwk")
      (check-input files "{\"x\":[{\"class\":\"File\",\"path\":\"a\"},\"private\"]}"
                   "x" "Item [1]" "File" "string"))
    (check-input "{\"id\":\"rows\",\"type\":{\"type\":\"array\",\"items\":{\"type\":\"record\",
                   \"fields\":[{\"name\":\"a.b\",\"type\":\"Directory?\",\"inputBinding\":{}}]}}}"
                 "{\"rows\":[{\"a.b\":\"private\"}]}" "rows/0/a.b" "Directory" "or null" "example-dir")))

(deftest test-interface-plan-v1-record-and-list-mapping ()
  (let* ((doc (%iv-test-one
               "{\"id\":\"rows\",\"type\":{\"type\":\"array\",\"items\":{\"type\":\"record\",\"fields\":[
                {\"name\":\"flag\",\"type\":\"boolean\",\"inputBinding\":{\"prefix\":\"-v\"}},
                {\"name\":\"a.b\",\"type\":\"string?\",\"inputBinding\":{\"position\":1}}]}}}"))
         (a (%iv-test-assess "{\"rows\":[{\"flag\":true,\"a.b\":\"one\"},{\"flag\":true}]}" :doc doc)))
    (check-equal '("taf-contract-demo" "-v" "one" "-v") (coerce (gethash "words" a) 'list))
    (check-true (gethash "rows/0/a.b" (gethash "supplied" a)))
    (check-equal '("rows/0/flag")
                 (coerce (gethash "missing" (%iv-test-assess "{\"rows\":[{}]}" :doc doc)) 'list))
    (check-equal "invalid" (gethash "state" (%iv-test-assess "{\"rows\":[{\"flag\":true,\"a\":0}]}" :doc doc)))))

(deftest test-interface-plan-v1-risk-before-success-and-path-identity ()
  (let* ((doc (%iv-test-document))
         (form (gethash "taffish:form" doc))
         (scene (%iv-test-scene doc)))
    (setf (gethash "inputs" doc)
          (han.json:parse-json
           "[{\"id\":\"source\",\"type\":\"File\",\"inputBinding\":{\"position\":2}},
             {\"id\":\"out\",\"type\":\"string\",\"inputBinding\":{\"prefix\":\"-o\"}}]")
          (gethash "inputs" scene) (han.json:parse-json "[{\"input\":\"source\"},{\"input\":\"out\"}]")
          (gethash "rules" form) #()
          (gethash "results" form)
          (han.json:parse-json
           "[{\"key\":\"result\",\"kind\":\"file\",\"quantity\":\"one\",\"pathFrom\":{\"input\":\"out\"}}]")
          (gethash "results" scene) #("result")
          (gethash "effects" form)
          (han.json:parse-json
           "[{\"key\":\"replace\",\"kind\":\"overwrite\",\"target\":{\"input\":\"out\"}}]"))
    (let ((raw "{\"source\":{\"class\":\"File\",\"path\":\"x\"},\"out\":\"y\"}"))
      (let ((a (%iv-test-assess raw :doc doc)))
        (check-equal '("result") (coerce (gethash "results" a) 'list))
        (check-equal "y" (gethash "path" (aref (gethash "resultCards" a) 0))))
      (let ((a (%iv-test-assess raw :doc doc :context "{\"readObject\":\"a\",\"writeObject\":\"a\"}")))
        (check-equal "needs_resource" (gethash "state" a))
        (check-true (gethash "inputCollision" a))
        (check-true (gethash "fullWords" a))
        (check-false (gethash "predict" a))
        (check-equal '("replace") (coerce (gethash "risks" a) 'list)))
      (setf (gethash "gaps" (gethash "taffish:coverage" doc))
            (han.json:parse-json
             "[{\"key\":\"unverified\",\"impact\":\"prediction\",\"results\":[\"result\"]}]"))
      (let ((a (%iv-test-assess raw :doc doc)))
        (check-true (gethash "fullWords" a))
        (check-equal 0 (length (gethash "results" a)))
        (check-equal "y" (gethash "target" (aref (gethash "effects" a) 0)))))
    (let ((a (%iv-test-assess "{\"out\":\"y\"}" :doc doc)))
      (check-equal "needs_input" (gethash "state" a))
      (check-equal '("replace") (coerce (gethash "risks" a) 'list)))))

(deftest test-interface-plan-v1-risk-condition-independent-of-target ()
  (let* ((doc (%iv-test-one "{\"id\":\"file\",\"type\":\"File\",\"inputBinding\":{}}"))
         (form (gethash "taffish:form" doc)))
    (setf (gethash "effects" form)
          (han.json:parse-json
           "[{\"key\":\"sidecar\",\"kind\":\"overwrite\",\"target\":{\"input\":\"file\"}},
             {\"key\":\"edit\",\"kind\":\"modify\",\"target\":{\"input\":\"file\"},
              \"when\":{\"op\":\"defined\",\"ref\":{\"input\":\"file\"}}}]"))
    (let ((report (%iv-test-assess "{\"file\":{\"class\":\"File\"}}" :doc doc)))
      (check-equal "needs_resource" (gethash "state" report))
      (check-equal '("sidecar" "edit") (coerce (gethash "risks" report) 'list))
      (loop for card across (gethash "effects" report) do
        (check-equal "active" (gethash "condition" card))
        (check-equal :null (gethash "target" card)))
      (check-equal 0 (length (gethash "outputPaths" report)))
      (check-false (gethash "planReady" report)))
    (let ((report (%iv-test-assess "{\"file\":{\"class\":\"File\",\"path\":\"known\"}}" :doc doc)))
      (loop for card across (gethash "effects" report) do
        (check-equal "active" (gethash "condition" card))
        (check-equal "known" (gethash "target" card))))))

(deftest test-interface-plan-v1-uncertain-risk-and-unresolved-result ()
  (let* ((doc (%iv-test-one "{\"id\":\"n\",\"type\":\"int?\",\"inputBinding\":{}}"))
         (form (gethash "taffish:form" doc)))
    (setf (gethash "inputs" doc)
          (vector (aref (gethash "inputs" doc) 0)
                  (han.json:parse-json "{\"id\":\"out\",\"type\":\"string?\",\"inputBinding\":{}}"))
          (gethash "inputs" (%iv-test-scene doc)) (han.json:parse-json "[{\"input\":\"n\"},{\"input\":\"out\"}]")
          (gethash "results" form)
          (han.json:parse-json
           "[{\"key\":\"text\",\"kind\":\"file\",\"quantity\":\"one\",\"pathFrom\":{\"input\":\"out\"}}]")
          (gethash "effects" form)
          (han.json:parse-json
           "[{\"key\":\"write\",\"kind\":\"overwrite\",\"target\":{\"input\":\"out\"},
              \"when\":{\"op\":\"gt\",\"ref\":{\"input\":\"n\"},\"value\":0}}]"))
    (let ((report (%iv-test-assess "{\"n\":1}" :doc doc)))
      (check-equal "active" (gethash "condition" (aref (gethash "effects" report) 0)))
      (check-true (gethash "unknown" (gethash "text" (gethash "resultStates" report)))))
    (check-equal 0 (length (gethash "effects" (%iv-test-assess "{\"n\":0}" :doc doc))))
    (loop for input in '("{}" "{\"out\":\"known\"}") for target in '(:null "known")
          for report = (%iv-test-assess input :doc doc)
          for card = (aref (gethash "effects" report) 0) do
      (check-equal "possible" (gethash "condition" card))
      (check-equal target (gethash "target" card)))))

(deftest test-interface-plan-v1-warning-unknown-and-unsupported-binding ()
  (let* ((doc (%iv-test-one "{\"id\":\"n\",\"type\":\"int?\",\"inputBinding\":{}}"
                            "{\"op\":\"lt\",\"ref\":{\"input\":\"n\"},\"value\":2}"))
         (rule (aref (gethash "rules" (%iv-test-scene doc)) 0)))
    (setf (gethash "severity" rule) "warning")
    (let ((a (%iv-test-assess "{}" :doc doc)))
      (check-true (gethash "fullWords" a))
      (check-equal "pending_warning" (gethash "code" (aref (gethash "diagnostics" a) 0))))
    (setf (gethash "severity" rule) "error")
    (check-equal "unknown" (gethash "state" (%iv-test-assess "{}" :doc doc)))
    (setf (gethash "position" (gethash "inputBinding" (aref (gethash "inputs" doc) 0))) -1000000)
    (check-equal "unsupported" (gethash "binding" (%iv-test-assess "{\"n\":1}" :doc doc))))
  (let* ((doc (%iv-test-one "{\"id\":\"x\",\"type\":\"boolean[]\",\"inputBinding\":{}}"))
         (a (%iv-test-assess "{\"x\":[]}" :doc doc)))
    (check-equal "unsupported" (gethash "binding" a))
    (check-false (gethash "fullWords" a))))

(deftest test-interface-v1-unicode-whitespace ()
  ;; All 25 White_Space scalars, including whitespace inside a prefix.
  (let* ((doc (%iv-test-document))
         (project '(:name "contract-demo" :command-name "taf-contract-demo"
                    :version "0.1.0" :release 1 :repository-url "https://github.com/taffish/contract-demo"))
         (binding (gethash "inputBinding" (aref (gethash "inputs" doc) 0))))
    (dolist (code '(9 10 11 12 13 32 133 160 5760 8192 8193 8194 8195 8196 8197
                    8198 8199 8200 8201 8202 8232 8233 8239 8287 12288))
      (let ((space (string (han.host:unicode-scalar-char code))))
        (setf (gethash "taffish:entryBasis" doc) space
              (gethash "prefix" binding) "--count")
        (handler-case (progn (taf.core::%check-interface-document doc project)
                             (error "Accepted whitespace U+~4,'0X as an entry basis" code))
          (taf.core::%interface-problem (c)
            (check-equal "invalid" (taf.core::%interface-issue-name c))
            (check-equal "/taffish:entryBasis" (taf.core::%interface-issue-location c))))
        (setf (gethash "taffish:entryBasis" doc) "One entry."
              (gethash "prefix" binding) (concatenate 'string "--co" space "unt"))
        (let ((report (%iv-test-assess "{}" :doc doc)))
          (check-equal "unsupported" (gethash "binding" report))
          (check-false (gethash "fullWords" report))
          (check-equal :null (gethash "words" report)))
        (%invocation-test-blocked (%invocation-test-plan doc "{}") "unsupported"))))
  ;; A literal argument or mapped filename must never be trimmed as prose.
  (let* ((doc (%iv-test-one "{\"id\":\"f\",\"type\":\"File\",\"inputBinding\":{}}"))
         (report (%iv-test-assess "{\"f\":{\"class\":\"File\",\"path\":\"\\u3000\"}}" :doc doc))
         (filename (string (han.host:unicode-scalar-char #x3000))))
    (check-equal (list "taf-contract-demo" filename) (coerce (gethash "words" report) 'list))
    (check-equal (list filename) (coerce (gethash "inputPaths" report) 'list))))

(deftest test-interface-profile-gates-check-and-both-apis ()
  (dolist (profile (list "help-v1-draft2" "help-v1-draft3" "help-v1-draft4" "help-v1-draft5"
                         "help-v2" "HELP-V1" " help-v1" "help-v1 " "help-v1+" "xhelp-v1" ""
                         :absent :null #() (han.json:make-json-object) 1 t nil))
    (let ((doc (%iv-test-document))
          (expected (if (stringp profile) "unsupported" "invalid")))
      (if (eq profile :absent)
          (remhash "taffish:profile" doc)
          (setf (gethash "taffish:profile" doc) profile))
      (dolist (state '("ready" "template"))
        (setf (gethash "taffish:status" doc) state)
        (handler-case (progn (taf.core::%check-interface-document doc nil) (check-true nil))
          (taf.core::%interface-problem (c)
            (check-true (typep c 'simple-error))
            (check-equal expected (taf.core::%interface-issue-name c))
            (check-equal "/taffish:profile" (taf.core::%interface-issue-location c))))
        (dolist (entry '("main" ""))
          (let ((plan (%invocation-test-plan doc "{}" entry (if (equal entry "") "" "count"))))
            (%invocation-test-blocked plan expected)
            (check-equal "profile" (gethash "code" (aref (getf plan :diagnostics) 0)))
            (check-equal "/taffish:profile" (gethash "field" (aref (getf plan :diagnostics) 0)))
            (check-false (getf plan :assessment))
            (dolist (key '(:results :input-paths :output-paths :emitted))
              (check-equal 0 (length (getf plan key)))))
          (check-error (error)
            (taf.core:evaluate-interface-invocation doc entry "count" (han.json:make-json-object))))))))

(deftest test-interface-plan-requires-formal-identity ()
  (let* ((doc (%iv-test-document))
         (app (gethash "taffish:app" doc)))
    (setf (gethash "name" app) (gethash "appName" app))
    (remhash "appName" app)
    (%invocation-test-blocked (%invocation-test-plan doc "{}") "invalid")
    (check-error (error) (%iv-test-assess "{}" :doc doc))))

(deftest test-interface-plan-v1-unmapped-resources ()
  (dolist (kind '("File" "Directory"))
    (let* ((doc (%iv-test-one (format nil "{\"id\":\"src\",\"type\":\"~A\",\"inputBinding\":{}}" kind)))
           (a (%iv-test-assess (format nil "{\"src\":{\"class\":\"~A\"}}" kind) :doc doc)))
      (check-equal "needs_resource" (gethash "state" a))
      (check-true (gethash "inputValid" a))
      (check-true (gethash "src" (gethash "defined" a)))
      (check-true (gethash "unknown" (gethash "src" (gethash "emitted" a))))
      (check-equal :null (gethash "words" a))
      (check-false (gethash "predict" a))
      (dolist (bad '("{\"src\":{\"resourceHint\":\"demo\"}}" "{\"src\":{\"class\":\"Other\"}}"
                     "{\"src\":{\"class\":\"File\",\"extra\":1}}"))
        (check-equal "invalid" (gethash "state" (%iv-test-assess bad :doc doc))))))
  (let ((doc (%iv-test-one "{\"id\":\"src\",\"type\":\"File[]\",\"inputBinding\":{}}")))
    (check-equal "needs_resource"
                 (gethash "state" (%iv-test-assess "{\"src\":[{\"class\":\"File\"}]}" :doc doc)))))

(deftest test-interface-plan-v1-inactive-guard ()
  (let* ((doc (%iv-test-one "{\"id\":\"n\",\"type\":\"int?\",\"inputBinding\":{}}"
                            "{\"op\":\"defined\",\"ref\":{\"input\":\"n\"}}"))
         (rule (aref (gethash "rules" (%iv-test-scene doc)) 0))
         (guard (han.json:parse-json
                 "{\"op\":\"all\",\"args\":[{\"op\":\"defined\",\"ref\":{\"input\":\"n\"}},
                    {\"op\":\"gt\",\"ref\":{\"input\":\"n\"},\"value\":0}]}")))
    (setf (gethash "when" rule) guard)
    (let ((a (%iv-test-assess "{}" :doc doc)))
      (check-equal "inactive" (gethash "use/guard" (gethash "ruleStates" a)))
      (check-equal "preview" (gethash "state" a))
      (check-equal 0 (length (gethash "diagnostics" a))))
    ;; For an assertion, both the known false and the unresolved operand matter.
    (remhash "when" rule)
    (setf (gethash "assert" rule) guard)
    (let ((a (%iv-test-assess "{}" :doc doc)))
      (check-equal "fail" (gethash "use/guard" (gethash "ruleStates" a)))
      (check-equal 2 (length (gethash "diagnostics" a))))))

(deftest test-interface-plan-v1-directory-effect ()
  (let* ((doc (%iv-test-one "{\"id\":\"dir\",\"type\":\"string\",\"taffish:inputRole\":\"directory-path\",\"inputBinding\":{}}"))
         (form (gethash "taffish:form" doc))
         (effect (han.json:parse-json
                  "{\"key\":\"work\",\"kind\":\"modify\",\"doc\":\"May overwrite.\",\"target\":{\"input\":\"dir\"}}"))
         (raw "{\"dir\":\"tmp\"}"))
    (setf (gethash "effects" form) (vector effect))
    (let ((report (%iv-test-assess raw :doc doc)))
      (check-equal "preview" (gethash "state" report))
      (check-equal 0 (length (gethash "inputPaths" report)))
      (check-equal '("tmp") (coerce (gethash "outputPaths" report) 'list))
      (check-equal 1 (length (gethash "risks" report))))
    (setf (gethash "inputs" doc)
          (concatenate 'vector (gethash "inputs" doc)
                       (vector (han.json:parse-json "{\"id\":\"src\",\"type\":\"Directory\",\"inputBinding\":{}}")))
          (gethash "inputs" (%iv-test-scene doc))
          (han.json:parse-json "[{\"input\":\"dir\"},{\"input\":\"src\"}]"))
    (check-equal "needs_resource"
                 (gethash "state" (%iv-test-assess "{\"dir\":\"tmp\",\"src\":{\"class\":\"Directory\",\"path\":\"tmp\"}}"
                                                    :doc doc)))))
