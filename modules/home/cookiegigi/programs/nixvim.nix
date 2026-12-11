_: {
  programs.nixvim = {
    enable = true;
    defaultEditor = true;
    vimAlias = true;
    viAlias = true;

    nixpkgs.useGlobalPackages = true;

    imports = [
      # The unified config tree (editor + plugins + all languages). Any
      # per-project extension belongs in a project devShell via makeNixvim,
      # importing ./nixvim/default.nix -- see the nixvim-project-overrides
      # skill.
      ./nixvim/default.nix
    ];
  };
}
