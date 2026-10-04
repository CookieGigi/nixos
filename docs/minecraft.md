# Minecraft (NeoForge) on the server

A modded Minecraft Java server for two players, running as a Podman Quadlet
configured in `modules/server/containers/minecraft/`. It uses the
`itzg/minecraft-server:java25` image with `TYPE=NEOFORGE`, Minecraft `26.2` and
NeoForge `26.2.0.88`.

## Version pinning

Minecraft `26.3` is the current release, but NeoForge only publishes `beta`
builds for it. The server therefore stays on `26.2`, the newest version with a
stable NeoForge release. Fabric would allow `26.3`, at the cost of dropping the
larger NeoForge mod selection.

Upgrade `VERSION` and `NEOFORGE_VERSION` together after checking
`maven.neoforged.net`, back up the world first, and expect the mods to need
matching client versions. If a mod breaks on Java 25, drop the image to the
`java21` tag; NeoForge itself only requires Java 21.

## Network exposure

The game port is published on the LAN address only: `192.168.1.49:25565`. There
is no router port forward, no Cloudflare Tunnel route and no IPv6 or public
ingress for it. The firewall is not modified. RCON (25575) stays inside the
container and is not published; the image generates a random password on each
start and uses it for graceful shutdown and save coordination.

`ONLINE_MODE=FALSE` runs in offline mode: clients do not need a valid Mojang
account, but any player can claim any username, including an operator's, and
session authentication is not enforced. This is accepted because the game port
is reachable from the LAN only. Enable the whitelist as soon as the exact
usernames are known; offline mode plus no whitelist means anyone on the LAN can
join as anyone.

### Enabling the whitelist later

No whitelist is enforced yet, because an empty whitelist locks every player
out, ops included. Once the exact usernames are known, add to the `environments`
attribute in `container.nix` and rebuild:

```nix
ENABLE_WHITELIST = "TRUE";
WHITELIST = "player_one\nplayer_two";
OPS = "player_one";
```

Usernames are case-sensitive. With `ONLINE_MODE=FALSE` this is the only access
control, so do not skip it. Keep `WHITELIST` and
`OPS` in sync; the image rewrites the whitelist file on each start. Enabling
`ENFORCE_WHITELIST` also applies changes made with `/whitelist` commands
immediately.

## Storage

| Host path | Container path | Purpose |
| --- | --- | --- |
| `/persist/minecraft/data` | `/data` | World, mods, logs, server config, RCON password |

Everything lives under `/data`, so mods are in `/persist/minecraft/data/mods`
and mod settings in `/persist/minecraft/data/config`. Drop in `.jar`
files as the `minecraft` user; the container runs as UID 416 without
privileges. Back up `/persist/minecraft/data` with the server stopped to get a
consistent world.

The JVM heap is capped at 6 GiB with an 8 GiB systemd limit for the container,
leaving headroom above the heap so a loaded server is never killed mid-write.
The host has 15 GiB of RAM shared with the other services, so do not raise the
heap without checking what the AI and media containers are using.

## Mods

Mods are declared in `MODRINTH_PROJECTS` as a comma-separated list of Modrinth
slugs:

```nix
MODRINTH_PROJECTS = lib.concatStringsSep "," [
  "lithium"
  "ai-improvements"
  "neruina"
  "zfastnoise"
  "adaptive-performance-tweaks"
  "clumps"
  "chunky"
];
```

The image resolves each slug against the NeoForge loader and drops the jar into
`/data/mods`; entries removed from the list are deleted from the mods directory
on the next start. A slug that has no compatible NeoForge build fails startup
unless it is marked optional with a trailing `?`, for example `bluemap?`. Pin a
build with `slug:version` or `slug:release` when a newer one would break the
world.

| Mod | Side | Purpose |
| --- | --- | --- |
| `lithium` | both | Tick, physics and chunk handling baseline |
| `ai-improvements` | server | Cheaper entity AI pathfinding |
| `neruina` | both | Entity ticking fixes for mob grinders |
| `zfastnoise` | both | Faster worldgen noise |
| `adaptive-performance-tweaks` | server | Server tuning knobs; no automatic gain |
| `clumps` | both | Merges XP orbs, so fewer entities tick |
| `chunky` | both | Pregenerates the world to avoid exploration lag |

`clumps` and `adaptive-performance-tweaks` slightly change behaviour: XP orbs
merge into fewer entities, and the tuning knobs can be left at their defaults.
Keep every player on the same set.

Both players need the same Minecraft version, the same NeoForge version and the
same server-side mods on their clients. Client-only mods are not needed on the
server. Manual `.jar` files in `/persist/minecraft/data/mods` also work, but the
Modrinth list is easier to keep in sync between both machines.

These mods are server-side; the players only need the same Minecraft and
NeoForge versions plus the mods marked `both` above.

`UPDATE_ENABLED=FALSE` keeps the image from upgrading the game on start. An
unattended upgrade would break world and mod compatibility, so version changes
are a deliberate edit plus rebuild. Upgrading an existing world can corrupt it:
back up first.

## Operations

```sh
sudo systemctl status minecraft
sudo journalctl -u minecraft -f
sudo podman exec minecraft rcon-cli "whitelist add player_one"
```

The first start downloads NeoForge and generates the world, which can take
several minutes; the unit allows 30 minutes for it. Connect from
`192.168.1.49`, or `localhost` from the server itself.

The image follows the mutable `java25` tag. Review upstream release notes and
back up the world before bumping the tag. Floating tags are a known risk tracked
in [Cloudflare Tunnel](cloudflare-tunnel.md).
