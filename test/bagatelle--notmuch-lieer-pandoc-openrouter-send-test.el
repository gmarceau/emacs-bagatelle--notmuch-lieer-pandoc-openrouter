;;; bagatelle--notmuch-lieer-pandoc-openrouter-send-test.el --- Tests for sending mail through lieer  -*- lexical-binding: t -*-

;; Run: emacs -Q --batch -l test/bagatelle--notmuch-lieer-pandoc-openrouter-send-test.el -f ert-run-tests-batch-and-exit
;; Only synthetic messages, in a temporary Maildir (see bagatelle--notmuch-lieer-pandoc-openrouter-test-harness.el).
;; Nothing is ever sent: `sendmail-program' is a stub script that records
;; its arguments and its input in a temporary directory.

;;; Code:

(require 'ert)
(require 'cl-lib)
(eval-and-compile
  (load (expand-file-name "bagatelle--notmuch-lieer-pandoc-openrouter-test-harness"
                          (file-name-directory (or (bound-and-true-p byte-compile-current-file)
                                                   load-file-name
                                                   buffer-file-name))))
  (load (expand-file-name "bagatelle--notmuch-lieer-pandoc-openrouter" gm/bagatelle-notmuch-test-emacs-directory) nil t)
  (gm/bagatelle-notmuch-test-use-markdown-mode))

(declare-function notmuch-mua-mail "notmuch-mua")
(declare-function notmuch-mua-new-reply "notmuch-mua")
(declare-function notmuch-mua-send-and-exit "notmuch-mua")
(declare-function notmuch-show "notmuch-show")
(declare-function message-goto-body "message")
(declare-function message-fetch-field "message")
;; Bound dynamically below before their libraries load.
(defvar mail-user-agent)
(defvar message-confirm-send)
(defvar message-send-mail-function)
(defvar message-sendmail-extra-arguments)
(defvar notmuch-fcc-dirs)
(defvar notmuch-mua-send-hook)
(defvar sendmail-program)
(defvar browse-url-browser-function)
(defvar browse-url-handlers)
(defvar shr-width)
(defvar shr-use-fonts)

;;;; The sending settings the package gives

(defconst gm/bagatelle-notmuch-send-test-settings
  '((mail-user-agent . notmuch-user-agent)
    (message-confirm-send . t)
    (message-send-mail-function . message-send-mail-with-sendmail)
    (message-sendmail-extra-arguments
     . ("send" "--quiet" "-t" "-C" "/opt/mail/you.gmail"))
    (notmuch-fcc-dirs . nil)
    (notmuch-mua-send-hook . (notmuch-mua-attachment-check))
    (sendmail-program . "gmi"))
  "The options for sending mail through lieer.
`gm/bagatelle-notmuch--sending-defaults' gives the same values for the
lieer directory /opt/mail/you.gmail (see the defaults tests in
bagatelle--notmuch-lieer-pandoc-openrouter-harness-test.el).")

(defvar gm/bagatelle-notmuch-send-test-prompts nil
  "Prompts of `y-or-n-p' during a test, newest first.")

