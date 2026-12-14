_: {
  # One-switch GPU ownership: immich-ML ⇄ AI stack
  # ==============================================
  # 2026-12-13 incident (docs/drive-ingest.md): the box froze twice at
  # immich-ML's first CUDA inference while llama/speaches held CUDA
  # contexts — a driver compute-path hang that cgroup ceilings cannot
  # bound. Both single-owner configurations are proven (ML alone: full
  # library re-scan completed on GPU; llama+speaches alone: normal ops);
  # the only unsafe state is exactly "ML + any other CUDA client
  # resident", so ownership is made mutually exclusive here at the
  # systemd level instead of by operator discipline (the pre-2026-12-14
  # procedure relied on remembering to stop the stack before a scan):
  #
  #   sudo systemctl start ai-stack   # stop immich-ML, start the AI stack
  #   sudo systemctl stop ai-stack    # stop the stack; immich-ML comes
  #                                   # back within ~1 min (immich-ml-restore.timer),
  #                                   # or now: sudo systemctl start immich-machine-learning
  #
  # Boot default stays immich-ML: the target is runtime-only, and a
  # reboot hands the GPU back to ML. To make the AI stack the boot owner
  # instead, add wantedBy = ["multi-user.target"] to the target — the
  # reconciler then keeps ML off while the stack runs, no other change.
  systemd = {
    targets.ai-stack = {
      description = "AI stack GPU ownership (llama + speaches + open-webui)";
      # Replace semantics: starting the target stops immich-ML and the
      # transaction only completes once ML has fully exited (After), so
      # no member initializes CUDA while ML's context is still resident.
      # The reverse direction is on ML's own unit (immich/containers.nix).
      conflicts = ["immich-machine-learning.service"];
      after = ["immich-machine-learning.service"];
      wants = [
        "podman-llama.service"
        "speaches.service"
        "speaches-model-download.service"
        "open-webui.service"
      ];
    };

    services = {
      # Stack members: stop together with the target (PartOf) and never
      # start before the GPU handover completed (After). speaches and
      # open-webui are quadlet units — these land in their asDropin
      # drop-in; podman-llama and speaches-model-download merge into
      # their NixOS-generated units directly. Boot autostart stays off
      # for all of them (their own modules set wantedBy = []).
      podman-llama = {
        partOf = ["ai-stack.target"];
        after = ["ai-stack.target"];
      };
      speaches = {
        partOf = ["ai-stack.target"];
        after = ["ai-stack.target"];
      };
      speaches-model-download = {
        partOf = ["ai-stack.target"];
        after = ["ai-stack.target"];
      };
      open-webui = {
        partOf = ["ai-stack.target"];
        after = ["ai-stack.target"];
      };

      # Reconciler: immich-ML is the declared GPU owner, so restore it
      # once the AI stack is fully down and the GPU is actually idle.
      # Every guard is fail-safe — on any doubt it exits 0 and retries
      # next tick: an AI unit in flight, ML already up, ML
      # masked/disabled by the operator, or a compute context still
      # resident (the 2026-12-14 successor of the "VRAM must show ~0"
      # manual rule).
      immich-ml-restore = {
        description = "Restore immich-ML as GPU owner when the AI stack is down";
        serviceConfig.Type = "oneshot";
        script = ''
          set -eu

          for unit in ai-stack.target podman-llama.service speaches.service open-webui.service immich-machine-learning.service; do
            case "$(systemctl show -p ActiveState --value "$unit" 2>/dev/null)" in
              active | activating | reloading | deactivating) exit 0 ;;
            esac
          done

          case "$(systemctl is-enabled immich-machine-learning 2>/dev/null || true)" in
            enabled | generated | enabled-runtime) ;;
            *) exit 0 ;;
          esac

          if command -v nvidia-smi >/dev/null 2>&1 && nvidia-smi --query-compute-apps=pid --format=csv,noheader 2>/dev/null | grep -q .; then
            exit 0
          fi

          systemctl start immich-machine-learning.service
        '';
      };
    };

    timers.immich-ml-restore = {
      description = "Ensure immich-ML owns the GPU whenever the AI stack is off";
      wantedBy = ["timers.target"];
      timerConfig = {
        OnBootSec = "2min";
        OnUnitActiveSec = "1min";
      };
    };
  };
}
