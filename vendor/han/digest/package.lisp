(defpackage :han.digest
  (:use :cl)
  (:export :help :version :octets-to-hex :hex-to-octets
           :sha256-octets :sha256-file :sha256-stream :sha256-string
           :make-sha256-context :sha256-update :sha256-finalize
           :crc32-octets :crc32-file :crc32-stream
           :make-crc32-context :crc32-update :crc32-finalize))

(in-package :han.digest)

(defun help (&optional (stream *standard-output*))
  (let ((text "han.digest v0.5.0
SHA-256 (lowercase hex or :format :octets) and ZIP CRC-32 (unsigned integer).
Use sha256-file, sha256-stream, sha256-octets or sha256-string (UTF-8).
For chunks, call make-sha256-context, sha256-update, then sha256-finalize.
CRC32 has the same binary inputs and context operations.
"))
    (when stream (write-string text stream))
    text))

(defun version (&optional (stream *standard-output*))
  (let ((version "0.5.0"))
    (when stream (format stream "han.digest v~A~%" version))
    version))
