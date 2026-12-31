# Secure Boot — signed chain via Lanzaboote

Runbook for `boot.secureBootChain` (modules/common/secure-boot.nix), the
implementation of the security-review TODO item "Deploy a signed Secure Boot
chain". xps first (phase 1–2), server after (phase 3).

## Why

- The ESP was offline-modifiable: anyone booting a USB stick could replace the
  bootloader/kernel and own the machine (LUKS passphrase phishing, persistent
  implants). The `umask=0077` ESP mount (2026-12-15) only helps while the OS is
  running. Secure Boot makes the firmware verify every boot artifact's
  signature against enrolled keys.
- The TPM auto-unlock token was enrolled with `--tpm2-pcrs=7` only
  (docs/nixos-install.md §4b). PCR 7 measures Secure Boot *state* only; with SB
  disabled it is constant, so the token bound to nothing measured. Enabling SB
  changes PCR 7, so the old token stops working until re-enrolled — phase 1
  handles this manually, phase 2 replaces it with a predicted pcrlock policy.

## How it works (architecture)

- Lanzaboote replaces the stock systemd-boot installer through nixpkgs'
  `boot.loader.external` install hook: `system.build.installBootLoader` is
  `lzbt`, which runs **at switch time on the host** and installs a
  sbctl-signed systemd-boot plus **one signed UKI per generation** to the ESP.
  Toplevel *builds* never need the keys; only `switch` does (and only once
  `allowUnsigned` is off — see phase 1b).
- Keys live in `/var/lib/sbctl` (sbctl layout), persisted via impermanence.
  `autoGenerateKeys` creates them on first boot (`generate-sb-keys.service`,
  conditioned on the keys dir being absent).
- `autoEnrollKeys` exports PK/KEK/db.auth to `loader/keys/auto/` on the ESP and
  sets `secure-boot-enroll = "force"` in loader.conf
  (`prepare-sb-auto-enroll.service`); **systemd-boot itself enrolls the keys
  into the firmware at the next boot** — no manual firmware-setup key entry.
  Microsoft keys stay included (upstream default): some Option ROMs (GPU GOP
  drivers) are Microsoft-signed and would fail to load otherwise. Tradeoff
  accepted: the firmware also trusts Microsoft-signed bootloaders.
- `autoReboot` is deliberately off: every reboot in this runbook is a
  deliberate, verified step.
- Measured boot (phase 2) uses systemd-pcrlock: the policy *predicts* PCR
  values per generation and is re-predicted at every switch, so binding PCR 4
  (boot loader measurements) does not break unlock on rebuilds the way a raw
  `--tpm2-pcrs=4` enrollment would.

Verified premises on xps (2026-12-31): systemd-boot 262.2 with the
"Enroll SecureBoot keys" feature; running kernel has `MODULE_SIG=y` without
`SIG_FORCE` and `LOCK_DOWN_KERNEL_FORCE_NONE` (no EFI-SB-triggered lockdown),
so **enabling SB does not break the NVIDIA driver** — but kernel modules remain
unverified post-boot (no native module-signing in this nixpkgs pin; accepted
limitation). fwupd is not enabled on xps; if it ever is, the lanzaboote module
auto-signs its EFI app for capsule updates.

## Phase 1 — signed chain (config merged, live window)

Config state: `boot.secureBootChain.enable = true` on xps only; server import
is inert. First switch runs with keys absent and `allowUnsigned` defaulting to
true (it follows `autoGenerateKeys`), so the install succeeds unsigned.

1. Pre-flight (sudo window):
   - `efibootmgr -v` — note the current entries. bootctl showed the machine
     booting via the fallback path `EFI/Boot/BootX64.efi`; the lzbt install
     should leave a proper NVRAM entry — verify afterwards.
   - Confirm the LUKS passphrase works (it is the recovery path for every step
     below): the passphrase slot is never touched by any of this.
2. `sudo nixos-rebuild switch --flake .#xps` (from the merged main). The switch
   runs `lzbt install`: signed systemd-boot + signed UKIs are installed
   (unsigned on this first run — keys do not exist yet). SB is still disabled
   in firmware, so nothing changes at boot yet.
3. Reboot. On this boot:
   - `generate-sb-keys.service` creates the keys in `/var/lib/sbctl`.
   - `prepare-sb-auto-enroll.service` exports the .auth files to the ESP and
     re-runs lzbt, now signing everything.
   - Verify: `systemctl is-active generate-sb-keys prepare-sb-auto-enroll`
     (both active), `sudo sbctl verify` (ESP artifacts signed), and
     `sudo ls /var/lib/sbctl/keys` (PK/KEK/db present).
4. **Back up the keys offline before enrolling** (they are the trust root):
   encrypt `/var/lib/sbctl` (e.g. `sudo tar -C /var/lib -czf - sbctl | age -r
   <recipient> > sbctl-keys.tar.gz.age`) into Bitwarden as a secure note /
   Filen `90_BACKUPS`, same pattern as `scripts/secrets-to-bw.sh`. Record where
   the copy lives in this doc's Recovery section.
