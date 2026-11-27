# Aquarium Wallpaper

A live ASCII coral reef for your macOS desktop. Real 3D fish and corals, drawn in letters on the GPU,
behind your desktop icons, across all your screens.

- **3D in letters.** Set in SF Mono on an 11 × 20 cell. The reef and the fish are 3D meshes. Metal renders them into a tiny buffer, one texel
  per letter cell, and a compute shader turns every cell into a character: a brightness ramp inside objects,
  `| / - \ _` along their edges. Glow (bloom), caustics on the sand, shafts of light, plankton and bubbles.
- **Fish that swim.** Every fish is built from elliptic sections with fins and a tail; a wave runs from head
  to tail in the vertex shader. Steering uses simple forces: seek, arrive, wander, flee.
- **It plays with you.** The clownfish follows your cursor and brushes the soft coral it lives in, which bends
  and lights up. Click the bare desktop to drop food. Other fish bolt from a quick cursor and race for the food.
- **More life.** A school of neon gobies that scatters from fast things, a crab on the sand that the clownfish shoos off,
  and now and then a rare visitor crossing the far water: a ray, a sea turtle or a jellyfish.
- **Choose your fish.** Seven more species in the 🐠 menu → *Рибки…* (up to six at a time).
- **Several screens, one sea.** The scene spans every display, laid out as in System Settings, with an
  alignment tool (offset, scale, "same physical size", seabed height per screen, guide lines).
- **Light on the machine.** About 8–10 % of one core on two screens at 24 fps; 15 fps on battery or in
  Low Power Mode; pauses when the desktop is covered.

## Build

Needs macOS 13+ and the Xcode command line tools (`xcode-select --install`).

```sh
./build.sh
cp -R "build/Aquarium Wallpaper.app" /Applications/
open "/Applications/Aquarium Wallpaper.app"
```

A 🐠 appears in the menu bar: fish, screen alignment, pause, start at login, quit.

The build also makes a screen saver, `build/Aquarium.saver`: copy it to `~/Library/Screen Savers/` and pick
*Aquarium* in System Settings → Screen Saver.

Render every screen to PNG files without opening windows (handy when changing the look):

```sh
"build/Aquarium Wallpaper.app/Contents/MacOS/AquariumWallpaper" --snapshot /tmp/reef 8
```

## How it fits into macOS

The app puts a borderless window on each screen just above the desktop picture and below the icons, on all
Spaces. During system animations (Mission Control, switching Spaces, minimising) macOS shows the real desktop
picture instead, so the app keeps that picture in step with a snapshot of the current frame. When you quit,
your previous wallpaper comes back.

## Layout

| File | What it does |
| --- | --- |
| `Sources/Shaders.swift` | All GPU code: the scene, letters, glow, final drawing |
| `Sources/Renderer.swift` | Metal setup, glyph atlas, the per-screen pipeline |
| `Sources/FishModel.swift` | Species and their 3D meshes |
| `Sources/Reef.swift` | Sand, rocks, corals, sea fans, sponges, grass, the soft-coral home |
| `Sources/World.swift` | Fish behaviour, the school, the crab, visitors, plankton, bubbles, food |
| `Sources/Critters.swift` | Crab, ray, turtle and jellyfish meshes |
| `Saver/Saver.swift` | The screen saver |
| `Sources/Canvas.swift`, `Aquarium.swift` | One camera over all screens |
| `Sources/App.swift`, `Panels.swift` | Wallpaper windows, menu, alignment and fish panels |
| `FISH_BEHAVIOR.md` | The behaviour design in words |

## License

MIT, see [LICENSE](LICENSE).
