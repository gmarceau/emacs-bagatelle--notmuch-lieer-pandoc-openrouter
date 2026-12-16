# Gmail + notmuch + lieer on macOS

Local, searchable, two-way-synced copy of a Gmail account.
[lieer](https://github.com/gauteh/lieer) (`gmi`) syncs; notmuch indexes and tags.
Gmail labels and notmuch tags map both ways.

Tested: macOS, Homebrew, notmuch 0.40, lieer 1.6.
Replace `you@gmail.com` and `you.gmail` with your own.

**CHECK** lines are gates: run them, and stop if the result differs.

## 1. Install

```sh
brew install notmuch
brew deps notmuch | grep python        # note the Python version
```

lieer needs Homebrew's `notmuch2` module. Use a uv venv that sees Homebrew's
site-packages (set the interpreter to the Python found above):

```sh
uv venv --system-site-packages --python /opt/homebrew/bin/python3.15 ~/.local/share/lieer-venv
uv pip install --python ~/.local/share/lieer-venv/bin/python --no-deps lieer
uv pip install --python ~/.local/share/lieer-venv/bin/python \
    google_auth_oauthlib google-api-python-client tqdm
mkdir -p ~/.local/bin
ln -s ~/.local/share/lieer-venv/bin/gmi ~/.local/bin/gmi
```

**CHECK**

```sh
gmi --help | head -3     # usage text, no ImportError
notmuch --version        # notmuch 0.40 or newer
```

## 2. Mail directory outside `$HOME`

lieer puts every message in one flat `mail/cur/` (100k+ files for a big
mailbox). Keep it out of `~` so `find`, `rg`, `rsync` and backups of `~` skip it.

```sh
sudo mkdir -p /opt/mail && sudo chown "$USER" /opt/mail && chmod 700 /opt/mail
```

Time Machine users: `sudo tmutil addexclusion /opt/mail`.

Spotlight does not index `/opt` on a stock macOS, so nothing to configure.
If the second command below prints more than 0, add `/opt/mail` in System
Settings > Spotlight > Search Privacy (in the file picker, press Cmd+Shift+G
and type the path, since `/opt` is hidden).

**CHECK**

```sh
ls -ld /opt/mail                                     # drwx------ and your user
mdfind -onlyin /opt -count 'kMDItemFSName == "*"'    # 0: Spotlight ignores /opt
```

## 3. Google OAuth client

[Google Cloud console](https://console.cloud.google.com/):

1. New project, enable the Gmail API.
2. OAuth consent screen: add yourself as a user.
3. Credentials > Create OAuth client ID > Desktop app > download the JSON.

```sh
mkdir -p ~/.config/lieer && chmod 700 ~/.config/lieer
mv ~/Downloads/client_secret_*.json ~/.config/lieer/client_secret.json
chmod 600 ~/.config/lieer/client_secret.json
```

**CHECK**: `ls -l ~/.config/lieer/client_secret.json` shows `-rw-------`.

Notes: never commit this file or lieer's token. While the consent screen is
in Testing status, Google expires refresh tokens after 7 days; if `gmi`
fails authentication a week later, re-run `gmi auth`.

## 4. notmuch config

```sh
mkdir -p ~/.config/notmuch/default
cat > ~/.config/notmuch/default/config <<'EOF'
[database]
path=/opt/mail
mail_root=/opt/mail

[user]
name=Your Name
primary_email=you@gmail.com

[new]
tags=new;
ignore=/.*[.](json|lock|bak)$/

[search]
exclude_tags=deleted;spam;trash;

[maildir]
synchronize_flags=true

[index]
header.List=List-Id
EOF
$EDITOR ~/.config/notmuch/default/config    # set name and email
notmuch new
notmuch config set --database new.tags new
```

What matters:

- `path` is the parent of the lieer directory (step 5), so queries can use `path:you.gmail/mail/**`.
- `new.tags=new` replaces the default `unread;inbox` (lieer gets those from Gmail).
- `ignore` silences warnings about lieer's state files.
- `exclude_tags` hides spam and trash unless you pass `--exclude=false`.

**CHECK**

```sh
ls -d /opt/mail/.notmuch                  # exists
notmuch config get database.path          # /opt/mail
notmuch config get new.tags               # new
```

## 5. lieer directory

The **lieer directory** is an ordinary directory (not a git repository, and
there is no version history) that holds everything for one Gmail account:
lieer's settings and login token (hidden `.gmailieer.json` and
`.credentials.gmailieer.json`), its sync state (`.state.gmailieer.json`), and
the downloaded mail in `mail/` (a Maildir: `cur/`, `new/`, `tmp/`). One
directory per account. lieer's own docs call it a "repository".

`gmi` has no global config: it works on the current directory. Run it from
inside the lieer directory, or point at it with `-C PATH` after the action,
e.g. `gmi pull -C /opt/mail/you.gmail`. To skip typing it, wrap `gmi` in a
shell function that adds `-C`:

```sh
gmi() {
    [[ $# -eq 0 ]] && { command gmi; return; }
    local action="$1"; shift
    command gmi "$action" -C /opt/mail/you.gmail "$@"
}
```

```sh
mkdir -p /opt/mail/you.gmail && cd /opt/mail/you.gmail
gmi init --no-auth you@gmail.com
gmi set --ignore-tags-local new          # before the first push
gmi set --ignore-tags-remote ""          # before the first pull: keep Gmail's tabs as tags
gmi auth -c ~/.config/lieer/client_secret.json    # opens a browser
chmod 600 .credentials.gmailieer.json
```

`gmi set` changes lieer's settings for this directory (it saves them in
`.gmailieer.json`) and then prints all current settings. Run with no options,
it only prints them.

