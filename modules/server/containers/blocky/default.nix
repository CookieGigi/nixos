_: {
  imports = [
    ./container.nix
    ./security.nix
    ./filesystems.nix
    # uid/gid 53 — matches the container's UserNS=keep-id:uid=53,gid=53 so
    # the ACME cert files (group blocky) are readable by the container process.
    ./users.nix
    ./acme.nix
  ];
}
