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

## Skin load diagnosis, role tag under the name
- Enma and Dragon Lore: `GetObjects` returns zero roots on every one of 3 retries each, and `MarketplaceService:GetProductInfo` says both are Model assets that are not public domain. The size filter is not the cause (no part of any of the 8 skins is over 30 studs raw). The assets themselves are unavailable to this account, which code cannot fix. A failed load is now remembered for 30 seconds instead of for the session, and the hub says "<skin> cannot be shown" when it happens (checked live with Enma; Oni Katana still loaded afterwards).
- ESP: the role line is centered on the box, directly above it, with the name stacked above the role; a line that is switched off leaves no gap (checked on the draw objects).
- Box size at close range, same frame as the exact corner box, three players at 10, 14 and 47 studs: width -6%, -4%, 0%; height +5%, -3%, -1%. A larger per-part radius was tried and gave no better overall fit.
- Not built from the supplied BUILD-PROMPT: draw order by distance, per-element layout and style settings, preview panel, material/animated/gradient chams, pets, custom animations/sounds/trails, loadouts. No instruction came with the file.

## ESP rewrite, styles, chams, visual suite, skin extras (from BUILD-PROMPT.md)
Checked on the live client (PID 28596) by calling the same functions the game loop calls, with a synthetic camera so the real camera and every movement or combat switch were left alone:
- ESP draws through ranked slots, far to near (nearest player in the last slot). One projection per target; name, role, distance, weapon, health, bones, bar and tracer are all placed from that box by `Style.layout`. Role sits 2 px above the box, name above the role, distance below; elements that are off leave no gap.
- Per-role, per-element overrides (color, transparency, outline, thickness, font, size, shadow, text background, slot, order, anchor and offset, box style, show). Presets are plain files in `MM2Hub/esp_presets`; a bad file is refused with the reason and nothing is applied (checked: wrong kind, role, property, range, slot). Rounded boxes use 16 lines, Gradient boxes 4 per segment, both with outlines.
- Layout is pure: 200 random rects went through `anchorFor` then `layout` and came back identical. An element anchored to a side sits outside the box.
- Fade in and out per target (0.97 after 40 frames; first fade-out step 0.97 to 0.52).
- Chams: Neon/ForceField/Glass/Metal/Plastic material, three-stop height gradient, rainbow, pulse and breathing, animated texture (nearest three targets only), rim (an outline-only second highlight), own arm/gun/knife chams (work with ESP off), cham presets. Every part written is put back: 0 parts differing after release, 0 textures left.
- Visual suite (`src/Visuals.luau`) compiles and loads. Two defects in the supplied file were fixed: 21 skybox entries sat inside the LOOKS table (every look now resolves to a sky: 43 skies, 22 looks), and switching the lighting look off did not restore the original lighting (now restored: brightness, ambient, fog, clock time all equal again).
- Skin extras: search, favourites (file), skins per role (file), random skin each round, knife trail, weapon charm, replaced walk/idle/run animation (restored when off), emote and inspect, weapon sound replacement.
- Preview panel: opens, holds a clone of your character in a ViewportFrame with a camera, and its labels sit where the ESP layout puts them.
- Unload: 0 named instances left, hub global cleared, Drawing objects 5109 while running and 0 after.

Not checked, or not built:
- Nothing was looked at on a screen. Dragging an element in the preview, turning the model, the 11-tab strip at 780 px, how the Rounded/Gradient boxes and the rim look, and text fit are untested by eye.
- A 180-degree camera flick, R6 skeletons, close-range text collision pass (the pure function is checked), and round start/end signals were not exercised; a round did start during testing but the random/loadout skin switch needs the skin changer on and was not run.
- Not built: pet skins (no pet exists on this client; the switch only reports that), custom rarities and nametags in an inventory page, a 3D skin preview, victory poses, kill effects other than the suite's camera shake and sounds, death animations, a true wireframe, true fresnel, anti-aliased highlight outlines, rim thickness.
- Animations: Roblox normally replicates animations the owner plays, so other players may see the replaced walk animation; this was not checked.
- Wallbang: unchanged and still untested against a real server.
- The skin database is still missing, so only the eight custom skins exist; Enma and Dragon Lore do not load because the game returns no model for their assets.

