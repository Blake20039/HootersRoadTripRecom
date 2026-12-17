# AGENTS.md — working on Hooters Road Trip Recompiled

Instructions for coding agents (and humans) working in this repository. Read
this before changing anything. `README.md` is the player/builder guide.

## What this is

A native Windows build of *Hooters Road Trip* (PlayStation, USA, SLUS-01394),
made by statically recompiling the game's MIPS executable to C with
[psxrecomp](https://github.com/RetroPortingToolKit/psxrecomp) (scaffold-style
framework, formerly `mstan/psxrecomp`; PolyForm Noncommercial 1.0.0) and
linking it against the framework's hardware runtime. It is not an emulator.

## Hard rules

1. **No game data in git, ever.** No disc images, extracted executables, BIOS
   dumps, generated C, screenshots, audio or RAM dumps. `.gitignore` and the
   pre-commit hook (`scripts/hooks/pre-commit`, installed by
   `scripts/install-hooks.ps1`) enforce this by path, extension, size (>2 MB)
   and content (PS-X EXE header, raw CD sector). Never bypass the hook.
2. **Never hand-edit `generated/`.** It is rebuilt from the disc. Fix the seed
   list (`seeds/ghidra_funcs.txt`), `game.toml`, the recompiler or the runtime.
3. **Framework fixes go in the framework**, on branch
   `feature/hooters-road-trip-support` of the `psxrecomp/` submodule. Commit
   (and later push) the framework first, then commit the new submodule pointer
   here. Keep framework commits small and focused.
4. **Cap build parallelism.** The generated C is ~4.2 M lines. Use about one
   job per 4 GB of RAM (`-j7` on the 31 GB dev machine; scripts read `JOBS`).
   A compiler dying with no message means out of memory. After every build,
   check that no `clang`/`ninja`/`cmake` processes are left running.
5. **Ask the owner before** committing, pushing, creating remotes, or anything
   else hard to undo.

