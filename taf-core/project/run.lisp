(in-package :taf.core)

;;;; ============================================================
;;;; project / run.lisp
;;;; ============================================================

(defun %run-utility (name)
  (or (han.os:find-executable name)
      (error "Cannot find ~A for the temporary run directory." name)))

(defun %make-run-temp-dir ()
  (let* ((prefix (han.path:->namestring
                  (han.path:absolute-pathname
                   (han.path:join-path (han.path:temporary-directory) "taffish-run-"))))
         (template (concatenate 'string prefix "XXXXXXXX"))
         (output (han.os:run-program (list (%run-utility "mktemp") "-d" template)
                                     :ignore-error-status nil))
         (name (string-right-trim '(#\Newline) output)))
    ;; Only a child of our template directory may enter recursive cleanup.
    (unless (and (= (length name) (length template))
                 (string= prefix name :end2 (length prefix))
                 (every #'alphanumericp (subseq name (length prefix))))
      (error "Unexpected temporary run directory returned by mktemp: ~S" name))
    name))

(defun %run-descriptor-mode (number)
  ;; Inspect the descriptor itself, never the target of a pipe or a deleted
  ;; file. Darwin reports EBADF, Linux reports ENOENT for a closed descriptor.
  (let ((dir (if (han.host:directory-exists-p "/proc/self/fd/")
                 "/proc/self/fd/" "/dev/fd/")))
    (handler-case
        (progn (han.host:file-info (format nil "~A~D" dir number)) :inherit)
      (han.host:file-operation-error (condition)
        (case (han.host:file-operation-error-errno condition)
          (9 :null)
          (2 (if (han.host:directory-exists-p dir) :null :inherit))
          (otherwise (error condition)))))))

(defun %run-shell-file (shell-file input output error-output)
  (let ((command (list "/bin/sh" (han.host:native-namestring shell-file))))
    ;; The executable must not decode and re-encode the child's data.
    ;; Keep Lisp stream redirection and :string capture on the text adapter.
    (if (and (eq output :inherit) (eq error-output :inherit))
        (let ((result (han.process:run-program-supervised
                       command :input (ecase input ((nil) :null) ((t) (%run-descriptor-mode 0)))
                       :output (%run-descriptor-mode 1)
                       :error-output (%run-descriptor-mode 2))))
          (values nil nil (ecase (han.process:result-state result)
                            (:exited (han.process:result-code result))
                            (:signaled (+ 128 (han.process:result-signal result))))))
        (han.os:run-program command :input input :output output :error-output error-output
                                    :ignore-error-status t))))

(defun project-run (&key (args nil)
                         (start-dir (han.os:current-directory))
                         container-backend
                         (input nil)
                         (output t)
                         (error-output t))
  (unless (listp args)
    (%project-error "run-args" :value (%project-repr (type-of args))))
  (let* ((shell-string (%compile-project args start-dir container-backend :run-p t))
         (rm (%run-utility "rm"))
         (temp-dir (%make-run-temp-dir)))
    (unwind-protect
         (let ((shell-file (han.path:join-path (han.path:directory-pathname temp-dir) "run.sh")))
           (%write-string-to-file/supersede shell-file shell-string)
           (multiple-value-bind (stdout stderr exit-code)
               (%run-shell-file shell-file input output error-output)
             (list :exit-code exit-code
                   :stdout stdout
                   :stderr stderr)))
      ;; Keep the original literal name, even if the script moved its directory.
      (han.os:run-program (list rm "-rf" temp-dir) :ignore-error-status nil))))
