{pkgs, ...}: {
  # Home/persistence confidentiality (docs/TODO.md, "xps: security review").
  # Threat: other local UIDs — nixbld while project code builds, any future
  # account — could read session cookies, browser history, agent transcripts
  # and cloud tokens through the 0755/0644 modes apps create by default, on
  # BOTH paths: the /home bind mounts and the /persist backing store
  # directly (bind mounts mirror the source modes, so /persist is the
  # authoritative side).
  #
  # Three layers:
  # 1. umask 0077 so new files are born 0600 / dirs 0700 (root cause).
  # 2. Boot-time re-assertion of directory modes (drift + the tmpfs home
  #    skeleton that used to be re-created 0755 at every boot).
  # 3. Persistence declarations carry mode "0700" (program modules) so
  #    fresh installs create the dirs restricted. Impermanence applies
  #    mode only at creation; existing dirs were fixed by the one-time
  #    correction recorded in docs/TODO.md.

  # (1a) Graphical + TTY logins: pam_umask on the login session stack.
  # greetd's PAM stack is "session include login", so this covers the niri
  # session and everything it spawns (browsers, terminals, agents). sshd
  # has its own stack and is deliberately out of scope. systemd 262 removed
  # DefaultUMask= from user.conf; per systemd.exec(5) the mask for all user
  # services is set via UMask= on user@.service — see below.
  security.pam.services.login = {
    enableUMask = true;
    rules.session.umask.settings.umask = "0077";
  };

  # (1b) All user services (filen-sync, backup timers, ...): the user
  # manager and everything it spawns inherit this mask. user@.service
  # itself ships from the systemd package, but nixpkgs generates
  # user@.service.d/overrides.conf from systemd.services."user@" attrs
  # (verified in the built toplevel: serviceConfig.UMask lands in that
  # drop-in), so serviceConfig is the right lever. pam_umask above may
  # also propagate to the user manager per systemd.exec(5); this makes
  # it deterministic.
  #
  # The home-manager activation service runs at every boot and every switch
  # as cookiegigi; with the default 0022 it re-created the tmpfs home
  # skeleton (~/.config, ~/.cache, ~/.local, ...) 0755 after each reboot.
  # 0077 makes those directories born 0700.
  #
  # home-perms-enforce re-asserts the directory modes at every boot.
  # systemd-tmpfiles-setup runs in early sysinit, before the tmpfs home
  # skeleton exists, so an ordered oneshot service is used instead of
  # tmpfiles rules. Directories only: file modes come from the umask above
  # plus the one-time correction (docs/TODO.md); a recursive chmod over
  # ~/Sync at every boot would be pure metadata churn.
  systemd.services = {
    "user@".serviceConfig.UMask = "0077";
    home-manager-cookiegigi.serviceConfig.UMask = "0077";
    home-perms-enforce = {
      description = "Re-assert home/persistence confidentiality directory modes";
      wantedBy = ["multi-user.target"];
      after = ["home-manager-cookiegigi.service" "local-fs.target"];
      unitConfig.RequiresMountsFor = "/persist/home/cookiegigi";
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = pkgs.writeShellScript "home-perms-enforce" ''
          set -euo pipefail
          # The two gates: without these, every mode below is bypassable
          # through the other path.
          chmod 0700 /home/cookiegigi
          chmod 0700 /persist/home/cookiegigi
          # Sensitive persisted dirs (bind-mounted into ~): same inodes on
          # both paths, so chmod via /persist covers both. Keep in sync with
          # the mode="0700" persistence declarations in the program modules.
          for d in \
            .ssh .gnupg .password-store ".config/Bitwarden CLI" \
            .mozilla .config/mozilla .thunderbird \
            .config/gh .config/filen-cli \
            .local/share/keyrings .local/share/opencode .local/state/opencode \
            .cache/opencode .codex .vibe \
            .local/share/mail-backup .local/state/backup-monitor \
            Sync
          do
            p="/persist/home/cookiegigi/$d"
            if [ -d "$p" ]; then chmod 0700 "$p"; fi
          done
          # Non-mounted parents of the bind mounts, on BOTH sides: the
          # tmpfs side (re-created at every boot) and the /persist side
          # (persistent inodes, corrected once live). Behind the gates
          # either way, but kept consistent.
          for base in /home/cookiegigi /persist/home/cookiegigi; do
            for d in .config .cache .local .local/share .local/state; do
              p="$base/$d"
              if [ -d "$p" ]; then chmod 0700 "$p"; fi
            done
          done
        '';
      };
    };
  };
}
