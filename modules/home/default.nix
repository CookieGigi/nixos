{
  inputs,
  pkgs,
  ...
}: {
  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    # HM invokes this as `run $HOME_MANAGER_BACKUP_COMMAND "$target"`: a
    # single command word taking the colliding target as $1. Inline shell
    # snippets get word-split (and %s-expanded) at that call site, which
    # made every backup fail and left conflicting files unprotected.
    backupCommand = "${pkgs.writeShellScript "hm-backup" ''
      mv -fT "$1" "$1.$(${pkgs.coreutils}/bin/date +%s).hm-backup"
    ''}";
    extraSpecialArgs = {inherit inputs;};
  };

  imports = [
    ./cookiegigi
  ];
}
