;;; bagatelle-notmuch-threads-test.el --- Saved searches and thread reading  -*- lexical-binding: t -*-

;; Run: emacs -Q --batch -l test/bagatelle-notmuch-threads-test.el -f ert-run-tests-batch-and-exit
;; Only synthetic messages, in a temporary Maildir (see bagatelle-notmuch-test-harness.el).
;;
;; Checks that notmuch.el's stock thread reading works on a deep and a
;; branching thread (point after n, p, N, P, M-n, M-p), that the hello
;; screen mirrors Gmail's sidebar (saved searches, a Labels section,
;; unread counts, newest first) with example settings, and that
;; bagatelle-notmuch.el leaves notmuch's reply and compose keys alone.

;;; Code:

(require 'ert)
(require 'cl-lib)

(eval-and-compile
  (load (expand-file-name "bagatelle-notmuch-test-harness"
                          (file-name-directory (or load-file-name
                                                   byte-compile-current-file
                                                   buffer-file-name))))
  (load (expand-file-name "bagatelle-notmuch" gm/bagatelle-notmuch-test-emacs-directory) nil t))

(defvar notmuch-saved-searches)
(defvar notmuch-hello-sections)
(defvar notmuch-search-oldest-first)
(defvar notmuch-show-empty-saved-searches)
(defvar notmuch-tag-formats)
(declare-function notmuch-tag-format-tag "notmuch-tag")
(declare-function notmuch-tag-clear-cache "notmuch-tag")
(defvar notmuch-show-mode-map)
(declare-function notmuch-refresh-this-buffer "notmuch-lib")
(declare-function notmuch-show-advance "notmuch-show")
(defvar notmuch-search-mode-map)
(defvar notmuch-common-keymap)
(defvar notmuch-show-thread-id)
(declare-function notmuch-hello "notmuch-hello")
(declare-function notmuch-search "notmuch")
(declare-function notmuch-search-show-thread "notmuch")
(declare-function notmuch-search-find-thread-id "notmuch")
(declare-function widget-at "wid-edit")
(declare-function widget-forward "wid-edit")
(declare-function widget-value "wid-edit")
(declare-function widget-apply "wid-edit")
(declare-function notmuch-show-get-message-id "notmuch-show")
(declare-function notmuch-show-message-visible-p "notmuch-show")
(declare-function notmuch-show-move-to-message-top "notmuch-show")
(declare-function notmuch-tree "notmuch-tree")
(declare-function notmuch-tree-get-message-id "notmuch-tree")
(declare-function notmuch-tree-next-message "notmuch-tree")

;;;; Fixtures

;; Example hello-screen settings, like the ones README.md suggests: a
;; Gmail-like sidebar.

(defconst gm/bagatelle-notmuch-threads-test-primary
  "tag:inbox and not tag:social and not tag:updates and not tag:forums and not tag:promotions"
  "Gmail's Primary tab: the inbox without the other tabs.")

(defconst gm/bagatelle-notmuch-threads-test-saved-searches
  `((:name "Inbox" :query ,gm/bagatelle-notmuch-threads-test-primary :key "i"
     :count-query ,(concat gm/bagatelle-notmuch-threads-test-primary " and tag:unread"))
    (:name "Inbox (all tabs)" :query "tag:inbox" :count-query "tag:inbox and tag:unread")
    (:name "Starred" :query "tag:flagged" :key "s" :count-query "tag:flagged and tag:unread")
    (:name "Important" :query "tag:important" :count-query "tag:important and tag:unread")
    (:name "Sent" :query "tag:sent" :count-query "tag:sent and tag:unread")
    (:name "Drafts" :query "tag:draft")
    (:name "All Mail" :query "*" :key "a" :count-query "tag:unread")
    (:name "Social" :query "tag:inbox and tag:social" :key "c" :count-query "tag:inbox and tag:social and tag:unread")
    (:name "Updates" :query "tag:inbox and tag:updates" :key "u" :count-query "tag:inbox and tag:updates and tag:unread")
    (:name "Forums" :query "tag:inbox and tag:forums" :count-query "tag:inbox and tag:forums and tag:unread")
    (:name "Promotions" :query "tag:inbox and tag:promotions" :count-query "tag:inbox and tag:promotions and tag:unread")
    (:name "Spam" :query "tag:spam" :count-query "tag:spam and tag:unread")
    (:name "Trash" :query "tag:trash" :count-query "tag:trash and tag:unread"))
  "An example value of `notmuch-saved-searches'.")

(defconst gm/bagatelle-notmuch-threads-test-labels
  '("Projects" "outreach" "main" "marketing" "newsletter" "family"
    "transaction")
  "The Gmail labels of the Labels section, in Gmail's order.")

(defconst gm/bagatelle-notmuch-threads-test-hello-sections
  `(notmuch-hello-insert-header notmuch-hello-insert-saved-searches
    (notmuch-hello-insert-searches
     "Labels" ,(mapcar (lambda (l) (cons l (concat "tag:" l)))
                       gm/bagatelle-notmuch-threads-test-labels)
     :filter-count "tag:unread" :show-empty-searches t)
    notmuch-hello-insert-search notmuch-hello-insert-recent-searches
    notmuch-hello-insert-alltags notmuch-hello-insert-footer)
  "An example value of `notmuch-hello-sections'.")

(defconst gm/bagatelle-notmuch-threads-test-tag-formats
  '(("\\(?:inbox\\|unread\\|sent\\|draft\\|attachment\\|signed\\|encrypted\\|important\\|personal\\|social\\|updates\\|forums\\|promotions\\|new\\|replied\\|passed\\|YELLOW_STAR\\)")
    ("flagged" (propertize tag 'face 'notmuch-tag-flagged)
     (notmuch-tag-format-image-data tag (notmuch-tag-star-icon))))
  "An example `notmuch-tag-formats': hide system tags and tabs, as Gmail does.")

(defmacro gm/bagatelle-notmuch-threads-test-with-settings (&rest body)
  "Run BODY with the example hello-screen settings."
  (declare (indent 0))
  `(let ((notmuch-saved-searches gm/bagatelle-notmuch-threads-test-saved-searches)
         (notmuch-hello-sections gm/bagatelle-notmuch-threads-test-hello-sections)
         (notmuch-search-oldest-first nil)
         (notmuch-show-empty-saved-searches t))
     ,@body))

(defun gm/bagatelle-notmuch-threads-test-chain (prefix n day subject)
  "Return N messages PREFIX1..PREFIXn@example.com, each replying to the last.
They are dated December DAY, one hour apart."
  (cl-loop for i from 1 to n
           for id = (format "%s%d@example.com" prefix i)
           collect (gm/bagatelle-notmuch-test-message
                    :from (if (cl-oddp i) "Alice Example <alice@example.com>"
                            "Bob Example <bob@example.com>")
                    :subject (if (= i 1) subject (concat "Re: " subject))
                    :message-id id
                    :date (format "Mon, %02d Dec 2026 %02d:00:00 +0000"
                                  day (+ 9 i))
                    :in-reply-to (and (> i 1)
                                      (format "%s%d@example.com" prefix (1- i)))
                    :references (cl-loop for j from 1 below i
                                         collect (format "%s%d@example.com"
                                                         prefix j))
                    :body (format "Body of %s%d.\n" prefix i))))

(defun gm/bagatelle-notmuch-threads-test-branching ()
  "A branching thread: r, replies r1 and r2 to it, and r1a replying to r1.
Dated so that date order (r r1 r2 r1a) differs from thread order (r r1 r1a r2)."
  (cl-flet ((msg (id date parents)
              (gm/bagatelle-notmuch-test-message
               :subject (if parents "Re: Branching plan" "Branching plan")
               :message-id (concat id "@example.com")
               :date (format "Tue, 08 Dec 2026 %s:00:00 +0000" date)
               :in-reply-to (and parents (concat (car (last parents))
                                                 "@example.com"))
               :references (mapcar (lambda (p) (concat p "@example.com"))
                                   parents)
               :body (format "Body of %s.\n" id))))
    (list (msg "r" "10" nil)
          (msg "r1" "11" '("r"))
          (msg "r2" "12" '("r"))
          (msg "r1a" "13" '("r" "r1")))))

(defun gm/bagatelle-notmuch-threads-test-messages ()
  "The deep thread d1..d5, the branching thread, and three lone messages."
  (append (gm/bagatelle-notmuch-threads-test-chain "d" 5 7 "Deep discussion")
          (gm/bagatelle-notmuch-threads-test-branching)
          (cl-loop for tab in '("forums" "promotions" "social")
                   for i from 1
                   collect (gm/bagatelle-notmuch-test-message
                            :subject (concat "Lone " tab)
                            :message-id (concat tab "@example.com")
                            :date (format "Tue, 0%d Dec 2026 09:00:00 +0000" i)))))

(defun gm/bagatelle-notmuch-threads-test-tag-tabs ()
  "Tag the fixture with Gmail tabs, as lieer would, inside the sandbox."
  (gm/bagatelle-notmuch-test-notmuch "tag" "+personal" "--" "subject:Deep")
  (gm/bagatelle-notmuch-test-notmuch "tag" "+updates" "--" "subject:Branching")
  (dolist (tab '("forums" "promotions" "social"))
    (gm/bagatelle-notmuch-test-notmuch "tag" (concat "+" tab) "--"
                          (format "id:%s@example.com" tab))))

(defun gm/bagatelle-notmuch-threads-test-tag-sidebar ()
  "Tabs, plus read messages, a label and spam, for the hello-screen counts.
d1 and d2 are read; the branching thread has the label Projects, and r is
read; the forums message is spam."
  (gm/bagatelle-notmuch-threads-test-tag-tabs)
  (gm/bagatelle-notmuch-test-notmuch "tag" "-unread" "--"
                        "id:d1@example.com or id:d2@example.com or id:r@example.com")
  (gm/bagatelle-notmuch-test-notmuch "tag" "+Projects" "--" "subject:Branching")
  (gm/bagatelle-notmuch-test-notmuch "tag" "+spam" "--" "id:forums@example.com"))

;;;; Helpers

(defun gm/bagatelle-notmuch-threads-test-wait ()
  "Wait until the current buffer's notmuch process has finished."
  (while (get-buffer-process (current-buffer))
    (accept-process-output (get-buffer-process (current-buffer)) 0.1)))

(defun gm/bagatelle-notmuch-threads-test-keys (keys)
  "Run KEYS through the command loop, as typed; make the shown buffer current."
  (execute-kbd-macro (kbd keys))
  (set-buffer (window-buffer (selected-window))))

(defun gm/bagatelle-notmuch-threads-test-at (id)
  "Assert point is at the top of message ID@example.com."
  (should (equal (notmuch-show-get-message-id t) (concat id "@example.com")))
  (should (= (point) (save-excursion (notmuch-show-move-to-message-top)
                                     (point)))))

(defun gm/bagatelle-notmuch-threads-test-unread-p (id)
  "Non-nil when message ID@example.com still has the unread tag."
  (equal "1" (string-trim
              (gm/bagatelle-notmuch-test-notmuch "count" (format "id:%s@example.com and tag:unread"
                                                    id)))))

;;;; Helpers for the hello screen

(defun gm/bagatelle-notmuch-threads-test-hello-entries ()
  "The (NAME . COUNT) of each search button above the Search box, by name.
Buttons with no count in front of them (edit, hide) are left out."
  (let ((end (save-excursion (goto-char (point-min))
                             (search-forward "Search: ")))
        (entries nil))
    (goto-char (point-min))
    (while (progn (widget-forward 1) (< (point) end))
      (when (looking-back "\\([0-9]+\\) " (line-beginning-position))
        (push (cons (widget-value (widget-at)) (string-to-number (match-string 1)))
              entries)))
    (sort entries (lambda (a b) (string< (car a) (car b))))))

;;;; Tests

(ert-deftest gm/bagatelle-notmuch-threads-key-leaves-notmuch-keys ()
  "notmuch's reply and compose keys stay stock; SPC never archives."
  (skip-unless (file-directory-p gm/bagatelle-notmuch-notmuch-lisp-directory))
  (require 'notmuch)
  (should (eq (keymap-lookup global-map "C-x m") 'compose-mail))
  (should (eq (keymap-lookup notmuch-common-keymap "m") 'notmuch-mua-new-mail))
  (should (eq (keymap-lookup notmuch-show-mode-map "r") 'notmuch-show-reply-sender))
  (should (eq (keymap-lookup notmuch-show-mode-map "R") 'notmuch-show-reply))
  (should (eq (keymap-lookup notmuch-show-mode-map "SPC") #'notmuch-show-advance))
  (should (eq (keymap-lookup notmuch-search-mode-map "r")
              'notmuch-search-reply-to-thread-sender))
  (should (eq (keymap-lookup notmuch-search-mode-map "R")
              'notmuch-search-reply-to-thread)))

(ert-deftest gm/bagatelle-notmuch-threads-tag-formats-hide-system-tags ()
  "The example `notmuch-tag-formats' hides system tags and tabs, keeps labels."
  (skip-unless (file-directory-p gm/bagatelle-notmuch-notmuch-lisp-directory))
  (require 'notmuch)
  (let ((notmuch-tag-formats
         gm/bagatelle-notmuch-threads-test-tag-formats))
    ;; Earlier tests may have cached tags formatted with the stock value.
    (notmuch-tag-clear-cache)
    (dolist (tag '("inbox" "unread" "sent" "draft" "attachment" "important"
                   "personal" "social" "updates" "forums" "promotions" "new"
                   "replied" "YELLOW_STAR"))
      (should-not (notmuch-tag-format-tag (list tag) (list tag) tag)))
    (dolist (tag '("Projects" "newsletter" "main" "trash" "spam"))
      (should (equal (notmuch-tag-format-tag (list tag) (list tag) tag) tag)))))

(ert-deftest gm/bagatelle-notmuch-threads-hello-lists-saved-searches ()
  "The hello screen lists the sidebar and the labels, with unread counts.
Entries with no unread messages stay; Drafts counts all its messages."
  (skip-unless (file-directory-p gm/bagatelle-notmuch-notmuch-lisp-directory))
  (gm/bagatelle-notmuch-test-with-notmuch (gm/bagatelle-notmuch-threads-test-messages)
    (gm/bagatelle-notmuch-threads-test-tag-sidebar)
    (require 'notmuch)
    (gm/bagatelle-notmuch-threads-test-with-settings
      (notmuch-hello)
      (should (eq major-mode 'notmuch-hello-mode))
      ;; 12 messages, 3 read, forums@ is spam (excluded from other searches).
      ;; Inbox (Primary): the deep thread, d3..d5 unread.  Projects: r1 r2 r1a.
      (should (equal (gm/bagatelle-notmuch-threads-test-hello-entries)
                     (sort (copy-sequence
                            '(("Inbox" . 3) ("Inbox (all tabs)" . 8)
                              ("Starred" . 0) ("Important" . 0) ("Sent" . 0)
                              ("Drafts" . 0) ("All Mail" . 8) ("Social" . 1)
                              ("Updates" . 3) ("Forums" . 0) ("Promotions" . 1)
                              ("Spam" . 1) ("Trash" . 0)
                              ("Projects" . 3) ("outreach" . 0) ("main" . 0)
                              ("marketing" . 0) ("newsletter" . 0)
                              ("family" . 0) ("transaction" . 0)))
                           (lambda (a b) (string< (car a) (car b))))))
      ;; The Labels section comes after the saved searches, before Search.
      (goto-char (point-min))
      (let ((labels (search-forward "Labels: ")))
        (should (< labels (save-excursion (search-forward "Search: "))))
        (should (< (save-excursion (goto-char (point-min))
                                   (search-forward "Trash"))
                   labels))))))

(ert-deftest gm/bagatelle-notmuch-threads-hello-newest-first ()
  "A hello-screen button lists threads newest first, as Gmail does."
  (skip-unless (file-directory-p gm/bagatelle-notmuch-notmuch-lisp-directory))
  (gm/bagatelle-notmuch-test-with-notmuch (gm/bagatelle-notmuch-threads-test-messages)
    (gm/bagatelle-notmuch-threads-test-tag-sidebar)
    (require 'notmuch)
    (gm/bagatelle-notmuch-threads-test-with-settings
      (notmuch-hello)
      (goto-char (point-min))
      (search-forward "All Mail")
      (widget-apply (widget-at (match-beginning 0)) :notify)
      (set-buffer (window-buffer (selected-window)))
      (gm/bagatelle-notmuch-threads-test-wait)
      (goto-char (point-min))
      ;; Branching (Dec 8), deep (Dec 7), social (Dec 3), promotions (Dec 2);
      ;; forums@ is spam, so not in All Mail.
      (should (equal (cl-loop while (notmuch-search-find-thread-id)
                              collect (string-trim
                                       (gm/bagatelle-notmuch-test-notmuch
                                        "search" "--output=messages" "--limit=1"
                                        "--sort=oldest-first"
                                        (notmuch-search-find-thread-id)))
                              do (forward-line 1))
                     '("id:r@example.com" "id:d1@example.com"
                       "id:social@example.com" "id:promotions@example.com"))))))

(ert-deftest gm/bagatelle-notmuch-threads-navigate ()
  "Stock n, p, N, P, M-n, M-p on a deep and a branching thread.
d3 is taken out of the inbox, so opened from the inbox search it is
collapsed: n and p skip it, N and P stop on it, and it stays unread."
  (skip-unless (file-directory-p gm/bagatelle-notmuch-notmuch-lisp-directory))
  (gm/bagatelle-notmuch-test-with-notmuch (gm/bagatelle-notmuch-threads-test-messages)
    (gm/bagatelle-notmuch-threads-test-tag-tabs)
    (gm/bagatelle-notmuch-test-notmuch "tag" "-inbox" "--" "id:d3@example.com")
    (require 'notmuch)
    ;; Two threads: branching (newer, first line) then deep.
    (notmuch-search "tag:inbox and (tag:personal or tag:updates)")
    (gm/bagatelle-notmuch-threads-test-wait)
    (goto-char (point-min))
    (should (= 2 (cl-loop while (notmuch-search-find-thread-id)
                          count t do (forward-line 1))))
    (goto-char (point-min))
    (let ((branching (notmuch-search-find-thread-id)))
      (gm/bagatelle-notmuch-threads-test-keys "RET")
      (should (eq major-mode 'notmuch-show-mode))
      ;; Branching thread, in thread order r r1 r1a r2.
      (gm/bagatelle-notmuch-threads-test-at "r")
      (gm/bagatelle-notmuch-threads-test-keys "n") (gm/bagatelle-notmuch-threads-test-at "r1")
      (gm/bagatelle-notmuch-threads-test-keys "n") (gm/bagatelle-notmuch-threads-test-at "r1a")
      (gm/bagatelle-notmuch-threads-test-keys "n") (gm/bagatelle-notmuch-threads-test-at "r2")
      (gm/bagatelle-notmuch-threads-test-keys "P") (gm/bagatelle-notmuch-threads-test-at "r1a")
      (gm/bagatelle-notmuch-threads-test-keys "p") (gm/bagatelle-notmuch-threads-test-at "r1")
      ;; Moving onto a message marks it read (notmuch's default).
      (should-not (gm/bagatelle-notmuch-threads-test-unread-p "r1a"))
      ;; M-n: the next thread of the search, the deep one.
      (gm/bagatelle-notmuch-threads-test-keys "M-n")
      (should (eq major-mode 'notmuch-show-mode))
      (gm/bagatelle-notmuch-threads-test-at "d1")
      (let ((d3-body (save-excursion
                       (goto-char (point-min))
                       (search-forward "Body of d3.")
                       (match-beginning 0))))
        (should (invisible-p d3-body)))
      (gm/bagatelle-notmuch-threads-test-keys "n") (gm/bagatelle-notmuch-threads-test-at "d2")
      (gm/bagatelle-notmuch-threads-test-keys "n") (gm/bagatelle-notmuch-threads-test-at "d4")
      (gm/bagatelle-notmuch-threads-test-keys "n") (gm/bagatelle-notmuch-threads-test-at "d5")
      (gm/bagatelle-notmuch-threads-test-keys "p") (gm/bagatelle-notmuch-threads-test-at "d4")
      (gm/bagatelle-notmuch-threads-test-keys "P") (gm/bagatelle-notmuch-threads-test-at "d3")
      (should-not (notmuch-show-message-visible-p))
      (gm/bagatelle-notmuch-threads-test-keys "N") (gm/bagatelle-notmuch-threads-test-at "d4")
      ;; Collapsed messages are passed over but not marked read.
      (should (gm/bagatelle-notmuch-threads-test-unread-p "d3"))
      ;; M-p: back to the branching thread.
      (gm/bagatelle-notmuch-threads-test-keys "M-p")
      (should (eq major-mode 'notmuch-show-mode))
      (should (equal (notmuch-show-get-message-id t) "r@example.com"))
      (should (equal notmuch-show-thread-id branching)))))

(ert-deftest gm/bagatelle-notmuch-threads-tree-order ()
  "notmuch-tree lists the branching thread in thread order and N walks it."
  (skip-unless (file-directory-p gm/bagatelle-notmuch-notmuch-lisp-directory))
  (gm/bagatelle-notmuch-test-with-notmuch (gm/bagatelle-notmuch-threads-test-messages)
    (require 'notmuch)
    (notmuch-tree "subject:Branching")
    (gm/bagatelle-notmuch-threads-test-wait)
    (goto-char (point-min))
    (let ((ids nil))
      (while (notmuch-tree-get-message-id)
        (push (notmuch-tree-get-message-id t) ids)
        (forward-line 1))
      (should (equal (nreverse ids)
                     '("r@example.com" "r1@example.com"
                       "r1a@example.com" "r2@example.com"))))
    (goto-char (point-min))
    (notmuch-tree-next-message)
    (should (equal (notmuch-tree-get-message-id t) "r1@example.com"))))

;;;; Searches sorted by sender

(defun gm/bagatelle-notmuch-threads-test-by-sender-messages ()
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

(defun gm/bagatelle-notmuch-threads-test-subjects ()
  "The subjects of the threads of the search buffer, top to bottom."
  (save-excursion
    (goto-char (point-min))
    (cl-loop while (notmuch-search-find-thread-id)
             collect (plist-get (get-text-property (point) 'notmuch-search-result)
                                :subject)
             do (forward-line 1))))

(defmacro gm/bagatelle-notmuch-threads-test-with-by-sender (&rest body)
  "Run BODY on the five-message fixture, tagged test, with two saved searches.
\"Mail (by sender)\" has the query (tag:test); \"Mail\" has tag:test."
  (declare (indent 0))
  `(gm/bagatelle-notmuch-test-with-notmuch (gm/bagatelle-notmuch-threads-test-by-sender-messages)
     (gm/bagatelle-notmuch-test-notmuch "tag" "+test" "--" "*")
     (require 'notmuch)
     (let ((notmuch-saved-searches
            '((:name "Mail (by sender)" :query "(tag:test)")
              (:name "Mail" :query "tag:test")))
           (notmuch-search-oldest-first nil))
       ,@body)))

(ert-deftest gm/bagatelle-notmuch-threads-by-sender-groups-threads ()
  "A (by sender) search groups threads by sender, newest first within one.
The plain search of the same threads stays in date order."
  (skip-unless (file-directory-p gm/bagatelle-notmuch-notmuch-lisp-directory))
  (gm/bagatelle-notmuch-threads-test-with-by-sender
    (notmuch-search "tag:test")
    (gm/bagatelle-notmuch-threads-test-wait)
    (should (equal (gm/bagatelle-notmuch-threads-test-subjects)
                   '("a2" "z2" "b1" "a1" "z1")))
    (notmuch-search "(tag:test)")
    (gm/bagatelle-notmuch-threads-test-wait)
    (should (equal (gm/bagatelle-notmuch-threads-test-subjects)
                   '("a2" "a1" "b1" "z2" "z1")))
    (goto-char (point-max))
    (should (search-backward "End of search results." nil t))))

(ert-deftest gm/bagatelle-notmuch-threads-by-sender-refresh-keeps-thread ()
  "Refreshing a (by sender) search keeps the order and point on its thread."
  (skip-unless (file-directory-p gm/bagatelle-notmuch-notmuch-lisp-directory))
  (gm/bagatelle-notmuch-threads-test-with-by-sender
    (notmuch-search "(tag:test)")
    (gm/bagatelle-notmuch-threads-test-wait)
    (goto-char (point-min))
    (forward-line 2)
    (should (equal (plist-get (get-text-property (point) 'notmuch-search-result)
                              :subject)
                   "b1"))
    (let ((buffer (current-buffer)))
      (notmuch-refresh-this-buffer)
      (gm/bagatelle-notmuch-threads-test-wait)
      (should (eq (current-buffer) buffer))
      (should (equal (gm/bagatelle-notmuch-threads-test-subjects)
                     '("a2" "a1" "b1" "z2" "z1")))
      (should (equal (plist-get (get-text-property (point) 'notmuch-search-result)
                                :subject)
                     "b1")))))

(ert-deftest gm/bagatelle-notmuch-threads-by-sender-toggle ()
  "S turns the grouping on in a plain search and off in a (by sender) one.
The choice survives a refresh, and point stays on its thread."
  (skip-unless (file-directory-p gm/bagatelle-notmuch-notmuch-lisp-directory))
  (gm/bagatelle-notmuch-threads-test-with-by-sender
    (should (eq (keymap-lookup notmuch-search-mode-map "S")
                #'gm/bagatelle-notmuch-search-toggle-sort-by-sender))
    (notmuch-search "tag:test")
    (gm/bagatelle-notmuch-threads-test-wait)
    (should (equal (gm/bagatelle-notmuch-threads-test-subjects) '("a2" "z2" "b1" "a1" "z1")))
    ;; Plain, in date order: on.  Point goes to b1 first.
    (goto-char (point-min))
    (forward-line 2)
    (gm/bagatelle-notmuch-threads-test-keys "S")
    (gm/bagatelle-notmuch-threads-test-wait)
    (should (equal (gm/bagatelle-notmuch-threads-test-subjects) '("a2" "a1" "b1" "z2" "z1")))
    (should (equal (plist-get (get-text-property (point) 'notmuch-search-result)
                              :subject)
                   "b1"))
    ;; The refresh keys keep the choice.
    (notmuch-refresh-this-buffer)
    (gm/bagatelle-notmuch-threads-test-wait)
    (should (equal (gm/bagatelle-notmuch-threads-test-subjects) '("a2" "a1" "b1" "z2" "z1")))
    ;; Off again.
    (gm/bagatelle-notmuch-threads-test-keys "S")
    (gm/bagatelle-notmuch-threads-test-wait)
    (should (equal (gm/bagatelle-notmuch-threads-test-subjects) '("a2" "z2" "b1" "a1" "z1")))))

(ert-deftest gm/bagatelle-notmuch-threads-by-sender-toggle-off ()
  "S turns the grouping off in a (by sender) search, and the refresh keeps it."
  (skip-unless (file-directory-p gm/bagatelle-notmuch-notmuch-lisp-directory))
  (gm/bagatelle-notmuch-threads-test-with-by-sender
    (notmuch-search "(tag:test)")
    (gm/bagatelle-notmuch-threads-test-wait)
    (should (equal (gm/bagatelle-notmuch-threads-test-subjects) '("a2" "a1" "b1" "z2" "z1")))
    (gm/bagatelle-notmuch-threads-test-keys "S")
    (gm/bagatelle-notmuch-threads-test-wait)
    (should (equal (gm/bagatelle-notmuch-threads-test-subjects) '("a2" "z2" "b1" "a1" "z1")))
    (notmuch-refresh-this-buffer)
    (gm/bagatelle-notmuch-threads-test-wait)
    (should (equal (gm/bagatelle-notmuch-threads-test-subjects) '("a2" "z2" "b1" "a1" "z1")))))

(ert-deftest gm/bagatelle-notmuch-threads-by-sender-empty-search ()
  "A (by sender) search with no results ends cleanly."
  (skip-unless (file-directory-p gm/bagatelle-notmuch-notmuch-lisp-directory))
  (gm/bagatelle-notmuch-threads-test-with-by-sender
    (let ((notmuch-saved-searches
           '((:name "None (by sender)" :query "(tag:nothing)"))))
      (notmuch-search "(tag:nothing)")
      (gm/bagatelle-notmuch-threads-test-wait)
      (should (equal (gm/bagatelle-notmuch-threads-test-subjects) nil))
      (should (save-excursion (goto-char (point-min))
                              (search-forward "End of search results." nil t))))))

;;; bagatelle-notmuch-threads-test.el ends here
