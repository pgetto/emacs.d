;;; init-treesitter.el --- Enable Treesitter-based major modes -*- lexical-binding: t -*-
;;; Commentary:
;;; Code:

(require 'treesit)

(setopt treesit-enabled-modes
        '(c-ts-mode
          c++-ts-mode
          ruby-ts-mode
          rust-ts-mode
          js-ts-mode
          css-ts-mode
          json-ts-mode
          yaml-ts-mode
          bash-ts-mode
          toml-ts-mode))

(setopt treesit-auto-install-grammar 'ask)
(setq treesit-font-lock-level 4)

(provide 'init-treesitter)
;;; init-treesitter.el ends here