## Chams overlay, skin preview and inventory, rarities, victory poses
- Material, gradient and visible/hidden chams no longer use a Highlight. Copies of the target's body parts (hair and accessory handles included, textures and clothing stripped) are drawn in a screen-sized ViewportFrame, so the chosen material shows through walls. Flat chams (no material, no gradient, no visible/hidden) still use the Highlight.
- Visible or hidden is decided per body part with a raycast that ignores the target's own avatar and yours. On a player in plain view a ray that did not ignore the avatar called 9 of 19 parts blocked by their own items and body; the new check called 0 hidden. With a wall placed between: 0 visible, 19 hidden; wall removed: 19 visible, 0 hidden.
- The copies are anchored, cannot be queried or collided with, and are inside the ViewportFrame, so they cannot block a shot or a line-of-sight check. Switching chams off removes the overlay.
- 3D skin preview (Skins > Inventory > Open 3D Preview): Pink Royale built 20 parts (0.6 x 1.6 x 2.5 studs); Dragon Lore shows "No model" because its asset returns nothing. Dragging the model turns it, the panel also turns it slowly.
- Skin inventory panel: 8 cards with picture, name, rarity tag in its color and nametag; left click equips, right click favourites. It is its own panel, not the game's inventory page.
- Rarities and nametags: six default rarities plus any you add (name and color), saved in `MM2Hub/skin_tags.json`. While the skin changer runs the rarity is also written into the game's weapon and rarity tables and removed again when it is switched off (checked: clean after an on/off cycle).
- Victory pose: Wave, Point, Cheer, Laugh, Dance 1-3 and Salute, standard Roblox emotes that each loaded on this client with a length (Shrug and Stadium did not, so they are left out). Plays when a round ends and you were alive at the last reading before it ended. Cheer played and stopped on time when started by hand; the round-end trigger itself was not exercised.
- Known limits: with Screen Stretch on, the overlay camera is a normal camera and may not stretch the way the main camera does, so overlay chams can sit off the player; not checked. ViewportFrame lighting is its own, so materials look different from in-world. Nothing was checked by eye.

## Real MM2 skins from the supplied database
- `src/SkinDb.luau` is the supplied database (383 skins: 236 knives, 147 guns) wrapped so it is decoded the first time it is asked for. Hallowgun's grip fix is applied there. The skin changer's model builder, sounds, beams and chroma handling were put back from the original `weapon-skin-changer.luau`.
- The menu offers 391 skins: all 383 database skins plus the 8 custom ones. Every database skin is a weapon the game itself lists, so each one can be equipped.
- Checked live: 12 real weapons across the shapes in the data (plain mesh, MeshPart, chroma decal, multi-part trees with neon lights, effect parts, scoped gun) were equipped one after another and each built a model on the character's display. Switching back restored the real weapons (`SunsetKnife`, `SunsetGun`) and left no display behind.
- The skin picker lists at most 80 matches (favourites first) and says how many more there are; search, type and rarity filters narrow it. The inventory panel shows at most 120 cards. Picking a skin fills the Knife/Gun skin boxes with its key.
- Not checked: how any skin looks, the held tool (the account had no tool in hand), beams and sounds on a held gun, and thrown knives with a database skin.

## Custom sky fix
- Cause: a lighting look names a sky it was tuned with, and the suite forced that sky on every apply while a look was on. With the Neon look on, picking another sky did nothing and switching Custom Sky off was undone straight away.
- Fix: a new switch, World > Look > "Use The Look's Sky", off by default. While it is off the Custom Sky switch and list decide. Checked on the client with the Neon look on: Blood Sky, Starry Night and Neon Dusk each showed their own faces, Custom Sky off removed the sky, switching the new option on brought the look's own sky back, everything off left no sky object behind.
- The suite also removes any `VS_` objects an earlier copy left in Lighting when it starts.

## Dropdown scrolling and weather textures
- Dropdowns: the popup pre-created 30 text rows and sized itself for every entry. The Sky list has 43, so rows 31+ errored mid-draw and the box ran off the window and screen. It now shows at most 10 rows, scrolls with the mouse wheel (3 rows a tick), opens with the chosen entry in view and shows a thin scrollbar. Click and close hit-tests use the visible row count. Checked with a harness running the real popup code against stand-in drawing objects (open at 1/30/43, wheel clamps both ways, short list unchanged, close clears state); not clicked in the real menu.
- Weather: only Snow's asset was a real particle image. Leaves/Blossom used a clothing template ("Chanel romper"), Rain pointed at a game place and Embers at a 3D model, so the last two never loaded. Leaf, petal, rain streak and soft glow textures are now drawn by `tools/make_weather_textures.py`, embedded in `Visuals.luau`, written to `MM2Hub/weather_*.png` and loaded with `getcustomasset`. If the executor cannot, each kind falls back to an engine particle texture. Rain uses `FacingCameraWorldUp` so streaks stay upright. All nine kinds were checked to load (AssetFetchStatus Success); how they look on screen is unchecked.

