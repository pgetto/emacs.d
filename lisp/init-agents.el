;;; init-agents.el --- AI coding assistants -*- lexical-binding: t -*-
;;; Commentary:
;;; Code:

(require-package 'agent-shell)

(with-eval-after-load 'agent-shell
  (setopt agent-shell-display-action
          '((display-buffer-reuse-window
             display-buffer-in-direction)
            (direction . below)
            (window . root)
            (window-height . 0.4))))

(keymap-global-set "C-c j" #'agent-shell)

(provide 'init-agents)
;;; init-agents.el ends here
