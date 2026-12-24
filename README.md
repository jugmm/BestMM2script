# bitchbot.cc

Private repository for the bitchbot.cc script: bundle, source modules, retained monitor, documentation, and offline tests.

## Loader

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/jugmm/BestMM2script/main/dist/MM2-Monitor.luau"))()
```

The URL follows `main`, so updates to the bundle are picked up on the next load. It needs a runtime that supplies `game:HttpGet` and `loadstring`. The same line is in [script.lua](script.lua). While the repository is private, that raw URL only works with an access token, so a plain `HttpGet` of it will fail.

**Status: v6 candidate.** It loads and the menu builds on a live client. Coin collection, ESP on other players, saved configs and the Luau test suite are not yet verified. See [status](docs/STATUS.md).

## Contents

| Path | Purpose |
| --- | --- |
| `dist/MM2-Monitor.luau` | Complete public bundle fetched by the loader. No local checkout is needed to use it. |
| `src/*.luau` | Feature, state, and lifetime modules. `Snowfall.luau` is the UI library (Drawing based). |
| `src/monitor/` | Retained detector, map, session, and accounting modules used by the offline tests. |
| `baseline/monitor-v5.2.luau` | Sanitized baseline used by the builder; no personal exact-name blocklist. |
| `tools/build.py` | Deterministic UTF-8/LF bundle builder. |
| `tools/make_logo.py` | Draws the logo files in `assets/`. |
| `assets/` | Logo and icon. |
| `tests/` | Synthetic unit fixtures, retained regression suite, and results. |
| `docs/` | Control reference and known limitations. |

## Building and checking

Python 3.10+ builds the bundle without downloading dependencies or executing the Roblox script:

```text
python tools/build.py
```

Offline checks need the official [Luau CLI](https://github.com/luau-lang/luau/releases), including `luau` and `luau-compile`. Put both tools on PATH or set `LUAU_BIN` to their directory:

```text
python tests/run_tests.py
```

The tests compile the bundle, run synthetic schema/lifetime/configuration fixtures, and run the retained detector/accounting regressions. They do not join a server or run the menu.

## UI and behavior

The seven tabs are Auto Farm, Combat, Player, Visuals, Murderer, Sheriff, and Settings. [All controls and defaults](docs/CONTROL_REFERENCE.md) are documented individually. Settings excludes Interface and Behavior groups. All gameplay automation switches start off; explicitly loading a saved profile can enable its saved switches.

RightShift toggles the menu. F8 opens the retained floor plan. End stops coin farming. Q attempts a shot at the currently known murderer when a gun is ready. The retained server monitor can still hop when only one player remains, along with its other existing hop policies.

The ESP implementation pools overlays, caches rig links, throttles visibility checks, and caps pickup labels. Optimizer and movement changes track ownership for restoration on disable or unload. These are implementation properties, not measured performance guarantees.

See [status and limitations](docs/STATUS.md).