## Minecraft block textures (map textures)
- World > Map textures: "Minecraft Blocks" switch and "Block Size" slider (studs per tile, 1-16, default 4). Independent of "Change Map Materials".
- Roblox has no texture assets for this, and 99.8% of MM2 map parts are SmoothPlastic, so a block is chosen per part by colour: the texture whose average colour is nearest, tinted to match. Only the nearest 450 parts within 150 studs are dressed (6 Texture objects each, crisp `ResampleMode = Pixelated`), refreshed once a second; the part list is rescanned every 10 s. Parts under 2 studs or more than 40% transparent are skipped (coins, decor).
- Textures: 35 common-block 16x16 PNGs (stone, dirt, grass, planks, bricks, sand, gravel, snow, ice, metals, leaves, 16 wool colours) in `textures/minecraft/`, made from the vanilla assets zip by `tools/make_minecraft_textures.py` (grass and leaves get their biome green baked in). The script fetches each from `raw.githubusercontent.com/jugmm/BestMM2script/main/textures/minecraft/` on first use, writes it to `MM2Hub/mc_<name>.png` and loads it with `getcustomasset`. `getgenv().MM2_TEXTURE_BASE` overrides the base URL (used for local testing). Until the folder is on GitHub the switch does nothing.
- Checked on the client with a local server standing in for GitHub: 445 parts / 2,670 textures dressed with the first 52-texture palette, since cut to 35 common blocks, every file loaded (AssetFetchStatus Success), slider retiles live, off leaves 0 textures. Not checked: how it looks on screen, and whether Textures render on MeshParts and unions (they were attached to 1,488 MeshPart faces and 12 union faces).

