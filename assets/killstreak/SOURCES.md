# Visual sources

- Burning RAMPAGE: generated with https://cooltext.com/Logo-Design-Burning, text RAMPAGE, size 60. The original five-frame transparent GIF is retained; FFmpeg converted it to a 2x3 PNG sprite sheet, 1024x384 (512x128 cells; sixth cell unused).
- The other 11 announcements have individually generated Burning artwork in `titles/`, including a separate Beyond Godlike title. `titles/sources.json` records the exact text, generator URLs and animation layout. The original GIFs are retained beside their runtime PNG sheets. `tools/prepare_burning_titles.py` reproducibly fits each title into its cell without stretching the lettering. All titles have five frames at 20 FPS in a 1024x384 sheet.
- Fortnite Victory Royale visual reference and video-only animation: https://www.youtube.com/watch?v=mX7QXdRk7iI (GreenScreenEffects, Fortnite Victory Royale | Green Screen). Downloaded with yt-dlp using a format constrained to acodec=none. FFprobe verified that the downloaded file has no audio stream. The upper banner was chroma-keyed, sampled at 20 FPS, and packed into five 2x8 sheets, each exactly 1024x1024, with 512x128 cells. The blank lead-in is trimmed and the final frame is held. The original music/jingle is deliberately absent.
- The UI only displays the banner over gameplay. It adds no dark full-screen backdrop and no confetti.
- All runtime PNGs stay within 1024x1024, avoiding client texture downscaling that would invalidate pixel offsets. Versioned filenames prevent reuse of the previous oversized sprites in caches.

These source/game graphics remain the property of their respective creators. Generating or converting an asset does not transfer its copyright.
