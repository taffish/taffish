(in-package :taf.core)

;;;; The Index selects the site. A catalog can only supply validated, pinned
;;;; locations within the official repository, never a host or a local root.

(declaim (special *default-gitee-host* *default-gitee-owner*))

(defun %catalog-site (source)
  (cond ((equal source (%default-index-url)) :github)
        ((equal source (%china-index-url)) :gitee)
        ((and (%hub-non-empty-string-p source)
              (or (%hub-file-url-path source) (not (search "://" source)))) :local)))

(defun %catalog-display-source (source)
  ;; Keep the original value for transport and the API, not for diagnostics.
  (if (%hub-http-url-p source)
      (let* ((start (+ 3 (search "://" source)))
             (end (or (position-if (lambda (c) (find c "?#")) source) (length source)))
             (authority-end (or (position #\/ source :start start :end end) end))
             (at (position #\@ source :from-end t :start start :end authority-end)))
        (concatenate 'string (subseq source 0 start)
                     (subseq source (if at (1+ at) start) end)))
      source))

(defun %catalog-location-url (site location)
  (destructuring-bind (commit path) location
    (ecase site
      (:github (format nil "~A~A/~A" +catalog-url-prefix+ commit path))
      (:gitee (format nil "https://~A/~A/interface-catalog/raw/~A/~A"
                      *default-gitee-host* *default-gitee-owner* commit path)))))

(defun %catalog-local-asset (index-source location)
  (destructuring-bind (commit path) location
    (let* ((index (or (%hub-file-url-path index-source) index-source))
           (mirror (han.path:parent-directory-pathname (han.path:absolute-pathname index))))
      (han.path:join-path (%hub-selected-root mirror) "interface-catalog/" commit path))))

(defun %catalog-gitee-redirect-p (url target)
  ;; A Gitee raw GET redirects once to its signed content host. No path,
  ;; repository, commit or filename may change and no other parameters apply.
  (let ((base (format nil "https://~A/" *default-gitee-host*)))
    (when (and (%hub-string-prefix-p base url) (stringp target))
      (let* ((prefix (concatenate 'string "https://raw.giteeusercontent.com/"
                                  (subseq url (length base)) "?signature="))
             (start (length prefix)))
        (and (%hub-string-prefix-p prefix target)
             (< start (length target) (+ start 4097))
             (loop for i from start below (length target)
                   for c = (char target i)
                   always (cond ((char= c #\%)
                                 (and (< (+ i 2) (length target))
                                      (digit-char-p (char target (1+ i)) 16)
                                      (digit-char-p (char target (+ i 2)) 16)
                                      (incf i 2)))
                                (t (or (%ascii-alpha-char-p c) (%cwl-ascii-digit-p c)
                                       (find c "-_+=.~"))))))))))

(defun %catalog-curl-command (curl url file limit custom-p)
  ;; Old curl versions check only the advertised length. Bound actual writes
  ;; as well, even with a chunked body. The fixed shell only sets the limit;
  ;; the executable, filename and URL are separate argv values.
  (append (list "/bin/sh" "-c"
                "ulimit -f \"$1\" || exit 125; shift; export LC_ALL=C LANG=C; exec \"$@\""
                "taf-update" (write-to-string (ceiling limit 512))
                curl)
          ;; Only user-selected HTTP(S) indexes inherit curl's client defaults.
          ;; For official indexes and catalog assets --disable must come first.
          (unless custom-p (list "--disable"))
          (list "--globoff" "--silent" "--show-error" "--fail"
                "--connect-timeout" "15" "--max-time" "120"
                "--max-filesize" (write-to-string limit))
          (if custom-p
              '("--location" "--max-redirs" "5" "--proto" "=http,https"
                "--proto-redir" "=http,https")
              '("--proto" "=https"))
          (list "--output" (%catalog-native-name file)
                "--write-out" "%{http_code} %{redirect_url}" "--url" url)))

(defun %catalog-retry-download-p (code status)
  (or (member code '(6 7 18 28 52 56))
      (and (member code '(0 22))
           (member status '("408" "429" "500" "502" "503" "504") :test #'equal))))

(defun %catalog-complete-http-status-p (status custom-index-p)
  ;; A transforming proxy may return a complete custom Index with HTTP 203.
  (or (equal status "200") (and custom-index-p (equal status "203"))))

(defun %catalog-curl-attempt (curl url file limit custom-p)
  (multiple-value-bind (out err code)
      (han.os:run-program (%catalog-curl-command curl url file limit custom-p)
                          :output :string :error-output :string :ignore-error-status t)
    (let* ((text (%hub-trim-string (or out "")))
           (split (position #\Space text)))
      (values (subseq text 0 split) (when split (subseq text (1+ split))) code err))))

(defun %catalog-download (url destination limit site &key index-p)
  ;; The destination is inside an owned, private staging directory. The
  ;; redirect response and each failed transfer are discarded before retry.
  (let ((curl (han.os:find-executable "curl"))
        (current url)
        (custom-index-p (and index-p (null site)))
        (redirected nil)
        (retries 0))
    (unless curl
      (if index-p (%hub-error "update-no-curl" :url (%catalog-display-source url))
          (%catalog-fail "download" "curl is unavailable.")))
    (loop
      (multiple-value-bind (status target code err)
          (%catalog-curl-attempt curl current destination limit custom-index-p)
        (when (and (eql code 0) (null target)
                   (%catalog-complete-http-status-p status custom-index-p))
          (return destination))
        (when (%catalog-safe-file destination t) (delete-file destination))
        (cond
          ((and (eql code 0) (equal status "302") (eq site :gitee)
                (not redirected) (%catalog-gitee-redirect-p url target))
           (setf current target redirected t))
          ((and (< retries 2) (%catalog-retry-download-p code status))
           (sleep (incf retries)))
          (t
           ;; Never echo a signed URL, a response body, or raw redirect data.
           (let ((message (%hub-trim-string (or err "")))
                 (detail (format nil "curl ~A, HTTP ~A" code
                                 (if (and (= (length status) 3)
                                          (every #'%cwl-ascii-digit-p status))
                                     status "unknown"))))
             (if index-p
                 (%hub-error "update-download" :url (%catalog-display-source url)
                             :detail (if (and (null site) (equal url (%catalog-display-source url))
                                              (plusp (length message))
                                              (notany (lambda (c) (find c '(#\Return #\Newline #\? #\@))) message)
                                              (not (search "://" message))
                                              (not (search "authorization:" message :test #'char-equal)))
                                         (%operation-safe-text message)
                                         detail))
                 (%catalog-fail "download" "Download failed (~A)." detail)))))))))

(defun %catalog-fetch-index (url)
  (%call-with-catalog-temp-directory
   (%hub-selected-root (han.path:temporary-directory))
   (lambda (directory)
     (let ((path (han.path:join-path directory "index.json")))
       (%catalog-download url path +catalog-index-limit+ (%catalog-site url) :index-p t)
       (%catalog-safe-file path)
       (%catalog-read-bytes path +catalog-index-limit+)))))

(defun %catalog-copy-bounded (source output limit)
  (%catalog-safe-file source)
  (with-open-file (in source :direction :input :element-type '(unsigned-byte 8))
    (let ((n (file-length in))
          (buffer (make-array 65536 :element-type '(unsigned-byte 8))))
      (%catalog-ensure (and n (<= n limit)) "size" "File exceeds ~D bytes." limit)
      (loop with left = n
            for chunk = (min left (length buffer))
            while (plusp chunk)
            do (%catalog-ensure (= (read-sequence buffer in :end chunk) chunk)
                                "size" "Unexpected end of file.")
               (write-sequence buffer output :end chunk)
               (decf left chunk))
      (%catalog-ensure (null (read-byte in nil nil)) "size" "File grew during copy."))))

(defun %catalog-check-fetched (file limit bytes sha)
  (%catalog-safe-file file)
  (let ((size (with-open-file (in file :direction :input :element-type '(unsigned-byte 8))
                (file-length in))))
    (%catalog-ensure (and size (<= 1 size limit) (or (null bytes) (eql size bytes)))
                     "size" "Unexpected size ~A, expected ~A bytes."
                     size (or bytes (format nil "1..~D" limit)))
    (when sha
      (let ((actual (han.digest:sha256-file file)))
        (%catalog-ensure (equal sha actual)
                         "digest" "SHA-256 mismatch for ~A, expected ~A, got ~A."
                         (file-namestring file) sha actual)))
    size))

(defun %catalog-fetch (site index-source location destination max-bytes &key bytes sha)
  (let ((limit (min max-bytes (or bytes max-bytes))))
    (%catalog-ensure (not (%catalog-safe-file destination t))
                     "path" "Download destination already exists.")
    (ecase site
      (:local
       (with-open-file (out destination :direction :output :element-type '(unsigned-byte 8)
                                        :if-exists :error :if-does-not-exist :create)
         (%catalog-copy-bounded (%catalog-local-asset index-source location) out limit)))
      ((:github :gitee)
       ;; A signed redirect can have a larger HTML body than the small parts
       ;; table. Its data is discarded and never treated as the requested file.
       (%catalog-download (%catalog-location-url site location) destination
                          (if (eq site :gitee) (max 4096 limit) limit) site)))
    (let ((n (%catalog-check-fetched destination limit bytes sha)))
      (unless (eq site :local) (incf *catalog-transferred-bytes* n)))
    destination))

(defun %catalog-fetch-parts (site index-source manifest destination)
  (let* ((parts (getf manifest :parts))
         (source (getf parts :source))
         (directory (han.path:parent-directory-pathname destination))
         (table (han.path:join-path directory "interface-catalog.zip.parts"))
         (prefix (subseq (second source) 0 (1+ (position #\/ (second source) :from-end t)))))
    (%catalog-fetch site index-source source table 16384
                    :bytes (getf parts :bytes) :sha (getf parts :sha))
    (let ((rows (%catalog-part-rows manifest (%catalog-read-bytes table 16384))))
      (with-open-file (out destination :direction :output :element-type '(unsigned-byte 8)
                                       :if-exists :error :if-does-not-exist :create)
        (loop for (name size sha) in rows
              for location = (list (first source) (concatenate 'string prefix name))
              for file = (han.path:join-path directory name)
              do (%catalog-fetch site index-source location file size :bytes size :sha sha)
                 (%catalog-copy-bounded file out size)
                 (delete-file file))))
    (%catalog-check-fetched destination +catalog-zip-limit+
                            (getf manifest :zip-bytes) (getf manifest :zip-sha))
    destination))

(defun %catalog-fetch-archive (site index-source manifest destination)
  (let ((source (getf manifest :zip-source)))
    (if (and (getf manifest :parts)
             (or (eq site :gitee)
                 (and (eq site :local)
                      (not (%catalog-safe-file (%catalog-local-asset index-source source) t)))))
        (%catalog-fetch-parts site index-source manifest destination)
        (%catalog-fetch site index-source source destination +catalog-zip-limit+
                        :bytes (getf manifest :zip-bytes) :sha (getf manifest :zip-sha)))))
