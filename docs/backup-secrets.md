# Secrets & config backup

Split model for the `backup` section of `docs/TODO.md`:

- **Keys → Bitwarden items.** Each secret is a proper vault item:
  `SSH key - id_ed25519` (private key as attachment), `SSH public keys`,
  `GPG secret keys` (armored export, one attachment per key),
  `GPG key passphrase - <keyid>` (only for passphrase-protected keys —
  passphrase-less keys export without a prompt and get no item), `GPG public keys`, `GPG revocation certs` (attachments), and one
  login item per password-store entry (`pass - <path>`), plus
  Thunderbird's saved logins — `Orange mail - guillaumecreusot@orange.fr`,
  `Posteo CardDAV - gcreusot@posteo.com` and the
  `Proton export OpenPGP passphrase` note (`scripts/tb-secrets-to-bw.sh`).
- **Config/state → Filen.** `ssh/` (config, known_hosts), `gnupg/`
  (gpg.conf, gpg-agent.conf, pubring.kbx, trustdb.gpg, crls.d), `keyrings/`
  (gnome-keyring binaries — app state, encrypted by the login password).

## Run (xps, interactive)

```zsh
bwu                          # unlock the vault (session key → env only)
scripts/secrets-to-bw.sh     # keys → BW items (pinentry per protected GPG key;
                              #  passphrase-less keys need `gpg --passwd` first)
scripts/config-to-filen.sh   # config tar → ~/backups + Filen /backups/xps-config
scripts/tb-secrets-to-bw.sh  # Thunderbird saved logins → BW + address books
                              #  → ~/Sync/85_MAIL (TB closed; re-run when
                              #  accounts change; --dry-run to preview)
```

First Filen run: invoke `filen` once interactively to authenticate; saved
credentials live in `~/.config/filen-cli` (persisted via impermanence).

## Restore (any machine)

From the Bitwarden web vault or CLI:

1. **SSH**: download attachment `id_ed25519` from `SSH key - id_ed25519`
   → `chmod 600 ~/.ssh/id_ed25519`
2. **GPG**: armored `gpg-secret-<keyid>.asc` attachments restore with
   `gpg --import` (the passphrase is in the matching
   `GPG key passphrase - <keyid>` item); raw `<keygrip>.key` attachments
   (passphrase-less keys) go straight into `~/.gnupg/private-keys-v1.d/`
   (keep the exact filename — GnuPG looks keys up by it). Restore
   `gpg-agent.conf` from the Filen archive into `~/.gnupg` **before the
   first gpg use** — the agent reads its config only at startup, and
   without it pinentry cannot prompt (passphrase-less keys answer the
   pinentry prompt with a plain Enter). Then
   `gpg-connect-agent reloadagent /bye`.
3. **pass**: `bw get password "pass - mail/posteo"`
4. **Thunderbird**: `bw get password "Orange mail - guillaumecreusot@orange.fr"`
   (imap+smtp), `bw get password "Posteo CardDAV - gcreusot@posteo.com"`
   (the DAV app password is separate from the account password);
   address-book vCards under `~/Sync/85_MAIL/thunderbird-addressbooks-*/`
   (Filen-synced; re-importable into any Thunderbird)

From Filen:

```
filen download /backups/xps-config/xps-config-<stamp>.tar
tar -xf xps-config-<stamp>.tar
cp -a xps-config-<stamp>/gnupg/. ~/.gnupg/
cp -a xps-config-<stamp>/ssh/. ~/.ssh/
cp -a xps-config-<stamp>/keyrings/. ~/.local/share/keyrings/
```

Verify against `MANIFEST.txt` inside the archive (per-file sha256).

## Notes

- The scripts never print secret values and never pass them as command-line
  arguments (stdin pipes only) — shell history stays clean.
- The GPG key passphrase is read hidden, verified against the primary key
  and stored as the `GPG key passphrase` item. Only the Bitwarden master
  password remains exclusively in your head — enable 2FA on the account.
- `id_ed25519` is currently passphrase-less; consider `ssh-keygen -p`.
- `~/backups` is tmpfs — the Filen copy is the persistent one.
