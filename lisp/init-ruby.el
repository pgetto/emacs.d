;;; init-ruby.el --- Support for the Ruby language -*- lexical-binding: t -*-
;;; Commentary:
;;; Code:

;;; Basic ruby setup
;; (require-package 'ruby-hash-syntax)

(add-auto-mode 'ruby-mode
               "\\.rxml\\'"
               "\\.rjs\\'" "\\.irbrc\\'" "\\.pryrc\\'" "\\.builder\\'"
               "\\.gemspec\\'" "Kirkfile\\'")
(add-auto-mode 'conf-mode "Gemfile\\.lock\\'")

(setq-default
 ruby-use-encoding-map nil
 ruby-insert-encoding-magic-comment nil)

(add-hook 'ruby-mode-hook 'subword-mode)

(with-eval-after-load 'page-break-lines
  (add-to-list 'page-break-lines-modes 'ruby-mode))

;; Use the checkout until rspec-mode PR #221 reaches MELPA.
(let ((source (expand-file-name "~/projects/oss/rspec-mode/rspec-mode.el")))
  (if (file-readable-p source)
      (load source nil nil t)
    (require-package 'rspec-mode)))
(setq rspec-prefer-request-specs t)


(define-derived-mode brewfile-mode ruby-mode "Brewfile"
  "A major mode for Brewfiles, used by homebrew-bundle on MacOS.")

(add-auto-mode 'brewfile-mode "Brewfile\\'")


;;; Inferior ruby
(require-package 'inf-ruby)
(with-eval-after-load 'inf-ruby
  (defun sanityinc/ruby-load-file (&optional choose-file)
    (interactive "P")
    (if (or choose-file (not buffer-file-name))
        (call-interactively 'ruby-load-file)
      (save-some-buffers)
      (ruby-load-file buffer-file-name)))
  (define-key inf-ruby-minor-mode-map [remap ruby-load-file] 'sanityinc/ruby-load-file))



;;; Ruby compilation
;; (require-package 'ruby-compilation)

;; (with-eval-after-load 'ruby-mode
;;   (define-key ruby-mode-map [S-f7] 'ruby-compilation-this-buffer)
;;   (define-key ruby-mode-map [f7] 'ruby-compilation-this-test))

;; (with-eval-after-load 'ruby-compilation
;;   (defalias 'rake 'ruby-compilation-rake))



;;; Ruby LSP
(require 'init-tailwind)

(defconst phil/ruby-word-delimiters '("[]" "()" "{}" "<>" "||")
  "Opening and closing delimiters supported for Ruby %w and %W word arrays.")

(defun phil/phlex-class-regexes ()
  "Return JavaScript regexes for the Tailwind server."
  (vconcat
   ["\\bclass:\\s*\"([^\"]*)\"" "\\bclass:\\s*'([^']*)'"]
   (mapcar (lambda (pair)
             ;; Hex escapes match literal delimiters both inside and outside [].
             (format "\\bclass:\\s*%%[wW]\\x%02x([^\\x%02x]*)\\x%02x"
                     (aref pair 0) (aref pair 1) (aref pair 1)))
           phil/ruby-word-delimiters)))

(defun phil/ruby-string-start ()
  "Find the enclosing Ruby string or word array for completion."
  (if (derived-mode-p 'ruby-ts-mode)
      (when-let* (((> (point) (point-min)))
                  (node (treesit-node-at (1- (point)) 'ruby))
                  ((equal (treesit-node-type node) "string_content"))
                  (literal (treesit-parent-until node "\\`string\\(?:_array\\)?\\'")))
        (treesit-node-start literal))
    (nth 8 (syntax-ppss))))

(defun phil/phlex-class-string-p ()
  "Return non-nil inside a quoted or percent-word class: argument."
  (when-let* ((start (phil/ruby-string-start)))
    (save-excursion
      (goto-char start)
      (when (or (looking-at-p "['\"]")
                (and (looking-at-p "%[wW]")
                     (seq-some (lambda (pair) (eq (aref pair 0) (char-after (+ start 2))))
                               phil/ruby-word-delimiters)))
        (skip-chars-backward " \t\n")
        (looking-back "\\_<class:" (max (point-min) (- (point) 6)))))))

(defun phil/phlex-completion-at-point ()
  "Complete Tailwind utilities in Phlex class arguments."
  (when (phil/phlex-class-string-p)
    (phil/tailwind-completion-at-point)))

(defun phil/ruby-setup-completion ()
  "Offer Phlex class completion before ordinary Ruby completion."
  (when (derived-mode-p 'ruby-mode 'ruby-ts-mode)
    (if (and (eglot-managed-p)
             (eq (type-of (eglot-current-server)) 'eglotx-server))
        (add-hook 'completion-at-point-functions #'phil/phlex-completion-at-point -10 t)
      (remove-hook 'completion-at-point-functions #'phil/phlex-completion-at-point t))))

(add-hook 'eglot-managed-mode-hook #'phil/ruby-setup-completion)

(defun phil/ruby-contact (_interactive project)
  "Use Ruby LSP with Standard and RuboCop, adding Tailwind for Rails projects."
  (let ((options '(:formatter "standard" :linters ["standard" "rubocop_internal"])))
    (if-let* ((css (expand-file-name "app/assets/tailwind/application.css" (project-root project)))
              ((file-readable-p css))
              (tailwind (phil/tailwind-backend '(:ruby "html") (phil/phlex-class-regexes))))
        (eglotx-contact
         `(:name "Ruby" :command ("ruby-lsp") :priority 100 :required t
           :initialization-options ,options)
         tailwind)
      (list "ruby-lsp" :initializationOptions options))))

(with-eval-after-load 'eglot
  (add-to-list 'eglot-server-programs
               '((ruby-mode ruby-ts-mode) . phil/ruby-contact)))

(add-hook 'ruby-mode-hook #'eglot-ensure)
(add-hook 'ruby-ts-mode-hook #'eglot-ensure)

(defun phil/ruby-format-on-save ()
  (when (eglot-managed-p)
    (eglot-format-buffer)))

(defun phil/ruby-setup-formatting ()
  (add-hook 'before-save-hook #'phil/ruby-format-on-save nil t))

(add-hook 'ruby-mode-hook #'phil/ruby-setup-formatting)
(add-hook 'ruby-ts-mode-hook #'phil/ruby-setup-formatting)

(defun phil/ruby-setup-eglot ()
  (setq-local eglot-send-changes-idle-time 0.05)
  (eglot-ensure))

(add-hook 'ruby-mode-hook #'phil/ruby-setup-eglot)
(add-hook 'ruby-ts-mode-hook #'phil/ruby-setup-eglot)

;;; Robe
;; (when (maybe-require-package 'robe)
;;   (with-eval-after-load 'ruby-mode
;;     (add-hook 'ruby-mode-hook 'robe-mode)))



;;; ri support
;; (require-package 'yari)
;; (defalias 'ri 'yari)



;; (when (maybe-require-package 'yard-mode)
;;   (add-hook 'ruby-mode-hook 'yard-mode)
;;   (with-eval-after-load 'yard-mode
;;     (diminish 'yard-mode)))


;;; ERB
;; (require-package 'mmm-mode)

;; (require 'derived)

;; (defun sanityinc/set-up-mode-for-erb (mode)
;;   (add-hook (derived-mode-hook-name mode) (lambda () (require 'mmm-erb)))
;;   (mmm-add-mode-ext-class mode "\\.erb\\'" 'erb))

;; (dolist (mode '(html-mode html-erb-mode nxml-mode))
;;   (sanityinc/set-up-mode-for-erb mode)
;;   (mmm-add-mode-ext-class mode "\\.r?html\\(\\.erb\\)?\\'" 'html-js)
;;   (mmm-add-mode-ext-class mode "\\.r?html\\(\\.erb\\)?\\'" 'html-css))

;; (mapc 'sanityinc/set-up-mode-for-erb
;;       '(coffee-mode js-mode js2-mode js3-mode markdown-mode textile-mode))

;; (mmm-add-mode-ext-class 'html-erb-mode "\\.jst\\.ejs\\'" 'ejs)

;; (add-auto-mode 'html-erb-mode "\\.rhtml\\'" "\\.html\\.erb\\'")
;; (add-to-list 'auto-mode-alist '("\\.jst\\.ejs\\'"  . html-erb-mode))

;; (mmm-add-mode-ext-class 'yaml-mode "\\.yaml\\(\\.erb\\)?\\'" 'erb)
;; (sanityinc/set-up-mode-for-erb 'yaml-mode)

;; (dolist (mode (list 'js-mode 'js2-mode 'js3-mode))
;;   (mmm-add-mode-ext-class mode "\\.js\\.erb\\'" 'erb))

(add-auto-mode 'html-mode "\\.html\\.erb\\'")
(add-auto-mode 'text-mode "\\.text\\.erb\\'")
(add-auto-mode 'js-json-mode "\\.json\\.erb\\'")


;; Flycheck - use standard

;; (add-hook 'ruby-mode-hook
;;           (lambda () (flycheck-select-checker 'ruby-standard)))


;; Ruby - my convention for heredocs containing SQL

;; (require-package 'mmm-mode)
;; (eval-after-load 'mmm-mode
;;   '(progn
;;      (mmm-add-classes
;;       '((ruby-heredoc-sql
;;          :submode sql-mode
;;          :front "<<-?[\'\"]?\\(end_sql\\)[\'\"]?"
;;          :save-matches 1
;;          :front-offset (end-of-line 1)
;;          :back "^[ \t]*~1$"
;;          :delimiter-mode nil)))
;;      (mmm-add-mode-ext-class 'ruby-mode "\\.rb\\'" 'ruby-heredoc-sql)))

;; (add-to-list 'mmm-set-file-name-for-modes 'ruby-mode)



(provide 'init-ruby)
;;; init-ruby.el ends here
