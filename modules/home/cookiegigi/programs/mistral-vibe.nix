{
  inputs,
  pkgs,
  ...
}: {
  home.packages = [
    inputs.mistral-vibe.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];

  home.persistence."/persist" = {
    directories = [
      # 0700: session logs + transcripts (TODO security review:
      # home/persistence confidentiality).
      {
        directory = ".vibe";
        mode = "0700";
      }
    ];
  };
}
