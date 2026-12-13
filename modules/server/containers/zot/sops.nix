{
  # Podman's rootful keep-id now maps container UID 50 to the host zot user
  # (uid 50) instead of host root, so the process reads the secret as its own
  # uid — it must be zot-owned.
  # Restart zot.service explicitly after rotating this bind-mounted secret.
  sops.secrets."zot-htpasswd" = {
    mode = "0400";
    owner = "zot";
    group = "zot";
  };
}
