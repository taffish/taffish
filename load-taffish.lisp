(require :asdf)

(defun %subdir (base &rest parts)
  (merge-pathnames
   (make-pathname :directory (append '(:relative) parts))
   base))

(defun %load-taffish-argv ()
  #+sbcl
  sb-ext:*posix-argv*
  #+lispworks
  sys:*line-arguments-list*
  #+ccl
  ccl:*unprocessed-command-line-arguments*
  #+ecl
  (let* ((args (ext:command-args))
         (separator (member "--" args :test #'string=)))
    (if separator (cdr separator) args))
  #-(or sbcl lispworks ccl ecl)
  nil)

(defun %load-taffish-quit (&optional (code 0))
  #+sbcl
  (sb-ext:exit :code code)
  #+lispworks
  (lw:quit :status code)
  #+ccl
  (ccl:quit code)
  #+ecl
  (ext:quit code)
  #-(or sbcl lispworks ccl ecl)
  (declare (ignore code)))

(defun %load-taffish-help-option-p (arg)
  (member arg '("-h" "--help" "help") :test #'string-equal))

(defun %load-taffish-dispatch-option-p (arg)
  (or (%load-taffish-help-option-p arg)
      (member arg
              '("--compile"
                "--compile-taffish"
                "--compile-taf"
                "--compile-taffish-mcp"
                "--compile-mcp"
                "--taffish"
                "--taf"
                "--taffish-mcp"
                "--mcp")
              :test #'string-equal)))

(defun %split-at-load-taffish-dispatch-option (argv)
  (loop for tail on argv
        for arg = (car tail)
        when (%load-taffish-dispatch-option-p arg)
          do (return (values arg (cdr tail)))))

(defun %get-load-taffish-help-string ()
  "Usage:
  sbcl --load load-taffish.lisp [-h | help]
  sbcl --load load-taffish.lisp -- --help
  sbcl --load load-taffish.lisp --compile
  sbcl --load load-taffish.lisp --compile-taffish
  sbcl --load load-taffish.lisp --compile-taf
  sbcl --load load-taffish.lisp --compile-taffish-mcp
  sbcl --load load-taffish.lisp --taffish [TAFFISH-ARGS...]
  sbcl --load load-taffish.lisp --taf [TAF-ARGS...]
  sbcl --load load-taffish.lisp --taffish-mcp [MCP-ARGS...]
  lispworks -build load-taffish.lisp --compile
  lispworks -build load-taffish.lisp --compile-taffish
  lispworks -build load-taffish.lisp --compile-taf
  lispworks -build load-taffish.lisp --compile-taffish-mcp
  lispworks -build load-taffish.lisp --taffish [TAFFISH-ARGS...]
  lispworks -build load-taffish.lisp --taf [TAF-ARGS...]
  lispworks -build load-taffish.lisp --taffish-mcp [MCP-ARGS...]
  ccl --load load-taffish.lisp -- --compile
  ecl -shell load-taffish.lisp -- --compile

Development loader for TAFFISH.

Options:
  -h, --help, help       Show this loader help
  --compile              Build target/taffish, target/taf and target/taffish-mcp
  --compile-taffish      Build target/taffish only
  --compile-taf          Build target/taf only
  --compile-taffish-mcp  Build target/taffish-mcp only
  --compile-mcp          Alias for --compile-taffish-mcp
  --taffish              Run taffish-cli with following args
  --taf                  Run taf-cli with following args
  --taffish-mcp          Run taffish-mcp with following args
  --mcp                  Alias for --taffish-mcp

SBCL note:
  --help is reserved by SBCL, so use -h directly, or pass --help after --.

LispWorks note:
  --compile starts three child delivery processes because DELIVER may not return
  to the parent image. If lispworks is not in PATH, set LISPWORKS=/path/to/lispworks.

CCL and ECL:
  After --, use the same loader options for building all or one of the three
  executables. Output is written to the target/ directory beside this loader.

Examples:
  sbcl --noinform --load load-taffish.lisp -h
  sbcl --noinform --load load-taffish.lisp -- --help
  sbcl --load load-taffish.lisp --compile
  sbcl --load load-taffish.lisp --compile-taffish
  sbcl --load load-taffish.lisp --compile-taf
  sbcl --load load-taffish.lisp --compile-taffish-mcp
  lispworks -build load-taffish.lisp --compile
  lispworks -build load-taffish.lisp --compile-taffish
  lispworks -build load-taffish.lisp --compile-taf
  lispworks -build load-taffish.lisp --compile-taffish-mcp
  lispworks -build load-taffish.lisp --taffish -h
  lispworks -build load-taffish.lisp --taf -h
  lispworks -build load-taffish.lisp --taffish-mcp -h
  sbcl --noinform --load load-taffish.lisp --taffish -h
  sbcl --noinform --load load-taffish.lisp --taffish test/test.taf --name alice
  sbcl --noinform --load load-taffish.lisp --taf -h
  sbcl --noinform --load load-taffish.lisp --taf check
  sbcl --noinform --load load-taffish.lisp --taffish-mcp -h")

(defun %print-load-taffish-help ()
  (format t "~A~%" (%get-load-taffish-help-string)))

(defun %load-taffish-system (&key silent)
  (if silent
      (let ((*standard-output* (make-broadcast-stream))
            (*trace-output* (make-broadcast-stream))
            (*compile-verbose* nil)
            (*load-verbose* nil))
        (asdf:load-system :taffish :force t :verbose nil))
      (asdf:load-system :taffish :force t)))

(let* ((root (make-pathname :name nil :type nil :defaults *load-truename*))
       (han-root (%subdir root "vendor" "han")))
  (pushnew root asdf:*central-registry* :test #'equal)
  (pushnew han-root asdf:*central-registry* :test #'equal))

;; (asdf:compile-system :taffish)

(defparameter *load-taffish-argv* (%load-taffish-argv))
(defparameter *load-taffish-dispatch-option* nil)
(defparameter *load-taffish-dispatch-args* nil)

(multiple-value-setq (*load-taffish-dispatch-option*
                      *load-taffish-dispatch-args*)
  (%split-at-load-taffish-dispatch-option *load-taffish-argv*))

(when (%load-taffish-help-option-p *load-taffish-dispatch-option*)
  (%print-load-taffish-help)
  (%load-taffish-quit 0))

(defparameter *taffish-source-builder*
  (merge-pathnames "scripts/build-from-source.sh" *load-truename*))

#+lispworks
(defun %lispworks-program-for-compile ()
  ;; Resolve the running image before loading Han or any application code.
  (or (uiop:getenvp "LISPWORKS")
      (loop for path in (list (first *load-taffish-argv*)
                              (ignore-errors (lispworks:lisp-image-name)))
            for file = (and path (ignore-errors (uiop:file-exists-p path)))
            when file return (uiop:native-namestring file))
      "lispworks"))

(defun %source-compiler ()
  #+sbcl (or (and sb-ext:*runtime-pathname*
                  (uiop:native-namestring sb-ext:*runtime-pathname*))
             "sbcl")
  #+lispworks (%lispworks-program-for-compile)
  #+ccl (first ccl:*command-line-argument-list*)
  #+ecl (ext:argv 0))

(defun %dispatch-source-build (option)
  (let ((program (cdr (assoc option '(("--compile" . "all")
                                      ("--compile-taf" . "taf")
                                      ("--compile-taffish" . "taffish")
                                      ("--compile-taffish-mcp" . "taffish-mcp")
                                      ("--compile-mcp" . "taffish-mcp"))
                             :test #'string-equal))))
    (when program
      (multiple-value-bind (out err status)
          (uiop:run-program
           (list "/bin/sh" (uiop:native-namestring *taffish-source-builder*)
                 #+sbcl "sbcl" #+lispworks "lispworks" #+ccl "ccl" #+ecl "ecl"
                 "--target" program (%source-compiler))
           :output :interactive :error-output :interactive :ignore-error-status t)
        (declare (ignore out err))
        (%load-taffish-quit status)))))

;; The adapter owns the build's ASDF cache. Dispatch before loading TAFFISH
;; into this launcher so the sources are only compiled by the selected builder.
(%dispatch-source-build *load-taffish-dispatch-option*)

(%load-taffish-system
 :silent (member *load-taffish-dispatch-option*
                 '("--taffish" "--taf" "--taffish-mcp" "--mcp")
                 :test #'string-equal))

(defun main (&optional (argv *load-taffish-argv*))
  (multiple-value-bind (dispatch-option dispatch-args)
      (%split-at-load-taffish-dispatch-option argv)
    (%dispatch-source-build dispatch-option)
    (cond
      ((null dispatch-option)
       nil)
      ((%load-taffish-help-option-p dispatch-option)
       (%print-load-taffish-help)
       (han.host:quit 0))
      ((string-equal dispatch-option "--taffish")
       ;; taffish.cli keeps argv[0] as command name for $0-like context.
       (taffish.cli:main (cons "taffish" dispatch-args)))
      ((string-equal dispatch-option "--taf")
       (taf.cli::%standalone-main dispatch-args))
      ((or (string-equal dispatch-option "--taffish-mcp")
           (string-equal dispatch-option "--mcp"))
       (taffish.mcp:main dispatch-args)))))

(main)
