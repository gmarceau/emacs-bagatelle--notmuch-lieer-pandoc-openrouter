;;; bagatelle--notmuch-lieer-pandoc-openrouter-scrub.el --- Turn a badly rendered HTML mail into a content-free fixture  -*- lexical-binding: t -*-

;; Copyright (C) 2026 Guillaume Marceau

;; Author: Guillaume Marceau
;; URL: https://github.com/gmarceau/emacs-bagatelle--notmuch-lieer-pandoc-openrouter
;; Version: 0.1.0
;; Package-Requires: ((emacs "30.1"))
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

;; When an HTML message renders badly,
;; `gm/bagatelle-notmuch-scrub-message' (in a notmuch-show buffer) or
;; `gm/bagatelle-notmuch-scrub-file' (on a saved .html file) writes a
;; copy that keeps the message's structure and loses its content: every
;; text node, URL and attribute value becomes filler of the same shape
;; (letters become x or X, digits become 9, spaces and punctuation
;; stay).  Only the tag names in `gm/bagatelle-notmuch-scrub-kept-tags'
;; and the attributes in `gm/bagatelle-notmuch-scrub-kept-attributes'
;; keep their names; other tags are removed but their contents stay,
;; and `gm/bagatelle-notmuch-scrub-dropped-tags' go with everything
;; inside them.  Inspect the file before committing it.
;;
;; `gm/bagatelle-notmuch-scrub-render-file' shows an HTML file the way
;; the mail reader would (with the converter of
;; bagatelle--notmuch-lieer-pandoc-openrouter-pandoc.el), so you can
;; check that the scrubbed copy still shows the defect.
;; Known limit: libxml repairs broken markup while parsing, so a defect
;; caused by malformed HTML may not survive.
;;
;; Tests: test/bagatelle--notmuch-lieer-pandoc-openrouter-scrub-test.el.

;;; Code:

