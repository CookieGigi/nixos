{config, ...}: {
  # pnpm's content-addressed package store (~3.5G live, version dirs v10
  # for pnpm 10 / v11 for pnpm >= 11 live under store-dir).
  #
  # Without an explicit store-dir pnpm defaults to ~/.local/share/pnpm/store,
  # which is tmpfs here — and when it notices a project lives on another
  # filesystem (~/Projects is a /persist bind) it silently relocates the
  # store to that filesystem's root: ~/Projects/.pnpm-store, an
  # unconfigured cache that rode the Projects persistence bind and evaded
  # every cache policy until the 2026-12 TODO audit found it. Pinning the
  # store puts it in the persisted cache cluster beside .cache/uv
  # (persistence.nix) with the same state-in-disguise treatment:
  # regenerable, but a bare drop re-downloads everything on the next
  # install.
  #
  # Two files, because pnpm changed its global-config format after 10:
  # pnpm 10 reads the ini `rc` (store-dir=) and ignores config.yaml;
  # pnpm >= 11 read the YAML `config.yaml` (storeDir:) and ignore `rc`
  # — verified empirically against 10.14.0 / 11.13.1 / 12.9.0 with
  # `pnpm store path` under fake HOMEs; `pnpm config set --global`
  # writes exactly the file each version reads. Both declare the same
  # value, so any pinned pnpm resolves its store here (the version dir
  # is appended: ~/.cache/pnpm/store/vN).
  #
  # Store symlinks: `pnpm config set --global` can't write into them —
  # declare changes in this module instead.
  xdg.configFile."pnpm/rc".text = ''
    store-dir=${config.xdg.cacheHome}/pnpm/store
  '';

  xdg.configFile."pnpm/config.yaml".text = ''
    storeDir: ${config.xdg.cacheHome}/pnpm/store
  '';
}