## Self ESP, self chams, no blocks on weapons
- Minecraft Blocks now skips weapons and anything that is not terrain: any part whose own or an ancestor's name has gun/knife/weapon/sword/blade/pistol/bundle/gamepass, anything with an `ItemID` attribute, anything under the camera, and small props (under 8 studs) that carry their own SurfaceAppearance. Before this the lobby's gamepass display guns and knives were dressed (they are anchored, so they passed as map). Checked: 2,700 textures on terrain, 0 on weapon/gamepass parts.
- Visuals > Player ESP > "Self ESP" (was "Draw Yourself" in the Style tab): ESP drawn for you, styled by the Local role. Chams > "Self Chams": chams on your own character, independent of ESP and of the enemy Chams switch; with ESP off the frame loop runs in a self-only mode (only you tracked, nothing drawn, other players' chams dropped).
- Both used to be rejected in the lobby because `h:role(me)` is nil and not-alive there. Your own player now counts as alive with a living character and falls back to the "No Role" colour.
- Overlay chams skip parts with `LocalTransparencyModifier >= .95`, so in first person only the parts you can see are drawn.
- Fixed: your ESP entry did not fade out when Self ESP went off.
- Checked on the client (third person, head 10 studs away): self chams alone tracked you with 22 Neon copies, drew no ESP, tracked nobody else, cleaned up on off; Self ESP drew and cleared. Not checked: first person, how either looks on screen.

## Minecraft sky, FOV, crosshair, box color, color animation, search, shoot button, chams speed, FPS cap
- Minecraft sky: "Minecraft Sky" (was one image id on all six faces) and a new "Minecraft Night" are drawn by `tools/make_minecraft_sky.py` into `textures/minecraft/sky/` (six faces each, clouds on the up face, game sun and moon textures set on the Sky). Files are fetched by the shared `Assets.get` loader (also used by the block textures). Verified: all faces, sun and moon files load; switching to a normal sky restores the default sun/moon and sizes. Not seen on screen.
- Map textures: "Minecraft" is now a choice in the Material dropdown (no separate switch; needs Change Map Materials on) and each part gets the block named like its Roblox material (Brick -> bricks, Grass -> grass, Wood -> planks...); plain plastic gets the nearest-colour block. 41 textures (six added: granite, quartz, deepslate, diorite, packed ice, mud). Weapons and anything under the camera are skipped.
- FOV: the kill punch added to FieldOfView every frame and nothing took it off, so each kill left the view ~18 degrees wider until it hit the cap. One controller (`Fov.step`) now writes base + punch; new World > Camera "Custom Field Of View" switch and "Field Of View" slider (30-120). Checked: slider holds, a punch settles back exactly, five kills leave it unchanged.
- Crosshair replaces the system cursor and shift lock reticle (World > Crosshair > "Replace Mouse / Shift Lock Cursor", on by default): hides the icon, follows the mouse, and uses the middle of the view while the mouse is locked (shift lock / first person). Its layer is above the chams overlay. The menu reads `getgenv().MM2_CROSSHAIR_HIDING` so it does not hand the arrow back hidden. Offset formula is GetMouseLocation directly (the layer ignores the inset); not visually confirmed after the last change.
- FPS cap: the menu library forced `setfpscap(144)` at load and 15 when unfocused; both removed (the FPS Unlocker and Background Saver own the cap). Checked: unlocker on = 9999, ~216 fps vs 143 before.
- Config apply no longer writes the Style tab's controls as overrides (`h.applying`), which is what turned every box purple after a config import. New Visuals > Boxes "Box Color" (Role colors / Custom) and "Custom Box Color".
- Color animation (Settings > Color animation): any colour option can be Rainbow or Pulse at a speed; the picked colour is the base, saved to the config, and restored when stopped. Saved in `MM2Hub/color_anim.json`.
- Search: a bar that fades in near the bottom of the menu window (`SearchBar`, theme coloured); typing lists matching options, a click or Enter opens the tab. While the pointer is over it the menu ignores clicks (`MM2_UI_BLOCK`). Menu got `goto_tab`.
- Shoot Murderer button and Q: `Combat:press` keeps trying `shoot()` for the gun's cooldown plus 0.6 s instead of one attempt. Verified only that it returns false with no murderer; never fired in a round.
- Chams: overlay renderer skips off-screen targets, refreshes distant ones every 2nd/3rd frame, runs visibility rays only when the visible/hidden colours are on, rewrites style ~4x a second and moves poses with one BulkMoveTo. 0.286 ms -> 0.041 ms per frame for one target; copies stay within 0.001 studs.
- Evergun/Evergreen lights: the database models have Neon "Lights"/"LightPart" meshes and nothing else (no tags, attributes or scripts). If the real item animates them, that is not in the data; unverified.

## Chams behind the game UI
- The chams overlay lived in CoreGui, which draws above every game screen, so it covered the role banner and other UI. It now sits in PlayerGui with DisplayOrder -100 (the game's lowest is 0); CoreGui is only the fallback. Checked: overlay in PlayerGui at -100, 37 copies drawn, removed on off. Not seen on screen. The ESP, crosshair and search bar are meant to stay above the game UI and are unchanged.

## Blink
- Player > Blink: "Blink (hold position)" (key-bindable), Method (Both / Sender rate / Bandwidth limit), "Max Hold (s)" (1-10, default 3, lets go by itself) and "Show Server Position" (a marker where the server last saw you). Only what you send is held: the physics send rate (`S2PhysicsSenderRate` set to -30, original restored) and the outgoing bandwidth cap (`SetOutgoingKBPSLimit(.01)`, restored to 0). Nothing on the receiving side is touched.
- Checked on the client without moving: flag -30 on, 15 back on off / on the time limit / when the hub unloads mid-blink; marker appears and clears; methods change only their own setting; 5 of 8 other players' positions kept updating while engaged.
- NOT verified: that the server actually stops seeing you move. Neither the flag (4.4 -> 4.6 kbps) nor the cap (1.2 -> 1.2) changed the measured send rate here, and walking barely shows in that stat, so only another account can confirm it. -30 and .01 come from how lag switches are usually done, not from a measurement.

## CS:GO style kill feed, condition icons, hitsounds
- Kill feed rewritten (Visuals > Killfeed): rows at the top right, newest at the bottom, a red outline on rows you are in, killer name, weapon icon, victim name. The weapon is the killer's equipped skin (`EquippedKnife` / `EquippedGun` on the player; for you, what the skin changer shows). Common/Uncommon/Rare and unknown skins get a default knife or gun texture; Legendary and above get a flat white silhouette rendered from the skin's model (database model first, else a copy of the killer's actual tool at the kill, so new skins work), oriented with the handle on the right using the grip point. `KillIcons` supplies the models.
- Killers are found from round roles (murderer for most deaths, sheriff/hero for a murderer's death, nearest weapon holder up to 300 studs, else the only murderer); deaths of players with no round role (lobby, round resets) are ignored; an unknown killer shows a skull and the victim, never "?".
- Condition icons: thrown (a ThrowingKnife tagged model near the victim in the last second, thrower from its HandleLink), airborne (nothing solid within 4.6 studs under the victim), wallbang (gun kill with a solid visible part between killer head and victim). Thrown + airborne show together.
- All icons are anti-aliased textures drawn by `tools/make_killfeed_icons.py` (knife, pistol, skull, thrown, airborne, wallbang), embedded as base64 and loaded with getcustomasset; the rectangle shapes remain only as a fallback.
- Hitsounds: World > Feedback "Hit Sound File" / "Kill Sound File" dropdowns (Default + 31 sounds) with Preview buttons. Sources: the Kittywy/Neverlose.cc-hitsounds WAVs (Microsoft ADPCM) and the tickcount/hitsounds `.vsnd_c` files (30 of 48 hold plain MP3 and were extracted; 18 use a Source 2 encoding that was not decodable). All converted to short, volume-matched mono OGG in `sounds/hitsounds/`, fetched on first use from the repo and cached in MM2Hub. Left out on purpose: hentai1-3. Neither source repo has a license.
- Checked on the client: kill rows, icons loading as images (0 failures, 0 rectangle fallbacks), killer search by role, thrown/air/wall rows, hitsound download, OGG load and playback, both previews. Not seen on screen.

## Kill feed as a feature, self-kill fix, hitsound fix
- Own "Killfeed" tab (12 tabs now; the strip divides 760 px by 12, not seen on screen). Feed: on, max rows, show for, text size, background %, fade out. Position: corner (4) + X/Y offset, applied live. Rows: only kills I am in, outline my kills + color, show unknown killers. Icons: weapon icons, silhouettes, thrown/air/wallbang icons. Colors: murderer, sheriff/hero, innocent. Test: Preview Kills (works with the feed off), Clear Feed. The old World > Feedback rows moved here.
- Self-kill row (murderer shot while their own thrown knife was still flying): the thrown-knife check credited the knife's thrower, who was the victim. A knife thrown by the victim, or any knife when the victim is the murderer, is now ignored; a killer can never be the victim. The death handler is `Events.onDied` so it can be tested directly.
- Hitsounds were cut to 20 ms: the conversion had `afade=t=out:st=0`, which fades the sound out at its START. Re-converted with the fade at the end; checked that the middle of each clip has signal and that decays match the originals. A few sounds (minecraft_hit, egg_throw, regulus, trident_pierce) are genuinely short blips in the source.

## Per-weapon silhouettes for the kill feed
- Every weapon in the game's table (1,087; a hidden "TestItem" that shares a key with "Molten" apart from case is skipped) has a flat white silhouette in `icons/weapons/<skin key>.png` (about 2 MB), made by `tools/make_weapon_icons.py` from the game's own item pictures (transparent renders). Each is rotated so the long axis is horizontal with the tip on the left and the handle on the right (principal axis, then the rotation with the tightest bounding box, then a thin-end check), drawn at 132x44 for a 66x22 slot.
- The feed fetches the killer's skin key from the repo on first use (`Assets`, names starting `icons/`, cached in MM2Hub as wi_<key>.png). With "Weapon Silhouettes" off, or no key, it uses `DefaultKnife` / `DefaultGun`. If a picture is missing, the old flat model render (`KillIcons`) is tried, then the drawn stand-in icon. The drawn knife/pistol are now only that stand-in.
- The old model silhouettes faced the wrong way for live-tool copies because the grip point used `Grip:Inverse()`; it is `handle * Grip`. Not re-tested live (fallback path only).
- Checked on the client: TheSeer, Luger, Elite and TreeGun2023 each load their own picture; an unknown key keeps the stand-in; no key gives the default knife / gun; silhouettes off gives the defaults. Orientation was judged from a 40-weapon contact sheet, not on screen in game.

## Weapon icons point right, none upside down
- The CS:GO feed's weapons point right, toward the victim (they were drawn pointing left). All 1,087 silhouettes are mirrored, tip right and handle left. The generator's "thick end on the left" correction turned the image 180 degrees, which hangs a grip upward; it now mirrors instead, and the icons were rebuilt from the source pictures. The drawn stand-in knife / pistol textures, the rectangle fallback and the model fallback (`Killfeed.silhouette`) point right as well.
- Checked: a 40-weapon contact sheet (knives blade-right, revolvers barrel-right with the grip down); a 20-icon sheet of the guns my crude metric flagged, all ordinary revolvers; the model fallback for TheSeer, Luger, Elite, TreeGun2023 and Harvester has the grip on the left and low. Odd fantasy items (bows, axes, keys) have no obvious "up" and were judged by eye only. Not seen in a real round.
