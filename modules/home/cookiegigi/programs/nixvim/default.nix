{pkgs, ...}: {
  # Snacks.picker.grep() shells out to rg, so it has to be on the nvim
  # wrapper's PATH -- the same reason fd and lazygit live in plugins/snacks.nix.
  extraPackages = with pkgs; [ripgrep];

  imports = [
    ./opts.nix
    ./colorscheme.nix
    ./performance.nix
    ./lsp.nix
    ./diagnostic.nix
    ./plugins
    ./languages
    ./keymap.nix
  ];
}
