# Optimizations

This document explains the performance tuning that ships with **Latajacy Holender**, why each
change is there, and how to re-tune it for different hardware or play styles. It is written for
pack maintainers and server admins, and deliberately avoids assumptions about one specific
machine.

The guiding rule is: **keep the visual feature set** (BLOCK-resolution Distant Horizons LODs,
structures and trees in LODs, shaders, SSAO, anti-aliasing, clouds) and remove CPU
oversubscription, redundant work and unbounded background load instead.

## Design goals

1. **Do not starve the frame.** Minecraft's client is mostly limited by one render thread and a
   handful of worker pools. Giving every mod "all cores" makes them fight the render thread.
2. **Separate client and server budgets.** A client must leave headroom for rendering; a
   dedicated server has no render thread and can spend more cores on ticking and generation.
3. **Prefer bounded background work.** Distant Horizons, chunk generation and physics should
   always make progress, but never monopolise the CPU.
4. **Change slow paths, not visuals.** When a mod exposes both a cheap and a pretty option, keep
   the pretty one unless it is measurably the bottleneck.

## Repository roles and exports

The repository is a single packwiz source that is kept in the **server** profile. A dedicated
server can then consume the repository directly with packwiz (for example a Docker image that
pulls `pack.toml`); clients install a `.mrpack` exported from the **client** profile.

| Profile | How it is consumed | Main differences |
|---|---|---|
| Server (default) | packwiz pulls `pack.toml` from the repo | Larger worker pools, more physics substeps, server tick budget |
| Client | `<name>-<version>-client.mrpack` | Render-friendly thread caps, lighter physics, client tick budget |

`tools/config_scale.py` rewrites only the fixed-value configs; C2ME scales itself at runtime from
its own expression, so both profiles use the same C2ME file.

### Server (default)

No export step. Keep the repository in the server profile and let the server pull it:

```bash
python3 tools/config_scale.py --role server --cores <server-cores>
packwiz refresh
```

### Client

Use the export script. It reads name/version from `pack.toml`, applies the client profile,
exports, refreshes the default archive name, and restores the previous (server) profile:

```bash
tools/export.sh client <client-cores>        # Linux / macOS
tools\export.bat client <client-cores>       # Windows
```

Output is written as `<name>-<version>-client.mrpack` and copied to
`<name>-<version>.mrpack`. Omitting the core count uses the current machine's physical cores.

### Optional server archive

Hosts that cannot pull packwiz can install an archive instead. There are two styles:

```bash
tools/export.sh server <server-cores>          # .mrpack, manifest-based
tools/export.sh server <server-cores> --zip    # .zip with mods/ and config/
tools\export.bat server <server-cores> --zip   # Windows
```

`--zip` expands the exported manifest: it downloads the jars for the server side, verifies their
hashes, filters out client-only files, copies the server-profile configs, and writes a normal zip
with `mods/` and `config/` at the root. The archive is large (several hundred MB) because it
contains the actual jars; downloads are cached in `~/.cache/holender-plain` for later runs.

The zip does not contain the NeoForge server, `eula.txt`, or `server.properties`; install the
loader and configure those as usual, then extract the archive into the server directory.

Both scripts finish in the correct profile, so a packwiz pull after the export still receives
server-tuned configs.

`--cores` affects only the fixed-value worker counts (Distant Horizons, Sodium, World Preview);
omitting it uses the current machine's detected physical core count.

## Thread budgeting

### Distant Horizons

DH runs several worker pools (LOD building, world generation, network). On a client, those pools
compete directly with the render thread, so they are capped and rate-limited:

- **Client:** `numberOfThreads = max(1, min(3, cores // 3))`, `threadRunTimeRatio = 0.6`,
  `threadPriority = 3`. On small machines this is one or two threads at partial duty cycle.
- **Server:** `numberOfThreads = max(2, min(8, cores - 1))`, full duty cycle, normal priority.
  A dedicated server has no render thread, so DH can use the spare cores.

LODs still reach full detail; they simply arrive a little more gently. The cap is about
*scheduling*, not quality.

### C2ME

C2ME's worker count is set from a native expression instead of a fixed number, so the same config
works on any machine:

```
max(1, min(if(is_smt_probably_enabled, cores, cpus) - if(is_client, 4, 1),
           (mem_gb - if(is_client, 2.0, 0.5)) * 2.0))
```

A client reserves about four logical CPUs for rendering and the main thread; a server reserves
one. The memory term prevents oversized pools on small-RAM hosts. Because it is evaluated at
startup, users do not need to edit C2ME when they change hardware.

### Sodium chunk builders

Chunk meshing is the usual cause of a stutter when crossing chunk borders. The client uses

```
chunk_builder_threads = max(2, min(4, cores - 2))
```

