;;; bagatelle--notmuch-lieer-pandoc-openrouter-by-sender-test.el --- Tests for bagatelle--notmuch-lieer-pandoc-openrouter-by-sender.el, searches grouped by sender  -*- lexical-binding: t -*-

;; Run: emacs -Q --batch -l test/bagatelle--notmuch-lieer-pandoc-openrouter-by-sender-test.el -f ert-run-tests-batch-and-exit
;; Loads bagatelle--notmuch-lieer-pandoc-openrouter-by-sender.el alone, not the main file.
;; Only synthetic messages, in a temporary Maildir (see bagatelle--notmuch-lieer-pandoc-openrouter-test-harness.el).

;;; Code:

(require 'ert)
(require 'cl-lib)

(eval-and-compile
  (load (expand-file-name "bagatelle--notmuch-lieer-pandoc-openrouter-test-harness"
                          (file-name-directory (or (bound-and-true-p byte-compile-current-file)
                                                   load-file-name
                                                   buffer-file-name))))
  ;; Only this part, not the main file: it must work alone.
  (require 'bagatelle--notmuch-lieer-pandoc-openrouter-by-sender))

(defvar notmuch-saved-searches)
(defvar notmuch-search-oldest-first)
(defvar notmuch-search-mode-map)
(declare-function notmuch-refresh-this-buffer "notmuch-lib")
(declare-function notmuch-search "notmuch")
(declare-function notmuch-search-find-thread-id "notmuch")

;;;; Helpers

(defun gm/bagatelle-notmuch-by-sender-test-wait ()
  "Wait until the current buffer's notmuch process has finished."
  (while (get-buffer-process (current-buffer))
    (accept-process-output (get-buffer-process (current-buffer)) 0.1)))

(defun gm/bagatelle-notmuch-by-sender-test-keys (keys)
  "Run KEYS through the command loop, as typed; make the shown buffer current."
  (execute-kbd-macro (kbd keys))
  (set-buffer (window-buffer (selected-window))))

;;;; Loading

(ert-deftest gm/bagatelle-notmuch-by-sender-loads-alone ()
  "bagatelle--notmuch-lieer-pandoc-openrouter-by-sender.el loads alone in emacs -Q.
It loads neither notmuch nor the other files of the package; its key
and advice wait for notmuch."
  (should (equal (gm/bagatelle-notmuch-test-require-alone
                  'bagatelle--notmuch-lieer-pandoc-openrouter-by-sender
                  '(list (featurep 'bagatelle--notmuch-lieer-pandoc-openrouter)
                         (featurep 'bagatelle--notmuch-lieer-pandoc-openrouter-pandoc)
                         (featurep 'notmuch)
                         (commandp 'gm/bagatelle-notmuch-by-sender-toggle)
                         (and (assoc 'notmuch after-load-alist) t)))
                 '(nil nil nil t t))))

;;;; Fixtures

(defun gm/bagatelle-notmuch-by-sender-test-by-sender-messages ()
  "Five lone messages, one thread each: Amy a1 a2, Bob b1, Zed z1 z2.
Dated so that date order (z1 a1 b1 z2 a2) differs from sender order."
  (cl-loop for (from-name from-addr id day) in
           '(("Zed" "zed@example.com" "z1" 1) ("Amy" "amy@example.com" "a1" 3)
             ("Bob" "bob@example.com" "b1" 4) ("Zed" "zed@example.com" "z2" 5)
             ("Amy" "amy@example.com" "a2" 6))
           collect (gm/bagatelle-notmuch-test-message
                    :from (format "%s <%s>" from-name from-addr)
                    :subject id
                    :message-id (concat id "@example.com")
                    :date (format "Mon, %02d Dec 2026 09:00:00 +0000" day)
                    :body (format "Body of %s.\n" id))))

(defun gm/bagatelle-notmuch-by-sender-test-subjects ()
  "The subjects of the threads of the search buffer, top to bottom."
  (save-excursion
    (goto-char (point-min))
    (cl-loop while (notmuch-search-find-thread-id)
             collect (plist-get (get-text-property (point) 'notmuch-search-result)
                                :subject)
             do (forward-line 1))))

(defmacro gm/bagatelle-notmuch-by-sender-test-with-by-sender (&rest body)
  "Run BODY on the five-message fixture, tagged test, with two saved searches.
\"Mail (by sender)\" has the query (tag:test); \"Mail\" has tag:test."
  (declare (indent 0))
  `(gm/bagatelle-notmuch-test-with-notmuch (gm/bagatelle-notmuch-by-sender-test-by-sender-messages)
     (gm/bagatelle-notmuch-test-notmuch "tag" "+test" "--" "*")
     (require 'notmuch)
     (let ((notmuch-saved-searches
            '((:name "Mail (by sender)" :query "(tag:test)")
              (:name "Mail" :query "tag:test")))
           (notmuch-search-oldest-first nil))
       ,@body)))

(ert-deftest gm/bagatelle-notmuch-by-sender-groups-threads ()
  "A (by sender) search groups threads by sender, newest first within one.
The plain search of the same threads stays in date order."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (gm/bagatelle-notmuch-by-sender-test-with-by-sender
    (notmuch-search "tag:test")
    (gm/bagatelle-notmuch-by-sender-test-wait)
    (should (equal (gm/bagatelle-notmuch-by-sender-test-subjects)
                   '("a2" "z2" "b1" "a1" "z1")))
    (notmuch-search "(tag:test)")
    (gm/bagatelle-notmuch-by-sender-test-wait)
    (should (equal (gm/bagatelle-notmuch-by-sender-test-subjects)
                   '("a2" "a1" "b1" "z2" "z1")))
    (goto-char (point-max))
    (should (search-backward "End of search results." nil t))))

(ert-deftest gm/bagatelle-notmuch-by-sender-refresh-keeps-thread ()
  "Refreshing a (by sender) search keeps the order and point on its thread."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (gm/bagatelle-notmuch-by-sender-test-with-by-sender
    (notmuch-search "(tag:test)")
    (gm/bagatelle-notmuch-by-sender-test-wait)
    (goto-char (point-min))
    (forward-line 2)
    (should (equal (plist-get (get-text-property (point) 'notmuch-search-result)
                              :subject)
                   "b1"))
    (let ((buffer (current-buffer)))
      (notmuch-refresh-this-buffer)
      (gm/bagatelle-notmuch-by-sender-test-wait)
      (should (eq (current-buffer) buffer))
      (should (equal (gm/bagatelle-notmuch-by-sender-test-subjects)
                     '("a2" "a1" "b1" "z2" "z1")))
      (should (equal (plist-get (get-text-property (point) 'notmuch-search-result)
                                :subject)
                     "b1")))))

(ert-deftest gm/bagatelle-notmuch-by-sender-s-toggles ()
  "S turns the grouping on in a plain search and off in a (by sender) one.
The choice survives a refresh, and point stays on its thread."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (gm/bagatelle-notmuch-by-sender-test-with-by-sender
    (should (eq (keymap-lookup notmuch-search-mode-map "S")
                #'gm/bagatelle-notmuch-by-sender-toggle))
    (notmuch-search "tag:test")
    (gm/bagatelle-notmuch-by-sender-test-wait)
    (should (equal (gm/bagatelle-notmuch-by-sender-test-subjects) '("a2" "z2" "b1" "a1" "z1")))
    ;; Plain, in date order: on.  Point goes to b1 first.
    (goto-char (point-min))
    (forward-line 2)
    (gm/bagatelle-notmuch-by-sender-test-keys "S")
    (gm/bagatelle-notmuch-by-sender-test-wait)
    (should (equal (gm/bagatelle-notmuch-by-sender-test-subjects) '("a2" "a1" "b1" "z2" "z1")))
    (should (equal (plist-get (get-text-property (point) 'notmuch-search-result)
                              :subject)
                   "b1"))
    ;; The refresh keys keep the choice.
    (notmuch-refresh-this-buffer)
    (gm/bagatelle-notmuch-by-sender-test-wait)
    (should (equal (gm/bagatelle-notmuch-by-sender-test-subjects) '("a2" "a1" "b1" "z2" "z1")))
    ;; Off again.
    (gm/bagatelle-notmuch-by-sender-test-keys "S")
    (gm/bagatelle-notmuch-by-sender-test-wait)
    (should (equal (gm/bagatelle-notmuch-by-sender-test-subjects) '("a2" "z2" "b1" "a1" "z1")))))

(ert-deftest gm/bagatelle-notmuch-by-sender-s-toggles-off ()
  "S turns the grouping off in a (by sender) search, and the refresh keeps it."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (gm/bagatelle-notmuch-by-sender-test-with-by-sender
    (notmuch-search "(tag:test)")
    (gm/bagatelle-notmuch-by-sender-test-wait)
    (should (equal (gm/bagatelle-notmuch-by-sender-test-subjects) '("a2" "a1" "b1" "z2" "z1")))
    (gm/bagatelle-notmuch-by-sender-test-keys "S")
    (gm/bagatelle-notmuch-by-sender-test-wait)
    (should (equal (gm/bagatelle-notmuch-by-sender-test-subjects) '("a2" "z2" "b1" "a1" "z1")))
    (notmuch-refresh-this-buffer)
    (gm/bagatelle-notmuch-by-sender-test-wait)
    (should (equal (gm/bagatelle-notmuch-by-sender-test-subjects) '("a2" "z2" "b1" "a1" "z1")))))

(ert-deftest gm/bagatelle-notmuch-by-sender-empty-search ()
  "A (by sender) search with no results ends cleanly."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (gm/bagatelle-notmuch-by-sender-test-with-by-sender
    (let ((notmuch-saved-searches
           '((:name "None (by sender)" :query "(tag:nothing)"))))
      (notmuch-search "(tag:nothing)")
      (gm/bagatelle-notmuch-by-sender-test-wait)
      (should (equal (gm/bagatelle-notmuch-by-sender-test-subjects) nil))
      (should (save-excursion (goto-char (point-min))
                              (search-forward "End of search results." nil t))))))

;;; bagatelle--notmuch-lieer-pandoc-openrouter-by-sender-test.el ends here
