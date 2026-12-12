# The DEV flake composed these per project through a registry; the unified
# system-wide config just enables every language unconditionally. Adding a
# language = one file here + one import line.
_: {
  imports = [
    ./csharp.nix
    ./docker.nix
    ./json.nix
    ./markdown.nix
    ./nix.nix
    ./python.nix
    ./rust.nix
    ./toml.nix
    ./typescript.nix
    ./yaml.nix
  ];
}
