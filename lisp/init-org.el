;;; init-org.el --- Notes and task management -*- lexical-binding: t -*-

;;; Commentary:
;;; Code:

;; Global shortcuts
(keymap-global-set "C-c l" #'org-store-link)
(keymap-global-set "C-c a" #'org-agenda)
(keymap-global-set "C-c c" #'org-capture)

;; File locations
(setq
 org-directory (expand-file-name "~/Documents/org")
 org-default-notes-file (expand-file-name "inbox.org" org-directory)
 org-agenda-files (mapcar (lambda (file) (expand-file-name file org-directory)) '("plan.org" "inbox.org"))
 org-archive-location (concat (expand-file-name "done.org" org-directory) "::* Archive"))

;; Task management
(setq
 org-todo-keywords '((sequence "TODO(t)" "NEXT(n)" "WAITING(w)" "|" "DONE(d)" "CANCELLED(c)"))
 org-log-done 'time)

;; Plan views
(defun phil/org-weekly-title (&optional time)
  "Return the weekly agenda title for the Monday of TIME's week."
  (let* ((date (decode-time time))
         (days-since-monday (mod (1- (decoded-time-weekday date)) 7)))
    (format-time-string "Agenda - Week of %d-%b-%Y"
                        (encode-time 0 0 12 (- (decoded-time-day date) days-since-monday)
                                     (decoded-time-month date) (decoded-time-year date)))))

(defun phil/org-plan-header (title)
  "Center TITLE with one line of space above it."
  (let ((half-width (/ (string-pixel-width (propertize title 'face 'header-line)) 2)))
    (list (propertize " " 'display
                      `(space :align-to (- center (,half-width)) :height 2.0 :ascent 90))
          title)))

(defvar-local phil/org-plan-state nil)

(defun phil/org-task-group (state through)
  "Classify the current open task, including deadlines up to THROUGH."
  (when (member state org-not-done-keywords)
    (cond
     ((member "urgent" (org-get-tags nil t)) 'urgent)
     ((when-let* ((deadline (org-get-deadline-time (point))))
        (<= (time-to-days deadline) through)) 'due)
     ((equal state "WAITING") 'waiting)
     ((or (equal state "NEXT") (equal (org-entry-get nil "PRIORITY") "A")) 'topic))))

(defun phil/org-weekly-tree ()
  "Show open actions and deadlines through the selected week's Sunday."
  (let ((sunday (+ phil/calendar-week-start 6)))
    (org-scan-tags 'sparse-tree
                   (lambda (state _tags _level) (phil/org-task-group state sunday))
                   t)))

(defun phil/org-show-plan (state &optional day)
  "Display STATE in the current plan buffer."
  (setq day (or day (org-today)))
  (phil/calendar-week (when (eq state 'weekly) (- day (mod (1- day) 7))))
  (org-remove-occur-highlights)
  (let ((title (pcase state
                 ('overview (org-cycle-overview) "Agenda - Overview")
                 ('weekly (phil/org-weekly-tree) (phil/org-weekly-title (org-time-from-absolute day)))
                 ('monthly (org-cycle-content) (format-time-string "Agenda - %b-%Y"))
                 ('all (org-fold-show-all '(headings blocks)) "Agenda - Show All"))))
    (setq phil/org-plan-state state)
    (setq-local header-line-format (phil/org-plan-header title)))
  (when (invisible-p (point)) (goto-char (point-min))))

(defun phil/org-cycle-plan ()
  "Cycle plan views, preserving Org's table and prefix commands."
  (interactive)
  (cond
   ((or current-prefix-arg (org-at-table-p)) (call-interactively #'org-shifttab))
   ((eq phil/org-plan-state 'overview)
    (require 'org-agenda)
    (let ((refresh (and org-agenda-sticky (get-buffer "*Org Agenda(d)*")))
          (org-agenda-window-setup 'current-window))
      (org-agenda nil "d")
      (when refresh (phil/calendar-go (org-today)))))
   (t (phil/org-show-plan
       (pcase phil/org-plan-state
         ('weekly 'monthly)
         ('monthly 'all)
         (_ 'overview))))))

(defun phil/org-bind-shifttab (command)
  "Bind Shift-Tab to COMMAND only in this buffer."
  (unless (eq (local-key-binding (kbd "<backtab>")) command)
    (use-local-map (copy-keymap (current-local-map)))
    (dolist (key '("<backtab>" "S-<tab>" "S-TAB"))
      (keymap-local-set key command))))

(defun phil/org-setup-plan ()
  (when (and buffer-file-name (file-equal-p buffer-file-name (expand-file-name "plan.org" org-directory)))
    (phil/org-bind-shifttab #'phil/org-cycle-plan)
    (keymap-local-set "C-c W" #'phil/calendar-toggle-week)
    (phil/incoming-setup)))

(add-hook 'org-mode-hook #'phil/org-setup-plan)

(defun phil/org-open-plan (state &optional day)
  (find-file (expand-file-name "plan.org" org-directory))
  (widen)
  (phil/org-show-plan state day)
  (goto-char (point-min)))

(defun phil/org-open-weekly ()
  "Open the weekly plan from the daily agenda."
  (interactive)
  (phil/org-open-plan 'weekly (phil/calendar-day)))

(defun phil/org-plan-view (match)
  "Open the monthly or weekly plan from the agenda dispatcher."
  (phil/org-open-plan (if (equal match "") 'monthly 'weekly))
  ;; Leave the dispatcher before it adds agenda text properties to plan.org.
  (throw 'exit nil))

(with-eval-after-load 'org-agenda
  (add-to-list 'org-agenda-custom-commands '("m" "Monthly plan" phil/org-plan-view ""))
  (add-to-list 'org-agenda-custom-commands '("w" "Weekly plan" phil/org-plan-view "weekly")))

;; Daily agenda
(require 'init-org-calendar)
(require 'init-org-notes)
(require 'init-org-incoming)
(require 'init-org-briefing)

(defun phil/org-refresh-weekly-tasks ()
  "Restore the weekly filter after inserting or updating tasks."
  (when (eq phil/org-plan-state 'weekly)
    (save-excursion (phil/org-weekly-tree))
    (when (invisible-p (point)) (goto-char (point-min)))))

(add-hook 'phil/incoming-plan-changed-hook #'phil/org-refresh-weekly-tasks)

(defun phil/org-daily-entry (line day)
  "Classify one live agenda LINE, keeping its source marker and key bindings."
  (when-let* ((marker (get-text-property 0 'org-hd-marker line)))
    (org-with-point-at marker
      (let* ((state (org-get-todo-state))
             (deadline (org-get-deadline-time (point)))
             (priority (or (org-entry-get nil "PRIORITY") "B"))
             (topic (when-let* ((path (org-get-outline-path)))
                      (string-join path " / ")))
             (group (pcase (phil/org-task-group state (+ day 7))
                      ('topic (or topic (file-name-base (buffer-file-name))))
                      (section section))))
        (when group
          (when (and topic (equal state "WAITING"))
            (when (> (length topic) 40)
              (setq topic (concat (substring topic 0 39) "…")))
            (setq line (concat line (propertize (format " (%s)" topic)
                                                'org-marker marker 'org-hd-marker marker 'face 'shadow))))
          (list group (if (eq group 'due) (time-to-days deadline) (aref priority 0))
                (if deadline
                    (let ((hard (member "hard" (org-get-tags nil t))))
                      (concat line (propertize (format-time-string
                                                (if hard "   Hard deadline %d-%b" "   Due %d-%b") deadline)
                                               'org-marker marker 'org-hd-marker marker
                                               'face (if hard 'warning 'org-date))))
                  line)))))))

(defun phil/org-plan-sparse-tree ()
  "Run Org's sparse tree dispatcher in the editable plan."
  (interactive)
  (find-file (expand-file-name "plan.org" org-directory))
  (widen)
  (phil/calendar-week nil)
  (call-interactively #'org-sparse-tree)
  (setq phil/org-plan-state nil)
  (setq-local header-line-format (phil/org-plan-header "Agenda - Filtered plan")))

(defun phil/org-daily-layout ()
  "Group native agenda rows once, preserving the plan's topic order."
  (phil/org-bind-shifttab #'phil/org-open-weekly)
  (phil/calendar-keys)
  (keymap-local-set "C-c /" #'phil/org-plan-sparse-tree)
  (let ((groups nil) (inhibit-read-only t)
        (header (text-properties-at (point-min))))
    (goto-char (point-min))
    (while (not (eobp))
      (when-let* ((row (phil/org-daily-entry (buffer-substring (point) (line-end-position)) (phil/calendar-day))))
        (push row (alist-get (car row) groups nil nil #'equal)))
      (forward-line 1))
    (erase-buffer)
    (setq-local header-line-format (phil/org-plan-header (phil/calendar-format "Agenda - %d-%b-%Y" (phil/calendar-day))))
    (setq-local line-spacing 0.1
                outline-regexp "^[^ \t\n]"
                outline-level (lambda () 1))
    (add-to-invisibility-spec '(outline . t))
    (dolist (key (append '(urgent due) (seq-filter #'stringp (reverse (mapcar #'car groups))) '(waiting)))
      (when-let* ((rows (alist-get key groups nil nil #'equal)))
        (unless (bobp) (insert "\n"))
        (let ((start (point)))
          (insert (pcase key ('urgent "Urgent") ('due "Upcoming deadlines") ('waiting "Waiting for") (_ key)))
          (add-text-properties start (point) header)
          (put-text-property start (point) 'face 'org-agenda-structure)
          (put-text-property start (point) 'keymap (define-keymap "TAB" #'outline-toggle-children))
          (insert "\n"))
        (dolist (row (seq-sort-by #'cadr #'< (nreverse rows)))
          (insert (nth 2 row) "\n"))))
    (unless groups (insert (apply #'propertize "No tasks for today" header)))
    (phil/calendar-setup header)
    (phil/incoming-setup)
    (goto-char (point-min))))

(with-eval-after-load 'org-agenda
  (add-to-list 'org-agenda-custom-commands
               '("d" "Daily agenda" alltodo ""
                 ((org-agenda-prefix-format "  ")
                  (org-agenda-remove-tags t)
                  (org-agenda-sorting-strategy '(category-keep))
                  (org-agenda-finalize-hook '(phil/org-daily-layout))))))

;; Editing
(setq
 org-hide-emphasis-markers t
 org-catch-invisible-edits 'show
 org-support-shift-select t
 org-highlight-sparse-tree-matches nil)

(setq
 org-startup-indented t
 org-startup-folded 'content)

(defun phil/org-space-sections (beg end)
  "Add space above section headings between BEG and END."
  (save-excursion
    (goto-char beg)
    (beginning-of-line)
    (remove-overlays (point) end 'phil/org-spacing t)
    ;; Stretch the space after the stars.  Folding can hide the heading's newline.
    (while (re-search-forward "^\\*\\*? " end t)
      (let ((top-level (= (current-column) 2)))
        (when (and (org-at-heading-p) (not (org-get-todo-state)))
          (let ((gap (make-overlay (1- (point)) (point))))
            (overlay-put gap 'phil/org-spacing t)
            (overlay-put gap 'evaporate t)
            (overlay-put gap 'display
                         (if top-level '(space :height 2.0 :ascent 90) '(space :height 1.5 :ascent 87)))))))))

(defun phil/org-setup-spacing ()
  (setq-local line-spacing 0.1)
  (jit-lock-register #'phil/org-space-sections))

(add-hook 'org-mode-hook #'phil/org-setup-spacing)

;; Insert links from the clipboard
(maybe-require-package 'org-cliplink)

(provide 'init-org)
;;; init-org.el ends here
