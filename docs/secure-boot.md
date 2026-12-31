# Secure Boot — signed chain via Lanzaboote (xps)

Runbook and as-built record for `boot.secureBootChain`
(modules/common/secure-boot.nix), the security-review TODO item "Deploy a
signed Secure Boot chain". **Deployed and verified live on xps 2026-12-31.**
Server rollout pending (phase 3).

## Status (verified live 2026-12-31)

- `bootctl status`: `Secure Boot: enabled (deployed)`, `Measured UKI: yes`,
  `Measured OS: yes`, booted entry = signed UKI generation 414 via lanzastub.
- `sbctl verify`: every bootable ESP artifact signed (both bootloader paths +
  all per-generation UKIs). One expected `✗`: lzbt's own unreferenced kernel
  copy in `EFI/nixos/` (upstream docs call unsigned kernel copies there
  expected).
- TPM auto-unlock re-enrolled against the post-SB PCR 7; ~2 s unlock verified
  in journal (`Starting/Finished Cryptography Setup for cookieluks`, no
  password-agent interaction).
- Keys backed up offline (see Recovery).

## Why

- The ESP was offline-modifiable: anyone booting a USB stick could replace the
  bootloader/kernel. The `umask=0077` ESP mount only helps while the OS runs.
  Secure Boot makes the firmware verify every boot artifact's signature.
- The old TPM token was `--tpm2-pcrs=7` only (docs/nixos-install.md §4b): PCR 7
  measures SB state + key databases, so with SB disabled and factory keys it
  bound to nothing meaningful — and any key/SB change invalidates it (seen
  live: two passphrase prompts during deployment).

## How it works

