{
  config,
  lib,
  pkgs,
  ...
}: let
  models = import ../../models.nix;

  modelStem = file: lib.removeSuffix ".gguf" file;

  mmprojFor = model:
    lib.findFirst (f: lib.hasPrefix "mmproj" f) null (model.extraFiles or []);

  containerPresetFile =
    pkgs.writeText "llama-container-preset.ini"
    (lib.concatMapStrings (model: let
        mmproj = mmprojFor model;
      in ''
        [${modelStem model.file}]
        model = /models/${model.file}
        ctx-size = ${toString (model.ctxSize or 8192)}
        n-gpu-layers = all
        ${lib.optionalString (mmproj != null) "mmproj = /mmproj/${mmproj}"}

      '')
      models);

  downloadAllScript = pkgs.writeShellScriptBin "llama-model-download-all" ''
    set -euo pipefail
    export HF_TOKEN=$(cat ${config.sops.secrets."hf-token".path})
    mkdir -p /media/ai/llama-models /media/ai/llama-mmproj

    ${lib.concatMapStrings (model: ''
        if [ -f "/media/ai/llama-models/${model.file}" ]; then
          echo "[skip] ${model.name}: ${model.file} already exists"
        else
          echo "[download] ${model.name}: ${model.file}..."
          ${pkgs.python3Packages.huggingface-hub}/bin/hf download \
            ${model.repo} \
            ${model.file} \
            --local-dir /media/ai/llama-models
          echo "[done] ${model.name}: ${model.file}"
        fi

        ${lib.concatMapStrings (file: ''
          if [ -f "/media/ai/llama-mmproj/${file}" ]; then
            echo "[skip] ${model.name}: ${file} already exists"
          else
            echo "[download] ${model.name}: ${file}..."
            ${pkgs.python3Packages.huggingface-hub}/bin/hf download \
              ${model.repo} \
              ${file} \
              --local-dir /media/ai/llama-mmproj
            echo "[done] ${model.name}: ${file}"
          fi
        '') (model.extraFiles or [])}
      '')
      models}

    echo "All model downloads complete."
  '';
