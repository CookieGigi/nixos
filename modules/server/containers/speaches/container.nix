{
  lib,
  pkgs,
  ...
}: {
  systemd.services.speaches-model-download = {
    description = "Download the Speaches STT and TTS models";
    # No boot autostart (2026-12-13): immich-ML gets the GPU exclusively.
    # The AI stack is start-on-demand: systemctl start open-webui
    wantedBy = [];
    requires = ["speaches.service"];
    after = ["speaches.service"];
    before = ["open-webui.service"];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      TimeoutStartSec = "infinity";
      Restart = "on-failure";
      RestartSec = "10s";
    };
    script = ''
      set -euo pipefail

      until ${pkgs.podman}/bin/podman exec speaches curl -fsS http://127.0.0.1:8000/health >/dev/null; do
        sleep 2
      done

      ${pkgs.podman}/bin/podman exec speaches curl -fsS -X POST \
        http://127.0.0.1:8000/v1/models/Systran/faster-distil-whisper-large-v3
      ${pkgs.podman}/bin/podman exec speaches curl -fsS -X POST \
        http://127.0.0.1:8000/v1/models/speaches-ai/Kokoro-82M-v1.0-ONNX
    '';
  };

  virtualisation.quadlet.containers.speaches = {
    unitConfig = {
      Description = "Speaches OpenAI-compatible STT and TTS API";
      After = ["network-online.target" "caddy-network.service"];
      Requires = ["caddy-network.service"];
      RequiresMountsFor = "/persist/speaches";
    };
    containerConfig = {
      image = "ghcr.io/speaches-ai/speaches:latest-cuda";
      name = "speaches";
      networks = ["caddy.network"];
      volumes = ["/persist/speaches/cache:/models"];
      environments = {
        HF_HUB_CACHE = "/models";
        XDG_CACHE_HOME = "/models";
        WHISPER__INFERENCE_DEVICE = "cuda";
        WHISPER__COMPUTE_TYPE = "float16";
        STT_MODEL_TTL = "300";
        TTS_MODEL_TTL = "300";
        ENABLE_UI = "false";
        LOG_LEVEL = "info";
      };
      devices = ["nvidia.com/gpu=all"];
    };
    serviceConfig.RestartSec = 5;
  };

  # No boot autostart (2026-12-13): immich-ML gets the GPU exclusively —
  # speaches preloads Whisper + Kokoro onto CUDA at boot otherwise. Manual:
  #   systemctl start speaches speaches-model-download
  systemd.services.speaches.wantedBy = lib.mkForce [];
}
