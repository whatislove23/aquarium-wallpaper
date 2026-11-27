# Fish behaviour for the live wallpaper (our own design)

What we worked out while building the live aquarium wallpaper. It is a description of the
behaviour, not code, and it does not depend on any particular renderer.

## The main fish
- **Follows the cursor.** While the mouse has moved within the last ~6 s, the fish swims towards the
  point under the cursor, at a fixed depth just in front of the reef decorations.
  - Speed grows with distance: far away → a burst; within ~0.2 of a body length → it nearly stops and hovers.
  - The target is clamped to the visible scene: never below the sand, never off the canvas.
- **Idle patrol.** With no cursor movement it returns to its own patrol route around its home (e.g. an anemone),
  stretched to reach both ends of a multi-screen canvas.
- **Feeding.** A click on the bare desktop (no window, Dock or menu bar under the cursor) drops a morsel at that point.
  The morsel sinks slowly and wobbles. The fish freezes for ~0.5 s ("spots it"), then bursts at it and eats it
  when its mouth gets close. A few crumbs scatter on the bite.
- **Touching the home.** When the fish brushes the anemone/plants, they bend away and light up where they were touched.

## Guest fish (picker, up to 6)
- Swim on their own: pick a random point in the visible water, swim there at a cruise speed, pick another
  when they arrive or after ~14 s.
- Keep clear of the main fish's home (stinging anemone).
- **Startle.** A fast cursor movement close to a guest makes it bolt the other way for ~1 s.
- **Compete for food.** Any guest within ~3 body lengths of a dropped morsel goes for it; whoever bites first wins.
- Never go under the sand: over raised ground they swim higher.

## Wallpaper integration (macOS)
- A borderless window per screen at the level just above the desktop picture and below the desktop icons,
  on all Spaces, ignoring mouse events; cursor position is polled, clicks come from a global mouse-down monitor.
- One shared world across screens, laid out by the macOS display arrangement, with a per-screen alignment tool:
  horizontal/vertical offset, scale (with an automatic "same physical size" option from the display's size in mm),
  and a per-screen seabed height with a smooth slope between screens. Guide lines while aligning.
- During system animations (minimise, Mission Control, Spaces) macOS shows the system wallpaper, so the app sets
  the system wallpaper to a snapshot of the current frame, under a new filename each time (macOS caches by path),
  only when something on that screen moved, deleting the previous file.
- Pause a screen when it is fully covered or the display sleeps; 24 fps on AC, 15 fps on battery / Low Power Mode.
