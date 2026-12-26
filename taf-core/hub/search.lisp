(in-package :taf.core)

;;;; ============================================================
;;;; hub / search.lisp
;;;; ============================================================

(defparameter *hub-search-default-limit* 20)

(defun %hub-search-ws-p (char)
  (member char '(#\Space #\Tab #\Newline #\Return) :test #'char=))

(defun %hub-search-split-query (query)
  (unless (%hub-non-empty-string-p query)
    (%hub-error "keyword-missing"))
  (let ((terms nil)
        (start nil))
    (labels ((emit (end)
               (when start
                 (let ((term (subseq query start end)))
                   (when (%hub-non-empty-string-p term)
                     (push (string-downcase term) terms)))
                 (setf start nil))))
      (loop for i from 0 below (length query)
            for char = (char query i) do
              (if (%hub-search-ws-p char)
                  (emit i)
                  (unless start
                    (setf start i))))
      (emit (length query)))
    (let ((result (nreverse terms)))
      (unless result
        (%hub-error "keyword-missing"))
      result)))

(defun %hub-search-meta-values (meta key)
  (let ((value (%hub-json-ref meta key)))
    (if (member key '("keywords" "categories") :test #'string=)
        (when (han.json:json-array-p value)
          (loop for item across value when (stringp item) collect item))
        (when (stringp value) (list value)))))

