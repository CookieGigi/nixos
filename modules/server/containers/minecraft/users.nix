{pkgs, ...}: {
  users = {
    groups.minecraft.gid = 416;

    users.minecraft = {
      isSystemUser = true;
      uid = 416;
      group = "minecraft";
    };
  };

  systemd.tmpfiles.rules = [
    "d /persist/minecraft      0755 minecraft minecraft -"
    "d /persist/minecraft/data 0755 minecraft minecraft -"
  ];

  # The container runs as UID 416 without privileges, so every file it creates
  # below /data must already belong to that user.
  system.activationScripts.minecraft-ownership-migration = ''
    if [ -d /persist/minecraft/data ]; then
      ${pkgs.coreutils}/bin/chown -R minecraft:minecraft /persist/minecraft/data
    fi
  '';
}
