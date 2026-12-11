# The DEV flake composed these per project through a registry; the unified
# system-wide config just enables every language unconditionally. Adding a
# language = one file here + one import line.
_: {
  imports = [
    ./nix.nix
    ./python.nix
    ./typescript.nix
  ];
}