so meshing has real parallelism without taking every core away from rendering. The dedicated
server variant sets the value to `0` (irrelevant there). `cpu_render_ahead_limit = 2` limits how
much CPU work Sodium may buffer ahead of the GPU, which shortens frame spikes at the cost of a
slightly shorter render pipeline.

### World Preview

World Preview's map renderer is capped to a small pool on the client and a larger one on the
server. It is a background convenience feature and should never outrank gameplay threads.

## Rendering and visual cost

### Sodium

- `chunk_build_defer_mode = ALWAYS`: uploads are batched, which reduces main-thread
  stalls.
- `animate_only_visible_textures = true`: no animation work for off-screen textures.
- Entity culling and fog occlusion stay enabled.
- `use_no_error_g_l_context = true` removes per-call GL error checks on drivers where it is safe.

### Dynamic lights

Sodium Dynamic Lights, Create Sable Dynamic Lights and Interactive Foliage were removed from
the pack. They were already disabled in practice; when enabled they add per-frame lightmap,
light-source scan and per-section foliage meshing costs that are large relative to their visual
benefit. This is a deliberate removal, not a hidden downgrade — if you want them back, add the
mods and expect a measurable frame-time cost.

### Entity Culling

Occlusion tracing is useful but can become expensive with many entities and complex terrain.
The shipped values are deliberately conservative:

- `tracingDistance = 64`
- `captureRate = 10`
- `sleepDelay = 20`
- `tickCulling = true`, `safeMode = true`

Nearby entity hiding still works; long-range voxel tracing is reduced. Increase the tracing
distance only if you value distant entity occlusion more than frame time.

### ModernFix

`mixin.perf.dynamic_resources=true` makes model/resource loading lazy. This lowers startup time
and reduces peak memory and GC pressure. It does not change in-game visuals.

### Shaders

The pack ships several shader packs and leaves the choice to the player. Shader cost is highly
dependent on the pack and its settings; if frames are low, the first thing to try is a lighter
shader or lower shadow resolution, not a mod removal.

## Distant Horizons quality and world generation

The LOD settings are chosen to keep the horizon readable and continuous:

- `lodChunkRenderDistanceRadius = 128`
- `maxHorizontalResolution = BLOCK`
- `horizontalQuality = MEDIUM`, `verticalQuality = MEDIUM`
- `vanillaFadeMode = DOUBLE_PASS`, `ditherDhFade = true` for a smooth blend into vanilla chunks
- `enableBlockModels = true`, `enableNonCollidingBlockModels = true` so nearby LOD blocks keep
  their real shapes

World generation is configured so LODs contain **trees and structures**, not just a bare
surface:

- `generatorPlan = "SURFACE_THEN_CHUNKS"` — generate the rough surface first, then fill in
  features such as trees and villages.
- `chunkGeneratorMode = "INTERNAL_SERVER"` — ask the real server chunk generator to produce each
  chunk. This is the mode that generates structures correctly. It is heavier than `FEATURES`
  (which skips structures), so it is paired with the server-side safeguards below.
- `pauseIfMovingQuickly = false` — generation keeps running while you fly or travel. If this is
  `true`, fast movement can leave LODs stuck at the surface-only pass.
- `limitIfServerUnhealthy = true` — DH pauses generation if the server tick is already struggling.
- `surfaceRegenMaxDistancePercent = -1.0` — allow the second pass across the full view distance.

Network and sync settings balance completeness against stutter:

- `synchronizeOnLoad = true`, `syncOnLoadRateLimit = 50`,
  `maxSyncOnLoadRequestDistance = 4096` — pull existing full-detail LODs when joining.
- `enableRealTimeUpdates = true`, `realTimeUpdateDistanceRadiusInChunks = 128` — live updates
  within the rendered radius.
- `generationRequestRateLimit = 20`, `maxGenerationRequestDistance = 4096`.
- `playerBandwidthLimit = 500`, `enableAdaptiveTransferSpeed = true` — let DH slow down
  transfers automatically if the connection or client cannot keep up.

> **The server is authoritative.** In multiplayer, DH's world-generation and sync settings come
> from the server. If a client sees missing trees or structures, check the server's
> `config/DistantHorizons.toml` first. Installing the client pack on the server (or the server
> variant with an old config) is the usual cause.
>
> **SeedGen is intentionally not installed.** The 0.9.1 build predates DH 3.4 and fails to
> apply its `WorldGeneratorInjector` accessor on 3.4.1. That error aborts DH's
> `ServerLevelModule` request thread, so the server stops answering LOD requests and only
> vanilla chunks around the player remain. DH's native server-side generator is used instead.
> Re-add SeedGen only after a DH 3.4.1-compatible build exists and the server log no longer
> contains `InvalidAccessorException` / `Mixin apply for mod seedrenderer failed`.

### When LODs look stale

