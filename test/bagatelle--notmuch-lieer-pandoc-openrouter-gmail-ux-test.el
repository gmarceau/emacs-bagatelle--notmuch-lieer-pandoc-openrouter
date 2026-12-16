;;; bagatelle--notmuch-lieer-pandoc-openrouter-gmail-ux-test.el --- Tests for bagatelle--notmuch-lieer-pandoc-openrouter-gmail-ux.el, notmuch that acts like Gmail  -*- lexical-binding: t -*-

;; Run: emacs -Q --batch -l test/bagatelle--notmuch-lieer-pandoc-openrouter-gmail-ux-test.el -f ert-run-tests-batch-and-exit
;; Loads bagatelle--notmuch-lieer-pandoc-openrouter-gmail-ux.el alone, not the main file
;; (plus the -by-sender.el part, for one test of the two together).
;; Only synthetic messages, in a temporary Maildir (see bagatelle--notmuch-lieer-pandoc-openrouter-test-harness.el).
;;
;; Checks that d trashes, an opened thread expands its unread and newest
;; messages and is marked read, tagging in a thread covers the whole
;; thread, and a search drops the threads that archive, trash or spam
;; take out of it.

;;; Code:

(require 'ert)
(require 'cl-lib)

(eval-and-compile
  (load (expand-file-name "bagatelle--notmuch-lieer-pandoc-openrouter-test-harness"
                          (file-name-directory (or (bound-and-true-p byte-compile-current-file)
                                                   load-file-name
                                                   buffer-file-name))))
  ;; Only this part, not the main file: it must work alone.
  (require 'bagatelle--notmuch-lieer-pandoc-openrouter-gmail-ux)
  (require 'bagatelle--notmuch-lieer-pandoc-openrouter-by-sender))

(defvar notmuch-search-oldest-first)
(defvar notmuch-tagging-keys)
(defvar notmuch-search-mode-map)
(defvar notmuch-show-mode-map)
(declare-function notmuch-search "notmuch")
(declare-function notmuch-search-find-thread-id "notmuch")
(declare-function notmuch-show "notmuch-show")
(declare-function notmuch-show-get-message-id "notmuch-show")
(declare-function notmuch-show-message-visible-p "notmuch-show")
(declare-function notmuch-show-goto-message-next "notmuch-show")

;;;; Loading

(ert-deftest gm/bagatelle-notmuch-gmail-ux-loads-alone ()
  "bagatelle--notmuch-lieer-pandoc-openrouter-gmail-ux.el loads alone in emacs -Q.
It loads neither notmuch nor the other files of the package; its keys,
hook and advice wait for notmuch."
  (should (equal (gm/bagatelle-notmuch-test-require-alone
                  'bagatelle--notmuch-lieer-pandoc-openrouter-gmail-ux
                  '(list (featurep 'bagatelle--notmuch-lieer-pandoc-openrouter)
                         (featurep 'bagatelle--notmuch-lieer-pandoc-openrouter-by-sender)
                         (featurep 'notmuch)
                         (commandp 'gm/bagatelle-notmuch-gmail-ux-search-trash-thread)
                         (and (assoc 'notmuch after-load-alist) t)
                         (and (assoc 'notmuch-show after-load-alist) t)))
                 '(nil nil nil t t t))))

;;;; Fixtures

(defconst gm/bagatelle-notmuch-gmail-ux-test-tagging-keys
  '(("a" notmuch-archive-tags "Archive")
    ("u" notmuch-show-mark-read-tags "Mark read")
    ("f" ("+flagged") "Flag")
    ("s" ("+spam" "-inbox") "Mark as spam")
    ("d" ("+trash" "-inbox") "Delete"))
  "The value of `notmuch-tagging-keys' the main file gives.")

(defun gm/bagatelle-notmuch-gmail-ux-test-messages ()
  "The fixture thread a b c (Dec 7), and lone messages x1 (Dec 8), x2 (Dec 9).
x1 is from Zed, x2 from Amy, so grouping by sender reverses date order."
  (append (gm/bagatelle-notmuch-test-fixture-thread)
          (list (gm/bagatelle-notmuch-test-message
                 :from "Zed Example <zed@example.com>" :subject "Lone x1"
                 :message-id "x1@example.com"
                 :date "Tue, 08 Dec 2026 09:00:00 +0000")
                (gm/bagatelle-notmuch-test-message
                 :from "Amy Example <amy@example.com>" :subject "Lone x2"
                 :message-id "x2@example.com"
                 :date "Wed, 09 Dec 2026 09:00:00 +0000"))))

;;;; Helpers

(defun gm/bagatelle-notmuch-gmail-ux-test-wait ()
  "Wait until the current buffer's notmuch process has finished."
  (while (get-buffer-process (current-buffer))
    (accept-process-output (get-buffer-process (current-buffer)) 0.1)))

(defun gm/bagatelle-notmuch-gmail-ux-test-keys (keys)
  "Run KEYS through the command loop, as typed; make the shown buffer current."
  (execute-kbd-macro (kbd keys))
  (set-buffer (window-buffer (selected-window))))

(defun gm/bagatelle-notmuch-gmail-ux-test-tags (id)
  "The tags of message ID@example.com, sorted."
  (sort (split-string (gm/bagatelle-notmuch-test-notmuch
                       "search" "--output=tags" "--exclude=false"
                       (format "id:%s@example.com" id))
                      "\n" t)
        #'string<))

(defun gm/bagatelle-notmuch-gmail-ux-test-search (query)
  "Open a newest-first search for QUERY, wait for it, go to the first line.
Excluded threads (trash, spam) are hidden, as from the hello screen."
  (notmuch-search query nil t)
  (set-buffer (window-buffer (selected-window)))
  (gm/bagatelle-notmuch-gmail-ux-test-wait)
  (goto-char (point-min)))

(defun gm/bagatelle-notmuch-gmail-ux-test-lines ()
  "The first message id of each thread listed in this search buffer."
  (save-excursion
    (goto-char (point-min))
    (cl-loop while (notmuch-search-find-thread-id)
             collect (string-trim
                      (string-remove-prefix
                       "id:"
                       (gm/bagatelle-notmuch-test-notmuch
                        "search" "--output=messages" "--limit=1"
                        "--sort=oldest-first" "--exclude=false"
                        (notmuch-search-find-thread-id))))
             do (forward-line 1))))

(defun gm/bagatelle-notmuch-gmail-ux-test-current ()
  "The first message id of the thread at point in this search buffer."
  (string-trim (string-remove-prefix
                "id:" (gm/bagatelle-notmuch-test-notmuch
                       "search" "--output=messages" "--limit=1"
                       "--sort=oldest-first" "--exclude=false"
                       (notmuch-search-find-thread-id)))))

(defun gm/bagatelle-notmuch-gmail-ux-test-open-states ()
  "Alist (MESSAGE-ID . VISIBLE) for the messages of this show buffer."
  (save-excursion
    (goto-char (point-min))
    (cl-loop collect (cons (notmuch-show-get-message-id t)
                           (and (notmuch-show-message-visible-p) t))
             while (notmuch-show-goto-message-next))))

;;;; Keys

(ert-deftest gm/bagatelle-notmuch-gmail-ux-keys ()
  "The Gmail-like keys in search and show buffers."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (require 'notmuch)
  (should (eq (keymap-lookup notmuch-search-mode-map "d") #'gm/bagatelle-notmuch-gmail-ux-search-trash-thread))
  (should (eq (keymap-lookup notmuch-search-mode-map "a") 'notmuch-search-archive-thread))
  (should (eq (keymap-lookup notmuch-show-mode-map "d")
              #'gm/bagatelle-notmuch-gmail-ux-show-trash-thread-then-next))
  (should (eq (keymap-lookup notmuch-show-mode-map "a")
              #'notmuch-show-archive-thread-then-next))
  (should (eq (keymap-lookup notmuch-show-mode-map "x")
              #'notmuch-show-archive-thread-then-exit))
  (should (eq (keymap-lookup notmuch-show-mode-map "+") #'gm/bagatelle-notmuch-gmail-ux-show-add-tag-thread))
  (should (eq (keymap-lookup notmuch-show-mode-map "-") #'gm/bagatelle-notmuch-gmail-ux-show-remove-tag-thread))
  (should (eq (keymap-lookup notmuch-show-mode-map "k") #'gm/bagatelle-notmuch-gmail-ux-show-tag-jump-thread)))

;;;; 1. Trash, and 5. the list drops what leaves it

(ert-deftest gm/bagatelle-notmuch-gmail-ux-search-trash-drops-line ()
  "d in the inbox trashes the thread, drops its line, stays on the next one."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (gm/bagatelle-notmuch-test-with-notmuch (gm/bagatelle-notmuch-gmail-ux-test-messages)
    (require 'notmuch)
    (gm/bagatelle-notmuch-gmail-ux-test-search "tag:inbox")
    (should (equal (gm/bagatelle-notmuch-gmail-ux-test-lines)
                   '("x2@example.com" "x1@example.com" "a@example.com")))
    (forward-line 1)                    ; on x1
    (gm/bagatelle-notmuch-gmail-ux-test-keys "d")
    (should (equal (gm/bagatelle-notmuch-gmail-ux-test-tags "x1") '("trash" "unread")))
    (should (equal (gm/bagatelle-notmuch-gmail-ux-test-lines) '("x2@example.com" "a@example.com")))
    (should (equal (gm/bagatelle-notmuch-gmail-ux-test-current) "a@example.com"))))

(ert-deftest gm/bagatelle-notmuch-gmail-ux-search-archive-drops-line ()
  "a in the inbox drops the archived thread's line; point on the next thread."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (gm/bagatelle-notmuch-test-with-notmuch (gm/bagatelle-notmuch-gmail-ux-test-messages)
    (require 'notmuch)
    (gm/bagatelle-notmuch-gmail-ux-test-search "tag:inbox")
    (gm/bagatelle-notmuch-gmail-ux-test-keys "a")
    (should (equal (gm/bagatelle-notmuch-gmail-ux-test-tags "x2") '("unread")))
    (should (equal (gm/bagatelle-notmuch-gmail-ux-test-lines) '("x1@example.com" "a@example.com")))
    (should (equal (gm/bagatelle-notmuch-gmail-ux-test-current) "x1@example.com"))))

(ert-deftest gm/bagatelle-notmuch-gmail-ux-search-archive-keeps-line-still-matching ()
  "In All Mail an archived thread still matches, so its line stays."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (gm/bagatelle-notmuch-test-with-notmuch (gm/bagatelle-notmuch-gmail-ux-test-messages)
    (require 'notmuch)
    (gm/bagatelle-notmuch-gmail-ux-test-search "*")
    (gm/bagatelle-notmuch-gmail-ux-test-keys "a")
    (should (equal (gm/bagatelle-notmuch-gmail-ux-test-tags "x2") '("unread")))
    (should (equal (gm/bagatelle-notmuch-gmail-ux-test-lines)
                   '("x2@example.com" "x1@example.com" "a@example.com")))
    (should (equal (gm/bagatelle-notmuch-gmail-ux-test-current) "x1@example.com"))
    ;; Trash is excluded from searches, so trashing drops it even here.
    (gm/bagatelle-notmuch-gmail-ux-test-keys "d")
    (should (equal (gm/bagatelle-notmuch-gmail-ux-test-lines) '("x2@example.com" "a@example.com")))))

(ert-deftest gm/bagatelle-notmuch-gmail-ux-search-k-menu-delete-and-spam ()
  "With the main file's `notmuch-tagging-keys', k d trashes and k s marks spam.
Both drop the line.  Nothing gets the tag deleted."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (gm/bagatelle-notmuch-test-with-notmuch (gm/bagatelle-notmuch-gmail-ux-test-messages)
    (require 'notmuch)
    (let ((notmuch-tagging-keys gm/bagatelle-notmuch-gmail-ux-test-tagging-keys))
      (gm/bagatelle-notmuch-gmail-ux-test-search "tag:inbox")
      (gm/bagatelle-notmuch-gmail-ux-test-keys "k d")
      (should (equal (gm/bagatelle-notmuch-gmail-ux-test-tags "x2") '("trash" "unread")))
      (should (equal (gm/bagatelle-notmuch-gmail-ux-test-lines) '("x1@example.com" "a@example.com")))
      (gm/bagatelle-notmuch-gmail-ux-test-keys "k s")
      (should (equal (gm/bagatelle-notmuch-gmail-ux-test-tags "x1") '("spam" "unread")))
      (should (equal (gm/bagatelle-notmuch-gmail-ux-test-lines) '("a@example.com")))
      (should (equal "0" (string-trim (gm/bagatelle-notmuch-test-notmuch
                                       "count" "--exclude=false" "tag:deleted")))))))

(ert-deftest gm/bagatelle-notmuch-gmail-ux-search-drop-keeps-sender-grouping ()
  "Archiving in a list grouped by sender (S) keeps the grouping."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (gm/bagatelle-notmuch-test-with-notmuch
      (append (gm/bagatelle-notmuch-gmail-ux-test-messages)
              (list (gm/bagatelle-notmuch-test-message
                     :from "Bob Example <bob@example.com>" :subject "Lone y"
                     :message-id "y@example.com"
                     :date "Thu, 10 Dec 2026 09:00:00 +0000")))
    (require 'notmuch)
    (gm/bagatelle-notmuch-gmail-ux-test-search "tag:inbox")
    (gm/bagatelle-notmuch-gmail-ux-test-keys "S")
    (gm/bagatelle-notmuch-gmail-ux-test-wait)
    (goto-char (point-min))
    ;; Alice (a b c), Amy (x2), Bob (y), Zed (x1).
    (should (equal (gm/bagatelle-notmuch-gmail-ux-test-lines)
                   '("a@example.com" "x2@example.com" "y@example.com"
                     "x1@example.com")))
    (forward-line 1)
    (gm/bagatelle-notmuch-gmail-ux-test-keys "a")
    (should (equal (gm/bagatelle-notmuch-gmail-ux-test-lines)
                   '("a@example.com" "y@example.com" "x1@example.com")))
    (should (equal (gm/bagatelle-notmuch-gmail-ux-test-current) "y@example.com"))))

(ert-deftest gm/bagatelle-notmuch-gmail-ux-show-trash-drops-line-in-search ()
  "d in a thread trashes every message; back in the list its line is gone."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (gm/bagatelle-notmuch-test-with-notmuch (gm/bagatelle-notmuch-gmail-ux-test-messages)
    (require 'notmuch)
    (gm/bagatelle-notmuch-gmail-ux-test-search "tag:inbox")
    (let ((search (current-buffer)))
      (forward-line 2)                  ; the thread a b c, the last line
      (gm/bagatelle-notmuch-gmail-ux-test-keys "RET")
      (should (eq major-mode 'notmuch-show-mode))
      ;; No next thread: d goes back to the list.
      (gm/bagatelle-notmuch-gmail-ux-test-keys "d")
      (should (eq (current-buffer) search))
      (dolist (id '("a" "b" "c"))
        (should (equal (gm/bagatelle-notmuch-gmail-ux-test-tags id) '("trash"))))
      (should (equal (gm/bagatelle-notmuch-gmail-ux-test-lines)
                     '("x2@example.com" "x1@example.com"))))))

;;;; 2. and 3. Opening a thread

(ert-deftest gm/bagatelle-notmuch-gmail-ux-open-expands-unread-and-newest ()
  "a read, b and c unread: b and c open, a collapsed; then all read."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (gm/bagatelle-notmuch-test-with-notmuch (gm/bagatelle-notmuch-test-fixture-thread)
    (require 'notmuch)
    (gm/bagatelle-notmuch-test-notmuch "tag" "-unread" "--" "id:a@example.com")
    (notmuch-show "id:a@example.com" nil nil "tag:inbox")
    (should (equal (gm/bagatelle-notmuch-gmail-ux-test-open-states)
                   '(("a@example.com") ("b@example.com" . t)
                     ("c@example.com" . t))))
    ;; Point on the first open message, as in Gmail.
    (should (equal (notmuch-show-get-message-id t) "b@example.com"))
    (dolist (id '("a" "b" "c"))
      (should (equal (gm/bagatelle-notmuch-gmail-ux-test-tags id) '("inbox"))))))

(ert-deftest gm/bagatelle-notmuch-gmail-ux-open-read-thread-shows-newest-only ()
  "A thread read long ago, opened from the inbox: only the newest is open."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (gm/bagatelle-notmuch-test-with-notmuch (gm/bagatelle-notmuch-test-fixture-thread)
    (require 'notmuch)
    (gm/bagatelle-notmuch-test-notmuch "tag" "-unread" "--" "*")
    (notmuch-show "id:a@example.com" nil nil "tag:inbox")
    (should (equal (gm/bagatelle-notmuch-gmail-ux-test-open-states)
                   '(("a@example.com") ("b@example.com")
                     ("c@example.com" . t))))))

(ert-deftest gm/bagatelle-notmuch-gmail-ux-open-marks-collapsed-read ()
  "Messages collapsed because they don't match the search are marked read too."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (gm/bagatelle-notmuch-test-with-notmuch (gm/bagatelle-notmuch-test-fixture-thread)
    (require 'notmuch)
    (gm/bagatelle-notmuch-test-notmuch "tag" "-inbox" "--" "id:a@example.com")
    (notmuch-show "id:b@example.com" nil nil "tag:inbox")
    (should (equal "0" (string-trim (gm/bagatelle-notmuch-test-notmuch "count" "tag:unread"))))))

(ert-deftest gm/bagatelle-notmuch-gmail-ux-open-mark-unread-holds-after-refresh ()
  "+ unread marks the thread unread; g does not mark it read again."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (gm/bagatelle-notmuch-test-with-notmuch (gm/bagatelle-notmuch-test-fixture-thread)
    (require 'notmuch)
    (notmuch-show "id:a@example.com" nil nil "tag:inbox")
    (should (equal "0" (string-trim (gm/bagatelle-notmuch-test-notmuch "count" "tag:unread"))))
    (gm/bagatelle-notmuch-gmail-ux-test-keys "+ unread RET")
    (gm/bagatelle-notmuch-gmail-ux-test-keys "g")
    (should (eq major-mode 'notmuch-show-mode))
    (should (equal "3" (string-trim (gm/bagatelle-notmuch-test-notmuch "count" "tag:unread"))))))

;;;; 6. Tagging in a thread covers the thread

(ert-deftest gm/bagatelle-notmuch-gmail-ux-show-tags-whole-thread ()
  "In a thread, +, - and a act on every message, not only the one at point."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (gm/bagatelle-notmuch-test-with-notmuch (gm/bagatelle-notmuch-test-fixture-thread)
    (require 'notmuch)
    (notmuch-show "id:a@example.com" nil nil "tag:inbox")
    (gm/bagatelle-notmuch-gmail-ux-test-keys "+ project RET")
    (dolist (id '("a" "b" "c"))
      (should (equal (gm/bagatelle-notmuch-gmail-ux-test-tags id) '("inbox" "project"))))
    (gm/bagatelle-notmuch-gmail-ux-test-keys "- project RET")
    (dolist (id '("a" "b" "c"))
      (should (equal (gm/bagatelle-notmuch-gmail-ux-test-tags id) '("inbox"))))
    ;; a archives the thread; with no next thread it closes the thread.
    (gm/bagatelle-notmuch-gmail-ux-test-keys "a")
    (dolist (id '("a" "b" "c"))
      (should (equal (gm/bagatelle-notmuch-gmail-ux-test-tags id) nil)))))

(ert-deftest gm/bagatelle-notmuch-gmail-ux-show-k-menu-whole-thread ()
  "In a thread, the k menu tags every message."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (gm/bagatelle-notmuch-test-with-notmuch (gm/bagatelle-notmuch-test-fixture-thread)
    (require 'notmuch)
    (let ((notmuch-tagging-keys gm/bagatelle-notmuch-gmail-ux-test-tagging-keys))
      (notmuch-show "id:a@example.com" nil nil "tag:inbox")
      (gm/bagatelle-notmuch-gmail-ux-test-keys "k f")
      (dolist (id '("a" "b" "c"))
        (should (equal (gm/bagatelle-notmuch-gmail-ux-test-tags id) '("flagged" "inbox"))))
      ;; k k f: the reverse menu, also on the thread.
      (gm/bagatelle-notmuch-gmail-ux-test-keys "k k f")
      (dolist (id '("a" "b" "c"))
        (should (equal (gm/bagatelle-notmuch-gmail-ux-test-tags id) '("inbox")))))))

(provide 'bagatelle--notmuch-lieer-pandoc-openrouter-gmail-ux-test)
;;; bagatelle--notmuch-lieer-pandoc-openrouter-gmail-ux-test.el ends here
