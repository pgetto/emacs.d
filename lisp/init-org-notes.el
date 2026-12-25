;;; init-org-notes.el --- Linked task notes -*- lexical-binding: t -*-

(require 'org-id)
(require 'org-archive)

(defun phil/org-file (name)
  (expand-file-name name org-directory))

(defun phil/org-note-status ()
  "Return active, completed or archivable for notes with linked tasks."
  (when-let* ((ids (org-entry-get-multivalued-property nil "TASK_IDS")))
    (let ((status 'archivable))
      (dolist (id ids)
        (let ((target (org-id-find id 'marker)))
          (if (not target)
              (setq status 'active)
            (org-with-point-at target
              (if (not (org-entry-is-done-p))
                  (setq status 'active)
                (while (and (eq status 'archivable) (org-up-heading-safe))
                  (when (member (org-get-todo-state) org-not-done-keywords)
                    (setq status 'completed))))))))
      (if (and (eq status 'archivable) (member "reference" (org-get-tags)))
          'completed
        status))))

(defun phil/org-fold-completed-notes (&rest _)
  (org-with-wide-buffer
   (org-map-entries
    (lambda ()
      (when (memq (phil/org-note-status) '(completed archivable))
        (org-fold-hide-subtree)))
    "TASK_IDS<>\"\"" nil)))

(defun phil/org-setup-notes ()
  (when (and buffer-file-name (equal (file-truename buffer-file-name) (file-truename (phil/org-file "notes.org"))))
    (setq-local org-archive-location (concat (phil/org-file "notes-archive.org") "::* Archive"))
    (add-hook 'org-cycle-hook (lambda (state)
                                (when (eq state 'contents) (phil/org-fold-completed-notes))) nil t)
    (phil/org-fold-completed-notes)))

(add-hook 'org-mode-hook #'phil/org-setup-notes)
(setq org-id-extra-files (mapcar #'phil/org-file '("notes.org" "notes-archive.org" "done.org")))

(defun phil/org-review-notes ()
  "Show archive candidates. Archive individually with the regular Org command."
  (interactive)
  (find-file (phil/org-file "notes.org"))
  (widen)
  (let ((matches (delq nil (org-map-entries
                            (lambda () (when (eq (phil/org-note-status) 'archivable) (point)))
                            "TASK_IDS<>\"\"" nil))))
    (if matches
        (progn
          (org-cycle-overview)
          (dolist (pos matches) (goto-char pos) (org-fold-show-context 'tags-tree))
          (goto-char (car matches)))
      (phil/org-fold-completed-notes))
    (message "%d archive candidates. Review before archiving with C-c C-x C-s" (length matches))))

(defun phil/org-move-to-notes (beg end title)
  "Move selected task text or a child heading into notes.org and link both ways."
  (interactive
   (if (use-region-p)
       (list (region-beginning) (region-end) (read-string "Note title: "))
     (org-back-to-heading t)
     (list (point) (save-excursion (org-end-of-subtree t t))
           (org-get-heading t t t t))))
  (unless (and buffer-file-name (file-equal-p buffer-file-name (phil/org-file "plan.org")))
    (user-error "Select text in plan.org"))
  (when (or (string-blank-p title) (string-match-p "[]\n]" title)) (user-error "Invalid title"))
  (let* ((source (current-buffer))
         (notes (find-file-noselect (phil/org-file "notes.org")))
         (text (buffer-substring-no-properties beg end))
         (subtree (string-match-p "\\`\\*+ " text))
         (finish (copy-marker end t))
         (start (copy-marker beg t))
         (changes (nconc (prepare-change-group source) (prepare-change-group notes)))
         committed)
    (save-excursion
      (goto-char beg)
      (when (and subtree (org-get-todo-state)) (user-error "Keep task headings in the plan"))
      (when (string-match-p "^\\*+ " text)
        (unless (and subtree (= end (save-excursion (org-end-of-subtree t t))))
          (user-error "Select a complete note subtree or body text"))
        (when (save-excursion (re-search-forward (concat "^\\*+ +" org-todo-regexp "\\_>") end t))
          (user-error "Selection contains tasks")))
      (when subtree (unless (org-up-heading-safe) (user-error "No parent task")))
      (org-back-to-heading t)
      (while (and (not (org-get-todo-state)) (org-up-heading-safe)))
      (unless (and (org-get-todo-state) (> beg (line-end-position))) (user-error "Select content under a task"))
      (unwind-protect
          (progn
            (activate-change-group changes)
            (let ((task-id (org-id-get-create))
                  (task (org-get-heading t t t t))
                  note-id)
              (with-current-buffer notes
                (org-with-wide-buffer
                 (goto-char (point-max))
                 (unless (bolp) (insert "\n"))
                 (let ((pos (point)))
                   (if subtree (org-paste-subtree 1 text)
                     (insert "* " title "\n" text "\n"))
                   (goto-char pos)
                   (setq note-id (org-id-get-create))
                   (org-entry-put nil "TASK_IDS" task-id)
                   (org-end-of-meta-data t)
                   (insert (org-link-make-string (concat "id:" task-id) task) "\n"))))
              (delete-region start finish)
              (goto-char start)
              (insert (org-link-make-string (concat "id:" note-id) title))
              (when (string-suffix-p "\n" text) (insert "\n")))
            (setq committed t))
        (if committed (accept-change-group changes) (cancel-change-group changes)))))
  (message "Linked note created. Save both plan.org and notes.org"))

(provide 'init-org-notes)
;;; init-org-notes.el ends here
