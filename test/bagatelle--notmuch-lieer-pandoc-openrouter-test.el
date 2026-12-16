;;; bagatelle--notmuch-lieer-pandoc-openrouter-test.el --- Tests for bagatelle--notmuch-lieer-pandoc-openrouter.el, the main file  -*- lexical-binding: t -*-

;; Run: emacs -Q --batch -l test/bagatelle--notmuch-lieer-pandoc-openrouter-test.el -f ert-run-tests-batch-and-exit
;; Only synthetic messages, in a temporary Maildir (see bagatelle--notmuch-lieer-pandoc-openrouter-test-harness.el).
;; The tests of its two parts are in bagatelle--notmuch-lieer-pandoc-openrouter-pandoc-test.el and
;; bagatelle--notmuch-lieer-pandoc-openrouter-by-sender-test.el; loading, sending and threads have
;; their own files too.

;;; Code:

(require 'ert)
(require 'cl-lib)
(eval-and-compile
  (load (expand-file-name "bagatelle--notmuch-lieer-pandoc-openrouter-test-harness"
                          (file-name-directory (or (bound-and-true-p byte-compile-current-file)
                                                   load-file-name
                                                   buffer-file-name))))
  (require 'bagatelle--notmuch-lieer-pandoc-openrouter))

(declare-function notmuch-show "notmuch-show")
(declare-function notmuch-search "notmuch-search")
(declare-function notmuch-tree "notmuch-tree")
(declare-function notmuch-hello "notmuch-hello")
(defvar olivetti-mode)
(defvar olivetti-body-width)
(defvar text-scale-mode)
(defvar text-scale-mode-amount)

(ert-deftest gm/bagatelle-notmuch-show-buffer-centers-text-with-olivetti ()
  "A notmuch-show buffer has `olivetti-mode' on."
  (skip-unless (file-directory-p gm/bagatelle-notmuch-notmuch-lisp-directory))
  (skip-unless (locate-library "olivetti"))
  (gm/bagatelle-notmuch-test-with-notmuch (gm/bagatelle-notmuch-test-fixture-thread)
    (require 'notmuch)
    (notmuch-show (string-trim (gm/bagatelle-notmuch-test-notmuch
                                "search" "--output=threads" "id:a@example.com")))
    (should olivetti-mode)
    ;; The width is for this buffer only.
    (should (eq olivetti-body-width 140))
    (should (local-variable-p 'olivetti-body-width))
    (should-not (eq (default-value 'olivetti-body-width) 140))
    ;; The text is one click larger, for this buffer only.
    (should text-scale-mode)
    (should (= text-scale-mode-amount 1))
    (should-not (default-value 'text-scale-mode))))

(ert-deftest gm/bagatelle-notmuch-search-buffer-truncates-lines-and-centers ()
  "A notmuch-search buffer has `olivetti-mode' on and `truncate-lines' t.
Both are for this buffer only: the defaults stay untouched."
  (skip-unless (file-directory-p gm/bagatelle-notmuch-notmuch-lisp-directory))
  (skip-unless (locate-library "olivetti"))
  (gm/bagatelle-notmuch-test-with-notmuch (gm/bagatelle-notmuch-test-fixture-thread)
    (require 'notmuch)
    (notmuch-search "*")
    (should olivetti-mode)
    (should (local-variable-p 'olivetti-body-width))
    (should truncate-lines)
    (should (local-variable-p 'truncate-lines))
    (should-not (default-value 'truncate-lines))
    (should text-scale-mode)
    (should (= text-scale-mode-amount 1))))

(ert-deftest gm/bagatelle-notmuch-list-buffers-center-with-olivetti ()
  "The hello screen and a tree buffer have `olivetti-mode' on."
  (skip-unless (file-directory-p gm/bagatelle-notmuch-notmuch-lisp-directory))
  (skip-unless (locate-library "olivetti"))
  (gm/bagatelle-notmuch-test-with-notmuch (gm/bagatelle-notmuch-test-fixture-thread)
    (require 'notmuch)
    (notmuch-hello)
    (should olivetti-mode)
    (should text-scale-mode)
    (notmuch-tree "*")
    (should olivetti-mode)
    (should text-scale-mode)))

(defvar notmuch-search-mode-map)
(defvar notmuch-tree-mode-map)

(ert-deftest gm/bagatelle-notmuch-clicking-a-result-does-not-open-it ()
  "The search and tree lists do not bind mouse-1; RET still opens."
  (skip-unless (file-directory-p gm/bagatelle-notmuch-notmuch-lisp-directory))
  (require 'notmuch)
  (require 'notmuch-tree)
  (should-not (keymap-lookup notmuch-search-mode-map "<mouse-1>"))
  (should-not (keymap-lookup notmuch-tree-mode-map "<mouse-1>"))
  (should (eq (keymap-lookup notmuch-search-mode-map "RET")
              'notmuch-search-show-thread))
  (should (eq (keymap-lookup notmuch-tree-mode-map "RET")
              'notmuch-tree-show-message)))

(ert-deftest gm/bagatelle-notmuch-loading-does-not-load-mm ()
  "Loading the main file (as source) loads neither notmuch nor Gnus' mm.
It loads both of its parts."
  (with-temp-buffer
    (should (eq 0 (call-process
                   (expand-file-name invocation-name invocation-directory)
                   nil t nil "-Q" "--batch"
                   "-L" (directory-file-name gm/bagatelle-notmuch-test-emacs-directory)
                   "-l" (expand-file-name "bagatelle--notmuch-lieer-pandoc-openrouter.el"
                                          gm/bagatelle-notmuch-test-emacs-directory)
                   "--eval" "(prin1 (list 'result (featurep 'notmuch) \
(featurep 'mm-decode) (featurep 'mm-view) \
(featurep 'bagatelle--notmuch-lieer-pandoc-openrouter-pandoc) (featurep 'bagatelle--notmuch-lieer-pandoc-openrouter-by-sender)))")))
    (goto-char (point-min))
    (search-forward "(result ")
    (goto-char (match-beginning 0))
    (should (equal (read (current-buffer)) '(result nil nil nil t t)))))

;;; bagatelle--notmuch-lieer-pandoc-openrouter-test.el ends here
