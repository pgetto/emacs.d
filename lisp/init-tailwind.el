;;; init-tailwind.el --- Tailwind completion through Eglotx -*- lexical-binding: t -*-
;;; Code:

(when (executable-find "tailwindcss-language-server")
  (maybe-require-package 'eglotx))

(defun phil/tailwind-backend (languages class-regexes)
  "Return an optional Eglotx backend for LANGUAGES and CLASS-REGEXES."
  (when (and (executable-find "tailwindcss-language-server")
             (require 'eglotx-eglot nil t))
    ;; Leave navigation and formatting to the primary server.
    `(:name "Tailwind" :command ("tailwindcss-language-server" "--stdio")
      :required nil
      :initialization-options (:userLanguages ,languages)
      :settings (:includeLanguages ,languages
                 :experimental (:classRegex ,class-regexes))
      :only (:textDocument/didOpen :textDocument/didChange
             :textDocument/didClose :textDocument/didSave
             :workspace/didChangeConfiguration :workspace/didChangeWatchedFiles
             :workspace/configuration :textDocument/completion
             :completionItem/resolve :textDocument/publishDiagnostics
             :textDocument/diagnostic))))

(defun phil/tailwind-completion-at-point ()
  "Match the whole utility prefix, leaving variants like hover: intact."
  (let* ((beg (save-excursion (skip-chars-backward "[:alnum:]_./-") (point)))
         (prefix (buffer-substring-no-properties beg (point))))
    (when-let* (((< beg (point)))
                (capf (eglot-completion-at-point)))
      (append (cons beg (cdr capf))
              (list :predicate (lambda (item) (string-prefix-p prefix item)))))))

(provide 'init-tailwind)
;;; init-tailwind.el ends here
