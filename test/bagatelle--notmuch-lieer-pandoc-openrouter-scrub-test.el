;;; bagatelle--notmuch-lieer-pandoc-openrouter-scrub-test.el --- Tests for bagatelle--notmuch-lieer-pandoc-openrouter-scrub.el  -*- lexical-binding: t -*-

;; Run: emacs -Q --batch -l test/bagatelle--notmuch-lieer-pandoc-openrouter-scrub-test.el -f ert-run-tests-batch-and-exit
;; Only synthetic HTML; the message test uses a temporary Maildir (see
;; bagatelle--notmuch-lieer-pandoc-openrouter-test-harness.el).

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'dom)
(eval-and-compile
  (load (expand-file-name "bagatelle--notmuch-lieer-pandoc-openrouter-test-harness"
                          (file-name-directory (or (bound-and-true-p byte-compile-current-file)
                                                   load-file-name
                                                   buffer-file-name))))
  (load (expand-file-name "bagatelle--notmuch-lieer-pandoc-openrouter" gm/bagatelle-notmuch-test-emacs-directory) nil t)
  (load (expand-file-name "bagatelle--notmuch-lieer-pandoc-openrouter-scrub" gm/bagatelle-notmuch-test-emacs-directory) nil t))

(defvar notmuch-show-process-crypto)
(declare-function notmuch-show "notmuch-show")
(declare-function notmuch-show-goto-message "notmuch-show")

