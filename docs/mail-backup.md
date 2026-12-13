# mail-backup — weekly mail + Thunderbird profile backup

Declarative source: `modules/home/cookiegigi/programs/backup.nix`
(`mail-backup.service` + `mail-backup.timer`, both home-manager user units).

## What it does

Every **Sunday 03:00** (`Persistent = true`: a missed run fires on the
next wake — or at next boot when powered off, via the persisted stamp
dir), one oneshot service runs two independent phases and drops two tars
into `~/Sync/85_MAIL/` — from there the existing filen-cli two-way sync
carries them to the cloud (see `docs/filen.md`):

| Tar | Content | Typical size |
|---|---|---|
| `mail-YYYYMMDD.tar.zst` | Both IMAP accounts (posteo, orange) as a Maildir pulled by mbsync into `~/.local/share/mail-backup/` | ~350 MB |
| `thunderbird-profile-YYYYMMDD.tar.zst` | `~/.thunderbird` minus `*/ImapMail`, `*/global-messages-db.sqlite*`, `*/cache2` (the retired `4wex219j.default` profile was deleted 2026-12-06 — see `docs/thunderbird.md`) | ~15 MB |

Rotation keeps the newest **8** of each (~2 months); deletions propagate to
the Filen trash, so a mail deleted on the server stays recoverable from any
of the last 8 weekly mail tars.

- **Phase 1 (mail)** runs with Thunderbird up: mbsync is an independent,
  read-only IMAP session. Channels are pull-only mirrors
  (`Sync PullNew PullGone PullFlags` + `Expunge Near`): the servers are the
  masters and the local Maildir can never push anything upstream. A failed
  pull still tars the staging area (last known good state) and warns in the
  journal.
- **Phase 2 (profile)** SIGTERMs the background mail engine, waits up to
  30 s (never SIGKILLs — a killed sqlite is the corruption this backup
  exists to prevent), tars, then restarts TB in its own user unit
  (`systemd-run --user --collect --unit=thunderbird-mail-engine`). The niri
  window rule parks the window back on the `mail` workspace. The quickshell
  watchdog toast may flash once during the ~15 s gap — harmless.

## Credentials

The IMAP passwords live in `secrets/mail.yaml` (sops, age-encrypted with
the repo's two recipient keys) and are deployed at boot by sops-nix to
`/run/secrets/{posteo-imap,orange-imap}` (tmpfs, 0400, owner cookiegigi).
mbsync reads them via `PassCmd "cat /run/secrets/…"`. The usual `pass`
convention cannot be used here: a 03:00 timer cannot answer a gpg pinentry.

Rotate a password after changing it on the server:

```
sudo nix run .#edit-secrets -- secrets/mail.yaml   # edit, save
sudo nixos-rebuild switch --flake .#xps            # redeploy
```

## Restore

**Mail lost on the server / account gone** (the mail tar is a portable
Maildir; every message is one file under `cur/`/`new/`):

```
mkdir ~/restore-mail && tar -C ~/restore-mail -xf mail-YYYYMMDD.tar.zst
```

Then import the Maildir anywhere: Thunderbird's `ImportExportToolsNG`,
`doveadm` on a server, mutt, or plain `grep`/`rg` over the RFC822 files.
Messages are byte-identical to the server except for two documented
conventions: LF line endings (Maildir standard) and an `X-TUID:` header
mbsync inserts per message (ignore or strip on import).

**Profile lost / TB update broke it** (TB must be closed):

```
pkill -TERM -f '\.thunderbird-wrapped'
rm -rf ~/.thunderbird/cookiegigi   # the broken copy
tar -C ~/.thunderbird -xf thunderbird-profile-YYYYMMDD.tar.zst
thunderbird &                      # logins, abook, calendar, prefs, theme back
```

Restores as of the last Sunday — mail received since then still lives on
the servers.

**Machine lost**: rebuild from this repo, log into Filen in any browser,
download the tars from `85_MAIL/`.

## Layout notes

- Posteo folders are nested dirs (`02 - Area/assurance/…`): posteo's IMAP
  delimiter is `.` and isync's `SubFolders Verbatim` maps it to real
  directories.
- Orange nests every folder under `INBOX/` server-side; Verbatim flattens
  those children to the Maildir top level (`orange/CAF/`, not
  `orange/INBOX/CAF/`). Cosmetic only — all folders and messages are there.
- Orange's folder names carry accents (`Entrée`) decoded from IMAP
  modified-UTF-7.

## Verification (how the config was proven, 2026-12-06)

First pull against both live servers with the exact deployed config
(creds redirected to a throwaway): **90/90 folders** matched per-folder
message counts (posteo 2824, orange 1205), a re-run transferred zero
deltas (fixed point), and 6 byte-level spot checks (largest message of
Sent/Archive.Proton/Trash/INBOX/Loyers) were content-identical after
accounting for CRLF and `X-TUID`. TB's own `ImapMail` cache is excluded by
design: it is a profile-bound, drifting offline copy, not a backup.
