{
  # Rootful keep-id maps container UID 50 to host root, not host UID 50.
  # Restart zot.service explicitly after rotating this bind-mounted secret.
  sops.secrets."zot-htpasswd".mode = "0400";
}