(defconst gm/bagatelle-notmuch-scrub-test-html
  "<!DOCTYPE html PUBLIC \"-//W3C//DTD XHTML 1.0 Transitional//EN\">
<html><head><title>Secret Title 2026</title>
<meta name=\"author\" content=\"Jane Private\">
<style>.c { background: url(https://tracker.example.com/pixel) }</style>
<script>alert('private')</script></head>
<body class=\"Private-Class\" style=\"color:red\">
<!-- private comment -->
<table width=\"100%\" role=\"presentation\" cellpadding=\"0\" id=\"PrivateId\">
<tr><td colspan=\"2\" rowspan=\"1\">Hello Jane, your order #12345 &amp; more</td></tr>
<tr><td><a href=\"https://shop.example.com/order?id=12345\" title=\"Order Link\">View order</a></td>
<td><img src=\"http://cdn.example.com/logo.png\" alt=\"Shop Logo\" width=\"120\"></td></tr>
</table>
<x-unknown>Unknown Tag Text</x-unknown>
<p>Mail <a href=\"mailto:jane@private.example\">jane@private.example</a><br>Ünïcödé Straße</p>
</body></html>"
  "Synthetic HTML mail with private-looking content in every place.")

(defconst gm/bagatelle-notmuch-scrub-test-private-words
  '("Secret" "Title" "2026" "Jane" "Private" "tracker" "pixel" "alert"
    "private" "comment" "PrivateId" "Hello" "order" "12345" "shop"
    "example" "View" "logo" "Logo" "Shop" "Unknown" "Mail" "Straße"
    "Ünïcödé" "color" "red" "cellpadding")
  "Words of `gm/bagatelle-notmuch-scrub-test-html' that must not survive scrubbing.")

(defmacro gm/bagatelle-notmuch-scrub-test-offline (&rest body)
  "Run BODY with every network entry point bound to a function that signals."
  (declare (indent 0))
  `(cl-letf (((symbol-function 'url-retrieve)
              (lambda (&rest _) (error "Network access in a test")))
             ((symbol-function 'url-retrieve-synchronously)
              (lambda (&rest _) (error "Network access in a test")))
             ((symbol-function 'url-queue-retrieve)
              (lambda (&rest _) (error "Network access in a test")))
             ((symbol-function 'browse-url)
              (lambda (&rest _) (error "Browser opened in a test"))))
     ,@body))

(defun gm/bagatelle-notmuch-scrub-test-parse (html)
  "Parse HTML with libxml."
  (with-temp-buffer
    (insert html)
    (libxml-parse-html-region (point-min) (point-max))))

(defun gm/bagatelle-notmuch-scrub-test-tags (dom)
  "Return the tag names of DOM's elements in document order."
  (let ((tags nil))
    (cl-labels ((walk (node)
                  (unless (stringp node)
                    (push (dom-tag node) tags)
                    (mapc #'walk (dom-children node)))))
      (walk dom))
    (nreverse tags)))

;;;; Filler

(ert-deftest gm/bagatelle-notmuch-scrub-filler-keeps-shape ()
  "Letters become x or X, digits 9; spaces and punctuation stay."
  (should (equal (gm/bagatelle-notmuch-scrub-filler "Hello, World 42!") "Xxxxx, Xxxxx 99!"))
  (should (equal (gm/bagatelle-notmuch-scrub-filler "Ünïcödé Straße") "Xxxxxxx Xxxxxx"))
  (should (equal (gm/bagatelle-notmuch-scrub-filler "  \n\t") "  \n\t")))

(ert-deftest gm/bagatelle-notmuch-scrub-url-keeps-scheme ()
  "The scheme stays; the rest of the URL becomes filler."
  (should (equal (gm/bagatelle-notmuch-scrub-url "https://ab.cd/e?f=1") "https://xx.xx/x?x=9"))
  (should (equal (gm/bagatelle-notmuch-scrub-url "MAILTO:Jo@x.org") "mailto:Xx@x.xxx"))
  (should (equal (gm/bagatelle-notmuch-scrub-url "/relative/Path") "/xxxxxxxx/Xxxx")))

;;;; Whole documents

(ert-deftest gm/bagatelle-notmuch-scrub-html-removes-content ()
  "No word of the synthetic message survives scrubbing."
  (gm/bagatelle-notmuch-scrub-test-offline
    (let ((out (gm/bagatelle-notmuch-scrub-html gm/bagatelle-notmuch-scrub-test-html)))
      (dolist (word gm/bagatelle-notmuch-scrub-test-private-words)
        (should-not (string-search word out))))))

(ert-deftest gm/bagatelle-notmuch-scrub-html-keeps-structure ()
  "Kept tags stay in order; unknown tags are unwrapped; dropped tags vanish."
  (let* ((out (gm/bagatelle-notmuch-scrub-html gm/bagatelle-notmuch-scrub-test-html))
         (dom (gm/bagatelle-notmuch-scrub-test-parse out)))
    (should (string-prefix-p "<!DOCTYPE html>\n" out))
    (should (equal (gm/bagatelle-notmuch-scrub-test-tags dom)
                   '(html head title body table tr td tr td a td img
                          p a br)))
    ;; The unknown <x-unknown> is gone but its text (as filler) stays.
    (should (string-search "Xxxxxxx Xxx Xxxx" out))
    ;; Text keeps its length.
    (should (equal (dom-inner-text (dom-by-tag dom 'title)) "Xxxxxx Xxxxx 9999"))
    (should (equal (dom-inner-text (car (dom-by-tag dom 'td)))
                   "Xxxxx Xxxx, xxxx xxxxx #99999 & xxxx"))))

(ert-deftest gm/bagatelle-notmuch-scrub-html-attributes ()
  "Structural attributes keep their values; URLs and text are filler; others go."
  (let* ((dom (gm/bagatelle-notmuch-scrub-test-parse
               (gm/bagatelle-notmuch-scrub-html gm/bagatelle-notmuch-scrub-test-html)))
         (table (car (dom-by-tag dom 'table)))
         (cell (car (dom-by-tag dom 'td)))
         (link (car (dom-by-tag dom 'a)))
         (mail (cadr (dom-by-tag dom 'a)))
         (img (car (dom-by-tag dom 'img))))
    (should (equal (dom-attributes table)
                   '((width . "100%") (role . "presentation"))))
    (should (equal (dom-attributes cell) '((colspan . "2") (rowspan . "1"))))
    (should (equal (dom-attr link 'href) "https://xxxx.xxxxxxx.xxx/xxxxx?xx=99999"))
    (should (equal (dom-attr link 'title) "Xxxxx Xxxx"))
    (should (equal (dom-attr mail 'href) "mailto:xxxx@xxxxxxx.xxxxxxx"))
    (should (equal (dom-attr img 'src) "http://xxx.xxxxxxx.xxx/xxxx.xxx"))
    (should (equal (dom-attr img 'alt) "Xxxx Xxxx"))
    (should (equal (dom-attr img 'width) "120"))
    (should-not (dom-attributes (car (dom-by-tag dom 'body))))))

(ert-deftest gm/bagatelle-notmuch-scrub-html-is-stable ()
  "Scrubbing a scrubbed file changes nothing."
  (let ((once (gm/bagatelle-notmuch-scrub-html gm/bagatelle-notmuch-scrub-test-html)))
    (should (equal (gm/bagatelle-notmuch-scrub-html once) once))))

(ert-deftest gm/bagatelle-notmuch-scrub-html-escapes ()
  "Punctuation that is special in HTML is written escaped."
  (let ((out (gm/bagatelle-notmuch-scrub-html "<p>a &lt;b&gt; &amp; \"c\"</p>")))
    (should (string-search "x &lt;x&gt; &amp; &quot;x&quot;" out))))

;;;; Commands

(ert-deftest gm/bagatelle-notmuch-scrub-file-writes-and-opens ()
  "`gm/bagatelle-notmuch-scrub-file' writes the scrubbed copy where asked and opens it."
  (let* ((dir (make-temp-file "mail-scrub-test-" t))
         (source (expand-file-name "bad.html" dir))
         (target (expand-file-name "bad-scrubbed.html" dir))
         (buffers (buffer-list)))
    (unwind-protect
        (progn
          (with-temp-file source (insert gm/bagatelle-notmuch-scrub-test-html))
          (cl-letf (((symbol-function 'read-file-name)
                     (lambda (_prompt dir _m _r default)
                       (expand-file-name default dir))))
            (let ((gm/bagatelle-notmuch-scrub-directory dir))
              (should (equal (gm/bagatelle-notmuch-scrub-file source) target))))
          (should (file-exists-p target))
          (should (equal (buffer-file-name) target))
          (should-not (string-search "Jane" (buffer-string)))
          ;; Overwriting asks first.
          (cl-letf (((symbol-function 'read-file-name)
                     (lambda (&rest _) target))
                    ((symbol-function 'yes-or-no-p) (lambda (_) nil)))
            (should-error (gm/bagatelle-notmuch-scrub-file source) :type 'user-error)))
      (dolist (b (buffer-list))
        (unless (memq b buffers) (kill-buffer b)))
      (delete-directory dir t))))

(ert-deftest gm/bagatelle-notmuch-scrub-render-file-uses-converter ()
  "`gm/bagatelle-notmuch-scrub-render-file' shows what the pandoc converter returns."
  (let ((file (make-temp-file "mail-scrub-test-" nil ".html" "<p>Xx</p>"))
        (seen nil))
    (unwind-protect
        (cl-letf (((symbol-function 'gm/bagatelle-notmuch-pandoc-html-to-markdown)
                   (lambda (html) (setq seen html) "Rendered xx\n")))
          (with-current-buffer (gm/bagatelle-notmuch-scrub-render-file file)
            (should (equal seen "<p>Xx</p>"))
            (should (equal (buffer-string) "Rendered xx\n"))
            (should buffer-read-only)
            (kill-buffer)))
      (delete-file file))))

(ert-deftest gm/bagatelle-notmuch-scrub-render-file-errors ()
  "Without the pandoc converter, a clear user error."
  (let ((file (make-temp-file "mail-scrub-test-" nil ".html" "<p>x</p>"))
        (converter (symbol-function 'gm/bagatelle-notmuch-pandoc-html-to-markdown)))
    (fmakunbound 'gm/bagatelle-notmuch-pandoc-html-to-markdown)
    (unwind-protect
        (should (string-search
                 "gm/bagatelle-notmuch-pandoc-html-to-markdown"
                 (cadr (should-error (gm/bagatelle-notmuch-scrub-render-file file)
                                     :type 'user-error))))
      (fset 'gm/bagatelle-notmuch-pandoc-html-to-markdown converter)
      (delete-file file))))

(ert-deftest gm/bagatelle-notmuch-scrub-render-file-real-converter ()
  "With the pandoc converter, a scrubbed table renders as filler text."
  (skip-unless (executable-find "pandoc"))
  (let ((file (make-temp-file "mail-scrub-test-" nil ".html"
                              (gm/bagatelle-notmuch-scrub-html gm/bagatelle-notmuch-scrub-test-html))))
    (unwind-protect
        (gm/bagatelle-notmuch-scrub-test-offline
          (with-current-buffer (gm/bagatelle-notmuch-scrub-render-file file)
            (should (string-search "Xxxxx Xxxx" (buffer-string)))
            (should-not (string-search "<td" (buffer-string)))
            (kill-buffer)))
      (delete-file file))))

(ert-deftest gm/bagatelle-notmuch-scrub-message-in-notmuch-show ()
  "`gm/bagatelle-notmuch-scrub-message' scrubs the text/html part of a synthetic message."
  (skip-unless (file-directory-p gm/bagatelle-notmuch-notmuch-lisp-directory))
  (let ((boundary "BOUNDARY42"))
    (gm/bagatelle-notmuch-test-with-notmuch
        (list (gm/bagatelle-notmuch-test-message
               :subject "Html mail" :message-id "h@example.com"
               :content-type (format "multipart/alternative; boundary=%s"
                                     boundary)
               :body (concat
                      "--" boundary "\n"
                      "Content-Type: text/plain; charset=utf-8\n\n"
                      "Plain Jane\n"
                      "--" boundary "\n"
                      "Content-Type: text/html; charset=utf-8\n\n"
                      "<html><body><table><tr><td colspan=\"3\">"
                      "Hello Jane</td></tr></table></body></html>\n"
                      "--" boundary "--\n")))
      (gm/bagatelle-notmuch-scrub-test-offline
        (require 'notmuch)
        (notmuch-show "id:h@example.com")
        (let* ((dir (make-temp-file "mail-scrub-test-" t))
               (written nil))
          (unwind-protect
              (cl-letf (((symbol-function 'read-file-name)
                         (lambda (_prompt dir _m _r default)
                           (expand-file-name default dir))))
                (let ((gm/bagatelle-notmuch-scrub-directory dir))
                  (setq written (gm/bagatelle-notmuch-scrub-message)))
                (let ((out (with-temp-buffer
                             (insert-file-contents written)
                             (buffer-string))))
                  (should (string-search
                           "<td colspan=\"3\">Xxxxx Xxxx</td>" out))
                  (should-not (string-search "Jane" out))))
            (delete-directory dir t)))))))

(ert-deftest gm/bagatelle-notmuch-scrub-message-outside-notmuch ()
  "Outside notmuch-show, the command refuses."
  (with-temp-buffer
    (should-error (gm/bagatelle-notmuch-scrub-message) :type 'user-error)))

(ert-deftest gm/bagatelle-notmuch-scrub-loads-without-notmuch ()
  "Loading the scrub file in a fresh Emacs loads no notmuch, runs nothing."
  (with-temp-buffer
    (should (eq 0 (call-process
                   (expand-file-name invocation-name invocation-directory)
                   nil t nil "-Q" "--batch"
                   "--eval" "(defvar started nil)"
                   "--eval" (prin1-to-string
                             '(dolist (f '(make-process call-process
                                           call-process-region start-process))
                                (advice-add f :before
                                            (lambda (&rest a) (push a started)))))
                   "-l" (expand-file-name "bagatelle--notmuch-lieer-pandoc-openrouter-scrub"
                                          gm/bagatelle-notmuch-test-emacs-directory)
                   "--eval" "(prin1 (list 'result (featurep 'notmuch) started))")))
    (goto-char (point-min))
    (should (search-forward "(result nil nil)" nil t))))

;;; bagatelle--notmuch-lieer-pandoc-openrouter-scrub-test.el ends here