in {
  environment = {
    systemPackages = [
      pkgs.python3Packages.huggingface-hub
      pkgs.opencode
      downloadAllScript
    ];

    shellInit = ''
      export HF_TOKEN=$(cat ${config.sops.secrets."hf-token".path})
    '';

    variables.LOCAL_ENDPOINT = "http://localhost:8080/v1";
  };

  # Bind container port to localhost only — Caddy is the sole ingress.
  virtualisation.oci-containers.containers.llama = {
    image = "ghcr.io/ggml-org/llama.cpp:server-cuda-b13235";
    # No boot autostart (2026-12-13, user decision): immich-ML gets the GPU
    # at boot — both box freezes happened at ML's first CUDA inference with
    # llama's context resident. The whole AI stack takes the GPU over on
    # demand via the ownership switch (modules/server/ai-stack.nix):
    #   systemctl start ai-stack
    autoStart = false;
    ports = ["127.0.0.1:8080:8080"];
    volumes = [
      "/media/ai/llama-models:/models:ro"
      "/media/ai/llama-mmproj:/mmproj:ro"
      "${containerPresetFile}:/models/preset.ini:ro"
    ];
    cmd = [
      "--models-preset"
      "/models/preset.ini"
      # Router cap (2026-12-13 incident): with the default of 4 resident
      # models, llama can fill the VRAM and immich-ML's CUDA batch silently
      # falls back to CPU, wedging the box. One resident model leaves ~6G
      # for other CUDA users. NOTE: --models-memory-margin would be the
      # stronger form, but image b10156 rejects it ("invalid argument") —
      # re-add on the next llama.cpp image bump.
      "--models-max"
      "1"
      "--host"
      "0.0.0.0"
      "--port"
      "8080"
      "--parallel"
      "1"
      "--flash-attn"
      "on"
      "--cache-type-k"
      "q8_0"
      "--cache-type-v"
      "q8_0"
      "--ubatch-size"
      "512"
      "--batch-size"
      "2048"
      "--jinja"
      "--metrics"
    ];
    extraOptions = [
      "--network=caddy"
      "--device=nvidia.com/gpu=all"
      "--user=303:202"
    ];
    log-driver = "journald";
  };

  systemd.services = {
    # Cgroup ceiling for the oci-containers-generated llama service: llama.cpp
    # silently spills model layers into system RAM when VRAM is short, and a
    # model load/switch is CPU + IO heavy. 2 cores / 8G keeps a pathological
    # load bounded (llama slows or gets killed — the box survives either way,
    # cf. the 2026-12-13 immich re-scan incident).
    podman-llama.serviceConfig = {
      CPUQuota = "200%";
      MemoryMax = "8G";
    };

    llama-model-migrate = {
      description = "Migrate llama models to /media HDD storage";
      wantedBy = ["multi-user.target"];
      before = ["podman-llama.service"];
      after = ["local-fs.target"];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        set -euo pipefail
        mkdir -p /media/ai/llama-models /media/ai/llama-mmproj

        if [ -d /var/lib/llama-cpp/models ] && [ "$(ls -A /var/lib/llama-cpp/models 2>/dev/null)" ]; then
          echo "Migrating models from /var/lib/llama-cpp/models..."
          for f in /var/lib/llama-cpp/models/*.gguf; do
            [ -e "$f" ] || continue
            basename=$(basename "$f")
            if [ ! -f "/media/ai/llama-models/$basename" ]; then
              echo "Copying $basename to /media/ai/llama-models..."
              cp -a "$f" "/media/ai/llama-models/$basename"
            fi
          done
        fi

        if [ -d /var/lib/llama-cpp/mmproj ] && [ "$(ls -A /var/lib/llama-cpp/mmproj 2>/dev/null)" ]; then
          echo "Migrating mmproj files from /var/lib/llama-cpp/mmproj..."
          for f in /var/lib/llama-cpp/mmproj/*.gguf; do
            [ -e "$f" ] || continue
            basename=$(basename "$f")
            if [ ! -f "/media/ai/llama-mmproj/$basename" ]; then
              echo "Copying $basename to /media/ai/llama-mmproj..."
              cp -a "$f" "/media/ai/llama-mmproj/$basename"
            fi
          done
        fi
      '';
    };

    podman-llama = {
      after = ["llama-model-migrate.service" "caddy-network.service"];
      requires = ["llama-model-migrate.service" "caddy-network.service"];
      environment = {
        TMPDIR = "/persist/tmp";
      };
    };
  };

  systemd.tmpfiles.rules = [
    "d /persist/tmp 0755 root root -"
  ];

  # No direct firewall opening — access is via reverse proxy only.
  # networking.firewall.allowedTCPPorts = [8080];

  system.activationScripts.cleanup-llama-container-models = lib.mkIf (models != []) ''
    allowed_list=$(mktemp)
    trap "rm -f $allowed_list" EXIT

    ${lib.concatMapStrings (m: ''
        echo ${lib.escapeShellArg m.file} >> "$allowed_list"
        ${lib.concatMapStrings (f: ''
          echo ${lib.escapeShellArg f} >> "$allowed_list"
        '') (m.extraFiles or [])}
      '')
      models}

    if [ -d /media/ai/llama-models ]; then
      for f in /media/ai/llama-models/*.gguf; do
        [ -e "$f" ] || continue
        basename=$(basename "$f")
        if ! grep -qxF "$basename" "$allowed_list"; then
          echo "[cleanup-llama-container-models] Removing orphaned model: $basename"
          rm -f "$f"
        fi
      done
    fi

    if [ -d /media/ai/llama-mmproj ]; then
      for f in /media/ai/llama-mmproj/*.gguf; do
        [ -e "$f" ] || continue
        basename=$(basename "$f")
        if ! grep -qxF "$basename" "$allowed_list"; then
          echo "[cleanup-llama-container-models] Removing orphaned mmproj: $basename"
          rm -f "$f"
        fi
      done
    fi
  '';
}
