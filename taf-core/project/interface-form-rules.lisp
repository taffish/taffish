(in-package :taf.core)

;;;; Shared help-v1 shapes, equality, encoding domains and rule bounds.

(defun %form-object (object required optional location)
  (%cwl-object object (append required optional) location)
  (dolist (key required) (%cwl-required object key location))
  object)

(defun %form-bare-shape (raw-type)
  (%cwl-nonnull (%interface-type-shape raw-type)))

(defun %form-shape-tag (shape)
  (if (consp shape) (first shape) shape))

(defun %form-scalar-class (shape)
  (let ((tag (%form-shape-tag shape)))
    (cond ((member tag '("int" "long" "float" "double") :test #'equal) :number)
          ((member tag '("string" :enum) :test #'equal) :string)
          ((equal tag "boolean") :boolean))))

(defun %form-equal (a b)
  (cond ((and (numberp a) (numberp b)) (= a b))
        ((and (hash-table-p a) (hash-table-p b))
         (and (= (hash-table-count a) (hash-table-count b))
              (loop for key being the hash-keys of a using (hash-value value)
                    always (%form-equal value (gethash key b :missing)))))
        ((and (han.json:json-array-p a) (han.json:json-array-p b))
         (and (= (length a) (length b)) (every #'%form-equal a b)))
        (t (equal a b))))

(defun %form-encoding-domain-p (value expression)
  ;; The six permitted expressions were identified during binding validation.
  ;; We only need their documented domain, never their output string.
  (let ((path-p (member expression '("$(tf_word_v1(self.path))" "$(tf_paths_v1(self))")
                        :test #'equal))
        (shell-p (not (equal expression "$(tf_csv_v1(self))"))))
    (labels ((allowed (item)
               (let ((s (if path-p
                            (and (hash-table-p item) (gethash "path" item))
                            item)))
                 (and (stringp s)
                      (notany (lambda (c)
                                (or (member (char-code c) '(0 10 13))
                                    (and shell-p (find c ";&|<>`"))))
                              s)
                      (not (and shell-p (search "$(" s)))))))
      (if (han.json:json-array-p value) (every #'allowed value) (allowed value)))))

(defun %form-count-bounds (node location)
  (let ((low (gethash "min" node :missing)) (high (gethash "max" node :missing)))
    (unless (and (or (typep low '(integer 0)) (eq low :missing))
                 (or (typep high '(integer 0)) (eq high :missing))
                 (or (numberp low) (numberp high))
                 (or (eq low :missing) (eq high :missing) (<= low high)))
      (%interface-invalid location "count requires consistent non-negative integer bounds."))
    (values (if (eq low :missing) 0 low) (unless (eq high :missing) high))))
