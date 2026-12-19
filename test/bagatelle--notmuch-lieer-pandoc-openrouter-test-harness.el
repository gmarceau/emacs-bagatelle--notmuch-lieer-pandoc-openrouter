;;; bagatelle--notmuch-lieer-pandoc-openrouter-test-harness.el --- Synthetic Maildir and notmuch sandbox for mail tests  -*- lexical-binding: t -*-

;; Shared by the mail tests.  Load it with
;;   (load (expand-file-name "bagatelle--notmuch-lieer-pandoc-openrouter-test-harness" <this directory>))
;;
;; Privacy rule: tests never reach real mail.  Loading this file points
;; NOTMUCH_CONFIG at a file that doesn't exist, so a stray notmuch call
;; fails instead of falling back to ~/.notmuch-config.  Real notmuch
;; work happens only inside `gm/bagatelle-notmuch-test-with-notmuch', which builds a
;; Maildir and a notmuch config in a temporary directory, refuses any
;; database under /opt/mail, and indexes with `notmuch new --no-hooks'.

;;; Code:

(require 'cl-lib)
(require 'ert)

(defconst gm/bagatelle-notmuch-test-directory
  (file-name-directory (or load-file-name buffer-file-name))
  "Directory of the tests (test/).")

(defconst gm/bagatelle-notmuch-test-emacs-directory
  (expand-file-name "../" gm/bagatelle-notmuch-test-directory)
  "The root of the repository, where the files of the package live.")

;; The main file requires its two parts by feature name.
(add-to-list 'load-path (directory-file-name gm/bagatelle-notmuch-test-emacs-directory))

(defconst gm/bagatelle-notmuch-test-notmuch-lisp-directory
  (let ((lib (locate-library "notmuch"))
        (homebrew "/opt/homebrew/share/emacs/site-lisp/notmuch"))
    (cond (lib (file-name-directory lib))
          ((file-directory-p homebrew) homebrew)))
  "Directory of notmuch.el, or nil if it is not installed.
Tests that need notmuch skip without it.  The tests of the two parts
\(the -pandoc.el and -by-sender.el files) use it, since they do not load
the main file, which finds notmuch.el otherwise.")

(when gm/bagatelle-notmuch-test-notmuch-lisp-directory
  (add-to-list 'load-path gm/bagatelle-notmuch-test-notmuch-lisp-directory))

(defconst gm/bagatelle-notmuch-test-forbidden-roots '("/opt/mail/")
  "The harness refuses a notmuch database under any of these directories.")

;; A notmuch run outside `gm/bagatelle-notmuch-test-with-notmuch' finds no config
;; file and stops with an error.
(setenv "NOTMUCH_CONFIG"
        (expand-file-name "no-such-notmuch-config"
                          (make-temp-file "mail-test-noconfig-" t)))
(setenv "NOTMUCH_PROFILE" nil)

;;;; Loading

(defun gm/bagatelle-notmuch-test-package-directory (name)
  "Return the installed directory of the ELPA package NAME, or nil.
Look in `package-user-dir' (emacs -Q does not activate packages)."
  (car (last (file-expand-wildcards
              (expand-file-name (concat name "-[0-9]*") package-user-dir)))))

(defun gm/bagatelle-notmuch-test-use-markdown-mode ()
  "Make markdown-mode loadable.  Signal an error if it is not installed."
  (unless (locate-library "markdown-mode")
    (push (or (gm/bagatelle-notmuch-test-package-directory "markdown-mode")
              (error "markdown-mode is not installed in %s" package-user-dir))
          load-path)))

;; The show and compose hooks turn on `olivetti-mode' when olivetti is
;; installed.  Put it on `load-path' if it is, so the tests see what a
;; user with olivetti sees.
(require 'package)
(let ((olivetti (gm/bagatelle-notmuch-test-package-directory "olivetti")))
  (when olivetti (push olivetti load-path)))

(defun gm/bagatelle-notmuch-test-require-alone (feature form)
  "Require FEATURE in a fresh `emacs -Q --batch'; return the value of FORM.
Only the repository is on `load-path': not notmuch, not markdown-mode.
Signal a test failure if Emacs exits with an error or writes a warning."
  (with-temp-buffer
    (let ((status
           (call-process
            (expand-file-name invocation-name invocation-directory)
            nil t nil "-Q" "--batch"
            "-L" (directory-file-name gm/bagatelle-notmuch-test-emacs-directory)
            "--eval" (format "(require '%s)" feature)
            "--eval" (format "(prin1 (list 'result %s))"
                             (prin1-to-string form)))))
      (should (eq status 0))
      (should-not (string-match-p "[Ww]arning\\|[Ee]rror" (buffer-string)))
      (goto-char (point-min))
      (search-forward "(result ")
      (goto-char (match-beginning 0))
      (cadr (read (current-buffer))))))

;;;; No network

(defmacro gm/bagatelle-notmuch-test-no-network (&rest body)
  "Run BODY with every way to reach the network or a browser signalling.
If BODY starts with :keep-browse-url, `browse-url' stays real (for tests
of mailto links, which set the web browser to a recorder)."
  (declare (indent 0) (debug t))
  (let ((functions '(url-retrieve url-retrieve-synchronously
                     url-queue-retrieve)))
    (if (eq (car body) :keep-browse-url)
        (pop body)
      (push 'browse-url functions))
    `(cl-letf ,(mapcar (lambda (f)
                         `((symbol-function ',f)
                           (lambda (&rest _) (error "Network call: %s" ',f))))
                       functions)
       ,@body)))

;;;; Messages

(defvar gm/bagatelle-notmuch-test-message-counter 0
  "Counter for unique Maildir file names.")

(cl-defun gm/bagatelle-notmuch-test-message (&key (from "Alice Example <alice@example.com>")
                                     (to "Test User <test@example.com>")
                                     (subject "Test message")
                                     (date "Mon, 07 Dec 2026 10:00:00 +0000")
                                     message-id in-reply-to references
                                     (content-type "text/plain; charset=utf-8")
                                     (extra-headers nil)
                                     (body "Hello.\n"))
  "Return the text of a synthetic RFC 822 message.
MESSAGE-ID, IN-REPLY-TO and REFERENCES are given without angle brackets.
EXTRA-HEADERS is a list of (NAME . VALUE).  CONTENT-TYPE goes in the
Content-Type header as is; BODY must already be encoded to match it."
  (concat
   (format "From: %s\nTo: %s\nSubject: %s\nDate: %s\n" from to subject date)
   (format "Message-ID: <%s>\n"
           (or message-id
               (format "msg-%d@example.com"
                       (cl-incf gm/bagatelle-notmuch-test-message-counter))))
   (if in-reply-to (format "In-Reply-To: <%s>\n" in-reply-to) "")
   (if references
       (format "References: %s\n"
               (mapconcat (lambda (id) (format "<%s>" id)) references " "))
     "")
   "MIME-Version: 1.0\n"
   (format "Content-Type: %s\n" content-type)
   (mapconcat (lambda (h) (format "%s: %s\n" (car h) (cdr h))) extra-headers "")
   "\n"
   body))

(defun gm/bagatelle-notmuch-test-fixture-thread ()
  "Return a three-message synthetic thread (Alice, Bob's reply, Alice's reply).
Its messages are a@example.com, b@example.com and c@example.com."
  (list
   (gm/bagatelle-notmuch-test-message
    :subject "Lunch on Friday" :message-id "a@example.com"
    :date "Mon, 07 Dec 2026 10:00:00 +0000"
    :body "Shall we have lunch on Friday?\n")
   (gm/bagatelle-notmuch-test-message
    :from "Bob Example <bob@example.com>"
    :subject "Re: Lunch on Friday" :message-id "b@example.com"
    :date "Mon, 07 Dec 2026 11:00:00 +0000"
    :in-reply-to "a@example.com" :references '("a@example.com")
    :body "Yes, noon works for me.\n\n> Shall we have lunch on Friday?\n")
   (gm/bagatelle-notmuch-test-message
    :subject "Re: Lunch on Friday" :message-id "c@example.com"
    :date "Mon, 07 Dec 2026 12:00:00 +0000"
    :in-reply-to "b@example.com"
    :references '("a@example.com" "b@example.com")
    :body "Great, see you at noon.\n")))

;;;; Maildir

(defun gm/bagatelle-notmuch-test-build-maildir (maildir messages)
  "Create MAILDIR (with cur/, new/, tmp/) and write MESSAGES into new/.
Each message is either a string (the message text, written as UTF-8) or
\(file . PATH) to copy an .eml fixture byte for byte."
  (dolist (sub '("cur" "new" "tmp"))
    (make-directory (expand-file-name sub maildir) t))
  (dolist (message messages)
    (let ((target (expand-file-name
                   (format "new/%d.%d.fixture"
                           (cl-incf gm/bagatelle-notmuch-test-message-counter)
                           (emacs-pid))
                   maildir)))
      (if (and (consp message) (eq (car message) 'file))
          (copy-file (cdr message) target)
        (let ((coding-system-for-write 'utf-8-unix))
          (write-region message nil target nil 'silent))))))

;;;; notmuch sandbox

(defun gm/bagatelle-notmuch-test-check-database-path (path)
  "Signal an error if PATH resolves to a directory under /opt/mail."
  (let ((true (file-name-as-directory (file-truename path))))
    (dolist (root gm/bagatelle-notmuch-test-forbidden-roots)
      (when (or (string-prefix-p root true)
                (string-prefix-p (file-name-as-directory (file-truename root))
                                 true))
        (error "Refusing to run notmuch on %s: it is under %s" true root)))
    true))

(defun gm/bagatelle-notmuch-test-write-config (config maildir)
  "Write a notmuch CONFIG file whose database is MAILDIR."
  (with-temp-file config
    (insert "[database]\n"
            "path=" maildir "\n"
            "[user]\n"
            "name=Test User\n"
            "primary_email=test@example.com\n"
            "[new]\n"
            "tags=unread;inbox;\n"
            "ignore=\n"
            "[search]\n"
            "exclude_tags=deleted;spam;trash;\n"
            "[maildir]\n"
            "synchronize_flags=false\n")))

(defun gm/bagatelle-notmuch-test-notmuch (&rest args)
  "Run notmuch with ARGS in the current sandbox; return its output.
Signal an error, with the output, if it exits non-zero."
  (unless (getenv "BAGATELLE_NOTMUCH_TEST_SANDBOX")
    (error "gm/bagatelle-notmuch-test-notmuch called outside `gm/bagatelle-notmuch-test-with-notmuch'"))
  (with-temp-buffer
    (let ((status (apply #'call-process "notmuch" nil t nil args)))
      (unless (eq status 0)
        (error "notmuch %s failed (%s): %s"
               (string-join args " ") status (buffer-string)))
      (buffer-string))))

(defconst gm/bagatelle-notmuch-test-wait-seconds 30
  "How long `gm/bagatelle-notmuch-test-wait' waits before it fails the test.")

(defun gm/bagatelle-notmuch-test-wait ()
  "Wait until the current buffer's notmuch process has finished.
The buffer keeps its process until the process sentinel runs.  Wait on
every process, not only that one: once a process has exited,
`accept-process-output' given that process returns at once without
running its sentinel, so such a loop spins forever when the exit lands
between two calls (it does on a loaded machine).  Signal an error after
`gm/bagatelle-notmuch-test-wait-seconds' so a stuck wait fails the test."
  (let ((deadline (+ (float-time) gm/bagatelle-notmuch-test-wait-seconds)))
    (while (get-buffer-process (current-buffer))
      (when (> (float-time) deadline)
        (let ((process (get-buffer-process (current-buffer))))
          (error "Waited %ss for %S in %s; its status is %S"
                 gm/bagatelle-notmuch-test-wait-seconds process (buffer-name)
                 (process-status process))))
      (accept-process-output nil 0.1))))

(defmacro gm/bagatelle-notmuch-test-with-notmuch (messages &rest body)
  "Run BODY with notmuch indexing a fresh Maildir of MESSAGES.
MESSAGES is evaluated; see `gm/bagatelle-notmuch-test-build-maildir'.
Inside BODY, NOTMUCH_CONFIG names a temporary config whose database is
that Maildir, and `notmuch new --no-hooks' has run.  Skip the test when
notmuch isn't
installed.  The temporary directory and the buffers BODY creates are
removed afterwards."
  (declare (indent 1) (debug t))
  `(progn
     (skip-unless (executable-find "notmuch"))
     (let* ((root (file-name-as-directory
                   (file-truename (make-temp-file "mail-test-" t))))
            (maildir (expand-file-name "Maildir" root))
            (config (expand-file-name "notmuch-config" root))
            (previous-buffers (buffer-list))
            (process-environment
             (append (list (concat "NOTMUCH_CONFIG=" config)
                           "BAGATELLE_NOTMUCH_TEST_SANDBOX=1")
                     process-environment)))
       (unwind-protect
           (progn
             (gm/bagatelle-notmuch-test-build-maildir maildir ,messages)
             (gm/bagatelle-notmuch-test-check-database-path maildir)
             (gm/bagatelle-notmuch-test-write-config config maildir)
             (gm/bagatelle-notmuch-test-notmuch "new" "--no-hooks" "--quiet")
             ,@body)
         ;; A test can return while a notmuch command still runs.  Let
         ;; those processes finish before the buffers go: killing a
         ;; buffer with a live process asks "has a running process;
         ;; kill it?", a question batch Emacs cannot answer, and
         ;; killing the process makes its sentinel delete the buffer.
         (while (cl-some (lambda (process)
                           (and (process-live-p process)
                                (buffer-live-p (process-buffer process))
                                (not (memq (process-buffer process)
                                           previous-buffers))))
                         (process-list))
           (accept-process-output nil 0.1))
         (dolist (buffer (buffer-list))
           (unless (memq buffer previous-buffers)
             (with-current-buffer buffer (set-buffer-modified-p nil))
             (kill-buffer buffer)))
         (delete-directory root t)))))

(provide 'bagatelle--notmuch-lieer-pandoc-openrouter-test-harness)
;;; bagatelle--notmuch-lieer-pandoc-openrouter-test-harness.el ends here
