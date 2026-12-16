;;; bagatelle-notmuch.el --- Gmail in notmuch: HTML as Markdown, send and archive, threads by sender  -*- lexical-binding: t -*-

;; Copyright (C) 2026 Guillaume Marceau

;; Author: Guillaume Marceau
;; URL: https://github.com/gmarceau/emacs-bagatelle--notmuch-lieer-pandoc-openrouter
;; Version: 0.1.0
;; Package-Requires: ((emacs "30.1") (markdown-mode "2.6"))
;; Keywords: mail

;; This program is free software; you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <https://www.gnu.org/licenses/>.

;;; Commentary:

;; A tuning of notmuch.el for a Gmail account synced by lieer:
;;
;; - HTML mail shows as Markdown, converted by pandoc and styled as in
;;   `markdown-view-mode'.  Images are never fetched; only http, https
;;   and mailto links open.
;; - A saved search whose name ends in " (by sender)" groups its threads
;;   by sender; S in any search buffer turns that on or off.
;; - C-c C-c sends and archives the thread you reply to, as Gmail's
;;   "Send & archive"; C-c C-S-c only sends.
;; - SPC in a thread never archives.
;;
;; The first two are in their own files, which also work alone:
;; bagatelle-notmuch-pandoc.el and bagatelle-notmuch-by-sender.el.  This
;; file loads both, finds notmuch.el and checks its version, and does
;; the rest.
;;
;; Loading this file sets all of this up (hooks, advice, keys).  It only
;; puts the notmuch autoloads in place: notmuch itself loads the first
;; time a notmuch command runs.  See README.md.

;;; Code:

(defgroup gm/bagatelle-notmuch nil
  "Gmail in notmuch: HTML mail as Markdown, send and archive, threads by sender."
  :group 'mail)

;; The two parts that also work alone.  Their options show in this group
;; too.
(require 'bagatelle-notmuch-pandoc)
(require 'bagatelle-notmuch-by-sender)
(custom-add-to-group 'gm/bagatelle-notmuch 'gm/bagatelle-notmuch-pandoc
                     'custom-group)
(custom-add-to-group 'gm/bagatelle-notmuch 'gm/bagatelle-notmuch-by-sender
                     'custom-group)

(defcustom gm/bagatelle-notmuch-notmuch-lisp-directory
  "/opt/homebrew/share/emacs/site-lisp/notmuch"
  "Directory with the notmuch.el that comes with the notmuch command.
The default is where Homebrew puts it.  If notmuch.el is already on
`load-path' (a Linux package, for example), this directory is not used.
If neither finds notmuch.el, loading this package shows a warning and
does not set up notmuch.  Set it before the package loads."
  :type 'directory)

(defcustom gm/bagatelle-notmuch-use-olivetti t
  "Non-nil: center messages and the composer with `olivetti-mode'.
Only when olivetti is installed."
  :type 'boolean)

(declare-function notmuch-cli-version "notmuch-lib")
(defvar notmuch-emacs-version)

(defun gm/bagatelle-notmuch--check-notmuch-version ()
  "Warn if the versions of notmuch.el and the notmuch command differ.
Runs once, when notmuch first loads.  It starts one `notmuch --version'
process."
  (let ((cli (notmuch-cli-version)))
    (unless (equal cli notmuch-emacs-version)
      (display-warning
       'gm/bagatelle-notmuch
       (format "notmuch.el is %s but the notmuch command is %s; \
check `gm/bagatelle-notmuch-notmuch-lisp-directory' and `notmuch-command'"
               notmuch-emacs-version cli)))))

