;;; init-org-briefing.el --- Import the work briefing into Incoming -*- lexical-binding: t -*-

(require 'init-org-incoming)
(require 'map)

(defvar phil/briefing-process nil)
(defvar phil/briefing-timer nil)
(defvar phil/briefing-attempts nil)
(defvar phil/briefing-host "pgetto-XPS-8960")
(defconst phil/briefing-root (expand-file-name "../scripts/" (file-name-directory (or load-file-name buffer-file-name))))
(defconst phil/briefing-zone "America/New_York")

(defun phil/briefing-snapshot ()
  "Send only relevant outline metadata, including current unsaved edits."
  (mapconcat
   (lambda (name)
     (with-current-buffer (phil/incoming-file name)
       (org-with-wide-buffer
        (concat name "\n"
                (mapconcat
                 #'identity
                 (org-map-entries
                  (lambda ()
                    (json-serialize
                     (list :path (phil/incoming-path) :state (org-get-todo-state)
                           :priority (org-entry-get nil "PRIORITY") :deadline (org-entry-get nil "DEADLINE")
                           :source_id (org-entry-get nil "SOURCE_ID") :decision (org-entry-get nil "DECISION")
                           :snooze (org-entry-get nil "SNOOZE")
                           :destination (org-entry-get nil "DESTINATION") :url (org-entry-get nil "SOURCE_URL")))))
                 "\n")))))
   '("plan.org" "inbox.org" "incoming.org" "done.org") "\n"))

(defun phil/briefing-queue (item)
  (pcase-let* (((map :register :message :kind :path :title :priority :state :target :detail) item)
               (id (concat "register:" register (unless (equal kind "new") (concat ":" message ":" kind))))
               (url (concat "https://mail.google.com/mail/u/0/#all/" message)))
    (unless (and (string-match-p (rx bos "A" (+ digit) eos) register)
                 (string-match-p (rx bos (+ hex-digit) eos) message)
                 (member kind '("new" "update" "follow-on"))
                 (not (string-match-p "[\n\r]" (concat detail path title)))
                 (not (string-match-p (rx (or "[[" "]]")) (concat title detail)))
                 (or (null target) (phil/incoming-date-p target)))
      (user-error "Invalid proposal for %s" register))
    (unless (phil/incoming-seen-p id)
      (phil/incoming-target path)
      (if (equal kind "update")
          (let (changes)
            (when state (setq changes (plist-put changes :state state)))
            (when title (setq changes (plist-put changes :title title)))
            (when priority (setq changes (plist-put changes :priority priority)))
            (when target (setq changes (plist-put changes :due target)))
            (when changes (phil/incoming-propose-update id path url detail changes)))
        (unless (and title (not (string-blank-p title)) (member state '(nil "TODO" "WAITING" "NEXT")))
          (user-error "Invalid new task for %s" register))
        (unless (or (assoc (concat path " / " title) (phil/incoming-destinations))
                    (seq-some (lambda (row) (and (equal path (plist-get row :path))
                                                 (equal title (plist-get row :title))))
                              (phil/incoming-rows)))
          (phil/incoming-add id title path (or priority "B") url detail target
                             (or state (if (equal kind "follow-on") "NEXT" "TODO"))))))))

(defun phil/briefing-import (result)
  "Validate the briefing response and save only the review queue."
  (unless (eq (plist-get result :ok) t)
    (user-error "Briefing unavailable: %s" (plist-get result :reason)))
  (let ((count 0))
    (with-current-buffer (phil/incoming-file "incoming.org")
      (when (buffer-modified-p) (user-error "Save incoming.org before importing"))
      (atomic-change-group
        (dolist (id (plist-get result :trashed_pending))
          (when-let* ((row (seq-find (lambda (r) (equal id (plist-get r :id))) (phil/incoming-rows))))
            (when (string-prefix-p "register:" id)
              (org-with-point-at (plist-get row :marker)
                (org-entry-put nil "DISMISSED_ON" (format-time-string "%F"))
                (org-entry-put nil "DECISION" "dismiss")))))
        (dolist (item (plist-get result :proposals))
          (when (phil/briefing-queue item) (cl-incf count)))
        (when (buffer-modified-p) (save-buffer))))
    (phil/incoming-update)
    (when (get-buffer phil/incoming-buffer)
      (with-current-buffer phil/incoming-buffer
        (phil/incoming-render (plist-get (get-text-property (point) 'proposal) :id))))
    count))

(defun phil/briefing-date ()
  (format-time-string "%F" nil phil/briefing-zone))

(defun phil/briefing-stamp ()
  (expand-file-name ".work-briefing-last" org-directory))

(defun phil/briefing-decision (incoming today)
  "Read the decision at point from Incoming or the actual task."
  (if incoming
      (pcase (org-entry-get nil "DECISION")
        ("accept" "accepted")
        ("dismiss" "dismissed")
        ('nil (when-let* ((until (org-entry-get nil "SNOOZE"))
                          ((phil/incoming-date-p until))
                          ((string> until today)))
                (concat "snoozed until " until))))
    (pcase (org-get-todo-state)
      ("DONE" "completed")
      ((or "TODO" "WAITING" "NEXT") "accepted"))))

(defun phil/briefing-decisions ()
  "Collect saved register decisions.  An actual task supersedes its intake record."
  (let ((decisions (make-hash-table :test #'equal))
        (today (phil/briefing-date))
        (pattern (rx bos "register:A" (+ digit)
                     (optional ":" (+ hex-digit) ":" (or "follow-on" "update")) eos)))
    (dolist (name '("incoming.org" "plan.org" "inbox.org" "done.org"))
      (with-current-buffer (phil/incoming-file name)
        (when (buffer-modified-p) (user-error "Save %s before sending decisions" name))
        (org-with-wide-buffer
         (org-map-entries
          (lambda ()
            (when-let* ((id (org-entry-get nil "SOURCE_ID"))
                        ((string-match-p pattern id))
                        (status (phil/briefing-decision (equal name "incoming.org") today)))
              (puthash id status decisions)))))))
    (mapcar (lambda (id) (list :source_id id :status (gethash id decisions)))
            (sort (hash-table-keys decisions) #'string<))))

(defun phil/briefing-feedback ()
  "Open interactive Codex to reconcile saved decisions with the work register."
  (interactive)
  (unless (equal (system-name) phil/briefing-host)
    (user-error "Register feedback runs on %s" phil/briefing-host))
  (let ((decisions (phil/briefing-decisions)))
    (unless decisions (user-error "No saved register decisions"))
    (let ((prompt (with-temp-buffer
                    (insert-file-contents (expand-file-name "org-register.txt" phil/briefing-root))
                    (concat (buffer-string) (json-serialize (vconcat decisions))))))
      (let* ((bundled "/usr/lib/chatgpt/resources/codex")
             (codex (or (executable-find "codex")
                        (executable-find bundled)
                        (user-error "Cannot find the Codex CLI"))))
        (apply #'start-process "org-register" nil "ghostty"
               (concat "--working-directory=" (expand-file-name user-emacs-directory))
               "-e" codex
               ;; The desktop bundle lacks the standalone CLI's background server.
               (append (when (file-equal-p codex bundled) '("--no-daemon"))
                       (list "--" prompt)))))))

(defun phil/briefing-sync ()
  "Pull verified recommendations without giving the model write access to Org."
  (interactive)
  (when (process-live-p phil/briefing-process) (user-error "Briefing import already running"))
  (let* ((default-directory user-emacs-directory)
         (snapshot (phil/briefing-snapshot))
         (decisions (when (equal (system-name) phil/briefing-host)
                      (condition-case nil (phil/briefing-decisions) (user-error nil))))
         (dir (make-temp-file "org-briefing-" t))
         (output (expand-file-name "result.json" dir))
         (prompt (with-temp-buffer
                   (insert-file-contents (expand-file-name "org-briefing.txt" phil/briefing-root))
                   (concat (buffer-string) "\nRegister decisions:\n" (json-serialize (vconcat decisions))
                           "\nOutline snapshot:\n" snapshot))))
    (setq phil/briefing-process
          (make-process
           :name "org-briefing" :connection-type 'pipe :noquery t
           :command (list "codex" "exec" "--ephemeral" "--no-subagents" "--sandbox" "read-only"
                          "--output-schema" (expand-file-name "org-briefing.json" phil/briefing-root)
                          "--output-last-message" output "-")
           :sentinel
           (lambda (proc _)
             (when (memq (process-status proc) '(exit signal))
               (unwind-protect
                   (condition-case err
                       (progn
                         (unless (zerop (process-exit-status proc))
                           (user-error "Codex exited with status %d" (process-exit-status proc)))
                         (unless (equal snapshot (phil/briefing-snapshot))
                           (user-error "Tasks changed during import. Run M-x phil/briefing-sync again"))
                         (let* ((data (with-temp-buffer
                                        (insert-file-contents output)
                                        (json-parse-buffer :object-type 'plist :array-type 'list :null-object nil)))
                                (count (phil/briefing-import data)))
                           (write-region (phil/briefing-date) nil (phil/briefing-stamp) nil 'silent)
                           (message "Work briefing: %d new recommendations" count)
                           (when (and (equal (system-name) phil/briefing-host)
                                      (or (plist-get data :feedback) (plist-get data :trashed_pending)))
                             (display-warning 'org-briefing
                                              "Register updates pending. Run M-x phil/briefing-feedback."
                                              :warning))))
                     (error (message "Work briefing import failed: %s" (error-message-string err))))
                 (when (file-exists-p output) (delete-file output))
                 (delete-directory dir))))))
    (run-at-time 900 nil (lambda (proc) (when (process-live-p proc) (delete-process proc))) phil/briefing-process)
    (process-send-string phil/briefing-process prompt)
    (process-send-eof phil/briefing-process)
    (message "Checking work briefing…")))

(defun phil/briefing-check ()
  (unless (equal (car phil/briefing-attempts) (phil/briefing-date))
    (setq phil/briefing-attempts (cons (phil/briefing-date) 0)))
  (when (and (< (cdr phil/briefing-attempts) 2)
             (not (process-live-p phil/briefing-process))
             (<= 1 (string-to-number (format-time-string "%u" nil phil/briefing-zone)) 5)
             (>= (string-to-number (format-time-string "%H" nil phil/briefing-zone)) 6)
             (not (equal (phil/briefing-date)
                         (ignore-errors (with-temp-buffer
                                          (insert-file-contents (phil/briefing-stamp))
                                          (buffer-string))))))
    (cl-incf (cdr phil/briefing-attempts))
    (phil/briefing-sync)))

(when (timerp phil/briefing-timer) (cancel-timer phil/briefing-timer))
(when (and (not noninteractive) (equal (system-name) phil/briefing-host))
  (setq phil/briefing-timer (run-at-time 60 3600 #'phil/briefing-check)))

(provide 'init-org-briefing)
;;; init-org-briefing.el ends here
