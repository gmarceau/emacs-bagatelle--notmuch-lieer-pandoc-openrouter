;;; bagatelle--notmuch-lieer-pandoc-openrouter-harness-test.el --- Tests for bagatelle--notmuch-lieer-pandoc-openrouter.el loading and the mail test harness  -*- lexical-binding: t -*-

;; Run: emacs -Q --batch -l test/bagatelle--notmuch-lieer-pandoc-openrouter-harness-test.el -f ert-run-tests-batch-and-exit
;; Only synthetic messages, in a temporary Maildir (see bagatelle--notmuch-lieer-pandoc-openrouter-test-harness.el).

;;; Code:

(require 'ert)
(require 'cl-lib)
(eval-and-compile
  (load (expand-file-name "bagatelle--notmuch-lieer-pandoc-openrouter-test-harness"
                          (file-name-directory (or (bound-and-true-p byte-compile-current-file)
                                                   load-file-name
                                                   buffer-file-name))))
  (load (expand-file-name "bagatelle--notmuch-lieer-pandoc-openrouter" gm/bagatelle-notmuch-test-emacs-directory) nil t))

(defvar notmuch-command)
(declare-function notmuch-show "notmuch-show")
(declare-function notmuch-show-mapc "notmuch-show")
(declare-function notmuch-show-get-message-id "notmuch-show")

(defun gm/bagatelle-notmuch-harness-test-fresh-emacs (setup form)
  "Load the main file in a fresh `emacs -Q --batch' after SETUP.
Return FORM's value.  SETUP and FORM are Lisp forms.  Processes started
while the file loads are counted in `started-processes', which FORM can
read."
  (with-temp-buffer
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
            "-l" (expand-file-name "bagatelle--notmuch-lieer-pandoc-openrouter" gm/bagatelle-notmuch-test-emacs-directory)
            "--eval" (format "(prin1 (list 'result %s))"
                             (prin1-to-string form)))))
      (should (eq status 0))
      (goto-char (point-min))
      (search-forward "(result ")
      (goto-char (match-beginning 0))
      (cadr (read (current-buffer))))))

;;;; Loading

(ert-deftest gm/bagatelle-notmuch-loads-without-starting-notmuch ()
  "The main file sets up the notmuch commands, loads and runs nothing."
  (skip-unless (file-directory-p gm/bagatelle-notmuch-notmuch-lisp-directory))
  (should (equal (gm/bagatelle-notmuch-harness-test-fresh-emacs
                  nil
                  '(list (featurep 'notmuch)
                         (autoloadp (symbol-function 'notmuch))
                         (commandp 'notmuch-search)
                         started-processes))
                 '(nil t t nil))))

(ert-deftest gm/bagatelle-notmuch-missing-notmuch-directory-warns ()
  "Without notmuch's Lisp directory, the main file warns, sets nothing up.
No key, no option default, no sending."
  (should (equal (gm/bagatelle-notmuch-harness-test-fresh-emacs
                  '(progn
                     (setq gm/bagatelle-notmuch-notmuch-lisp-directory "/nonexistent/notmuch")
                     (defvar warnings nil)
                     (advice-add 'display-warning :before
                                 (lambda (_type message &rest _)
                                   (push message warnings))))
                  '(list (fboundp 'notmuch)
                         (keymap-lookup (current-global-map) "C-c m")
                         (boundp 'notmuch-saved-searches)
                         (member "/nonexistent/notmuch" load-path)
                         started-processes
                         (and (string-search "/nonexistent/notmuch"
                                             (car warnings))
                              (length warnings))))
                 '(nil nil nil nil nil 1))))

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

;;;; Defaults: the author's setup, unless you chose your own

(ert-deftest gm/bagatelle-notmuch-binds-the-notmuch-key ()
  "Loading the package binds C-c m m to `notmuch'."
  (skip-unless (file-directory-p gm/bagatelle-notmuch-notmuch-lisp-directory))
  (should (eq (gm/bagatelle-notmuch-harness-test-fresh-emacs
               nil '(keymap-lookup (current-global-map) "C-c m m"))
              'notmuch)))

(ert-deftest gm/bagatelle-notmuch-keeps-a-taken-key ()
  "C-c m m, or C-c m, that already has a command keeps it."
  (skip-unless (file-directory-p gm/bagatelle-notmuch-notmuch-lisp-directory))
  (should (equal (gm/bagatelle-notmuch-harness-test-fresh-emacs
                  '(progn (keymap-global-set "C-c m m" #'ignore)
                          (keymap-global-set "C-c m x" #'ignore))
                  '(list (keymap-lookup (current-global-map) "C-c m m")
                         (keymap-lookup (current-global-map) "C-c m x")))
                 '(ignore ignore)))
  ;; C-c m is a prefix with other keys: C-c m m is free, so it is bound.
  (should (eq (gm/bagatelle-notmuch-harness-test-fresh-emacs
               '(keymap-global-set "C-c m x" #'ignore)
               '(keymap-lookup (current-global-map) "C-c m m"))
              'notmuch))
  (should (eq (gm/bagatelle-notmuch-harness-test-fresh-emacs
               '(keymap-global-set "C-c m" #'ignore)
               '(keymap-lookup (current-global-map) "C-c m"))
              'ignore)))

(ert-deftest gm/bagatelle-notmuch-gives-reading-defaults ()
  "Loading the package gives the Gmail-like options; notmuch keeps them."
  (skip-unless (file-directory-p gm/bagatelle-notmuch-notmuch-lisp-directory))
  (should
   (equal
    (gm/bagatelle-notmuch-harness-test-fresh-emacs
     nil
     '(progn
        (require 'notmuch)
        (list (mapcar (lambda (search) (plist-get search :name))
                      notmuch-saved-searches)
              (plist-get (nth 8 notmuch-saved-searches) :query)
              notmuch-show-empty-saved-searches
              notmuch-search-oldest-first
              notmuch-multipart/alternative-discouraged
              (notmuch-tag-format-tag '("inbox") '("inbox") "inbox")
              (notmuch-tag-format-tag '("work") '("work") "work")
              (cadr (assoc "d" notmuch-tagging-keys)))))
    (list '("Primary" "Inbox (all tabs)" "Starred" "Sent" "Drafts"
            "All Mail" "Updates" "Forums" "Primary (by sender)"
            "Updates (by sender)" "Forums (by sender)")
          (concat "(" gm/bagatelle-notmuch--primary-query ")")
          t nil '("text/plain") nil "work" '("+trash" "-inbox")))))

(ert-deftest gm/bagatelle-notmuch-your-own-options-win ()
  "An option you saved in Customize or set yourself keeps its value.
Whether you set it before the package loads or after."
  (skip-unless (file-directory-p gm/bagatelle-notmuch-notmuch-lisp-directory))
  (should
   (equal
    (gm/bagatelle-notmuch-harness-test-fresh-emacs
     '(progn
        ;; Saved in Customize, before the package loads.
        (custom-set-variables
         '(notmuch-saved-searches '((:name "Mine" :query "tag:mine"))))
        ;; Set with setq, before the package loads.
        (setq notmuch-search-oldest-first 'mine))
     '(progn
        ;; Saved in Customize, after the package has loaded.
        (custom-set-variables
         '(notmuch-multipart/alternative-discouraged '("text/mine")))
        (require 'notmuch)
        (list notmuch-saved-searches
              notmuch-search-oldest-first
              notmuch-multipart/alternative-discouraged)))
    '(((:name "Mine" :query "tag:mine")) mine ("text/mine")))))

(ert-deftest gm/bagatelle-notmuch-no-lieer-directory-no-sending-setup ()
  "Without `gm/bagatelle-notmuch-lieer-directory', sending is untouched."
  (skip-unless (file-directory-p gm/bagatelle-notmuch-notmuch-lisp-directory))
  (should (equal (gm/bagatelle-notmuch-harness-test-fresh-emacs
                  nil
                  '(list mail-user-agent
                         (boundp 'sendmail-program)
                         (boundp 'message-sendmail-extra-arguments)))
                 '(message-user-agent nil nil))))

(defconst gm/bagatelle-notmuch-harness-test-sending-form
  '(progn
     (require 'message)
     (require 'sendmail)
     (require 'notmuch)
     (list mail-user-agent message-confirm-send message-send-mail-function
           sendmail-program message-sendmail-extra-arguments
           notmuch-fcc-dirs notmuch-mua-send-hook))
  "A form that lists the sending options, once their libraries loaded.")

(defconst gm/bagatelle-notmuch-harness-test-sending-values
  '(notmuch-user-agent t message-send-mail-with-sendmail "gmi"
    ("send" "--quiet" "-t" "-C" "/opt/mail/you.gmail") nil
    (notmuch-mua-attachment-check))
  "What `gm/bagatelle-notmuch-harness-test-sending-form' gives with lieer.")

(ert-deftest gm/bagatelle-notmuch-lieer-directory-sets-up-sending ()
  "With the lieer directory set, mail goes out through gmi.
Whether Customize sets it before the package loads or after."
  (skip-unless (file-directory-p gm/bagatelle-notmuch-notmuch-lisp-directory))
  (let ((set-it '(custom-set-variables
                  '(gm/bagatelle-notmuch-lieer-directory
                    "/opt/mail/you.gmail"))))
    (should (equal (gm/bagatelle-notmuch-harness-test-fresh-emacs
                    set-it gm/bagatelle-notmuch-harness-test-sending-form)
                   gm/bagatelle-notmuch-harness-test-sending-values))
    (should (equal (gm/bagatelle-notmuch-harness-test-fresh-emacs
                    nil `(progn ,set-it
                                ,gm/bagatelle-notmuch-harness-test-sending-form))
                   gm/bagatelle-notmuch-harness-test-sending-values))))

(ert-deftest gm/bagatelle-notmuch-your-own-sending-options-win ()
  "A sending option you saved in Customize keeps its value."
  (skip-unless (file-directory-p gm/bagatelle-notmuch-notmuch-lisp-directory))
  (should (equal (gm/bagatelle-notmuch-harness-test-fresh-emacs
                  '(custom-set-variables
                    '(gm/bagatelle-notmuch-lieer-directory "/opt/mail/you.gmail")
                    '(sendmail-program "my-gmi")
                    '(message-confirm-send nil))
                  '(progn (require 'message) (require 'sendmail)
                          (list sendmail-program message-confirm-send
                                mail-user-agent)))
                 '("my-gmi" nil notmuch-user-agent))))

(ert-deftest gm/bagatelle-notmuch-gives-face-defaults ()
  "Once notmuch loads, its list faces have the calm colors as defaults.
The faces stay documented, and a face you saved in Customize wins."
  (skip-unless (file-directory-p gm/bagatelle-notmuch-notmuch-lisp-directory))
  (should
   (equal
    (gm/bagatelle-notmuch-harness-test-fresh-emacs
     '(custom-set-faces '(notmuch-tag-face ((t :foreground "#123456"))))
     '(progn
        (require 'notmuch)
        (list (get 'notmuch-search-date 'face-defface-spec)
              (get 'notmuch-search-flagged-face 'face-defface-spec)
              (and (face-documentation 'notmuch-search-date) t)
              (face-attribute 'notmuch-tag-face :foreground))))
    '(((t :foreground "#8a8f94")) ((t)) t "#123456"))))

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

;;; bagatelle--notmuch-lieer-pandoc-openrouter-harness-test.el ends here
