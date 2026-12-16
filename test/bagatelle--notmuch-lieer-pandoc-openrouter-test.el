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
(defvar olivetti-mode)
(defvar olivetti-body-width)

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
    (should-not (eq (default-value 'olivetti-body-width) 140))))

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
