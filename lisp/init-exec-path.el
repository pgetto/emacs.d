;;; init-exec-path.el --- Set up exec-path to help Emacs find programs  -*- lexical-binding: t -*-
;;; Commentary:
;;; Code:

;; Emacs.app already imports the login environment on macOS.
(unless *is-a-mac*
  (require-package 'exec-path-from-shell)

  (with-eval-after-load 'exec-path-from-shell
    (dolist (var '("SSH_AUTH_SOCK" "SSH_AGENT_PID" "GPG_AGENT_INFO" "LANG" "LC_CTYPE" "NIX_SSL_CERT_FILE" "NIX_PATH"))
      (add-to-list 'exec-path-from-shell-variables var)))

  (when (or (memq window-system '(mac ns x pgtk))
            (unless (memq system-type '(ms-dos windows-nt))
              (daemonp)))
    (exec-path-from-shell-initialize)))

;; Desktop sessions can start the daemon without mise's shell activation.
(defun phil/add-mise-shims ()
  "Make mise tools available to Emacs and its subprocesses on Linux."
  (let ((shims (expand-file-name "~/.local/share/mise/shims")))
    (when (and (eq system-type 'gnu/linux) (file-directory-p shims))
      (add-to-list 'exec-path shims t)
      (unless (member shims (split-string (getenv "PATH") path-separator t))
        (setenv "PATH" (concat (getenv "PATH") path-separator shims))))))

(phil/add-mise-shims)

(provide 'init-exec-path)
;;; init-exec-path.el ends here