5. Reboot. systemd-boot sees `loader/keys/auto/*.auth` +
   `secure-boot-enroll=force` and enrolls the keys into the firmware during
   this boot. If the firmware refuses (some Dells want "Custom Mode" or a
   key-restore first), enter firmware setup, restore/clear factory keys, and
   retry — the .auth files stay on the ESP.
6. Verify SB is active: `bootctl status` must show `Secure Boot: enabled`,
   `Measured UKI: yes`. `sudo sbctl status` should show the enrolled keys.
   Reboot once more and confirm the machine still boots unattended (TPM
   auto-unlock will FAIL here — expected, next step).
7. Re-enroll the TPM token against the new PCR 7 (SB now enabled):
   `sudo systemd-cryptenroll --wipe-slot=tpm2 --tpm2-device=auto --tpm2-pcrs=7
   /dev/disk/by-partlabel/disk-main-luks` (unlock with the passphrase when
   prompted). Reboot and confirm auto-unlock works again. This token is the
   same weak PCR-7-only binding as before — phase 2 replaces it.

## Phase 1b — fail loud on missing keys (after step 6 verified)

In modules/common/secure-boot.nix set, inside the `boot.lanzaboote` attrset:

```nix
autoGenerateKeys.enable = false;
allowUnsigned = false;
```

Then every switch hard-fails if `/var/lib/sbctl` keys are missing instead of
silently installing unsigned artifacts or minting a new trust root. Keep the
offline key backup current if keys are ever rotated.

## Phase 2 — measured boot (pcrlock + autoCryptenroll)

Replaces the manual PCR-7 token with a predicted policy bound to the boot
chain, and automates the re-enrollment. Constraints on this pin
(systemd 262.2 < 263): `configurationLimit` is capped at **4** generations
(systemd-pcrlock limit; the module sets it automatically when the flag flips).
PCrs 1/2/3 are flagged flaky upstream; start with `[ 7 ]`, consider adding 0
and 4 after watching a few rebuilds.

1. In hosts/xps/configuration.nix:
   ```nix
   boot.secureBootChain.measuredBoot = {
     enable = true;
     pcrs = [ 7 ]; # add 0 4 once comfortable
     luksDevice = "/dev/disk/by-partlabel/disk-main-luks";
   };
   ```
   (persistence for `/var/lib/pcrlock.d`, `/var/lib/systemd/pcrlock.json`,
   `/var/lib/auto-cryptenroll` rides the flag automatically.)
2. `sudo nixos-rebuild boot` (not switch — the policy is created at boot), then
   reboot. Verify `systemctl is-active systemd-pcrlock-make-policy` is active;
   if not, read `journalctl -b -u systemd-pcrlock-make-policy` before going
   further.
3. `auto-cryptenroll.service` (gated on `ConditionSecurity=uefi-secureboot`)
   wipes the tpm2 slot and enrolls `--tpm2-pcrlock=/var/lib/systemd/pcrlock.json`
   on the luksDevice. Verify auto-unlock on the next reboot; the passphrase
   slot remains the recovery path. systemd-pcrlock is still experimental
   upstream — keep the passphrase and the offline key backup.

## Phase 3 — server

Same module, MSI B550 firmware (fTPM). Flip `boot.secureBootChain.enable` in
hosts/server/configuration.nix, then follow phase 1 with the server's LUKS
device (`/dev/disk/by-partlabel/disk-main-luks` per hosts/server/disko.nix —
verify with `lsblk` first; the server also has `medialuks`, which is NOT
enrolled). Headless: have the LUKS passphrase and a monitor/keyboard attached
for the enrollment reboot. `make server-switch` runs the install hook on the
target, so keys must exist there before any post-1b switch.

## Recovery

- **LUKS passphrase**: untouched throughout; always works.
- **Offline key backup**: `<record where the phase-1 step-4 copy lives>`.
  Restore with `sudo tar -C /var/lib -xzf - sbctl < backup` (decrypt first),
  then re-run `sudo nixos-rebuild switch` to re-sign.
- **Firmware key reset**: Dell setup → Secure Boot → restore factory keys (or
  disable SB) boots the machine again unsigned; re-enroll from the ESP .auth
  files afterwards. Upstream guide: lanzaboote
  `docs/how-to-guides/disable-secure-boot.md`.
- **Wrong/missing policy (phase 2)**: boot with the passphrase, wipe the tpm2
  slot (`systemd-cryptenroll --wipe-slot=tpm2 <device>`), re-enroll per phase 1
  step 7 while debugging `systemd-pcrlock-make-policy`.

## Verification checklist (post-phase-1 steady state)

- `bootctl status`: Secure Boot enabled, Measured UKI yes, loader path is
  `EFI/systemd/systemd-bootx64.efi` (not the fallback path).
- `sudo sbctl verify`: all ESP artifacts signed.
- Every `nixos-rebuild switch` re-signs the new generation's UKI; old
  generations prune at `configurationLimit` (10 in phase 1, 4 in phase 2).
- Journal watch: the pre-existing noise filter does not cover SB messages; new
  firmware/boot messages after enrollment are expected signal, not noise.
