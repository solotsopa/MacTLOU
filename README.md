<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="images/mactlou-logo-dark.svg">
  <img alt="MacTLOU" src="images/mactlou-logo-light.svg" width="460">
</picture>

<br><br>

**The Last of Us Remastered, running natively on your Mac.**<br>
Mouse, keyboard or controller. No emulator, no virtual machine.

![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-M1%20and%20later-1f2328?style=flat-square&logo=apple&logoColor=white)
![Game](https://img.shields.io/badge/CUSA00556-version%201.11-3f7a38?style=flat-square)
![Graphics](https://img.shields.io/badge/graphics-Metal-6e7781?style=flat-square)
[![License](https://img.shields.io/badge/license-GPL--2.0-6e7781?style=flat-square)](LICENSE)

[Build](#build) · [Controls](#controls) · [Settings](#settings) · [Tested](#tested) · [Credits](#credits)

<br>

<img alt="Joel by an overgrown building, running on a Mac" src="images/mactlou.jpg" width="860">

</div>

<br>

> [!IMPORTANT]
> **No game files are included.** You need your own decrypted copy of the game.<br>
> MacTLOU is made for and tested with **CUSA00556** (the European release), updated to **1.11**.

## Features

| | |
| :-- | :-- |
| **Real mouse aiming** | The mouse turns the game's own camera, without a stick's dead zone or speed limit |
| **PC keyboard layout** | The keys you expect, and a free pointer in every menu |
| **Controllers** | PlayStation, Xbox and Nintendo Switch, with optional vibration |
| **Full screen** | `⌘ Return`, or 16:10 to fill a MacBook's screen |
| **Cleaner picture** | Right colours while aiming, no outlines around soft shadows |
| **Fewer stops** | The game no longer quits when a frame takes over 2 seconds |

## Build

You need a Mac with Apple Silicon, [Homebrew](https://brew.sh), and the Xcode Command Line Tools (`xcode-select --install`).

```bash
brew install go cmake ninja freetype ffmpeg

git clone --recursive https://github.com/solotsopa/MacTLOU.git
cd MacTLOU
./scripts/build.sh

./bin/ps4-recomp build /path/to/your/game -o out \
  --patches docs/patches/the-last-of-us-remastered-1.11.xml \
  --patch "GPU wait limit 20 s"

open out/eboot.app
```

`/path/to/your/game` is the folder with `eboot.bin`. Add `--standalone` to put the whole game inside the app.

## Controls

<a id="mouse-controls"></a>

| PlayStation button | Mouse and keyboard |
| :-- | :-- |
| **Left stick** (move) | `W` `A` `S` `D` or arrow keys, with `Left Control` to walk |
| **Right stick** (look) | Mouse |
| **L2** (aim) | Right button or `Left Option` |
| **R2** (fire) | Left button or `R` |
| **L1** / **R1** | `Left Shift` / `Tab` |
| **L3** / **R3** | `V` / `T` or middle button |
| **Cross** / **Circle** | `Space` or `Return` / `C` |
| **Square** / **Triangle** | `F` / `E` |
| **D-pad** ← → ↑ ↓ | `1` `2` `3` `4`, or the wheel for ← → |
| **Touch pad**, left / right | `Q` / `` ` `` |
| **Options** (pause) | `Esc` or `Backspace` |
| **Tilt** / **shake** | `H` / `G` |

**Full screen:** `⌘ Return`, `⌃ ⌘ F` or `🌐 F`<br>
**Free the pointer:** `⌃ ⌘`, then click the picture to go back

On a trackpad, aim with `Left Option` and fire with `R`. On an Xbox controller, View is the touch pad.

## Settings

Press `⌘ ,` in the game, or hold `Option` while it starts, for the language, mouse speed, screen shape, upscaling, FPS counter and vibration.

> [!TIP]
> **On a MacBook Air, lock the game to 30 fps:** Options → Display → Lock at 30 frames per second. On an M2 Air an outdoor scene ran at an uneven 42 to 49 fps, and at a steady 30 with the lock.

The first time you reach a new place, the game may stutter while it prepares its graphics. It keeps the result, so the next visit is smoother.

<details>
<summary><b>Advanced</b></summary>

<br>

**Button icons.** Put changed copies of the game's files in `button-icons/xbox` or `button-icons/pc` inside the game folder, at the same relative paths, and the settings window offers them. The pictures are made from game files, so none are included here.

| Variable | Values |
| :-- | :-- |
| `PS4_MOUSE_PAD` | `0` or `1`: mouse controls off or on |
| `PS4_MOUSE_LOOK` | `0`: the mouse is always a right stick |
| `PS4_ASPECT` | `16:9` or `16:10` |
| `PS4_BUTTON_ICONS` | `playstation`, `xbox` or `pc` |
| `PS4_VIBRATION` | `1`: controller vibration on |

With mouse controls off, the keyboard has [PS4Recomp's layout](https://github.com/wie-project/PS4Recomp#keyboard-to-dualshock-4-mapping).

</details>

## Tested

**MacTLOU:** `CUSA00556` 1.11 on an M2 MacBook Air, in the early chapters of the story. The later chapters, Left Behind and Factions are untested, and so are climbing and pushing objects with the mouse. Other CUSA numbers may work, but nobody has tried them with MacTLOU yet.

**Reported by others,** with their own projects:

| Game | Runs on | What they report | Source |
| :-- | :-- | :-- | :-- |
| `CUSA00557` | M1 Pro Mac | Playable, with speeds measured in chapter 1 and long runs without a crash | [PS4Recomp, pull request 5](https://github.com/wie-project/PS4Recomp/pull/5) |
| `CUSA00552` 1.00 | M4 MacBook Air | Aiming fix, and basic mouse controls in the game | [Liawyer](https://github.com/Liawyer/TLOU-Remastered-Mac#tested-configuration) |
| `CUSA00552` 1.11 | Windows PC | One player finished the game, with one crash on the way | [ravencaio](https://github.com/ravencaio/tlou-remastered-pc#-status) |

## Credits

- **[PS4Recomp](https://github.com/wie-project/PS4Recomp)** turns the game into a Mac app. MacTLOU is a fork of it: read there how it works, and about other games.
- **[ravencaio/tlou-remastered-pc](https://github.com/ravencaio/tlou-remastered-pc)**, mainly by Caio Magalhães: the mouse camera, key layout, shadow fix and longer frame limit.
- **[Liawyer/TLOU-Remastered-Mac](https://github.com/Liawyer/TLOU-Remastered-Mac)**: the fix for the colours while aiming.
- **[shadPS4](https://github.com/shadps4-emu/shadPS4)**, **[OpenOrbis](https://github.com/OpenOrbis)** and **[ps4libdoc](https://github.com/idc/ps4libdoc)**, which PS4Recomp builds on.

---

<sub>A fan project, not affiliated with or endorsed by Sony Interactive Entertainment or Naughty Dog. The Last of Us, PlayStation and PS4 are trademarks of their owners, and the screenshot shows their game. Code under <a href="LICENSE">GPL-2.0</a>.</sub>
