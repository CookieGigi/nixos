{
  disko.devices = {
    disk = {
      main = {
        type = "disk";
        device = "/dev/nvme0n1";
        content = {
          type = "gpt";
          partitions = {
            ESP = {
              size = "1G";
              type = "EF00";
              content = {
                type = "filesystem";
                format = "vfat";
                mountpoint = "/boot";
                # Root-only ESP (vfat umask sets fmask + dmask): kills
                # bootctl's "world accessible" security-hole warnings.
                # Nothing user-facing reads /boot — only root and the
                # firmware (systemd-boot) do.
                mountOptions = ["umask=0077"];
              };
            };
            luks = {
              size = "100%";
              content = {
                type = "luks";
                name = "cookieluks";
                settings = {
                  allowDiscards = true;
                  bypassWorkqueues = true; # NVMe: skip dm-crypt workqueues
                };
                content = {
                  type = "btrfs";
                  subvolumes = {
                    # Subvolume name is the same as the mountpoint
                    "/@persist" = {
                      mountOptions = ["compress=zstd:1" "noatime"];
                      mountpoint = "/persist";
                    };
                    "/@nix" = {
                      mountOptions = [
                        "compress=zstd:1"
                        "noatime"
                      ];
                      mountpoint = "/nix";
                    };
                    "/@snapshots" = {
                    };
                  };
                };
              };
            };
          };
        };
      };
    };

    nodev = {
      "/" = {
        fsType = "tmpfs";
        mountOptions = ["size=4G" "mode=755"];
      };
    };
  };
}
