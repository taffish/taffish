;;;; Isolated build adapter, invoked by build-from-source.sh from the repository root.
(require :asdf)

(defparameter *build-stage*
  (uiop:ensure-directory-pathname
   (uiop:parse-native-namestring (uiop:getenv "TAFFISH_BUILD_STAGE"))))

(asdf:initialize-output-translations
 (list :output-translations
       (list t (list (merge-pathnames "cache/" *build-stage*) :implementation))
       :ignore-inherited-configuration))
(asdf:initialize-source-registry '(:source-registry :ignore-inherited-configuration))
(asdf:load-asd (truename "vendor/han/han.asd"))
(asdf:load-asd (truename "taffish.asd"))

(defparameter *programs*
  '(("taf" "TAF.CLI" "%STANDALONE-MAIN")
    ("taffish" "TAFFISH.CLI" "MAIN")
    ("taffish-mcp" "TAFFISH.MCP" "MAIN")))

(defun program-path (name)
  (merge-pathnames name (merge-pathnames "bin/" *build-stage*)))

#+ecl
(progn
  (require :cmp)
  (asdf:operate 'asdf:monolithic-lib-op :taffish))

#+ecl
(let ((libraries (asdf:output-files 'asdf:monolithic-lib-op :taffish))
      (selection (uiop:getenv "TAFFISH_BUILD_PROGRAM")))
  (dolist (program *programs*)
    (destructuring-bind (name package function) program
      (when (or (null selection) (string= selection "all") (string= selection name))
        (c:build-program (namestring (program-path name)) :lisp-files libraries
                         :epilogue-code `(funcall (find-symbol ,function ,package)))))))

;; Each saved image needs its own process. The first compiles both systems,
;; the others load those FASLs from the same initially empty stage.
#-ecl
(asdf:load-system :taffish)

#+sbcl
(destructuring-bind (name package function)
    (assoc (uiop:getenv "TAFFISH_BUILD_PROGRAM") *programs* :test #'equal)
  (sb-ext:save-lisp-and-die (program-path name)
                             :save-runtime-options "--end-toplevel-options"
                             :executable t :purify t
                             :toplevel (symbol-function (find-symbol function package))))

#+lispworks
(defun %lispworks-taffish-delivery-main ()
  (han.host:prepare-runtime-io)
  (taffish.cli:main))

#+lispworks
(defun %lispworks-taf-delivery-main ()
  (han.host:prepare-runtime-io)
  (taf.cli::%standalone-main))

#+lispworks
(defun %lispworks-taffish-mcp-delivery-main ()
  (han.host:prepare-runtime-io)
  (taffish.mcp:main))

#+lispworks
(let* ((name (uiop:getenv "TAFFISH_BUILD_PROGRAM"))
       (entry (cond ((string= name "taf") '%lispworks-taf-delivery-main)
                    ((string= name "taffish") '%lispworks-taffish-delivery-main)
                    ((string= name "taffish-mcp") '%lispworks-taffish-mcp-delivery-main)
                    (t (error "Unknown delivery entry: ~S" name)))))
  (compile entry)
  (deliver entry (uiop:native-namestring (program-path name)) 5))

#+ccl
(defun ccl-application-kernel ()
  ;; The C kernel processes -b, -I, etc. before it loads the Lisp image.
  ;; Keep its initialization, but give its option parser only argv[0].
  ;; Build once per private stage and never edit the installed CCL tree.
  (let ((kernel (merge-pathnames (ccl::standard-kernel-name) *build-stage*))
        (source (merge-pathnames "lisp-kernel/" *build-stage*)))
    (unless (probe-file kernel)
      (uiop:run-program (list "cp" "-RL" (namestring (truename "ccl:lisp-kernel;"))
                              (uiop:native-namestring source))
                        :error-output t)
      (let* ((file (merge-pathnames "pmcl-kernel.c" source))
             (text (uiop:read-file-string file))
             (call "process_options(argc,argv,utf_16_argv);")
             (pos (search call text)))
        (unless (and pos (not (search call text :start2 (1+ pos))))
          (error "Unsupported CCL kernel option parser in ~A" file))
        (with-open-file (out file :direction :output :if-exists :supersede)
          (write-string text out :end pos)
          (write-string "process_options(1,argv,utf_16_argv); /* TAFFISH: pass all arguments */" out)
          (write-string text out :start (+ pos (length call)))))
      (uiop:run-program (list (ccl::make-program) "-B" "-C" (ccl::kernel-build-directory))
                        :directory source :output t :error-output :output))
    kernel))

#+ccl
(progn
  (defclass taffish-application (ccl::application) ())
  ;; --help, --version and all other arguments belong to the chosen TAFFISH program.
  (defmethod ccl::parse-application-arguments ((app taffish-application))
    (declare (ignore app))
    (values nil nil nil nil))
  (destructuring-bind (name package function)
      (assoc (uiop:getenv "TAFFISH_BUILD_PROGRAM") *programs* :test #'equal)
    (ccl:save-application (program-path name)
                          :toplevel-function (symbol-function (find-symbol function package))
                          :application-class 'taffish-application
                          :init-file nil :mode #o755 :prepend-kernel (ccl-application-kernel))))
