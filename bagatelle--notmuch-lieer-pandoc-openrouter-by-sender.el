;;; bagatelle--notmuch-lieer-pandoc-openrouter-by-sender.el --- notmuch searches grouped by sender  -*- lexical-binding: t -*-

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
;; (require 'bagatelle--notmuch-lieer-pandoc-openrouter-by-sender)
;; needs only notmuch.el, not the rest of the package.
;;
;; notmuch can only sort by date.  A saved search whose name ends in
;; " (by sender)" lists its threads grouped by sender instead.  S in any
;; search buffer turns this on or off for that buffer.
;;
;; The groups are in alphabetical order, the threads of one sender in
;; the order notmuch gave (newest first).  The sender of a thread is its
;; first matching author, by display name.
;;
;; Loading this file sets this up (a key and two advices) once notmuch
;; loads.  It does not load notmuch.

;;; Code:

(require 'seq)
(require 'subr-x)

(defgroup gm/bagatelle-notmuch-by-sender nil
  "notmuch searches grouped by sender."
  :group 'mail)

(defcustom gm/bagatelle-notmuch-by-sender-suffix " (by sender)"
  "The end of the name of a saved search that groups threads by sender.
A saved search in `notmuch-saved-searches' whose :name ends with this
string lists its threads grouped by sender.
The query of such a saved search must differ from the query of the
plain one, or both would share a buffer: wrap it in parentheses (see
README.md)."
  :type 'string)

(defvar notmuch-saved-searches)
(defvar notmuch-search-query-string)
(defvar notmuch-hl-line)
(declare-function notmuch-saved-search-get "notmuch-hello")
(declare-function notmuch-search-append-result "notmuch")
(declare-function notmuch-search-process-filter "notmuch")
(declare-function notmuch-hl-line-mode "notmuch")
(declare-function notmuch--search-hook-wrapper "notmuch")

(defvar gm/bagatelle-notmuch-by-sender--passing-output nil
  "Non-nil while output of notmuch goes through unsorted.")

(defun gm/bagatelle-notmuch-by-sender--saved-search-p ()
  "Non-nil in a search buffer for a saved search \"... (by sender)\"."
  (seq-some (lambda (search)
              (and (equal (notmuch-saved-search-get search :query)
                          notmuch-search-query-string)
                   (string-suffix-p gm/bagatelle-notmuch-by-sender-suffix
                                    (notmuch-saved-search-get search :name))))
            notmuch-saved-searches))

(defvar-local gm/bagatelle-notmuch-by-sender-override nil
  "How this search buffer is sorted, when you chose with S.
nil follows the saved search; `on' groups by sender; `off' sorts by date.
The choice survives g and G.  For that the variable is permanent-local:
`notmuch-search-mode', which every refresh calls, kills the other
buffer-local variables.")
(put 'gm/bagatelle-notmuch-by-sender-override 'permanent-local t)

(defun gm/bagatelle-notmuch-by-sender-p ()
  "Non-nil when this search buffer groups its threads by sender."
  (pcase gm/bagatelle-notmuch-by-sender-override
    ('on t)
    ('off nil)
    (_ (gm/bagatelle-notmuch-by-sender--saved-search-p))))

(declare-function notmuch-refresh-this-buffer "notmuch-lib")

(defun gm/bagatelle-notmuch-by-sender-toggle ()
  "Group the threads of this search by sender, or back to date order.
The search runs again and point stays on the same thread.  Grouped, all
the mail of one newsletter is together, to tag or archive at once.
This is S in a search buffer; the choice holds for that buffer only."
  (interactive)
  (when (get-buffer-process (current-buffer))
    (user-error "The search is still running"))
  (let ((on (not (gm/bagatelle-notmuch-by-sender-p))))
    (setq gm/bagatelle-notmuch-by-sender-override (if on 'on 'off))
    (notmuch-refresh-this-buffer)
    (message (if on "Grouped by sender" "Sorted by date"))))

(defun gm/bagatelle-notmuch-by-sender--result-sender (result)
  "The sender of the thread RESULT, for sorting: its first matching author.
RESULT is a plist of notmuch.  Its :authors is \"a, b | c\": matching
authors, then the others."
  (downcase
   (string-trim
    (car (split-string (car (split-string (plist-get result :authors) "|"))
                       ",")))))

(defun gm/bagatelle-notmuch-by-sender--hold-output (filter proc string)
  "Around `notmuch-search-process-filter': keep STRING of a sorted search.
A search grouped by sender shows nothing while notmuch runs: its output
is kept on PROC until `gm/bagatelle-notmuch-by-sender--insert-sorted'
inserts it, in order, when PROC exits.  So the buffer never shows a
half-sorted list.  Call FILTER with PROC and STRING for any other
search."
  (let ((buffer (process-buffer proc)))
    (if (and (not gm/bagatelle-notmuch-by-sender--passing-output)
             (buffer-live-p buffer)
             (with-current-buffer buffer (gm/bagatelle-notmuch-by-sender-p)))
        (process-put proc 'gm/bagatelle-notmuch-by-sender--held
                     (cons string
                           (process-get proc 'gm/bagatelle-notmuch-by-sender--held)))
      (funcall filter proc string))))

(defun gm/bagatelle-notmuch-by-sender--insert-sorted (proc _msg)
  "Before `notmuch-search-process-sentinel': insert the held output of PROC.
The threads appear all at once, grouped by sender: groups in
alphabetical order, the threads of one sender in the order notmuch gave.
They go in through `notmuch-search-append-result' of notmuch, so the
refresh keys (g, G) find the thread they target as in any other search.
If notmuch failed, the output goes through
`notmuch-search-process-filter' unsorted, so the error shows as usual.
If the process was killed, the output is dropped."
  (when-let* ((chunks (process-get proc 'gm/bagatelle-notmuch-by-sender--held))
              (buffer (process-buffer proc))
              ((buffer-live-p buffer)))
    (process-put proc 'gm/bagatelle-notmuch-by-sender--held nil)
    (let ((text (apply #'concat (reverse chunks))))
      (pcase (process-status proc)
        ('exit
         (if (/= 0 (process-exit-status proc))
             (let ((gm/bagatelle-notmuch-by-sender--passing-output t))
               (notmuch-search-process-filter proc text))
           (let ((results (and (not (string-blank-p text)) (read text))))
             (with-current-buffer buffer
               (let ((inhibit-read-only t))
                 (dolist (result (sort results
                                       :key #'gm/bagatelle-notmuch-by-sender--result-sender
                                       :lessp #'string-lessp))
                   (notmuch-search-append-result result)))
               (when notmuch-hl-line (notmuch-hl-line-mode))
               (notmuch--search-hook-wrapper)))))))))

(defvar notmuch-search-mode-map)

;; This form binds S in search buffers and installs the two advices
;; that hold and sort the output of a search, once notmuch has loaded.
(with-eval-after-load 'notmuch
  (keymap-set notmuch-search-mode-map "S"
              #'gm/bagatelle-notmuch-by-sender-toggle)
  (advice-add 'notmuch-search-process-filter :around
              #'gm/bagatelle-notmuch-by-sender--hold-output)
  (advice-add 'notmuch-search-process-sentinel :before
              #'gm/bagatelle-notmuch-by-sender--insert-sorted))

(provide 'bagatelle--notmuch-lieer-pandoc-openrouter-by-sender)

;;; bagatelle--notmuch-lieer-pandoc-openrouter-by-sender.el ends here