`--ignore-tags-local new` means: never push the local tag `new` to Gmail.
Without it lieer would create a Gmail label named `new` and put it on every
message that has the tag. If that already happened, delete the label in Gmail.

**CHECK**

```sh
cd /opt/mail/you.gmail && gmi set        # no options: just prints
```

Expect `Ignore tags (local) ....: {'new'}`, `Ignore labels (remote) ....:
set()` and `Account ....: you@gmail.com`.
Also: `ls -a` shows `.gmailieer.json`, `.credentials.gmailieer.json`, `mail/`.

`--ignore-tags-remote ""` empties lieer's default ignore list, which holds
Gmail's five category labels (`CATEGORY_PERSONAL`, `_SOCIAL`, `_PROMOTIONS`,
`_UPDATES`, `_FORUMS`).

- With it, the inbox tabs appear as the tags `personal`, `social`,
  `promotions`, `updates` and `forums`. You can search them, and changing one
  (`notmuch tag -updates +promotions -- ...`, then `gmi push`) moves the
  message to another tab.
- Left at the default, tabs are not pulled, and a pushed tab tag can be added
  but never removed.
- Already pulled with the default? Push everything first (a pull overwrites
  unpushed local tag changes), set the option, then run `gmi pull -f` once.
  It re-reads the labels of every message (about 30 to 40 minutes for a large
  mailbox) and downloads only mail you do not have yet.

## 6. Initial pull

```sh
cd /opt/mail/you.gmail
caffeinate -i gmi pull
```

Expect about 9 messages/s (around 30k messages per hour). Spam and trash
are included.

- Plugged in, lid open (`caffeinate -i` does not stop lid-close sleep).
- Do not run `notmuch new`, `notmuch tag` or another `gmi` meanwhile.
- Interrupted: `gmi pull --resume`. Plain `gmi pull` starts over.
- `gmi pull --limit N` is refused on a fresh lieer directory (`remove_local_messages` is on).
- Skip `-v`: it prints every change.

**CHECK**: the last lines read `pull: complete, removing resume file`.

lieer indexes each message into notmuch as it downloads, so this prints
`No new mail` and that is correct:

```sh
notmuch new
```

## 7. Verify the mailbox

```sh
cd /opt/mail/you.gmail
ls mail/cur | wc -l                                  # A: files on disk
notmuch count --exclude=false --output=files '*'     # B: must equal A
notmuch count --exclude=false                        # messages, slightly below B
notmuch count --output=threads tag:inbox             # C
notmuch search --output=tags '*'                     # your Gmail labels
```

**CHECK**

- A equals B. (Plain `notmuch count` is lower by the number of spam and trash
  messages. That is the `exclude_tags` setting, not a failed index.)
