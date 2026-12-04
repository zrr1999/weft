---
name: release-clips
description: Record a browser UI change from an isolated demo profile and prepare a clip or still for release notes.
---

# Release clips

Use a build of the release commit and the demo profile from `scripts/clips/seed-demo.py`.
The recording controls the real pointer and keyboard. Arrange a time with the person using
the Mac before starting. Preview one take before recording a batch.

1. Build with `scripts/build.sh`. Set `WEFT_CLIP_SOURCE` to the absolute path of
   `build/weft.app` and choose a fresh `CLIPS` directory for the recording copy.
2. Drive and record:

   ```sh
   source scripts/clips/clip.sh
   reset                                   # demo profile; WX WY = window origin (1100x700 pt)
   guard && rec dock 6 && glide w:300 m:$((WX+113)),$((WY+676)),800 w:450 d w:350 \
     m:$((WX+186)),$((WY+676)),1400 w:350 u; waitrec
   clip_quit
   ```

   - `cmd "weft://action/<id>"` runs any action (ids in Sources/Weft/App/KeyBindings.swift).
   - Plain keys: `key 36` (Return), `key 125`/`126` (arrows), `key 53` (Esc), typing with
     `cliclick -w 200 t:w t:e t:b`. ⌘ shortcuts: `cliclick kd:cmd t:t ku:cmd`.
   - Sidebar landmarks at the seeded size: space dock y = WY+676 (cells at WX+78/113/146/180),
     Library button WX+25, Studio header (WX+62, WY+172), tab rows from WY+418 down.
   - Check takes with `ffmpeg -i $R/x.mov -vf "fps=2,scale=440:-1,tile=5x4" -frames:v 1 t.png`.
3. Record the whole 1100 × 700 pt window at 120 fps. Use `glide` to frame the interaction
   with the pointer. For release pages using the 11:7 stage, keep the encoded video at
   least 1400 px wide, with a 1.5–1.65 aspect ratio and density 2.
4. If preparing a website release with `src/content/releases.ts`, run its encoder with
   `FPS=120`, attach the emitted `media` entry and write its alt text. Check the newest
   entry from the browser checkout with
   `scripts/clips/check-release-media.sh /path/to/website`. For a UI change with nothing
   to film, explain why in the entry with `// no clip: <reason>`. Preview the release page.

## Gotchas

- A CGEvent key-up that carries ⌘ leaves ⌘ latched (letters turn into shortcuts; a ⌘P once
  opened an invisible Print sheet that ate every key until relaunch). `waitrec` releases
  all modifiers.
- Reset before every take: a drag or a closed pane changes the profile.
- Weft redraws some drags at ~15 fps; that's the app, not the recording.
