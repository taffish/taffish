(in-package :taf.core)

;;;; Keep one row per installed release. A software repair is never authorized
;;;; by this operation, even if the installation changed while fetching.

(defun %interface-upgrade-targets (targets all-installed-p)
  (if all-installed-p
      (when targets (%hub-error "interface-target"))
      (let* ((items (%hub-normalize-targets targets "upgrade --interfaces"))
             (id (getf (first items) :version-id)))
        (unless (and (= (length items) 1)
                     (or (null id) (%hub-version-id-info (%hub-normalize-version-id id))))
          (%hub-error "interface-target"))
        items)))

(defun %interface-upgrade-item (plan bulk-p)
  (let* ((report (getf plan :interface))
         (reason (if report (getf report :reason) (getf plan :reason)))
         (status (cond
                   ((equal reason "private-or-unknown-source")
                    (if bulk-p :skipped :failed))
                   ((not (eq (getf plan :action) :skip)) :failed)
                   ((eq (getf report :status) :invalid) :failed)
                   (reason (if (and bulk-p (equal reason "missing")) :skipped :failed))
                   (t (case (getf report :status)
                        (:adopted :updated)
                        (:would-adopt :would-update)
                        (:current :current)
                        (otherwise :failed))))))
    (list :package-name (or (getf plan :package-name) (getf plan :query))
          :version-id (or (getf plan :version-id) (getf plan :requested-version-id))
          :status status :reason reason :interface report)))

(defun %interface-upgrade-result (plans scope bulk-p preview-p)
  (let ((items (map 'vector (lambda (plan) (%interface-upgrade-item plan bulk-p)) plans)))
    (flet ((number-of (status) (count status items :key (lambda (item) (getf item :status)))))
      (list :schema "taffish.interface-upgrade/v1" :operation :upgrade-interfaces
            :scope scope :dry-run-p preview-p :exit-code (if (plusp (number-of :failed)) 1 0)
            :summary (list :total (length items) :would-update (number-of :would-update)
                           :updated (number-of :updated) :current (number-of :current)
                           :skipped (number-of :skipped) :failed (number-of :failed))
            :items items))))

(defun %interface-upgrade-print (result)
  (loop for item across (getf result :items) do
    (format t "~&~A ~A [~(~A~)]~@[ ~A~]~%" (getf item :package-name)
            (or (getf item :version-id) "") (getf item :status) (getf item :reason))
    (when (getf item :interface) (%hub-print-interface (getf item :interface))))
  (let ((s (getf result :summary)))
    (%hub-print-message "interface.totals" :total (getf s :total) :pending (getf s :would-update)
                        :updated (getf s :updated) :current (getf s :current)
                        :skipped (getf s :skipped) :failed (getf s :failed))))

(defun %interface-upgrade-key (plan)
  (list (getf plan :package-name) (getf plan :version-id) (getf plan :preconditions)))

(defun %interface-upgrade-apply (work fresh)
  ;; Intersect with the original selection. A concurrent addition cannot enter
  ;; the approved batch, and a removed or replaced installation cannot vanish.
  (let ((locked (make-hash-table :test #'equal)))
    (dolist (plan (getf fresh :plans))
      (when (eq (getf plan :action) :skip)
        (setf (gethash (%interface-upgrade-key plan) locked) plan)))
    (dolist (plan work)
      (let ((match (gethash (%interface-upgrade-key plan) locked)))
        (setf (getf plan :interface)
              (if match
                  (%hub-post-install (getf match :resolved-result))
                  (%hub-interface-failure "plan-changed")))))))

(defun hub-upgrade-interfaces (&key targets all-installed-p (scope :user)
                                user-home system-home system-bin-dir
                                dry-run-p yes-p json-p (verbose t))
  "Preview exact installed descriptions. Only YES-P permits a data-only update."
  (when (and dry-run-p yes-p) (%hub-error "interface-confirm"))
  (let ((selection (%interface-upgrade-targets targets all-installed-p))
        (bin (%taffish-system-bin-dir system-bin-dir)))
    (setf scope (%normalize-taffish-scope scope))
    (case scope
      (:user (setf user-home (%hub-selected-root (%taffish-user-home user-home))))
      (:system (setf system-home (%hub-selected-root (%taffish-system-home system-home)))))
    (flet ((inspect-batch ()
             (%hub-repair-plan selection nil :all scope user-home system-home bin all-installed-p)))
      (%with-interface-catalog-cache ()
        (let* ((preview
                 (handler-case (inspect-batch)
                   (simple-error (e)
                     (list :plans (list (list :query (or (getf (first selection) :query) "apps/")
                                             :requested-version-id (getf (first selection) :version-id)
                                             :action :blocked :reason (princ-to-string e)))))))
               (plans (getf preview :plans))
               (target (first selection))
               (artifact (getf (first plans) :artifact-name)))
          ;; Only the resolved artifact stands alone. Package names and
          ;; command aliases require an explicit ID, even if they contain -v.
          (when (and target artifact
                     (if (equal (getf target :query) artifact)
                         (getf target :version-id)
                         (null (getf target :version-id))))
            (%hub-error "interface-target"))
          (%hub-repair-check-interfaces preview)
          (when yes-p
            (let ((work (remove-if-not (lambda (p) (eq :interface (%hub-repair-work p))) plans)))
              (when work
                (dolist (plan work) (%hub-prepare-interface (getf plan :resolved-result)))
                (%hub-call-with-write-locks
                 (getf preview :home) (getf preview :bin-dir)
                 (lambda () (%interface-upgrade-apply work (inspect-batch)))))))
          (let ((result (%interface-upgrade-result plans scope all-installed-p (not yes-p))))
            (when verbose
              (if json-p
                  (format t "~A~%" (han.json:encode-json (%hub-diagnostic-json-value result)))
                  (%interface-upgrade-print result)))
            result))))))