(defun %hub-search-fields (package-name package-entry record latest-id)
  "Group strings by rank. Keep optional metadata tied to this record."
  (let ((artifact (and latest-id (%hub-record-artifact-name package-entry record)))
        (command (%hub-json-ref record "command"))
        (runtime (%hub-json-ref record "runtime"))
        (paths (%hub-json-ref record "paths"))
        (container (%hub-json-ref record "container"))
        (source (%hub-json-ref record "source"))
        (meta (%hub-json-ref record "meta")))
    (append
     (list
      (list 700 nil package-name (%hub-json-string package-entry "name")
            (%hub-json-string record "name"))
      (list 600 :artifact artifact)
      (list 600 nil (%hub-json-string command "name")
            (%hub-json-string (%hub-json-ref package-entry "command") "name"))
      (list 250 nil latest-id
            (%hub-json-string record "version") (%hub-json-string record "tag"))
      (list 180 nil (%hub-json-string record "kind"))
      (list 90 nil (%hub-json-string record "repository_slug"))
      (let ((repository (%hub-json-string source "repository")))
        (list 90 (and repository (search "://" repository) :url) repository))
      (list 90 :url (%hub-json-string package-entry "repository_url")
            (%hub-json-string record "repository_url") (%hub-json-string source "repository_url")
            (%hub-json-string source "html_url"))
      (list 60 nil (%hub-json-string container "image"))
      (list 1 nil (%hub-json-integer-string record "release")
            (%hub-json-string record "license")
            (and (han.json:json-object-p runtime) (%hub-json-bool-string runtime "pipe"))
            (and (han.json:json-object-p runtime) (%hub-json-bool-string runtime "command_mode"))
            (%hub-json-string paths "main") (%hub-json-string paths "help")
            (%hub-json-string paths "dockerfile") (%hub-json-string container "dockerfile")
            (%hub-json-string container "image_tag") (%hub-json-string source "ref")
            (%hub-json-string source "commit")))
     (when (han.json:json-object-p meta)
       (loop for (key weight) in '(("keywords" 230) ("category" 150) ("categories" 150)
                                   ("domain" 100) ("summary" 120) ("description" 80))
             for values = (%hub-search-meta-values meta key)
             when values collect (list* weight (concatenate 'string "meta." key) values))))))

(defun %hub-search-word-p (term)
  ;; Limit separator variants to compounds such as "file-format".
  (and (find-if (lambda (c) (find c "-_")) term)
       (loop for i below (length term) for c = (char term i)
             always (or (alphanumericp c)
                        (and (find c "-_") (plusp i) (< (1+ i) (length term))
                             (alphanumericp (char term (1+ i))))))))

(defun %hub-search-meta-char= (a b)
  (or (char-equal a b) (and (find a "-_ ") (find b "-_ "))))

(defun %hub-search-hit-score (term value weight key word-p)
  (when (and (stringp value) (or (not (eq key :artifact)) (= (length value) (length term))))
    (let ((at (search term value :test #'char-equal)))
      (cond (at (+ weight (cond ((= (length value) (length term)) 300)
                                ((zerop at) 180)
                                (t 0))))
            ((and word-p (stringp key) (search term value :test #'%hub-search-meta-char=))
             (1- weight))))))

(defun %hub-search-score (terms fields)
  "Every term must match. Count its best hit once, even in repeated metadata."
  (let ((total 0) (matched nil))
    (dolist (term terms)
      (let ((best 0)
            (word-p (%hub-search-word-p term))
            (address-p (find-if (lambda (ch) (find ch "/:.")) term)))
        (loop for (weight key . values) in fields
              unless (and (eq key :url) (not address-p)) do
                (dolist (value values)
                  (let ((score (%hub-search-hit-score term value weight key word-p)))
                    (when score
                      (when (stringp key) (pushnew key matched :test #'string=))
                      (setf best (max best score))))))
        (when (zerop best) (return-from %hub-search-score nil))
        (incf total best)))
    (values total (nreverse matched))))

(defun %hub-search-match-json (match &optional compact-p)
  (let ((row (han.json:json-object
              (cons "name" (getf match :name))
              (cons "kind" (or (getf match :kind) :null))
              (cons "version_id" (or (getf match :version-id) :null))
              (cons "command" (or (getf match :command) :null)))))
    (if compact-p
        (setf (gethash "summary" row) (or (%hub-short-summary (getf match :record)) :null)
              (gethash "matched_fields" row) (coerce (getf match :matched-fields) 'vector))
        (setf (gethash "repository_url" row) (or (getf match :repository-url) :null)
              (gethash "container_image" row) (or (getf match :container-image) :null)))
    row))

(defun %hub-search-category-hit-p (match)
  (not (null (intersection (getf match :matched-fields)
                           '("meta.category" "meta.categories") :test #'equal))))

(defun %hub-search-match< (a b)
  (let ((score-a (or (getf a :score) 0))
        (score-b (or (getf b :score) 0))
        (name-a (or (getf a :name) ""))
        (name-b (or (getf b :name) "")))
    (cond ((/= score-a score-b) (> score-a score-b))
          ((eq (%hub-search-category-hit-p a) (%hub-search-category-hit-p b))
           (string< name-a name-b))
          (t (%hub-search-category-hit-p a)))))

(defun %hub-search-package (package-name package-entry terms)
  (unless (han.json:json-object-p package-entry)
    (return-from %hub-search-package nil))
  (let* ((versions (%hub-json-ref package-entry "versions"))
         (latest-version-id (%hub-json-string package-entry "latest"))
         (record (and (han.json:json-object-p versions)
                      latest-version-id
                      (han.json:get-json versions latest-version-id))))
    ;; Package discovery is still possible without a usable default.
    (unless (and (han.json:json-object-p record)
                 (%hub-index-identity-p record package-name latest-version-id))
      (setf record package-entry latest-version-id nil))
    (multiple-value-bind (score matched-fields)
        (%hub-search-score terms (%hub-search-fields package-name package-entry record
                                                    latest-version-id))
      (when score
        (let ((container (%hub-json-ref record "container")))
          (list* :name package-name
                :kind (%hub-json-string record "kind")
                :version-id latest-version-id
                :command (%hub-record-command-name package-entry record)
                :repository-url (or (%hub-json-string record "repository_url")
                                    (%hub-json-string package-entry
                                                      "repository_url"))
                :container-image (and (han.json:json-object-p container)
                                      (%hub-json-string container "image"))
                :score score
                :record record
                (when matched-fields (list :matched-fields matched-fields))))))))

(defun %hub-search-limit-results (matches limit)
  (cond
    ((null limit) matches)
    ((<= (length matches) limit) matches)
    (t
     (subseq matches 0 limit))))

(defun %print-hub-search-result (result &optional compact-p)
  (let ((matches (getf result :matches))
        (total (getf result :total)))
    (%hub-print-message "search.header" :query (getf result :query))
    (unless compact-p
      (%print-hub-info-field "scope" (string-downcase (string (getf result :scope))))
      (%print-hub-info-field "index" (getf result :index-file)))
    (%print-hub-info-field "found" total)
    (%print-hub-info-field "showing" (length matches))
    (if matches
        (loop for match in matches
              for i from 1 do
                (format t "  ~2D. ~A" i (getf match :name))
                (when (getf match :command)
                  (format t "  ~A" (getf match :command)))
                (when (getf match :kind)
                  (format t "  ~A" (getf match :kind)))
                (when (getf match :version-id)
                  (format t "  ~A" (getf match :version-id)))
                (format t "~%")
                (let ((summary (%hub-short-summary (getf match :record))))
                  (when summary (format t "      ~A~%" summary)))
                (when (and (not compact-p) (getf match :matched-fields))
                  (format t "      ~{~A~^, ~}~%" (getf match :matched-fields)))
                (when (and (not compact-p) (getf match :container-image))
                  (format t "      ~A: ~A~%"
                          (%hub-message "search.item.image")
                          (getf match :container-image)))
                (when (and (not compact-p) (getf match :repository-url))
                  (format t "      ~A : ~A~%"
                          (%hub-message "search.item.repo")
                          (getf match :repository-url))))
        (%hub-print-message "search.no-matches")))
  nil)

(defun hub-search (&key
                     query
                     (scope :user)
                     user-home
                     system-home
                     (limit *hub-search-default-limit*)
                     (offset 0)
                     json-p
                     compact-p
                     (verbose t))
  (check-type offset (integer 0 *))
  (let* ((normalized-scope (%normalize-taffish-scope scope))
         (user-home-path (%taffish-user-home user-home))
         (system-home-path (%taffish-system-home system-home))
         (home (%taffish-home :scope normalized-scope
                              :user-home user-home-path
                              :system-home system-home-path))
         (index-file (%hub-index-file home))
         (index (%hub-load-index home "search"))
         (packages (%hub-json-ref index "packages"))
         (terms (%hub-search-split-query query)))
    (unless (han.json:json-object-p packages)
      (%hub-error "index-missing-object"
                  :command "search"
                  :field "packages"))
    (let* ((matches
             (sort
              (remove nil
                      (mapcar
                       (lambda (package-name)
                         (%hub-search-package
                          package-name
                          (han.json:get-json packages package-name)
                          terms))
                       (han.json:json-keys packages)))
              #'%hub-search-match<))
           (shown (%hub-search-limit-results (nthcdr offset matches) limit))
           (result (list :scope normalized-scope
                         :home (%directory-namestring home)
                         :index-file (han.path:->namestring index-file)
                         :query query
                         :terms terms
                         :total (length matches)
                         :limit limit
                         :matches shown)))
      (when verbose
        (if json-p
            (format t "~A"
                    (han.json:encode-json
                     (map 'vector (lambda (m) (%hub-search-match-json m compact-p)) shown)
                     :indent (unless compact-p 2)))
            (%print-hub-search-result result compact-p)))
      result)))
