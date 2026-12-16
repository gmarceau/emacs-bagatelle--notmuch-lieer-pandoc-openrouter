;;; bagatelle-notmuch-harness-test.el --- Tests for bagatelle-notmuch.el loading and the mail test harness  -*- lexical-binding: t -*-

;; Run: emacs -Q --batch -l test/bagatelle-notmuch-harness-test.el -f ert-run-tests-batch-and-exit
;; Only synthetic messages, in a temporary Maildir (see bagatelle-notmuch-test-harness.el).

;;; Code:

(require 'ert)
(require 'cl-lib)
(eval-and-compile
  (load (expand-file-name "bagatelle-notmuch-test-harness"
                          (file-name-directory (or load-file-name
                                                   byte-compile-current-file
                                                   buffer-file-name))))
  (load (expand-file-name "bagatelle-notmuch" gm/bagatelle-notmuch-test-emacs-directory) nil t))

(defvar notmuch-command)
(declare-function notmuch-show "notmuch-show")
(declare-function notmuch-show-mapc "notmuch-show")
(declare-function notmuch-show-get-message-id "notmuch-show")

(defun gm/bagatelle-notmuch-harness-test-fresh-emacs (setup form)
  "Load bagatelle-notmuch.el in a fresh `emacs -Q --batch' after SETUP.
Return FORM's value.  SETUP and FORM are Lisp forms.  Processes started
while bagatelle-notmuch.el loads are counted in `started-processes',
which FORM can read."   (with-temp-buffer
    (let ((status
           (call-process
            (expand-file-name invocation-name invocation-directory)
            nil t nil "-Q" "--batch"
            "--eval" (prin1-to-string setup)
            "--eval" "(defvar started-processes nil)"
            "--eval" (prin1-to-string
                      '(dolist (f '(make-process call-process
                                    call-process-region start-process))
                         (advice-add f :before
                                     (lambda (&rest args)
                                       (push args started-processes)))))
            "-L" (directory-file-name gm/bagatelle-notmuch-test-emacs-directory)
            "-l" (expand-file-name "bagatelle-notmuch" gm/bagatelle-notmuch-test-emacs-directory)
            "--eval" (format "(prin1 (list 'result %s))"
                             (prin1-to-string form)))))
      (should (eq status 0))
      (goto-char (point-min))
      (search-forward "(result ")
      (goto-char (match-beginning 0))
      (cadr (read (current-buffer))))))

;;;; Loading

(ert-deftest gm/bagatelle-notmuch-loads-without-starting-notmuch ()
  "bagatelle-notmuch.el sets up the notmuch commands but loads nothing and runs nothing."
  (skip-unless (file-directory-p gm/bagatelle-notmuch-notmuch-lisp-directory))
  (should (equal (gm/bagatelle-notmuch-harness-test-fresh-emacs
                  nil
                  '(list (featurep 'notmuch)
                         (autoloadp (symbol-function 'notmuch))
                         (commandp 'notmuch-search)
                         started-processes))
                 '(nil t t nil))))

(ert-deftest gm/bagatelle-notmuch-missing-notmuch-directory-warns ()
  "Without notmuch's Lisp directory, bagatelle-notmuch.el warns and sets nothing up."
  (should (equal (gm/bagatelle-notmuch-harness-test-fresh-emacs
                  '(progn
                     (setq gm/bagatelle-notmuch-notmuch-lisp-directory "/nonexistent/notmuch")
                     (defvar warnings nil)
                     (advice-add 'display-warning :before
                                 (lambda (_type message &rest _)
                                   (push message warnings))))
                  '(list (fboundp 'notmuch)
                         (member "/nonexistent/notmuch" load-path)
                         started-processes
                         (and (string-search "/nonexistent/notmuch"
                                             (car warnings))
                              (length warnings))))
                 '(nil nil nil 1))))

(ert-deftest gm/bagatelle-notmuch-version-mismatch-warns ()
  "A notmuch command of another version than notmuch.el gives a warning."
  (skip-unless (file-directory-p gm/bagatelle-notmuch-notmuch-lisp-directory))
  (require 'notmuch)
  (let* ((dir (make-temp-file "mail-test-stub-" t))
         (stub (expand-file-name "notmuch" dir)))
    (unwind-protect
        (progn
          (with-temp-file stub (insert "#!/bin/sh\necho 'notmuch 0.1'\n"))
          (set-file-modes stub #o755)
          (when (get-buffer "*Warnings*") (kill-buffer "*Warnings*"))
          (let ((notmuch-command stub))
            (gm/bagatelle-notmuch--check-notmuch-version))
          (should (get-buffer "*Warnings*"))
          (with-current-buffer "*Warnings*"
            (should (string-match-p "notmuch command is 0.1"
                                    (buffer-string)))))
      (when (get-buffer "*Warnings*") (kill-buffer "*Warnings*"))
      (delete-directory dir t))))

;;;; Harness

(ert-deftest gm/bagatelle-notmuch-harness-refuses-opt-mail ()
  "The harness never accepts a database under /opt/mail."
  (should-error (gm/bagatelle-notmuch-test-check-database-path "/opt/mail"))
  (should-error (gm/bagatelle-notmuch-test-check-database-path "/opt/mail/gmail"))
  (should (gm/bagatelle-notmuch-test-check-database-path temporary-file-directory)))

(ert-deftest gm/bagatelle-notmuch-harness-default-config-unreachable ()
  "Outside the sandbox, NOTMUCH_CONFIG names a file that doesn't exist."
  (should (getenv "NOTMUCH_CONFIG"))
  (should-not (file-exists-p (getenv "NOTMUCH_CONFIG")))
  (should-error (gm/bagatelle-notmuch-test-notmuch "count"))
  (when (executable-find "notmuch")
    (should-not (eq 0 (call-process "notmuch" nil nil nil "count" "*")))))

(ert-deftest gm/bagatelle-notmuch-fixture-thread-opens ()
  "The synthetic thread opens in notmuch-show with all three messages."
  (skip-unless (file-directory-p gm/bagatelle-notmuch-notmuch-lisp-directory))
  (gm/bagatelle-notmuch-test-with-notmuch (gm/bagatelle-notmuch-test-fixture-thread)
    (should (equal (string-trim (gm/bagatelle-notmuch-test-notmuch "count" "*")) "3"))
    (let ((thread (string-trim
                   (gm/bagatelle-notmuch-test-notmuch "search" "--output=threads"
                                         "id:a@example.com"))))
      (should (string-prefix-p "thread:" thread))
      (require 'notmuch)
      (notmuch-show thread)
      (should (eq major-mode 'notmuch-show-mode))
      (let ((ids nil))
        (notmuch-show-mapc
         (lambda () (push (notmuch-show-get-message-id t) ids)))
        (should (equal (nreverse ids)
                       '("a@example.com" "b@example.com" "c@example.com"))))
      (let ((text (buffer-substring-no-properties (point-min) (point-max))))
        (dolist (line '("Shall we have lunch on Friday?"
                        "Yes, noon works for me."
                        "Great, see you at noon."))
          (should (string-search line text)))))))

;;; bagatelle-notmuch-harness-test.el ends here
