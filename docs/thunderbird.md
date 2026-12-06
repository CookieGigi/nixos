# thunderbird

Graphical mail client for the Posteo account, used when HTML rendering or
inline images matter more than a terminal workflow.

- Upstream: <https://www.thunderbird.net>
- Package: `pkgs.thunderbird`
- Module: `modules/home/cookiegigi/programs/thunderbird.nix`
- Profile: `~/.thunderbird`

## Why thunderbird

`neomutt` is fast and keyboard-driven, but it delegates HTML to `w3m -dump`,
which intentionally strips images and shows only alt text like `[Image 1]`.

Thunderbird is the fallback for rich newsletters, verification emails with
inline images, and anything that needs to look like a web page.

## Shared secret material

Thunderbird uses its own OpenPGP engine (RNP), not `gpg`. The first time you
compose or read encrypted mail it will offer to import your GnuPG secret key
from `~/.gnupg`. After importing, the key is also stored inside the Thunderbird
profile, so the profile backup becomes important.

The mailbox password is still in `pass show mail/posteo`; you can paste it
during account setup or configure Thunderbird to look it up with an
OS-keyring integration later.

## Setup

1. Rebuild and launch Thunderbird:
   ```sh
   sudo nixos-rebuild switch --flake .#xps
   thunderbird
   ```

2. Add the Posteo account through the first-run wizard:
   - Name: `gcreusot@posteo.com` (or leave the display name empty)
   - Email: `gcreusot@posteo.com`
   - Password: `pass show mail/posteo`
   - Thunderbird should auto-detect Posteo IMAP/SMTP settings.

3. For OpenPGP:
   - Settings → End-To-End Encryption → OpenPGP Key Manager.
   - Import the existing GnuPG key from `~/.gnupg` (fingerprint
     `AA1D 7C39 6291 AE68 384F B36B 3CAE 98FF EDCE 1EF1`).

## Persistence

The profile is persisted under `home.persistence."/persist"` as `~/.thunderbird`.
Mail itself is server-side (Posteo IMAP) since the 2026-12-05 migration —
the entire ProtonMail history lives in the Posteo folders (`02 - Area.*`,
`04 - Archive.*`, `04 - Archive.Proton` for Proton's old `Archive` sweep,
merged `Sent`/`Drafts`/`INBOX`; Proton `Spam`/`Trash` deliberately not
migrated), so a lost profile only loses account config and caches.
The old profile `4wex219j.default` (178M) was deleted 2026-12-06 with no
archive copy — everything in it was regenerable (152M orange `ImapMail`
cache, gloda index), already backed up elsewhere (passwords → Bitwarden,
address books → `~/Sync/85_MAIL/thunderbird-addressbooks-20261205`,
calendar-data held 0 events), or dead: `openpgp.sqlite` only carried
key-acceptance records (no key material), and `secring.gpg`'s RSA-3072
key `0xA7CD68BC41906371` was a same-day twin of the live profile's own
key, created 18 min earlier and bound to the retired identity, with a
passphrase recorded nowhere on this box — never usable, never used.
The live profile's OpenPGP key is `0x30EE3134842D2C83` (uid
`gcreusot@posteo.com`, created 2026-11-05 by the key wizard, bound via
`mail.identity.id1.openpgp_key_id`); its passphrase is likewise stored
nowhere on this box — `encrypted-openpgp-passphrase.txt` in the profile
is the ProtonMail-export passphrase (Bitwarden note "Proton export
OpenPGP passphrase"), not the key's.
