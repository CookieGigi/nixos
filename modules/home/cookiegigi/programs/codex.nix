{pkgs, ...}: {
  home.packages = with pkgs; [
    codex
  ];

  home.persistence."/persist" = {
    directories = [
      # 0700: auth tokens + session transcripts (TODO security review:
      # home/persistence confidentiality).
      {
        directory = ".codex";
        mode = "0700";
      }
    ];
  };
}
