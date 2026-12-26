;;; org-calendar-test.el --- Daily agenda refresh tests -*- lexical-binding: t -*-

(require 'ert)
(require 'init-org-calendar)

(ert-deftest phil/calendar-refresh-keeps-selected-day ()
  "Finishing a refresh should keep the selected day's meetings and tasks."
  (let* ((home (make-temp-file "org-calendar-" t))
         (default-directory (file-name-as-directory home))
         (process-environment (copy-sequence process-environment))
         (exec-path (list home)))
    (unwind-protect
        (progn
          (setenv "HOME" home)
          (make-directory ".config/emacs/calendar" t)
          ;; Stand in for uv and update the requested date without contacting Google.
          (with-temp-file "uv"
            (insert "#!/bin/sh\n"
                    "while [ \"$1\" != --date ]; do shift || exit 1; done\n"
                    "printf '{\"day\":\"%s\",\"fetched\":1,\"events\":[{\"title\":\"Updated\"}]}' \"$2\""
                    " > \".config/emacs/calendar/agenda-$2.json\"\n"))
          (set-file-modes "uv" #o700)
          (dolist (offset '(-1 1))
            (with-temp-buffer
              (setq phil/calendar-date (+ (org-today) offset)
                    phil/calendar-end (point-marker))
              (insert "Tasks\n")
              (let ((date (phil/calendar-format "%F" phil/calendar-date)))
                (with-temp-file (format ".config/emacs/calendar/agenda-%s.json" date)
                  (insert (json-serialize (list :day date :fetched 0 :events [(:title "Cached")])))))
              (phil/calendar-update)
              (should (string-match-p "Cached" (buffer-string)))
              (while (process-live-p phil/calendar-process)
                (accept-process-output phil/calendar-process 1))
              (should (equal (buffer-string) "All day\n  Updated\n\nTasks\n")))))
      (delete-directory home t))))