- C is within a few of the Inbox conversation count in Gmail (add up the
  Inbox tabs; Gmail counts conversations, not messages).
- The tag list contains your Gmail labels.
- `notmuch count --output=threads tag:inbox and tag:updates` is close to the
  size of the Updates tab in Gmail. If it prints 0, the category labels were
  not pulled: see "Already pulled with the default?" in step 5.

Clear the `new` tag once; it is local only:

```sh
notmuch tag -new -- tag:new
```

**CHECK**: `notmuch count tag:new` prints `0`.

That touched every message, so the next `gmi push` re-checks all of them
against Gmail ("receiving metadata", 30 to 40 minutes for a large
mailbox, nothing is changed in Gmail). Do it now rather than in the middle
of step 8. Pull first, so lieer knows Gmail's latest state, and leave Gmail
alone while it runs:

```sh
cd /opt/mail/you.gmail
gmi pull
caffeinate -i gmi push 2>&1 | tee /tmp/gmi-push.log
```

lieer saves its "caught up" marker only when a push finishes with nothing
skipped. If Gmail changed a message while the push ran (new mail, something
you did in Gmail), lieer skips that message, prints
`push: not all changes could be pushed, will re-try at next push.`, and does
not save the marker. The next push then starts over from 0.

**CHECK**: the last lines of the push are the `remote historyId` line, with
no `not all changes could be pushed` before it. If that line appears, see
which messages were skipped with `grep '^update' /tmp/gmi-push.log`, then
run `gmi pull` and `gmi push` again.

Later pushes take seconds. Ctrl-C is safe; it only loses the work done so far.

## 8. Tag round trip

Tag one inbox message, push, and look for the label in Gmail:

```sh
cd /opt/mail/you.gmail
gmi pull
notmuch tag +gmi-test -- "$(notmuch search --output=messages --limit=1 tag:inbox)"
gmi push
```

**CHECK**: `push` prints `pushing, 1 changed` (and `creating label: gmi-test`
the first time). In Gmail, search `label:gmi-test`: exactly one message.

Remove it again:

```sh
gmi pull
notmuch tag -gmi-test -- tag:gmi-test
gmi push
```

**CHECK**: no `not all changes could be pushed` line. In Gmail,
`label:gmi-test` finds nothing. Delete the empty label in Gmail by hand;
lieer never deletes labels.

The `gmi pull` before each push is required. The first push changed the
message in Gmail, so Gmail's copy is newer than your last pull, and lieer
refuses to overwrite it (`update: remote has changed, will not update`,
then `not all changes could be pushed`).

The order is always **pull, tag, push**. A pull overwrites local tags with
Gmail's on any message that changed in Gmail, and silently drops tag changes
you had not pushed yet. Do not leave tag changes unpushed across a pull, and
do not tag first and then run `gmi sync` (it pulls first).

## Daily use

```sh
cd /opt/mail/you.gmail
gmi pull                                 # Gmail -> local
notmuch tag ...                          # your tag changes
gmi push                                 # local -> Gmail
```

`gmi sync` is pull then push; use it only when nothing is waiting to be
pushed.

Every message that a pull brings in is tagged `new` (from `new.tags`; it is
local only and never pushed). Use it as a "not looked at yet" marker, or
clear it when you are done: `notmuch tag -new -- tag:new`. Clearing it
touches those messages, so the next push re-checks them (quick for a few).

- Run at least weekly: after the saved history id expires (about a week),
  lieer silently does a full pull.
- Scripts and schedulers: use absolute paths to `gmi`, `notmuch` and the venv Python.
- Back up tags (write outside `/opt/mail`):
  `notmuch dump > ~/notmuch-tags.txt`. Restore: `notmuch restore < ~/notmuch-tags.txt`.

## Recovery

| Problem | Fix |
| --- | --- |
| Mail files lost | `gmi pull -f` |
| notmuch database lost | `notmuch new`, then `notmuch restore < dump`, or `gmi pull -f` for labels |
| Authentication fails | `cd` into the lieer directory, `gmi auth -c ~/.config/lieer/client_secret.json` |
| `gmi init` ran in the wrong directory | move `.gmailieer.json`, `.credentials.gmailieer.json`, `.state.gmailieer.json`, `mail/` into the lieer directory |
