# Candidate status

The packaged build contains 139 controls. Source and complete-bundle compilation, 33 synthetic unit tests, and 149 retained detector/accounting regression tests passed before publication. See `tests/results.json` and the text logs for the current run.

This pass did not execute the supplied reference code, run the candidate in Roblox, or replace an active autoexec file. The source archives were read as data only. Live API/remote compatibility, round transitions, visual layout, coin pickup behavior, and performance remain unverified.

Full source parity remains unfinished. Known gaps include Pulse fling variants, extended anti-aim/backtrack behavior, additional ESP/world-effect variants, every Sheriff aim mode, and the full Trolly guide. The current Trolly is an original lightweight local mascot. Do not interpret the loader or this repository's existence as completion of those gaps.

The retained detector is a client-side observer. Replication, streaming, missing geometry, and game-version changes can affect its observations. Its regression results are evidence about modeled cases, not proof of perfect live detection.

Before a release, verify a full active/dead/lobby round cycle; bag reset and receipts; each movement method; ESP respawn/leave behavior; player selection; optimizer restoration; configuration rejection/rollback; unload; and deliberate rerun. Check menu clipping on the target display and compare measured frame time and instance counts with and without overlays.

The public baseline has an empty personal-name blocklist. Local settings, account-specific profiles, visited-server files, and exact private backups are not stored here.
