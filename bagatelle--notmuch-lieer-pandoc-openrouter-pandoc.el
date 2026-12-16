;;; bagatelle--notmuch-lieer-pandoc-openrouter-pandoc.el --- HTML mail in notmuch as Markdown, by pandoc  -*- lexical-binding: t -*-

;; Copyright (C) 2026 Guillaume Marceau

;; Author: Guillaume Marceau
;; URL: https://github.com/gmarceau/emacs-bagatelle--notmuch-lieer-pandoc-openrouter
;; Version: 0.1.0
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

;; Part of the bagatelle--notmuch-lieer-pandoc-openrouter package.  It
;; works alone too:
;; (require 'bagatelle--notmuch-lieer-pandoc-openrouter-pandoc)
;; needs only notmuch.el, pandoc and markdown-mode, not the rest of the
;; package.
;;
;; In a notmuch thread, HTML mail shows as Markdown, converted by pandoc
;; (with the Lua filter
;; bagatelle--notmuch-lieer-pandoc-openrouter-pandoc.lua, next to this
;; file) and styled as in `markdown-view-mode'.  Images are never
;; fetched; only http, https and mailto links open.  Only attachments
;; get a part button line.
;;
;; How a part gets there: `gm/bagatelle-notmuch-pandoc--show-setup'
;; makes `gm/bagatelle-notmuch-pandoc-render-html-part' the HTML
;; renderer of each notmuch-show buffer.  That function decodes the
;; HTML, converts it with pandoc, styles the Markdown and inserts it.
;;
;; Loading this file sets this up (a hook and an advice).  It loads
;; neither notmuch nor markdown-mode.

;;; Code:

(require 'subr-x)

(defgroup gm/bagatelle-notmuch-pandoc nil
  "notmuch shows HTML mail as Markdown, converted by pandoc."
  :group 'mail)

(defconst gm/bagatelle-notmuch-pandoc--filter
  (expand-file-name
   "bagatelle--notmuch-lieer-pandoc-openrouter-pandoc.lua"
   (file-name-directory
    (or load-file-name byte-compile-current-file buffer-file-name)))
  "The Lua filter for pandoc, a file next to this one.
It flattens tables, trims line breaks, and gives a linked image a text
label.")

(defconst gm/bagatelle-notmuch-pandoc--format
  (concat "markdown"
          "-raw_html-raw_attribute-native_divs-native_spans-fenced_divs"
          "-bracketed_spans-link_attributes-header_attributes"
          "-inline_code_attributes"
          "-escaped_line_breaks-smart")
  "Pandoc Markdown format, without raw HTML and attribute syntax.
Without escaped_line_breaks, a line break is two trailing spaces, not a
backslash.  Without smart, pandoc does not backslash-escape -- and
quotes.")

(defun gm/bagatelle-notmuch-pandoc-html-to-markdown (html)
  "Return the string HTML as Markdown, converted by pandoc.
pandoc runs with the Lua filter `gm/bagatelle-notmuch-pandoc--filter',
and with --sandbox so it reads no file and fetches nothing: mail is
untrusted input.
Signal an error, with the messages of pandoc, if pandoc is missing,
fails, or gives a warning (for example, for input that is not valid
UTF-8)."
  (with-temp-buffer
    (insert html)
    (let* ((coding-system-for-write 'utf-8-unix)
           (coding-system-for-read 'utf-8-unix)
           ;; The buffer also receives stderr.  With --fail-if-warnings,
           ;; pandoc writes nothing to stderr when it succeeds, so the
           ;; buffer then holds only the output.
           (status (call-process-region
                    (point-min) (point-max) "pandoc" t t nil
                    ;; html+raw_html: an <iframe> stays raw HTML, and
                    ;; the writer drops it.  Without this, pandoc
                    ;; fetches the src of the iframe.
                    "--sandbox" "--fail-if-warnings" "--from=html+raw_html"
                    (concat "--to=" gm/bagatelle-notmuch-pandoc--format)
                    "--wrap=none"
                    (concat "--lua-filter=" gm/bagatelle-notmuch-pandoc--filter))))
      (unless (eq status 0)
        (error "pandoc failed (exit status %s): %s"
               status (string-trim (buffer-string))))
      (buffer-string))))

;; The `eval-when-compile' form below loads mm (the Gnus MIME library)
;; only to compile this file, for the macros `mm-with-part' and
;; `mm-handle-type'.  When this file loads as source, mm is not loaded
;; at startup: the macros expand when the functions first run, after
;; notmuch has loaded mm.  The `declare-function' and `defvar' forms
;; after it name what mm defines.
(eval-when-compile
  (when (bound-and-true-p byte-compile-current-file)
    (require 'mm-decode)))
(declare-function mm-charset-to-coding-system "mm-util")
(declare-function mm-insert-inline "mm-view")
(declare-function mm-decode-content-transfer-encoding "mm-bodies")
(declare-function mm-disable-multibyte "mm-util")
(declare-function mail-content-type-get "mail-parse")
(defvar mm-text-html-renderer)

(defun gm/bagatelle-notmuch-pandoc--html-part-string (handle)
  "Return the HTML of the mm HANDLE as a decoded string.
Use the charset from the Content-Type of the part.  If the part has
none, use UTF-8.  Signal an error for an unknown charset."
  (let* ((charset (mail-content-type-get (mm-handle-type handle) 'charset))
         (coding (if charset
                     (or (mm-charset-to-coding-system charset nil t)
                         (error "Unknown charset %s in HTML part" charset))
                   'utf-8)))
    (mm-with-part handle
      (decode-coding-string (buffer-string) coding))))

(declare-function notmuch-wash-excerpt-citations "notmuch-wash")

(defun gm/bagatelle-notmuch-pandoc-render-html-part (handle)
  "Insert the HTML part HANDLE at point as styled Markdown.
Markdown reads like the plain text around it in the thread, and shows
no remote content.  If pandoc fails, notmuch shows the error in place
of the part.
This is the `mm-text-html-renderer' of notmuch-show buffers (see
`gm/bagatelle-notmuch-pandoc--show-setup').  That value is not `shr',
so notmuch gives HTML parts to the Gnus mm library, and mm calls this
function with the handle of the part.
Quoted text is folded like a plain-text citation.  Quoted text is
Markdown `>' lines, which pandoc writes for an HTML blockquote (this
includes the quoted replies of Gmail).  A short signature after `-- ' is
folded too.  The citation regexp of notmuch does this, so it also folds
any other Markdown blockquote in the mail."
  (let ((beg (point)))
    (mm-insert-inline handle (gm/bagatelle-notmuch-pandoc-fontify-markdown
                              (gm/bagatelle-notmuch-pandoc-html-to-markdown
                               (gm/bagatelle-notmuch-pandoc--html-part-string
                                handle))))
    (save-restriction
      (narrow-to-region beg (point))
      (notmuch-wash-excerpt-citations nil nil))))

;;; Styling

(defvar markdown-mode-mouse-map)
(declare-function markdown-view-mode "markdown-mode")
(declare-function markdown-link-url "markdown-mode")

(defcustom gm/bagatelle-notmuch-pandoc-link-prefixes
  '("http://" "https://" "mailto:")
  "URL prefixes that `gm/bagatelle-notmuch-pandoc-follow-link' opens.
A link in a mail is untrusted: any other link is refused."
  :type '(repeat string))

(defun gm/bagatelle-notmuch-pandoc-follow-link (&optional event)
  "Open the Markdown link at point, or at the mouse EVENT, with `browse-url'.
Open only URLs that start with one of
`gm/bagatelle-notmuch-pandoc-link-prefixes'.  A link in a mail is
untrusted.  The command of markdown-mode would open a relative link or
a mailto address as a local file (and `markdown-follow-link-functions'
can give it to macOS open).
`browse-url' opens http and https in the web browser, and mailto in a
new message of `mail-user-agent' (the notmuch composer); nothing is
sent until you send it."
  (interactive (list last-nonmenu-event))
  (when (mouse-event-p event)
    (posn-set-point (event-start event)))
  (let ((url (markdown-link-url))
        (case-fold-search t))
    (unless (and url (string-match-p
                      (concat "\\`"
                              (regexp-opt gm/bagatelle-notmuch-pandoc-link-prefixes))
                      url))
      (user-error "Not opening %s: only %s links open"
                  (or url "this link")
                  (string-join gm/bagatelle-notmuch-pandoc-link-prefixes ", ")))
    (browse-url url)))

(defvar gm/bagatelle-notmuch-pandoc-link-map
  (define-keymap "RET" #'gm/bagatelle-notmuch-pandoc-follow-link
                 "<mouse-2>" #'gm/bagatelle-notmuch-pandoc-follow-link)
  "Keymap on a Markdown link in a message.
Its parent is the link keymap of markdown-mode (mouse-1 follows through
its follow-link).  RET and mouse-2 call
`gm/bagatelle-notmuch-pandoc-follow-link'.  So RET on a link follows the
link and does not fold the message.")

(with-eval-after-load 'markdown-mode
  (set-keymap-parent gm/bagatelle-notmuch-pandoc-link-map markdown-mode-mouse-map))

(defun gm/bagatelle-notmuch-pandoc--view-mode-text (markdown)
  "Return MARKDOWN fontified by `markdown-view-mode' in a temporary buffer.
The text has no `fontified' property.  So the jit-lock of notmuch (URL
and id: buttons) runs over the text when it is in the thread buffer."
  (with-temp-buffer
    (insert markdown)
    (delay-mode-hooks (markdown-view-mode))
    (font-lock-ensure)
    (let ((text (buffer-string)))
      (remove-text-properties 0 (length text) '(fontified nil) text)
      text)))

(defun gm/bagatelle-notmuch-pandoc--use-link-map (text)
  "Replace the link keymap of markdown-mode in TEXT with our own.
The new keymap is `gm/bagatelle-notmuch-pandoc-link-map'.  Modify TEXT
and return it.
Fontifying puts the link keymap of markdown-mode,
`markdown-mode-mouse-map', in the `keymap' property of every link.  This
keymap is wrong for a mail, for two reasons.
First, a link in a mail is untrusted.  Mouse-2 calls
`markdown-follow-thing-at-point', which opens a relative link or a
mailto address as a local file.
Second, the keymap does not bind RET, but `notmuch-show-mode-map' binds
RET to `notmuch-show-toggle-message'.  Emacs checks a `keymap' text
property before the keymap of the mode.  If the property does not bind a
key, Emacs continues to the keymap of the mode.  So RET on a link folds
the message and does not follow the link.
`gm/bagatelle-notmuch-pandoc-link-map' opens only the URLs of
`gm/bagatelle-notmuch-pandoc-link-prefixes', and binds RET and mouse-2.
Both bindings take priority over notmuch.  The loop replaces the keymap
in each run of the `keymap' property."
  (let ((pos 0))
    (while (setq pos (text-property-any pos (length text) 'keymap
                                        markdown-mode-mouse-map text))
      (let ((end (or (next-single-property-change pos 'keymap text)
                     (length text))))
        (put-text-property pos end 'keymap gm/bagatelle-notmuch-pandoc-link-map
                           text)
        (setq pos end))))
  text)

(defun gm/bagatelle-notmuch-pandoc-fontify-markdown (markdown)
  "Return MARKDOWN with the text properties of `markdown-view-mode'.
The text has styles for headings, emphasis, lists, quotes and code.  The
markup stays in the text and is hidden.  RET and the mouse follow a
link (see `gm/bagatelle-notmuch-pandoc-link-map').  Images never display
\(the Lua filter gives a linked image a text label).
The thread buffer holds several messages and their headers, so no
Markdown mode is turned on there.  Instead `markdown-view-mode'
fontifies the Markdown of each part in a temporary buffer, and the text
comes back with its text properties, as
`markdown-fontify-code-block-natively' does for code blocks.  The
`markdown-markup' invisibility spec hides the markup (see
`gm/bagatelle-notmuch-pandoc--show-setup').  markdown-mode loads here,
with the first HTML part, not at startup."
  (require 'markdown-mode)
  (gm/bagatelle-notmuch-pandoc--use-link-map
   (gm/bagatelle-notmuch-pandoc--view-mode-text markdown)))

(defun gm/bagatelle-notmuch-pandoc--unbutton-hidden-urls (start end)
  "Remove the URL buttons of notmuch on invisible text from START to END.
notmuch makes a button of every URL in the thread, including the hidden
URL of a Markdown link, and the underline of that button would show
around the link text.
Runs after `notmuch-show-buttonise-links', on the same lines."
  (save-excursion
    (dolist (overlay (overlays-in (progn (goto-char start)
                                         (line-beginning-position))
                                  (progn (goto-char end)
                                         (line-end-position))))
      (when (and (overlay-get overlay 'goto-address)
                 (invisible-p (overlay-start overlay)))
        (delete-overlay overlay)))))

(advice-add 'notmuch-show-buttonise-links :after
            #'gm/bagatelle-notmuch-pandoc--unbutton-hidden-urls)

(declare-function notmuch-show-mime-type "notmuch-show")
(declare-function notmuch-match-content-type "notmuch-lib")
(defvar notmuch-show-insert-header-p-function)

(defun gm/bagatelle-notmuch-pandoc--part-button-p (part _hide)
  "Return non-nil if PART gets a button line in the thread.
Normally, notmuch shows a line such as \"[ text/html ]\" above each part,
except a first text/plain part.  These lines show MIME structure that
the reader does not need, and they clutter the message.  So only an
attachment gets one.  The reader uses its button to open or save the
attachment.
An attachment is a part with a file name, or a part that is not text/*
and not multipart/*.
If notmuch hides a part (the alternative it did not choose) and this
function returns nil, notmuch does not insert the part at all.
notmuch adds a button to a part that is too long, deep or high,
whatever this function returns.  The reader needs that button to show
the part.
This is `notmuch-show-insert-header-p-function' in notmuch-show
buffers.  The second argument is not used."
  (let ((type (notmuch-show-mime-type part)))
    (or (plist-get part :filename)
        (not (or (notmuch-match-content-type type "text/*")
                 (notmuch-match-content-type type "multipart/*"))))))

(defun gm/bagatelle-notmuch-pandoc--show-setup ()
  "Show the HTML parts in this notmuch-show buffer as Markdown.
The Markdown markup is hidden, as in markdown-view-mode.  Only
attachments get part buttons (see
`gm/bagatelle-notmuch-pandoc--part-button-p').
The settings are buffer-local, so HTML mail in Gnus or elsewhere keeps
its own renderer.  This is on `notmuch-show-mode-hook'."
  (setq-local mm-text-html-renderer #'gm/bagatelle-notmuch-pandoc-render-html-part)
  (add-to-invisibility-spec 'markdown-markup)
  (setq-local notmuch-show-insert-header-p-function
              #'gm/bagatelle-notmuch-pandoc--part-button-p))

(add-hook 'notmuch-show-mode-hook #'gm/bagatelle-notmuch-pandoc--show-setup)

(provide 'bagatelle--notmuch-lieer-pandoc-openrouter-pandoc)

;;; bagatelle--notmuch-lieer-pandoc-openrouter-pandoc.el ends here
