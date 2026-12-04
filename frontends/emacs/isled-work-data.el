;;; isled-work-data.el --- Typed work state and timing -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Sacha De Vos
;; SPDX-License-Identifier: MIT
;; Author: Sacha De Vos
;; Assisted-by: Codex:GPT-6
;; Keywords: tools

;;; Commentary:
;; Validate work projections once and keep elapsed-time formatting independent
;; of subprocesses and browser positions.

;;; Code:
(require 'cl-lib)
(require 'subr-x)
(require 'seq)
(require 'time-date)

(define-error 'isled-work-data-error "Invalid Isled work data")

(cl-defstruct (isled-work-data (:constructor isled-work-data-create))
  "Validated work summary with an optional complete span history."
  (state "not-queued") label-text reason question since (recorded-seconds 0) running-since spans paused-since)

(cl-defstruct (isled-work-span (:constructor isled-work-span-create))
  "One validated UTC work span."
  started stopped activity)

(defun isled-work-data--field (wire key)
  "Read required KEY from WIRE, decoding JSON null as nil."
  (unless (and (listp wire) (assq key wire))
    (signal 'isled-work-data-error (list (format "Missing work field: %s" key))))
  (let ((value (alist-get key wire))) (unless (eq value :json-null) value)))

(defun isled-work-data--time (text)
  "Decode canonical UTC TEXT, or signal invalid work data."
  (unless (and (stringp text)
               (string-match-p "\\`[0-9]\\{4\\}-[0-9]\\{2\\}-[0-9]\\{2\\} [0-9]\\{2\\}:[0-9]\\{2\\}:[0-9]\\{2\\}\\'" text))
    (signal 'isled-work-data-error '("Invalid UTC work time")))
  (let ((time (condition-case nil
                  (date-to-time (concat (replace-regexp-in-string " " "T" text) "Z"))
                (error (signal 'isled-work-data-error '("Invalid UTC work date"))))))
    (unless (equal text (format-time-string "%Y-%m-%d %H:%M:%S" time t))
      (signal 'isled-work-data-error '("Invalid UTC work date")))
    time))

(defun isled-work-data--id-p (value)
  "Return non-nil for a stable workflow ID in VALUE."
  (let ((case-fold-search nil))
    (and (stringp value)
         (string-match-p "\\`[a-z][a-z0-9]*\\(?:-[a-z0-9]+\\)*\\'" value))))

(defun isled-work-data-decode (wire &optional complete)
  "Decode WIRE into typed work data; COMPLETE requires validated spans."
  (let* ((state (isled-work-data--field wire 'state))
         (reason (isled-work-data--field wire 'reason))
         (question (isled-work-data--field wire 'question))
         (since (isled-work-data--field wire 'since))
         (seconds (isled-work-data--field wire 'recorded_seconds))
         (paused (when (assq 'paused_since wire) (isled-work-data--field wire 'paused_since)))
         (running (isled-work-data--field wire 'running_since)))
    (unless (and (isled-work-data--id-p state)
                 (or (null (assq 'label wire)) (stringp (alist-get 'label wire)))
                 (or (null paused) (and (null running) (not (equal state "not-queued"))))
                 (natnump seconds)
                 (or (null reason) (and (isled-work-data--id-p reason)
                                        (not (equal state "not-queued"))))
                 (or (null question) (and reason (stringp question)
                                          (not (string-match-p "[\n\r\0]" question))
                                          (not (string-empty-p (string-trim question)))))
                 (or (null running) (not (equal state "not-queued")))
                 (or (null since) (not (equal state "not-queued"))))
      (signal 'isled-work-data-error '("Invalid work summary")))
    (let ((work (isled-work-data-create
                 :state state :label-text (alist-get 'label wire) :reason reason :question question
                 :since (and since (isled-work-data--time since))
                 :paused-since (and paused (isled-work-data--time paused))
                 :recorded-seconds seconds
                 :running-since (and running (isled-work-data--time running)))))
      (when complete
        (setf (isled-work-data-spans work)
              (isled-work-data--spans (isled-work-data--field wire 'spans) work)))
      work)))

(defun isled-work-data--spans (wire work)
  "Decode WIRE spans and verify their timing agrees with WORK."
  (unless (or (listp wire) (vectorp wire))
    (signal 'isled-work-data-error '("Work spans must be an array")))
  (let ((seconds 0) previous-end previous-start spans)
    (seq-doseq (item wire)
      (let* ((start (isled-work-data--time (isled-work-data--field item 'started)))
             (stop-text (isled-work-data--field item 'stopped))
             (stop (and stop-text (isled-work-data--time stop-text)))
             (activity (isled-work-data--field item 'activity)))
        (unless (and (stringp activity) (not (string-match-p "[\n\r\0|]" activity))
                     (equal activity (string-trim activity))
                     (or (null stop) (not (time-less-p stop start)))
                     (or (null previous-start)
                         (and previous-end (not (time-less-p start previous-end)))))
          (signal 'isled-work-data-error '("Invalid or overlapping work spans")))
        (when stop (cl-incf seconds (round (float-time (time-subtract stop start)))))
        (setq previous-start start previous-end stop)
        (push (isled-work-span-create :started start :stopped stop :activity activity) spans)))
    (unless (and (= seconds (isled-work-data-recorded-seconds work))
                 (equal (and previous-start (null previous-end) previous-start)
                        (isled-work-data-running-since work)))
      (signal 'isled-work-data-error '("Work totals disagree with span history")))
    (nreverse spans)))

(defun isled-work-data-seconds (work &optional now)
  "Return elapsed seconds for WORK at NOW, defaulting to the current time."
  (+ (isled-work-data-recorded-seconds work)
     (if-let ((start (isled-work-data-running-since work)))
         (max 0 (floor (float-time (time-subtract (or now (current-time)) start))))
       0)))

(defun isled-work-data-duration (seconds &optional running)
  "Format elapsed SECONDS, keeping seconds beyond an hour when RUNNING."
  (if (>= seconds 3600)
      (concat (format "%dh %02dm" (/ seconds 3600) (% (/ seconds 60) 60))
              (when running (format " %02ds" (% seconds 60))))
    (format "%dm %02ds" (/ seconds 60) (% seconds 60))))

(defun isled-work-data-label (work &optional now style-name)
  "Return a compact state and completed time for WORK.
With NOW, include the running span at that time and always show its seconds.
Without NOW, return stable text suitable for heading change detection.
If supplied, call STYLE-NAME on the nonempty status name before display."
  (if (null work) ""
    (let* ((state (isled-work-data-state work))
           (label (or (isled-work-data-label-text work) (pcase state
                    ("not-queued" "") ("queued" "Queued")
                    ("planning" "Planning") ("prepared" "Prepared")
                    ("in-progress" "In progress")
                    ("awaiting-owner" (if (equal (isled-work-data-reason work) "review")
                                          "Review" (or (and (equal (isled-work-data-reason work) "clarification") "Question") (isled-work-data-reason work) state)))
                    (_ (or (isled-work-data-reason work) state)))))
           (running (and now (isled-work-data-running-since work)))
           (seconds (if running (isled-work-data-seconds work now)
                      (isled-work-data-recorded-seconds work)))
           (timed (or running (> seconds 0))))
      (if (and (string-empty-p label) (not timed)) ""
        (concat "  [" (if (and style-name (not (string-empty-p label)))
                          (funcall style-name label) label)
                (when (isled-work-data-paused-since work) " · paused")
                (if (and timed (not (string-empty-p label))) " · " "")
                (when timed (isled-work-data-duration seconds running)) "]")))))

(provide 'isled-work-data)
;;; isled-work-data.el ends here