(require 'cl-lib)
(require 'dom)

(declare-function gm/bagatelle-notmuch-pandoc-html-to-markdown
                  "bagatelle--notmuch-lieer-pandoc-openrouter-pandoc")

(defgroup gm/bagatelle-notmuch-scrub nil
  "Turning badly rendered HTML mail into content-free test fixtures."
  :group 'mail)

(defcustom gm/bagatelle-notmuch-scrub-kept-tags
  '(html head title body
    div span p br hr center font blockquote pre code
    h1 h2 h3 h4 h5 h6
    a img b strong i em u s strike small big sub sup
    ul ol li dl dt dd
    table caption thead tbody tfoot tr td th colgroup col
    section article header footer nav main aside figure figcaption)
  "Tags the scrubbed copy keeps.
Any other tag is removed and its children take its place, except the
tags in `gm/bagatelle-notmuch-scrub-dropped-tags'."
  :type '(repeat symbol))

(defcustom gm/bagatelle-notmuch-scrub-dropped-tags
  '(script style noscript template object embed iframe svg math
    meta link base form input textarea select button)
  "Tags removed together with everything inside them."
  :type '(repeat symbol))

(defcustom gm/bagatelle-notmuch-scrub-kept-attributes
  '(colspan rowspan role width)
  "Structural attributes the scrubbed copy keeps with their values."
  :type '(repeat symbol))

(defcustom gm/bagatelle-notmuch-scrub-url-attributes
  '(href src)
  "Attributes holding a URL: kept, with the URL replaced by filler.
The scheme (https:, mailto:, ...) stays so that link handling can be
tested; the rest becomes filler of the same shape."
  :type '(repeat symbol))

(defcustom gm/bagatelle-notmuch-scrub-text-attributes
  '(alt title)
  "Attributes holding readable text: kept, with the text replaced by filler.
Attributes in none of these lists are removed."
  :type '(repeat symbol))

(defcustom gm/bagatelle-notmuch-scrub-directory nil
  "Directory the scrub commands offer for the scrubbed file.
nil offers `default-directory'."
  :type '(choice (const :tag "The current directory" nil) directory))

(defconst gm/bagatelle-notmuch-scrub--void-tags
  '(area base br col embed hr img input link meta source track wbr)
  "HTML elements written without an end tag.")

;;;; Filler

(defun gm/bagatelle-notmuch-scrub-filler (string)
  "Return STRING with its content replaced by filler of the same shape.
Lower-case letters (of any script) become x, upper-case ones X, digits
9; whitespace and punctuation stay."
  (let ((case-fold-search nil))
    (replace-regexp-in-string
     "[[:alnum:]]"
     (lambda (char)
       (cond ((string-match-p "[0-9]" char) "9")
             ((string-match-p "[[:upper:]]" char) "X")
             (t "x")))
     string t t)))

(defun gm/bagatelle-notmuch-scrub-url (url)
  "Return URL with everything after its scheme replaced by filler."
  (if (string-match "\\`[[:space:]]*\\([a-zA-Z][a-zA-Z0-9+.-]*:\\)" url)
      (concat (downcase (match-string 1 url))
              (gm/bagatelle-notmuch-scrub-filler (substring url (match-end 0))))
    (gm/bagatelle-notmuch-scrub-filler url)))

;;;; Scrubbing the tree

(defun gm/bagatelle-notmuch-scrub--attributes (attributes)
  "Return ATTRIBUTES with only the kept ones, their values scrubbed."
  (mapcan
   (pcase-lambda (`(,name . ,value))
     (let ((value (or value "")))
       (cond ((memq name gm/bagatelle-notmuch-scrub-kept-attributes)
              (list (cons name value)))
             ((memq name gm/bagatelle-notmuch-scrub-url-attributes)
              (list (cons name (gm/bagatelle-notmuch-scrub-url value))))
             ((memq name gm/bagatelle-notmuch-scrub-text-attributes)
              (list (cons name (gm/bagatelle-notmuch-scrub-filler value)))))))
   attributes))

(defun gm/bagatelle-notmuch-scrub--node (node)
  "Return the list of nodes that replace NODE in the scrubbed tree."
  (cond
   ((stringp node) (list (gm/bagatelle-notmuch-scrub-filler node)))
   ((eq (dom-tag node) 'comment) nil)
   ((memq (dom-tag node) gm/bagatelle-notmuch-scrub-dropped-tags) nil)
   (t
    (let ((children (mapcan #'gm/bagatelle-notmuch-scrub--node (dom-children node))))
      (if (memq (dom-tag node) gm/bagatelle-notmuch-scrub-kept-tags)
          (list (apply #'dom-node (dom-tag node)
                       (gm/bagatelle-notmuch-scrub--attributes (dom-attributes node))
                       children))
        children)))))

(defun gm/bagatelle-notmuch-scrub-html (html)
  "Return a scrubbed HTML document with the structure of the string HTML.
Text, URLs and attribute values become filler of the same shape; the
Commentary of this file says which tags and attributes are kept."
  (let ((dom (with-temp-buffer
               (insert html)
               (libxml-parse-html-region (point-min) (point-max)))))
    (unless dom
      (user-error "libxml could not parse this HTML"))
    (with-temp-buffer
      (insert "<!DOCTYPE html>\n")
      (dolist (node (gm/bagatelle-notmuch-scrub--node dom))
        (gm/bagatelle-notmuch-scrub--print node))
      (insert "\n")
      (buffer-string))))

;;;; Writing HTML

(defun gm/bagatelle-notmuch-scrub--escape (string)
  "Escape &, <, > and \" in STRING for HTML."
  (replace-regexp-in-string
   "[&<>\"]"
   (lambda (char)
     (pcase char ("&" "&amp;") ("<" "&lt;") (">" "&gt;") (_ "&quot;")))
   string t t))

(defun gm/bagatelle-notmuch-scrub--print (node)
  "Insert NODE (a string or a DOM element) as HTML at point.
No whitespace is added: the line breaks of the original survive as
whitespace text, so scrubbing a scrubbed file changes nothing."
  (if (stringp node)
      (insert (gm/bagatelle-notmuch-scrub--escape node))
    (let ((tag (dom-tag node)))
      (insert "<" (symbol-name tag))
      (pcase-dolist (`(,name . ,value) (dom-attributes node))
        (insert (format " %s=\"%s\"" name (gm/bagatelle-notmuch-scrub--escape value))))
      (insert ">")
      (unless (memq tag gm/bagatelle-notmuch-scrub--void-tags)
        (mapc #'gm/bagatelle-notmuch-scrub--print (dom-children node))
        (insert "</" (symbol-name tag) ">")))))


;;;; Commands

(defun gm/bagatelle-notmuch-scrub--write (html default-name)
  "Scrub HTML, ask where to write it (offering DEFAULT-NAME), open it."
  (let* ((scrubbed (gm/bagatelle-notmuch-scrub-html html))
         (target (read-file-name "Write scrubbed HTML to: "
                                 (file-name-as-directory
                                  (or gm/bagatelle-notmuch-scrub-directory
                                      default-directory))
                                 nil nil default-name)))
    (when (file-directory-p target)
      (setq target (expand-file-name default-name target)))
    (when (and (file-exists-p target)
               (not (yes-or-no-p (format "%s exists; overwrite? " target))))
      (user-error "Not overwritten"))
    (make-directory (file-name-directory target) t)
    (let ((coding-system-for-write 'utf-8-unix))
      (write-region scrubbed nil target nil 'silent))
    (find-file-other-window target)
    (message "Inspect %s before committing it; \
M-x gm/bagatelle-notmuch-scrub-render-file shows how it renders"
             (abbreviate-file-name target))
    target))

;;;###autoload
(defun gm/bagatelle-notmuch-scrub-file (file)
  "Write a content-free copy of the HTML FILE, then open it.
You are asked where to write it.  The copy keeps the structure of the
file and none of its words, so it can go in a bug report or a test.
The Commentary of this file says what is kept."
  (interactive "fHTML file to scrub: ")
  (gm/bagatelle-notmuch-scrub--write
   (with-temp-buffer
     (insert-file-contents file)
     (buffer-string))
   (concat (file-name-base file) "-scrubbed.html")))

(declare-function notmuch-show-get-message-properties "notmuch-show")
(declare-function notmuch-get-bodypart-text "notmuch-lib")
(defvar notmuch-show-process-crypto)

(defun gm/bagatelle-notmuch-scrub--html-part (part)
  "Return the first text/html part in the part tree PART, or nil."
  (let ((type (downcase (or (plist-get part :content-type) ""))))
    (cond ((equal type "text/html") part)
          ((listp (plist-get part :content))
           (cl-some (lambda (child)
                      (and (consp child) (gm/bagatelle-notmuch-scrub--html-part child)))
                    (plist-get part :content))))))

;;;###autoload
(defun gm/bagatelle-notmuch-scrub-message ()
  "Write a content-free copy of the HTML part of the message at point.
You are asked where to write it, and the copy opens.  It keeps the
structure of the message and none of its words, so a message that
renders badly can become a test fixture.
Run it in a notmuch-show buffer, on the message that renders badly."
  (interactive)
  (unless (derived-mode-p 'notmuch-show-mode)
    (user-error "Run this in a notmuch-show buffer"))
  (let* ((msg (notmuch-show-get-message-properties))
         (part (cl-some #'gm/bagatelle-notmuch-scrub--html-part (plist-get msg :body))))
    (unless part
      (user-error "This message has no text/html part"))
    (gm/bagatelle-notmuch-scrub--write
     (notmuch-get-bodypart-text msg part notmuch-show-process-crypto)
     "message-scrubbed.html")))

;;;###autoload
(defun gm/bagatelle-notmuch-scrub-render-file (file)
  "Show the HTML FILE the way the mail reader renders HTML mail.
A buffer pops up with the Markdown that a message with this HTML would
show.  Use it to check that a scrubbed copy still shows the defect.
It uses the same converter as a message,
`gm/bagatelle-notmuch-pandoc-html-to-markdown' in
bagatelle--notmuch-lieer-pandoc-openrouter-pandoc.el."
  (interactive "fHTML file to render: ")
  (unless (fboundp 'gm/bagatelle-notmuch-pandoc-html-to-markdown)
    (user-error "No HTML converter: `gm/bagatelle-notmuch-pandoc-html-to-markdown' \
is not defined (is bagatelle--notmuch-lieer-pandoc-openrouter-pandoc.el loaded?)"))
  (let* ((html (with-temp-buffer
                 (insert-file-contents file)
                 (buffer-string)))
         (text (gm/bagatelle-notmuch-pandoc-html-to-markdown html))
         (buffer (get-buffer-create
                  (format "*rendered %s*" (file-name-nondirectory file)))))
    (with-current-buffer buffer
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert text)
        (goto-char (point-min)))
      (special-mode))
    (pop-to-buffer buffer)
    buffer))

(provide 'bagatelle--notmuch-lieer-pandoc-openrouter-scrub)
;;; bagatelle--notmuch-lieer-pandoc-openrouter-scrub.el ends here