Changing generator settings does not rewrite LOD data that already exists. After changing
`generatorPlan`, `chunkGeneratorMode`, compression or block-model settings, delete the LOD
database so it can be rebuilt:

- Client / singleplayer: `Distant_Horizons_server_data/` in the instance folder.
- Dedicated server: `Distant_Horizons_server_data/` in the server folder.

The folder is a cache of generated LODs; deleting it is safe. Rebuilding a large area takes time
and is CPU/disk heavy, so do it when the server is otherwise idle.

### Fidelity vs. cost

If you need more performance and accept a visual trade-off, these are the effective knobs, in
rough order of impact:

| Setting | Effect |
|---|---|
| `lodChunkRenderDistanceRadius` | How far LODs render; lower is cheaper |
| `maxHorizontalResolution` | `BLOCK` → `FOUR_BLOCKS`/`CHUNK` cuts detail and memory |
| `horizontalQuality` / `verticalQuality` | `MEDIUM` → `LOW` lowers LOD density |
| `enableBlockModels` | Turn off to render distant blocks as cubes |
| `realTimeUpdateDistanceRadiusInChunks` | Smaller live-update radius |
| `synchronizeOnLoad` | Disable to skip join-time sync (faster join, slower fill-in) |

The shipped defaults intentionally keep the high-fidelity side of each choice.

## Server-side tuning

### Sable physics

Sable's sub-level physics runs on the server thread. The client variant uses one substep per
tick; the dedicated server variant uses two for more accurate airship behaviour. Fewer substeps
means less server-thread time per tick and slightly less precise contraptions.

### ServerCore

ServerCore lowers entity ticking when the server is over budget and can skip distant entities:

- Client host: `target-mspt = 17`, activation ranges enabled with conservative 64–96 block radii.
- Dedicated server: `target-mspt = 50`, activation range disabled so every loaded entity ticks
  and farms/contraptions behave predictably; ServerCore only starts reducing settings when the
  server exceeds the 50 MSPT budget.

Create contraptions and minecarts are exempt from activation-range skipping so automation keeps
working. Nearby gameplay is unchanged; the savings come from entities far from players.

### Simulation and entity distance

`simulationDistance` and `entityDistanceScaling` are left at the player's preference rather than
forced by the pack. Lowering them reduces tick and render cost if you need more headroom, but it
changes gameplay and visible entity range, so it is a user choice.

## Framerate cap

On a CPU-bound client, an uncapped framerate mostly adds frame-time variance and heat. Capping
to the monitor's refresh rate (or slightly below) usually gives smoother input and lower power
draw. The pack does not force a cap; set it in **Options → Video Settings → Max Framerate**.

## Compatibility pins

Some mod versions are pinned because newer builds break other mods in the pack. Do not update
them blindly with `packwiz update --all`:

- **Sodium 0.8.13** + **Sodium Extra 0.9.5** + **Reese's Sodium Options 2.2.6** — Sodium
  0.8.14-beta renames fluid-render mixin targets (`getTexU/getTexV` →
  `sodium$getTexU/sodium$getTexV`) that Veil 4.3.2 (used by Sable) still needs.
- **Flerovium 1.2.0** — 1.2.1 hard-requires Sodium ≥ 0.8.14-beta.2 and refuses to load with the
  stable Sodium above.
- **Distant Horizons SeedGen is not installed** — 0.9.1 targets pre-3.4 DH internals and
  crashes DH's server request thread on 3.4.1. Use DH's built-in server-side generator until a
  compatible SeedGen release is available.

If you upgrade Sodium, check Veil/Sable and Flerovium together, not one at a time.

## Measuring changes

Two tools are included in the repository (excluded from the exported pack):

- `tools/config_scale.py` — regenerates fixed-value configs for a role and core count.
- `tools/metrics/metrics.py` — fetches, stores and summarises Spark profiles and process-level
  CPU/GPU samples.

A typical investigation:

1. Capture a Spark profile on the client while reproducing the problem:
   `/sparkc profiler start --timeout 120 --force-java-sampler --thread * --not-combined`
2. Stop it and upload, or fetch the URL with the metrics tool.
3. Compare worst tick windows and self-time per mod before and after a change.
4. Change **one** variable at a time; thread-cap changes in particular can trade one bottleneck
   for another.

For deepest analysis, prefer a profile that includes Java thread data (`--force-java-sampler`).
Without it, Spark may return an empty thread list on some clients.

## Applying changes

After editing configs, keep the repository in the **server** profile (the default) and rebuild
the client archive with the helper script:

```bash
packwiz refresh
tools/export.sh client <client-cores>        # Linux / macOS
tools\export.bat client <client-cores>       # Windows
```

The script restores the server profile at the end. Keep `pack.toml` and `index.toml` in sync;
never hand-edit packwiz metadata files.
