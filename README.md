# emacs-bagatelle--notmuch-lieer-pandoc-openrouter

A *bagatelle* is a short, light piece of music, often a variation on
someone else's tune. This repo is one: my own tuning of, and glue between,
the tools in its name. [notmuch](https://notmuchmail.org/) reads and
searches the mail, [lieer](https://github.com/gauteh/lieer) syncs it with
Gmail and sends it, and [pandoc](https://pandoc.org/) turns HTML mail into
Markdown. [OpenRouter](https://openrouter.ai/) is planned and not written
yet. It is not the official repo of any of them, and it does not
re-implement them. The part after `--` names the tools it touches.

## What it does

- **HTML mail shows as Markdown.** In a thread, each HTML part goes
  through pandoc and a small Lua filter, then is styled as in
  `markdown-view-mode` (from [markdown-mode](https://github.com/jrblevin/markdown-mode)):
  headings, bold, lists, quotes and code are styled, and the markup is
  hidden. Layout tables flatten to their cells. Quoted replies fold like
  plain-text citations.
- **No images, safe links.** The reader never shows or fetches images. An
  image shows as its alt text. Only `http`, `https` and `mailto` links
  open (`gm/bagatelle-notmuch-pandoc-link-prefixes`). `RET` on a link follows it
  instead of folding the message.
- **Part buttons only for attachments.** No `[ text/html ]` or
  `[ multipart/alternative ]` lines; PDFs, images and other attachments
  keep their buttons.
- **Threads grouped by sender.** A saved search whose name ends in
  ` (by sender)` lists its threads grouped by sender (display name, in
  alphabetical order, newest first within a group). `S` in any search
  buffer turns the grouping on or off for that buffer. Use it to act on all
  the mail of one newsletter at once.
- **Send and archive, as in Gmail.** In the composer, `C-c C-c` sends and
  then archives the thread you reply to (removes `inbox` from every message
  of the thread). `C-c C-S-c` only sends. Nothing is archived if the send
  fails.
- **The composer does not hard-wrap.** Each paragraph goes out as one line,
  and Gmail wraps it when it shows it.
- **`SPC` in a thread never archives.** notmuch's default archives the
  thread when `SPC` reaches its end, and lieer would push that to Gmail.
  Here `SPC` only scrolls and moves on. To archive, use `a`, `A`, `x` or `X`.
- **Optional centering.** Threads and the composer turn on
  [olivetti](https://github.com/rnkn/olivetti) when it is installed
  (`gm/bagatelle-notmuch-use-olivetti`).
- **Fixture extractor.** When an HTML message renders badly,
  `M-x gm/bagatelle-notmuch-scrub-message` writes a copy of it with all
  content replaced by filler of the same shape, for a bug report or a test.
  See "Fixture extractor" below.

Loading the package sets all of this up (hooks, advice, keys). It does not
load notmuch: notmuch loads the first time you run a notmuch command.

## Files

The package is one package, `bagatelle-notmuch`, in four files:

| File | What it does |
|---|---|
| `bagatelle-notmuch.el` | The main file. Loads the two parts below, finds notmuch.el and checks its version, `SPC` that never archives, send and archive, the composer without hard wrap, olivetti. |
| `bagatelle-notmuch-pandoc.el` | HTML mail as Markdown, with `bagatelle-notmuch-pandoc.lua`: the pandoc conversion, the styling, safe links, part buttons only for attachments. |
| `bagatelle-notmuch-by-sender.el` | Searches grouped by sender: the ` (by sender)` saved searches and the `S` key. |
| `bagatelle-notmuch-scrub.el` | The fixture extractor, for bugs in the pandoc part. Loads the first time you run one of its commands. |

The two parts also work alone, without the main file and without each
other. Install the package as below, then require only the part you want
instead of `bagatelle-notmuch`:

```elisp
(use-package bagatelle-notmuch
  :vc (:url "https://github.com/gmarceau/emacs-bagatelle--notmuch-lieer-pandoc-openrouter"
       :rev :newest)
  :defer t)
(require 'bagatelle-notmuch-by-sender)   ; or bagatelle-notmuch-pandoc
```

A part alone does not put notmuch.el on your `load-path`: do that
yourself if notmuch.el is not already there. Each file's options are in
its own Customize group (`gm/bagatelle-notmuch-pandoc`,
`gm/bagatelle-notmuch-by-sender`), which the main group also lists.

## What it needs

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
- lieer, if you sync with Gmail and send through it. [SETUP.md](SETUP.md)
  is a step-by-step guide to Gmail + notmuch + lieer on macOS.
- olivetti, optional.

## Install

```elisp
(use-package bagatelle-notmuch
  :vc (:url "https://github.com/gmarceau/emacs-bagatelle--notmuch-lieer-pandoc-openrouter"
       :rev :newest)
  :demand t
  :bind ("C-c m" . notmuch))
```

Set `gm/bagatelle-notmuch-notmuch-lisp-directory` before the package
loads (in your Customize file, or with use-package `:init`) if notmuch.el
is somewhere else.

## Commands and keys

| Where | Key | Command |
|---|---|---|
| search buffer | `S` | `gm/bagatelle-notmuch-by-sender-toggle` |
| thread | `SPC` | `notmuch-show-advance` (never archives) |
| link in a thread | `RET`, `mouse-2` | `gm/bagatelle-notmuch-pandoc-follow-link` |
| composer | `C-c C-c` | `gm/bagatelle-notmuch-send-and-archive` |
| composer | `C-c C-S-c` | `notmuch-mua-send-and-exit` (send only; GUI Emacs only) |
| notmuch-show buffer | – | `M-x gm/bagatelle-notmuch-scrub-message` |
| anywhere | – | `M-x gm/bagatelle-notmuch-scrub-file`, `M-x gm/bagatelle-notmuch-scrub-render-file` |

All the other keys are notmuch's own.

## Options

| Option | Default | What it does |
|---|---|---|
| `gm/bagatelle-notmuch-notmuch-lisp-directory` | Homebrew's path | Where notmuch.el is |
| `gm/bagatelle-notmuch-use-olivetti` | `t` | Center threads and the composer with olivetti |
| `gm/bagatelle-notmuch-by-sender-suffix` | `" (by sender)"` | End of the name of a saved search grouped by sender |
| `gm/bagatelle-notmuch-pandoc-link-prefixes` | http, https, mailto | The only links that open |
| `gm/bagatelle-notmuch-scrub-directory` | `nil` (current directory) | Where the scrub commands offer to write |

## Left to your own config

This package sets no notmuch or message.el option. These are yours, in
your Customize file or with `setopt`. The values below are the ones I use
with a Gmail account synced by lieer in `/opt/mail/you.gmail`.

**Sending through lieer** (`gmi send` talks to the Gmail API; Gmail keeps
the Sent copy):

```elisp
(setopt mail-user-agent 'notmuch-user-agent
        message-confirm-send t
        message-send-mail-function #'message-send-mail-with-sendmail
        sendmail-program "gmi"
        ;; --quiet matters: any output from gmi reads as a failed send.
        message-sendmail-extra-arguments
        '("send" "--quiet" "-t" "-C" "/opt/mail/you.gmail")
        notmuch-fcc-dirs nil
        notmuch-mua-send-hook '(notmuch-mua-attachment-check))
```

**Always show the HTML part** of a message that has both a plain and an
HTML part:

```elisp
(setopt notmuch-multipart/alternative-discouraged '("text/plain"))
```

**Saved searches grouped by sender.** The name ends in ` (by sender)`.
Wrap the query in parentheses so it differs from the plain entry's query
(otherwise both would share one buffer):

```elisp
(setopt notmuch-saved-searches
        '((:name "Inbox" :query "tag:inbox" :key "i")
          (:name "Updates" :query "tag:inbox and tag:updates" :key "u")
          (:name "Updates (by sender)" :query "(tag:inbox and tag:updates)")))
```

Gmail's tabs show up as the tags `personal`, `social`, `updates`, `forums`
and `promotions` once lieer is told to pull them (see SETUP.md, step 5).

Also yours: a key for `notmuch`, colors (notmuch's faces), which tags to
hide (`notmuch-tag-formats`), and `olivetti-body-width`.

## Sending mail

1. Every way to write mail opens the notmuch composer: `r` and `R` in a
   thread, `m` on the hello screen, `C-x m`, and a `mailto:` link.
2. `C-c C-c` sends and archives; `C-c C-S-c` only sends. Both close the
   buffer, both first check for a missing attachment, then ask
   "Send message?".
3. message.el pipes the message to `gmi send`. If gmi fails or prints
   anything, the send stops with gmi's error and the message stays open.
4. The tag changes (`-inbox`, `+replied`) go to notmuch. lieer pushes them
   to Gmail at the next `gmi push`.

A `mailto:` link fills To, Subject, the body and other headers; nothing is
sent until you send. Known risk, kept on purpose: an MML tag in `?body=`,
such as `<#part filename="/some/file" disposition=attachment><#/part>`,
attaches that local file when you send. It shows in the compose buffer
before you send, so look at the buffer.

## Fixture extractor

When an HTML message renders badly, turn it into a test fixture with no
content (`bagatelle-notmuch-scrub.el`):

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
- notmuch groups threads by `References` and `In-Reply-To` only, so its
  thread counts differ from Gmail's.

## Tests

The tests use only synthetic mail, in a temporary Maildir with its own
notmuch config; they never touch your mail or the network. They need
notmuch, pandoc and markdown-mode (found in `package-user-dir`); tests
that need notmuch or pandoc are skipped without them. The tests of the
two parts (`test/bagatelle-notmuch-pandoc-test.el`,
`test/bagatelle-notmuch-by-sender-test.el`) load only their own file, and
each checks that its file loads alone in `emacs -Q --batch`. From the repo
root:

```sh
for t in test/bagatelle-notmuch-*test.el; do
  emacs -Q --batch -l "$t" -f ert-run-tests-batch-and-exit
done
```

## License

GPL-3.0-or-later. See [LICENSE](LICENSE).
