# Hooters Road Trip — Recompiled

A native PC build of *Hooters Road Trip* (PlayStation, USA, SLUS-01394). The
game's MIPS executable is statically recompiled to C by
[psxrecomp](https://github.com/RetroPortingToolKit/psxrecomp) and linked
against a runtime that stands in for the console hardware. It is an ordinary
Windows program, not an emulator.

**This repository contains no game data.** No disc image, no extracted
executables, no BIOS, no recompiled code. You build everything from your own
copy of the game.

## Status

| Area | State |
| --- | --- |
| Boot, logos, intro FMV (STR/MDEC) | works |
| Menus, car/transmission select | works |
| Racing (3D, HUD, traffic) | works in scripted tests |
| Music / sound effects (XA, SPU) | audible; not yet compared against hardware |
| Memory card saves | not yet tested |
| 100,000-frame unattended soak (attract/demo races) | passes: no unknown dispatch, no unsupported instruction |
| Fullscreen | Alt+Enter / Ctrl+F (F11 not bound yet) |
| Widescreen / ultrawide (16:9, 21:9, 32:9, fit) | experimental opt-in mod; races verified at 21:9 and 32:9 |
| Platforms | Windows 10/11 x64 only so far; Linux / Steam Deck not attempted |

Code coverage: every function the game ran in testing was compiled natively.
The game rewrites a few instructions near `0x80068834` at runtime; those
blocks run through the runtime's small interpreter by design.

Known gaps: memory card saves untested, audio sync not compared against a
reference, saves stored beside the exe rather than in `%APPDATA%`, F11 not
bound, and part of the framework's unit-test suite fails on this Windows
toolchain (see `AGENTS.md`). The framework submodule carries three build
fixes for this toolchain and one widescreen feature on branch
`feature/hooters-road-trip-support`.

## Requirements (Windows 10/11 x64)

- Your own dump of *Hooters Road Trip (USA)* as `.cue` + `.bin`
  (single data track, SHA-1 `6baf0e0ced8dc258122ea7fe87e375217c53c377`).
- Git for Windows: `winget install Git.Git`
- The RetroPorting toolchain (clang, CMake, Ninja, Python, SDL3): download
  `cmake-clang-v1-windows-x64.zip` from
  [RetroPorting-Toolchains releases](https://github.com/RetroPortingToolKit/RetroPorting-Toolchains/releases)
  and unzip it to `%USERPROFILE%\retcomm-toolchain` (or set
  `PSXRECOMP_TOOLCHAIN_DIR`).
- About 15 GB free disk and 8 GB+ RAM. The generated C is ~4 million lines.

No BIOS dump is needed: the build uses the bundled open-source OpenBIOS.

## Build

```powershell
git clone --recurse-submodules <this repo> HootersRoadTripRecomp
cd HootersRoadTripRecomp
powershell -ExecutionPolicy Bypass -File scripts\install-hooks.ps1
powershell -ExecutionPolicy Bypass -File scripts\setup.ps1 "D:\Games\Hooters - Road Trip (USA).cue"
```

`setup.ps1` builds the recompiler, checks your disc against the known retail
release, extracts the executable into `disc\`, recompiles it into
`generated\`, builds the game into `build-release\`, and records where your
disc is so the game can stream levels, music and movies from it. All of those
folders are gitignored.

| Variable | Effect |
| --- | --- |
| `JOBS` | build parallelism. Default: one job per 4 GB of RAM. The generated C is large: too many jobs runs out of memory, and the compiler then dies without a message. |
| `HRT_SKIP_VERIFY=1` | skip the SHA-1 checks (other revisions; untested) |
| `PSXRECOMP_FRAMEWORK` | build against another psxrecomp checkout |
| `PSXRECOMP_TOOLCHAIN_DIR` | toolchain location |
| `BUILD_DIR` | build folder (default `build-release`) |

## Play

```powershell
.\HootersRoadTrip.ps1
```

The launcher window opens first (settings, controls, BIOS/disc check). Press
Play. Pass `--no-launcher` to go straight into the game. Set `HRT_DISC` to
use a different disc image.

## Controls

Keyboard (rebind in the launcher's Controls page or `build-release\keybinds.ini`):

| PlayStation | Key |
| --- | --- |
| D-pad | Arrow keys |
| Cross / Circle / Square / Triangle | X / S / Z / A |
| L1 / R1 / L2 / R2 | Q / W / E / R |
| Start / Select | Enter / Right Shift |

Gamepads are picked up through SDL's game-controller database (Xbox,
DualShock/DualSense, Switch Pro and others) and map by position.

| Action | Key |
| --- | --- |
| Fullscreen | Alt+Enter or Ctrl+F |
| In-game menu | Esc |
| Save / load state | F5 / Shift+F5 (menu: F7) |
| Fast-forward toggle | F9 (hold: Tab) |

## Saves

Memory cards are standard 128 KB raw images (`.mcd`), readable by emulators.
By default they are stored in `saves\` beside the game executable; pass
`--memcard-dir <folder>` to keep them elsewhere.

## Options

Runtime command-line options (pass through `HootersRoadTrip.ps1`):

| Option | Effect |
| --- | --- |
| `--no-launcher` | skip the launcher |
| `--disc <cue>` | disc image |
| `--memcard-dir <dir>` | memory card folder |
| `--renderer software\|opengl\|vulkan` | renderer |
| `--headless` | no window (testing) |
| `--capture-out <dir> --capture-every N --exit-at-frame N` | write frames as PNG (`--capture-format ppm` for PPM) and exit |
| `--capture-wav <file>` | record the audio output |
| `--input-script <file>` | scripted input: lines of `<frame> BUTTON+BUTTON`, `-` releases |

Volume, internal resolution, filtering and similar settings live in the
launcher and persist in `settings.toml` beside the executable.

### Widescreen and ultrawide

Off by default. In the launcher's **Mods** page, enable *Widescreen /
Ultrawide* (Display group) and pick an aspect: `16:9`, `21:9` (default),
`32:9`, or `fit` (follows the window). It applies from the next start.

- Races render a genuinely wider 3D view (more of the track and scenery at the
  sides), not a stretch.
- Logos, movies and the 2D menus stay 4:3 and are pillarboxed.
- The race HUD keeps its 4:3 positions, near the middle of the screen.
- With the mod off the picture is unchanged, frame for frame.

## Contributing

- Never commit game data. The pre-commit hook (`scripts\install-hooks.ps1`)
  refuses disc images, executables, saves, dumps, anything under
  `generated\`/`disc\`/`build*\`, and any file over 2 MB.
- Never edit `generated\`. Fix the seed list (`seeds\ghidra_funcs.txt`),
  `game.toml`, or the framework, then regenerate.
- Framework fixes go to the psxrecomp submodule on the game's branch; commit
  and push them there first, then commit the new submodule pointer here.

## Legal

Not affiliated with or endorsed by Hooters of America, Ubi Soft, or Sony
Interactive Entertainment. You must supply your own legally obtained copy of
the game. psxrecomp is licensed under PolyForm Noncommercial 1.0.0 (see
`psxrecomp\LICENSE` and `psxrecomp\PERMISSIONS.md`); this project is
noncommercial.