- Lanzaboote replaces the stock installer via nixpkgs' `boot.loader.external`
  hook: `system.build.installBootLoader` = `lzbt`, run **at switch time on the
  host**, installing a sbctl-signed systemd-boot (both `EFI/systemd/` and the
  `EFI/BOOT/BOOTX64.EFI` fallback path) plus **one signed UKI per generation**
  in `EFI/Linux/` (auto-discovered by systemd-boot, sort-key `lanza(b)ote`,
  newest first, `default nixos-*` resolves to the newest). Boots via
  **lanzastub** (lzbt's custom stub). Builds never need the keys; switches do
  (since phase 1b, a missing key fails the switch loudly).
- Keys live in `/var/lib/sbctl` (sbctl default layout), persisted via
  impermanence (`var-lib-sbctl.mount`).
- **Empirical, contradicts upstream docs:** the key-minting services
  (`generate-sb-keys`, `prepare-sb-auto-enroll`) are started by
  switch-to-configuration at switch time, not at first boot — keys existed
  minutes after the switch, before any reboot.
- Microsoft keys are enrolled alongside ours (`--microsoft`) so Option ROMs
  keep loading; tradeoff accepted: firmware also trusts MS-signed bootloaders.

## As-built deploy record (what actually happened, in order)

1. **Switch** (gen 414): lzbt install ran with `allow-unsigned true` (keys
   absent); switch-to-configuration started the two one-shot services
   immediately → keys minted into `/var/lib/sbctl`, `PK/KEK/db.auth` exported
   to `loader/keys/auto/` (with Microsoft vendor keys), lzbt re-ran and signed
   all ESP artifacts. Journal: "systemd-boot is not signed. Replacing it with
   a signed binary… Successfully installed Lanzaboote."
2. **Leftover cleanup** (lzbt does NOT remove standard-installer artifacts):
   deleted the 10 stale `loader/entries/*.conf` Type#1 entries (their kernel
   files had already been replaced by lzbt — bootctl showed "No such file or
   directory", so they were broken, not bootable) and the unsigned
   `EFI/systemd/systemd-boot-fallbackx64.efi`. Left lzbt's own
   `EFI/nixos/kernel-7.4-*.efi` + initrd copy (unreferenced; expected unsigned
   per upstream docs). Note for globbing: root-only `/boot` needs
   `sudo sh -c '…'` — the user shell cannot expand those globs.
3. **Key backup** (before any firmware change): `tar /var/lib/sbctl | age` to
   both sops recipients → Filen `/90_BACKUPS/sbctl-keys-20261231.tar.gz.age`;
   round-trip download + decrypt with the on-machine sops key verified.
4. **First reboot**: booted the signed UKI fine, measured boot active — but SB
   still disabled. Cause: firmware was in **User Mode with factory Dell keys**,
   so the boot-time enrollment (systemd-boot `secure-boot-enroll=force` + ESP
   auth files) could not write our keys (updates must be signed with the
   existing PK, which we don't have).
5. **BIOS visit 1** (F2 → Secure Boot → Custom/Expert Key Management): deleted
   PK/KEK/db (left dbx) → firmware entered Setup Mode. Reboot → **LUKS
   passphrase prompt** (clearing keys changed PCR 7 — expected).
6. **OS enrollment**: `sudo sbctl enroll-keys --microsoft` → success.
   `sbctl status`: Setup Mode disabled, vendor keys = `microsoft` (factory
   keys gone, ours + MS in).
7. **BIOS visit 2**: Custom Mode + **Secure Boot Enable** → save. Reboot →
   **`Secure Boot: enabled (deployed)`** + LUKS passphrase prompt again (PCR 7
   changed a second time — expected, second and last prompt).
8. **TPM re-enroll** (only now, against the final state):
   `sudo systemd-cryptenroll --wipe-slot=tpm2 --tpm2-device=auto --tpm2-pcrs=7
   /dev/disk/by-partlabel/disk-main-luks` (new token slot 2, old slot 1 wiped;
   passphrase asked once to authorize). Reboot → **auto-unlock ~2 s**, no
   prompt. Chain complete.

## Phase 1b — hardening (commit `vibe/secure-boot-phase1b`)

`autoGenerateKeys`/`autoEnrollKeys`/`allowUnsigned` all false + boot editor
false: a missing key now fails the switch loudly instead of silently minting a
new trust root or installing unsigned artifacts; no per-boot re-enroll
attempts; boot menu editor disabled. The next switch exercises the
signed-install path with keys present. The ESP `loader/keys/auto/*.auth` files
become inert (`secure-boot-enroll` drops from loader.conf) and can be deleted.

## Phase 2 — measured boot (optional, NOT enabled)

`boot.secureBootChain.measuredBoot = { enable = true; pcrs = [ 7 ]; luksDevice
= "/dev/disk/by-partlabel/disk-main-luks"; }` — systemd-pcrlock predicted
policy + autoCryptenroll replaces the raw PCR-7 token. Constraint on this pin
(systemd 262.2 < 263): `configurationLimit` capped at **4** (module sets it
automatically). PCRs 1/2/3 flagged flaky upstream; consider adding 0 and 4
after watching a few rebuilds. Verified as a pure flag flip via extendModules
probe (no assertion failures, auto-cryptenroll carries the exact wipe+enroll
command).

## Phase 3 — server (pending)

Flip `boot.secureBootChain.enable` in hosts/server/configuration.nix, then
follow the as-built record above with the MSI B550 firmware (fTPM; expect the
same factory-key clearing requirement). Headless: have the LUKS passphrase and
a monitor/keyboard attached for the BIOS visits. Verify the LUKS device path
with `lsblk` first (server also has `medialuks`, which is NOT enrolled).
`make server-switch` runs the install hook on the target — keys must exist
there before any switch (phase 1b semantics).

## Recovery

- **Offline key backup**: Filen `/90_BACKUPS/sbctl-keys-20261231.tar.gz.age`,
  age-encrypted to both sops recipients (`&primary` + `&backup` in
  `.sops.yaml`); round-trip decrypt verified 2026-12-31. Restore:
  `age -d -i <sops key> … | tar -C /var/lib -xzf -` then re-switch to re-sign.
- **LUKS passphrase**: untouched throughout; always works.
- **Firmware**: BIOS "Restore Factory Keys" undoes key changes; with SB
  disabled in BIOS the machine always boots regardless of key state.
- **Wrong PCR state**: boot with passphrase, re-run the step-8 cryptenroll.

## Known residuals / follow-ups

- The only NVRAM boot entry points to `EFI/Boot/BOOTX64.efi` (fallback path) —
  signed and working; optionally create a proper entry with `efibootmgr`
  (not installed; `nix shell nixpkgs#efibootmgr`).
- `bootctl list` shows stale "Reported by Boot Loader (absent)" entries —
  harmless LoaderEntries efivars cruft.
- Direct eval of `environment.persistence."/persist"` throws a
  removed-`method`-option error on main too (pre-existing home-manager
  `home.persistence` drift; toplevel evals/builds unaffected).
- fwupd is not enabled on xps; if it ever is, the lanzaboote module auto-signs
  its EFI app for capsule updates.
