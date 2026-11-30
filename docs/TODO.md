## backup
- [x] Verify Filen upload of `Projects/proton-migration/proton-export-20261102-050513` (122G): run `find-missing.js`, compare file counts/checksums vs local; keep local copy until a second copy exists (server `/backup`)
- [ ] Push un-remoted repos (`ai`, `agent-architect`, `distributed_learning`, `objectif-tcf`, `portfolio`, `proton-migration`), init git + push `chaos`, `homelab`, `blueprince`; commit+push dirty repos (`ChunkComparer`, `cv`, `DEV`, `without_ai`) and the `nixos` repo
- [x] Add backup tooling to flake: bitwarden-cli, age, filen-cli done (`modules/home/cookiegigi/programs/{bitwarden,backup}.nix`, filen-cli state persisted)
- [x] Secrets → Bitwarden: done — keys as BW items via `scripts/secrets-to-bw.sh` (raw key files per full keygrip, passphrase-status items, rev certs, pubkeys, `pass` entry); configs/state via `scripts/config-to-filen.sh` → Filen `/backups/xps-config`; restore verified end-to-end on a fresh home (key files + pubkeys from BW, agent config + trustdb from Filen, sign OK) — runbook: `docs/backup-secrets.md`
- [ ] Organize `Documents` + `Pictures` into `~/Sync/{documents,pictures}/` (identity/, admin/, couple/, obsidian/, inbox/); dedupe loose PDFs; point Filen two-way sync at `~/Sync` only — never live app data
- [ ] Thunderbird: finish migrating local-only mail (`4wex219j.default/Mail`, 1.6G) to Posteo IMAP, then it leaves backup scope
- [ ] Thunderbird: move saved passwords to Bitwarden + set primary password; export address books
- [ ] Add weekly systemd timer: tar `.thunderbird` (exclude `*/ImapMail`, `global-messages-db.sqlite`, `cache2`) into `~/Sync/documents/`, run with TB closed
- [ ] Firefox: migrate logins to Bitwarden (extension installed in `firefox.nix` — rebuild needed); rely on existing Sync — no `.mozilla` file backup needed
- [ ] Long term: restic/btrbk snapshots to server `/backup` tier for automated 3-2-1

## optimization: fix first (active bugs)
- [x] Stable machine-id via `systemd.machine_id=` kernel param per host (`hosts/{xps,server}/configuration.nix`) — impermanence `files` bind of `/etc/machine-id` can't work with systemd initrd (PID1 overmounts it before any unit; helper no-ops at boot + breaks live switches, impermanence#229) + `SystemMaxUse=2G` on xps — xps verified: journal continuity OK, 10.4 GB / 618 orphan dirs cleaned; server left: switch + reboot + same cleanup find
- [ ] Persist proton-drive CLI dirs (`~/.local/share/proton-drive-cli`, `~/.local/state/proton-drive-cli`) in `modules/home/cookiegigi/persistence-server.nix` (data currently wiped every reboot)
- [ ] Set `mode = "0700"` on `.gnupg` and `.password-store` in `persistence-server.nix:14-15` (impermanence default 0755 breaks gpg/pass on server)
- [ ] Guard `eval "$(devenv hook zsh)"` with `command -v` in `modules/home/cookiegigi/programs/zsh.nix:97` (devenv not installed on server → error in every shell)
- [ ] Simplify stale `hosts/xps/tpm.nix`, `hosts/server/tpm.nix`, `modules/common/tpm.nix` to `bypassWorkqueues` only; fix wrong comments (nonexistent `medialuks`, no-op `tpm` kernel modules); drop redundant `pkgs.systemd`; consider `systemd-cryptenroll --tpm2-device=auto` for auto-unlock

