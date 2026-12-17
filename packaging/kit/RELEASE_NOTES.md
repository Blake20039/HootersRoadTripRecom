**Windows 10/11 x64 build kit.** It contains no game code or data: it builds Hooters Road Trip from your own disc image.

1. Download `HootersRoadTrip-@VERSION@-Windows-x64-kit.zip` and unzip it to a short path (for example `C:\Games\HootersRoadTrip`).
2. Double-click **Build Hooters Road Trip.bat** and choose your Hooters - Road Trip (USA, SLUS-01394) `.cue` or `.chd`. The first build downloads the build tools (about 200 MB) and takes a few minutes.
3. Start the game with the **Hooters Road Trip** shortcut (kit folder, or desktop if you said yes). It opens `HootersRoadTrip\HootersRoadTrip_Recompiled.exe`: a tidy folder with just the game and your settings. Memory cards go to `%APPDATA%\hooters-road-trip-recomp`.

Git and other installs are not needed. Updating: see `START_HERE.txt` to keep your settings.

**New in 0.1.2**

- The build works in folders with accented or non-English letters (for example `C:\Users\José`).

**New in 0.1.1**

- [RecompLauncher](https://recomplauncher.com) support: pick your disc, it builds the game, and Play starts it. There, memory cards are kept in the game's `recompdata\saves` folder; to bring cards from `%APPDATA%\hooters-road-trip-recomp`, copy `card1.mcd` and `card2.mcd` into it.
- `.chd` disc images work as well as `.cue` + `.bin`.
- The build no longer needs Git or bash on your PC.
