{
  environment.etc."containers/systemd/signal-cli.network".text = ''
    [Network]
    NetworkName=signal-cli
    # Signal needs Internet egress, but only Hermes shares this bridge.
    Options=isolate=true
  '';

  virtualisation.quadlet.containers.signal-cli = {
    unitConfig = {
      Description = "Signal CLI HTTP daemon for Hermes";
      After = ["network-online.target" "signal-cli-network.service"];
      Requires = ["signal-cli-network.service"];
      RequiresMountsFor = "/persist/signal-cli";
    };
    containerConfig = {
      image = "docker.io/bbernhard/signal-cli-rest-api:rootless-latest";
      name = "signal-cli";
      networks = ["signal-cli.network"];
      user = "410";
      group = "410";
      volumes = ["/persist/signal-cli:/home/.local/share/signal-cli"];
      # Hermes uses the native HTTP API, not the image's REST wrapper.
      entrypoint = "/usr/bin/signal-cli-native";
      exec = "--config /home/.local/share/signal-cli daemon --http 0.0.0.0:8080 --no-receive-stdout";
      healthCmd = "curl -fsS http://127.0.0.1:8080/api/v1/check";
      environments.TZ = "Europe/Paris";
      noNewPrivileges = true;
      dropCapabilities = ["all"];
    };
    serviceConfig.RestartSec = 5;
  };
}
