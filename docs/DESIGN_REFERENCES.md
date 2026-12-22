# UI design references

[Obsidian](https://github.com/deividcomsono/Obsidian) was chosen for its two-column groupboxes, searchable controls, color pickers, available source, and MIT license. [Documentation](https://docs.mspaint.cc/obsidian) describes the upstream library.

The supplied Coral video was sampled across its approximately 106-second duration. Useful ideas included compact icon navigation, adjacent groups, inline values and color swatches, a searchable player selector, compact profile actions, and restrained transitions. The video was a visual reference rather than a supplied reusable library or a performance benchmark.

The supplied Lua archive combined a custom Roblox library with a demonstration and runtime HTTP/font behavior. It was read without execution. The Sirocco archive was a C++/DirectX 11 ImGui desktop project, also read without execution or compilation. Its spacing, grouping, popup behavior, and animation were useful design references; its custom implementation was not copied into this project.

The build uses pinned Obsidian and icon sources. It embeds the icon module rather than downloading and executing an icon loader, pins library image URLs, and removes automatic deletion of other icon-cache directories. Static image/sprite requests can still occur when the UI runs.

Roblox [RunService](https://create.roblox.com/docs/reference/engine/classes/RunService), [task scheduler](https://create.roblox.com/docs/performance-optimization/microprofiler/task-scheduler), and [ScreenGui](https://create.roblox.com/docs/reference/engine/classes/ScreenGui) documentation informed the scheduler and overlay design.
