;;; init-cc.el --- Support for C and C++ -*- lexical-binding: t -*-

(with-eval-after-load 'c-ts-mode
  (setopt c-ts-mode-indent-style 'k&r))

(when (executable-find "clangd")
  (add-hook 'c-ts-base-mode-hook #'eglot-ensure))

(provide 'init-cc)
;;; init-cc.el ends here
