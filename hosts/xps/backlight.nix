{
  pkgs,
  ...
}: {
  # Cold boots reset the panel to the firmware default — 100%, eye-searing.
  # Normally systemd-backlight@ would restore the last brightness from
  # /var/lib/systemd/backlight, but / is a tmpfs and that directory is not
  # persisted, so nothing is ever restored here: warm reboots keep the old
  # register value, cold boots land at max. Pin the panel to 10% on every
  # boot instead.
  systemd.services.default-brightness = {
    description = "Set default screen brightness at boot (10%)";
    # After the (empty) restore so 10% always wins; before greetd so the
    # greeter never comes up at full blast.
    after = ["systemd-backlight@backlight:intel_backlight.service"];
    before = ["greetd.service"];
    wantedBy = ["multi-user.target"];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.brightnessctl}/bin/brightnessctl --device=intel_backlight set 10%";
    };
  };
}
