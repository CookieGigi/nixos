{
  lib,
  config,
  pkgs,
  ...
}: let
  cfg = config.boot.secureBootChain;
in {
  # ===========================================================================
  # secure-boot — Signed Secure Boot chain via Lanzaboote (opt-in per host)
  # ===========================================================================
  # Replaces the stock systemd-boot installer with Lanzaboote's `lzbt` install
  # hook (nixpkgs `boot.loader.external`): at every switch, lzbt installs a
  # sbctl-signed systemd-boot plus one signed UKI per generation to the ESP.
  # Signing happens at switch time on the host, reading keys from pkiBundle —
  # toplevel builds never need the keys.
  #
  # Rollout (docs/secure-boot.md) — phase 1 deployed live on xps 2026-12-31:
  #   phase 1  enable (DONE)               — signed chain; keys were minted at
  #                                         switch time (autoGenerateKeys) and
  #                                         enrolled from the OS (sbctl enroll-keys
  #                                         --microsoft) after clearing the Dell
  #                                         factory keys in BIOS setup. Microsoft
  #                                         keys stay included so Option ROMs
  #                                         keep loading.
  #   phase 1b (this commit)               — post-enrollment hardening:
  #                                         autoGenerateKeys/autoEnrollKeys/
  #                                         allowUnsigned off + boot editor off,
  #                                         so a missing key fails the switch
  #                                         loudly instead of silently minting a
  #                                         new trust root or installing unsigned
  #                                         artifacts.
  #   phase 2  measuredBoot.enable         — systemd-pcrlock measured boot +
  #                                         autoCryptenroll replaces the manual
  #                                         PCR-7 cryptenroll token with a
  #                                         predicted policy bound to the boot
  #                                         chain. On systemd < 263 (this pin:
  #                                         262.2) configurationLimit is capped
  #                                         at 4 by systemd-pcrlock.
  #
  # Hosts opt in individually (xps first, server after the runbook is proven);
  # the lanzaboote module itself is imported for both hosts from flake.nix and
  # is inert while boot.lanzaboote.enable is false.

  options.boot.secureBootChain = {
    enable =
      lib.mkEnableOption
      "the signed Secure Boot chain (Lanzaboote: signed systemd-boot + per-generation signed UKIs, auto key generation and enrollment)";

    measuredBoot = {
      enable =
        lib.mkEnableOption
        "systemd-pcrlock measured boot with automatic LUKS TPM policy enrollment (phase 2 — requires Secure Boot already active)";

      pcrs = lib.mkOption {
        type = lib.types.listOf (lib.types.enum [
          0
          1
          2
          3
          4
          7
        ]);
        default = [7];
        description = ''
          PCRs the pcrlock policy predicts and binds the LUKS key to.
          7 = Secure Boot state/keys (stable across rebuilds). 0/4 add
          firmware-code and boot-loader measurements — real measured-boot
          binding, re-predicted by pcrlock at every switch so rebuilds do
          not break unlock. 1/2/3 are flagged flaky upstream.
        '';
      };

      luksDevice = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "/dev/disk/by-partlabel/disk-main-luks";
        description = ''
          LUKS2 device autoCryptenroll wipes the tpm2 slot of and re-enrolls
          the pcrlock policy into. Required when measuredBoot is enabled.
          The passphrase slot is never touched (recovery path).
        '';
      };
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = !cfg.measuredBoot.enable || cfg.measuredBoot.luksDevice != null;
        message = "boot.secureBootChain.measuredBoot.luksDevice must be set when measuredBoot is enabled (autoCryptenroll target).";
      }
    ];

    boot = {
      # Lanzaboote replaces the stock systemd-boot installer. boot.loader.external
      # only sets mkDefault false, and modules/common/core.nix sets an explicit
      # true — which would win — so force it off here. Phase 1b: editor off
      # (also feeds lanzaboote's loader.conf settings default).
      loader.systemd-boot = {
        enable = lib.mkForce false;
        editor = false;
      };

      # Phase 1b: keys exist and are enrolled — fail loud, no self-healing.
      lanzaboote =
        {
          enable = true;
          pkiBundle = "/var/lib/sbctl";
          autoGenerateKeys.enable = false;
          autoEnrollKeys.enable = false;
          allowUnsigned = false;
          # autoReboot stays off: reboots are deliberate, runbook-driven steps.
        }
        // lib.optionalAttrs cfg.measuredBoot.enable {
          # systemd-pcrlock refuses policies over more than 4 generation
          # variants on systemd < 263 (this pin ships 262.2); the lanzaboote
          # module asserts the same bound.
          configurationLimit = 4;
          measuredBoot = {
            enable = true;
            inherit (cfg.measuredBoot) pcrs;
            autoCryptenroll = {
              enable = true;
              device = cfg.measuredBoot.luksDevice;
            };
          };
        };
    };

    # sbctl for troubleshooting (sbctl verify) — the lanzaboote docs recommend
    # having it on the system.
    environment.systemPackages = [pkgs.sbctl];

    # Ephemeral root: the keys (and, in phase 2, the pcrlock policy state)
    # must survive reboots. The lanzaboote module's own units key their
    # one-shot conditions off these paths existing.
    environment.persistence."/persist" = {
      directories =
        ["/var/lib/sbctl"]
        ++ lib.optionals cfg.measuredBoot.enable [
          "/var/lib/pcrlock.d"
          "/var/lib/auto-cryptenroll"
        ];
      files = lib.optionals cfg.measuredBoot.enable ["/var/lib/systemd/pcrlock.json"];
    };
  };
}
