<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="images/mactlou-logo-dark.svg">
  <img alt="MacTLOU" src="images/mactlou-logo-light.svg" width="460">
</picture>

<br><br>

**The Last of Us Remastered, running natively on your Mac.**<br>
Mouse, keyboard or controller. No emulator, no virtual machine.

![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-M1%20and%20later-1f2328?style=flat-square&logo=apple&logoColor=white)
![Game](https://img.shields.io/badge/game-every%20release-3f7a38?style=flat-square)
![Graphics](https://img.shields.io/badge/graphics-Metal-6e7781?style=flat-square)
[![License](https://img.shields.io/badge/license-GPL--2.0-6e7781?style=flat-square)](LICENSE)

**[Download MacTLOU Builder](https://github.com/solotsopa/MacTLOU/releases/latest)**

[Get started](#get-started) · [Controls](#controls) · [Settings](#settings) · [Tested](#tested) · [Credits](#credits) · [Report a problem](https://github.com/solotsopa/MacTLOU/issues/new)

<br>

<img alt="Joel by an overgrown building, running on a Mac" src="images/mactlou.jpg" width="860">

</div>

<br>

> [!IMPORTANT]
> **No game files are included.** You need your own decrypted copy of the game.<br>
> Version **1.00**, **1.11** and other releases such as **CUSA00557** should all work. Only **CUSA00556** (Europe) 1.11 is tested so far.

## Features

| | |
| :-- | :-- |
| **Real mouse aiming** | The mouse turns the game's own camera, without a stick's dead zone or speed limit |
| **PC keyboard layout** | The keys you expect, and a free pointer in every menu |
| **Controllers** | PlayStation, Xbox and Nintendo Switch, with optional vibration |
| **Xbox and PC buttons** | The game's own prompts follow the controller you start with: PlayStation, Xbox, or keyboard without one. You can also pick one |
| **Greek, Czech, Russian** | English words no longer turn into the wrong letters when you play in these languages, or in Turkish |
| **Full screen** | `⌘ Return` |
| **Cleaner picture** | Right colours while aiming, no outlines around soft shadows |
| **Fewer stops** | The game no longer quits when a frame takes over 2 seconds |

<sub>Mouse aiming and "fewer stops" need version 1.11 of the game. With other versions the mouse works as the right stick.</sub>

## Get started

MacTLOU Builder turns your copy of the game into a normal Mac app, with the game's own icon and name.

**You need** a Mac with Apple Silicon and macOS 13 or later, and about 4 GB of free space (plus the size of the game, if it is on another disk). The app can be saved on an external drive too, if it has the Mac format APFS. The builder tells you if one of these is missing:

```bash
xcode-select --install
```

```bash
brew install freetype ffmpeg
```

The second one needs [Homebrew](https://brew.sh).

### 1. Open the builder

[Download it](https://github.com/solotsopa/MacTLOU/releases/latest), unzip it and open it. It isn't signed with a paid Apple account, so macOS stops it the first time: go to **System Settings → Privacy & Security** and click **Open Anyway**.

### 2. Drop your game folder in

It's the folder with `eboot.bin` and `sce_sys`. Any release and version is fine. If you also have the 1.11 update, add its folder: the game loads much faster with it.

<img alt="The builder with a game folder chosen: The Last of Us Remastered, CUSA00556, version 1.11" src="images/guide-1.png" width="460">

### 3. Click Build

It takes about 3 minutes on an M2 MacBook Air. Your game folder is only read, never changed. If levels are missing from your copy, the builder names the files.

<img alt="The builder at work, compiling the game" src="images/guide-2.png" width="460">

### 4. Play

<img alt="The finished app with the game's own icon and name" src="images/guide-3.png" width="460">

**This is the result:** a Mac app with the game inside, ready for your Applications folder. Its first start takes a few minutes, because macOS checks the whole app once.

<img alt="The Last of Us Remastered in its own Mac window" src="images/guide-4.png" width="860">

<details>
<summary><b>Build from source instead</b></summary>

<br>

```bash
brew install go cmake ninja freetype ffmpeg

git clone --recursive https://github.com/solotsopa/MacTLOU.git
cd MacTLOU
./scripts/build-builder.sh
```

This makes `dist/MacTLOU Builder.app`. To build a game without the window:

```bash
"dist/MacTLOU Builder.app/Contents/MacOS/MacTLOU Builder" --cli --game /path/to/game --to /Applications
```

`--update` adds the folder of a game update. `--no-buttons` and `--no-font` leave out those extras.

</details>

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

On a trackpad, aim with `Left Option` and fire with `R`.

**On an Xbox controller**, View is the touch pad. It has no motion sensors, so hold View and press a stick in: the right one **shakes**, as for the flashlight, and the left one **tilts**.

## Settings

Press `⌘ ,` in the game, or hold `Option` while it starts, for the button pictures, mouse speed, upscaling, FPS counter and vibration. The game's language is in its own Options menu.

<img alt="The settings window: picture options, button icons, vibration, mouse controls and mouse speed" src="images/settings.png" width="752">

> [!TIP]
> **On a MacBook Air, lock the game to 30 fps:** Options → Display → Lock at 30 frames per second. On an M2 Air an outdoor scene ran at an uneven 42 to 49 fps, and at a steady 30 with the lock.

The first time you reach a new place, the game may stutter while it prepares its graphics. It keeps the result, so the next visit is smoother.

<details>
<summary><b>Advanced</b></summary>

<br>

The button pictures and the lettering fix are made on your Mac from your own game files, so none of the game is in this repository or in the builder.

| Variable | Values |
| :-- | :-- |
| `PS4_MOUSE_PAD` | `0` or `1`: mouse controls off or on |
| `PS4_MOUSE_LOOK` | `0`: the mouse is always a right stick |
| `PS4_BUTTON_ICONS` | `auto`, `playstation`, `xbox` or `pc` |
| `PS4_VIBRATION` | `1`: controller vibration on |

With mouse controls off, the keyboard has [PS4Recomp's layout](https://github.com/wie-project/PS4Recomp#keyboard-to-dualshock-4-mapping).

</details>

## Tested

**MacTLOU:** `CUSA00556` 1.11 on an M2 MacBook Air, in the early chapters of the story. The later chapters, Left Behind and Factions are untested, and so are climbing and pushing objects with the mouse. The lettering fix was checked in the game in Greek; Czech, Russian and Turkish use the same corrected font.

**Untested, but should work:** version 1.00, and other releases such as `CUSA00552` and `CUSA00557`. Version 1.00 of `CUSA00556` ran through the menu and the start of the prologue here, before MacTLOU's own changes. Two things only work with the 1.11 program, which the builder recognizes by itself: the mouse camera (otherwise the mouse is the right stick) and the longer limit for slow frames.

**Something wrong, or a release that works?** [Tell us](https://github.com/solotsopa/MacTLOU/issues/new), with your Mac, the version of the game and what happened.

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

<sub>A fan project, not affiliated with or endorsed by Sony Interactive Entertainment or Naughty Dog. The Last of Us, PlayStation and PS4 are trademarks of their owners, and the pictures show their game. Code under <a href="LICENSE">GPL-2.0</a>.</sub>
