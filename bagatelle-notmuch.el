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
;; Loading this file sets all of this up (hooks, advice, keys).  It only
;; puts the notmuch autoloads in place: notmuch itself loads the first
;; time a notmuch command runs.  See README.md.

;;; Code:

(require 'seq)
(require 'subr-x)

(defgroup gm/bagatelle-notmuch nil
  "Gmail in notmuch: HTML mail as Markdown, send and archive, threads by sender."
  :group 'mail)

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

;;; Searches sorted by sender

;; notmuch can only sort by date.  A saved search whose name ends in
;; "(by sender)" lists its threads grouped by sender instead: the groups
;; in alphabetical order, the threads of one sender in the order notmuch
;; gave (newest first).  The sender of a thread is its first matching
;; author, by display name.  S in any search buffer turns this on or off
;; for that buffer.
;;
;; While such a search runs, `gm/bagatelle-notmuch--search-hold-output' keeps the
;; output of notmuch.  When the process exits,
;; `gm/bagatelle-notmuch--search-insert-sorted' sorts it and hands the threads to
;; notmuch's own `notmuch-search-append-result'.  The buffer is empty
;; until then, then complete and in order, so it never shows a
;; half-sorted list, and the refresh keys (g, G) find the thread they
;; target as in any other search.
;;
;; The query of such a saved search must differ from the query of the
;; plain one, or both would share a buffer: wrap it in parentheses (see
;; README.md).
(defcustom gm/bagatelle-notmuch-by-sender-suffix " (by sender)"
  "The end of the name of a saved search that groups threads by sender.
A saved search in `notmuch-saved-searches' whose :name ends with this
string lists its threads grouped by sender."
  :type 'string)

(defvar notmuch-saved-searches)
(defvar notmuch-search-query-string)
(defvar notmuch-hl-line)
(declare-function notmuch-saved-search-get "notmuch-hello")
(declare-function notmuch-search-append-result "notmuch")
(declare-function notmuch-search-process-filter "notmuch")
(declare-function notmuch-hl-line-mode "notmuch")
(declare-function notmuch--search-hook-wrapper "notmuch")

(defvar gm/bagatelle-notmuch--passing-output nil
  "Non-nil while output of notmuch goes through unsorted.")

(defun gm/bagatelle-notmuch--by-sender-search-p ()
  "Non-nil in a search buffer for a saved search \"... (by sender)\"."
  (seq-some (lambda (search)
              (and (equal (notmuch-saved-search-get search :query)
                          notmuch-search-query-string)
                   (string-suffix-p gm/bagatelle-notmuch-by-sender-suffix
                                    (notmuch-saved-search-get search :name))))
            notmuch-saved-searches))

;; S in a search buffer turns the grouping on or off for that buffer and
;; runs the search again.  The choice survives g and G: it is
;; permanent-local, because `notmuch-search-mode' (which every refresh
;; calls) kills the other buffer-local variables.
(defvar-local gm/bagatelle-notmuch-by-sender-override nil
  "How this search buffer is sorted, when the user chose with S.
nil follows the saved search; `on' groups by sender; `off' sorts by date.")
(put 'gm/bagatelle-notmuch-by-sender-override 'permanent-local t)

(defun gm/bagatelle-notmuch-sort-by-sender-p ()
  "Non-nil when this search buffer groups its threads by sender."
  (pcase gm/bagatelle-notmuch-by-sender-override
    ('on t)
    ('off nil)
    (_ (gm/bagatelle-notmuch--by-sender-search-p))))

(defun gm/bagatelle-notmuch-search-toggle-sort-by-sender ()
  "Group the threads of this search by sender, or back to date order.
Runs the search again; point stays on the same thread."
  (interactive)
  (when (get-buffer-process (current-buffer))
    (user-error "The search is still running"))
  (let ((on (not (gm/bagatelle-notmuch-sort-by-sender-p))))
    (setq gm/bagatelle-notmuch-by-sender-override (if on 'on 'off))
    (notmuch-refresh-this-buffer)
    (message (if on "Grouped by sender" "Sorted by date"))))

(defun gm/bagatelle-notmuch--result-sender (result)
  "The sender of the thread RESULT, for sorting: its first matching author.
RESULT is a plist of notmuch.  Its :authors is \"a, b | c\": matching
authors, then the others."
  (downcase
   (string-trim
    (car (split-string (car (split-string (plist-get result :authors) "|"))
                       ",")))))

(defun gm/bagatelle-notmuch--search-hold-output (filter proc string)
  "Around `notmuch-search-process-filter': keep STRING of a sorted search.
Call FILTER with PROC and STRING for any other search."
  (let ((buffer (process-buffer proc)))
    (if (and (not gm/bagatelle-notmuch--passing-output)
             (buffer-live-p buffer)
             (with-current-buffer buffer (gm/bagatelle-notmuch-sort-by-sender-p)))
        (process-put proc 'gm/bagatelle-notmuch--held
                     (cons string (process-get proc 'gm/bagatelle-notmuch--held)))
      (funcall filter proc string))))

(defun gm/bagatelle-notmuch--search-insert-sorted (proc _msg)
  "Before `notmuch-search-process-sentinel': insert the held output of PROC.
Threads go in sorted by sender (see above).  If notmuch failed, the
output goes through `notmuch-search-process-filter' unsorted, so the
error shows as usual.  If the process was killed, the output is dropped."
  (when-let* ((chunks (process-get proc 'gm/bagatelle-notmuch--held))
              (buffer (process-buffer proc))
              ((buffer-live-p buffer)))
    (process-put proc 'gm/bagatelle-notmuch--held nil)
    (let ((text (apply #'concat (reverse chunks))))
      (pcase (process-status proc)
        ('exit
         (if (/= 0 (process-exit-status proc))
             (let ((gm/bagatelle-notmuch--passing-output t))
               (notmuch-search-process-filter proc text))
           (let ((results (and (not (string-blank-p text)) (read text))))
             (with-current-buffer buffer
               (let ((inhibit-read-only t))
                 (dolist (result (sort results :key #'gm/bagatelle-notmuch--result-sender
                                       :lessp #'string-lessp))
                   (notmuch-search-append-result result)))
               (when notmuch-hl-line (notmuch-hl-line-mode))
               (notmuch--search-hook-wrapper)))))))))

(defvar notmuch-search-mode-map)
(declare-function notmuch-refresh-this-buffer "notmuch-lib")

(with-eval-after-load 'notmuch
  (keymap-set notmuch-search-mode-map "S"
              #'gm/bagatelle-notmuch-search-toggle-sort-by-sender)
  (advice-add 'notmuch-search-process-filter :around
              #'gm/bagatelle-notmuch--search-hold-output)
  (advice-add 'notmuch-search-process-sentinel :before
              #'gm/bagatelle-notmuch--search-insert-sorted))

;;; HTML mail as Markdown

;; In a notmuch-show buffer, `gm/bagatelle-notmuch--show-setup' sets
;; `mm-text-html-renderer' to `gm/bagatelle-notmuch-render-html-part' (buffer-local).
;; This value is not `shr', so notmuch gives HTML parts to the Gnus mm
;; library.  mm calls `gm/bagatelle-notmuch-render-html-part' with the handle of the
;; part.  That function decodes the HTML, converts it to Markdown with
;; pandoc, and inserts the Markdown.

(defconst gm/bagatelle-notmuch--pandoc-filter
  (expand-file-name "bagatelle-notmuch-pandoc.lua"
                    (file-name-directory
                     (or load-file-name byte-compile-current-file
                         buffer-file-name)))
  "Lua filter for pandoc.  It flattens tables.")

(defconst gm/bagatelle-notmuch--pandoc-format
  (concat "markdown"
          "-raw_html-raw_attribute-native_divs-native_spans-fenced_divs"
          "-bracketed_spans-link_attributes-header_attributes"
          "-inline_code_attributes"
          "-escaped_line_breaks-smart")
  "Pandoc Markdown format, without raw HTML and attribute syntax.
Without escaped_line_breaks, a line break is two trailing spaces, not a
backslash.  Without smart, pandoc does not backslash-escape -- and
quotes.")

(defun gm/bagatelle-notmuch-html-to-markdown (html)
  "Convert HTML to Markdown with pandoc and its Lua filter.
The filter is `gm/bagatelle-notmuch--pandoc-filter'.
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
                    (concat "--to=" gm/bagatelle-notmuch--pandoc-format)
                    "--wrap=none"
                    (concat "--lua-filter=" gm/bagatelle-notmuch--pandoc-filter))))
      (unless (eq status 0)
        (error "pandoc failed (exit status %s): %s"
               status (string-trim (buffer-string))))
      (buffer-string))))

;; notmuch loads mm (the Gnus MIME library).  The macros `mm-with-part'
;; and `mm-handle-type' are needed only to compile.  When bagatelle-notmuch.el loads
;; as source, mm is not loaded at startup.  The macros expand when the
;; functions first run, after notmuch has loaded mm.
(eval-when-compile
  (when (bound-and-true-p byte-compile-current-file)
    (require 'mm-decode)))
(declare-function mm-charset-to-coding-system "mm-util")
(declare-function mm-insert-inline "mm-view")
(declare-function mm-decode-content-transfer-encoding "mm-bodies")
(declare-function mm-disable-multibyte "mm-util")
(declare-function mail-content-type-get "mail-parse")
(defvar mm-text-html-renderer)

(defun gm/bagatelle-notmuch--html-part-string (handle)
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

(defun gm/bagatelle-notmuch-render-html-part (handle)
  "Insert the HTML part HANDLE at point as Markdown.
This is the `mm-text-html-renderer' of notmuch-show buffers.  If pandoc
fails, notmuch shows the error in place of the part.
Quoted text is folded like a plain-text citation.  Quoted text is
Markdown `>' lines, which pandoc writes for an HTML blockquote (this
includes the quoted replies of Gmail).  A short signature after `-- ' is
folded too.  The citation regexp of notmuch does this, so it also folds
any other Markdown blockquote in the mail."
  (let ((beg (point)))
    (mm-insert-inline handle (gm/bagatelle-notmuch-fontify-markdown
                              (gm/bagatelle-notmuch-html-to-markdown
                               (gm/bagatelle-notmuch--html-part-string handle))))
    (save-restriction
      (narrow-to-region beg (point))
      (notmuch-wash-excerpt-citations nil nil))))

;; Styling.  The thread buffer holds several messages and their headers,
;; so this code does not turn on a Markdown mode there.  Instead,
;; `markdown-view-mode' fontifies the Markdown of each part in a
;; temporary buffer.  The code copies the text back with its text
;; properties, as `markdown-fontify-code-block-natively' does for code
;; blocks.  The markup stays in the text.  The `markdown-markup'
;; invisibility spec hides it (see `gm/bagatelle-notmuch--show-setup').  So the link
;; commands and help-echo of markdown-mode work in the thread.
;; markdown-mode loads with the first HTML part, not at startup.

(defvar markdown-mode-mouse-map)
(declare-function markdown-view-mode "markdown-mode")
(declare-function markdown-link-url "markdown-mode")

(defcustom gm/bagatelle-notmuch-link-prefixes '("http://" "https://" "mailto:")
  "URL prefixes that `gm/bagatelle-notmuch-follow-link' opens.
A link in a mail is untrusted: any other link is refused."
  :type '(repeat string))

(defun gm/bagatelle-notmuch-follow-link (&optional event)
  "Open the Markdown link at point, or at the mouse EVENT, with `browse-url'.
Open only URLs that start with one of
`gm/bagatelle-notmuch-link-prefixes'.  A link in a mail is untrusted.
The command of markdown-mode would open a relative link or a mailto
address as a local file (and `markdown-follow-link-functions' can give
it to macOS open).
`browse-url' opens http and https in the web browser, and mailto in a
new message of `mail-user-agent' (the notmuch composer); nothing is
sent until you send it."
  (interactive (list last-nonmenu-event))
  (when (mouse-event-p event)
    (posn-set-point (event-start event)))
  (let ((url (markdown-link-url))
        (case-fold-search t))
    (unless (and url (string-match-p
                      (concat "\\`" (regexp-opt gm/bagatelle-notmuch-link-prefixes))
                      url))
      (user-error "Not opening %s: only %s links open"
                  (or url "this link")
                  (string-join gm/bagatelle-notmuch-link-prefixes ", ")))
    (browse-url url)))

(defvar gm/bagatelle-notmuch-link-map
  (define-keymap "RET" #'gm/bagatelle-notmuch-follow-link
                 "<mouse-2>" #'gm/bagatelle-notmuch-follow-link)
  "Keymap on a Markdown link in a message.
Its parent is the link keymap of markdown-mode (mouse-1 follows through
its follow-link).  RET and mouse-2 call
`gm/bagatelle-notmuch-follow-link'.  So RET on a link follows the link
and does not fold the message.")

(with-eval-after-load 'markdown-mode
  (set-keymap-parent gm/bagatelle-notmuch-link-map markdown-mode-mouse-map))

(defun gm/bagatelle-notmuch--view-mode-text (markdown)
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

(defun gm/bagatelle-notmuch--use-link-map (text)
  "Replace the link keymap of markdown-mode in TEXT with our own.
The new keymap is `gm/bagatelle-notmuch-link-map'.  Modify TEXT and
return it.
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
`gm/bagatelle-notmuch-link-map' opens only the URLs of
`gm/bagatelle-notmuch-link-prefixes', and binds RET and mouse-2.  Both
bindings take priority over notmuch.  The loop replaces the keymap in
each run of the `keymap' property."
  (let ((pos 0))
    (while (setq pos (text-property-any pos (length text) 'keymap
                                        markdown-mode-mouse-map text))
      (let ((end (or (next-single-property-change pos 'keymap text)
                     (length text))))
        (put-text-property pos end 'keymap gm/bagatelle-notmuch-link-map text)
        (setq pos end))))
  text)

(defun gm/bagatelle-notmuch-fontify-markdown (markdown)
  "Return MARKDOWN with the text properties of `markdown-view-mode'.
The text has styles for headings, emphasis, lists, quotes and code.  The
markup stays in the text and is hidden.  Links open with the commands of
markdown-mode, as in a markdown-view-mode buffer.  Images never display
\(the Lua filter gives a linked image a text label)."
  (require 'markdown-mode)
  (gm/bagatelle-notmuch--use-link-map (gm/bagatelle-notmuch--view-mode-text markdown)))

;; notmuch makes a button of every URL in the thread, including the
;; hidden URL of a Markdown link.  The underline of that button shows
;; around the link text.  Remove the buttons on hidden text.
(defun gm/bagatelle-notmuch--unbutton-hidden-urls (start end)
  "Remove the URL buttons of notmuch on invisible text from START to END.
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
            #'gm/bagatelle-notmuch--unbutton-hidden-urls)

(declare-function notmuch-show-mime-type "notmuch-show")
(declare-function notmuch-match-content-type "notmuch-lib")
(defvar notmuch-show-insert-header-p-function)

(defun gm/bagatelle-notmuch--part-button-p (part _hide)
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

(defun gm/bagatelle-notmuch--show-setup ()
  "Show the HTML parts in this notmuch-show buffer as Markdown.
The Markdown markup is hidden, as in markdown-view-mode.  Only
attachments get part buttons (see `gm/bagatelle-notmuch--part-button-p').
Also center the text with `olivetti-mode' (see
`gm/bagatelle-notmuch-use-olivetti')."
  (setq-local mm-text-html-renderer #'gm/bagatelle-notmuch-render-html-part)
  (add-to-invisibility-spec 'markdown-markup)
  (setq-local notmuch-show-insert-header-p-function #'gm/bagatelle-notmuch--part-button-p)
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
