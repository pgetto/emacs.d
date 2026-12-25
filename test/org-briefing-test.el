;;; org-briefing-test.el --- Test local briefing imports -*- lexical-binding: t -*-

(require 'ert)
(require 'init-org-briefing)

(ert-deftest phil/briefing-import-review-only ()
  (let* ((org-directory (make-temp-file "org-briefing-test-" t))
         (org-todo-keywords '((sequence "TODO" "NEXT" "WAITING" "|" "DONE" "CANCELLED")))
         (files '("incoming.org" "inbox.org" "done.org" "plan.org"))
         (new '(:kind "new" :register "A1" :message "abc" :path "R&D" :detail "Details" :title "Example"))
         (update '(:kind "update" :register "A2" :message "def" :path "HR / Reply" :state "DONE" :detail "Received"))
         (follow '(:kind "follow-on" :register "A2" :message "def" :path "HR" :title "Review" :detail "Received"))
         (data (list :ok t :proposals (list new update follow))))
    (unwind-protect
        (progn
          (dolist (file files)
            (write-region (if (equal file "plan.org") "* HR\n** WAITING Reply\n* R&D\n" "")
                          nil (expand-file-name file org-directory)))
          (should (= 3 (phil/briefing-import data)))
          (should (= 0 (phil/briefing-import data)))
          (should (equal (mapcar (lambda (r) (plist-get r :state)) (phil/incoming-rows))
                         '("TODO" "DONE" "NEXT")))
          (should (equal "B" (plist-get (car (phil/incoming-rows)) :priority)))
          (should-error (phil/briefing-import
                         (list :ok t :trashed_pending '("register:A1")
                               :proposals (list (append '(:register "A3" :path "Missing") new)))))
          (should (= 3 (phil/incoming-count)))
          (phil/briefing-import '(:ok t :trashed_pending ("register:A1")))
          (should (= 2 (phil/incoming-count)))
          (should (= 0 (phil/briefing-import data)))
          (should-not (buffer-modified-p (phil/incoming-file "plan.org"))))
      (dolist (file files)
        (when-let* ((buf (find-buffer-visiting (expand-file-name file org-directory))))
          (kill-buffer buf)))
      (delete-directory org-directory t))))

;;; org-briefing-test.el ends here
