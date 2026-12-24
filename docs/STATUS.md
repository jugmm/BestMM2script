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

## Tracers, Kill Aura and chams parenting (checked against a live MM2 client)

- **Tracers** now follow the game's own signals instead of only the script's own shots. Bullets use `WeaponService.GunFired(handle, origin, endPoint, hit)`, which the server fires for every valid shot. Knives use the `ThrowingKnife` collection tag (a Model with `BladePosition`, a `Direction` attribute and `ThrowSpeed`); the beam follows `KnifeVisual` until the knife is destroyed, then fades. They are real `Beam` objects (width in studs, fades out). New `Show Other Players' Shots` toggle (default on); the default width is 0.15.
- **Kill Aura / Kill All** were broken: the knife only reports hits inside the window that `KnifeStabbed` opens, but the old code fired the touch first, so the knife's own `Handle.Touched` handler discarded it. It now fires `KnifeStabbed`, then `HandleTouched` with each victim's root, at the knife's own 0.85 s pace. Whether the server accepts far victims in Kill All is not verified.
- **Player chams** highlights are parented to CoreGui (ScreenGui fallback).
- **Coin ESP** distance is measured from the camera, and the top of the slider means no limit.

Verified on a live client: the dropped gun is `Workspace.<Map>.GunDrop`; coins carry `CoinID` and a `TouchInterest`; `PlayerData` rows use `Role`, `Dead` and `Killed`; every remote and module the Boxes and Prestige code touches exists; the gun and knife remotes match what the code sends. A synthetic `GunFired` and a synthetic `ThrowingKnife` each drew a beam and were cleaned up. Not verified: a real knife kill, Kill All range, Auto Open boxes, aim features against a live target.

## Snowfall UI replaces Quartz

The menu is now the Drawing-based Snowfall UI (`src/Snowfall.luau`, generated from `snowfall-ui.lua`: library only, with the demo menu removed and a few patches: its two dead imgur fetches, the demo button and Home-key blocks, folder names, a 560x720 window, and `unload` now also removes the cursor image and the loading text, which used to stay on screen). Open and close with RightShift. `src/HubUI.luau` builds the menu from the catalog (colors are an extra on a toggle because the library has no standalone color picker), packs each tab into two columns and folds groups into tabbed boxes when a column would overflow, and keeps the menu and `h.values` in step with a 10 Hz poll in both directions. Live readouts (farm, stats, round, boxes) are buttons whose text is rewritten, because the library has no label. The player list, spectate, teleport and the config save/load use the library's own elements; "Import config JSON" now reads the clipboard because its text boxes hold 28 characters.

Player ESP, the aim circle and the target marker are Drawing objects in the same style (black outlined boxes, left health bar, Plex text, filled arrows). Gun and coin ESP are Highlight chams.

Checked on a live client: the bundle loads, every tab fits the window, menu to code and code to menu sync for toggles, sliders, dropdowns and colors, keybind flips, the library's config save and load round trip, buttons, the player list, unload leaves no Drawing images behind. Not checked: how it looks on screen (no screenshots were possible), and mouse clicks on the menu.

## Anticheat, themes, defaults and a key bind fix

- **Key bind bug (fixed).** The menu library started every key bind's `lastvalue` as nil, so the first key press of any kind looked like a change and fired every bind once. The hub flips a control on each bind event, so a fresh load switched on Fly, NoClip, Speed, Jump, ESP, Kill Aura, Auto Shoot, Aim Assist, Chams and Pick Up Gun. `lastvalue` now starts false and a bind with no key can never flip a control. Verified: a fresh load has nothing on, an unbound key press fires nothing, a bound key flips only its own control.
- **Defaults.** Modules start off. Anti AFK and the anticheat start on. The server hopper's three optional reasons (hop when alone, Elite/prestige servers, low-level lobbies) are now menu switches under Settings, off by default, and the menu value is pushed to the monitor at load so a machine with older saved preferences starts the same way.
- **Anticheat.** `src/Guard.luau` flags a player who takes the dropped gun from more than 18 studs away (a real pickup needs a touch). "Leave when someone cheats" drives the monitor's movement-hop switch and also leaves after a gun-grab flag. Nobody can be kicked from a client; only the local player can leave. Checked with a simulated pickup: 60 studs flagged, 2 studs not. A real remote grab has not been seen.
- **Themes.** Twelve presets in Settings > Theme. A theme changes colors the library bakes into every drawing, so choosing one rebuilds the menu (about 1.6 s) from the current values and key binds; the choice is saved in `MM2Hub/theme.txt`. Notification bars take the menu accent.
- **Screen Stretch** now magnifies the picture sideways (sideways screen offsets x1.25 at 50 and x1.5 at 100, vertical unchanged, measured with `WorldToViewportPoint`).
- **Menu order.** Each group lists its switches first and keeps related options together; Settings groups run Cheat Settings, Configuration, Anticheat, Server hopping, General, Optimizer, Performance, Backup.

## Themes and boxes

- Themes: Christmas (the old Snowfall name; a saved "Snowfall" still loads), BitchBot (the library's original grey and purple palette), Halloween, Summer and ten more. Changing the theme rebuilds the menu on the same tab and at the same position.
- Player ESP boxes are bounding boxes built from the character's body parts (each part's center projected, padded by its own projected radius). Against the exact box from every part corner, taken in the same frame, the height was within about 2% and the width about 8% narrow before a 5% pad was added; the exact figures for near players were not measured.

## Stretch UI, skeleton outline, role tag, wallbang, skin changer
- Screen Stretch now also widens the game's own screen GUI (top-level objects of PlayerGui ScreenGuis, about the screen center). Checked on a test ScreenGui: 0.5 wide became 0.625 at 50 and 0.75 at 100, a game-side resize stayed stretched, and 0 put the exact original values back. Objects with AutomaticSize or a UIAspectRatioConstraint are left alone; text and offset-sized children keep their pixel size. The cheat menu is not stretched.
- ESP boxes widen with the stretch (a part's width grows sideways, its height does not). At 181 studs the box was 12 px wide against 12 exact at 0, 16 against 15 at 50, 21 against 18 at 100.
- Skeleton lines have a dark backing (all backings are made before any bone). The role tag sits 3 px right of the box, level with its top edge.
- Wallbang: when the muzzle has no line to the target, the shot starts from the first point along the line (2 stud hops, 80 max) that sees the target, then from far along the target's own velocity line. Whether the server accepts such an origin is not verified, and the supplied reference says its own server half never ran.
- Skin changer (`src/SkinChanger.luau`, Visuals > Skin changer): the eight custom skins only; the skin database, the inventory "Changer" page and sending skins to others are not included. Turning it on, picking Oni Katana and Pink Royale, then Real and off was run on the live client: both belt/hip displays were built, the equipped weapons returned to their real names, no displays or injected weapon entries were left. A held tool, thrown knives and the on-screen look were not checked.
- The pasted skin source called `isAny` with a set instead of a class list in three places, which errors on every display; this port uses the class list.
