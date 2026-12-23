(in-package :han.test)

(deftest test-taf-hub-catalog-fetch-site ()
  (let* ((github (taf.core::%default-index-url))
         (gitee (taf.core::%china-index-url))
         (commit (make-string 40 :initial-element #\a))
         (path "entries/bio/tools/family/demo/v1.0+linux-r3/rev-7/interface.zip")
         (encoded "entries/bio/tools/family/demo/v1.0%2Blinux-r3/rev-7/interface.zip")
         (location (list commit path)))
    (check-equal :github (taf.core::%catalog-site github))
    (check-equal :gitee (taf.core::%catalog-site gitee))
    (check-equal :local (taf.core::%catalog-site "mirror/index.json"))
    (check-equal :local (taf.core::%catalog-site "file:///mirror/index.json"))
    (dolist (source (list nil "ftp://mirror/index.json" "https://example.org/index.json"
                          (concatenate 'string github "?other")
                          (concatenate 'string gitee ".other")))
      (check-false (taf.core::%catalog-site source)))
    (check-equal (format nil "https://raw.githubusercontent.com/taffish/interface-catalog/~A/~A"
                         commit encoded)
                 (taf.core::%catalog-location-url :github location))
    (check-equal (format nil "https://gitee.com/taffish-org/interface-catalog/raw/~A/~A"
                         commit encoded)
                 (taf.core::%catalog-location-url :gitee location))
    (check-equal (format nil "https://raw.githubusercontent.com/taffish/interface-catalog/~A/catalog.json"
                         commit)
                 (taf.core::%catalog-location-url :github (list commit "catalog.json")))
    (let ((url (taf.core::%catalog-location-url :gitee location)))
      (flet ((redirect (p)
               (format nil "https://raw.giteeusercontent.com/taffish-org/interface-catalog/raw/~A/~A?signature=abc"
                       commit p)))
        (check-true (taf.core::%catalog-gitee-redirect-p url (redirect encoded)))
        (check-false (taf.core::%catalog-gitee-redirect-p url (redirect path)))))))

(deftest test-taf-hub-catalog-fetch-display-source ()
  (dolist (url '("https://user:password@mirror.example:8080/path/index"
                 "https://mirror.example:8080/path/index?key=secret#frag"
                 "https://user@mirror.example:8080/path/index#secret"
                 "https://user:password@mirror.example:8080/path/index?key=secret"))
    (check-equal "https://mirror.example:8080/path/index"
                 (taf.core::%catalog-display-source url)))
  (dolist (source '("http://mirror.example/@app/index" "file:///tmp/b?c@index.json"))
    (check-equal source (taf.core::%catalog-display-source source))))

(deftest test-taf-hub-catalog-fetch-signed-location ()
  ;; End-to-end redirect handling is covered by the CLI fixture. Exercise the
  ;; exact path and query boundaries separately, without any network access.
  (let ((url "https://gitee.com/org/repo/raw/abc/a")
        (prefix "https://raw.giteeusercontent.com/org/repo/raw/abc/a?signature="))
    (flet ((allowed (suffix)
             (taf.core::%catalog-gitee-redirect-p url (concatenate 'string prefix suffix))))
      (check-true (allowed "Gb0-_a%2F%3d"))
      (dolist (suffix (list "" "a?b" "a&b" "a#b" "a " "a%" "a%0" "a%0Z"
                            (make-string 4097 :initial-element #\a)))
        (check-false (allowed suffix))))
    (dolist (target '("http://raw.giteeusercontent.com/org/repo/raw/abc/a?signature=test"
                      "https://raw.giteeusercontent.com@bad/org/repo/raw/abc/a?signature=test"
                      "https://raw.giteeusercontent.com/org/repo/raw/abc/b?signature=test"
                      "https://raw.giteeusercontent.com/org/repo/raw/abc/a?key=test"))
      (check-false (taf.core::%catalog-gitee-redirect-p url target)))))

(deftest test-taf-hub-catalog-fetch-curl-policy ()
  (let* ((url "https://example.org/abc?a=b&c=d")
         (path "output file.bin")
         (argv (taf.core::%catalog-curl-command "curl" url path 123 nil))
         (custom (taf.core::%catalog-curl-command "curl" url path 123 t)))
    (flet ((argument (name) (second (member name argv :test #'equal))))
      (check-equal "--disable" (argument "curl"))
      (check-equal "=https" (argument "--proto"))
      (check-equal "123" (argument "--max-filesize"))
      (check-equal (taf.core::%catalog-native-name path) (argument "--output"))
      (check-equal url (argument "--url")))
    (check-false (member "--location" argv :test #'equal))
    (check-false (member "--disable" custom :test #'equal))
    (check-equal "=http,https" (second (member "--proto-redir" custom :test #'equal)))
    (check-equal "123" (second (member "--max-filesize" custom :test #'equal)))
    (check-true (member "--location" custom :test #'equal))
    (check-true (taf.core::%catalog-retry-download-p 28 "000"))
    (check-true (taf.core::%catalog-retry-download-p 22 "503"))
    (check-false (taf.core::%catalog-retry-download-p 22 "404"))
    (check-false (taf.core::%catalog-retry-download-p 60 "000"))
    (check-false (taf.core::%catalog-retry-download-p 63 "200"))))

(deftest test-taf-hub-catalog-fetch-complete-http-status ()
  (dolist (custom '(nil t))
    (check-true (taf.core::%catalog-complete-http-status-p "200" custom))
    (check-equal custom (taf.core::%catalog-complete-http-status-p "203" custom))
    (dolist (status '("000" "202" "204" "206" "304"))
      (check-false (taf.core::%catalog-complete-http-status-p status custom)))))

(deftest test-taf-hub-catalog-fetch-curl-size-vs-unavailable ()
  (with-taf-hub-temp-dir (root)
    (let* ((attempt 'taf.core::%catalog-curl-attempt)
           (original (symbol-function attempt))
           (file (han.path:join-path root "catalog.json")))
      (unwind-protect
           (loop for (code http reason) in '((63 "200" "size") (22 "404" "download")
                                             (63 "302" "download"))
                 do (setf (symbol-function attempt)
                          (lambda (&rest args)
                            (declare (ignore args))
                            (values http nil code "")))
                    (check-equal reason
                                 (handler-case
                                     (taf.core::%catalog-download "fixture:" file 123 :github)
                                   (taf.core::%catalog-error (e) (taf.core::%catalog-reason e)))))
        (setf (symbol-function attempt) original)))))

(defun %taf-catalog-fetch-fixture (path bytes)
  (ensure-directories-exist path)
  (with-open-file (out path :direction :output :element-type '(unsigned-byte 8)
                            :if-exists :error :if-does-not-exist :create)
    (write-sequence bytes out))
  (han.digest:sha256-file path))

(deftest test-taf-hub-catalog-fetch-local-exact-bytes ()
  (with-taf-hub-temp-dir (root)
    (let* ((index (format nil "file://~A" (han.path:join-path root "mirror dir/index.json")))
           (commit (make-string 40 :initial-element #\a))
           (path "entries/bio/tools/demo/1.2+build-r10/rev-1/interface.zip")
           (location (list commit path))
           (original (han.path:join-path root "mirror dir/interface-catalog/" commit path))
           (sha (%taf-catalog-fetch-fixture original #(0 255 13 10)))
           (taf.core::*catalog-transferred-bytes* 0))
      (flet ((fetch (name limit size digest)
               (taf.core::%catalog-fetch :local index location (han.path:join-path root name)
                                         limit :bytes size :sha digest)))
        (let ((copy (fetch "copied.zip" 4 4 sha)))
          (check-error (taf.core::%catalog-error) (fetch "copied.zip" 4 4 sha))
          (check-true (equalp #(0 255 13 10) (taf.core::%catalog-read-bytes copy 4))))
        (check-error (taf.core::%catalog-error) (fetch "large.zip" 3 nil nil))
        (check-error (taf.core::%catalog-error) (fetch "short.zip" 5 5 sha))
        (check-error (taf.core::%catalog-error) (fetch "wrong.zip" 4 4 "wrong"))
        (check-equal 0 taf.core::*catalog-transferred-bytes*)))))

(deftest test-taf-hub-catalog-fetch-rejects-legacy-and-unsafe-locations ()
  (let ((commit (make-string 40 :initial-element #\b)))
    (dolist (location
             (cons '("main" "catalog.json")
                   (loop for path in '("releases/2026-12-10.3/interface-catalog.zip"
                                       "releases/2026-12-10.3/interface-catalog.zip.parts"
                                       "https://mirror.example/catalog.json"
                                       "/catalog.json" "../catalog.json" "catalog.json#fragment"
                                       "entries/bio/tools/demo/1-r1/rev-1/review.json"
                                       "entries/bio/../demo/1-r1/rev-1/interface.zip"
                                       "entries/bio/tools/demo/1%2Bbuild-r1/rev-1/interface.zip")
                         collect (list commit path))))
      (check-error (taf.core::%catalog-error) (taf.core::%catalog-location-url :github location))
      (check-error (taf.core::%catalog-error) (taf.core::%catalog-local-asset "/tmp/index.json" location)))
    (check-error (taf.core::%catalog-error)
      (taf.core::%catalog-local-asset "https://example.org/index.json" (list commit "catalog.json")))))

(deftest test-taf-hub-catalog-fetch-local-rejects-linked-descendants ()
  (with-taf-hub-temp-dir (root)
    (let* ((index (namestring (han.path:join-path root "index.json")))
           (commit (make-string 40 :initial-element #\b))
           (location (list commit "catalog.json"))
           (outside (han.path:join-path root "outside/"))
           (file (han.path:join-path outside commit "catalog.json"))
           (link (han.path:join-path root "interface-catalog"))
           (sha (%taf-catalog-fetch-fixture file #(123 125))))
      (%repair-test-link outside link)
      (unwind-protect
           (check-error (taf.core::%catalog-error)
             (taf.core::%catalog-fetch :local index location (han.path:join-path root "copy.json")
                                       2 :bytes 2 :sha sha))
        (uiop:run-program (list "unlink" (namestring link))))
      (check-equal sha (han.digest:sha256-file file)))))
