# Control reference

This describes the unexecuted v6 candidate. Live compatibility has not been verified.

| Tab | Group | Control | Default | Description |
| --- | --- | --- | --- | --- |
| Auto Farm | Coin farm | Farm Method | Under Map | Under Map follows local floors, Teleport uses paced pickup visits, and Fast travels directly between pickups. |
| Auto Farm | Coin farm | Farm Speed | 21 | Travel speed for Under Map, in studs per second. Range: 8 to 22; default: 21. |
| Auto Farm | Coin farm | Teleport Speed | 25 | Controls the delay between Teleport visits according to target distance. Range: 10 to 26; default: 25. |
| Auto Farm | Coin farm | Fast Speed | 24 | Direct travel speed for Fast, in studs per second. Range: 8 to 24; default: 24. |
| Auto Farm | Coin farm | Auto Farm | false | Collect pickups in the active round. End stops coin farming. Fly and coin farming exclude each other. |
| Auto Farm | Coin farm | Auto Rejoin on Kick | false | Attempt to rejoin this place after a Roblox error message. No rejoin occurs while this is off. |
| Auto Farm | Full bag and pickups | Pick Up Gun | false | Prioritize a dropped gun before choosing another coin. |
| Auto Farm | Full bag and pickups | Shoot Murderer on full bag | false | Try to shoot the murderer after the verified active bag reaches its collection limit. |
| Auto Farm | Full bag and pickups | Auto-Respawn on full bag | false | Reset your character after the active bag has remained full for one second. |
| Auto Farm | Full bag and pickups | Avoid Murderer | false | Skip pickups within 28 studs of the currently known murderer. |
| Auto Farm | Full bag and pickups | Kill all on full bag (murder role) | false | Try a melee attack pass after the bag fills while you are murderer. |
| Auto Farm | Role farm | Innocent Win Farm | false | Remain near a lobby spawn while the round identifies you as an innocent. |
| Auto Farm | Role farm | Sheriff Win Farm | false | Move toward a lobby spawn and try to shoot the murderer while sheriff or hero. |
| Auto Farm | Role farm | Murderer Kill Farm | false | Attempt repeated melee attacks while the round identifies you as murderer. |
| Auto Farm | Role farm | EXP Farm | false | Use the corresponding murderer or sheriff role routine when that role is active. |
| Auto Farm | Role farm | Auto Prestige | false | Prestige at level 100, up to prestige X, using replicated profile and level data. |
| Auto Farm | Zombies | Zombies: shoot as Survivor | false | While Survivor, select a living Zombie for the shooting routine. |
| Auto Farm | Zombies | Zombies: Kill All as Zombie | false | While Zombie, attempt melee attacks against living opponents. |
| Auto Farm | Boxes | Box | Select a box | Choose an available box from the current replicated shop catalog. No Robux-priced boxes are included. |
| Auto Farm | Boxes | Pay With | Auto | Auto selects the first supported currency with sufficient replicated balance. Choosing a currency restricts payment to that currency. |
| Auto Farm | Boxes | Open Delay (s) | 1 | Minimum interval between automatic box-open requests, in seconds. A previous request must finish first. Range: 0.5 to 5; default: 1. |
| Auto Farm | Boxes | Show Animation | false | Request the local box-opening presentation after a successful server response. |
| Auto Farm | Boxes | Auto Open | false | Spend the selected game currency on the chosen box repeatedly. Explicitly select a box first. |
| Player | Movement | Infinite Jumps | false | Accept jump requests while airborne. |
| Player | Movement | No Clip | false | Disable character collisions locally while enabled; restore owned collision changes when disabled. |
| Player | Movement | No Clip Camera | false | Use Invisicam for local camera obstruction handling. |
| Player | Movement | Anti-Fling | false | Clamp exceptionally high linear and angular velocity on your character. This does not guarantee immunity. |
| Player | Movement | Fly | false | Fly with W/A/S/D, Space, and Left Ctrl. Text input pauses these movement keys. |
| Player | Movement | Walk Speed | false | Override normal walking speed using the selected method. |
| Player | Movement | Jump Power | false | Override jump power while enabled. Disabling restores the previous owned values. |
| Player | Movement | Spin | false | Rotate your character around its vertical axis while walking. |
| Player | Movement | Bunny Hop | false | Request another jump when moving on a solid floor. |
| Player | Movement values | Walk Speed Value | 16 | Configure walk speed value. Range: 16 to 100; default: 16. |
| Player | Movement values | Speed Method | WalkSpeed | WalkSpeed changes the humanoid speed. CFrame adds only the distance above the current normal walk speed. |
| Player | Movement values | Jump Power Value | 50 | Configure jump power value. Range: 50 to 200; default: 50. |
| Player | Movement values | Fly Speed | 40 | Fly speed in studs per second. Range: 10 to 150; default: 40. |
| Player | Movement values | Spin Speed | 90 | Rotation speed in degrees per second. Range: 0 to 720; default: 90. |
| Player | World physics | Custom Gravity | false | Configure custom gravity. |
| Player | World physics | Gravity | 196.2 | Local workspace gravity. The override applies only while Custom Gravity is on. Range: 0 to 250; default: 196.2. |
| Combat | Aim assistance | Aim Assist | false | While holding the right mouse button, ease the camera toward a visible murderer inside the FOV. |
| Combat | Aim assistance | Aim response time | 0.12 | Camera response time in seconds. Smaller values follow more quickly. Range: 0.02 to 0.5; default: 0.12. |
| Combat | Aim assistance | Show Aim FOV | false | Draw the aim radius around the cursor. |
| Combat | Aim assistance | FOV Size | 220 | Aim circle radius, in screen pixels. Range: 40 to 1500; default: 220. |
| Combat | Aim assistance | FOV Color | #78DCFF | Choose the fov color. |
| Combat | Aim assistance | FOV Transparency | 20 | Outline transparency: 0 is opaque and 100 is invisible. Range: 0 to 100; default: 20. |
| Combat | Aim assistance | Filled FOV | false | Add a faint fill inside the aim circle. |
| Combat | Aim assistance | Fill Strength | 12 | Opacity of the aim-circle fill, in percent. Range: 1 to 60; default: 12. |
| Combat | Tracers | Bullet Tracers | false | Draw a short local tracer for shots issued by this hub. |
| Combat | Tracers | Knife Tracers | false | Draw a short local tracer for throws issued by this hub. |
| Combat | Tracers | Tracer Color | #6ED2FF | Choose the tracer color. |
| Combat | Tracers | Tracer Width | 0.08 | World tracer thickness in studs. Range: 0.02 to 0.3; default: 0.08. |
| Combat | Tracers | Tracer Duration | 1.2 | World tracer lifetime, in seconds. Range: 0.3 to 4; default: 1.2. |
| Sheriff | Shooting | Auto Shoot Murder | false | Attempt shots at a living murderer when a gun and supported shooting remote are available. |
| Sheriff | Shooting | Auto Pick Up Gun | false | Try to collect a dropped gun within 10 studs of your character. |
| Sheriff | Shooting | Wallbang | false | Allow this hub to request shots without a clear local line of sight. The server still decides whether a shot is valid. |
| Sheriff | Shooting | Shot Timing | Accurate | Accurate spaces attempts by 0.55 seconds. Instant uses a 0.15-second request interval; game cooldowns still apply. |
| Sheriff | Aim | AimBot Type | Direct | Direct sends the target shot immediately. Flick Shot briefly turns the camera, then restores the requested amount if the camera has stayed unchanged. |
| Sheriff | Aim | Silent Aim | false | Use supported WeaponService target functions for gun targeting. Unsupported game versions leave this control off. |
| Sheriff | Aim | Resolver | true | Prefer measured recent target displacement when it is available and within the movement bound. |
| Sheriff | Aim | Prediction (ms) | 60 | Gun prediction lead in milliseconds. Range: 0 to 200; default: 60. |
| Sheriff | Aim | Flick Speed | 5 | Controls the brief camera-flick interval. Range: 1 to 10; default: 5. |
| Sheriff | Aim | Flick Return % | 100 | Percentage of the flick angle restored after the shot. Range: 0 to 100; default: 100. |
| Murderer | Melee | Kill Aura | false | Attempt melee contacts against living opponents inside the radius. |
| Murderer | Melee | Aura Radius | 20 | Maximum aura distance, in studs. Range: 5 to 200; default: 20. |
| Murderer | Melee | Kill All | false | Attempt melee contacts against living opponents without the aura-distance filter. |
| Murderer | Melee | Kill Gun Players | false | Restrict the repeated melee routine to known sheriff or hero players. |
| Murderer | Throwing | Knife Throw Aimbot | false | Use supported WeaponService target functions for knife aiming. Requires a compatible module. |
| Murderer | Throwing | Auto Throw | false | Attempt a throw at the selected target when it is inside Auto Range. |
| Murderer | Throwing | Target Mode | Smart | Nearest prefers world distance, Crosshair prefers on-screen cursor proximity, and Smart gives gun roles higher priority. |
| Murderer | Throwing | Max Distance | 250 | Maximum candidate distance in studs. Range: 30 to 400; default: 250. |
| Murderer | Throwing | Aim FOV | 360 | Full angular target cone, in degrees. Range: 10 to 360; default: 360. |
| Murderer | Throwing | Wall Check | true | Require a clear local line of sight for knife target selection. |
| Murderer | Throwing | Predict Movement | true | Lead the target using recent measured or replicated velocity. |
| Murderer | Throwing | Lead % | 100 | Scale the 120 ms base knife lead. Range: 0 to 150; default: 100. |
| Murderer | Throwing | Sticky Target | true | Give the current valid target a selection preference. Invalid targets are still replaced. |
| Murderer | Throwing | Target Marker | true | Show a small TARGET tag on the current knife target. |
| Murderer | Throwing | Auto Range | 70 | Maximum automatic-throw distance, in studs. Range: 20 to 200; default: 70. |
| Visuals | Player ESP | Enable ESP | false | Draw local player overlays for the enabled roles. Drawings are reused between frames. |
| Visuals | Player ESP | Show Murderer | true | Include Murderer players in the ESP role filter. |
| Visuals | Player ESP | Show Sheriff | true | Include Sheriff players in the ESP role filter. |
| Visuals | Player ESP | Show Hero | true | Include Hero players in the ESP role filter. |
| Visuals | Player ESP | Show Innocent | true | Include Innocent players in the ESP role filter. |
| Visuals | Player ESP | Show No Role | true | Include No Role players in the ESP role filter. |
| Visuals | Player ESP | Max Distance | 1000 | Cull player overlays beyond this distance in studs. Range: 50 to 2000; default: 1000. |
| Visuals | Player ESP | ESP refresh rate | 60 | Maximum overlay refresh rate. The actual rate is limited by the client frame rate. Range: 15 to 120; default: 60. |
| Visuals | Player ESP | Visibility Check | false | Check occlusion at most five times per second per displayed player. |
| Visuals | Player ESP | Dim Hidden | true | With Visibility Check enabled, dim occluded players instead of hiding their overlays. |
| Visuals | Boxes | Player Box | true | Draw a full rectangle or corner frame around the projected character bounds. |
| Visuals | Boxes | Frame Style | Corners | Corners uses eight short edge segments. Full uses a continuous rectangle. |
| Visuals | Boxes | Line Thickness | 1 | Box-line thickness in pixels. Range: 0.5 to 5; default: 1. |
| Visuals | Boxes | Corner Length | 22 | Length of each corner segment as a percentage of its corresponding box edge. Range: 8 to 50; default: 22. |
| Visuals | Boxes | Filled Box | false | Fill the projected character rectangle. |
| Visuals | Boxes | Fill Strength | 8 | Box fill opacity, in percent. Range: 0 to 100; default: 8. |
| Visuals | Boxes | Dark Outline | true | Add a dark stroke to box lines and text for contrast. |
| Visuals | Skeleton and health | Skeleton | false | Draw cached R6 or R15 rig links. Missing or unstreamed limbs are skipped. |
| Visuals | Skeleton and health | Bone Thickness | 1.5 | Skeleton-line thickness in pixels. Range: 0.5 to 4; default: 1.5. |
| Visuals | Skeleton and health | Health Bar | false | Draw the current health ratio beside the box. |
| Visuals | Skeleton and health | Health Number | false | Show rounded current health next to the health bar position. |
| Visuals | Text | Player Name | true | Show the selected player name format above each box. |
| Visuals | Text | Name Mode | Display name | Choose display name, username, or both. |
| Visuals | Text | Role Text | true | Show the current replicated role below the box. |
| Visuals | Text | Distance | false | Show camera-to-player distance in studs. |
| Visuals | Text | Weapon Text | false | Show an equipped Tool name when one is present. |
| Visuals | Text | Text Size | 12 | Overlay text size in pixels. Range: 10 to 20; default: 12. |
| Visuals | Chams and lines | Chams | false | Highlight the character using its role color. |
| Visuals | Chams and lines | Through Walls | false | Allow highlights to remain visible through geometry. |
| Visuals | Chams and lines | Fill Strength | 45 | Highlight fill opacity, in percent. Range: 0 to 100; default: 45. |
| Visuals | Chams and lines | Chams Outline | true | Show a thin highlight outline. |
| Visuals | Chams and lines | Tracers | false | Draw a screen-space line from the selected screen origin to each player. |
| Visuals | Chams and lines | Start from | Bottom | Choose the screen-edge or screen-center line origin. |
| Visuals | Chams and lines | Tracer Thickness | 1 | Screen tracer thickness in pixels. Range: 1 to 4; default: 1. |
| Visuals | Chams and lines | Offscreen Arrows | false | Point toward players outside the viewport using a screen-clamped arrow. |
| Visuals | Objects | Dropped Gun ESP | false | Label replicated dropped guns. |
| Visuals | Objects | Coin ESP | false | Label nearby pickups, capped at 150 simultaneous labels. |
| Visuals | Objects | Pickup range | 200 | Maximum camera-to-pickup label distance, in studs. Range: 20 to 500; default: 200. |
| Visuals | Role colors | Murderer Color | #FF4040 | Choose the murderer color. |
| Visuals | Role colors | Sheriff Color | #5096FF | Choose the sheriff color. |
| Visuals | Role colors | Hero Color | #FFD23C | Choose the hero color. |
| Visuals | Role colors | Innocent Color | #5AE682 | Choose the innocent color. |
| Visuals | Role colors | No Role Color | #B0B6CC | Choose the no role color. |
| Settings | Optimizer | No Shadows | false | Disable global shadows while enabled. |
| Settings | Optimizer | No Map Lights | false | Disable local Light instances in the map. |
| Settings | Optimizer | No Post Effects | false | Disable local post-processing effects, preserving the Anti-Glare control. |
| Settings | Optimizer | No Particles | false | Disable emitters, trails, beams, smoke, fire, and sparkles locally. |
| Settings | Optimizer | No Textures | false | Hide local decals and textures. |
| Settings | Optimizer | Plastic Materials | false | Use SmoothPlastic for local parts. |
| Settings | Optimizer | Anti-Glare | false | Apply a local color correction effect controlled by Darken. |
| Settings | Optimizer | Darken | 45 | Strength of the Anti-Glare darkening, in percent. Range: 0 to 100; default: 45. |
| Settings | Performance | FPS Unlocker (9999) | false | Request an FPS cap of 9999 if this runtime exposes FPS cap controls. It does not guarantee that frame rate. |
| Settings | Performance | Low Graphics | false | Lower saved graphics quality, simplify local materials, and suppress selected effects. |
| Settings | Performance | Simple Players | false | Hide other players' accessory parts and decals and suppress their shadows. |
| Settings | Performance | Stop Animations (others) | false | Pause currently playing animation tracks on other players. Restore recorded speeds when disabled. |
| Settings | Performance | Background Saver | false | Request a 30 FPS cap while the Roblox window is unfocused. Restore the previous owned cap on focus or unload. |
| Settings | Performance | Disable 3D Rendering | false | Disable 3D world rendering while keeping the 2D hub available. Disabling or unloading restores rendering. |
| Settings | General | Anti AFK | true | Send an idle-controller action when Roblox reports local inactivity, if the runtime supports it. |
| Settings | General | Screen Stretch | 0 | Apply a local vertical camera-projection scale after the normal camera update. Range: 0 to 100; default: 0. |
| Settings | General | Trolly NPC | false | Show the original lightweight local guide mascot near the position where it was enabled. |
| Settings | General | Trolly Dances | false | Animate the local mascot and play a short local sound periodically. |
| Settings | General | Trolly Volume | 100 | Local mascot sound volume, in percent. Range: 0 to 100; default: 100. |
