;;; init-themes.el --- Defaults for themes -*- lexical-binding: t -*-
;;; Commentary:
;;; Code:

(require-package 'color-theme-sanityinc-solarized)
(require-package 'color-theme-sanityinc-tomorrow)

(use-package doom-modeline
  :init (doom-modeline-mode 1)
  :custom (doom-modeline-height 15) :ensure t)

;; Don't prompt to confirm theme safety. This avoids problems with
;; first-time startup on Emacs > 26.3.
(setq custom-safe-themes t)

;; If you don't customize it, this is the theme you get.
(setq-default custom-enabled-themes '(sanityinc-tomorrow-bright))

;; Keep Tomorrow's face assignments. Embed the Jade Crane palettes for macOS too.
(with-eval-after-load 'color-theme-sanityinc-tomorrow
  (setq color-theme-sanityinc-tomorrow-colors
        (append
         '((bright (background . "#0b1d17") (alt-background . "#07150f")
                   (current-line . "#13291f") (selection . "#1f3d31")
                   (foreground . "#e4dcc4") (comment . "#8c9c8f")
                   (red . "#e5675f") (orange . "#e08d4e") (yellow . "#d4b26a")
                   (green . "#86c27a") (aqua . "#5fc2b4") (blue . "#7aa6d4") (purple . "#c792b8"))
           (day (background . "#f0efe6") (alt-background . "#e8ebe3")
                (current-line . "#e3e2d6") (selection . "#c5d6c9")
                (foreground . "#1e3a2f") (comment . "#556b60")
                (red . "#b8372d") (orange . "#944a12") (yellow . "#765a00")
                (green . "#2d6941") (aqua . "#216863") (blue . "#39627e") (purple . "#844c6d")))
         (seq-remove (lambda (entry) (memq (car entry) '(bright day))) color-theme-sanityinc-tomorrow-colors))))

(require 'face-remap)

(defconst phil/ruby-light-colors
  '((default . "#1f2328")
    (font-lock-keyword-face . "#cf222e")
    (font-lock-operator-face . "#cf222e")
    (font-lock-negation-char-face . "#cf222e")
    (font-lock-type-face . "#953800")
    (font-lock-function-name-face . "#6639ba")
    (font-lock-function-call-face . "#6639ba")
    (font-lock-variable-name-face . "#11665f")
    (font-lock-variable-use-face . "#11665f")
    (font-lock-constant-face . "#0550ae")
    (font-lock-number-face . "#0550ae")
    (font-lock-builtin-face . "#0550ae")
    (font-lock-string-face . "#0a3069")
    (font-lock-comment-face . "#59636e")
    (font-lock-comment-delimiter-face . "#59636e")
    (font-lock-delimiter-face . "#1f2328"))
  "GitHub-inspired foreground colors for Ruby in Tomorrow Day.")

(defvar-local phil/ruby-face-remaps nil)

(defun phil/ruby-apply-colors ()
  "Update Ruby colors without disturbing other buffer-local face changes."
  (mapc #'face-remap-remove-relative phil/ruby-face-remaps)
  (setq phil/ruby-face-remaps nil)
  (when (eq (car custom-enabled-themes) 'sanityinc-tomorrow-day)
    (dolist (entry phil/ruby-light-colors)
      (push (face-remap-add-relative (car entry) :foreground (cdr entry)) phil/ruby-face-remaps))))

(add-hook 'ruby-mode-hook #'phil/ruby-apply-colors)
(add-hook 'ruby-ts-mode-hook #'phil/ruby-apply-colors)

(defun phil/refresh-ruby-colors (_theme)
  "Refresh existing Ruby buffers after a theme change."
  (dolist (buffer (buffer-list))
    (with-current-buffer buffer
      (when (derived-mode-p 'ruby-mode 'ruby-ts-mode)
        (phil/ruby-apply-colors)))))

(add-hook 'enable-theme-functions #'phil/refresh-ruby-colors)
(add-hook 'disable-theme-functions #'phil/refresh-ruby-colors)

;; Ensure that themes will be applied even if they have not been customized
(defun reapply-themes ()
  "Forcibly load the themes listed in `custom-enabled-themes'."
  (dolist (theme custom-enabled-themes)
    (unless (custom-theme-p theme)
      (load-theme theme)))
  (custom-set-variables `(custom-enabled-themes (quote ,custom-enabled-themes))))

(add-hook 'after-init-hook 'reapply-themes)



;; Toggle between light and dark

(defun light ()
  "Activate the Jade Crane light palette."
  (interactive)
  (setopt custom-enabled-themes '(sanityinc-tomorrow-day)))

(defun dark ()
  "Activate the Jade Crane dark palette."
  (interactive)
  (setopt custom-enabled-themes '(sanityinc-tomorrow-bright)))


(defvar phil/mac-appearance nil)
(defvar phil/mac-appearance-timer nil)

(defun phil/sync-mac-appearance ()
  "Follow macOS changes while respecting manual theme choices between changes."
  (when (eq window-system 'ns)
    (let ((appearance (if (equal (ns-get-resource nil "AppleInterfaceStyle") "Dark")
                          'dark
                        'light)))
      (unless (eq appearance phil/mac-appearance)
        (funcall appearance)
        (setq phil/mac-appearance appearance)))))

(defun phil/watch-mac-appearance ()
  "Sync the first graphical frame and share one timer across frames."
  (when (and (eq window-system 'ns) (not phil/mac-appearance-timer))
    (phil/sync-mac-appearance)
    (setq phil/mac-appearance-timer
          (run-at-time 5 5 #'phil/sync-mac-appearance))))

(when *is-a-mac*
  (add-hook 'after-make-window-system-frame-hooks #'phil/watch-mac-appearance))

(defvar phil/gnome-appearance-watch nil)

(defun phil/gnome-setting-changed (namespace key value)
  "Apply the desktop portal's color scheme to all frames."
  (when (and (equal namespace "org.freedesktop.appearance")
             (equal key "color-scheme"))
    ;; GNOME's default (0) uses light application colors.
    (pcase (car-safe value)
      (1 (dark))
      ((or 0 2) (light)))))

(defun phil/watch-gnome-appearance ()
  "Sync on startup and share one portal subscription across frames."
  (when (and (not phil/gnome-appearance-watch)
             (featurep 'dbusbind) (require 'dbus nil t))
    (let ((service "org.freedesktop.portal.Desktop")
          (path "/org/freedesktop/portal/desktop")
          (interface "org.freedesktop.portal.Settings")
          (namespace "org.freedesktop.appearance")
          (key "color-scheme"))
      ;; A daemon may start before the desktop. Retry on the next GUI frame.
      (condition-case nil
          (let ((value (dbus-call-method :session service path interface
                                         "ReadOne" :timeout 1500 namespace key)))
            (setq phil/gnome-appearance-watch
                  (dbus-register-signal :session service path interface
                                        "SettingChanged" #'phil/gnome-setting-changed
                                        :arg0 namespace :arg1 key))
            (phil/gnome-setting-changed namespace key value))
        (dbus-error nil)))))

(when (eq system-type 'gnu/linux)
  (add-hook 'after-make-window-system-frame-hooks #'phil/watch-gnome-appearance)
  (when (daemonp)
    (add-hook 'after-init-hook #'phil/watch-gnome-appearance 90)))

(when (maybe-require-package 'dimmer)
  (setq-default dimmer-fraction 0.15)
  (add-hook 'after-init-hook 'dimmer-mode)
  (with-eval-after-load 'dimmer
    ;; TODO: file upstream as a PR
    (advice-add 'frame-set-background-mode :after (lambda (&rest args) (dimmer-process-all))))
  (with-eval-after-load 'dimmer
    ;; Don't dim in terminal windows. Even with 256 colours it can
    ;; lead to poor contrast.  Better would be to vary dimmer-fraction
    ;; according to frame type.
    (defun sanityinc/display-non-graphic-p ()
      (not (display-graphic-p)))
    (add-to-list 'dimmer-exclusion-predicates 'sanityinc/display-non-graphic-p)))


(provide 'init-themes)
;;; init-themes.el ends here
