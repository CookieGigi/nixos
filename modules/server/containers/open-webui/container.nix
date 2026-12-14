{
  lib,
  pkgs,
  ...
}: let
  mcpEnv = pkgs.writeText "open-webui-mcp.env" ''
    TOOL_SERVER_CONNECTIONS=${builtins.toJSON [
      {
        url = "http://openfoodfacts-mcp:3010/mcp";
        path = "";
        type = "mcp";
        auth_type = "none";
        key = "";
        config.enable = true;
        info = {
          id = "openfoodfacts";
          name = "Open Food Facts";
          description = "Read-only food product search, barcode lookup and comparison";
        };
      }
    ]}
  '';
in {
  # Generate the signing key once. Keeping it outside the container data prevents
  # image updates from invalidating existing Open WebUI sessions.
  systemd.services.open-webui-secret = {
    description = "Create the Open WebUI signing key";
    wantedBy = ["multi-user.target"];
    after = ["local-fs.target"];
    before = ["open-webui.service"];
    serviceConfig.Type = "oneshot";
    script = ''
      set -euo pipefail
      key_file=/persist/open-webui/open-webui.env

      if [ ! -e "$key_file" ]; then
        umask 0077
        printf 'WEBUI_SECRET_KEY=%s\n' "$( ${pkgs.openssl}/bin/openssl rand -hex 32)" > "$key_file"
      fi
    '';
  };

  virtualisation.quadlet.containers.open-webui = {
    unitConfig = {
      Description = "Open WebUI";
      After = ["network-online.target" "caddy-network.service" "podman-llama.service" "speaches.service" "speaches-model-download.service" "searxng.service" "docling.service" "openfoodfacts-mcp.service" "open-webui-secret.service"];
      Requires = ["caddy-network.service" "podman-llama.service" "speaches.service" "speaches-model-download.service" "searxng.service" "docling.service" "open-webui-secret.service"];
      RequiresMountsFor = "/persist/open-webui";
    };
    containerConfig = {
      image = "ghcr.io/open-webui/open-webui:main@sha256:e395a16445712837b23b3ac3a23b9c02040a06b0db9fb6a5b95e68893ee5ee6c";
      name = "open-webui";
      networks = ["caddy.network"];
      addHosts = ["auth.cookiegigi.com:192.168.1.49"];
      user = "411";
      group = "411";
      volumes = ["/persist/open-webui/data:/app/backend/data"];
      environmentFiles = [
        "/persist/open-webui/open-webui.env"
        "/run/secrets/open-webui-oidc-env"
        "${mcpEnv}"
      ];
      environments = {
        ENABLE_OLLAMA_API = "False";
        ENABLE_OPENAI_API = "True";
        OPENAI_API_BASE_URLS = "http://llama:8080/v1";
        OPENAI_API_KEYS = "none";
        DEFAULT_MODELS = "Ornith-1.5-9B-Q5_K_M";
        AUDIO_STT_ENGINE = "openai";
        AUDIO_STT_OPENAI_API_BASE_URL = "http://speaches:8000/v1";
        AUDIO_STT_OPENAI_API_KEY = "not-needed";
        AUDIO_STT_MODEL = "Systran/faster-distil-whisper-large-v3";
        AUDIO_TTS_ENGINE = "openai";
        AUDIO_TTS_OPENAI_API_BASE_URL = "http://speaches:8000/v1";
        AUDIO_TTS_OPENAI_API_KEY = "not-needed";
        AUDIO_TTS_MODEL = "speaches-ai/Kokoro-82M-v1.0-ONNX";
        AUDIO_TTS_VOICE = "af_heart";
        ENABLE_PERSISTENT_CONFIG = "False";
        ENABLE_VERSION_UPDATE_CHECK = "False";
        RAG_EMBEDDING_MODEL_AUTO_UPDATE = "False";
        CONTENT_EXTRACTION_ENGINE = "docling";
        DOCLING_SERVER_URL = "http://docling:5001";
        ENABLE_WEB_SEARCH = "True";
        WEB_SEARCH_ENGINE = "searxng";
        SEARXNG_QUERY_URL = "http://searxng:8080/search?q=<query>";
        WEBUI_AUTH = "True";
        WEBUI_URL = "https://openwebui.cookiegigi.com";
        ENABLE_OAUTH_SIGNUP = "True";
        OAUTH_MERGE_ACCOUNTS_BY_EMAIL = "False";
        OAUTH_CLIENT_ID = "open-webui";
        OPENID_PROVIDER_URL = "https://auth.cookiegigi.com/.well-known/openid-configuration";
        OAUTH_PROVIDER_NAME = "Authelia";
        OAUTH_SCOPES = "openid email profile";
        OAUTH_CODE_CHALLENGE_METHOD = "S256";
        OPENID_REDIRECT_URI = "https://openwebui.cookiegigi.com/oauth/oidc/callback";
        CORS_ALLOW_ORIGIN = "https://openwebui.cookiegigi.com";
        TZ = "Europe/Paris";
      };
    };
    serviceConfig = {
      UMask = "0077";
      RestartSec = 5;
    };
  };

  # No boot autostart (2026-12-13): this unit hard-Requires llama + speaches,
  # so leaving it enabled would pull the GPU stack back in at boot and break
  # the immich-ML GPU exclusivity. The whole AI stack takes the GPU over on
  # demand via the ownership switch (modules/server/ai-stack.nix):
  #   systemctl start ai-stack
  systemd.services.open-webui.wantedBy = lib.mkForce [];
}
