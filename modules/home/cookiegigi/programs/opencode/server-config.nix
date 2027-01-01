{
  lib,
  pkgs,
  ...
}: let
  base = import ./config.nix {inherit pkgs;};
  agents = import ./agents {};

  # Centralized model registry shared with llama-cpp.nix
  models = import ../../../../server/models.nix;

  modelStem = file: pkgs.lib.removeSuffix ".gguf" file;

  mkOpencodeModel = model: {
    inherit (model) name;
    value = {
      id = modelStem model.file;
      name = model.displayName;
      inherit (model) family reasoning;
      status = "active";
      temperature = true;
      tool_call = model.toolCall;
      limit = {
        context = model.ctxSize or 8192;
        output = 4096;
      };
      cost = {
        input = 0;
        output = 0;
      };
      modalities = {
        input =
          if model.vision
          then ["text" "image"]
          else ["text"];
        output = ["text"];
      };
    };
  };

  serverConfig =
    base.config
    // {
      "$schema" = "https://opencode.ai/config.json";
      model = "local/qwen-3.5-9b";
      small_model = "local/qwen-3.5-4b";
      agent = agents;

      provider = {
        local = {
          id = "local";
          name = "Local llama.cpp";
          npm = "@ai-sdk/openai-compatible";
          options = {
            baseURL = "http://localhost:8080/v1";
            apiKey = "dummy";
          };
          models = pkgs.lib.listToAttrs (map mkOpencodeModel models);
        };
      };
    };

  opencodeJson = (pkgs.formats.json {}).generate "opencode-server.json" serverConfig;
in {
  imports = [./default.nix];

  xdg.configFile."opencode/opencode.json".source = lib.mkForce opencodeJson;

  # Declared here (not in default.nix, which xps also imports): the xps
  # side declares these 0700 in persistence.nix (TODO security review:
  # home/persistence confidentiality); the server keeps the impermanence
  # default until its own review.
  home.persistence."/persist" = {
    directories = [
      ".local/share/opencode"
      ".local/state/opencode"
    ];
  };
}
