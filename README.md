# Latajacy Holender

**Latajacy Holender** ("The Flying Dutchman") is a Create: Aeronautics–centred survival and
exploration modpack for **Minecraft 1.21.1 / NeoForge**. Build and fly airships, industrialise
the world with Create, explore a hand-picked overworld full of structures and dungeons, and
follow a quest line — while Distant Horizons draws the horizon far past vanilla render distance.

The pack is designed to be played both in singleplayer and on a dedicated server.

## What's inside

### Create and Aeronautics
- **Create** and **Create: Aeronautics** with a large set of addons: hangars, lift and load,
  gyro stabilisers, toolguns, propellers, compact controls, delivery logistics, trains,
  factories, diesel generators and more.
- **Sable** physics for moving contraptions, airships and sub-levels.
- Extra Create content such as Copycats+, Deco, Framed, Diesel Generators, Numismatics,
  Steam 'n' Rails and Create: Deep Seas / High Seas.

### World generation
- **Tectonic**, **Regions Unexplored**, **Geophilic**, **Biolith**, **No Man's Land** and
  **Spelunkery** for varied, large-scale terrain, biomes and caves.
- **Distant Horizons** with server-side generation, so the far LOD horizon is built from the
  same seed, terrain mods and structures as the world you play in.
- **Distant Horizons** LODs are configured at BLOCK resolution, Medium quality, a 128-chunk
  radius. Final LOD detail and structure generation are kept on.

### Exploration and structures
- **Integrated Dungeons and Structures**, **Dungeons and Taverns**, **Towns and Towers**,
  **Medieval Buildings**, **YUNG's Better …** structure overhauls, **Deeper and Darker**, and
  **L_Ender's Cataclysm**.
- **Aeronautics Discovery**, **Create: Structures Arise**, and **Creat Aeronautics Structures**.

### Progression and RPG
- **FTB Quests** with **FTB Teams**, plus **KubeJS** scripting.
- **JustLeveling Fork**, **Silent Gear**, **Simply Swords**, **Relics / Artifacts**,
  **Spice of Life**, **Sophisticated Backpacks**, and Cataclysm-based combat.

### Presentation and quality of life
- **Iris Shaders** with several ready-to-use shader packs (Complementary Reimagined/Unbound,
  BSL, Photon, Rethinking Voxels, Solas).
- Resource packs for animations, leaves, crops, enchantment icons and UI.
- **EMI** + **JEI**, **Xaero's Minimap / World Map**, **Jade**, **FTB Quests**, **Simple Voice
  Chat**, carry/inventory utilities and many small usability mods.

## Requirements

| | |
|---|---|
| Minecraft | 1.21.1 |
| Mod loader | NeoForge 21.1.267 (installed by the pack) |
| Java | Java 21 |
| Memory | 6 GB allocated minimum; 8–10 GB recommended with shaders + Distant Horizons |
| Storage | Allow several GB for the instance and Distant Horizons LOD data |
| GPU | A dedicated or recent integrated GPU; shaders need more headroom |

Distant Horizons stores LOD data on disk and can grow over time. Keep some free space on the
drive that holds the instance (or the server world).

## Installation

### Modrinth App / Prism Launcher / MultiMC (recommended)

1. Download `Latajacy Holender-<version>.mrpack` from the releases/exports folder.
2. In your launcher choose **Add instance → Import from file** and select the `.mrpack`.
3. Allocate memory (8 GB is a good starting point; 10 GB if you enable shaders and a large
   Distant Horizons radius).
4. Launch. The first start is slower while models and Distant Horizons data are prepared.

### packwiz

