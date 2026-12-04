;;; isled-work-test.el --- Work tracking contracts -*- lexical-binding: t; -*-

;;; Commentary:
;; Check validated wire data and issue actions without contacting a working editor.

;;; Code:
(require 'ert)
(require 'isled-browser)
(require 'isled-work)

(defun isled-work-test--wire ()
  "Return a complete work projection with one completed and one running span."
  '((state . "in-progress") (reason . :json-null) (question . :json-null)
    (since . :json-null) (recorded_seconds . 1800) (running_since . "2026-10-06 10:00:00")
    (spans . (((started . "2026-10-06 09:00:00")
               (stopped . "2026-10-06 09:30:00") (activity . "Implementation"))
              ((started . "2026-10-06 10:00:00")
               (stopped . :json-null) (activity . "Review"))))))

(ert-deftest isled-work-decoder-retains-span-history-and-computes-elapsed-time ()
  (let ((work (isled-work-data-decode (isled-work-test--wire) t)))
    (should (= (length (isled-work-data-spans work)) 2))
    (should (= (isled-work-data-seconds work
               (isled-work-data--time "2026-10-06 10:15:00")) 2700))
    (should (equal (isled-work-data-label work) "  [In progress · 30m 00s]"))
    (should (equal (isled-work-data-duration 2700) "45m 00s"))
    (should (equal (isled-work-data-label (isled-work-data-create)) ""))))

(ert-deftest isled-work-decoder-rejects-lost-fields-and-inconsistent-timing ()
  (should-error (isled-work-data-decode '((state . "queued"))) :type 'isled-work-data-error)
  (let ((wire (copy-tree (isled-work-test--wire))))
    (setf (alist-get 'recorded_seconds wire) 0)
    (should-error (isled-work-data-decode wire t) :type 'isled-work-data-error))
  (let ((wire (copy-tree (isled-work-test--wire))))
    (setf (alist-get 'state wire) "not-queued"
          (alist-get 'reason wire) "clarification"
          (alist-get 'running_since wire) :json-null)
    (should-error (isled-work-data-decode wire) :type 'isled-work-data-error)))

(ert-deftest isled-work-filter-is-separate-from-lifecycle ()
  (let ((criteria (isled-filter-query-criteria "s:open w:awaiting-owner k:feature")))
    (should (equal (alist-get 'status criteria) "open"))
    (should (equal (alist-get 'work_state criteria) "awaiting-owner")))
  (should (equal (alist-get 'work_state (isled-filter-query-criteria "w:proofreading")) "proofreading")))

(ert-deftest isled-work-actions-use-the-selected-issue-and-refresh-on-success ()
  (with-temp-buffer
    (setq major-mode 'isled-mode)
    (setq-local isled--root "/project")
    (let ((row (make-isled-row :issue (isled-issue-create :id "0042"))) commands (refreshes 0))
      (cl-letf (((symbol-function 'isled-row-at) (lambda (&rest _) row))
                ((symbol-function 'isled-process-command)
                 (lambda (root args input callback)
                   (should (equal root "/project")) (should-not input)
                   (push args commands)
                   (funcall callback (isled-command-result-create :status 0 :stdout "Updated" :stderr ""))))
                ((symbol-function 'isled-refresh) (lambda () (cl-incf refreshes))))
        (isled-work-plan)
        (isled-work-prepare)
        (isled-work-queue)
        (isled-work-start "Implementation")
        (isled-work-pause "2026-10-06 09:30:00")
        (isled-work-start-without-timing)
        (isled-work-await-clarification "Which target?")
        (isled-work-await-review)
        (should (= refreshes 8))
        (should (member '("--root" "/project" "work" "plan" "0042") commands))
        (should (member '("--root" "/project" "work" "prepare" "0042") commands))
        (should (member '("--root" "/project" "work" "start" "0042" "--no-clock") commands))
        (should (member '("--root" "/project" "work" "await" "0042" "--reason" "clarification"
                          "--question" "Which target?") commands))
        (should-error (isled-work-await-clarification " ") :type 'user-error)))))

(ert-deftest isled-work-failed-action-never-refreshes-or-retries ()
  (with-temp-buffer
    (setq major-mode 'isled-mode)
    (setq-local isled--root "/project")
    (cl-letf (((symbol-function 'isled-row-at)
               (lambda (&rest _) (make-isled-row :issue (isled-issue-create :id "0042"))))
              ((symbol-function 'isled-refresh) (lambda () (ert-fail "Refreshed after failure")))
              ((symbol-function 'isled-process-command)
               (lambda (_root _args _input callback)
                 (funcall callback (isled-command-result-create :status 1 :stdout "" :stderr "Rejected")))))
      (isled-work-start))))

(ert-deftest isled-work-explicit-pause-keeps-the-phase-visible ()
  (let ((wire (copy-tree (isled-work-test--wire))))
    (setf (alist-get 'label wire) "Verification"
          (alist-get 'running_since wire) :json-null)
    (should (equal (isled-work-data-label (isled-work-data-decode wire))
                   "  [Verification · 30m 00s]"))
    (setf (alist-get 'paused_since wire) "2026-10-06 09:30:00")
    (should (equal (isled-work-data-label (isled-work-data-decode wire))
                   "  [Verification · paused · 30m 00s]"))))

(ert-deftest isled-work-heading-updates-when-state-changes ()
  (let* ((issue (isled-issue-create :id "0042" :status "open" :ready t :kind "feature" :title "Work"))
         (row (make-isled-row :issue issue :heading-key (isled-rows-heading-key issue))))
    (setf (isled-issue-work issue) (isled-work-data-create :state "queued"))
    (should-not (isled-rows-heading-matches-p row issue))
    (should (string-match-p "Queued" (isled-sections--heading issue)))))

(ert-deftest isled-work-pending-question-updates-heading-help ()
  (let* ((work (isled-work-data-create :state "awaiting-owner" :reason "clarification"
                                      :question "First question?"))
         (issue (isled-issue-create :id "0042" :status "open" :ready t :kind "feature"
                                   :title "Work" :work work))
         (row (make-isled-row :issue issue :heading-key (isled-rows-heading-key issue))))
    (setf (isled-work-data-question work) "Changed question?")
    (should-not (isled-rows-heading-matches-p row issue))
    (let* ((heading (isled-sections--heading issue))
           (position (string-match "Question" heading)))
      (should (equal (get-text-property position 'help-echo heading) "Changed question?"))
      (should (eq (get-text-property position 'face heading) 'isled-issue-work-face)))))

(ert-deftest isled-work-actions-roundtrip-through-the-real-cli ()
  (let* ((directory (make-temp-file "isled-work-test-" t))
         (isled-program (or isled-test-program
                            (expand-file-name "target/debug/isled" default-directory))))
    (unwind-protect
        (progn
          (should (zerop (call-process isled-program nil nil nil "--root" directory "init")))
          (should (zerop (call-process isled-program nil nil nil "--root" directory
                                      "add" "Track work" "A concern." "--kind" "feature")))
          (with-temp-buffer
            (setq major-mode 'isled-mode)
            (setq-local isled--root directory)
            (let ((row (make-isled-row :issue (isled-issue-create :id "0001")))
                  (refreshes 0))
              (cl-letf (((symbol-function 'isled-row-at) (lambda (&rest _) row))
                        ((symbol-function 'isled-refresh) (lambda () (cl-incf refreshes))))
                (dolist (action (list #'isled-work-plan #'isled-work-prepare
                                     #'isled-work-queue #'isled-work-start
                                     (lambda () (isled-work-await-clarification "Which target?"))))
                  (let ((expected (1+ refreshes)) (deadline (+ (float-time) 5)))
                    (funcall action)
                    (while (and (< refreshes expected) (< (float-time) deadline))
                      (accept-process-output nil 0.02))
                    (should (= refreshes expected)))))))
          (with-temp-buffer
            (should (zerop (call-process isled-program nil t nil "--root" directory "snapshot")))
            (let* ((snapshot (isled-snapshot-decode (buffer-string)))
                   (work (isled-issue-work (car (isled-snapshot-issues snapshot)))))
              (should (equal (isled-work-data-state work) "awaiting-owner"))
              (should (equal (isled-work-data-question work) "Which target?"))
              (should-not (isled-work-data-running-since work))
              (should (= (length (isled-work-data-spans work)) 1))
              (should (isled-work-span-stopped (car (isled-work-data-spans work)))))))
      (delete-directory directory t))))

(ert-deftest isled-work-configured-picker-roundtrips-label-prompt-and-clock ()
  (skip-unless isled-test-program)
  (let ((root (make-temp-file "isled-custom-work-" t))
        (isled-program isled-test-program))
    (unwind-protect
        (progn
          (should (zerop (call-process isled-program nil nil nil "--root" root "init")))
          (should (zerop (call-process isled-program nil nil nil "--root" root
                                      "add" "Integration" "Verify the change." "--kind" "feature")))
          (with-temp-file (expand-file-name ".issues/workflow.toml" root)
            (insert "[states.integration]\nlabel='Integration'\nclock='auto'\n"
                    "[states.integration.reasons.check]\nlabel='Final check'\nprompt='Which build?'\n"))
          (with-temp-buffer
            (setq major-mode 'isled-mode)
            (setq-local isled--root root)
            (let ((row (make-isled-row :issue (isled-issue-create :id "0001")))
                  refreshed)
              (cl-letf (((symbol-function 'isled-row-at) (lambda (&rest _) row))
                        ((symbol-function 'isled-refresh) (lambda () (setq refreshed t)))
                        ((symbol-function 'completing-read)
                         (lambda (_prompt entries &rest _) (caar entries)))
                        ((symbol-function 'read-string)
                         (lambda (prompt &rest _) (should (equal prompt "Which build? ")) "Release build")))
                (isled-work-set)
                (let ((deadline (+ (float-time) 5)))
                  (while (and (not refreshed) (< (float-time) deadline))
                    (accept-process-output nil 0.02)))
                (should refreshed))))
          (with-temp-buffer
            (should (zerop (call-process isled-program nil t nil "--root" root "snapshot")))
            (let* ((issue (car (isled-snapshot-issues (isled-snapshot-decode (buffer-string)))))
                   (work (isled-issue-work issue)))
              (should (equal (isled-work-data-question work) "Release build"))
              (should (isled-work-data-running-since work))
              (should (string-match-p "Final check" (isled-sections--heading issue))))))
      (delete-directory root t))))

(ert-deftest isled-work-current-summary-does-not-inherit-stale-detail-spans ()
  (let* ((current (isled-work-data-create :state "awaiting-owner" :reason "review"
                                         :recorded-seconds 2700))
         (summary (isled-issue-create :id "0042" :work current))
         (body (isled-issue-create :id "0042" :content "Retained body"
                                  :work (isled-work-data-decode (isled-work-test--wire) t)))
         (merged (isled-data--merge summary (isled-detail-create :id "0042" :issue body))))
    (should (eq (isled-issue-work merged) current))
    (should-not (isled-work-data-spans (isled-issue-work merged)))
    (should (equal (isled-issue-content merged) "Retained body"))))


(ert-deftest isled-work-since-is-required-nullable-and-outside-heading-labels ()
  (let ((wire (copy-tree (isled-work-test--wire))))
    (setf (alist-get 'since wire) "2026-10-06 08:00:00")
    (let ((work (isled-work-data-decode wire)))
      (should (equal (isled-work-data-since work)
                     (isled-work-data--time "2026-10-06 08:00:00")))
      (should-not (string-match-p "2026" (isled-work-data-label work))))
    (dolist (bad '("2026-02-30 08:00:00" "2026-10-06T08:00:00Z" 42))
      (setf (alist-get 'since wire) bad)
      (should-error (isled-work-data-decode wire) :type 'isled-work-data-error))
    (setf (alist-get 'since wire) "2026-10-06 08:00:00"
          (alist-get 'state wire) "not-queued"
          (alist-get 'running_since wire) :json-null)
    (should-error (isled-work-data-decode wire) :type 'isled-work-data-error)
    (should-error (isled-work-data-decode (assq-delete-all 'since wire))
                  :type 'isled-work-data-error)))

(ert-deftest isled-work-bounded-view-keeps-wire-order-and-rejects-duplicate-identities ()
  (let* ((wire (json-parse-string (isled-loading-test--wire 'view)
                                 :object-type 'alist :array-type 'array
                                 :null-object :json-null :false-object :json-false))
         (view (alist-get 'view wire)))
    (setf (alist-get 'issues view) (vconcat (reverse (append (alist-get 'issues view) nil))))
    (let* ((response (isled-frontend-decode (json-serialize wire :null-object :json-null :false-object :json-false)))
           (snapshot (isled-data-accept response)))
      (should (equal (mapcar #'isled-issue-id (isled-snapshot-issues snapshot)) '("0002" "0001"))))
    (setf (alist-get 'issues view) (vector (aref (alist-get 'issues view) 0)
                                         (aref (alist-get 'issues view) 0)))
    (should-error (isled-frontend-decode (json-serialize wire :null-object :json-null :false-object :json-false))
                  :type 'isled-snapshot-error)))

(ert-deftest isled-work-preparation-decodes-filters-and-labels-without-a-clock ()
  (dolist (state '("planning" "prepared"))
    (let ((wire (copy-tree (isled-work-test--wire))))
      (setf (alist-get 'state wire) state)
      (should (isled-work-data-running-since (isled-work-data-decode wire)))
      (setf (alist-get 'running_since wire) :json-null
            (alist-get 'spans wire) (list (car (alist-get 'spans wire))))
      (let* ((work (isled-work-data-decode wire t))
             (issue (isled-issue-create :id "0042" :status "open" :ready t
                                       :kind "feature" :title "Offline notes" :work work))
             (heading (isled-sections--heading issue))
             (position (string-match (capitalize state) heading)))
        (should position)
        (should (eq (get-text-property position 'face heading) 'isled-issue-work-face))
        (should (equal (isled-work-data-label work)
                       (format "  [%s · 30m 00s]" (capitalize state))))
        (should-not (isled-work-data-running-since work))
        (should (= (length (isled-work-data-spans work)) 1)))
      (should (equal (alist-get 'work_state
                               (isled-filter-query-criteria (concat "s:open w:" state)))
                     state)))))

(ert-deftest isled-work-rejects-previous-browsing-wire-version ()
  (let* ((wire (json-parse-string (isled-loading-test--wire 'view)
                                 :object-type 'alist :array-type 'array
                                 :null-object :json-null :false-object :json-false)))
    (setf (alist-get 'schema_version wire) 5)
    (should-error (isled-frontend-decode
                   (json-serialize wire :null-object :json-null :false-object :json-false))
                  :type 'isled-snapshot-error)))

(provide 'isled-work-test)
;;; isled-work-test.el ends here
