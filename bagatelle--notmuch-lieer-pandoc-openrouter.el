;;; bagatelle--notmuch-lieer-pandoc-openrouter.el --- Gmail in notmuch, tuned  -*- lexical-binding: t -*-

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
;; - Threads act like Gmail conversations: d trashes, opening a thread
;;   marks it read and expands its unread and newest messages, tags in
;;   a thread apply to the whole thread, and a list drops the threads
;;   that archive, trash or spam take out of it.
;; - The hello screen, the tags and the colors look like Gmail's, and
;;   C-c m m opens notmuch.
;; - Notmuch's buffers read one click larger and center their text
;;   with olivetti, and search results truncate long lines instead of
;;   wrapping them.
;; - Mail goes out through lieer once you set
;;   `gm/bagatelle-notmuch-lieer-directory'.
;;
;; The first two and the Gmail-like threads are in their own files,
;; which also work alone:
;; bagatelle--notmuch-lieer-pandoc-openrouter-pandoc.el,
;; bagatelle--notmuch-lieer-pandoc-openrouter-by-sender.el and
;; bagatelle--notmuch-lieer-pandoc-openrouter-gmail-ux.el.  This file
;; loads them, finds notmuch.el and checks its version, and does the
;; rest.
;;
;; Loading this file sets all of this up (hooks, advice, keys, option
;; defaults, face defaults).  It only puts the notmuch autoloads in
;; place: notmuch itself loads the first time a notmuch command runs.
;; See README.md.

;;; Code:

(defgroup gm/bagatelle-notmuch nil
  "Gmail in notmuch: HTML mail as Markdown, send and archive, by sender."
  :group 'mail)

;; The forms below load the three parts that also work alone, then
;; list the Customize group of each part in the group above.
(require 'bagatelle--notmuch-lieer-pandoc-openrouter-pandoc)
(require 'bagatelle--notmuch-lieer-pandoc-openrouter-by-sender)
(require 'bagatelle--notmuch-lieer-pandoc-openrouter-gmail-ux)
(custom-add-to-group 'gm/bagatelle-notmuch 'gm/bagatelle-notmuch-pandoc
                     'custom-group)
(custom-add-to-group 'gm/bagatelle-notmuch 'gm/bagatelle-notmuch-by-sender
                     'custom-group)
(custom-add-to-group 'gm/bagatelle-notmuch 'gm/bagatelle-notmuch-gmail-ux
                     'custom-group)

;;; Finding notmuch.el

(defcustom gm/bagatelle-notmuch-notmuch-lisp-directory
  "/opt/homebrew/share/emacs/site-lisp/notmuch"
  "Directory with the notmuch.el that comes with the notmuch command.
The default is where Homebrew puts it.  If notmuch.el is already on
`load-path' (a Linux package, for example), this directory is not used.
If neither finds notmuch.el, loading this package shows a warning and
does not set up notmuch.  Set it before the package loads."
  :type 'directory)

(declare-function notmuch-cli-version "notmuch-lib")
(defvar notmuch-emacs-version)

(defun gm/bagatelle-notmuch--check-notmuch-version ()
  "Show a warning if notmuch.el and the notmuch command differ in version.
A notmuch.el from another version can misread the output of the
command.  Runs once, when notmuch first loads, and starts one
`notmuch --version' process."
  (let ((cli (notmuch-cli-version)))
    (unless (equal cli notmuch-emacs-version)
      (display-warning
       'gm/bagatelle-notmuch
       (format "notmuch.el is %s but the notmuch command is %s; \
check `gm/bagatelle-notmuch-notmuch-lisp-directory' and `notmuch-command'"
               notmuch-emacs-version cli)))))