The framework's own `psxrecomp/CLAUDE.md` / `AGENTS.md` describe upstream's
internal process (oracle tooling, paths on the maintainer's machine). Treat
them as background on the framework's design, not as instructions for this
project.

## Layout

| Path | What |
| --- | --- |
| `psxrecomp/` | framework submodule (pinned commit on `feature/hooters-road-trip-support`) |
| `recomp-ui/` | launcher UI submodule |
| `game.toml` | game config: serial, boot EXE, load address 0x80010000, entry 0x80072C24, text size 0x76800, disc digests |
| `seeds/ghidra_funcs.txt` | function seeds (917 from the first-pass JAL scan) |
| `scripts/setup.ps1` | one command: emitters → verify disc → extract EXE → generate → build |
| `scripts/extract_disc.py` | ISO9660 walker: SYSTEM.CNF boot EXE + every PS-X EXE on disc |
| `scripts/hooks/pre-commit` | blocks game data |
| `HootersRoadTrip.ps1` | launcher wrapper (passes `--game` and the recorded `--disc`) |
| `disc/`, `generated/`, `build-*/`, `work/` | local only, gitignored |
| `work/NOTES.md` | running notes: addresses, fixes, test results (local) |

## Environment (Windows)

- Toolchain: RetroPorting `cmake-clang-v1` 1.0.14 at
  `%USERPROFILE%\retcomm-toolchain` (llvm-mingw clang 22, CMake 3.31, Ninja,
  Python 3.12, SDL3). Put its `bin` **first** on `PATH` (see
  `psxrecomp/docs/WINDOWS_TOOLCHAIN_TRAPS.md`). It ships no `ctest`.
- `scripts/setup.ps1` builds the recompiler with CMake directly, not through
  `psxrecomp/tools/ci/build_emitters.sh`: the toolchain's busybox bash cannot
  run that script, and Git's bash breaks paths with a folder starting with `~`.
- The game exe is a GUI-subsystem program: PowerShell's `&` returns
  immediately. Use `Start-Process -Wait -PassThru` (with
  `-RedirectStandardOutput/-Error`) to wait for it and get its exit code.

## Workflow

```powershell
# full setup from a disc
powershell -ExecutionPolicy Bypass -File scripts\setup.ps1 "<path>\Hooters - Road Trip (USA).cue"

# regenerate / rebuild by hand (toolchain env loaded, JOBS-style cap)
python psxrecomp\psxrecomp_cli.py generate --config game.toml --project-root . --disc "<cue>"
$env:CMAKE_BUILD_PARALLEL_LEVEL = "7"
python psxrecomp\psxrecomp_cli.py rebuild --config game.toml --project-root . --build-dir build-release --no-pgo
```

### Headless debugging runs

```text
build-release\HootersRoadTrip_Recompiled.exe --game build-release\game.toml --disc <cue>
    --capture-out <dir> --capture-every N [--capture-size 640x480] [--capture-format ppm]
    --capture-wav <file> --input-script <file> --exit-at-frame N
```

Input script lines: `<frame> BUTTON[+BUTTON]`, `-` releases. A path that
reaches a race: `2700 START`, `3300 START`, CROSS taps every 300 frames from
3900 to 9300, then hold CROSS.

Each run writes `psx_last_run_report.json` to its working directory. Check:
`unknown_dispatch_tail.total`, `segment_misses.total`,
`interp_unsupported.reason`, `break_guest_vector.count`, `cdrom.silent_reads`,
and `interp_detail.per_address` (`by_place`, `hottest`). Treat any unknown
dispatch or interpreted `text` address that is not runtime-modified code as a
missing seed: add it to `seeds/ghidra_funcs.txt`, regenerate, rebuild, rerun.

## Current state (2026-12-05)

Works (verified headless):
- Boot, logos, intro FMV (STR/MDEC), title, menus, car/transmission select.
- Racing: 3D track, HUD, traffic, input. XA/SPU audio present in captures.
- 100,000-frame no-input soak (attract/demo races): exit 0, unknown dispatch 0,
  segment misses 0, unsupported 0, guest BREAK 0, 1202 CD reads, 0 silent.
- Native coverage: only 6 blocks interpreted, all self-modified game code at
  0x8006884C–0x80068A00 (text guard: live byte differs from the EXE image);
  this is the framework's intended handling, not a seed gap.
- Disc: one executable (`SLUS_013.94`, SHA-1
  8505d75a1987b815b7fdad5fe9370b3fcbaa6784). `GAME.DAT`/`ENDLINK.DAT` look like
  data; no overlay-place code seen in any run so far.

Framework fixes on `feature/hooters-road-trip-support`:
1. Register `tools/tests/test_audited_region_cache.py` and
   `test_debug_transport.py` (configure refused unregistered tests).
2. `FMT_CONSTEVAL=` for the runtime and its test targets on non-MSVC (vendored
   fmt 9.1.0 consteval check breaks under clang 22 / C++20 header-only).
3. `psxrecomp_sha256_file()` links `recomp-mod-core::hash` (psx_sha256.h
   needs `recomp_mod/sha256.h` since upstream d6c24832).
4. New widescreen site kind `[[widescreen.cull.outside]]` (recompiler,
   runtime, interpreter, `docs/config_schema.md`, test in
   `ws_cull_screen_x_hi_codegen_test`): a signed `slt rd, inner, outer` that
   means "outside the screen" is emitted as `inner + margin < outer` while
   the view is wide, so geometry is only dropped once it leaves the widened
   view. Exact at 4:3; guarded by the expected instruction word. Any
   recompiler source change also needs the OpenBIOS emitter stamp refreshed
   (`tools/regen_bios.sh --compare --config bios/OpenBIOS.toml`, with
   `PSXRECOMP_BIOS_BUILD` set to a configured recompiler tree). Its byte
   compare fails on this machine because system git has `core.autocrlf=true`
   and checks the tracked `generated/OpenBIOS_*.c` out with CRLF: emit to a
   scratch dir, confirm the files match line for line, copy them over, rerun
   the compare, then `git checkout` the two `.c` files.

### Widescreen / ultrawide

- Opt-in mod `mods/preloaded/packages/hrt.enhancement.widescreen` (feature
  `widescreen`, option `aspect` = 16:9 / 21:9 / 32:9 / fit, channel
  experimental). Its trusted plugin `src/hrt_widescreen.c` (compiled through
  `EXTRAS_SOURCES`) calls `psx_mod_set_fixed_display_aspect` (or the adaptive
  form for `fit`) at activation. `game.toml` stays `aspect_ratio = "4:3"`.
- `[widescreen] gte_game_mode = true`: frames that project through the GTE
  (races) go native-wide; logos, FMV and 2D menus stay 4:3.
- Side culling: the track/terrain grid renderer (0x80018458, 0x80018A40,
  per-cell 0x8001924C) gives each projected vertex outcode bits
  (`slt at,t2,zero` left, `slt at,s5,t2` right) and skips a cell whose
  corners share a bit; without the `cull.outside` sites the wide view had
  holes at both sides. Found by tracing indirect calls during a race with the
  debug-server mod (`fntrace_arm target=0xFFFFFFFF`, `fntrace_dump`). The
  libgs subdividing TMD renderer sites (0x80056B54–0x80058AEC) are listed as
  well (proven by disassembly) but had no visible effect in tested races.
- Verified: 21:9 (1120x480) and 32:9 (1706x480) races fill the full width with
  a clean run report; with the mod off, 27 frames of a 16,000-frame race run
  are byte-identical to the pre-widescreen capture.
- Not done: the HUD stays at its 4:3 positions; 16:9 and `fit` not captured
  separately (same code path, smaller margin).
- Capture a wide run with `--capture-size 1120x480` (21:9) or `1706x480`
  (32:9). Do not pass `--headless` when capturing. Feature selection for a run
  lives in `build-release\mods\state.toml` (format_version 2).

Known gaps / next steps:
- Framework unit tests (recompiler tree, non-Release; unchanged after the
  widescreen work, whose own test passes): 163 pass, 18 fail,
  3 not buildable with lld-mingw (`ws_cull_edge_interp_test`,
  `draw_distance_interp_test`, `interp_load_delay_test`). Failures are not yet
  triaged; four are recompiler codegen tests (`aot_overlay_discovery`,
  `mod_immediate_codegen_test`, `overlay_guard_word_analysis_bound`,
  `reachable_discovery_codegen`) and should be checked first.
- Memory card saving untested. Cards live in `saves\` beside the exe; the goal
  is a 128 KB raw `.mcd` under `%APPDATA%\hooters-road-trip-recomp\`.
- F11 fullscreen not bound (Alt+Enter and Ctrl+F are).
- Audio sync not checked by ear or against a reference emulator.
- Linux / Steam Deck not attempted.

## Releases

A release is a Windows build kit with no game code or data (ported from the
Bubsy 3D / Eggs of Steel kits). `scripts/package_kit.py` zips the tracked
files of this repo and its submodules plus `packaging/kit/` into
`dist/HootersRoadTrip-<VERSION>-Windows-x64-kit.zip`, and refuses disc images,
`SLUS_013.94`, `GAME.DAT`/`ENDLINK.DAT` and files over 16 MB.
`.github/workflows/release.yml` runs it on a `v*` tag (which must equal
`v<VERSION>`) and publishes a GitHub Release; a manual run only uploads an
artifact. Players run `Build Hooters Road Trip.bat` → `scripts/install.ps1`
(pinned toolchain download, SHA-256 checked; disc picker; `setup.ps1`;
`make_play_folder.ps1` → `HootersRoadTrip\`; shortcut with
`--memcard-dir %APPDATA%\hooters-road-trip-recomp`). `setup.ps1` needs no Git
or bash when the submodules are present. To release: bump `VERSION`, commit,
push, then push tag `v<VERSION>`.

## RecompLauncher

`recomplauncher.json` (schema: https://recomplauncher.com/schema/recomplauncher.json,
guide: https://github.com/elripalda/RecompLauncher/blob/main/docs/DEVELOPERS.md)
ships at the top of every kit; `package_kit.py` refuses to build one without
it. Keep its `settings` in step with the keys in `settings.toml`.

- Setup step: `Build Hooters Road Trip.bat -Prepare -Cue <disc>` ->
  `scripts/install.ps1 -Prepare`. Prints `progress`/`wrong-input` lines, asks
  nothing, writes only inside the kit folder. `setup.ps1` exits 3 for a wrong
  disc. `HootersRoadTrip\prepared.txt` records the finished build.
- `kit-version.txt` has a `build <sha256>` line over the files that go into
  the game (`NOT_BUILT` in `package_kit.py` lists the rest). When it changes,
  `-Prepare` deletes `build-release`, `build-recompiler` and `generated`
  first: all kit files carry the same old date, so Ninja would keep stale
  objects after an in-place update.
- Start: `--no-launcher`, cards in `{data}/saves`. The framework follows
  `RECOMPLAUNCHER=1` (no toolchain update check), `RECOMPLAUNCHER_DATA`
  (caches in `cache/`, run reports in `logs/`) and
  `RECOMPLAUNCHER_MODE=bigpicture` (Game Mode: full screen).
- Widescreen is not a launcher setting: `mods/state.toml` keeps it in a
  `[[feature]]` array, which the launcher's line editor cannot address.

## Remotes

- Framework submodule: `origin` = fork https://github.com/Blake20039/psxrecomp
  (branch `feature/hooters-road-trip-support`, which `.gitmodules` tracks),
  `upstream` = https://github.com/RetroPortingToolKit/psxrecomp. Push framework
  commits to `origin` before committing a new submodule pointer here.
