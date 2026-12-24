# Candidate status

The packaged build contains 139 controls. Source and complete-bundle compilation, 33 synthetic unit tests, and 149 retained detector/accounting regression tests passed before publication. See `tests/results.json` and the text logs for the current run.

This pass did not execute the supplied reference code, run the candidate in Roblox, or replace an active autoexec file. The source archives were read as data only. Live API/remote compatibility, round transitions, visual layout, coin pickup behavior, and performance remain unverified.

Full source parity remains unfinished. Known gaps include Pulse fling variants, extended anti-aim/backtrack behavior, additional ESP/world-effect variants, every Sheriff aim mode, and the full Trolly guide. The current Trolly is an original lightweight local mascot. Do not interpret the loader or this repository's existence as completion of those gaps.

The retained detector is a client-side observer. Replication, streaming, missing geometry, and game-version changes can affect its observations. Its regression results are evidence about modeled cases, not proof of perfect live detection.

Before a release, verify a full active/dead/lobby round cycle; bag reset and receipts; each movement method; ESP respawn/leave behavior; player selection; optimizer restoration; configuration rejection/rollback; unload; and deliberate rerun. Check menu clipping on the target display and compare measured frame time and instance counts with and without overlays.

The public baseline has an empty personal-name blocklist. Local settings, account-specific profiles, visited-server files, and exact private backups are not stored here.

## UI rewrite (branch ui/rayfield-gen2-hub)

The menu now runs on Quartz (`src/Quartz.luau`, the author's own library). The Obsidian copy is no longer bundled. The ESP follows the layout of Quartz's preview window: box with glow, name above, role flag to the right, distance and tool below, gradient health bar on the left. Descriptions were rewritten as short plain text.

Added: coin order, max coin distance and stuck timeout for the farm, a farm stats readout, a Floor Plan toggle (F8 still works), a check that stops the farm while you are not in the round or are far from the map, and the logo in `assets/`.

Checked on a live client: the bundle compiles and loads, the Quartz menu builds, the floor plan toggle, the not-in-round check, and notifications. Not checked: coin collection in a live round, ESP drawing on other players, saved configs, keybinds, the player list actions, and the Luau test suite (it needs the official Luau CLI).

## Later changes

Teal Glass is the default theme (Christmas and Classic are in Settings > Season, with snow, string lights and a small tree). Teleport is the default farm method and waits at a chosen spot: Map Spawn, Lobby Spawn or Start Position. Pay With reads the currencies each box lists. The monitor now recognises teleport farming: four or more out-and-back relocations around one fixed spot, reaching three or more places, within 25 seconds.

The detector suite (149 old plus 9 new cases) was run inside a live Roblox client, since the official Luau tools are not installed here: 158 of 158 passed. Coin collection in a live round with the new Teleport logic is still not verified.

Teleport farming was reworked: it waits at the lobby spawns by default, jumps to one coin at a time, paces each jump by TeleportSpeed from the last pickup, and only leaves the target coin touchable. New Coin Filter setting (All, SnowToken, Coin). Not yet verified on a live round.

## Gun ESP, Coin ESP and Teleport depth

Dropped-gun lookup is now shared (`Context:gunDrop`): every `GunDrop` in workspace is tracked, not only direct children, and a loose `Gun` tool is the fallback. ESP, the farm's gun pickup and Auto Pick Up Gun all use it. Gun ESP is one billboard plus one highlight parented to CoreGui (PlayerGui as fallback). Coin ESP is a pool of 31 highlights on the nearest live coins, replacing the text labels, with filter, through-walls, fill, outline and color controls (five new rows; the control count is now 144). Coins are found through every workspace child's `CoinContainer` and the `ServerCoinPart` tag. Teleport farming now lands `TELEPORT_DEPTH` (2.8) studs below each coin, the same offset Under Map touches from.

None of this has been run in Roblox or compiled with the Luau CLI. `docs/controls.json`, `docs/CONTROL_REFERENCE.md` and `tests/results.json` were not regenerated and still describe the previous 139-control build.
