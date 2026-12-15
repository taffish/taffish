(in-package :han.host)

(define-condition file-operation-error (file-error)
  ((operation :initarg :operation :reader file-operation-error-operation)
   (errno :initarg :errno :reader file-operation-error-errno))
  (:report (lambda (condition stream)
             (format stream "File operation ~A failed~@[ for ~S~]~@[ (errno ~D)~]."
                     (file-operation-error-operation condition)
                     (file-error-pathname condition)
                     (file-operation-error-errno condition)))))

(defun %fo-error (name operation &optional errno)
  (error 'file-operation-error :pathname name :operation operation :errno errno))

(defun %fo-check (name operation result)
  (if (minusp result) (%fo-error name operation (- result)) result))

(defun user-id (&key effective)
  "Return the real user ID, or the effective user ID if EFFECTIVE is true."
  (if effective (%fo-euid) (%fo-uid)))

(defun %fo-random-bytes (count fill)
  (let ((result (make-array count :element-type '(unsigned-byte 8)))
        (part (%fo-buffer (min 256 count))))
    (loop with offset = 0
          while (< offset count)
          for amount = (min 256 (- count offset))
          for n = (funcall fill :entropy 0 part amount)
          do (cond ((= n -4)) ; EINTR
                   ((minusp n) (%fo-error nil :entropy (- n)))
                   ((or (zerop n) (> n amount)) (%fo-error nil :entropy))
                   (t (replace result part :start1 offset :end2 n)
                      (incf offset n))))
    result))

(defun secure-random-bytes (count)
  "Return COUNT octets from the system random source or signal an error."
  (check-type count (integer 0))
  (%fo-random-bytes count #'%fo-entropy-read))

(defun %fo-name (path &optional directory-p)
  #+(and (or sbcl lispworks) (or darwin macosx linux))
  (%fo-check-layout)
  ;; An OS trailing slash can make lstat/open follow a directory link.
  ;; Keep a private copy across calls into user code such as CHECK.
  (let ((name (copy-seq (native-namestring path))))
    (if (char= (char name (1- (length name))) #\/)
        (if directory-p
            (let ((trimmed (string-right-trim "/" name)))
              (if (plusp (length trimmed)) trimmed "/"))
            (%fo-error name :invalid-name))
        name)))

(defun %fo-info (name &optional fd follow)
  (multiple-value-bind (mode dev ino nlink uid size msec mnsec csec cnsec)
      (%fo-stat name fd follow)
    (%fo-check name (cond (fd :fstat) (follow :stat) (t :lstat)) mode)
    (list :type (case (logand mode #o170000)
                  (#o100000 :regular) (#o040000 :directory) (#o120000 :symlink)
                  (#o010000 :fifo) (#o140000 :socket)
                  (#o020000 :character-device) (#o060000 :block-device)
                  (otherwise :other))
          :mode (logand mode #o7777) :uid uid :nlink nlink
          :device dev :inode ino :size size
          :mtime-ns (+ (* msec 1000000000) mnsec)
          :ctime-ns (+ (* csec 1000000000) cnsec))))

(defun file-info (path &key follow-links)
  "Return an attribute plist. By default inspect the final link itself."
  (%fo-info (%fo-name path t) nil follow-links))

(defun %fo-same-object-p (first second)
  (and (= (getf first :device) (getf second :device))
       (= (getf first :inode) (getf second :inode))))

(defun %fo-check-mode (name old new mode)
  (unless (%fo-same-object-p old new) (%fo-error name :changed))
  (unless (= mode (getf new :mode)) (%fo-error name :permissions))
  t)

(defun set-file-permissions (path mode)
  "Set the permission bits of a file or directory in a caller-controlled parent."
  (check-type mode (integer 0 #o777))
  (let* ((name (%fo-name path t))
         (before (%fo-info name)))
    (unless (member (getf before :type) '(:directory :regular))
      (%fo-error name :wrong-type))
    (%fo-check name :chmod (%fo-path-call :chmod name mode))
    (%fo-check-mode name before (%fo-info name) mode)))

(defun %fo-remove-owned (name identity op)
  ;; This is best effort on an exceptional exit. Never mask the primary
  ;; condition, and never delete an entry whose identity cannot be checked.
  (when identity
    (ignore-errors
      (when (%fo-same-object-p identity (%fo-info name))
        (%fo-path-call op name)))))

(defun create-directory (path &key (mode #o700))
  "Create one directory exclusively. Its parent must already exist."
  (check-type mode (integer 0 #o777))
  (let ((name (%fo-name path t)) (before nil) (complete nil))
    ;; Start with no permissions for group or others. Set and verify the
    ;; requested mode without temporarily changing the process umask.
    (%fo-check name :mkdir (%fo-path-call :mkdir name (logand mode #o700)))
    (unwind-protect
         (progn
           (setf before (%fo-info name))
           (unless (eq (getf before :type) :directory) (%fo-error name :changed))
           (%fo-check name :chmod (%fo-path-call :chmod name mode))
           (setf complete (%fo-check-mode name before (%fo-info name) mode)))
      (unless complete (%fo-remove-owned name before :rmdir)))))

(defun %fo-token ()
  ;; Fixed-width hex independent of the user's printer settings.
  (let ((name (make-string 32)))
    (loop for b across (secure-random-bytes 16)
          for i from 0 by 2
          do (setf (char name i) (digit-char (ash b -4) 16)
                   (char name (1+ i)) (digit-char (logand b 15) 16)))
    name))

(defun make-private-directory (parent)
  "Create a fresh mode 0700 directory under PARENT and return its literal path."
  (let* ((base (native-namestring parent))
         (name (concatenate 'string base
                            (if (char= (char base (1- (length base))) #\/) "" "/")
                            ".han-" (%fo-token))))
    (create-directory name)
    (concatenate 'string name "/")))

;; O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC. O_NONBLOCK also
;; prevents a FIFO with no writer from hanging before we can call fstat.
(defconstant +fo-read-flags+
  #+(or darwin macosx) #x1000104
  #+linux #o2404000
  #-(or darwin macosx linux) 0)

;; O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC.
(defconstant +fo-create-flags+
  #+(or darwin macosx) #x1000b01
  #+linux #o2400301
  #-(or darwin macosx linux) 0)

(defun %fo-read-transfer (name fd size read-fn)
  (let ((data (make-array size :element-type '(unsigned-byte 8)))
        (part (%fo-buffer (max 1 (min 65536 size)))))
    ;; Bound allocation and all transfers by the initial size. One final
    ;; probe distinguishes EOF from data beyond the recorded length.
    (loop with offset = 0
          for remaining = (- size offset)
          for count = (max 1 (min remaining (length part)))
          for n = (funcall read-fn :read fd part count)
          do (cond ((= n -4)) ; EINTR
                   ((minusp n) (%fo-error name :read (- n)))
                   ((and (zerop n) (zerop remaining)) (return data))
                   ((or (zerop n) (> n remaining)) (%fo-error name :changed))
                   (t (replace data part :start1 offset :end2 n)
                      (incf offset n))))))

(defun read-regular-file-octets (path &key max-bytes check)
  "Read a regular file within MAX-BYTES. Return its bytes and checked attributes.
CHECK, if supplied, must accept the metadata before any data are read."
  (check-type max-bytes (integer 0))
  (let* ((name (%fo-name path))
         (fd (%fo-check name :open (%fo-path-call :open name 0 +fo-read-flags+)))
         (complete nil))
    (unwind-protect
         (let* ((before (%fo-info name fd))
                (size (getf before :size)))
           (unless (eq :regular (getf before :type)) (%fo-error name :not-regular))
           (unless (and (<= 0 size max-bytes) (< size array-dimension-limit))
             (%fo-error name :size-limit))
           (when (and check (not (funcall check (copy-list before))))
             (%fo-error name :rejected))
           (let ((data (%fo-read-transfer name fd size #'%fo-io)))
             (unless (and (equal before (%fo-info name fd))
                          (equal before (%fo-info name)))
               (%fo-error name :changed))
             (setf complete t)
             (values data before)))
      (let ((rc (%fo-fd-call :close fd)))
        (when complete (%fo-check name :close rc))))))

(defun %fo-write-transfer (name fd data write-fn)
  (let ((part (%fo-buffer (min 65536 (length data)))))
    (loop with offset = 0
          while (< offset (length data))
          for count = (min (length part) (- (length data) offset))
          do (replace part data :start2 offset :end2 (+ offset count))
             (let ((n (funcall write-fn :write fd part count)))
               (cond ((= n -4)) ; EINTR
                     ((zerop n) (%fo-error name :write))
                     (t (incf offset (%fo-check name :write n))))))))

(defun %fo-write-new (name data mode sync publish &key (write-fn #'%fo-io)
                                                     (fd-fn #'%fo-fd-call))
  ;; Keep ownership until every write, mode change, optional fsync, close
  ;; and (for atomic updates) rename has completed successfully.
  (let ((fd (%fo-check name :open (%fo-path-call :open name (logand mode #o600)
                                                 +fo-create-flags+)))
        (identity nil)
        (complete nil))
    (unwind-protect
         (progn
           (setf identity (%fo-info name fd))
           (%fo-write-transfer name fd data write-fn)
           (%fo-check name :chmod (funcall fd-fn :chmod fd mode))
           (%fo-check-mode name identity (%fo-info name fd) mode)
           (when sync (%fo-check name :sync (funcall fd-fn :sync fd)))
           ;; A failing close must not be retried against a recycled fd.
           (%fo-check name :close (funcall fd-fn :close (prog1 fd (setf fd nil))))
           (unless (%fo-same-object-p identity (%fo-info name)) (%fo-error name :changed))
           (when publish (atomic-replace-file name publish))
           (setf complete t))
      (when fd (%fo-fd-call :close fd))
      (unless complete (%fo-remove-owned name identity :unlink)))))

(defun write-file-octets-exclusive (path octets &key (mode #o600) sync)
  "Exclusively create PATH from OCTETS, with optional fsync before close."
  (check-type mode (integer 0 #o777))
  (check-type octets (vector (unsigned-byte 8)))
  (%fo-write-new (%fo-name path) octets mode sync nil))

(defun write-file-octets-atomically (path octets &key (mode #o600) (sync t))
  "Publish OCTETS via a new file in the same caller-controlled directory.
SYNC requests fsync on the new file before the rename, not directory sync."
  (check-type mode (integer 0 #o777))
  (check-type octets (vector (unsigned-byte 8)))
  (let* ((target (%fo-name path))
         (slash (position #\/ target :from-end t))
         (prefix (if slash (subseq target 0 (1+ slash)) ""))
         (stage (concatenate 'string prefix ".han-" (%fo-token))))
    (when (string= stage target) (%fo-error target :name-collision))
    (%fo-write-new stage octets mode sync target)))
