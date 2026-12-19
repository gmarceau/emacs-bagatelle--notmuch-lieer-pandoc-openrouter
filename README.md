# emacs-bagatelle--notmuch-lieer-pandoc-openrouter

A *bagatelle* is a short, light piece of music, often a variation on
someone else's tune. This repo is one: my own tuning of, and glue between,
the tools in its name. [notmuch](https://notmuchmail.org/) reads and
searches the mail, [lieer](https://github.com/gauteh/lieer) syncs it with
Gmail and sends it, and [pandoc](https://pandoc.org/) turns HTML mail into
Markdown, and the Markdown you write into HTML. [OpenRouter](https://openrouter.ai/) is planned and not written
yet. It is not the official repo of any of them, and it does not
re-implement them. The part after `--` names the tools it touches.

## The tools

- [notmuch](https://notmuchmail.org/) indexes a folder of mail on your
  disk and searches it fast. It files nothing into folders: every message
  has tags (`inbox`, `unread`, your own), and a search is a query over
  tags and words. Its Emacs front end, notmuch.el, lists searches and
  shows threads.
- [lieer](https://github.com/gauteh/lieer) (the `gmi` command) copies a
  Gmail account to that folder and back through the Gmail API. Gmail
  labels become notmuch tags, and tag changes go back to Gmail as label
  changes. It also sends mail through Gmail.
- [pandoc](https://pandoc.org/) converts documents from one format to
  another. Here it turns the HTML of a message into Markdown, and the
  text you send into HTML.
- [OpenRouter](https://openrouter.ai/) gives one API for many language
  models. It is planned and not here yet: nothing in this repo calls it.

## What this tunes

How the tools work together, with Gmail on the other end.

- **Sync: nothing leaves the inbox by accident.** lieer pushes every tag
  change to Gmail, so a key that archives in notmuch archives in Gmail
  too. notmuch's `SPC` archives a thread when it reaches its end; here
  `SPC` only scrolls and moves on. To archive, use `a`, `A`, `x` or `X`.
- **Search: the hello screen is Gmail's sidebar.** The saved searches are
  Primary, Inbox (all tabs), Starred, Sent, Drafts, All Mail, Updates and
  Forums, with unread counts, built on the tags lieer makes of Gmail's
  tabs. Searches list the newest thread first. The tags Gmail hides
  (`inbox`, `unread`, the tab tags and the like) are hidden; your labels
  show.
- **Reading: HTML mail shows as Markdown.** Most Gmail mail is HTML. In a
  thread, each HTML part goes through pandoc and a small Lua filter, then
  is styled as in `markdown-view-mode` (from
  [markdown-mode](https://github.com/jrblevin/markdown-mode)): headings,
  bold, lists, quotes and code are styled, and the markup is hidden.
  Layout tables flatten to their cells. Quoted replies fold like
  plain-text citations. A message with a plain and an HTML part shows the
  HTML one.
- **Reading: no images, safe links.** The reader never shows or fetches
  images, and pandoc runs in its sandbox. An image shows as its alt text.
  Only `http`, `https` and `mailto` links open. `RET` on a link follows it
  instead of folding the message.
- **Sending: through lieer, with Gmail's two buttons.** Once you name
  your lieer directory, every message goes out through `gmi send`, and
  Gmail keeps the Sent copy. In the composer, `C-c C-c` sends and then
  archives the thread you reply to, as Gmail's "Send & archive".
  `C-c C-S-c` only sends. Nothing is archived if the send fails. The
  composer does not hard-wrap: each paragraph goes out as one line, and
  Gmail wraps it when it shows it.
- **Sending: your Markdown as HTML.** The text you write is read as
  Markdown, and pandoc makes an HTML version of it. The message goes out
  with both: your text exactly as typed, for notmuch and plain-text
  readers, and the HTML, which Gmail shows. `**bold**`, lists and links
  show in Gmail as such; quoted `>` lines show as a quote. `C-c C-h`
  sends one message as plain text only. See "Sending mail" below.
- **Threads: Gmail's conversations.** A list drops a thread as soon as
  you archive, trash or spam it, with no refresh. `d` moves a thread to
  Gmail's Trash (lieer syncs the tag `trash`; notmuch's own Delete adds
  `deleted`, which lieer would push as a label). Opening a thread marks
  it read and opens only its unread messages and its newest one. In a
  thread, `+`, `-`, `k`, `a` and `x` act on the whole thread. See
  "Gmail-like threads" below.
- **By sender: one newsletter at a time.** notmuch can only sort by date.
  A saved search whose name ends in ` (by sender)` lists its threads
  grouped by sender (display name, in alphabetical order, newest first
  within a group); Primary, Updates and Forums each come with one. `S` in
  any search buffer turns the grouping on or off for that buffer. Find
  the group of a newsletter, then tag or archive all of it at once.

Loading the package sets all of this up (hooks, advice, keys, defaults of
options and faces). It does not load notmuch: notmuch loads the first
time you run a notmuch command. An option or a face you set yourself
always wins over a default of this package.

## Tuning single packages

These touch notmuch.el only.

- **Part buttons only for attachments.** No `[ text/html ]` or
  `[ multipart/alternative ]` lines; PDFs, images and other attachments
  keep their buttons.
- **Calm colors**, as Gmail's dark theme. Dates, counts and tags are soft
  grey. On a dark background nothing is bold: an unread thread has a
  background one shade lighter, and each message header in a thread is a
  soft bar. A starred thread keeps the normal colors; the star marks it.
- **Centered text.** Notmuch's buffers (the hello screen, the search
  and tree lists, the threads) and the composer turn on
  [olivetti](https://github.com/rnkn/olivetti) when it is installed, in
  a column 140 wide. A search truncates its lines instead of wrapping
  them, so a long subject scrolls sideways and the columns stay lined
  up. The hello screen, the lists and the threads read one
  `text-scale-adjust` click larger than elsewhere (on the author's
  18-point font, about 22 points).
- **Clicking a result only moves point.** Notmuch opens a thread or
  message on a mouse click in the search and tree lists. Here a click
  places point as it does in any buffer, and `RET` opens the result.
- **A fixture extractor.** When an HTML message renders badly, one
  command writes a copy of it with all content replaced by filler of the
  same shape, for a bug report or a test. See "Fixture extractor" below.

## Requirements

- Emacs 30.1 or newer.
- notmuch, with the notmuch.el that comes with it. On macOS:
  `brew install notmuch`. notmuch.el is then in
  `/opt/homebrew/share/emacs/site-lisp/notmuch`
  (`gm/bagatelle-notmuch-notmuch-lisp-directory`). If notmuch.el is
  already on your `load-path` (a Linux package, for example), that is used
  instead. Do not install notmuch from MELPA: its version must match the
  `notmuch` command.
- pandoc (`brew install pandoc`; tested with 3.14).
- markdown-mode (installed as a dependency).
- lieer, to sync with Gmail and send through it. **[SETUP.md](SETUP.md)
  is a step-by-step guide to Gmail + notmuch + lieer on macOS**; do it
  first if you have no mail on disk yet.
- olivetti, optional.

## Install

This is my own setup:

```elisp
(use-package bagatelle--notmuch-lieer-pandoc-openrouter
  :vc (:url "https://github.com/gmarceau/emacs-bagatelle--notmuch-lieer-pandoc-openrouter"
       :rev :newest)
  :demand t
  :custom
  ;; Send mail through lieer from this directory, the one `gmi init'
  ;; made.  It has no default: the path names your own account.
  (gm/bagatelle-notmuch-lieer-directory "/opt/mail/you.gmail")
  :custom-face
  ;; A faint blue current line in the lists.  hl-line is a shared face:
  ;; it also colors hl-line-mode elsewhere (I use it only in notmuch).
  (hl-line ((t :inherit nil :background "#1c2b3d"))))
```

Replace `/opt/mail/you.gmail` with your lieer directory (the one
`gmi init` made; SETUP.md, step 5). Without it, everything works except
sending. The `hl-line` face is not the package's: drop the
`:custom-face` lines to keep your own current-line color.

`C-c m m` now opens notmuch.

One more thing in my setup is my own and not set by the package: a
Labels section on the hello screen (`notmuch-hello-sections`, with my
labels).

If notmuch.el is not where Homebrew puts it and not on your `load-path`,
set `gm/bagatelle-notmuch-notmuch-lisp-directory` before the package
loads (in your Customize file, or with use-package `:init`).

## Commands and keys

| Where | Key | Command |
|---|---|---|
| anywhere | `C-c m m` | `notmuch` |
| search buffer | `S` | `gm/bagatelle-notmuch-by-sender-toggle` |
| thread | `SPC` | `notmuch-show-advance` (never archives) |
| search buffer | `d` | `gm/bagatelle-notmuch-gmail-ux-search-trash-thread` |
| thread | `d` | `gm/bagatelle-notmuch-gmail-ux-show-trash-thread-then-next` |
| thread | `a` / `x` | `notmuch-show-archive-thread-then-next` / `notmuch-show-archive-thread-then-exit` (the whole thread) |
| thread | `+` / `-` | `gm/bagatelle-notmuch-gmail-ux-show-add-tag-thread` / `gm/bagatelle-notmuch-gmail-ux-show-remove-tag-thread` |
| thread | `k` | `gm/bagatelle-notmuch-gmail-ux-show-tag-jump-thread` |
| link in a thread | `RET`, `mouse-2` | `gm/bagatelle-notmuch-pandoc-follow-link` |
| composer | `C-c C-c` | `gm/bagatelle-notmuch-send-and-archive` |
| composer | `C-c C-S-c` | `notmuch-mua-send-and-exit` (send only; GUI Emacs only) |
| composer | `C-c C-h` | `gm/bagatelle-notmuch-pandoc-plain-mode` (this message without HTML) |
| notmuch-show buffer | – | `M-x gm/bagatelle-notmuch-scrub-message` |
| anywhere | – | `M-x gm/bagatelle-notmuch-scrub-file`, `M-x gm/bagatelle-notmuch-scrub-render-file` |

`C-c m m` is bound only if it is free: a binding you already have on
`C-c m m` or on `C-c m` stays. All the other keys are notmuch's own.

## Options

| Option | Default | What it does |
|---|---|---|
| `gm/bagatelle-notmuch-lieer-directory` | `nil` (sending not set up) | Your lieer directory; setting it sends mail through `gmi` |
| `gm/bagatelle-notmuch-notmuch-lisp-directory` | Homebrew's path | Where notmuch.el is |
| `gm/bagatelle-notmuch-use-olivetti` | `t` | Center notmuch's buffers and the composer with olivetti |
| `gm/bagatelle-notmuch-olivetti-body-width` | `140` | Width of that column; `nil` keeps your `olivetti-body-width` |
| `gm/bagatelle-notmuch-text-scale` | `1` | The hello screen, the lists and the threads read one text-scale click larger; `nil` keeps your size |
| `gm/bagatelle-notmuch-gmail-ux-trash-tags` | `("+trash" "-inbox")` | What `d` does to a thread |
| `gm/bagatelle-notmuch-by-sender-suffix` | `" (by sender)"` | End of the name of a saved search grouped by sender |
| `gm/bagatelle-notmuch-pandoc-link-prefixes` | http, https, mailto | The only links that open |
| `gm/bagatelle-notmuch-pandoc-send-html` | `t` | Send each message with an HTML part made from its Markdown; `nil` sends plain text only |
| `gm/bagatelle-notmuch-scrub-directory` | `nil` (current directory) | Where the scrub commands offer to write |

To group one of your own saved searches by sender, end its name in
` (by sender)` and wrap the query in parentheses so it differs from the
plain entry's query (otherwise both would share one buffer):

```elisp
(:name "Lists" :query "tag:lists")
(:name "Lists (by sender)" :query "(tag:lists)")
```

## Defaults it gives to notmuch and message.el

The package gives these options and faces of other packages my values.
It never undoes a choice of yours: an option keeps your value if you
saved it in Customize (before or after the package loads), or if it
already has a value that is not its standard one when the package loads.
A face keeps what you set in Customize or in a theme.

Reading (always):

| Option | Value |
|---|---|
| `notmuch-saved-searches` | Gmail's sidebar: Primary (`i`), Inbox (all tabs), Starred (`s`), Sent, Drafts, All Mail (`a`), Updates (`u`), Forums, then Primary, Updates and Forums ` (by sender)` |
| `notmuch-show-empty-saved-searches` | `t` |
| `notmuch-search-oldest-first` | `nil` (newest first) |
| `notmuch-tagging-keys` | notmuch's `k` menu, but Delete (`k d`) is `+trash -inbox`, not `+deleted -inbox` |
| `notmuch-multipart/alternative-discouraged` | `("text/plain")` (show the HTML part) |
| `notmuch-tag-formats` | hides `inbox`, `unread`, `sent`, `draft`, `attachment`, `signed`, `encrypted`, `important`, `personal`, `social`, `updates`, `forums`, `promotions`, `new`, `replied`, `passed`, `YELLOW_STAR`; `flagged` is a star |

Counts are unread messages, except Inbox (all tabs) and Drafts (all).
Gmail's tabs show up as the tags `personal`, `social`, `updates`,
`forums` and `promotions` once lieer is told to pull them (see SETUP.md,
step 5).

Sending (only when `gm/bagatelle-notmuch-lieer-directory` is set):

| Option | Value |
|---|---|
| `mail-user-agent` | `notmuch-user-agent` |
| `message-confirm-send` | `t` |
| `message-send-mail-function` | `message-send-mail-with-sendmail` |
| `sendmail-program` | `"gmi"` |
| `message-sendmail-extra-arguments` | `("send" "--quiet" "-t" "-C" "<your lieer directory>")` |
| `notmuch-fcc-dirs` | `nil` (Gmail keeps the Sent copy) |
| `notmuch-mua-send-hook` | `(notmuch-mua-attachment-check)` |

`--quiet` matters: any output from gmi reads as a failed send.

Faces (once notmuch loads): `notmuch-search-date`,
`notmuch-search-count` and `notmuch-tag-face` are grey (`#8a8f94`);
`notmuch-search-flagged-face` adds nothing; on a dark background
`notmuch-search-unread-face` is the background `#1f2224` and
`notmuch-message-summary-face` the background `#1f2225`. On a light
background those two keep notmuch's own look.

## Gmail-like threads

`bagatelle--notmuch-lieer-pandoc-openrouter-gmail-ux.el`. Where notmuch.el
surprises a Gmail user:

1. **Delete goes to Gmail's Trash.** lieer syncs only the tag `trash` to
   Gmail's Trash; any other tag becomes a Gmail label.
   - `d` in a search trashes the thread at point (`+trash -inbox`) and
     moves to the next line, as `a` does. With a region, every thread in
     it; `C-u d` takes them out of the Trash.
   - `d` in a thread trashes every message of it, then shows the next
     thread (or goes back to the list).
   - `k d` does the same through the `notmuch-tagging-keys` default of
     the main file.
   - Keep `trash` in your notmuch config's `search.exclude_tags`
     (SETUP.md does) so trashed mail stays out of searches.
2. **Opening a thread marks it read**, every message, open or
   collapsed. notmuch only marks a message read when point lands on it
   while it is open. `+ unread RET` marks the thread unread again, and
   it stays unread while the thread is open, even after `g`.
3. **Unread messages and the newest one are open**, the others
   collapsed. notmuch opens every message that matches the search: from
   the inbox, every inbox message, even old read ones. Point goes to the
   first open message. Messages in the trash or spam count only when the
   whole thread is.
4. **A list drops a thread as soon as it leaves the search.** After
   archive (`a`), trash (`d`, `k d`) or spam (`k s`), notmuch is asked
   which of the tagged threads still match the search, and the lines of
   the others go, with no refresh. Point stays on the next thread. In
   All Mail an archived thread still matches, so it stays; a trashed one
   goes. Lists grouped by sender keep their order. Archiving or trashing
   from a thread opened from a list removes its line too, after your
   next key in the list. Other tag changes (`+`, `-`, marking read)
   never drop lines; `g` refreshes as before.
5. **Tags in a thread apply to the whole thread**, as Gmail labels a
   conversation: `+`, `-` and the `k` menu tag every message; `a` and `x`
   archive the whole thread (as `A` and `X` do). `*` still tags every
   message.

Newest first in every list is a default of the main file
(`notmuch-search-oldest-first`). Threading itself stays notmuch's (see
"Known limits").

To get a notmuch default back, after the package loads:

| Behaviour | Undo |
|---|---|
| `d` | `(keymap-unset notmuch-search-mode-map "d")`, and the same in `notmuch-show-mode-map` |
| Opening a thread (2, 3) | `(remove-hook 'notmuch-show-hook #'gm/bagatelle-notmuch-gmail-ux--open-thread)` |
| Dropping lines (4) | `(advice-remove 'notmuch-search-tag #'gm/bagatelle-notmuch-gmail-ux--queue-search-tag)` and `(advice-remove 'notmuch-show-tag-all #'gm/bagatelle-notmuch-gmail-ux--queue-show-tag)` |
| Thread tagging (5) | bind `a`, `x`, `+`, `-`, `k` in `notmuch-show-mode-map` back to `notmuch-show-archive-message-then-next-or-next-thread`, `notmuch-show-archive-message-then-next-or-exit`, `notmuch-show-add-tag`, `notmuch-show-remove-tag`, `notmuch-tag-jump` |
| `k d` | set `notmuch-tagging-keys` in Customize |

## Files

The package is one package, `bagatelle--notmuch-lieer-pandoc-openrouter`,
in five Lisp files and two Lua filters:

| File | What it does |
|---|---|
| `bagatelle--notmuch-lieer-pandoc-openrouter.el` | The main file. Loads the three parts below, finds notmuch.el and checks its version, gives the defaults, `C-c m m`, `SPC` that never archives, sending, send and archive, the composer without hard wrap, olivetti and a larger text in every notmuch buffer. |
| `bagatelle--notmuch-lieer-pandoc-openrouter-pandoc.el` | HTML mail as Markdown, with `bagatelle--notmuch-lieer-pandoc-openrouter-pandoc.lua`: the pandoc conversion, the styling, safe links, part buttons only for attachments. And the other way when you send: your Markdown as an HTML part, with `bagatelle--notmuch-lieer-pandoc-openrouter-send.lua`. |
| `bagatelle--notmuch-lieer-pandoc-openrouter-by-sender.el` | Searches grouped by sender: the ` (by sender)` saved searches and the `S` key. |
| `bagatelle--notmuch-lieer-pandoc-openrouter-gmail-ux.el` | Gmail-like threads: `d` trashes, opening a thread marks it read and opens unread and newest, tags in a thread cover the thread, lists drop what leaves them. |
| `bagatelle--notmuch-lieer-pandoc-openrouter-scrub.el` | The fixture extractor, for bugs in the pandoc part. Loads the first time you run one of its commands. |

The three parts also work alone, without the main file and without each
other. Install the package as below, then require only the part you want:

```elisp
(use-package bagatelle--notmuch-lieer-pandoc-openrouter
  :vc (:url "https://github.com/gmarceau/emacs-bagatelle--notmuch-lieer-pandoc-openrouter"
       :rev :newest)
  :defer t)
(require 'bagatelle--notmuch-lieer-pandoc-openrouter-by-sender)
;; or
(require 'bagatelle--notmuch-lieer-pandoc-openrouter-pandoc)
;; or
(require 'bagatelle--notmuch-lieer-pandoc-openrouter-gmail-ux)
```

A part alone does not put notmuch.el on your `load-path`: do that
yourself if notmuch.el is not already there. A part alone gives none of
the defaults above; with the pandoc part alone, set
`notmuch-multipart/alternative-discouraged` to `("text/plain")` yourself
to always see the HTML part; with the Gmail-like part alone, `k d` keeps
notmuch's `+deleted` unless you set `notmuch-tagging-keys`. Each file's options are in its own
Customize group (`gm/bagatelle-notmuch-pandoc`,
`gm/bagatelle-notmuch-by-sender`, `gm/bagatelle-notmuch-gmail-ux`), which the main group
(`gm/bagatelle-notmuch`) also lists.

## Sending mail

With `gm/bagatelle-notmuch-lieer-directory` set:

1. Every way to write mail opens the notmuch composer: `r` and `R` in a
   thread, `m` on the hello screen, `C-x m`, and a `mailto:` link.
2. `C-c C-c` sends and archives; `C-c C-S-c` only sends. Both close the
   buffer, both first check for a missing attachment, then ask
   "Send message?".
3. message.el pipes the message to `gmi send`. If gmi fails or prints
   anything, the send stops with gmi's error and the message stays open.
4. The tag changes (`-inbox`, `+replied`) go to notmuch. lieer pushes them
   to Gmail at the next `gmi push`.

### Markdown as HTML

Each message you send from the notmuch composer goes out as
`multipart/alternative`, with two versions of your text. (Mail from other
message.el composers, such as Gnus or `report-emacs-bug`, stays plain
text.)

- `text/plain`: your text exactly as you typed it, for plain-text
  readers. notmuch shows this one when
  `notmuch-multipart/alternative-discouraged` is at notmuch's own
  default; with this package's default it shows the HTML one, as
  Markdown again.
- `text/html`: pandoc's HTML of it. Gmail shows this one.

The text is read as GitHub-flavored Markdown, and every line break stays a
line break. On the way:

- Quoted `>` lines become a quote, with the gray bar Gmail gives its own
  quotes. A line right after a quote is not part of it.
- The signature is Markdown like the rest: its lines stay lines and a
  URL is a link, but `*` or `#` at the start of a line make a list item
  or a heading. A line of only `-` or only `=` (such as `--`, `----` or
  `===`) right under a line of text stops
  the send, since Markdown would make that line a heading: leave a blank
  line above it (message.el does when it inserts your signature). In
  quoted text it is left alone.
- Raw HTML you type, such as `<b>`, shows as text, as in the plain
  version.
- Attachments come after the two versions, in `multipart/mixed`. Text
  after an attachment stops the send, since it would get no HTML version
  (`C-c C-a` attaches at point): move the attachment to the end.
- A body that starts with its own `<#multipart>`, `<#secure>` or `<#part>`
  tag is sent as written, with no HTML. A forwarded message in the body
  keeps its own text; only the text above it gets an HTML version.
- Code is not colored: that would need CSS, which mail does not carry.
- An image (`![logo](address)`) stops the send with an error. A path on
  your disk would be read and attached by mml.el, and a remote image
  would be fetched by the reader's mail client. Remove it, attach the
  file with `C-c C-a`, or send as plain text with `C-c C-h`.
- A line indented 4 spaces is code in Markdown, also right after a quote.
- A `>` line indented 4 spaces or more (a quote in a nested list item,
  or indented code) with a line of text right after it stops the send:
  Markdown would put that line inside the quote. Put a blank line after
  it.

Some mailing lists (the Linux kernel's, for one) refuse any message with
an HTML part: send to them with `C-c C-h`.

`C-c C-h` (`gm/bagatelle-notmuch-pandoc-plain-mode`) sends the message
in the composer as plain text only; the mode line shows `Plain`. Set
`gm/bagatelle-notmuch-pandoc-send-html` to `nil` to send every message
that way.

The HTML is made when you send, after "Send message?", in the copy of
the message that message.el encodes. The composer keeps your text: a
send you stop or that fails leaves it as you wrote it. If pandoc fails,
the send stops with pandoc's error. `C-c C-m P` (preview) shows both
parts as they will go out.

A `mailto:` link fills To, Subject, the body and other headers; nothing is
sent until you send. Known risk, kept on purpose: an MML tag in `?body=`,
such as `<#part filename="/some/file" disposition=attachment><#/part>`,
attaches that local file when you send. It shows in the compose buffer
before you send, so look at the buffer.

## Fixture extractor

When an HTML message renders badly, turn it into a test fixture with no
content (`bagatelle--notmuch-lieer-pandoc-openrouter-scrub.el`):

- `M-x gm/bagatelle-notmuch-scrub-message` in a notmuch-show buffer (or
  `M-x gm/bagatelle-notmuch-scrub-file` on a saved `.html` file) writes a
  copy where every text node, URL and attribute value is filler of the same
  shape: letters become `x`/`X`, digits `9`, spaces and punctuation stay.
  URLs keep their scheme. Structural tags and a few attributes (`colspan`,
  `rowspan`, `role`, `width`) are kept; `script`, `style`, forms and the
  like go with their contents. **Read the file before you share it.**
- `M-x gm/bagatelle-notmuch-scrub-render-file` shows an HTML file the way
  the reader renders it, to check that the copy still shows the defect.
- Known limits: libxml repairs broken markup while it parses, and defects
  that come from CSS do not survive.

## Known limits

- Images never show. Layout tables flatten to their cells.
- Grouping by sender uses display names: two senders with one name merge.
- notmuch groups threads by `References` and `In-Reply-To` only; Gmail
  also groups by subject. So a reply from a client that drops those
  headers starts a new thread in notmuch, and thread counts differ from
  Gmail's. notmuch has no option for this.
- A list's unread shading of a thread you just read updates at `g`.

## Tests

The tests use only synthetic mail, in a temporary Maildir with its own
notmuch config; they never touch your mail or the network. They need
notmuch, pandoc and markdown-mode (found in `package-user-dir`); tests
that need notmuch or pandoc are skipped without them. The tests of the
three parts (`test/…-pandoc-test.el`, `test/…-by-sender-test.el`,
`test/…-gmail-ux-test.el`) load only
their own file, and each checks that its file loads alone in
`emacs -Q --batch`. From the repo root:

```sh
for t in test/bagatelle--notmuch-lieer-pandoc-openrouter-*test.el; do
  emacs -Q --batch -l "$t" -f ert-run-tests-batch-and-exit
done
```

## License

GPL-3.0-or-later. See [LICENSE](LICENSE).
