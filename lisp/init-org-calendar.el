;;; init-org-calendar.el --- Read-only calendar for Daily -*- lexical-binding: t -*-

(require 'button)
(require 'org)

(defvar-local phil/calendar-end nil)
(defvar-local phil/calendar-process nil)
(defvar-local phil/calendar-header nil)
(defvar phil/calendar-force nil)

(defvar-local phil/calendar-date nil)
(put 'phil/calendar-date 'permanent-local t)
(defvar phil/calendar-week-mode 'upcoming)
(defvar-local phil/calendar-overlay nil)
(defvar-local phil/calendar-week-start nil)

(defun phil/calendar-day ()
  (or phil/calendar-date (org-today)))

(defun phil/calendar-format (format day)
  (format-time-string format (org-time-from-absolute day)))

(defun phil/calendar-redo ()
  ;; The native agenda dispatcher stores its rebuild settings on task rows.
  (when (and phil/calendar-end (marker-position phil/calendar-end))
    (goto-char phil/calendar-end))
  (org-agenda-redo)
  (goto-char (point-min)))

(defun phil/calendar-go (day)
  (setq phil/calendar-date (unless (= day (org-today)) day))
  (phil/calendar-redo))

(defun phil/calendar-keys ()
  (keymap-local-set "M-<left>" (lambda () (interactive) (phil/calendar-go (1- (phil/calendar-day)))))
  (keymap-local-set "M-<right>" (lambda () (interactive) (phil/calendar-go (1+ (phil/calendar-day)))))
  (keymap-local-set "." (lambda () (interactive) (phil/calendar-go (org-today))))
  (keymap-local-set "j" (lambda () (interactive)
                          (phil/calendar-go (time-to-days (org-read-date nil t nil "Agenda date"))))))

(defun phil/calendar-week-render (monday failed)
  "Display a week above the editable outline without adding text to the file."
  (let ((lines nil) (stale nil))
    (dotimes (i 7)
      (let* ((day (+ monday i))
             (data (phil/calendar-cache day))
             (rows nil))
        (when (or (not data) (> (- (float-time) (plist-get data :fetched)) 900))
          (setq stale t))
        (dolist (event (plist-get data :events))
          (let* ((start (plist-get event :start))
                 (past (or (< day (org-today))
                           (and start (<= (plist-get event :end) (float-time))))))
            (unless (and past (eq phil/calendar-week-mode 'upcoming))
              (push (propertize (format "  %-8s %s\n" (if start (format-time-string "%H:%M" start) "All day")
                                        (plist-get event :title))
                                'face (if past 'shadow 'default)) rows))))
        (when rows
          (push (propertize (phil/calendar-format "%A %d-%b\n" day) 'face 'org-level-2) lines)
          (push (apply #'concat (nreverse rows)) lines))))
    (overlay-put phil/calendar-overlay 'before-string
                 (concat (propertize (if (eq phil/calendar-week-mode 'all) "Calendar — All\n" "Calendar — Upcoming\n")
                                     'face 'org-level-1)
                         (apply #'concat (nreverse lines))
                         (cond (failed "Calendar unavailable — showing cached events\n")
                               (stale "Updating calendar…\n")
                               ((not lines) "  No events\n"))
                         "\n"))
    stale))

(defvar phil/calendar-week-change-hook nil)

(defun phil/calendar-week (monday)
  (when phil/calendar-overlay (delete-overlay phil/calendar-overlay))
  (setq phil/calendar-week-start monday)
  (when (and monday (not (eq phil/calendar-week-mode 'off))
             (file-readable-p "~/.config/emacs/calendar/team-id"))
    (setq phil/calendar-overlay (make-overlay (point-min) (point-min)))
    (when (and (phil/calendar-week-render monday nil) (not (process-live-p phil/calendar-process)))
      (let ((buffer (current-buffer)))
        (condition-case nil
            (setq phil/calendar-process
                  (make-process
                   :name "org-calendar-week" :noquery t :connection-type 'pipe
                   :command (list "uv" "run" "--script" (expand-file-name "scripts/org-calendar.py" user-emacs-directory)
                                  "--week" "--date" (phil/calendar-format "%F" monday))
                   :sentinel (lambda (proc _)
                               (when (and (buffer-live-p buffer) (memq (process-status proc) '(exit signal)))
                                 (with-current-buffer buffer
                                   (when (and phil/calendar-week-start (overlay-buffer phil/calendar-overlay))
                                     (if (= monday phil/calendar-week-start)
                                         (phil/calendar-week-render monday (/= 0 (process-exit-status proc)))
                                       (phil/calendar-week phil/calendar-week-start))))))))
          (file-error (phil/calendar-week-render monday t))))))
  (run-hooks 'phil/calendar-week-change-hook))

(defun phil/calendar-toggle-week ()
  (interactive)
  (unless phil/calendar-week-start (user-error "Open Weekly first with C-c a w"))
  (setq phil/calendar-week-mode (pcase phil/calendar-week-mode ('upcoming 'all) ('all 'off) (_ 'upcoming)))
  (phil/calendar-week phil/calendar-week-start))

(defun phil/calendar-cache (day)
  "Read cached events for DAY."
  (ignore-errors
    (with-temp-buffer
      (setq day (phil/calendar-format "%F" day))
      (insert-file-contents (format "~/.config/emacs/calendar/agenda-%s.json" day))
      (let ((data (json-parse-buffer :object-type 'plist :array-type 'list :null-object nil)))
        (when (and (equal (plist-get data :day) day)
                   (numberp (plist-get data :fetched)))
          data)))))

(defun phil/calendar-link (text url face)
  (if (and url (string-prefix-p "https://" url))
      (insert-text-button text 'face face 'help-echo url 'follow-link t
                          'action (lambda (_) (browse-url url)))
    (insert (propertize text 'face face))))

(defvar phil/calendar-topics '(("Perceptive Patent touch base" . "patents"))
  "Calendar titles and their corresponding inherited Org tags.")

(defun phil/calendar-related (tag notes)
  "Collect open tasks or note headings for TAG, including unsaved edits."
  (let ((file (expand-file-name (if notes "notes.org" "plan.org") org-directory))
        rows)
    (when (file-readable-p file)
      (with-current-buffer (find-file-noselect file)
        (org-with-wide-buffer
         (org-map-entries
          (lambda ()
            (let* ((state (org-get-todo-state))
                   (title (org-get-heading t t t t))
                   (marker (point-marker))
                   (body (buffer-substring-no-properties
                          (line-end-position) (save-excursion (outline-next-heading) (point)))))
              (when (if notes
                        (or (not (string-blank-p body))
                            (save-excursion (not (org-goto-first-child))))
                      (member state org-not-done-keywords))
                (when notes (setq org-map-continue-from (save-excursion (org-end-of-subtree t t))))
                (push (list marker (or state "Note") title
                            (if (string-match "[<[]\\([0-9]\\{4\\}-[0-9][0-9]-[0-9][0-9]\\)" (concat title body))
                                (match-string 1 (concat title body)) ""))
                      rows))))
          tag nil))))
    (if notes (seq-sort-by #'cadddr #'string> rows) (nreverse rows))))

(defun phil/calendar-visit (marker)
  (unless (marker-buffer marker) (user-error "Refresh Daily to restore this link"))
  (switch-to-buffer (marker-buffer marker))
  (widen)
  (goto-char marker)
  (org-fold-show-context)
  (org-fold-show-entry))

(defun phil/calendar-context (title)
  "Insert links to matching tasks and up to three recent notes."
  (when-let* ((tag (cdr (assoc-string title phil/calendar-topics t)))
              (notes-file (expand-file-name "notes.org" org-directory)))
    (let ((notes (phil/calendar-related tag t)))
      (dolist (row (append (phil/calendar-related tag nil) (seq-take notes 3)))
        (let ((marker (car row)))
          (insert (format "      %-8s " (cadr row)))
          (insert-text-button (nth 2 row) 'follow-link t
                              'action (lambda (_) (phil/calendar-visit marker)))
          (insert "\n")))
      (when (> (length notes) 3)
        (insert "      ")
        (insert-text-button
         (format "All %d matching notes" (length notes)) 'follow-link t
         'action (lambda (_)
                   (find-file notes-file)
                   (widen)
                   (org-match-sparse-tree nil tag)))
        (insert "\n")))))

(defun phil/calendar-render (data status)
  "Replace just the calendar portion, leaving task rows and markers intact."
  (let ((inhibit-read-only t) (section nil))
    (save-excursion
      (goto-char (point-min))
      (delete-region (point) phil/calendar-end)
      (when status (insert (propertize status 'face 'shadow) "\n\n"))
      (dolist (event (plist-get data :events))
        (let* ((start (plist-get event :start))
               (end (plist-get event :end))
               (past (and end (< end (float-time))))
               (heading (if start "Meetings" "All day")))
          (unless (equal section heading)
            (when section (insert "\n"))
            (setq section heading)
            (insert (apply #'propertize heading phil/calendar-header) "\n"))
          (let ((begin (point)))
            (insert "  ")
            (when start
              (insert (propertize (concat (format-time-string "%H:%M" start) "–"
                                          (format-time-string "%H:%M" end) "  ")
                                  'face (if past 'shadow 'default))))
            (phil/calendar-link (plist-get event :title) (plist-get event :url) (if past 'shadow 'link))
            (when-let* ((url (plist-get event :join)))
              (insert "  ")
              (phil/calendar-link "[Join]" url (if past 'shadow 'link)))
            (insert "\n")
            (let ((end (point)))
              (phil/calendar-context (plist-get event :title))
              (when (> (point) end)
                (put-text-property begin (1- end) 'keymap
                                   (define-keymap :parent button-map "TAB" #'outline-toggle-children)))))))
      (when section (insert "\n"))
      (set-marker phil/calendar-end (point)))))

(defun phil/calendar-update (&optional force)
  "Refresh stale calendar data without blocking the agenda."
  (when (and phil/calendar-end (marker-position phil/calendar-end))
    (let* ((day (phil/calendar-day))
           (data (phil/calendar-cache day))
           (refresh (or force (not data) (> (- (float-time) (plist-get data :fetched)) 900)))
           (buffer (current-buffer)))
      (when (and (process-live-p phil/calendar-process) (not (equal day (process-get phil/calendar-process :day))))
        (let ((old phil/calendar-process)) (setq phil/calendar-process nil) (delete-process old)))
      (phil/calendar-render data (when (and refresh (not data)) "Loading calendar…"))
      (when (and refresh (not (process-live-p phil/calendar-process)))
        (condition-case nil
            (progn
              (setq phil/calendar-process
                    (make-process
                     :name "org-calendar" :noquery t :connection-type 'pipe
                     :command (list "uv" "run" "--script"
                                    (expand-file-name "scripts/org-calendar.py" user-emacs-directory) "--agenda"
                                    "--date" (phil/calendar-format "%F" day))
                     :sentinel
                     (lambda (process _)
                       (when (and (buffer-live-p buffer) (memq (process-status process) '(exit signal)))
                         (with-current-buffer buffer
                           (when (and (eq process phil/calendar-process)
                                      (= day (phil/calendar-day))
                                      phil/calendar-end (marker-position phil/calendar-end))
                             (let ((cache (phil/calendar-cache day)))
                               (phil/calendar-render
                                cache (unless (and cache (zerop (process-exit-status process)))
                                        (if cache "Calendar offline — cached events" "Calendar unavailable — g to retry"))))))))))
              (process-put phil/calendar-process :day day))
          (file-error (phil/calendar-render data "Calendar unavailable — check uv")))))))

(defun phil/calendar-refresh ()
  (interactive)
  (let ((phil/calendar-force t))
    (phil/calendar-redo)))

(defun phil/calendar-on-display (window)
  "Recheck the cache when an existing sticky agenda is displayed."
  (with-current-buffer (window-buffer window)
    (when (and phil/calendar-end (not (process-live-p phil/calendar-process)))
      (phil/calendar-update))))

(defun phil/calendar-setup (header)
  (when (file-readable-p "~/.config/emacs/calendar/team-id")
    (setq-local outline-regexp "^[^ \t\n]\\|^  [0-9][0-9]:"
                outline-level (lambda () (if (looking-at "  ") 2 1)))
    (setq phil/calendar-end (copy-marker (point-min))
          phil/calendar-header (append (list 'face 'org-agenda-structure
                                             'keymap (define-keymap "TAB" #'outline-toggle-children))
                                       header))
    (add-hook 'window-buffer-change-functions #'phil/calendar-on-display nil t)
    (keymap-local-set "g" #'phil/calendar-refresh)
    (phil/calendar-update phil/calendar-force)
    (goto-char (point-min))))

(provide 'init-org-calendar)
;;; init-org-calendar.el ends here
