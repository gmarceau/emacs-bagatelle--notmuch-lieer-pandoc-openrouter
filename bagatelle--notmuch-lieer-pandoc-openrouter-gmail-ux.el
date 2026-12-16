;;; bagatelle--notmuch-lieer-pandoc-openrouter-gmail-ux.el --- notmuch that acts like Gmail  -*- lexical-binding: t -*-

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
;; (require 'bagatelle--notmuch-lieer-pandoc-openrouter-gmail-ux)
;; needs only notmuch.el, not the rest of the package.
;;
;; Where the defaults of notmuch.el surprise a Gmail user, this file
;; makes notmuch act like Gmail:
;;
;; - d trashes: in a search, the thread at point (then moves to the next
;;   line, as a does); in a thread, the whole thread (then shows the next
;;   thread).  Trash is the tag trash, which lieer syncs to Gmail's
;;   Trash.  notmuch's own tag deleted would become a Gmail label.
;; - Opening a thread expands its unread messages and its newest one,
;;   and collapses the rest; then it marks the whole thread read.
;; - In a thread, a, x, +, - and k act on every message of the thread,
;;   not only the one at point.
;; - In a search, a thread that archive, trash or spam takes out of the
;;   search leaves the list at once, with no refresh.
;;
;; Loading this file sets this up (keys, a hook and two advices) once
;; notmuch loads.  It does not load notmuch.

;;; Code:

(require 'seq)
(eval-when-compile (require 'cl-lib))

(defgroup gm/bagatelle-notmuch-gmail-ux nil
  "notmuch that acts like Gmail: trash, read, tag and archive threads."
  :group 'mail)

(defcustom gm/bagatelle-notmuch-gmail-ux-trash-tags '("+trash" "-inbox")
  "Tag changes that move a thread to Gmail's Trash (the d key).
lieer turns the tag trash into Gmail's TRASH label."
  :type '(repeat string))

(defvar notmuch-search-hide-excluded)
(defvar notmuch-search-query-string)
(defvar notmuch-show-mark-read-tags)
(defvar notmuch-show-thread-id)
(defvar notmuch-show-parent-buffer)
(defvar notmuch-search-mode-map)
(defvar notmuch-show-mode-map)
(declare-function notmuch-search-tag "notmuch")
(declare-function notmuch-search-next-thread "notmuch")
(declare-function notmuch-search-get-result "notmuch")
(declare-function notmuch-search-result-end "notmuch")
(declare-function notmuch-search-properties-in-region "notmuch")
(declare-function notmuch-interactive-region "notmuch-lib")
(declare-function notmuch-call-notmuch-sexp "notmuch-lib")
(declare-function notmuch-tag-change-list "notmuch-tag")
(declare-function notmuch-update-tags "notmuch-tag")
(declare-function notmuch-tag-jump "notmuch-tag")
(declare-function notmuch-read-tag-changes "notmuch-tag")
(declare-function notmuch-show-tag-all "notmuch-show")
(declare-function notmuch-show-mapc "notmuch-show")
(declare-function notmuch-show-get-tags "notmuch-show")
(declare-function notmuch-show-get-prop "notmuch-show")
(declare-function notmuch-show-set-prop "notmuch-show")
(declare-function notmuch-show-get-message-properties "notmuch-show")
(declare-function notmuch-show-message-visible "notmuch-show")
(declare-function notmuch-show-next-thread "notmuch-show")
(declare-function notmuch-show-archive-thread-then-next "notmuch-show")
(declare-function notmuch-show-archive-thread-then-exit "notmuch-show")

;;; Trash

(defun gm/bagatelle-notmuch-gmail-ux-search-trash-thread (&optional untrash beg end)
  "Move the thread at point, or the threads of the region, to the Trash.
Then go to the next thread, as a does.  With a prefix argument UNTRASH,
take them out of the Trash.  BEG and END give the region.
The tag changes are `gm/bagatelle-notmuch-gmail-ux-trash-tags'."
  (interactive (cons current-prefix-arg (notmuch-interactive-region)))
  (notmuch-search-tag (notmuch-tag-change-list
                       gm/bagatelle-notmuch-gmail-ux-trash-tags untrash)
                      beg end)
  (when (eq beg end)
    (notmuch-search-next-thread)))

(defun gm/bagatelle-notmuch-gmail-ux-show-trash-thread-then-next ()
  "Move every message of this thread to the Trash; show the next thread.
With no next thread, go back to the search."
  (interactive)
  (notmuch-show-tag-all gm/bagatelle-notmuch-gmail-ux-trash-tags)
  (notmuch-show-next-thread t))

;;; Opening a thread

;; `notmuch-show-hook' runs once the messages are in the buffer, before
;; point moves to the first open message.  It runs again on each refresh
;; (g); the refresh then reopens the messages that were open, and the
;; thread is not marked read a second time, so + unread on a message
;; holds.

(defvar-local gm/bagatelle-notmuch-gmail-ux--marked-read nil
  "Non-nil once this notmuch-show buffer has marked its thread read.")

(defun gm/bagatelle-notmuch-gmail-ux--expand ()
  "Expand the unread messages and the newest message; collapse the rest.
notmuch expands every message that matches the search, so every inbox
message, even old read ones.  Messages excluded from searches (trash,
spam) count only when every message is."
  (let ((newest nil) (newest-time nil) (any-included nil))
    (notmuch-show-mapc
     (lambda ()
       (unless (notmuch-show-get-prop :excluded)
         (setq any-included t))))
    (notmuch-show-mapc
     (lambda ()
       (let ((time (notmuch-show-get-prop :timestamp)))
         (when (and (or (not any-included)
                        (not (notmuch-show-get-prop :excluded)))
                    (or (not newest-time) (>= time newest-time)))
           (setq newest (notmuch-show-get-message-properties)
                 newest-time time)))))
    (notmuch-show-mapc
     (lambda ()
       (let ((props (notmuch-show-get-message-properties)))
         (notmuch-show-message-visible
          props
          (or (eq props newest)
              (and (member "unread" (plist-get props :tags))
                   (or (not any-included)
                       (not (plist-get props :excluded)))))))))))

(defun gm/bagatelle-notmuch-gmail-ux--mark-thread-read ()
  "Mark every message of this thread read, once per buffer.
notmuch only marks a message read when point lands on it while it is
open.  This also flags each message as seen, so that rule leaves alone
a message marked unread later, even after a refresh."
  (notmuch-show-mapc (lambda () (notmuch-show-set-prop :seen t)))
  (unless gm/bagatelle-notmuch-gmail-ux--marked-read
    (setq gm/bagatelle-notmuch-gmail-ux--marked-read t)
    (let ((changes (notmuch-tag-change-list notmuch-show-mark-read-tags))
          (pending nil))
      (notmuch-show-mapc
       (lambda ()
         (unless (equal (notmuch-show-get-tags)
                        (notmuch-update-tags (notmuch-show-get-tags) changes))
           (setq pending t))))
      (when pending
        (notmuch-show-tag-all changes)))))

(defun gm/bagatelle-notmuch-gmail-ux--open-thread ()
  "On `notmuch-show-hook': expand as Gmail does, then mark the thread read."
  (gm/bagatelle-notmuch-gmail-ux--expand)
  (gm/bagatelle-notmuch-gmail-ux--mark-thread-read))

;;; Tagging a thread from a thread

(defun gm/bagatelle-notmuch-gmail-ux--read-thread-tag-changes (initial-input)
  "Read tag changes for this thread, starting with INITIAL-INPUT."
  (let ((tags nil))
    (notmuch-show-mapc
     (lambda () (setq tags (append (notmuch-show-get-tags) tags))))
    (list (notmuch-read-tag-changes (delete-dups tags) "Tag thread"
                                    initial-input))))

(defun gm/bagatelle-notmuch-gmail-ux-show-add-tag-thread (tag-changes)
  "Change the tags of every message of this thread (defaulting to add).
Gmail labels a conversation, not a message.  See `notmuch-tag' for
TAG-CHANGES."
  (interactive (gm/bagatelle-notmuch-gmail-ux--read-thread-tag-changes "+"))
  (notmuch-show-tag-all tag-changes))

(defun gm/bagatelle-notmuch-gmail-ux-show-remove-tag-thread (tag-changes)
  "Change the tags of every message of this thread (defaulting to remove).
Gmail labels a conversation, not a message.  See `notmuch-tag' for
TAG-CHANGES."
  (interactive (gm/bagatelle-notmuch-gmail-ux--read-thread-tag-changes "-"))
  (notmuch-show-tag-all tag-changes))

(defun gm/bagatelle-notmuch-gmail-ux-show-tag-jump-thread (reverse)
  "The k menu (`notmuch-tag-jump'), applied to every message of the thread.
REVERSE is as for `notmuch-tag-jump'."
  (interactive "P")
  (cl-letf (((symbol-function 'notmuch-show-tag) #'notmuch-show-tag-all))
    (notmuch-tag-jump reverse)))

;;; Search lists drop threads that leave them

;; Archive, trash and spam remove a thread from most searches.  After the
;; command that tagged it, `gm/bagatelle-notmuch-gmail-ux--drop-gone'
;; asks notmuch which of the tagged threads still match the search and
;; deletes the lines of the others.  Point stays on the line after.  It
;; only deletes lines, so a search grouped by sender keeps its order.
;; Tagging from a thread opened from the search queues that thread too;
;; its line goes when you are back in the list.

(defconst gm/bagatelle-notmuch-gmail-ux--drop-tag-changes
  '("-inbox" "+trash" "+spam" "+deleted")
  "Tag changes after which a search checks whether its threads still match.")

(defvar-local gm/bagatelle-notmuch-gmail-ux--candidates nil
  "Threads (bare ids) tagged in this search buffer, to check after the command.")

(defun gm/bagatelle-notmuch-gmail-ux--queue (buffer threads tag-changes)
  "Queue THREADS for a match check in search BUFFER, if TAG-CHANGES need it."
  (when (and (buffer-live-p buffer)
             (seq-intersection tag-changes
                               gm/bagatelle-notmuch-gmail-ux--drop-tag-changes))
    (with-current-buffer buffer
      (when (derived-mode-p 'notmuch-search-mode)
        (setq gm/bagatelle-notmuch-gmail-ux--candidates
              (seq-union threads gm/bagatelle-notmuch-gmail-ux--candidates))))))

(defun gm/bagatelle-notmuch-gmail-ux--queue-search-tag
    (tag-changes &optional beg end _only-matched)
  "After `notmuch-search-tag': queue the tagged threads for a match check.
TAG-CHANGES, BEG and END are the arguments of `notmuch-search-tag'."
  (unless (and beg end)
    (pcase-setq `(,beg ,end) (notmuch-interactive-region)))
  (gm/bagatelle-notmuch-gmail-ux--queue
   (current-buffer)
   (notmuch-search-properties-in-region :thread beg end)
   tag-changes))

(defun gm/bagatelle-notmuch-gmail-ux--queue-show-tag (tag-changes)
  "After `notmuch-show-tag-all': queue this thread in the search it came from.
TAG-CHANGES is the argument of `notmuch-show-tag-all'."
  (when notmuch-show-parent-buffer
    (gm/bagatelle-notmuch-gmail-ux--queue
     notmuch-show-parent-buffer
     (list (replace-regexp-in-string "\\`thread:" "" notmuch-show-thread-id))
     tag-changes)))

(defun gm/bagatelle-notmuch-gmail-ux--drop-gone ()
  "Delete the lines of queued threads that no longer match this search.
On `post-command-hook' in notmuch-search buffers."
  (when gm/bagatelle-notmuch-gmail-ux--candidates
    (let* ((threads gm/bagatelle-notmuch-gmail-ux--candidates)
           (still (notmuch-call-notmuch-sexp
                   "search" "--format=sexp" "--format-version=5"
                   "--output=threads"
                   (if notmuch-search-hide-excluded
                       "--exclude=true"
                     "--exclude=false")
                   (concat "("
                           (mapconcat (lambda (thread) (concat "thread:" thread))
                                      threads " or ")
                           ")"
                           ;; notmuch reads * as "everything" only alone.
                           (unless (member (string-trim notmuch-search-query-string)
                                           '("*" ""))
                             (format " and (%s)" notmuch-search-query-string)))))
           (gone (seq-difference threads still))
           (inhibit-read-only t))
      (setq gm/bagatelle-notmuch-gmail-ux--candidates nil)
      (when gone
        (save-excursion
          (goto-char (point-min))
          (while (notmuch-search-get-result)
            (let ((end (notmuch-search-result-end)))
              (if (member (plist-get (notmuch-search-get-result) :thread) gone)
                  (delete-region (point) end)
                (goto-char end)))))))))

(defun gm/bagatelle-notmuch-gmail-ux--search-setup ()
  "In a notmuch-search buffer, drop gone threads after each command."
  (add-hook 'post-command-hook #'gm/bagatelle-notmuch-gmail-ux--drop-gone nil t))

;;; Keys and hooks

;; This form binds d in search buffers and makes the list drop the
;; threads that leave it, once notmuch has loaded.
(with-eval-after-load 'notmuch
  (keymap-set notmuch-search-mode-map "d"
              #'gm/bagatelle-notmuch-gmail-ux-search-trash-thread)
  (advice-add 'notmuch-search-tag :after
              #'gm/bagatelle-notmuch-gmail-ux--queue-search-tag)
  (add-hook 'notmuch-search-mode-hook #'gm/bagatelle-notmuch-gmail-ux--search-setup))

;; This form makes the tagging keys of a thread act on the whole thread,
;; binds d there, and sets up how a thread opens.
(with-eval-after-load 'notmuch-show
  (keymap-set notmuch-show-mode-map "d"
              #'gm/bagatelle-notmuch-gmail-ux-show-trash-thread-then-next)
  (keymap-set notmuch-show-mode-map "a" #'notmuch-show-archive-thread-then-next)
  (keymap-set notmuch-show-mode-map "x" #'notmuch-show-archive-thread-then-exit)
  (keymap-set notmuch-show-mode-map "+"
              #'gm/bagatelle-notmuch-gmail-ux-show-add-tag-thread)
  (keymap-set notmuch-show-mode-map "-"
              #'gm/bagatelle-notmuch-gmail-ux-show-remove-tag-thread)
  (keymap-set notmuch-show-mode-map "k"
              #'gm/bagatelle-notmuch-gmail-ux-show-tag-jump-thread)
  (advice-add 'notmuch-show-tag-all :after
              #'gm/bagatelle-notmuch-gmail-ux--queue-show-tag)
  (add-hook 'notmuch-show-hook #'gm/bagatelle-notmuch-gmail-ux--open-thread))

(provide 'bagatelle--notmuch-lieer-pandoc-openrouter-gmail-ux)

;;; bagatelle--notmuch-lieer-pandoc-openrouter-gmail-ux.el ends here
