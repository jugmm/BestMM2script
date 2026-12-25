# bitchbot JNKIE key UI

This is a reduced fork of the actual [bitchbot UI library supplied by the user](https://github.com/muzscripter/ui-librarys/blob/main/bitchbot.lua), not Arqel and not the earlier ScreenGui recreation.

The original `Draw:OutlinedRect`, `FilledRect`, `Image`, `OutlinedText`, `MenuOutlinedRect`, `MenuFilledRect`, `MenuImage`, `MenuBigText`, `CoolBox`, `Button`, and `TextBox` methods are retained, with small portability and cleanup edits. The window construction and color interpolation are retained too. The source digest is recorded at the top of the file. Original authors retain ownership of their code; this adaptation does not assert a new license over it.

Gameplay menus, player relationships, metatable manipulation, network/FPS changes, configuration persistence, and unrelated original images were removed. This UI has no shop or premium promotion. The Discord button copies `https://discord.gg/bbot`. The logo is fetched from `https://bitchbot.cc/assets/bbot-logo.png` and displayed directly with the original Drawing image method; it needs neither an rbxasset ID nor a temporary image file. A failed logo download does not block key entry.

## Install in JNKIE

Replace the entire **UI source** tab with the contents of `jnkie-ui-source.lua`. Keep the existing protected script in the **Script** tab. Save and finish JNKIE's security verification if requested. Use the published script's existing loadstring to launch it.

The UI wrapper loads your library from:

`https://raw.githubusercontent.com/jugmm/BestMM2script/main/keysystem/bbot-keysystem.lua`

It then calls `Bbot:LaunchJunkie()` with service **126593 (MM2 Monitor)**, account **1149670**, and provider **Script Key**. These are public SDK identifiers, not private API credentials. If you rename the provider, change the wrapper's `Provider` value.

The wrapper's cancellation check must remain: a false result sets `UI_CLOSED` and returns from inline UI so the protected loader cannot continue. On success, the library sets `SCRIPT_KEY`, removes its drawings and input bridge, and returns true. The protected JNKIE loader makes the final access decision. The interface never calls `load_script()` recursively. Existing `SCRIPT_KEY` entry points, including Discord and keyless setup, pass through to the protected loader.

## Controls and runtime requirements

- Get key requests and copies a JNKIE flow link. It falls back to the public key page when generation fails. Copy link repeats the current link; Discord copies your invite.
- Paste a key into the field and click Verify key or press Enter. Invalid keys keep the window open. Checks run once per submission, with no automatic retries or polling.
- Drag the title bar to move the window; X cancels it. Drawing objects and event connections are removed on success, cancellation, or an error during setup.
- The original Drawing API must be available in the runtime. `getgenv`, `loadstring`, and `game:HttpGet` are also needed, matching the documented JNKIE client workflow. This is not a Roblox Studio LocalScript.
- Standard native TextBox input is used only as an invisible typing/paste bridge. The visible window, buttons and text-field background use the original library's Drawing methods. Without clipboard support, a selectable native copy field appears below the window.
- Keys are not stored on disk. This library does not retain Arqel's remember-key storage.

## Validation

13 local simulated flow checks passed: original Drawing widget creation, empty/invalid/valid submissions, close/cancel, prefilled and keyless entry, flow-link caching, fallback links, Discord copying, clipboard absence, network failures, Enter submission, cancellation during verification, late logo responses, and external input-bridge destruction. Syntax compiled successfully in the local Lua test runtime. No live Roblox client was connected; exact Drawing compatibility and real JNKIE authentication still require an in-runtime check.

For a real test, run the published script in a fresh session, get a key through the Linkvertise checkpoint, submit it once, and confirm the protected script starts. Separately test X and an invalid key. One-time keys should only receive one successful public check before loader authentication; validation can bind a key to a device and begin first-use expiry.

## Documentation followed

- [JNKIE inline UI](https://docs.jnkie.com/roblox-sdk/inline-ui.md)
- [JNKIE public SDK](https://docs.jnkie.com/roblox-sdk/public-sdk.md)
- [SDK configuration](https://docs.jnkie.com/roblox-sdk/configuration-for-sdk.md)
- [SDK error handling](https://docs.jnkie.com/roblox-sdk/error-handling.md)
