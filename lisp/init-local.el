;;; init-local --- local  -*- lexical-binding: t; -*-
;;; Commentary:
;;; Code:
(when (display-graphic-p)
  (let ((family "JetBrainsMono Nerd Font"))
    (when (find-font (font-spec :family family))
      (set-face-attribute 'default nil :family family))
    (set-face-attribute 'default nil :height (if *is-a-mac* 160 120))))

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