## optimization: performance
- [x] Set `boot.loader.timeout = 0` in `modules/common/core.nix` (was 5 s default) — done: `timeout 0` verified in loader.conf, xps switched + rebooted on the new generation; menu still reachable by holding a key at boot or `bootctl set-timeout`; server inherits on its next rebuild; loader keys merged into one attrset for statix in 30444e8 (flake check green again, build bit-identical)
- [x] Add `hardware.nvidia.powerManagement = { enable = true; finegrained = true; }` on xps — done (93a6c8b, together with trim below): built generation verified to emit `options nvidia NVreg_DynamicPowerManagement=0x02 NVreg_PreserveVideoMemoryAllocations=1 NVreg_UseKernelSuspendNotifiers=1` + RTD3 udev rules (power/control=auto on bind), classic nvidia-suspend services absent (595 open-module kernel-notifier path; HDMI is on the iGPU so no dGPU display pins); note: before this, the dGPU already runtime-suspended ~92% of uptime via ambient PM (likely D3hot) — verified live after switch+reboot: `Runtime D3 status: Enabled (fine-grained)` in `/proc/driver/nvidia/gpus/0000:01:00.0/power`, wake→~25 s idle→re-suspend cycle OK (niri as 2 MiB client doesn't block it), `nvidia-offload` still renders on the RTX 4070, s2idle round-trip clean with 0 Xid
- [x] Trim duplicated NVIDIA block in `hosts/xps/configuration.nix` — done (93a6c8b): kept only `videoDrivers = ["modesetting" "nvidia"]` + the new powerManagement block; bus IDs, offload + offload cmd and open module all eval-identical from nixos-hardware `dell-xps-15-9530-nvidia`, and `modesetting.enable` defaults to true on driver ≥ 535 (nixpkgs 80bdc1e) so even that line is unnecessary
- [x] Add swayidle monitor power-off timeout (~180 s via `niri msg action power-off-monitors`) in `modules/home/cookiegigi/programs/niri/default.nix` — done (5dc999a): prepended a 180 s `${pkgs.niri}/bin/niri msg action power-off-monitors` timeout to the existing swayidle service (absolute path: the unit's PATH holds only bash); closes the AC gap (idleLock no-ops on AC, so nothing ever powered off there) and pre-lock battery idle; wake on input is niri-native; 300 s battery lock + before-sleep unchanged; lockscreen's own 30 s power-off now a no-op on the swayidle path but kept for manual Super+Alt+L locks; flake check green, built generation evals to `timeout 180 …/niri msg action power-off-monitors` then the unchanged idle-lock at 300; switch verified live — unit ExecStart leads with `timeout 180 '…-niri-26.04/bin/niri msg action power-off-monitors'`, service active since the switch with 0 restarts, running generation bit-identical to the built one; idle-cycle observation pending
- [ ] Make power policy explicit: TLP currently wins implicitly via nixos-hardware `mkDefault`; choose `services.power-profiles-daemon.enable` for gamemode integration
- [ ] Drop whole `~/.cache/` from `modules/home/cookiegigi/persistence.nix:24` (9.9 GB measured); keep targeted entries only (`.cache/nvim`, `.cache/uad/backups/`)
- [ ] Server GPU: add `--model-load-limit 1` + idle eviction to llama cmd; add `MemoryMax`/`CPUMax` to RAM-heavy containers; remove GPU device from immich-server (no inference); give jellyfin NVENC
- [ ] Add `https://devenv.cachix.org` substituter + trusted-public-key in `modules/common/core.nix` (devenv comes from cachix's own nixpkgs fork — multi-hour builds on cache miss)
- [ ] Replace `nur` input with `gitlab:rycee/nur-expressions?dir=pkgs/firefox-addons` (9 addons only; NUR does fetchTarball at eval → offline rebuilds fail)
- [ ] Quickshell: gate `makoctl` polling on open notification centers (`Notifications.qml:85-90`); replace 1 s `brightnessctl` poll with `FileView` on `/sys/class/backlight` (`BrightnessStatus.qml:71,85`)
- [ ] Restrict nixvim treesitter to explicit `grammarPackages` (nix + qmljs) instead of allGrammars (~150 parsers in server closure + devShell) — `modules/home/cookiegigi/programs/nixvim/base.nix:195`
- [ ] Evaluate dropping bare `chromium.enable` (~400 MB vestigial next to fully-configured firefox)

## optimization: server ops
- [ ] Pin 13 floating image tags (`latest`/`main`/`stable`) via zot mirror digests: llama, speaches, open-webui, searxng, hermes, fileflows, blocky, zot, home-assistant, signal-cli, jellyfin, paperless, bookorbit
- [ ] Add weekly `podman image prune` timer (no pruning anywhere; old images accumulate in persisted `/var/lib/containers`)
- [ ] zot: log level `debug` → `info`; CVE refresh 2 h → 24 h; add retention/GC policy (`modules/server/containers/zot/container.nix`)
- [ ] Add `services.btrfs.autoScrub` (weekly) — no scrub on either btrfs fs; `@snapshots` subvol unused; docs reference missing `media-backup.nix`
- [ ] Convert `Requires=` to `Wants=` for open-webui/hermes → llama (crash cascades); bound speaches warm-up loop with `timeout 300` instead of `TimeoutStartSec = "infinity"`
- [ ] Remove hardcoded GitHub IPs from `modules/server/core-server.nix:8-9` (ghcr.io now resolves to Azure Front Door — silent pull breakage incoming)
- [ ] Remove ten one-time `chown -R` activation scripts (immich, paperless, llama, home-assistant, jellyfin, searxng, open-webui, signal-cli, bookorbit, speaches) — tmpfiles in same files already set ownership
- [ ] blocky: `queryLog.type: none` (currently logs every DNS query → journal → Loki); add `hermes.cookiegigi.com` + `openwebui.cookiegigi.com` to customDNS (LAN resolution currently broken → tunnel → 403)
- [ ] Simplify proton-drive to run the patched host binary directly (~180 lines; currently `podman rmi` + `podman load` per invocation + at boot) — `modules/server/containers/proton-drive/container.nix`
- [ ] llama: move HF_TOKEN from `environment.shellInit` to systemd `LoadCredential`; stop `rm -f` of stray `.gguf` in activation script
- [ ] Grafana: `auto_assign_org_role = "Admin"` → `"Viewer"` (`modules/server/monitoring-grafana.nix:100`)
- [ ] Caddy: remove duplicate `./security.nix` import + empty `configuration.nix`; add `encode zstd gzip` to Caddyfile; remove `comfyui.cookiegigi.com` rule (service doesn't exist)
- [ ] Factor `192.168.1.49` (~20× in 6 files) and triple-maintained domain lists (blocky/authelia/caddy) into one shared module; add `mkServiceUser` helper for 11 near-identical user+tmpfiles blocks (~300–400 lines removed)
- [ ] disko: drop `allowDiscards` on `medialuks` (SATA HDD, no TRIM); drop `compress=lzo` on media/`/media/ai` (incompressible)

## optimization: hygiene
- [ ] Remove unused `hf-token` secret from xps home (`modules/home/cookiegigi/default.nix:6-9`; only server consumes it)
- [ ] Delete dead `xpadneo.nix` (imported by nothing; kernel drivers can't load from home-manager) — use `hardware.xpadneo.enable` on the host if wanted
- [ ] Remove `cliphist` (installed but never wired: no watcher, no keybind)
- [ ] Move `modules/common/containers.nix` (podman + `/var/lib/containers` persistence) to server modules — xps uses no containers
- [ ] Move gh/dig/gnumake off the server systemPackages (unused there, no persisted state) — or persist `.config/gh` if used
- [ ] Drop `github-copilot-cli` from shared `packages.nix` (heavy Node closure pulled onto server; upstream sunsetting standalone CLI)
- [ ] Remove dead settings: `networking.nameservers` (superseded by resolved), `networking.dhcpcd.extraConfig` (dhcpcd inactive) in `core-desktop.nix`; `isoImage.squashfsCompression = "zstd"` in `modules/iso.nix` (worse than default)
- [ ] Niri session wallpaper: load from store, not mutable `/home/cookiegigi/nixos` path (greetd pattern in `greetd.nix:9-18`)
- [ ] Gate yazi openers (firefox/oculante) to desktop — broken on server
- [ ] Fix duplicated `let g:hardtime_default_on` line in `vim.nix:25-26`; consider consolidating vim/nixvim editor stacks
- [ ] Dedupe: `brightnessctl` (niri + quickshell), jetbrains-mono fonts (system + home), `home-manager.extraSpecialArgs` (`modules/home/default.nix:8` + `cookiegigi/default.nix:11`), `hf-token` secret declarations (`modules/server/sops.nix` + `llama/default.nix`)
- [ ] Drop persistence of HM-managed dirs: `.config/foot`, `.config/mako`, `.config/opencode` (keep `.config/gtk-3.0/4.0` — file-chooser bookmarks)
- [ ] Pin opencode MCP/plugin versions; vendor `duckduckgo-mcp-server` instead of `npx -y` at runtime; drop `pkgs.nodejs` from home packages
- [ ] Add `nix.settings.min-free = "10G"` (guard against full /nix on unattended server)
- [ ] zsh: drop `ignoreDups` (subsumed by `ignoreAllDups`); drop redundant `pkgs.nil` from `opencode/default.nix:28`
