{pkgs, ...}: {
  users.groups = {
    wger.gid = 413;
    wger-db.gid = 414;
    wger-cache.gid = 415;
  };

  users.users = {
    wger = {
      isSystemUser = true;
      uid = 413;
      group = "wger";
    };
    wger-db = {
      isSystemUser = true;
      uid = 414;
      group = "wger-db";
    };
    wger-cache = {
      isSystemUser = true;
      uid = 415;
      group = "wger-cache";
    };
  };

  systemd.tmpfiles.rules = [
    "d /persist/wger          0700 root root -"
    "d /persist/wger/postgres 0700 wger-db wger-db -"
    "d /persist/wger/redis    0700 wger-cache wger-cache -"
    "d /persist/wger/media    0755 wger wger -"
    "d /persist/wger/static   0755 wger wger -"
    "d /persist/wger/beat     0700 wger wger -"
  ];

  system.activationScripts.wger-ownership-migration = ''
    for dir in media static beat; do
      if [ -d /persist/wger/$dir ]; then
        ${pkgs.coreutils}/bin/chown -R wger:wger /persist/wger/$dir
      fi
    done
    if [ -d /persist/wger/postgres ]; then
      ${pkgs.coreutils}/bin/chown -R wger-db:wger-db /persist/wger/postgres
    fi
    if [ -d /persist/wger/redis ]; then
      ${pkgs.coreutils}/bin/chown -R wger-cache:wger-cache /persist/wger/redis
    fi
  '';
}
