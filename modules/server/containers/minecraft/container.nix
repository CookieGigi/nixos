{lib, ...}: let
  # JVM heap. The Fabric server needs headroom above the heap for metaspace,
  # direct buffers and world generation, hence the separate cgroup limit.
  # Killing the server mid-write risks a corrupted world, so keep the limit
  # above the heap instead of trimming it to match.
  initHeap = "3G";
  maxHeap = "6G";
  memoryLimit = "8G";

  # Published on the LAN address only: no forward on the router, nothing on the
  # public interfaces and no Cloudflare route for this port.
  lanAddress = "192.168.1.49";
in {
  virtualisation.quadlet.containers.minecraft = {
    unitConfig = {
      Description = "Minecraft (Fabric) server";
      Wants = ["network-online.target"];
      After = ["network-online.target"];
      RequiresMountsFor = "/persist/minecraft";
    };

    containerConfig = {
      image = "docker.io/itzg/minecraft-server:java25@sha256:f9553fde1405edf648d3a92d5f45d314232d2dbb4c535350f9925affe471e088";
      name = "minecraft";
      user = "416";
      group = "416";
      publishPorts = ["${lanAddress}:25565:25565/tcp"];
      volumes = ["/persist/minecraft/data:/data"];
      environments = {
        EULA = "TRUE";
        TYPE = "NEOFORGE";
        # NeoForge has no stable build for 26.3 yet, only 26.3.0.x-beta, so the
        # game is pinned to the newest version with a stable NeoForge release.
        # Bump both together after checking maven.neoforged.net.
        VERSION = "26.2";
        NEOFORGE_VERSION = "26.2.0.88";
        # Server-side performance mods, comma separated Modrinth slugs. Lithium is the
        # baseline; the rest target entity AI, worldgen and tuning.
        MODRINTH_PROJECTS = lib.concatStringsSep "," [
          "lithium"
          "ai-improvements"
          "zfastnoise"
          "adaptive-performance-tweaks"
          "clumps"
          "chunky"
        ];
        # Auto-update would move the game version and break world and mod
        # compatibility, so upgrades stay a deliberate rebuild.
        UPDATE_ENABLED = "FALSE";
        INIT_MEMORY = initHeap;
        MAX_MEMORY = maxHeap;
        USE_AIKAR_FLAGS = "TRUE";
        # Offline mode: no Mojang account required, but any client can claim
        # any name, including an operator's. Compensate with a whitelist.
        ONLINE_MODE = "FALSE";
        MAX_PLAYERS = "8";
        # LEVEL maps to the level-name property; its name does not match the
        # property. The seeded world gets its own directory so the default one
        # stays on disk and can be restored with LEVEL = "world".
        LEVEL = "seeded";
        SEED = "8500081009970950196";
        DIFFICULTY = "normal";
        GAMEMODE = "survival";
        # No spawn protection: ops can build at spawn and mobs can be killed there.
        SPAWN_PROTECTION = "0";
        VIEW_DISTANCE = "10";
        SIMULATION_DISTANCE = "8";
        SYNC_CHUNK_UPLOADS = "FALSE";
        MOTD = "cookiegigi.com";
        TZ = "Europe/Paris";
      };
      dropCapabilities = ["all"];
      noNewPrivileges = true;
    };

    serviceConfig = {
      Restart = "always";
      RestartSec = 5;
      # First start downloads Fabric and generates the world.
      TimeoutStartSec = 1800;
      # RCON shutdown is graceful; give the world time to save.
      TimeoutStopSec = 180;
      MemoryMax = memoryLimit;
    };
  };
}
