# Aquarium Wallpaper

![A clownfish swimming in front of a coral bush, drawn in letters](docs/aquarium.gif)

**[English](#english) · [Українська](#українська)**

---

## English

A live 3D coral reef in letters for your macOS desktop. A clownfish lives in a lush coral bush, follows your
cursor and eats what you drop; the whole thing is drawn in ASCII on the GPU, behind your desktop icons, across
all your screens.

### What it does

- **Real 3D, drawn in letters.** Fish, corals and creatures are 3D meshes. Metal renders them into a small
  buffer, two samples per letter cell, and a compute shader turns every cell into a character: lighting picks
  how dense the letter is, edges and fins become `| / - \` strokes. Bloom, caustics, light shafts, plankton
  and bubbles. Set in SF Mono on an 11 × 20 cell.
- **Fish that swim.** Bodies are built from sections with fins and a tail; a wave runs from head to tail,
  the body curls into turns, the pectorals row when slow. Every species has its own way of swimming.
- **It plays with you.**
  - The clownfish follows your cursor and pushes through its coral bush, which bends and springs back.
  - Click the bare desktop to drop food; the fish race for it.
  - Guests bolt from a quick cursor and hide; the neon school scatters and regroups.
- **Choose who lives there** (🐠 menu → *Рибки…*): up to six fish of eight species, plus a neon school,
  a crab, and rare visitors — a ray, a sea turtle, a jellyfish — that cross the far water every few minutes.
- **Several screens, one sea.** The scene spans every display as arranged in System Settings, with an
  alignment tool: offset, scale, "same physical size", seabed height per screen, and guide lines.
- **Fits into macOS.** During Mission Control, switching Spaces or minimising, macOS shows the real desktop
  picture, so the app keeps it in step with the current frame. Your old wallpaper comes back when you quit.
- **Light.** About 8–14 % of one core on two screens at 24 fps; 15 fps on battery or in Low Power Mode;
  a screen that is fully covered stops drawing.
- **Screen saver** with the same aquarium.

### Install

Needs macOS 13+ and the Xcode command line tools (`xcode-select --install`).

```sh
git clone https://github.com/whatislove23/aquarium-wallpaper.git
cd aquarium-wallpaper
./build.sh
cp -R "build/Aquarium Wallpaper.app" /Applications/
open "/Applications/Aquarium Wallpaper.app"
```

A 🐠 appears in the menu bar: fish, screen alignment, pause, start at login, quit.

Screen saver: `cp -R build/Aquarium.saver ~/Library/Screen\ Savers/`, then pick *Aquarium* in
System Settings → Screen Saver.

### For developers

```sh
APP="build/Aquarium Wallpaper.app/Contents/MacOS/AquariumWallpaper"
"$APP" --snapshot /tmp/reef 8      # every screen to PNG after 8 s of swimming
"$APP" --portraits /tmp/fish       # every species alone
"$APP" --record /tmp/frames 150    # frames of the main screen, for a GIF
```

| File | What it does |
| --- | --- |
| `Sources/Shaders.swift` | All GPU code: the scene, letters, glow, final drawing |
| `Sources/Renderer.swift` | Metal setup, glyph atlas, the per-screen pipeline |
| `Sources/FishModel.swift` | Species and their 3D meshes |
| `Sources/Reef.swift` | Sand, rocks, the coral bush, lone corals |
| `Sources/Critters.swift` | Crab, ray, turtle and jellyfish |
| `Sources/World.swift` | Behaviour: fish, the school, the crab, visitors, plankton, food |
| `Sources/Canvas.swift`, `Aquarium.swift` | One camera over all screens |
| `Sources/App.swift`, `Panels.swift` | Wallpaper windows, menu, alignment and fish panels |
| `Saver/Saver.swift` | The screen saver |
| `FISH_BEHAVIOR.md` | The behaviour design in words |

MIT licensed, see [LICENSE](LICENSE).

---

## Українська

Живий 3D-кораловий риф із символів на робочому столі macOS. Риба-клоун живе в пишному кораловому кущі, пливе
за курсором і їсть те, що ти кинеш. Усе малюється ASCII-символами на GPU, позаду іконок робочого столу, на
всіх екранах одразу.

### Що вміє

- **Справжнє 3D із символів.** Риби, корали й мешканці — це 3D-моделі. Metal малює їх у маленький буфер,
  по дві вибірки на клітинку, а шейдер перетворює кожну клітинку на символ: освітлення задає щільність
  символу, краї й плавці стають штрихами `| / - \`. Світіння, каустики, промені світла, планктон і
  бульбашки. Шрифт SF Mono, клітинка 11 × 20.
- **Риби справді плавають.** Тіло складене з перерізів, з плавцями й хвостом; хвиля біжить від голови до
  хвоста, у поворотах тіло вигинається дугою, на малій швидкості риба веслує грудними плавцями. Кожен вид
  плаває по-своєму.
- **Гра з тобою.**
  - Клоун пливе за курсором і продирається крізь свій кущ, а той гнеться й пружинить назад.
  - Клік по порожньому робочому столу — корм, і риби змагаються, хто перший.
  - Гості лякаються різкого курсора й ховаються, зграйка неонів розлітається й збирається знову.
- **Обираєш, хто там живе** (меню 🐠 → *Рибки…*): до шести риб восьми видів, а ще зграйка неонів, краб і
  рідкісні гості — скат, морська черепаха й медуза, — які раз на кілька хвилин пропливають вдалині.
- **Кілька екранів — одне море.** Сцена розкладена на всі монітори так, як вони стоять у налаштуваннях
  macOS, з інструментом вирівнювання: зсув, масштаб, «фізичний розмір», висота дна для кожного екрана й
  допоміжні лінії.
- **Вписується в macOS.** У Mission Control, при перемиканні робочих столів і згортанні вікон macOS показує
  справжні шпалери, тож застосунок підставляє туди поточний кадр. Після виходу повертаються твої старі шпалери.
- **Легкий.** Близько 8–14 % одного ядра на двох екранах при 24 кадрах/с; 15 кадрів/с від батареї чи в режимі
  енергозбереження; повністю закритий екран не малюється.
- **Заставка** з тим самим акваріумом.

### Встановлення

Потрібні macOS 13+ та інструменти командного рядка Xcode (`xcode-select --install`).

```sh
git clone https://github.com/whatislove23/aquarium-wallpaper.git
cd aquarium-wallpaper
./build.sh
cp -R "build/Aquarium Wallpaper.app" /Applications/
open "/Applications/Aquarium Wallpaper.app"
```

У рядку меню з'явиться 🐠: рибки, вирівнювання екранів, пауза, автозапуск, вихід.

Заставка: `cp -R build/Aquarium.saver ~/Library/Screen\ Savers/`, далі обери *Aquarium* у System Settings →
Screen Saver.

Ліцензія MIT, див. [LICENSE](LICENSE).
