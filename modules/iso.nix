{lib, ...}: {
  boot.loader.systemd-boot.enable = lib.mkForce false;
  boot.supportedFilesystems = lib.mkForce ["btrfs" "vfat" "ext4"];
}
