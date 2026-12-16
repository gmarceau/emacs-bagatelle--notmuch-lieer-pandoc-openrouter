;;; bagatelle--notmuch-lieer-pandoc-openrouter-pandoc-test.el --- Tests for bagatelle--notmuch-lieer-pandoc-openrouter-pandoc.el, HTML mail as Markdown  -*- lexical-binding: t -*-

;; Run: emacs -Q --batch -l test/bagatelle--notmuch-lieer-pandoc-openrouter-pandoc-test.el -f ert-run-tests-batch-and-exit
;; Loads bagatelle--notmuch-lieer-pandoc-openrouter-pandoc.el alone, not the main file.
;; Only synthetic messages, in a temporary Maildir (see bagatelle--notmuch-lieer-pandoc-openrouter-test-harness.el).
;; Tests that run pandoc are skipped when pandoc isn't installed.

;;; Code:

(require 'ert)
(require 'cl-lib)
(eval-and-compile
  (load (expand-file-name "bagatelle--notmuch-lieer-pandoc-openrouter-test-harness"
                          (file-name-directory (or (bound-and-true-p byte-compile-current-file)
                                                   load-file-name
                                                   buffer-file-name))))
  ;; Only this part, not the main file: it must work alone.
  (require 'bagatelle--notmuch-lieer-pandoc-openrouter-pandoc)
  (gm/bagatelle-notmuch-test-use-markdown-mode))

(declare-function notmuch-show "notmuch-show")
(declare-function notmuch-show-handlers-for "notmuch-show")
(defvar mm-text-html-renderer)
(defvar notmuch-multipart/alternative-discouraged)
(defvar notmuch-show-insert-header-p-function)
(defvar markdown-mode-mouse-map)
(declare-function notmuch-show-buttonise-links "notmuch-show")

;;;; Helpers

(defun gm/bagatelle-notmuch-pandoc-test-thread-of (id)
  "Return the thread id of the message ID in the current sandbox."
  (string-trim (gm/bagatelle-notmuch-test-notmuch "search" "--output=threads"
                                     (concat "id:" id))))

(defun gm/bagatelle-notmuch-pandoc-test-show-text (id)
  "Open the thread of message ID; return the buffer's text."
  (require 'notmuch)
  (notmuch-show (gm/bagatelle-notmuch-pandoc-test-thread-of id))
  (buffer-substring-no-properties (point-min) (point-max)))

(defun gm/bagatelle-notmuch-pandoc-test-body (text)
  "Return the part of TEXT after the message headers (its first blank line)."
  (substring text (+ (string-search "\n\n" text) 2)))

(defun gm/bagatelle-notmuch-pandoc-test-show-only ()
  "Open the only thread in the current sandbox; return the text after
its headers."
  (require 'notmuch)
  (notmuch-show (string-trim (gm/bagatelle-notmuch-test-notmuch "search" "--output=threads"
                                                   "*")))
  (gm/bagatelle-notmuch-pandoc-test-body (buffer-substring-no-properties (point-min) (point-max))))

(defun gm/bagatelle-notmuch-pandoc-test-eml (name)
  "Return the fixture eml/NAME as a message.
For `gm/bagatelle-notmuch-test-with-notmuch'."
  (cons 'file (expand-file-name (concat "eml/" name) gm/bagatelle-notmuch-test-directory)))

(defconst gm/bagatelle-notmuch-pandoc-test-newsletter-html
  (concat
   "<html><head><style>.x{color:red}</style>"
   "<script>alert('x')</script></head><body>"
   "<table role=\"presentation\" width=\"600\"><tr><td>"
   "<table><tr><td><h1>Weekly News</h1></td></tr><tr><td>"
   "<p>Hello <b>reader</b>, see <a href=\"https://example.com/a\">our site</a>"
   " and <a href=\"https://example.com/b\">another</a>.</p>"
   "<img src=\"https://example.com/logo.png\" alt=\"Logo\">"
   "<p>Again <a href=\"https://example.com/a\">our site</a>.</p>"
   "</td><td>Side column</td></tr></table></td></tr></table>"
   "</body></html>\n")
  "A layout-table newsletter with an image and three links, two the same.")

(defun gm/bagatelle-notmuch-pandoc-test-html-message (id html)
  "Return an HTML-only message with Message-ID ID and body HTML."
  (gm/bagatelle-notmuch-test-message :message-id id :subject "Weekly News"
                        :content-type "text/html; charset=utf-8"
                        :body html))

(defun gm/bagatelle-notmuch-pandoc-test-alternative-message (id)
  "Return a multipart/alternative message ID: plain and HTML parts."
  (gm/bagatelle-notmuch-test-message
   :message-id id :subject "Both parts"
   :content-type "multipart/alternative; boundary=\"b1\""
   :body (concat "--b1\nContent-Type: text/plain; charset=utf-8\n\n"
                 "Plain version.\n"
                 "--b1\nContent-Type: text/html; charset=utf-8\n\n"
                 "<p>HTML <b>version</b>.</p>\n"
                 "--b1--\n")))

;;;; Sentinel

(ert-deftest gm/bagatelle-notmuch-pandoc-stock-html-handler-exists ()
  "notmuch still has the text/html handler that bagatelle--notmuch-lieer-pandoc-openrouter-pandoc.el relies on.
If this fails, notmuch.el changed how it shows HTML: bagatelle--notmuch-lieer-pandoc-openrouter-pandoc.el's
`mm-text-html-renderer' route must be re-checked."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (require 'notmuch)
  (should (fboundp 'notmuch-show-insert-part-text/html))
  (should (fboundp 'notmuch-mm-display-part-inline))
  (should (member 'notmuch-show-insert-part-text/html
                  (notmuch-show-handlers-for "text/html")))
  (should (boundp 'notmuch-multipart/alternative-discouraged)))

;;;; Loading

(ert-deftest gm/bagatelle-notmuch-pandoc-loads-alone ()
  "bagatelle--notmuch-lieer-pandoc-openrouter-pandoc.el loads alone in emacs -Q.
It sets up its hook and loads neither notmuch, markdown-mode, mm, nor
the other files of the package."
  (should (equal (gm/bagatelle-notmuch-test-require-alone
                  'bagatelle--notmuch-lieer-pandoc-openrouter-pandoc
                  '(list (featurep 'bagatelle--notmuch-lieer-pandoc-openrouter)
                         (featurep 'bagatelle--notmuch-lieer-pandoc-openrouter-by-sender)
                         (featurep 'notmuch)
                         (featurep 'markdown-mode)
                         (featurep 'mm-decode)
                         (and (memq 'gm/bagatelle-notmuch-pandoc--show-setup
                                    (bound-and-true-p notmuch-show-mode-hook))
                              t)
                         (file-exists-p gm/bagatelle-notmuch-pandoc--filter)))
                 '(nil nil nil nil nil t t))))

;;;; Wiring

(ert-deftest gm/bagatelle-notmuch-pandoc-renderer-is-buffer-local ()
  "The renderer is set only in notmuch-show buffers, not globally."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (gm/bagatelle-notmuch-test-with-notmuch (gm/bagatelle-notmuch-test-fixture-thread)
    (require 'notmuch)
    (let ((global (default-value 'mm-text-html-renderer)))
      (gm/bagatelle-notmuch-pandoc-test-show-text "a@example.com")
      (should (eq mm-text-html-renderer #'gm/bagatelle-notmuch-pandoc-render-html-part))
      (should (local-variable-p 'mm-text-html-renderer))
      (should (eq (default-value 'mm-text-html-renderer) global))
      (should-not (eq global #'gm/bagatelle-notmuch-pandoc-render-html-part)))))

(ert-deftest gm/bagatelle-notmuch-pandoc-html-only-message-shows-markdown ()
  "An HTML-only message shows as Markdown: flat tables, inline links."
  (skip-unless (executable-find "pandoc"))
  (gm/bagatelle-notmuch-test-no-network
    (gm/bagatelle-notmuch-test-with-notmuch
        (list (gm/bagatelle-notmuch-pandoc-test-html-message "news@example.com"
                                         gm/bagatelle-notmuch-pandoc-test-newsletter-html))
      (let ((text (gm/bagatelle-notmuch-pandoc-test-body
                   (gm/bagatelle-notmuch-pandoc-test-show-text "news@example.com"))))
        (should (string-search "Weekly News" text))
        (should (string-search "Hello **reader**, see [our site](https://example.com/a) and [another](https://example.com/b)."
                               text))
        (should (string-search "Again [our site](https://example.com/a)." text))
        (should (string-search "Side column" text))
        (should (string-search "![Logo](https://example.com/logo.png)" text))
        (should-not (string-search "alert" text))
        (should-not (string-search "<" text))
        (should-not (string-search "|" text))))))

(ert-deftest gm/bagatelle-notmuch-pandoc-converter-receives-and-inserts ()
  "The converter gets the decoded HTML; its Markdown is inserted."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (let ((seen nil))
    (cl-letf (((symbol-function 'gm/bagatelle-notmuch-pandoc-html-to-markdown)
               (lambda (html) (push html seen) "Converted *text*\n")))
      (gm/bagatelle-notmuch-test-no-network
        (gm/bagatelle-notmuch-test-with-notmuch
            (list (gm/bagatelle-notmuch-pandoc-test-html-message "s@example.com"
                                             "<p>Café ✓</p>\n"))
          (let ((text (gm/bagatelle-notmuch-pandoc-test-show-text "s@example.com")))
            (should (equal seen '("<p>Café ✓</p>\n")))
            (should (string-search "Converted *text*" text))))))))

(ert-deftest gm/bagatelle-notmuch-pandoc-windows-1252-quoted-printable ()
  "A windows-1252 quoted-printable HTML part reaches the converter decoded."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (let ((seen nil))
    (cl-letf (((symbol-function 'gm/bagatelle-notmuch-pandoc-html-to-markdown)
               (lambda (html) (push html seen) "ok\n")))
      (gm/bagatelle-notmuch-test-no-network
        (gm/bagatelle-notmuch-test-with-notmuch
            (list (cons 'file (expand-file-name "eml/html-windows-1252-qp.eml"
                                                gm/bagatelle-notmuch-test-directory)))
          (gm/bagatelle-notmuch-pandoc-test-show-text "cp1252@example.com")
          (should (= (length seen) 1))
          (should (string-search "<h1>Café menu</h1>" (car seen)))
          (should (string-search "Espresso € 2 – “fresh” daily. <a href=\"https://example.com/menu\">"
                                 (car seen))))))))

(ert-deftest gm/bagatelle-notmuch-pandoc-alternative-hides-html-by-default ()
  "With notmuch's stock rule, a plain+HTML message shows the plain part
and its HTML part is not converted when the thread opens."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (let ((calls 0))
    (cl-letf (((symbol-function 'gm/bagatelle-notmuch-pandoc-html-to-markdown)
               (lambda (_html) (cl-incf calls) "Converted HTML\n")))
      (gm/bagatelle-notmuch-test-no-network
        (gm/bagatelle-notmuch-test-with-notmuch (list (gm/bagatelle-notmuch-pandoc-test-alternative-message
                                          "alt@example.com"))
          (let ((text (gm/bagatelle-notmuch-pandoc-test-show-text "alt@example.com")))
            (should (string-search "Plain version." text))
            (should-not (string-search "Converted HTML" text))
            (should (= calls 0))))))))

(ert-deftest gm/bagatelle-notmuch-pandoc-discouraged-setting-chooses-the-part ()
  "notmuch's discouraged-types setting decides which alternative is shown."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (let* ((msgs nil)
         (notmuch-multipart/alternative-discouraged
          (lambda (msg) (push msg msgs) '("text/plain"))))
    (cl-letf (((symbol-function 'gm/bagatelle-notmuch-pandoc-html-to-markdown)
               (lambda (_html) "Converted HTML\n")))
      (gm/bagatelle-notmuch-test-no-network
        (gm/bagatelle-notmuch-test-with-notmuch (list (gm/bagatelle-notmuch-pandoc-test-alternative-message
                                          "alt@example.com"))
          (let ((text (gm/bagatelle-notmuch-pandoc-test-show-text "alt@example.com")))
            (should (string-search "Converted HTML" text))
            (should-not (string-search "Plain version." text))
            (should (equal (plist-get (car msgs) :id) "alt@example.com"))))))))

(ert-deftest gm/bagatelle-notmuch-pandoc-conversion-failure-shows-the-error ()
  "When the converter fails, notmuch shows its error and fetches nothing."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (cl-letf (((symbol-function 'gm/bagatelle-notmuch-pandoc-html-to-markdown)
             (lambda (_html) (error "pandoc failed with exit status 1"))))
    (gm/bagatelle-notmuch-test-no-network
      (gm/bagatelle-notmuch-test-with-notmuch
          (list (gm/bagatelle-notmuch-pandoc-test-html-message
                 "f@example.com"
                 (concat "<p>Secret</p>"
                         "<img src=\"https://example.com/t.gif\" alt=\"T\">\n")))
        (let ((text (gm/bagatelle-notmuch-pandoc-test-show-text "f@example.com")))
          (should (string-search "pandoc failed with exit status 1" text))
          (should-not (string-search "Secret" text))
          (should-not (string-search "t.gif" text)))))))

(ert-deftest gm/bagatelle-notmuch-pandoc-gmail-line-breaks-leave-no-backslashes ()
  "Gmail's <br> and <div><br></div> give clean Markdown, without backslashes."
  (skip-unless (executable-find "pandoc"))
  (should (equal (gm/bagatelle-notmuch-pandoc-html-to-markdown
                  (concat "<div dir=\"ltr\">First line.<br><div><br></div>"
                          "<div><a href=\"https://example.com/x\">"
                          "https://example.com/x</a><br></div>"
                          "<div><br></div>-- <br><div>Name</div>"
                          "<div>One<br>Two</div></div>"))
                 (concat "First line.\n\nhttps://example.com/x\n\n--\n\n"
                         "Name\n\nOne  \nTwo\n"))))

(ert-deftest gm/bagatelle-notmuch-pandoc-link-to-itself-is-bare ()
  "A link whose text is its own address shows as the bare address,
unescaped; other links stay [text](URL)."
  (skip-unless (executable-find "pandoc"))
  (should (equal (gm/bagatelle-notmuch-pandoc-html-to-markdown
                  (concat "<p><a href=\"https://example.com/x_y?a=1&amp;b=2\">"
                          "https://example.com/x_y?a=1&amp;b=2</a> "
                          "<a href=\"mailto:a@example.com\">a@example.com</a> "
                          "<a href=\"https://example.com\">site</a></p>"))
                 (concat "https://example.com/x_y?a=1&b=2 a@example.com "
                         "[site](https://example.com)\n"))))

(ert-deftest gm/bagatelle-notmuch-pandoc-iframe-is-dropped-not-fetched ()
  "An <iframe> (a tracking frame) is dropped: pandoc doesn't try to fetch
it, so there is no warning and no error."
  (skip-unless (executable-find "pandoc"))
  (should (equal (gm/bagatelle-notmuch-pandoc-html-to-markdown
                  (concat "<p>Before</p>"
                          "<iframe src=\"http://example.com/st?x=1\"></iframe>"
                          "<p>After</p>"))
                 "Before\n\nAfter\n")))

(ert-deftest gm/bagatelle-notmuch-pandoc-warning-signals ()
  "Input pandoc warns about (bytes that aren't UTF-8) is an error with
pandoc's message, not a guess."
  (skip-unless (executable-find "pandoc"))
  (let ((err (should-error (gm/bagatelle-notmuch-pandoc-html-to-markdown
                            (string-to-multibyte "<p>Caf\351</p>")))))
    (should (string-search "not UTF-8" (cadr err)))))

(ert-deftest gm/bagatelle-notmuch-pandoc-unknown-charset-signals ()
  "An HTML part with a charset Emacs doesn't know is an error."
  (require 'mm-decode)
  (with-temp-buffer
    (insert "<p>x</p>")
    (should-error (gm/bagatelle-notmuch-pandoc--html-part-string
                   (mm-make-handle (current-buffer)
                                   '("text/html" (charset . "no-such-charset")))))))

(ert-deftest gm/bagatelle-notmuch-pandoc-missing-signals ()
  "The converter signals an error when pandoc is missing."
  (let ((exec-path nil))
    (should-error (gm/bagatelle-notmuch-pandoc-html-to-markdown "<p>x</p>"))))

;;;; Always the HTML, no alternative buttons, quote folding

;; The main file gives notmuch-multipart/alternative-discouraged the
;; default ("text/plain"); this part alone does not, so the tests
;; let-bind it.

(defun gm/bagatelle-notmuch-pandoc-test-stub-markdown (html)
  "Stand-in converter: mark HTML as converted."
  (concat "Converted: " html))

(ert-deftest gm/bagatelle-notmuch-pandoc-alternative-shows-only-the-html ()
  "A plain+HTML message shows the HTML, no plain text, no part buttons."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (let ((notmuch-multipart/alternative-discouraged '("text/plain")))
    (cl-letf (((symbol-function 'gm/bagatelle-notmuch-pandoc-html-to-markdown)
               #'gm/bagatelle-notmuch-pandoc-test-stub-markdown))
      (gm/bagatelle-notmuch-test-no-network
        (gm/bagatelle-notmuch-test-with-notmuch (list (gm/bagatelle-notmuch-pandoc-test-eml
                                          "alternative-plain-html.eml"))
          (should (equal (gm/bagatelle-notmuch-pandoc-test-show-only)
                         "Converted: <p>HTML <b>version</b>.</p>\n")))))))

(ert-deftest gm/bagatelle-notmuch-pandoc-plain-only-shows-the-text ()
  "A plain-only message shows its text, without a button."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (let ((notmuch-multipart/alternative-discouraged '("text/plain")))
    (gm/bagatelle-notmuch-test-no-network
      (gm/bagatelle-notmuch-test-with-notmuch (list (gm/bagatelle-notmuch-pandoc-test-eml "plain-only.eml"))
        (should (equal (gm/bagatelle-notmuch-pandoc-test-show-only)
                       "Only a plain part here.\n"))))))

(ert-deftest gm/bagatelle-notmuch-pandoc-html-only-has-no-button ()
  "An HTML-only message shows its Markdown, without a button."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (let ((notmuch-multipart/alternative-discouraged '("text/plain")))
    (cl-letf (((symbol-function 'gm/bagatelle-notmuch-pandoc-html-to-markdown)
               (lambda (_html) "Converted HTML\n")))
      (gm/bagatelle-notmuch-test-no-network
        (gm/bagatelle-notmuch-test-with-notmuch (list (gm/bagatelle-notmuch-pandoc-test-eml
                                          "html-windows-1252-qp.eml"))
          (should (equal (gm/bagatelle-notmuch-pandoc-test-show-only)
                         "Converted HTML\n")))))))

(ert-deftest gm/bagatelle-notmuch-pandoc-alternative-with-related-shows-the-html ()
  "multipart/related (HTML + inline image) is chosen over text/plain.
The image keeps its hidden button and is never shown."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (let ((notmuch-multipart/alternative-discouraged '("text/plain")))
    (cl-letf (((symbol-function 'gm/bagatelle-notmuch-pandoc-html-to-markdown)
               (lambda (_html) "Converted HTML\n")))
      (gm/bagatelle-notmuch-test-no-network
        (gm/bagatelle-notmuch-test-with-notmuch (list (gm/bagatelle-notmuch-pandoc-test-eml
                                          "alternative-related.eml"))
          (should (equal (gm/bagatelle-notmuch-pandoc-test-show-only)
                         "Converted HTML\n[ image/png (hidden) ]\n")))))))

(ert-deftest gm/bagatelle-notmuch-pandoc-attachments-keep-their-buttons ()
  "Attachments keep a button, a text/plain one too; the alternative has none."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (let ((notmuch-multipart/alternative-discouraged '("text/plain")))
    (cl-letf (((symbol-function 'gm/bagatelle-notmuch-pandoc-html-to-markdown)
               (lambda (_html) "Converted HTML\n")))
      (gm/bagatelle-notmuch-test-no-network
        (gm/bagatelle-notmuch-test-with-notmuch (list (gm/bagatelle-notmuch-pandoc-test-eml "attachment.eml"))
          (should (equal (gm/bagatelle-notmuch-pandoc-test-show-only)
                         (concat "Converted HTML\n"
                                 "[ report.pdf: application/pdf ]\n"
                                 "[ notes.txt: text/plain ]\n"
                                 "Some notes.\n"))))))))

(ert-deftest gm/bagatelle-notmuch-pandoc-gmail-quote-is-folded ()
  "Gmail's quoted reply comes out of pandoc as > lines and is folded:
the first lines show, the middle is hidden behind a citation button."
  (skip-unless (executable-find "pandoc"))
  (let ((notmuch-multipart/alternative-discouraged '("text/plain")))
    (gm/bagatelle-notmuch-test-no-network
      (gm/bagatelle-notmuch-test-with-notmuch (list (gm/bagatelle-notmuch-pandoc-test-eml
                                        "gmail-quoted-reply.eml"))
        (let ((text (gm/bagatelle-notmuch-pandoc-test-show-only)))
          (should (string-prefix-p "Sounds good, see you then.\n" text))
          (should-not (string-search "> Line one of the quote.\n> Line two."
                                     text))
          (should (string-search "more citation lines" text))
          (goto-char (point-min))
          (search-forward "> Line one of the quote.")
          (should-not (invisible-p (match-beginning 0)))
          (search-forward "> Line four.")
          (should (invisible-p (match-beginning 0)))
          (search-forward "> Line eight.")
          (should-not (invisible-p (match-beginning 0))))))))

(ert-deftest gm/bagatelle-notmuch-pandoc-part-button-rule-is-buffer-local ()
  "The button rule is set only in notmuch-show buffers."
  (skip-unless gm/bagatelle-notmuch-test-notmuch-lisp-directory)
  (gm/bagatelle-notmuch-test-with-notmuch (list (gm/bagatelle-notmuch-pandoc-test-eml "plain-only.eml"))
    (gm/bagatelle-notmuch-pandoc-test-show-only)
    (should (eq notmuch-show-insert-header-p-function #'gm/bagatelle-notmuch-pandoc--part-button-p))
    (should (eq (default-value 'notmuch-show-insert-header-p-function)
                'notmuch-show-insert-header-p))))

;;;; Markdown styling and safe links

(defconst gm/bagatelle-notmuch-pandoc-test-styled-markdown
  (concat
   "# Weekly Notes\n\n"
   "Hello **reader**, *please* run `make test` and "
   "[Continue reading](https://example.com/story?a=1#x).\n\n"
   "- First item\n- Second item\n\n&nbsp;\n\n"
   "    line one\n    line two\n\n"
   "[Pat Columnist](http://example.com/columnist)\n\n"
   "[Pat Columnist](http://example.com/columnist \"More Articles\")\n\n"
   "![Logo](https://example.com/logo.png) ![](cid:pixel)\n\n"
   "[Bad link](javascript:alert(1)) [Write to Carol](mailto:carol@example.com)"
   " https://example.com/bare\n\n"
   "> Quoted line.\n")
  "What pandoc writes for eml/markdown-styled-reply.eml.")

(defun gm/bagatelle-notmuch-pandoc-test-visible (string)
  "Return STRING as it shows: invisible text dropped, display strings
in place of the text they cover."
  (let ((pos 0) (out ""))
    (while (< pos (length string))
      (let ((next (or (next-property-change pos string) (length string)))
            (display (get-text-property pos 'display string)))
        (unless (get-text-property pos 'invisible string)
          (setq out (concat out (if (stringp display)
                                    display
                                  (substring-no-properties string pos next)))))
        (setq pos next)))
    out))

(defun gm/bagatelle-notmuch-pandoc-test-pos (string text)
  "Return the position of TEXT in STRING; fail if it isn't there."
  (or (string-search text string) (error "%S not found" text)))

(defun gm/bagatelle-notmuch-pandoc-test-has-face (face string pos)
  "Non-nil when FACE is, or is in, the face of STRING at POS."
  (let ((value (get-text-property pos 'face string)))
    (if (listp value) (memq face value) (eq face value))))

(defmacro gm/bagatelle-notmuch-pandoc-test-recording-browse (var &rest body)
  "Run BODY with no network and `browse-url' pushing its URL onto VAR."
  (declare (indent 1) (debug t))
  `(gm/bagatelle-notmuch-test-no-network
     (cl-letf (((symbol-function 'browse-url)
                (lambda (url &rest _) (push url ,var))))
       ,@body)))

(ert-deftest gm/bagatelle-notmuch-pandoc-fontify-styles-like-markdown-view-mode ()
  "Headings, emphasis, code, lists, quotes are styled; markup is hidden."
  (cl-letf (((symbol-function 'create-image)
             (lambda (&rest _) (error "An image was created"))))
    (gm/bagatelle-notmuch-test-no-network
      (let ((s (gm/bagatelle-notmuch-pandoc-fontify-markdown gm/bagatelle-notmuch-pandoc-test-styled-markdown)))
        (should (gm/bagatelle-notmuch-pandoc-test-has-face 'markdown-header-face-1 s
                                       (gm/bagatelle-notmuch-pandoc-test-pos s "Weekly Notes")))
        (should (gm/bagatelle-notmuch-pandoc-test-has-face 'markdown-bold-face s
                                       (gm/bagatelle-notmuch-pandoc-test-pos s "reader")))
        (should (gm/bagatelle-notmuch-pandoc-test-has-face 'markdown-italic-face s
                                       (gm/bagatelle-notmuch-pandoc-test-pos s "please")))
        (should (gm/bagatelle-notmuch-pandoc-test-has-face 'markdown-inline-code-face s
                                       (gm/bagatelle-notmuch-pandoc-test-pos s "make test")))
        (should (gm/bagatelle-notmuch-pandoc-test-has-face 'markdown-pre-face s
                                       (gm/bagatelle-notmuch-pandoc-test-pos s "line one")))
        (should (gm/bagatelle-notmuch-pandoc-test-has-face 'markdown-blockquote-face s
                                       (gm/bagatelle-notmuch-pandoc-test-pos s "Quoted line.")))
        (should (get-text-property (gm/bagatelle-notmuch-pandoc-test-pos s "- First") 'display s))
        (let ((visible (gm/bagatelle-notmuch-pandoc-test-visible s)))
          (should (string-prefix-p "Weekly Notes\n" visible))
          (should (string-search
                   "Hello reader, please run make test and Continue reading.\n"
                   visible))
          (should (string-search
                   (concat "Pat Columnist\n\nPat Columnist\n\nLogo \n\n"
                           "Bad link Write to Carol https://example.com/bare\n")
                   visible))
          (should-not (string-search "cid:" visible))
          (should-not (string-search "](" visible)))))))

(ert-deftest gm/bagatelle-notmuch-pandoc-fontify-link-properties ()
  "A link's text has markdown-mode's link properties, with RET added;
its markup and URL stay in the text, hidden."
  (let* ((s (gm/bagatelle-notmuch-pandoc-fontify-markdown gm/bagatelle-notmuch-pandoc-test-styled-markdown))
         (pos (gm/bagatelle-notmuch-pandoc-test-pos s "Continue reading")))
    (should (eq (get-text-property pos 'keymap s) gm/bagatelle-notmuch-pandoc-link-map))
    (should (eq (keymap-parent gm/bagatelle-notmuch-pandoc-link-map) markdown-mode-mouse-map))
    (should (eq (keymap-lookup gm/bagatelle-notmuch-pandoc-link-map "RET") #'gm/bagatelle-notmuch-pandoc-follow-link))
    (should (get-text-property pos 'help-echo s))
    (should (get-text-property pos 'mouse-face s))
    (should (eq (get-text-property (gm/bagatelle-notmuch-pandoc-test-pos s "https://example.com/story")
                                   'invisible s)
                'markdown-markup))
    (should-not (get-text-property pos 'fontified s))))

(ert-deftest gm/bagatelle-notmuch-pandoc-hidden-url-gets-no-underline ()
  "notmuch's goto-address finds no URL hidden behind a link's text, so it
doesn't underline the spaces around the link."
  (skip-unless (executable-find "pandoc"))
  (gm/bagatelle-notmuch-test-no-network
    (gm/bagatelle-notmuch-test-with-notmuch
        (list (gm/bagatelle-notmuch-pandoc-test-html-message
               "u@example.com"
               "<p>and <a href=\"https://e.example/x\">including the team</a> - do</p>\n"))
      (gm/bagatelle-notmuch-pandoc-test-show-text "u@example.com")
      (goto-char (point-min))
      (search-forward "including the team")
      (notmuch-show-buttonise-links (line-beginning-position)
                                    (line-end-position))
      (should-not (seq-some (lambda (ov) (overlay-get ov 'goto-address))
                            (overlays-in (line-beginning-position)
                                         (line-end-position)))))))

(ert-deftest gm/bagatelle-notmuch-pandoc-linked-image-label ()
  "A linked image becomes a link labelled alt, else title, else image,
even when the label has ] ) or \" in it."
  (skip-unless (executable-find "pandoc"))
  (dolist (case '(("<img src=\"cid:x\" alt=\"Alt\" title=\"T\">" "[Alt]")
                  ("<img src=\"cid:x\" title=\"Pat Columnist\">" "[Pat Columnist]")
                  ("<img src=\"https://e.example/i.png\">" "[image]")
                  ("<img src=\"cid:x\" alt=\"a ] b ) c &quot;d&quot;\">"
                   "[a \\] b ) c \"d\"]")))
    (should (equal (gm/bagatelle-notmuch-pandoc-html-to-markdown
                    (concat "<p><a href=\"https://e.example/a\">" (car case)
                            "</a></p>"))
                   (concat (cadr case) "(https://e.example/a)\n")))))

(ert-deftest gm/bagatelle-notmuch-pandoc-follow-link-only-safe-schemes ()
  "RET opens http, https and mailto links through `browse-url'; anything
else (javascript:, a relative link) is an error, never a local file."
  (let ((opened nil))
    (gm/bagatelle-notmuch-pandoc-test-recording-browse opened
      (cl-letf (((symbol-function 'find-file)
                 (lambda (&rest _) (error "A file was opened"))))
        (with-temp-buffer
          (insert (gm/bagatelle-notmuch-pandoc-fontify-markdown
                   (concat gm/bagatelle-notmuch-pandoc-test-styled-markdown
                           "\n[Run me](Downloads/setup.command)\n"
                           "\n[No slashes](http:/Applications/Calculator.app)\n")))
          (add-to-invisibility-spec 'markdown-markup)
          (goto-char (point-min))
          (search-forward "Continue reading")
          (goto-char (match-beginning 0))
          (should (eq (key-binding (kbd "RET")) #'gm/bagatelle-notmuch-pandoc-follow-link))
          (call-interactively (key-binding (kbd "RET")))
          (should (equal opened '("https://example.com/story?a=1#x")))
          (setq opened nil)
          (goto-char (point-min))
          (search-forward "Write to Carol")
          (goto-char (match-beginning 0))
          (call-interactively (key-binding (kbd "RET")))
          (should (equal opened '("mailto:carol@example.com")))
          (setq opened nil)
          (dolist (text '("Bad link" "Run me" "No slashes"))
            (goto-char (point-min))
            (search-forward text)
            (goto-char (match-beginning 0))
            (should (string-search "Not opening"
                                   (cadr (should-error (gm/bagatelle-notmuch-pandoc-follow-link)
                                                       :type 'user-error)))))
          (should-not opened))))))

(ert-deftest gm/bagatelle-notmuch-pandoc-styled-reply-in-thread ()
  "In a thread, an indented HTML reply is styled; RET on a link opens it
and doesn't toggle the message; a bare URL keeps notmuch's button."
  (skip-unless (executable-find "pandoc"))
  (let ((notmuch-multipart/alternative-discouraged '("text/plain"))
        (case-fold-search nil)
        (opened nil))
    (gm/bagatelle-notmuch-pandoc-test-recording-browse opened
      (gm/bagatelle-notmuch-test-with-notmuch
          (list (gm/bagatelle-notmuch-test-message :message-id "styled-parent@example.com"
                                      :subject "Weekly notes"
                                      :body "Parent.\n")
                (gm/bagatelle-notmuch-pandoc-test-eml "markdown-styled-reply.eml"))
        (gm/bagatelle-notmuch-pandoc-test-show-text "styled-reply@example.com")
        (jit-lock-fontify-now)
        (visual-line-mode 1)
        (goto-char (point-min))
        (search-forward "Weekly Notes")
        (let ((heading (match-beginning 0)))
          (should (eq (get-text-property heading 'face) 'markdown-header-face-1))
          ;; The reply is indented by its depth, before the hidden "# ".
          (beginning-of-line)
          (should (looking-at " +# Weekly Notes"))
          (should (equal (get-text-property (- heading 2) 'display) "")))
        (search-forward "Continue reading")
        (goto-char (match-beginning 0))
        (should (eq (key-binding (kbd "RET")) #'gm/bagatelle-notmuch-pandoc-follow-link))
        (call-interactively (key-binding (kbd "RET")))
        (should (equal opened '("https://example.com/story?a=1#x")))
        (should-not (invisible-p (point)))
        ;; With --wrap=none the paragraph is one line; visual-line-mode wraps it.
        (should (looking-back "Hello \\*\\*reader\\*\\*, .*" (line-beginning-position)))
        (should (invisible-p (- (point) (length "**, *please* run `make test` and ["))))
        (search-forward "- First item")
        (should (get-text-property (match-beginning 0) 'display))
        (search-forward "line one")
        (should (memq 'markdown-pre-face
                      (ensure-list (get-text-property (match-beginning 0) 'face))))
        (search-forward "https://example.com/bare")
        (goto-char (match-beginning 0))
        (should (eq (key-binding (kbd "RET")) #'goto-address-at-point))))))

(ert-deftest gm/bagatelle-notmuch-pandoc-styled-quote-still-folds ()
  "Styled quote lines still fold behind notmuch's citation button."
  (skip-unless (executable-find "pandoc"))
  (let ((notmuch-multipart/alternative-discouraged '("text/plain")))
    (gm/bagatelle-notmuch-test-no-network
      (gm/bagatelle-notmuch-test-with-notmuch (list (gm/bagatelle-notmuch-pandoc-test-eml
                                        "gmail-quoted-reply.eml"))
        (gm/bagatelle-notmuch-pandoc-test-show-only)
        (goto-char (point-min))
        (search-forward "Line one of the quote.")
        (should (memq 'markdown-blockquote-face
                      (ensure-list (get-text-property (match-beginning 0) 'face))))
        (should-not (invisible-p (match-beginning 0)))
        (search-forward "more citation lines")
        (search-forward "> Line four.")
        (should (invisible-p (match-beginning 0)))))))

;;; bagatelle--notmuch-lieer-pandoc-openrouter-pandoc-test.el ends here
