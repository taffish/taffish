(in-package :taf.core)

;;;; ============================================================
;;;; hub / catalog-common.lisp
;;;; ============================================================

(defparameter *taffish-index-default-url* nil)

(defun %hub-timestamp ()
  (multiple-value-bind (second minute hour day month year)
      (decode-universal-time (get-universal-time) 0)
    (format nil "~4,'0D-~2,'0D-~2,'0DT~2,'0D:~2,'0D:~2,'0DZ"
            year month day hour minute second)))

(defun %hub-safe-timestamp (&optional (timestamp (%hub-timestamp)))
  (with-output-to-string (out)
    (loop for char across timestamp do
      (unless (member char '(#\: #\-) :test #'char=)
        (write-char char out)))))

(defun %hub-string-prefix-p (prefix string)
  (and (stringp prefix)
       (stringp string)
       (<= (length prefix) (length string))
       (loop for i from 0 below (length prefix)
             always (char= (char prefix i) (char string i)))))

(defun %hub-trim-string (string)
  (string-trim '(#\Space #\Tab #\Newline #\Return) string))

(defun %hub-non-empty-string-p (string)
  (and (stringp string)
       (not (string= "" (%hub-trim-string string)))))

(defun %hub-file-url-path (source)
  (when (%hub-string-prefix-p "file://" source)
    (subseq source (length "file://"))))

(defun %hub-http-url-p (source)
  (or (%hub-string-prefix-p "https://" source)
      (%hub-string-prefix-p "http://" source)))

(defun %hub-index-current-file (home)
  (han.path:join-path (%taffish-home-dir home "index") "current.json"))

(defun %hub-index-snapshots-dir (home)
  (%taffish-home-dir home "index/snapshots"))

(defun %hub-index-snapshot-file (home timestamp)
  (han.path:join-path
   (%hub-index-snapshots-dir home)
   (format nil "index-~A.json" (%hub-safe-timestamp timestamp))))

;;;; Shared by the Index and its optional interface catalog. Nothing here
;;;; chooses a site or interprets a release descriptor.

(define-condition %catalog-error (error)
  ((reason :initarg :reason :reader %catalog-reason)
   (detail :initarg :detail :reader %catalog-detail))
  (:report (lambda (c stream) (write-string (%catalog-detail c) stream))))

(defvar *catalog-transferred-bytes* 0)
(defconstant +catalog-index-limit+ (* 128 1024 1024))

(defun %catalog-fail (reason control &rest args)
  (error '%catalog-error :reason reason
         :detail (apply #'%project-format-character-string control args)))

(defun %catalog-ensure (test reason control &rest args)
  (unless test (apply #'%catalog-fail reason control args)))

(defun %catalog-decode (bytes)
  (handler-case (%interface-decode-utf8 bytes)
    (simple-error (e) (%catalog-fail "utf8" "~A" e))))

(defun %catalog-parse (text)
  (let ((*interface-member-order* (make-hash-table :test 'eq)))
    (handler-case (%parse-interface-json text)
      (simple-error (e) (%catalog-fail "json" "~A" e)))))

(defun %catalog-json (bytes)
  (%catalog-parse (%catalog-decode bytes)))

(defun %catalog-read-bytes (path limit)
  ;; Some delivered runtimes report an open failure as SIMPLE-ERROR.
  ;; Limit this conversion to opening the stream, never the format checks.
  (with-open-stream (input (handler-case
                               (open path :direction :input :element-type '(unsigned-byte 8))
                             (simple-error () (%catalog-fail "io" "Cannot open ~A." path))))
    (let ((n (file-length input)))
      (%catalog-ensure (and n (<= n limit)) "size" "File exceeds ~D bytes." limit)
      (let ((bytes (make-array n :element-type '(unsigned-byte 8))))
        (%catalog-ensure (and (= n (read-sequence bytes input))
                              (null (read-byte input nil nil)))
                         "size" "File size changed while reading.")
        bytes))))

(defun %catalog-native-name (path)
  (let ((p (han.path:absolute-pathname path)))
    (%catalog-ensure (not (wild-pathname-p p)) "path" "Wild pathname is unsafe.")
    (han.host:native-namestring p)))

(defun %hub-selected-root (root)
  ;; Resolve only the selected root (including existing parent aliases).
  ;; Never canonicalize a managed child before checking it for links.
  (han.path:directory-pathname
   (%hub-installed-path-key (han.path:absolute-pathname root) t)))

(defun %hub-path-probe-output (script label arguments limit)
  ;; Only the three fixed filesystem probes call this. Paths are literal argv.
  (or (%probe-command-output (list* "/bin/sh" "-c" script label arguments)
                             limit 30 :environment '(("LC_ALL" . "C")))
      (%catalog-fail "inspection-failed" "Could not complete ~A." label)))

;; A single fixed POSIX probe checks the endpoint and every ancestor, including
;; dangling links. Never interpolate filenames into a command. On macOS /tmp,
;; /var and /etc are system aliases. Check their exact targets before use.
(defparameter *catalog-path-probe*
  "probe() {
p=$1
while [ \"$p\" != / ] && [ \"${p%/}\" != \"$p\" ]; do p=${p%/}; done
leaf=$p
while [ \"$p\" != / ] && [ -n \"$p\" ]; do
  if [ -L \"$p\" ]; then
    case \"$p\" in
      /tmp|/var|/etc) [ \"$p\" -ef \"/private$p\" ] || return 2 ;;
      *) return 2 ;;
    esac
  fi
  if [ \"$p\" != \"$leaf\" ] && [ -e \"$p\" ]; then
    [ -d \"$p\" ] || return 2
    [ -x \"$p\" ] || exit 3
  fi
  p=${p%/*}
done
[ -e \"$leaf\" ] || return 1
if [ \"$2\" = file ]; then [ -f \"$leaf\" ] || return 2
else [ -d \"$leaf\" ] || return 2; fi
return 0
}
kind=$1
shift
for path do
  probe \"$path\" \"$kind\"
  printf '%s' \"$?\"
done")

(defun %catalog-probe-paths (paths kind)
  (let ((out (%hub-path-probe-output *catalog-path-probe* "taf-catalog"
                                     (cons kind paths) (length paths))))
    (%catalog-ensure (and (= (length out) (length paths))
                          (every (lambda (c) (find c "012")) out))
                     "inspection-failed" "Incomplete path probe.")
    out))

;; Only bound around the read-only phase of a repair plan. Never reuse
;; observations for a write, or between preview and the locked recheck.
(defvar *catalog-path-probes* nil)

(defun %catalog-prime-path-kind (table paths kind)
  (let ((batch nil) (size 0))
    (labels ((flush ()
               (when batch
                 (map nil (lambda (path flag) (setf (gethash (cons kind path) table) flag))
                      batch (%catalog-probe-paths batch kind))
                 (setf batch nil size 0))))
      (dolist (path paths)
        (let* ((name (%catalog-native-name path))
               (bytes (+ 16 (loop for c across name sum (if (< (char-code c) 128) 1 4)))))
          (when (> (+ size bytes) 65536) (flush))
          (push name batch)
          (incf size bytes)))
      (flush))))

(defun %catalog-read-only-probes (files directories)
  (let ((table (make-hash-table :test 'equal)))
    (%catalog-prime-path-kind table files "file")
    (%catalog-prime-path-kind table directories "directory")
    table))

(defun %catalog-path-present-p (path kind missing-ok)
  (let* ((name (%catalog-native-name path))
         (flag (or (and *catalog-path-probes* (gethash (cons kind name) *catalog-path-probes*))
                   (char (%catalog-probe-paths (list name) kind) 0))))
    (case flag
      (#\0 t)
      (#\1 (unless missing-ok (%catalog-fail "missing" "Missing ~A." name)))
      (otherwise (%catalog-fail "path" "Unsafe ~A path: ~A." kind name)))))

(defun %catalog-safe-file (path &optional missing-ok)
  (%catalog-path-present-p path "file" missing-ok))

(defun %catalog-check-directory (directory)
  (%catalog-path-present-p directory "directory" nil))

(defun %catalog-ensure-directory (dir)
  (unless (%catalog-path-present-p dir "directory" t)
    (ensure-directories-exist (han.path:directory-pathname dir))
    (%catalog-check-directory dir))
  dir)

(defun %catalog-utility (name)
  (or (han.os:find-executable name)
      (%catalog-fail "io" "Missing system utility ~A." name)))

(defun %catalog-private-directory (parent)
  (%catalog-check-directory parent)
  ;; Only the generated ASCII leaf crosses the process output stream.
  ;; A Unicode parent is passed as one literal argument, never re-decoded.
  (let* ((prefix "taf-update-")
         (template (concatenate 'string prefix "XXXXXXXX")))
    (multiple-value-bind (output error-output code)
        (han.os:run-program
         (list "/bin/sh" "-c" "CDPATH=; cd -P \"$1\" && exec \"$2\" -d \"$3\""
               "taf-mktemp" (%catalog-native-name parent) (%catalog-utility "mktemp") template))
      (declare (ignore error-output))
      (%catalog-ensure (eql 0 code) "temp" "Could not reserve a private staging directory.")
      (let ((name (string-right-trim '(#\Newline) output)))
        (%catalog-ensure (and (= (length name) (length template))
                              (string= prefix name :end2 (length prefix))
                              (every (lambda (ch) (and (< (char-code ch) 128) (alphanumericp ch)))
                                     (subseq name (length prefix))))
                         "temp" "Invalid temporary directory.")
        (let ((dir (han.path:directory-pathname (han.path:join-path parent name))))
          (%catalog-check-directory dir)
          dir)))))

(defun %call-with-catalog-temp-directory (parent function)
  (let ((directory (%catalog-private-directory parent)))
    (unwind-protect (funcall function directory)
      ;; Never resolve a replacement symlink when cleaning a staging directory.
      (when (ignore-errors (%catalog-check-directory directory))
        (ignore-errors (han.path:delete-directory-tree directory))))))

(defun %catalog-file-digest (file)
  (when (%catalog-safe-file file t)
    (han.digest:sha256-file file)))

(defun %catalog-replace (from to)
  (%catalog-safe-file to t)
  (han.host:atomic-replace-file (%catalog-native-name from) (%catalog-native-name to)))

(defun %call-with-index-lock (home function)
  (let ((file (han.path:join-path home "index/.update.lock"))
        (entered nil))
    (%catalog-safe-file file t)
    ;; The callback can itself signal FILE-LOCK-ERROR. Never translate
    ;; errors from the protected callback into a successful optional update.
    (handler-case
        (han.host:call-with-exclusive-file-lock
         file (lambda () (setf entered t) (funcall function)))
      (han.host:file-lock-error (e)
        (if entered (error e) (%catalog-fail "lock" "~A" e))))))
