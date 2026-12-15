(in-package :han.test)

;; All mutations take place below a newly created directory. A child
;; process is only needed to create the link and FIFO test fixtures.
(defun %in-file-test-directory (function)
  (let ((root (han.host:make-private-directory (han.host:temporary-directory))))
    (unwind-protect (funcall function root)
      (han.host:delete-directory-tree-checked root))))

(defun %test-octets (&rest contents)
  (make-array (length contents) :element-type '(unsigned-byte 8)
              :initial-contents contents))

(defun %file-failure (thunk)
  (handler-case (progn (funcall thunk) (error "Expected a file operation failure"))
    (han.host:file-operation-error (e)
      (values (han.host:file-operation-error-operation e)
              (han.host:file-operation-error-errno e)))))

(deftest test-host-ids-terminal-and-entropy ()
  (check-true (typep (han.host:user-id) '(integer 0)))
  (check-true (typep (han.host:user-id :effective t) '(integer 0)))
  (let ((tty (han.host:standard-output-terminal-p)))
    (check-true (typep tty 'boolean))
    (with-output-to-string (*standard-output*)
      (check-equal tty (han.host:standard-output-terminal-p))))
  (loop for n in '(0 1 255 256 257 513)
        for bytes = (han.host:secure-random-bytes n)
        do (check-equal n (length bytes))
           (check-true (typep bytes '(vector (unsigned-byte 8)))))
  (check-error (type-error) (han.host:secure-random-bytes -1)))

(deftest test-host-entropy-no-fallback ()
  ;; The first 256 bytes succeed. No prefix or pseudo-random fallback
  ;; may escape if the second call fails.
  (let ((calls 0))
    (check-equal
     '(:entropy 5)
     (multiple-value-list
      (%file-failure
       (lambda ()
         (han.host::%fo-random-bytes
          257 (lambda (op fd buffer count)
                (declare (ignore fd))
                (check-equal :entropy op)
                (if (= 1 (incf calls))
                    (progn (check-equal 256 count) (fill buffer 7) count)
                    (progn (check-equal 1 count) -5))))))))
    (check-equal 2 calls)))

(deftest test-host-entropy-progress ()
  ;; A short result followed by EINTR must neither drop nor replay bytes.
  (let ((calls 0))
    (check-equal
     '(1 2 3)
     (coerce
      (han.host::%fo-random-bytes
       3 (lambda (op fd buffer count)
           (declare (ignore fd))
           (check-equal :entropy op)
           (ecase (incf calls)
             (1 (check-equal 3 count) (setf (aref buffer 0) 1) 1)
             (2 (check-equal 2 count) -4)
             (3 (check-equal 2 count) (setf (aref buffer 0) 2 (aref buffer 1) 3) 2))))
      'list))
    (check-equal 3 calls))
  (dolist (rc '(0 2 -38 -1))
    (check-equal
     (list :entropy (when (minusp rc) (- rc)))
     (multiple-value-list
      (%file-failure
       (lambda ()
         (han.host::%fo-random-bytes
          1 (lambda (&rest args) (declare (ignore args)) rc))))))))

(deftest test-host-private-directory-permissions ()
  (%in-file-test-directory
   (lambda (root)
     (let ((dir (concatenate 'string root "目录 [1]\\x"))
           (info (han.host:file-info root)))
       (check-equal :directory (getf info :type))
       (check-equal #o700 (getf info :mode))
       (check-equal (han.host:user-id :effective t) (getf info :uid))
       (check-true (han.host:create-directory dir :mode #o755))
       (check-equal #o755 (getf (han.host:file-info dir) :mode))
       (check-error (han.host:file-operation-error) (han.host:create-directory dir))
       (check-true (han.host:set-file-permissions dir #o700))
       (check-equal #o700 (getf (han.host:file-info dir) :mode))
       (check-error (type-error) (han.host:set-file-permissions dir #o1000))))))

(deftest test-host-file-empty-and-exclusive ()
  (%in-file-test-directory
   (lambda (root)
     (let ((path (concatenate 'string root "launcher")))
       (check-true (han.host:write-file-octets-exclusive path (%test-octets)))
       (check-equal
        '(:open 17) ; EEXIST
        (multiple-value-list
         (%file-failure
          (lambda () (han.host:write-file-octets-exclusive path (%test-octets 1))))))
       (multiple-value-bind (bytes info)
           (han.host:read-regular-file-octets path :max-bytes 0)
         (check-equal 0 (length bytes))
         (check-true (typep bytes '(vector (unsigned-byte 8))))
         (check-equal #o600 (getf info :mode))
         (check-equal 0 (getf info :size)))
       (check-error (type-error) (han.host:read-regular-file-octets path))
       (check-error (type-error) (han.host:read-regular-file-octets path :max-bytes -1))
       (check-error (type-error) (han.host:write-file-octets-atomically path "text"))
       (check-error (file-error)
         (han.host:file-info (concatenate 'string path (string (code-char 0)))))))))

(deftest test-host-literal-json-file-neighbors ()
  ;; A backslash is a filename byte here. Pass content to the portable
  ;; decoders so a Lisp pathname parser cannot select the neighboring file.
  (%in-file-test-directory
   (lambda (root)
     (let* ((name (concatenate 'string root "letter\\a.json"))
            (other (concatenate 'string root "lettera.json"))
            (first (%test-octets 49 49))
            (second (%test-octets 50 50))
            (third (%test-octets 51 51)))
       (han.host:write-file-octets-exclusive name first)
       (han.host:write-file-octets-exclusive other second)
       (let ((bytes (han.host:read-regular-file-octets name :max-bytes 2)))
         (check-equal (han.digest:sha256-octets first) (han.digest:sha256-octets bytes))
         (check-equal 11 (han.json:parse-json (map 'string #'han.host:unicode-scalar-char bytes))))
       (han.host:write-file-octets-atomically name third)
       (check-true (equalp third (han.host:read-regular-file-octets name :max-bytes 2)))
       (check-true (equalp second (han.host:read-regular-file-octets other :max-bytes 2)))
       ;; The neighboring name is representable as a CL pathname on all hosts.
       (let ((file (han.host::%literal-file-pathname other)))
         (check-equal (han.digest:sha256-octets second) (han.digest:sha256-file file))
         (check-equal 22 (han.json:read-json-file file))
         (han.json:write-json-file file 11 :indent nil)
         (check-true (equalp first (han.host:read-regular-file-octets other :max-bytes 2)))
         (check-true (equalp third (han.host:read-regular-file-octets name :max-bytes 2))))))))

(deftest test-host-file-binary-and-limit ()
  (%in-file-test-directory
   (lambda (root)
     (let* ((path (concatenate 'string root "样本 📦[x]\\name"))
            (n 131073)
            (data (make-array n :element-type '(unsigned-byte 8) :adjustable t)))
       (dotimes (i n) (setf (aref data i) (mod i 256)))
       (check-true (han.host:write-file-octets-atomically path data :mode #o444))
       (check-equal
        :size-limit
        (%file-failure (lambda ()
                         (han.host:read-regular-file-octets
                          path :max-bytes (1- n) :check (lambda (info)
                                                         (error "Unexpected callback ~S" info))))))
       (multiple-value-bind (bytes info)
           (han.host:read-regular-file-octets
            path :max-bytes n
            :check (lambda (properties)
                     (check-equal n (getf properties :size))
                     ;; Modifying the callback's copy must have no effect.
                     (setf (getf properties :size) 0)
                     t))
         (check-true (equalp data bytes))
         (check-equal (han.host:file-info path) info)
         (check-equal :regular (getf info :type))
         (check-equal #o444 (getf info :mode))
         (check-equal n (getf info :size))
         (dolist (key '(:inode :device :mtime-ns :ctime-ns))
           (check-true (integerp (getf info key))))
         (check-true (han.host:write-file-octets-atomically path (%test-octets 0 255) :sync nil))
         (let ((after (han.host:file-info path)))
           (check-false (equal (getf info :inode) (getf after :inode)))
           (check-equal #o600 (getf after :mode))))))))

(deftest test-host-file-links-and-policy ()
  (%in-file-test-directory
   (lambda (root)
     (let ((path (concatenate 'string root "source"))
           (sym (concatenate 'string root "link"))
           (hard (concatenate 'string root "other"))
           (broken (concatenate 'string root "dangling")))
       (han.host:write-file-octets-exclusive path (%test-octets 1 2))
       (uiop:run-program (list "ln" "-s" path sym))
       (uiop:run-program (list "ln" "-s" "absent" broken))
       (uiop:run-program (list "ln" path hard))
       (check-equal :symlink (getf (han.host:file-info sym) :type))
       (check-equal :symlink (getf (han.host:file-info broken) :type))
       (check-error (file-error) (han.host:file-info broken :follow-links t))
       (check-equal (han.host:file-info path) (han.host:file-info sym :follow-links t))
       (check-equal (han.host:file-info path) (han.host:file-info hard))
       (check-equal 2 (getf (han.host:file-info path) :nlink))
       (check-equal :rejected
                    (%file-failure
                     (lambda ()
                       (han.host:read-regular-file-octets
                        hard :max-bytes 2 :check (lambda (m) (= 1 (getf m :nlink)))))))
       (check-error (file-error) (han.host:read-regular-file-octets sym :max-bytes 2))
       (check-error (file-error) (han.host:set-file-permissions sym #o777))
       (check-error (file-error) (han.host:write-file-octets-exclusive sym (%test-octets)))
       (check-error (han.host:atomic-replacement-error)
         (han.host:write-file-octets-atomically sym (%test-octets)))
       (check-equal #o600 (getf (han.host:file-info path) :mode))
       (check-equal '(1 2) (coerce (han.host:read-regular-file-octets hard :max-bytes 2) 'list))))))

(deftest test-host-file-fifo-and-directory ()
  (%in-file-test-directory
   (lambda (root)
     (let ((pipe (concatenate 'string root "pipe"))
           (dir (concatenate 'string root "dir")))
       (uiop:run-program (list "mkfifo" pipe))
       (han.host:create-directory dir)
       (check-equal :fifo (getf (han.host:file-info pipe) :type))
       (dolist (path (list pipe dir))
         (check-equal :not-regular
                      (%file-failure
                       (lambda () (han.host:read-regular-file-octets path :max-bytes 10))))
         (check-error (han.host:atomic-replacement-error)
           (han.host:write-file-octets-atomically path (%test-octets))))))))

(deftest test-host-file-change-during-read ()
  (%in-file-test-directory
   (lambda (root)
     (let ((path (concatenate 'string root "entry")))
       ;; The CHECK callback is an exact synchronization point between
       ;; opening the descriptor and reading it, without timing assumptions.
       (dolist (action '(:growth :truncate :replacement :mode))
         (han.host:write-file-octets-atomically path (%test-octets 42))
         (check-equal
          :changed
          (%file-failure
           (lambda ()
             (han.host:read-regular-file-octets
              path :max-bytes 1
              :check (lambda (info)
                       (declare (ignore info))
                       (ecase action
                         (:growth (han.host:append-utf8-line path "a"))
                         (:truncate
                          (let ((fd (han.host::%fo-path-call
                                     :open path 0
                                     #+(or macosx darwin) #x401 #+linux #o1001)))
                            (check-true (>= fd 0))
                            (check-equal 0 (han.host::%fo-fd-call :close fd))))
                         (:replacement
                          (han.host:write-file-octets-atomically path (%test-octets 42)))
                         (:mode (han.host:set-file-permissions path #o400)))
                       t))))))))))

(deftest test-host-file-callback-exit ()
  (%in-file-test-directory
   (lambda (root)
     (let ((path (concatenate 'string root "ordinary")))
       (han.host:write-file-octets-exclusive path (%test-octets 17))
       (dotimes (i 20)
         (check-equal
          i (catch 'interrupted
              (han.host:read-regular-file-octets
               path :max-bytes 1 :check (lambda (info)
                                          (declare (ignore info))
                                          (throw 'interrupted i))))))
       (check-equal '(17) (coerce (han.host:read-regular-file-octets path :max-bytes 1) 'list))))))

(deftest test-host-file-injected-io-failures ()
  (%in-file-test-directory
   (lambda (root)
     (let ((target (concatenate 'string root "journal"))
           (stage (concatenate 'string root "staged.tmp"))
           (original (%test-octets 1))
           (replacement (%test-octets 2 3 4)))
       (han.host:write-file-octets-exclusive target original)
       (dolist (failure '(:write :sync :close))
         (check-equal
          failure
          (%file-failure
           (lambda ()
             (han.host::%fo-write-new
              stage replacement #o600 t target
              :write-fn (lambda (op fd buffer n)
                          (if (eq failure :write) -5 (han.host::%fo-io op fd buffer n)))
              :fd-fn (lambda (op fd &optional (mode 0))
                       (let ((rc (han.host::%fo-fd-call op fd mode)))
                         (if (eq failure op) -5 rc)))))))
         (check-error (file-error) (han.host:file-info stage))
         (check-true (equalp original (han.host:read-regular-file-octets target :max-bytes 3))))))))

(deftest test-host-file-short-transfers ()
  (%in-file-test-directory
   (lambda (root)
     (let ((path (concatenate 'string root "short"))
           (data (%test-octets 1 0 255 128 3)) (calls 0))
       (flet ((partial (op fd buffer n)
                (if (= 1 (incf calls)) -4
                    (han.host::%fo-io op fd buffer (min 2 n)))))
         (han.host::%fo-write-new path data #o600 nil nil :write-fn #'partial)
         (check-equal 4 calls)
         (setf calls 0)
         (let ((fd (han.host::%fo-path-call :open path 0 han.host::+fo-read-flags+)))
           (check-true (>= fd 0))
           (unwind-protect
                (check-true (equalp data (han.host::%fo-read-transfer path fd 5 #'partial)))
             (han.host::%fo-fd-call :close fd))
           (check-equal 5 calls)))))))
