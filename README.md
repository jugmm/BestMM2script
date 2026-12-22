# MM2 Monitor

One repository for the bundled script, source modules, retained monitor, dependencies, documentation, and offline tests.

## Loader

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/jugmm/BestMM2script/main/dist/MM2-Monitor.luau"))()
```

Paste that line instead of the complete bundle. The URL follows `main`, so updates to the bundle are picked up on the next load. It requires a runtime that supplies `game:HttpGet` and `loadstring`; it is not a standard Roblox Studio loader. The equivalent line is also in [script.lua](script.lua).

**Status: v6 candidate.** Offline checks pass; this build has not been loaded into Roblox during this review. Full Pulse feature parity and live validation are unfinished. Packaging it here does not change that status.

## Contents

| Path | Purpose |
| --- | --- |
| `dist/MM2-Monitor.luau` | Complete public bundle fetched by the loader. No local checkout is needed to use it. |
| `src/*.luau` | UI, feature, state, and lifetime modules. |
| `src/monitor/` | Retained detector, map, session, and accounting modules used by the offline tests. |
| `baseline/monitor-v5.2.luau` | Sanitized baseline used by the builder; no personal exact-name blocklist. |
| `vendor/` | Pinned Obsidian/icon source, hashes, and MIT notices. |
| `tools/build.py` | Deterministic UTF-8/LF public bundle builder. |
| `tests/` | Synthetic unit fixtures, retained regression suite, and results. |
| `docs/` | Control reference, design notes, and known limitations. |

The exact original autoexec backup stays outside this public repository. Supplied third-party reference archives and video are not redistributed.

## Building and checking

Python 3.10+ builds the bundle without downloading dependencies or executing the Roblox script:

```text
python tools/build.py
```

Offline checks need the official [Luau CLI](https://github.com/luau-lang/luau/releases), including `luau` and `luau-compile`. Put both tools on PATH or set `LUAU_BIN` to their directory:

```text
python tests/run_tests.py
```

The tests compile the bundle, run synthetic schema/lifetime/configuration fixtures, and run the retained detector/accounting regressions. They do not join a server or execute the bundled UI library. The whole suite is contained in this repository.

## UI and behavior

The seven tabs are Auto Farm, Combat, Player, Visuals, Murderer, Sheriff, and Settings. [All controls and defaults](docs/CONTROL_REFERENCE.md) are documented individually. Settings excludes Interface and Behavior groups. All gameplay automation switches start off; explicitly loading a saved profile can enable its saved switches.

Home toggles the menu. F8 opens the retained floor plan. End stops coin farming. Q attempts a shot at the currently known murderer when a gun is ready. The retained server monitor can still hop when only one player remains, along with its other existing hop policies.

The ESP implementation pools overlays, caches rig links, throttles visibility checks, and caps pickup labels. Optimizer and movement changes track ownership for restoration on disable or unload. These are implementation properties, not measured performance guarantees.

See [status and limitations](docs/STATUS.md) and [UI reference notes](docs/DESIGN_REFERENCES.md). Bundled dependency licenses are listed in [third-party notices](THIRD_PARTY_NOTICES.md).