(cond
 ((file-directory-p gm/bagatelle-notmuch-notmuch-lisp-directory)
  (add-to-list 'load-path gm/bagatelle-notmuch-notmuch-lisp-directory)
  (load "notmuch-autoloads" nil t)
  (with-eval-after-load 'notmuch
    (gm/bagatelle-notmuch--check-notmuch-version)))
 ((locate-library "notmuch")
  (with-eval-after-load 'notmuch
    (gm/bagatelle-notmuch--check-notmuch-version)))
 (t
  (display-warning
   'gm/bagatelle-notmuch
   (format "No notmuch.el in %s; install notmuch (brew install notmuch) \
or set `gm/bagatelle-notmuch-notmuch-lisp-directory'"
           gm/bagatelle-notmuch-notmuch-lisp-directory))))

(declare-function olivetti-mode "olivetti")

(defun gm/bagatelle-notmuch--olivetti ()
  "Turn on `olivetti-mode' if `gm/bagatelle-notmuch-use-olivetti' says so."
  (when (and gm/bagatelle-notmuch-use-olivetti
             (require 'olivetti nil t))
    (olivetti-mode 1)))

;;; Keys

;; Threads use the keys and options of notmuch.el, unchanged, except SPC
;; (below).  This file binds no global key: bind `notmuch' yourself (see
;; README.md).

;; SPC in a thread scrolls and moves to the next message.  It never
;; archives.  The notmuch default, `notmuch-show-advance-and-archive',
;; removes the inbox tag at the end of the thread, and lieer pushes that
;; change to Gmail.  To archive, use a, A, x or X.
(defvar notmuch-show-mode-map)
(declare-function notmuch-show-advance "notmuch-show")
(with-eval-after-load 'notmuch-show
  (keymap-set notmuch-show-mode-map "SPC" #'notmuch-show-advance))

;;; Thread buffers

;; HTML mail as Markdown is in bagatelle-notmuch-pandoc.el; this adds
;; only the centering.

(defun gm/bagatelle-notmuch--show-setup ()
  "Center the text of this notmuch-show buffer with `olivetti-mode'.
See `gm/bagatelle-notmuch-use-olivetti'."
  (gm/bagatelle-notmuch--olivetti))

(add-hook 'notmuch-show-mode-hook #'gm/bagatelle-notmuch--show-setup)

;;; Sending mail

;; Mail goes out through lieer (`gmi send'), set up by Customize options
;; in your own config (see README.md, "Sending mail").  The composer
;; does not wrap lines: each paragraph goes out as one line, and Gmail
;; wraps it when it shows it.

(defun gm/bagatelle-notmuch--compose-setup ()
  "Turn off hard wrapping in this message buffer; wrap on screen instead.
Also center the text with `olivetti-mode' (see
`gm/bagatelle-notmuch-use-olivetti')."
  (auto-fill-mode -1)
  (visual-line-mode 1)
  (gm/bagatelle-notmuch--olivetti))

(add-hook 'message-mode-hook #'gm/bagatelle-notmuch--compose-setup)

;; Two send keys, as Gmail has two send buttons.  C-c C-c sends and
;; archives the thread you reply to (the whole thread leaves the inbox);
;; C-c C-S-c only sends.  Both close the buffer.

(defvar gm/bagatelle-notmuch--archive-on-send nil
  "Non-nil while `gm/bagatelle-notmuch-send-and-archive' sends a message.")

(declare-function notmuch-mua-send-and-exit "notmuch-mua")
(declare-function notmuch-tag "notmuch-tag")
(declare-function notmuch-id-to-query "notmuch-lib")
(declare-function message-narrow-to-headers-or-head "message")
(declare-function message-fetch-field "message")

(defun gm/bagatelle-notmuch-send-and-archive (&optional arg)
  "Send this message, close it, and archive the thread it replies to.
Archive means remove the inbox tag from every message of that thread,
as Gmail's \"Send & archive\" does.  It happens only if the send
worked.  A new message (no In-Reply-To) is only sent.  ARG goes to
`notmuch-mua-send-and-exit'."
  (interactive "P")
  (let ((gm/bagatelle-notmuch--archive-on-send t))
    (notmuch-mua-send-and-exit arg)))

(defun gm/bagatelle-notmuch--archive-replied-thread ()
  "Remove inbox from the thread this message replies to.
Do nothing unless `gm/bagatelle-notmuch-send-and-archive' is sending.
This is on
`message-sent-hook', which runs only after a successful send."
  (when gm/bagatelle-notmuch--archive-on-send
    (let ((id (save-restriction
                (message-narrow-to-headers-or-head)
                (message-fetch-field "In-Reply-To"))))
      (when (and id (string-match "<\\([^>]+\\)>" id))
        (notmuch-tag (concat "thread:{" (notmuch-id-to-query
                                         (match-string 1 id))
                             "}")
                     '("-inbox"))))))

(add-hook 'message-sent-hook #'gm/bagatelle-notmuch--archive-replied-thread)

(defvar notmuch-message-mode-map)
(with-eval-after-load 'notmuch-mua
  (keymap-set notmuch-message-mode-map "<remap> <message-send-and-exit>"
              #'gm/bagatelle-notmuch-send-and-archive)
  (keymap-set notmuch-message-mode-map "C-c C-S-c"
              #'notmuch-mua-send-and-exit))

;; The fixture extractor (bagatelle-notmuch-scrub.el) loads the first
;; time you run one of its commands.
(let ((scrub (expand-file-name "bagatelle-notmuch-scrub"
                               (file-name-directory
                                (or load-file-name byte-compile-current-file
                                    buffer-file-name)))))
  (dolist (command '(gm/bagatelle-notmuch-scrub-message
                     gm/bagatelle-notmuch-scrub-file
                     gm/bagatelle-notmuch-scrub-render-file))
    (autoload command scrub nil t)))

(provide 'bagatelle-notmuch)

;;; bagatelle-notmuch.el ends here
