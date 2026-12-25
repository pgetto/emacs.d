;;; init-org-incoming.el --- Review proposed tasks -*- lexical-binding: t -*-

(require 'org)
(require 'seq)

(defconst phil/incoming-buffer "*Incoming*")
(defvar-local phil/incoming-banner nil)
(defvar-local phil/incoming-marks nil)
(defvar-local phil/incoming-expanded nil)
(defvar phil/incoming-plan-changed-hook nil
  "Hook run in the plan buffer after applying a batch that changed it.")

(defun phil/incoming-file (name)
  "Use live buffers and refuse to overwrite external changes."
  (let* ((file (expand-file-name name org-directory))
         (buffer (or (find-buffer-visiting file) (find-file-noselect file))))
    (with-current-buffer buffer
      (unless (verify-visited-file-modtime buffer)
        (user-error "%s changed on disk. Reconcile it before reviewing" name)))
    buffer))

(defun phil/incoming-path ()
  (string-join (org-get-outline-path t) " / "))

(defun phil/incoming-destinations ()
  (with-current-buffer (phil/incoming-file "plan.org")
    (org-with-wide-buffer
     (delq nil (org-map-entries
                (lambda ()
                  (unless (org-entry-is-done-p)
                    (cons (phil/incoming-path) (point-marker)))))))))

(defun phil/incoming-rows ()
  "Read pending proposals. Keep decisions in the same file for future imports."
  (with-current-buffer (phil/incoming-file "incoming.org")
    (org-with-wide-buffer
     (delq nil
           (org-map-entries
            (lambda ()
              (let ((id (org-entry-get nil "SOURCE_ID"))
                    (until (org-entry-get nil "SNOOZE")))
                (when (and id (not (org-entry-get nil "DECISION"))
                           (or (not until) (not (string> until (format-time-string "%F")))))
                  (list :id id :marker (point-marker) :title (org-get-heading t t t t)
                        :state (or (org-entry-get nil "PROPOSED_STATE") "TODO")
                        :update (org-entry-get nil "UPDATE_PATH")
                        :before (when-let* ((old (org-entry-get nil "BEFORE")))
                                  (json-parse-string old :object-type 'plist :null-object nil))
                        :priority (or (org-entry-get nil "RANK") "B")
                        :path (org-entry-get nil "DESTINATION")
                        :due (org-entry-get nil "TARGET") :url (org-entry-get nil "SOURCE_URL")
                        :detail (org-entry-get nil "DETAIL"))))))))))

(defun phil/incoming-seen-p (id)
  (seq-some
   (lambda (name)
     (with-current-buffer (phil/incoming-file name)
       (org-with-wide-buffer
        (goto-char (point-min))
        (re-search-forward (concat "^[ \t]*:SOURCE_ID:[ \t]+" (regexp-quote id) "[ \t]*$") nil t))))
   '("incoming.org" "plan.org" "done.org")))

(defun phil/incoming-add (id title path priority url detail &optional date state)
  "Queue one proposal identified by a stable, source-specific ID. Caller saves."
  (when (or (and state (not (member state '("TODO" "NEXT" "WAITING" "DONE" "CANCELLED"))))
            (string-match-p "[\n\r]" (concat id title path priority url detail date))
            (not (string-match-p "\\`https://" url))
            (not (member priority '("A" "B" "C")))
            (and date (not (phil/incoming-date-p date))))
    (user-error "Invalid proposal"))
  (unless (phil/incoming-seen-p id)
    (with-current-buffer (phil/incoming-file "incoming.org")
      (org-with-wide-buffer
       (goto-char (point-max))
       (unless (bolp) (insert "\n"))
       (insert "* " title "\n")
       (forward-line -1)
       (org-entry-put nil "SOURCE_ID" id)
       (org-entry-put nil "SOURCE_URL" url)
       (org-entry-put nil "DESTINATION" path)
       (org-entry-put nil "RANK" priority)
       (org-entry-put nil "DETAIL" detail)
       (when state (org-entry-put nil "PROPOSED_STATE" state))
       (when date (org-entry-put nil "TARGET" date))
       t))))

(defun phil/incoming-target (path)
  "Resolve a single active task by its complete outline PATH."
  (let ((targets (seq-filter (lambda (pair) (equal path (car pair)))
                             (phil/incoming-destinations))))
    (unless (= 1 (length targets)) (user-error "Missing or ambiguous task: %s" path))
    (cdar targets)))

(defun phil/incoming-snapshot ()
  (unless (member (org-get-todo-state) org-not-done-keywords)
    (user-error "Expected an open task"))
  (list :title (org-get-heading t t t t) :state (org-get-todo-state)
        :priority (org-entry-get nil "PRIORITY")
        :due (when-let* ((time (org-get-deadline-time (point)))) (format-time-string "%F" time))))

(defun phil/incoming-propose-update (id task-path url detail changes)
  "Queue CHANGES to TASK-PATH without editing the task.
CHANGES is a plist of :state, :priority, :title and :due. Nil :due clears a target."
  (unless (phil/incoming-seen-p id)
    (org-with-point-at (phil/incoming-target task-path)
      (let* ((before (phil/incoming-snapshot))
             (path (string-join (org-get-outline-path) " / "))
             (after (append changes before))
             (state (plist-get after :state)))
        (unless (member state org-todo-keywords-1) (user-error "Invalid task state"))
        (with-current-buffer (phil/incoming-file "incoming.org")
          (atomic-change-group
            (when (phil/incoming-add id (plist-get after :title) path (plist-get after :priority)
                                     url detail (plist-get after :due) state)
              (org-with-wide-buffer
               (goto-char (point-max))
               (org-back-to-heading t)
               (org-entry-put nil "UPDATE_PATH" task-path)
               (org-entry-put nil "BEFORE" (json-serialize before))
               t))))))))

(defun phil/incoming-summary (row)
  (let ((old (plist-get row :before)))
    (if old
        (concat "UPDATE  " (if (equal (plist-get old :title) (plist-get row :title)) (plist-get old :title) "")
                (mapconcat
                 (lambda (key)
                   (let ((a (plist-get old key)) (b (plist-get row key)))
                     (if (equal a b) ""
                       (format "   %s → %s" (or a "no date") (or b "no date")))))
                 '(:title :state :priority :due) ""))
      (format "NEW  %s [#%s] %s%s" (plist-get row :state) (plist-get row :priority)
              (plist-get row :title) (if-let* ((due (plist-get row :due))) (concat "   " due) "")))))

(defun phil/incoming-apply-update (row)
  "Reject stale proposals and use the actual processing time for completion."
  (org-with-point-at (phil/incoming-target (plist-get row :update))
    (let ((before (phil/incoming-snapshot))
          (due (plist-get row :due)))
      (unless (equal before (plist-get row :before))
        (user-error "Task changed since proposal: %s" (plist-get row :update)))
      (unless (equal (plist-get before :title) (plist-get row :title))
        (org-edit-headline (plist-get row :title)))
      (unless (equal (plist-get before :priority) (plist-get row :priority))
        (org-priority (string-to-char (plist-get row :priority))))
      (unless (equal (plist-get before :due) due)
        (if due (org-deadline nil due) (org-deadline '(4))))
      (unless (equal (plist-get before :state) (plist-get row :state))
        (let ((org-log-done 'time) (org-use-effective-time nil))
          (org-todo (plist-get row :state)))))))

(defun phil/incoming-count ()
  (when (or (file-exists-p (expand-file-name "incoming.org" org-directory))
            (find-buffer-visiting (expand-file-name "incoming.org" org-directory)))
    (length (phil/incoming-rows))))

(defun phil/incoming-notice (count)
  "Center the review link below the title, allowing for Org's first heading gap."
  (let* ((text (propertize (format "Incoming (%d)    C-c i" count)
                           'face 'org-level-1 'mouse-face 'highlight
                           'help-echo "Review incoming recommendations"
                           'keymap (define-keymap "<mouse-1>" #'phil/incoming-toggle)))
         (half-width (/ (string-pixel-width text) 2))
         (heading-gap (and (derived-mode-p 'org-mode)
                           (not (and (bound-and-true-p phil/calendar-overlay)
                                     (overlay-buffer phil/calendar-overlay)))
                           (save-excursion (goto-char (point-min)) (looking-at-p "^\\* ")))))
    (concat (propertize " " 'display
                        `(space :align-to (- center (,half-width)) :height 1.5 :ascent 87))
            text (if heading-gap "\n" "\n\n"))))

(defun phil/incoming-display (&optional count)
  (when (overlayp phil/incoming-banner) (delete-overlay phil/incoming-banner))
  (setq phil/incoming-banner nil)
  (let ((n (or count (phil/incoming-count) 0)))
    (when (> n 0)
      (setq phil/incoming-banner (make-overlay (point-min) (point-min)))
      (overlay-put phil/incoming-banner 'priority -10)
      (overlay-put phil/incoming-banner 'before-string (phil/incoming-notice n)))))

(defun phil/incoming-update ()
  (let ((n (or (phil/incoming-count) 0)))
    (dolist (buf (buffer-list))
      (with-current-buffer buf
        (when (local-variable-p 'phil/incoming-banner)
          (phil/incoming-display n))))))

(defun phil/incoming-setup ()
  (when (derived-mode-p 'org-mode)
    (add-hook 'phil/calendar-week-change-hook #'phil/incoming-display nil t))
  (setq-local phil/incoming-banner phil/incoming-banner)
  (keymap-local-set "C-c i" #'phil/incoming-toggle)
  (phil/incoming-display))

(defun phil/incoming-row ()
  (or (get-text-property (line-beginning-position) 'proposal)
      (user-error "Select a recommendation")))

(defun phil/incoming-render (&optional selected)
  (let ((inhibit-read-only t) (rows (phil/incoming-rows)) first focus)
    (setq phil/incoming-marks
          (seq-filter (lambda (mark)
                        (seq-some (lambda (row) (equal (plist-get row :id) (car mark))) rows))
                      phil/incoming-marks))
    (erase-buffer)
    (setq header-line-format " a accept  c complete  d dismiss  r recover  s snooze  p priority  e edit  u unmark  x execute  TAB details  RET source  q close")
    (dolist (group (seq-group-by (lambda (row) (plist-get row :path)) rows))
      (insert (propertize (car group) 'face 'org-level-1) "\n")
      (dolist (row (cdr group))
        (let* ((id (plist-get row :id))
               (mark (cdr (assoc id phil/incoming-marks)))
               (start (point)))
          (unless first (setq first start))
          (when (equal id selected) (setq focus start))
          (insert (format "  [%s] %s%s\n"
                          (cond ((eq mark 'accept) "A") ((eq mark 'complete) "C") ((eq mark 'dismiss) "D") (mark "S") (t " "))
                          (phil/incoming-summary row)
                          (if (stringp mark) (concat "   until " mark) "")))
          (when (member id phil/incoming-expanded)
            (insert (propertize (format "      %s   %s\n" id (plist-get row :detail)) 'face 'shadow)))
          (put-text-property start (point) 'proposal row)))
      (insert "\n"))
    (unless rows (insert "No pending recommendations.\n"))
    (goto-char (or focus first (point-min)))))

(defun phil/incoming-mark (decision)
  (let ((id (plist-get (phil/incoming-row) :id)))
    (setf (alist-get id phil/incoming-marks nil t #'equal) decision)
    (phil/incoming-render id)
    (when decision
      (let ((next (next-single-property-change (point) 'proposal)))
        (when next
          (when-let* ((pos (text-property-not-all next (point-max) 'proposal nil)))
            (goto-char pos)))))))

(defun phil/incoming-details ()
  (interactive)
  (let ((id (plist-get (phil/incoming-row) :id)))
    (if (member id phil/incoming-expanded)
        (setq phil/incoming-expanded (delete id phil/incoming-expanded))
      (push id phil/incoming-expanded))
    (phil/incoming-render id)))

(defun phil/incoming-priority ()
  "Set the current proposal's priority without changing its decision."
  (interactive)
  (let* ((row (phil/incoming-row))
         (key (read-char-choice "Priority: [a] high, [b] normal, [c] low " '(?a ?b ?c ?A ?B ?C))))
    (org-with-point-at (plist-get row :marker)
      (org-entry-put nil "RANK" (char-to-string (upcase key)))
      (save-buffer))
    (phil/incoming-render (plist-get row :id))))

(defun phil/incoming-edit ()
  (interactive)
  (let* ((row (phil/incoming-row))
         (title (read-string "Task: " (plist-get row :title)))
         (path (if (plist-get row :update) (plist-get row :path)
                 (completing-read "Destination: " (phil/incoming-destinations) nil t nil nil (plist-get row :path))))
         (state (completing-read "State: " (if (plist-get row :update)
                                              '("TODO" "NEXT" "WAITING" "DONE" "CANCELLED")
                                            '("TODO" "NEXT" "WAITING"))
                                 nil t nil nil (plist-get row :state)))
         (priority (completing-read "Priority: " '("A" "B" "C") nil t nil nil (plist-get row :priority)))
         (due (read-string "Target YYYY-MM-DD, blank for none: " (plist-get row :due))))
    (when (or (string-blank-p title) (string-match-p "\n" title)) (user-error "Invalid title"))
    (unless (or (string-empty-p due) (phil/incoming-date-p due)) (user-error "Invalid date"))
    (org-with-point-at (plist-get row :marker)
      (atomic-change-group
        (org-edit-headline title)
        (org-entry-put nil "PROPOSED_STATE" state)
        (org-entry-put nil "DESTINATION" path)
        (org-entry-put nil "RANK" priority)
        (if (string-empty-p due) (org-entry-delete nil "TARGET") (org-entry-put nil "TARGET" due))))
    (with-current-buffer (phil/incoming-file "incoming.org") (save-buffer))
    (phil/incoming-render (plist-get row :id))))

(defun phil/incoming-date-p (date)
  (and (string-match-p (rx string-start (= 4 digit) "-" (= 2 digit) "-" (= 2 digit) string-end) date)
       (equal date (format-time-string "%F" (org-time-string-to-time date)))))

(defun phil/incoming-insert (row &optional complete)
  (let* ((path (plist-get row :path))
         (targets (seq-filter (lambda (pair) (equal path (car pair))) (phil/incoming-destinations)))
         (id (plist-get row :id))
         (due (plist-get row :due)))
    (unless (= 1 (length targets)) (user-error "Missing or ambiguous destination: %s" path))
    (with-current-buffer (phil/incoming-file "plan.org")
      (org-with-wide-buffer
       (goto-char (point-min))
       (when (re-search-forward (concat "^[ \t]*:SOURCE_ID:[ \t]+" (regexp-quote id) "[ \t]*$") nil t)
         (user-error "Already accepted: %s" id))
       (goto-char (cdar targets))
       (let ((stars (make-string (1+ (org-current-level)) ?*))
             (rank (plist-get row :priority)))
         (org-end-of-subtree t t)
         (unless (bolp) (insert "\n"))
         (insert stars " " (plist-get row :state) " " (if (equal rank "B") "" (format "[#%s] " rank))
                 (plist-get row :title) "\n")
         (when due
           (unless (phil/incoming-date-p due) (user-error "Invalid target: %s" due))
           (insert (format-time-string "DEADLINE: <%Y-%m-%d %a>\n" (org-time-string-to-time due))))
         (insert ":PROPERTIES:\n:SOURCE_ID: " id "\n:END:\n- "
                 (org-link-make-string (plist-get row :url) id) "\n")
         (when complete
           (org-back-to-heading t)
           (let ((org-log-done 'time) (org-use-effective-time nil))
             (org-todo "DONE"))))))))

(defun phil/incoming-recover (&optional all)
  "Restore a dismissal from the last 30 days. With prefix ALL, include older ones.
Legacy dismissals without a timestamp are always offered."
  (interactive "P")
  (let* ((queue (phil/incoming-file "incoming.org"))
         (cutoff (format-time-string "%F" (time-subtract nil (days-to-time 30))))
         (choices
          (with-current-buffer queue
            (org-with-wide-buffer
             (delq nil
                   (org-map-entries
                    (lambda ()
                      (let ((date (org-entry-get nil "DISMISSED_ON"))
                            (id (org-entry-get nil "SOURCE_ID")))
                        (when (and id (equal (org-entry-get nil "DECISION") "dismiss")
                                   (or all (not date) (not (string< date cutoff))))
                          (cons (format "%s  %s  (%s)" (or date "Undated") (org-get-heading t t t t) id)
                                (point-marker))))))))))
         (choice (if choices (completing-read "Restore to Incoming: " (sort choices :key #'car :reverse t) nil t)
                   (user-error "No matching dismissals")))
         (marker (cdr (assoc choice choices))))
    (unless marker (user-error "Select a dismissed proposal"))
    (let ((id (org-with-point-at marker
                (unless (equal (org-entry-get nil "DECISION") "dismiss")
                  (user-error "Decision changed"))
                (let ((dirty (buffer-modified-p)))
                  (atomic-change-group
                    (dolist (property '("DECISION" "DISMISSED_ON" "SNOOZE"))
                      (org-entry-delete nil property)))
                  (if dirty (message "Restored in memory. Save incoming.org to keep it")
                    (save-buffer)))
                (org-entry-get nil "SOURCE_ID"))))
      (phil/incoming-render id)
      (phil/incoming-update))))

(defun phil/incoming-execute ()
  "Apply all marks together. Never save unrelated changes to the plan."
  (interactive)
  (let* ((rows (phil/incoming-rows))
         (plan (phil/incoming-file "plan.org"))
         (queue (phil/incoming-file "incoming.org"))
         (decisions phil/incoming-marks)
         (writes-plan (seq-some (lambda (mark) (memq (cdr mark) '(accept complete))) decisions))
         (dirty (and writes-plan (buffer-modified-p plan)))
         (changes (nconc (prepare-change-group plan) (prepare-change-group queue)))
         committed)
    (unless (= (length rows) (length (delete-dups (mapcar (lambda (row) (plist-get row :id)) rows))))
      (user-error "Duplicate source IDs in incoming.org"))
    (unless phil/incoming-marks (user-error "No decisions marked"))
    (unwind-protect
        (progn
          (activate-change-group changes)
          (dolist (mark (reverse phil/incoming-marks))
            (let ((row (seq-find (lambda (r) (equal (car mark) (plist-get r :id))) rows)))
              (unless row (user-error "Proposal changed. Refresh with g"))
              (when (memq (cdr mark) '(accept complete))
                (let ((complete (eq (cdr mark) 'complete)))
                  (if (plist-get row :update)
                      (phil/incoming-apply-update (if complete (plist-put (copy-sequence row) :state "DONE") row))
                    (phil/incoming-insert row complete))))
              (org-with-point-at (plist-get row :marker)
                (if (stringp (cdr mark))
                    (org-entry-put nil "SNOOZE" (cdr mark))
                  (when (eq (cdr mark) 'dismiss)
                    (org-entry-put nil "DISMISSED_ON" (format-time-string "%F")))
                  (org-entry-put nil "DECISION" (if (eq (cdr mark) 'complete) "accept" (symbol-name (cdr mark))))))))
          (setq committed t))
      (if committed (accept-change-group changes) (cancel-change-group changes)))
    (setq phil/incoming-marks nil)
    (unless dirty
      (when writes-plan
        (with-current-buffer plan (save-buffer)))
      (with-current-buffer queue (save-buffer)))
    (phil/incoming-render)
    (phil/incoming-update)
    (when writes-plan
      (with-current-buffer plan (run-hooks 'phil/incoming-plan-changed-hook)))
    (when dirty (message "Decisions applied in memory. Save plan.org and incoming.org together."))))

(defun phil/incoming-toggle ()
  (interactive)
  (if-let* ((win (get-buffer-window phil/incoming-buffer)))
      (quit-window nil win)
    (let ((buf (get-buffer-create phil/incoming-buffer)))
      (with-current-buffer buf
        (unless (derived-mode-p 'phil/incoming-mode) (phil/incoming-mode))
        (phil/incoming-render))
      (select-window (display-buffer-in-direction buf '((direction . below) (window-height . 0.35)))))))

(define-derived-mode phil/incoming-mode special-mode "Incoming"
  "Review proposals and execute marked decisions."
  (setq-local truncate-lines nil))

(let ((map phil/incoming-mode-map))
  (keymap-set map "a" (lambda () (interactive) (phil/incoming-mark 'accept)))
  (keymap-set map "c" (lambda () (interactive) (phil/incoming-mark 'complete)))
  (keymap-set map "r" #'phil/incoming-recover)
  (keymap-set map "d" (lambda () (interactive) (phil/incoming-mark 'dismiss)))
  (keymap-set map "u" (lambda () (interactive) (phil/incoming-mark nil)))
  (keymap-set map "s" (lambda () (interactive)
                        (let ((date (org-read-date)))
                          (unless (string> date (format-time-string "%F")) (user-error "Choose a future date"))
                          (phil/incoming-mark date))))
  (keymap-set map "RET" (lambda () (interactive) (browse-url (plist-get (phil/incoming-row) :url))))
  (keymap-set map "TAB" #'phil/incoming-details)
  (keymap-set map "e" #'phil/incoming-edit)
  (keymap-set map "p" #'phil/incoming-priority)
  (keymap-set map "x" #'phil/incoming-execute)
  (keymap-set map "g" (lambda () (interactive) (phil/incoming-render) (phil/incoming-update)))
  (keymap-set map "C-c i" #'phil/incoming-toggle)
  (keymap-set map "q" #'quit-window))

(provide 'init-org-incoming)
;;; init-org-incoming.el ends here