The repository is a [packwiz](https://packwiz.infra.link/) pack (`pack.toml`). Point
`packwiz-installer-bootstrap` at this repository's `pack.toml`, or run
`packwiz-installer-bootstrap.jar <url-to-pack.toml>` from inside the instance.

### Dedicated server

The repository's `config/` is kept in the **server** profile, so a packwiz-based server can
consume the pack directly. This is the recommended setup for a Docker image that pulls
`pack.toml` from this repository:

1. Point the image at this repository's `pack.toml`.
2. Accept the EULA (`eula=true`).
3. Allocate memory in the start script (6–8 GB is typical for this pack).
4. Make sure port `25565` (or your chosen port) is reachable.

Nothing has to be exported for the server. If your host cannot pull packwiz, build an optional
server archive with the commands in [Exporting the pack](#exporting-the-pack).

> **Important for Distant Horizons:** the server is the authority for LOD generation. If the
> server runs an older or different `DistantHorizons.toml`, clients will see missing trees,
> structures or detail no matter what the client config says. Keep the server on the same
> pack version as the clients.

## First launch

- Distant Horizons generates LOD data in the background. The first minutes in a new area are
  heavier while that data is built; later visits are much cheaper.
- Choose a shader in **Video Settings → Shader Packs**. The pack ships several options, from
  lighter setups to heavy ones.
- Keybinds are pre-set for common mods. Check **Options → Controls** if something conflicts.
- If you change world-generation settings later and the LODs look stale, delete the Distant
  Horizons database so it can be rebuilt:
  - Client / singleplayer: `Distant_Horizons_server_data/` in the instance folder.
  - Dedicated server: `Distant_Horizons_server_data/` in the server folder.
  - Deleting it is safe; it only removes cached LOD data.

## Exporting the pack

The repository is kept in the **server** profile. Clients use an `.mrpack` built from the
**client** profile. The role only changes thread counts, physics substeps, entity activation
ranges and Distant Horizons network limits; the mod list and visuals are the same.

Leave `--cores` out to use the core count of the machine running the command.

### Server (packwiz / Docker)

No archive and no role switch are needed — the default repository state is already the server
profile. Keep it that way and let the Docker image pull `pack.toml`.

To regenerate the server profile explicitly:

```bash
python3 tools/config_scale.py --role server --cores <server-cores>
packwiz refresh
```

### Client (mrpack)

Use the export script. It reads the pack name and version from `pack.toml`, applies the client
profile, exports, copies the result to the default archive name, and restores the server profile
automatically:

```bash
tools/export.sh client <client-cores>        # Linux / macOS
tools\export.bat client <client-cores>       # Windows
```

The output is `<name>-<version>-client.mrpack`, plus a copy at `<name>-<version>.mrpack`.
Omitting the core count uses the core count of the machine running the script.

### Server without packwiz

Two archive styles are available; both use the server profile:

- `<name>-<version>-server.mrpack` — manifest-based, for launchers or a packwiz-compatible installer.
- `<name>-<version>-server.zip` — plain archive with `mods/` and `config/` at the root, for
  extracting directly into an existing server directory.

```bash
tools/export.sh server <server-cores>          # mrpack (Linux / macOS)
tools/export.sh server <server-cores> --zip    # plain zip
tools\export.bat server <server-cores>         # mrpack (Windows)
tools\export.bat server <server-cores> --zip   # plain zip
```

The plain zip is built by downloading the files listed in the pack manifest and copying the
server-side configs, so it contains the actual jars instead of download metadata. The first build
downloads several hundred MB and can take a few minutes; later builds reuse
`~/.cache/holender-plain`.

The zip contains only mods and configs. It does not include `eula.txt`, `server.properties`, or
the NeoForge server itself — prepare those with your host or the NeoForge installer first.

Both scripts end in the correct profile, so a packwiz server keeps receiving server-tuned
configs.

See [`OPTIMIZATIONS.md`](OPTIMIZATIONS.md) for what each profile changes and how to re-tune it.

A few mod versions are pinned because newer builds break other mods in the pack. Avoid a blind
`packwiz update --all`; the pinned versions and the reasons are listed in `OPTIMIZATIONS.md`.

## Credits

This pack assembles mods by their respective authors. Please support them on Modrinth and
CurseForge. Pack-specific configuration and tooling live in this repository.
