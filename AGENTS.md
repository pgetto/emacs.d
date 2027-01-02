# Emacs Lisp headers

When creating or editing a header in `lisp/init-*.el`, keep the title,
`;;; Commentary:` and `;;; Code:` on consecutive lines. Leave one blank
line after `;;; Code:` before the first form.

```elisp
;;; init-example.el --- Example settings -*- lexical-binding: t -*-
;;; Commentary:
;;; Code:

(require 'example)
```