(defconst gm/bagatelle-notmuch--notmuch-found
  (cond
   ((file-directory-p gm/bagatelle-notmuch-notmuch-lisp-directory)
    (add-to-list 'load-path gm/bagatelle-notmuch-notmuch-lisp-directory)
    (load "notmuch-autoloads" nil t)
    t)
   ((locate-library "notmuch") t))
  "Non-nil when this file found notmuch.el as it loaded.
Finding it puts `gm/bagatelle-notmuch-notmuch-lisp-directory' on
`load-path' and loads the notmuch autoloads.  When it is nil, the rest
of this file sets up no key, no option and no face for notmuch.")

(if gm/bagatelle-notmuch--notmuch-found
    (with-eval-after-load 'notmuch
      (gm/bagatelle-notmuch--check-notmuch-version))
  (display-warning
   'gm/bagatelle-notmuch
   (format "No notmuch.el in %s; install notmuch (brew install notmuch) \
or set `gm/bagatelle-notmuch-notmuch-lisp-directory'"
           gm/bagatelle-notmuch-notmuch-lisp-directory)))

;;; Defaults for the options of notmuch and message.el

(defun gm/bagatelle-notmuch--default (variable value)
  "Give the option VARIABLE the default VALUE, unless you chose your own.
Your own choice is a value saved by Customize, or a current value that
is not the standard one of the option.  So this package gives the
author's setup to someone who set nothing, and never undoes a setting.
It works before the library of VARIABLE loads: `defcustom' keeps a
value that is already there."
  (let ((standard (get variable 'standard-value)))
    (when (and (not (get variable 'saved-value))
               (or (not (default-boundp variable))
                   (and standard
                        (equal (default-value variable)
                               (eval (car standard) t)))))
      (funcall (or (get variable 'custom-set) #'set-default)
               variable value))))

(defconst gm/bagatelle-notmuch--primary-query
  "tag:inbox and not tag:social and not tag:updates and not tag:forums \
and not tag:promotions"
  "The notmuch query for Gmail's Primary tab.")

(defun gm/bagatelle-notmuch--reading-defaults ()
  "Make the hello screen and the search lists look like Gmail's.
The saved searches are Gmail's sidebar, in its order, with unread
counts; three of them come a second time, grouped by sender.  A message
with a plain and an HTML part shows the HTML one.  Searches list the
newest thread first.  The tags Gmail hides are hidden.  Delete in the
k menu moves a thread to Gmail's Trash (the tag trash, which lieer
syncs), not to the tag deleted, which lieer would push as a label.
These are the values the author uses, so the package works as shown in
README.md without more setup.  See `gm/bagatelle-notmuch--default' for
how your own settings win."
  (let* ((primary gm/bagatelle-notmuch--primary-query)
         (updates "tag:inbox and tag:updates")
         (forums "tag:inbox and tag:forums")
         (unread (lambda (query) (concat query " and tag:unread")))
         ;; In parentheses, so the by-sender search does not share a
         ;; buffer with the plain one: notmuch names the buffer after
         ;; the query.
         (by-sender (lambda (query) (concat "(" query ")"))))
    (gm/bagatelle-notmuch--default
     'notmuch-saved-searches
     `((:name "Primary" :query ,primary :key "i"
              :count-query ,(funcall unread primary))
       (:name "Inbox (all tabs)" :query "tag:inbox" :count-query "tag:inbox")
       (:name "Starred" :query "tag:flagged" :key "s"
              :count-query "tag:flagged and tag:unread")
       (:name "Sent" :query "tag:sent" :count-query "tag:sent and tag:unread")
       (:name "Drafts" :query "tag:draft")
       (:name "All Mail" :query "*" :key "a" :count-query "tag:unread")
       (:name "Updates" :query ,updates :key "u"
              :count-query ,(funcall unread updates))
       (:name "Forums" :query ,forums :count-query ,(funcall unread forums))
       (:name "Primary (by sender)" :query ,(funcall by-sender primary)
              :count-query ,(funcall unread primary))
       (:name "Updates (by sender)" :query ,(funcall by-sender updates)
              :count-query ,(funcall unread updates))
       (:name "Forums (by sender)" :query ,(funcall by-sender forums)
              :count-query ,(funcall unread forums)))))
  (gm/bagatelle-notmuch--default 'notmuch-show-empty-saved-searches t)
  ;; The defaults of notmuch, except Delete.
  (gm/bagatelle-notmuch--default
   'notmuch-tagging-keys
   '(("a" notmuch-archive-tags "Archive")
     ("u" notmuch-show-mark-read-tags "Mark read")
     ("f" ("+flagged") "Flag")
     ("s" ("+spam" "-inbox") "Mark as spam")
     ("d" ("+trash" "-inbox") "Delete")))
  (gm/bagatelle-notmuch--default 'notmuch-search-oldest-first nil)
  (gm/bagatelle-notmuch--default 'notmuch-multipart/alternative-discouraged
                                 '("text/plain"))
  (gm/bagatelle-notmuch--default
   'notmuch-tag-formats
   `((,(regexp-opt '("inbox" "unread" "sent" "draft" "attachment" "signed"
                     "encrypted" "important" "personal" "social" "updates"
                     "forums" "promotions" "new" "replied" "passed"
                     "YELLOW_STAR")))
     ;; The default of notmuch for flagged: a star.
     ("flagged" (propertize tag 'face 'notmuch-tag-flagged)
      (notmuch-tag-format-image-data tag (notmuch-tag-star-icon))))))

(defun gm/bagatelle-notmuch--face-defaults ()
  "Give the lists of notmuch calm colors, as Gmail's dark theme.
Dates, counts and tags are soft grey.  Nothing is bold on a dark
background: an unread thread has a background one shade lighter, and
each message header of a thread is a soft bar.  A starred thread keeps
the normal colors; the star icon marks it.
These are default specs (`face-defface-spec'), so a face you set in
Customize or in a theme still wins.  On a light background the two
faces with a background color keep the specs of notmuch."
  (pcase-dolist
      (`(,face . ,spec)
       '((notmuch-search-date (t :foreground "#8a8f94"))
         (notmuch-search-count (t :foreground "#8a8f94"))
         (notmuch-tag-face (t :foreground "#8a8f94"))
         (notmuch-search-flagged-face (t))
         (notmuch-search-unread-face
          (((background dark)) :background "#1f2224" :extend t)
          (t :weight bold))
         (notmuch-message-summary-face
          (((background dark)) :background "#1f2225" :extend t)
          (((class color) (background light))
           :background "#f0f0f0" :extend t))))
    (face-spec-set face spec 'face-defface-spec)))

;; The faces get their specs once notmuch.el has defined them: a
;; `face-defface-spec' that is already there makes `defface' skip its
;; own work, and the face would lose its docstring and group.
(when gm/bagatelle-notmuch--notmuch-found
  (gm/bagatelle-notmuch--reading-defaults)
  (with-eval-after-load 'notmuch
    (gm/bagatelle-notmuch--face-defaults)))

;;; Text size and centering

(defcustom gm/bagatelle-notmuch-use-olivetti t
  "Non-nil: center notmuch's buffers and the composer with `olivetti-mode'.
The hello screen, the search and tree lists, the threads, and every
message buffer.  Only when olivetti is installed."
  :type 'boolean)

(defcustom gm/bagatelle-notmuch-olivetti-body-width 140
  "Width, in columns, of the centered text of notmuch's buffers and the composer.
It is `olivetti-body-width' in those buffers only.  nil keeps the value
of `olivetti-body-width' you have elsewhere."
  :type '(choice (const :tag "The value of olivetti-body-width" nil)
                 natnum))

(defcustom gm/bagatelle-notmuch-text-scale 1
  "How much larger the text of notmuch's buffers reads, in clicks.
One click is one step of `text-scale-adjust', 1.2 times the size.  The
default, 1, shows mail one click larger than the rest of Emacs.  nil
leaves the size alone."
  :type '(choice (const :tag "The size you have elsewhere" nil) number))

(declare-function olivetti-mode "olivetti")
(defvar olivetti-body-width)

(defun gm/bagatelle-notmuch--olivetti ()
  "Center the text of this buffer in a column, with `olivetti-mode'.
A wide window is hard to read mail in.  Does nothing when
`gm/bagatelle-notmuch-use-olivetti' is nil or olivetti is not
installed.  The column is `gm/bagatelle-notmuch-olivetti-body-width'
wide."
  (when (and gm/bagatelle-notmuch-use-olivetti
             (require 'olivetti nil t))
    (when gm/bagatelle-notmuch-olivetti-body-width
      (setq-local olivetti-body-width
                  gm/bagatelle-notmuch-olivetti-body-width))
    (olivetti-mode 1)))

(defun gm/bagatelle-notmuch--text-scale ()
  "Set this buffer's text `gm/bagatelle-notmuch-text-scale' clicks larger.
One click is one step of `text-scale-adjust'; nil makes no change."
  (when gm/bagatelle-notmuch-text-scale
    (text-scale-set gm/bagatelle-notmuch-text-scale)))

;;; Keys

(declare-function notmuch "notmuch")

;; This `let' form binds C-c m m to `notmuch', the only global key of
;; the package.  It leaves the key alone if it already has a binding,
;; or if C-c m is a command and not a prefix.
(let ((prefix (keymap-lookup (current-global-map) "C-c m")))
  (when (and gm/bagatelle-notmuch--notmuch-found
             (or (null prefix)
                 (and (keymapp prefix)
                      (not (keymap-lookup prefix "m")))))
    (keymap-global-set "C-c m m" #'notmuch)))

(defvar notmuch-show-mode-map)
(declare-function notmuch-show-advance "notmuch-show")

;; This form makes SPC in a thread scroll and move to the next message,
;; and never archive.  The notmuch default,
;; `notmuch-show-advance-and-archive', removes the inbox tag at the end
;; of the thread, and lieer pushes that change to Gmail.  To archive,
;; use a, A, x or X.  The other keys of a thread are those of notmuch.
(with-eval-after-load 'notmuch-show
  (keymap-set notmuch-show-mode-map "SPC" #'notmuch-show-advance))

;;; Thread buffers

(defun gm/bagatelle-notmuch--show-setup ()
  "Center the text of this notmuch-show buffer with `olivetti-mode'.
See `gm/bagatelle-notmuch--olivetti'.  HTML mail as Markdown is set up
by bagatelle--notmuch-lieer-pandoc-openrouter-pandoc.el, not here."
  (gm/bagatelle-notmuch--olivetti))

(add-hook 'notmuch-show-mode-hook #'gm/bagatelle-notmuch--show-setup)

;;; The lists and the hello screen

(defun gm/bagatelle-notmuch--search-setup ()
  "Center this notmuch-search buffer, and truncate its lines.
A search lists one thread per line.  A line longer than the window
scrolls sideways; wrapping it would scatter the columns of the list.
The centering is `gm/bagatelle-notmuch--olivetti'."
  (gm/bagatelle-notmuch--olivetti)
  (setq-local truncate-lines t))

;; The hello screen and the two kinds of search results do not get
;; olivetti from `notmuch-show-mode-hook' above or `message-mode-hook'
;; below.  The composer wraps its lines instead, on purpose (see
;; `gm/bagatelle-notmuch--compose-setup').
(add-hook 'notmuch-hello-mode-hook #'gm/bagatelle-notmuch--olivetti)
(add-hook 'notmuch-search-mode-hook #'gm/bagatelle-notmuch--search-setup)
(add-hook 'notmuch-tree-mode-hook #'gm/bagatelle-notmuch--olivetti)

;; A click on a result line only moves point, as in any other buffer;
;; RET opens the thread or message.  notmuch binds mouse-1 to open it.
(defvar notmuch-search-mode-map)
(defvar notmuch-tree-mode-map)

(with-eval-after-load 'notmuch
  (keymap-unset notmuch-search-mode-map "<mouse-1>" t))

(with-eval-after-load 'notmuch-tree
  (keymap-unset notmuch-tree-mode-map "<mouse-1>" t))

;; Every notmuch buffer reads one click larger than the rest of Emacs.
(add-hook 'notmuch-hello-mode-hook #'gm/bagatelle-notmuch--text-scale)
(add-hook 'notmuch-search-mode-hook #'gm/bagatelle-notmuch--text-scale)
(add-hook 'notmuch-tree-mode-hook #'gm/bagatelle-notmuch--text-scale)
(add-hook 'notmuch-show-mode-hook #'gm/bagatelle-notmuch--text-scale)

;;; Sending mail

(defun gm/bagatelle-notmuch--sending-defaults (directory)
  "Make every message go out through lieer, from its DIRECTORY.
`C-x m', a reply and a mailto link all open the notmuch composer.
Sending asks \"Send message?\", checks for a forgotten attachment, and
pipes the message to `gmi send' in DIRECTORY.  No copy is filed: Gmail
keeps the Sent copy.
gmi gets --quiet because message.el reads any output of the program as
a failed send.  See `gm/bagatelle-notmuch--default' for how your own
settings win.  Does nothing when DIRECTORY is nil or notmuch.el was not
found."
  (when (and directory gm/bagatelle-notmuch--notmuch-found)
    (gm/bagatelle-notmuch--default 'mail-user-agent 'notmuch-user-agent)
    (gm/bagatelle-notmuch--default 'message-confirm-send t)
    (gm/bagatelle-notmuch--default 'message-send-mail-function
                                   'message-send-mail-with-sendmail)
    (gm/bagatelle-notmuch--default 'sendmail-program "gmi")
    (gm/bagatelle-notmuch--default
     'message-sendmail-extra-arguments
     (list "send" "--quiet" "-t" "-C" (expand-file-name directory)))
    (gm/bagatelle-notmuch--default 'notmuch-fcc-dirs nil)
    (gm/bagatelle-notmuch--default 'notmuch-mua-send-hook
                                   '(notmuch-mua-attachment-check))))

(defcustom gm/bagatelle-notmuch-lieer-directory nil
  "The lieer directory of your Gmail account, the one `gmi init' made.
For example \"/opt/mail/you.gmail\".  When it is set, mail goes out
through lieer (see `gm/bagatelle-notmuch--sending-defaults').  nil
leaves sending as it is in your Emacs.
It has no default because the path names your own account.  Set it in
Customize, or with `setopt'; `setq' works only before the package
loads."
  :type '(choice (const :tag "Do not set up sending" nil) directory)
  :set (lambda (symbol value)
         (set-default symbol value)
         (gm/bagatelle-notmuch--sending-defaults value)))

(defun gm/bagatelle-notmuch--compose-setup ()
  "Wrap the lines of this message buffer on screen only, and center it.
Each paragraph goes out as one long line, and Gmail wraps it for its
reader; a hard-wrapped message looks ragged in Gmail.  So this turns
`auto-fill-mode' off and `visual-line-mode' on.  The centering is
`gm/bagatelle-notmuch--olivetti'."
  (auto-fill-mode -1)
  (visual-line-mode 1)
  (gm/bagatelle-notmuch--olivetti))

(add-hook 'message-mode-hook #'gm/bagatelle-notmuch--compose-setup)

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
as Gmail's \"Send & archive\" button does.  It happens only if the
send worked.  A new message (no In-Reply-To) is only sent.
This is C-c C-c in the composer, because a thread you answered is
most often done.  C-c C-S-c only sends.  ARG goes to
`notmuch-mua-send-and-exit'."
  (interactive "P")
  (let ((gm/bagatelle-notmuch--archive-on-send t))
    (notmuch-mua-send-and-exit arg)))

(defun gm/bagatelle-notmuch--archive-replied-thread ()
  "Remove the inbox tag from the thread this message replies to.
Does nothing unless `gm/bagatelle-notmuch-send-and-archive' is
sending.  It is on `message-sent-hook', which runs only after a send
that worked, so a failed send archives nothing."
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

;; This form gives the composer two send keys, as Gmail has two send
;; buttons: C-c C-c is `gm/bagatelle-notmuch-send-and-archive', and
;; C-c C-S-c only sends.  Both close the buffer.
(with-eval-after-load 'notmuch-mua
  (keymap-set notmuch-message-mode-map "<remap> <message-send-and-exit>"
              #'gm/bagatelle-notmuch-send-and-archive)
  (keymap-set notmuch-message-mode-map "C-c C-S-c"
              #'notmuch-mua-send-and-exit))

;;; The fixture extractor

;; This form autoloads the three commands of
;; bagatelle--notmuch-lieer-pandoc-openrouter-scrub.el, so that file
;; loads the first time you run one of them.
(let ((scrub (expand-file-name
              "bagatelle--notmuch-lieer-pandoc-openrouter-scrub"
              (file-name-directory
               (or load-file-name byte-compile-current-file
                   buffer-file-name)))))
  (dolist (command '(gm/bagatelle-notmuch-scrub-message
                     gm/bagatelle-notmuch-scrub-file
                     gm/bagatelle-notmuch-scrub-render-file))
    (autoload command scrub nil t)))

(provide 'bagatelle--notmuch-lieer-pandoc-openrouter)

;;; bagatelle--notmuch-lieer-pandoc-openrouter.el ends here
