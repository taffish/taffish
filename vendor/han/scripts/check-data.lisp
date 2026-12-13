;;;; Differential test driver. See check-data.py for the input generator.
(require :asdf)
(let ((root (uiop:pathname-parent-directory-pathname
             (uiop:pathname-directory-pathname *load-truename*))))
  (asdf:load-asd (truename (merge-pathnames "han.asd" root)))
  (asdf:load-system "han")
  (assert (equal (truename (merge-pathnames "han.asd" root))
                 (truename (asdf:system-source-file "han")))))

(in-package :cl-user)

(defun reference-bytes (stream count)
  (let ((bytes (make-array count :element-type '(unsigned-byte 8))))
    (assert (= count (read-sequence bytes stream)))
    bytes))

(defun check-generated-data (directory)
  (let ((*read-eval* nil) (valid 0) (invalid 0) (names nil))
    (han.zip:with-open-archive (archive (merge-pathnames "mixed.zip" directory))
      (with-open-file (index (merge-pathnames "cases.sexp" directory))
        (with-open-file (input (merge-pathnames "wires.bin" directory) :element-type '(unsigned-byte 8))
          (with-open-file (reference (merge-pathnames "plain.bin" directory) :element-type '(unsigned-byte 8))
            (loop for row = (read index nil) for id from 0 while row do
              (handler-case
                  (destructuring-bind (size length &optional sha crc name) row
                    (let ((wire (reference-bytes input size)))
                      (if length
                          (let ((bytes (reference-bytes reference length)))
                            (multiple-value-bind (decoded consumed)
                                (han.deflate:inflate-octets wire :max-output-size 1048576)
                              (assert (and (= consumed size) (equalp decoded bytes))))
                            (assert (string= sha (han.digest:sha256-octets bytes)))
                            (assert (= crc (han.digest:crc32-octets bytes)))
                            (when name
                              (assert (equalp bytes (han.zip:read-entry archive name)))
                              (push name names))
                            (incf valid))
                          (handler-case
                              (progn (han.deflate:inflate-octets wire :max-output-size 1048576)
                                     (error "Invalid stream accepted."))
                            (han.deflate:deflate-error () (incf invalid))))))
                (error (e) (error "Differential case ~D failed: ~A" id e))))
            (assert (null (read-byte input nil)))
            (assert (null (read-byte reference nil))))))
      (assert (equal (reverse names) (mapcar #'han.zip:entry-name (han.zip:list-entries archive))))
      (assert (= 128 (length names) (han.zip:verify-archive archive)))
      (assert (= 1024 (+ valid invalid)))
      (format t "~&PASS ~D valid, ~D rejected, ~D ZIP entries.~%" valid invalid (length names)))))

(defvar *han-check-data-directory* nil)
(check-generated-data (or *han-check-data-directory* *default-pathname-defaults*))
(unless *han-check-data-directory* (uiop:quit 0))
