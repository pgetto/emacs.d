;;; init-rust.el --- Support for the Rust language -*- lexical-binding: t -*-
;;; Commentary:
;;; Code:

(when (executable-find "rust-analyzer")
  (add-hook 'rust-ts-mode-hook #'eglot-ensure))

(provide 'init-rust)
;;; init-rust.el ends here