(defmacro gm/bagatelle-notmuch-send-test-with-stub (spec &rest body)
  "Run BODY with the sending settings and a stub `sendmail-program'.
SPEC is (DIR SCRIPT [MESSAGES]).  DIR (nil if BODY doesn't need it) is
bound to the stub's temporary directory, where the stub writes its
arguments to `args' and its input to `stdin'.  SCRIPT is shell code the
stub runs after that (\"\" to exit 0 silently).  Notmuch indexes a
sandbox Maildir of MESSAGES (default: one message).  `y-or-n-p' answers
yes and pushes its prompt onto `gm/bagatelle-notmuch-send-test-prompts'."
  (declare (indent 1) (debug t))
  (let ((dir (or (nth 0 spec) (make-symbol "dir"))) (script (nth 1 spec))
        (messages (or (nth 2 spec) '(list (gm/bagatelle-notmuch-test-message))))
        (settings (make-symbol "settings"))
        (stub (make-symbol "stub")))
    `(let* ((,dir (file-name-as-directory (make-temp-file "mail-send-stub-" t)))
            (,settings gm/bagatelle-notmuch-send-test-settings)
            (,stub (expand-file-name "sendmail-stub" ,dir)))
       (with-temp-file ,stub
         (insert "#!/bin/sh\n"
                 "d=$(dirname \"$0\")\n"
                 "printf '%s\\n' \"$@\" > \"$d/args\"\n"
                 "cat > \"$d/stdin\"\n"
                 ,script "\n"))
       (set-file-modes ,stub #o700)
       (unwind-protect
           (cl-progv (mapcar #'car ,settings) (mapcar #'cdr ,settings)
             (let ((sendmail-program ,stub)
                   ;; gmi ignores -f; message.el takes it from here.
                   (user-mail-address "test@example.com")
                   (gm/bagatelle-notmuch-send-test-prompts nil))
               (cl-letf (((symbol-function 'y-or-n-p)
                          (lambda (prompt &rest _)
                            (push prompt gm/bagatelle-notmuch-send-test-prompts)
                            t)))
                 (gm/bagatelle-notmuch-test-with-notmuch ,messages
                   ,@body))))
         (delete-directory ,dir t)))))

(defun gm/bagatelle-notmuch-send-test-file (dir name)
  "Return the contents of the file NAME in DIR, or nil if there is none."
  (let ((file (expand-file-name name dir)))
    (when (file-exists-p file)
      (with-temp-buffer
        (insert-file-contents file)
        (buffer-string)))))

(defun gm/bagatelle-notmuch-send-test-compose-buffers ()
  "Return the live message-mode buffers."
  (seq-filter (lambda (b) (with-current-buffer b (derived-mode-p 'message-mode)))
              (buffer-list)))

(defun gm/bagatelle-notmuch-send-test-new-compose-buffer (fn)
  "Call FN; return the compose buffer it opened, or nil if none.
Signal an error if it opened more than one."
  (let ((before (gm/bagatelle-notmuch-send-test-compose-buffers)))
    (funcall fn)
    (let ((new (seq-difference (gm/bagatelle-notmuch-send-test-compose-buffers) before)))
      (when (cdr new) (error "Opened %d compose buffers" (length new)))
      (car new))))

(defun gm/bagatelle-notmuch-send-test-type (string)
  "Type STRING at point, character by character, as the keyboard would.
So auto-fill, if it is on, breaks long lines."
  (dolist (char (string-to-list string))
    (let ((last-command-event char))
      (call-interactively #'self-insert-command))))

(defconst gm/bagatelle-notmuch-send-test-paragraph
  (mapconcat (lambda (n) (format "word%d" n)) (number-sequence 1 60) " ")
  "A paragraph of about 400 characters, far past `fill-column'.")

;;;; 1. Stub sender

(ert-deftest gm/bagatelle-notmuch-send-goes-to-gmi-send ()
  "A new message goes to `gmi send -t -C <repo>', with its headers and
body on stdin, each paragraph on one line, no Fcc, after a confirm prompt."
  (gm/bagatelle-notmuch-send-test-with-stub (dir "")
    (notmuch-mua-mail "Bob Example <bob@example.com>" "Lunch")
    (message-goto-body)
    (gm/bagatelle-notmuch-send-test-type gm/bagatelle-notmuch-send-test-paragraph)
    (should-not (message-fetch-field "Fcc"))
    (let ((buffer (current-buffer)))
      (notmuch-mua-send-and-exit)
      ;; message.el renames a sent message's buffer (see the failure test).
      (should (string-prefix-p "*sent" (buffer-name buffer))))
    (should (equal (gm/bagatelle-notmuch-send-test-file dir "args")
                   (concat (string-join '("-oi" "send" "--quiet" "-t" "-C"
                                          "/opt/mail/you.gmail"
                                          "-f" "test@example.com" "-t")
                                        "\n")
                           "\n")))
    (let ((stdin (gm/bagatelle-notmuch-send-test-file dir "stdin")))
      (should (string-match-p "^From: Test User <test@example.com>$" stdin))
      (should (string-match-p "^To: Bob Example <bob@example.com>$" stdin))
      (should (string-match-p "^Subject: Lunch$" stdin))
      (should (string-search (concat "\n" gm/bagatelle-notmuch-send-test-paragraph "\n")
                             stdin))
      (should-not (string-match-p "^Fcc:" stdin)))
    (should (member "Send message? " gm/bagatelle-notmuch-send-test-prompts))))

;;;; 2. Loud failure

(ert-deftest gm/bagatelle-notmuch-send-failure-is-loud ()
  "Output from gmi, or a non-zero exit, makes the send signal an error."
  (dolist (script '("echo something went wrong" "exit 1"))
    (gm/bagatelle-notmuch-send-test-with-stub (nil script)
      (notmuch-mua-mail "bob@example.com" "Lunch")
      (message-goto-body)
      (insert "Hello.\n")
      (let ((buffer (current-buffer)))
        (should (string-match-p "\\`Sending\\.\\.\\.failed"
                                (cadr (should-error
                                       (notmuch-mua-send-and-exit)))))
        ;; The message is not marked sent, so nothing is lost.
        (should (buffer-live-p buffer))
        (should-not (string-prefix-p "*sent" (buffer-name buffer)))))))

;;;; 3. Compose buffer

(ert-deftest gm/bagatelle-notmuch-send-compose-buffer-wraps-on-screen-only ()
  "A compose buffer has auto-fill off, visual-line-mode and olivetti-mode on."
  (gm/bagatelle-notmuch-send-test-with-stub (nil "")
    (notmuch-mua-mail "bob@example.com" "Lunch")
    (should (derived-mode-p 'notmuch-message-mode))
    (should-not auto-fill-function)
    (should visual-line-mode)
    (should (eq (and (locate-library "olivetti") t)
                (bound-and-true-p olivetti-mode)))))

;;;; 4. Reply, stock quoting

(ert-deftest gm/bagatelle-notmuch-send-reply-quotes-plain ()
  "A reply to a plain message holds the quoted original."
  (gm/bagatelle-notmuch-send-test-with-stub (nil "" (gm/bagatelle-notmuch-test-fixture-thread))
    (gm/bagatelle-notmuch-test-no-network
      (require 'notmuch)
      (notmuch-mua-new-reply "id:a@example.com")
      (should (equal (message-fetch-field "To")
                     "Alice Example <alice@example.com>"))
      (should (equal (message-fetch-field "Subject") "Re: Lunch on Friday"))
      (should (string-search "> Shall we have lunch on Friday?"
                             (buffer-string))))))

(defconst gm/bagatelle-notmuch-send-test-long-sentence
  (mapconcat (lambda (n) (format "word%d" n)) (number-sequence 1 30) " ")
  "A sentence of about 200 characters.")

(ert-deftest gm/bagatelle-notmuch-send-reply-quotes-html-only-as-text ()
  "A reply to an HTML-only message quotes its readable text, as shr
renders it (notmuch's stock reply; the Markdown renderer of
bagatelle--notmuch-lieer-pandoc-openrouter.el is only for thread buffers).  No markup, no style, no script, no network.
shr fills paragraphs to the window width (at most `shr-max-width'; here
`shr-width' stands in for it), so a long paragraph is quoted as several
lines."
  (gm/bagatelle-notmuch-send-test-with-stub
      (nil "" (list (gm/bagatelle-notmuch-test-message
                      :message-id "news@example.com" :subject "Weekly News"
                      :content-type "text/html; charset=utf-8"
                      :body (concat
                             "<html><head><style>.x{color:red}</style>"
                             "<script>alert('x')</script></head><body>"
                             "<h1>Weekly News</h1>"
                             "<p>Hello <b>reader</b>, see "
                             "<a href=\"https://example.com/a\">our site</a>."
                             "</p><p>" gm/bagatelle-notmuch-send-test-long-sentence
                             "</p><img src=\"https://example.com/logo.png\""
                             " alt=\"Logo\"></body></html>\n"))))
    (gm/bagatelle-notmuch-test-no-network
      (require 'notmuch)
      (require 'shr)
      ;; In batch, shr's pixel measures put one word per line;
      ;; measure in characters, as a 72-column window would.
      (let ((shr-width 72) (shr-use-fonts nil))
        (notmuch-mua-new-reply "id:news@example.com"))
      (let ((body (buffer-substring-no-properties
                   (progn (message-goto-body) (point)) (point-max))))
        (should (string-match-p "^> Weekly News$" body))
        (should (string-match-p "^> Hello reader, see our site\\.$" body))
        (should (string-match-p "^> word1 word2 " body))
        (should-not (string-search gm/bagatelle-notmuch-send-test-long-sentence body))
        (should (string-match-p "^> .* word30$" body))
        (should-not (string-match-p "^>.*<" body))
        ;; The link keeps its text but loses its URL; an image
        ;; shows as its alt text.
        (should-not (string-search "example.com/a" body))
        (should (string-match-p "^> Logo$" body))
        (should-not (string-search "alert" body))
        (should-not (string-search "color:red" body))))))

;;;; 5. mailto

(defconst gm/bagatelle-notmuch-send-test-links
  (concat "[Write](mailto:carol@example.com) "
          "[Hostile](mailto:a@example.com?bcc=x@example.com&body=hi) "
          "[Attach](mailto:a@example.com?attach=%s) "
          "[Web](https://example.com/) "
          "[Bad](javascript:alert(1)) [Pic](cid:pixel) "
          "[Run](Downloads/setup.command)\n")
  "Markdown links of a message; %s is the path a link tries to attach.")

(defmacro gm/bagatelle-notmuch-send-test-with-links (spec &rest body)
  "Run BODY at the start of a buffer showing the test links.
The links are `gm/bagatelle-notmuch-send-test-links'.  SPEC is (DIR
OPENED): DIR is the stub directory of
`gm/bagatelle-notmuch-send-test-with-stub'; OPENED collects the URLs
that went to the web browser.  A file DIR/secret holds
\"secret-content\"; the Attach link names it."
  (declare (indent 1) (debug t))
  (let ((dir (car spec)) (opened (cadr spec)) (secret (make-symbol "secret")))
    `(gm/bagatelle-notmuch-send-test-with-stub (,dir "")
       (let* ((,opened nil)
              (,secret (expand-file-name "secret" ,dir))
              (browse-url-browser-function
               (lambda (url &rest _) (push url ,opened)))
              (browse-url-handlers nil))
         (write-region "secret-content\n" nil ,secret nil 'silent)
         (cl-letf (((symbol-function 'find-file)
                    (lambda (&rest _) (error "A file was opened"))))
           (gm/bagatelle-notmuch-test-no-network :keep-browse-url
             (with-temp-buffer
               (insert (gm/bagatelle-notmuch-pandoc-fontify-markdown
                        (format gm/bagatelle-notmuch-send-test-links ,secret)))
               ,@body)))))))

(defun gm/bagatelle-notmuch-send-test-follow (text)
  "Call `gm/bagatelle-notmuch-pandoc-follow-link' on the link TEXT here.
Return the compose buffer it opened, or nil."
  (gm/bagatelle-notmuch-send-test-new-compose-buffer
   (lambda ()
     (save-excursion
       (goto-char (point-min))
       (search-forward (concat "[" text "]"))
       (goto-char (1+ (match-beginning 0)))
       (gm/bagatelle-notmuch-pandoc-follow-link)))))

(ert-deftest gm/bagatelle-notmuch-send-mailto-opens-the-composer ()
  "A mailto link opens a notmuch compose buffer through `browse-url';
http and https still go to the browser; other schemes are errors."
  (gm/bagatelle-notmuch-send-test-with-links (dir opened)
    (with-current-buffer (gm/bagatelle-notmuch-send-test-follow "Write")
      (should (derived-mode-p 'notmuch-message-mode))
      (should (equal (message-fetch-field "To") "carol@example.com")))
    (should-not (gm/bagatelle-notmuch-send-test-follow "Web"))
    (should (equal opened '("https://example.com/")))
    (dolist (text '("Bad" "Pic" "Run"))
      (should-error (gm/bagatelle-notmuch-send-test-follow text) :type 'user-error))
    (should (equal opened '("https://example.com/")))
    (should-not (gm/bagatelle-notmuch-send-test-file dir "args"))))

(ert-deftest gm/bagatelle-notmuch-send-hostile-mailto-only-fills-the-buffer ()
  "A mailto with bcc and body fills the compose buffer and sends nothing."
  (gm/bagatelle-notmuch-send-test-with-links (dir opened)
    (with-current-buffer (gm/bagatelle-notmuch-send-test-follow "Hostile")
      (should (equal (message-fetch-field "To") "a@example.com"))
      (should (equal (message-fetch-field "Bcc") "x@example.com"))
      (message-goto-body)
      (should (looking-at-p "hi$")))
    (should-not (gm/bagatelle-notmuch-send-test-file dir "args"))
    (should-not gm/bagatelle-notmuch-send-test-prompts)
    (should-not opened)))

(ert-deftest gm/bagatelle-notmuch-send-mailto-attach-attaches-nothing ()
  "?attach=PATH becomes a plain Attach: header; sending it does not
attach or read the file (browse-url-mail has no attach handling)."
  (gm/bagatelle-notmuch-send-test-with-links (dir opened)
    (should-not opened)
    (with-current-buffer (gm/bagatelle-notmuch-send-test-follow "Attach")
      (should (equal (message-fetch-field "Attach")
                     (expand-file-name "secret" dir)))
      (notmuch-mua-send-and-exit))
    (let ((stdin (gm/bagatelle-notmuch-send-test-file dir "stdin")))
      (should stdin)
      (should-not (string-search "secret-content" stdin))
      (should-not (string-match-p "^Content-Disposition: attachment" stdin)))))

(ert-deftest gm/bagatelle-notmuch-send-mailto-mml-body-is-a-known-risk ()
  "Known risk, kept on purpose: a mailto body with an MML tag attaches.
A mailto body holding an MML tag attaches a local file when you send.
The tag shows in the compose buffer, and the confirm prompt comes
first.  If this test fails, stock Emacs changed: update README.md
\(\"Sending mail\")."
  (gm/bagatelle-notmuch-send-test-with-stub (dir "")
    (let ((secret (expand-file-name "secret" dir)))
      (write-region "secret-content\n" nil secret nil 'silent)
      (with-current-buffer
          (gm/bagatelle-notmuch-send-test-new-compose-buffer
           (lambda ()
             (gm/bagatelle-notmuch-test-no-network :keep-browse-url
               (browse-url (concat "mailto:a@example.com?body="
                                   (url-hexify-string
                                    (format "<#part filename=\"%s\" \
disposition=attachment><#/part>" secret)))))))
        (should (string-search "<#part" (buffer-string)))
        (notmuch-mua-send-and-exit))
      (let ((stdin (gm/bagatelle-notmuch-send-test-file dir "stdin")))
        (should (string-match-p
                 "^Content-Disposition: attachment; filename=secret$" stdin))
        (should (string-search (base64-encode-string "secret-content\n")
                               stdin))))))

;; message.el pipes the message to a shell command for an Fcc of
;; "|command".  notmuch replaces message.el's Fcc with `notmuch insert
;; --folder=FOLDER TAGS', so that pipe is never reached.
(ert-deftest gm/bagatelle-notmuch-send-mailto-fcc-runs-no-command ()
  "A mailto with ?fcc=|COMMAND runs nothing when you send.
notmuch tries `notmuch insert' into the sandbox database, fails, and
asks what to do (answered here with i, ignore); the message is sent."
  (gm/bagatelle-notmuch-send-test-with-stub (dir "")
    (let ((pwned (expand-file-name "pwned" dir))
          (asked nil))
      (cl-letf (((symbol-function 'read-char-choice)
                 (lambda (prompt &rest _) (setq asked prompt) ?i)))
        (with-current-buffer
            (gm/bagatelle-notmuch-send-test-new-compose-buffer
             (lambda ()
               (gm/bagatelle-notmuch-test-no-network :keep-browse-url
                 (browse-url (concat "mailto:a@example.com?fcc="
                                     (url-hexify-string
                                      (concat "|touch " pwned)))))))
          (should (equal (message-fetch-field "Fcc") (concat "|touch " pwned)))
          (notmuch-mua-send-and-exit)))
      (should (string-prefix-p "Insert failed" asked))
      (should (gm/bagatelle-notmuch-send-test-file dir "stdin"))
      (should-not (file-exists-p pwned)))))

;;;; 6. Address click

(ert-deftest gm/bagatelle-notmuch-send-address-click-opens-notmuch-composer ()
  "`goto-address-at-point' on a bare address in a thread composes with
notmuch (`mail-user-agent' is notmuch-user-agent)."
  (gm/bagatelle-notmuch-send-test-with-stub
      (nil "" (list (gm/bagatelle-notmuch-test-message
                      :message-id "addr@example.com"
                      :body "Write to dave@example.com about it.\n")))
    (gm/bagatelle-notmuch-test-no-network
      (notmuch-show (string-trim (gm/bagatelle-notmuch-test-notmuch
                                  "search" "--output=threads" "*")))
      (goto-char (point-min))
      (search-forward "dave@example.com")
      (goto-char (match-beginning 0))
      (with-current-buffer (gm/bagatelle-notmuch-send-test-new-compose-buffer
                            #'goto-address-at-point)
        (should (derived-mode-p 'notmuch-message-mode))
        (should (equal (message-fetch-field "To") "dave@example.com"))))))

;;;; 8. Send and archive

(defun gm/bagatelle-notmuch-send-test-ids (query)
  "Return the sorted message ids (no angle brackets) matching QUERY."
  (sort (split-string (gm/bagatelle-notmuch-test-notmuch "search" "--output=messages"
                                            "--exclude=false" query)
                      "\n" t)
        #'string<))

(defun gm/bagatelle-notmuch-send-test-two-threads ()
  "Return the three-message lunch thread plus an unrelated thread.
notmuch tags them all inbox."
  (append (gm/bagatelle-notmuch-test-fixture-thread)
          (list (gm/bagatelle-notmuch-test-message :message-id "other@example.com"
                                      :subject "Something else"))))

(defun gm/bagatelle-notmuch-send-test-reply-with-key (key)
  "Reply to b@example.com, write a line, and press KEY to send.
KEY runs whatever command the compose buffer binds to it."
  (gm/bagatelle-notmuch-test-no-network
    (require 'notmuch)
    (notmuch-mua-new-reply "id:b@example.com")
    (insert "Noon it is.\n")
    (call-interactively (keymap-lookup nil key))))

(ert-deftest gm/bagatelle-notmuch-send-default-key-archives-the-thread ()
  "C-c C-c sends and removes inbox from every message of the thread
replied to; another thread keeps inbox; the answered message gets
replied."
  (gm/bagatelle-notmuch-send-test-with-stub (dir "" (gm/bagatelle-notmuch-send-test-two-threads))
    (gm/bagatelle-notmuch-send-test-reply-with-key "C-c C-c")
    (should (gm/bagatelle-notmuch-send-test-file dir "stdin"))
    (should (equal (gm/bagatelle-notmuch-send-test-ids "tag:inbox")
                   '("id:other@example.com")))
    (should (equal (gm/bagatelle-notmuch-send-test-ids "tag:replied")
                   '("id:b@example.com")))))

(ert-deftest gm/bagatelle-notmuch-send-plain-key-keeps-the-inbox ()
  "C-c C-S-c only sends: the thread keeps inbox; the answered message
gets replied."
  (gm/bagatelle-notmuch-send-test-with-stub (dir "" (gm/bagatelle-notmuch-send-test-two-threads))
    (gm/bagatelle-notmuch-send-test-reply-with-key "C-c C-S-c")
    (should (gm/bagatelle-notmuch-send-test-file dir "stdin"))
    (should (equal (gm/bagatelle-notmuch-send-test-ids "tag:inbox")
                   '("id:a@example.com" "id:b@example.com"
                     "id:c@example.com" "id:other@example.com")))
    (should (equal (gm/bagatelle-notmuch-send-test-ids "tag:replied")
                   '("id:b@example.com")))))

(ert-deftest gm/bagatelle-notmuch-send-and-archive-new-message-only-sends ()
  "A new message (no In-Reply-To) is sent; no tag changes."
  (gm/bagatelle-notmuch-send-test-with-stub (dir "" (gm/bagatelle-notmuch-send-test-two-threads))
    (let ((before (gm/bagatelle-notmuch-test-notmuch "dump")))
      (notmuch-mua-mail "bob@example.com" "Lunch")
      (message-goto-body)
      (insert "Hello.\n")
      (gm/bagatelle-notmuch-send-and-archive)
      (should (gm/bagatelle-notmuch-send-test-file dir "stdin"))
      (should (equal (gm/bagatelle-notmuch-test-notmuch "dump") before)))))

(ert-deftest gm/bagatelle-notmuch-send-and-archive-failure-archives-nothing ()
  "If gmi fails, the send signals an error and the thread keeps inbox."
  (gm/bagatelle-notmuch-send-test-with-stub (nil "exit 1" (gm/bagatelle-notmuch-send-test-two-threads))
    (should (string-match-p "\\`Sending\\.\\.\\.failed"
                            (cadr (should-error
                                   (gm/bagatelle-notmuch-send-test-reply-with-key
                                    "C-c C-c")))))
    (should (equal (length (gm/bagatelle-notmuch-send-test-ids "tag:inbox")) 4))))

;;; bagatelle--notmuch-lieer-pandoc-openrouter-send-test.el ends here
