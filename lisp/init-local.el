;;; init-local --- local  -*- lexical-binding: t; -*-
;;; Commentary:
;;; Code:
(require 'init-frame-hooks)

(defun phil/set-frame-font ()
  "Set the default font for the selected graphical frame."
  (let ((family "JetBrainsMono Nerd Font")
        (frame (selected-frame)))
    (when (find-font (font-spec :family family))
      (set-face-attribute 'default frame :family family))
    (set-face-attribute 'default frame :height (if *is-a-mac* 160 120))))

(add-hook 'after-make-window-system-frame-hooks #'phil/set-frame-font)

(require-package 'ligature)

(require 'ligature)

;; Enable the www ligature in every possible major mode
(ligature-set-ligatures 't '("www"))

;; Enable ligatures in programming modes
(ligature-set-ligatures 'prog-mode '("www" "**" "***" "**/" "*>" "*/" "\\\\" "\\\\\\" "{-" "::"
                                     ":::" ":=" "!!" "!=" "!==" "-}" "----" "-->" "->" "->>"
                                     "-<" "-<<" "-~" "#{" "#[" "##" "###" "####" "#(" "#?" "#_"
                                     "#_(" ".-" ".=" ".." "..<" "..." "?=" "??" ";;" "/*" "/**"
                                     "/=" "/==" "/>" "//" "///" "&&" "||" "||=" "|=" "|>" "^=" "$>"
                                     "++" "+++" "+>" "=:=" "==" "===" "==>" "=>" "=>>" "<="
                                     "=<<" "=/=" ">-" ">=" ">=>" ">>" ">>-" ">>=" ">>>" "<*"
                                     "<*>" "<|" "<|>" "<$" "<$>" "<!--" "<-" "<--" "<->" "<+"
                                     "<+>" "<=" "<==" "<=>" "<=<" "<>" "<<" "<<-" "<<=" "<<<"
                                     "<~" "<~~" "</" "</>" "~@" "~-" "~>" "~~" "~~>" "%%"))

(global-ligature-mode 't)

(setq-default js-indent-level 2)
(add-to-list 'auto-mode-alist
             '("\\.js\\.erb'" . js-mode))

(provide 'init-local)
;;; init-local.el ends here
