# Local AI inference on the dGPU (RTX 4070 Laptop). Ollama serves an
# OpenAI-compatible API on 127.0.0.1:11434 for system-integration use
# cases (first: hybrid filesystem search). Heavy generation stays on the
# server's llama.cpp.
#
# `loadModels` only downloads the models on first start
# (ollama-model-loader.service); nothing is pinned in VRAM at idle, so
# the dGPU can sit in D3cold between requests.
{
  lib,
  pkgs,
  ...
}: {
  services.ollama = {
    enable = true;
    # GPU support is selected via the package since nixpkgs ~26.05
    # (`services.ollama.acceleration` was removed).
    package = pkgs.ollama-cuda;

    # Static user instead of the module's DynamicUser default: with
    # DynamicUser, systemd relocates StateDirectory to
    # /var/lib/private/ollama and tries to rename the impermanence
    # bind mount at /var/lib/ollama — EBUSY, service never starts.
    # A static user keeps the public path and a stable UID for the
    # persisted model store.
    user = "ollama";
    group = "ollama";

    # embeddinggemma-2: embeddings (740M params: 270M text + modular
    #   vision/audio; 1.3 GB, 768-dim MRL-truncatable, 8K embed ctx,
    #   text+code+image in one vector space). Task-steered: queries need
    #   the retrieval prefix, documents don't.
    # qwen3.5:4b: small generation/vision (~4 GB, 256K ctx)
    # AuditAid/PaddleOCR-VL-1.8-GGUF: OCR/document conversion (BF16 +
    #   clip projector, 1.8 GB, 131K ctx, temp 0; prompt "OCR:" with an
    #   image -> markdown). Best of the OCR models evaluated Dec 2026 —
    #   granite-docling v1 looped on real scans, glm-ocr was the weakest.
    loadModels = [
      "embeddinggemma-2"
      "qwen3.5:4b"
      "AuditAid/PaddleOCR-VL-1.8-GGUF"
    ];

    environmentVariables = {
      # Unload models after 10m idle; combined with RTD3 this lets the
      # dGPU power down on battery.
      OLLAMA_KEEP_ALIVE = "10m";
    };

    # host/port default to 127.0.0.1:11434 — local-only, firewall stays
    # closed (openFirewall = false).
  };

  # Model store; the tmpfs root would wipe it on reboot.
  environment.persistence."/persist".directories = [
    "/var/lib/ollama"
  ];

  # Upstream module bug: DynamicUser=true is set unconditionally, even
  # with a static user/group, keeping systemd on the private state-dir
  # path. Force it off so StateDirectory stays the public
  # /var/lib/ollama that impermanence bind-mounts.
  systemd.services.ollama.serviceConfig.DynamicUser = lib.mkForce false;

  # The module lists the models dir in ReadWritePaths, but that dir only
  # appears once ollama first runs — with ProtectSystem=strict, mount
  # namespacing fails with ENOENT on a fresh state dir. The home dir
  # covers the whole tree; ollama creates models/ itself.
  systemd.services.ollama.serviceConfig.ReadWritePaths = lib.mkForce [
    "/var/lib/ollama"
  ];
}
