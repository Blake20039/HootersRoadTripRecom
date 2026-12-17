# Player-facing build for the release kit ("Build Hooters Road Trip.bat").
#
# The kit holds no game code. This script gets the RetroPorting toolchain
# (once), asks for YOUR Hooters Road Trip disc image, then runs scripts\setup.ps1,
# which recompiles the game from that disc and builds it on this PC.
#
#   powershell -ExecutionPolicy Bypass -File scripts\install.ps1 [-Cue "C:\path\Hooters - Road Trip (USA).cue"]
#     -Cue       the disc image: a .cue (its .bin beside it) or a .chd
#     -NoPause   do not wait for Enter at the end (unattended runs)
#     -Prepare   RecompLauncher's setup step (recomplauncher.json): no window,
#                no questions, "progress <0-1> <text>" lines, "wrong-input game
#                <reason>" for a wrong disc, nothing written outside this
#                folder (no shortcuts). Exits at once with "progress 1 Already
#                built" when this kit was already built from this disc image.
#
# Exit codes: 0 built, 1 failed, 3 the disc image is not the one this needs.
#
# Environment:
#   PSXRECOMP_TOOLCHAIN_DIR  use this toolchain instead of finding or downloading one
#   JOBS                     build parallelism (setup.ps1 picks one per 4 GB of RAM)
[CmdletBinding()]
param([string]$Cue, [switch]$NoPause, [switch]$Prepare)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"   # Invoke-WebRequest is very slow with the progress bar
$Root = Split-Path -Parent $PSScriptRoot
Set-Location $Root
$Play = Join-Path $Root "HootersRoadTrip"
if ($Prepare) {
    $NoPause = $true
    $env:HRT_PROGRESS = "1"   # setup.ps1 prints progress lines too
    $env:PYTHONIOENCODING = "utf-8"   # the launcher reads UTF-8
    try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false } catch { }
}

# Pinned toolchain: RetroPorting cmake-clang-v1, the version this release was
# built and tested with.
$TcVersion = "1.0.14"
$TcUrl = "https://github.com/RetroPortingToolKit/RetroPorting-Toolchains/releases/download/v$TcVersion/cmake-clang-v1-windows-x64.zip"
$TcSha256 = "28da9742385e7ff875b3d9311e8ed89dbdc84f27b6ecba2bc0d0acc11f6d2b4d"
$TcSize = 209497009

function Step([string]$m) { Write-Host "== $m ==" -ForegroundColor Cyan }
function Progress([string]$at, [string]$m) { if ($Prepare) { [Console]::Out.WriteLine("progress $at $m") } }
function Fail([string]$m) {
    Write-Host "install: $m" -ForegroundColor Red
    if (-not $NoPause) { Read-Host "Press Enter to close" | Out-Null }
    exit 1
}
function FailDisc([string]$m) {   # -Prepare: the launcher asks for another file
    Write-Host "install: $m" -ForegroundColor Red
    [Console]::Out.WriteLine("wrong-input game $m")
    exit 3
}

Write-Host ""
Write-Host "Hooters Road Trip Recompiled - build from your own disc" -ForegroundColor Yellow
Write-Host "This kit contains no game code or data. It needs your own Hooters - Road Trip (USA)"
Write-Host "disc image (.cue + .bin) and builds the game on this PC (a few minutes)."
Write-Host ""

# --- already built? (-Prepare) ----------------------------------------------
# RecompLauncher runs this step again after every release it installs over this
# folder. prepared.txt says what HootersRoadTrip\ was built from: the kit's
# "build" line (kit-version.txt: a digest of the files that go into the game,
# so a release that only changes docs builds nothing) and the disc image. It is
# removed before a build starts and written last, so a build that was cut short
# never looks finished.
if ($Prepare) {
    $badDisc = "Choose the .cue file of your Hooters - Road Trip (USA, SLUS-01394) disc image, with its .bin beside it, or a .chd of it."
    if (-not $Cue -or $Cue -notmatch '\.(cue|chd)$' -or -not (Test-Path -LiteralPath $Cue -PathType Leaf)) { FailDisc $badDisc }
    $disc = Get-Item -LiteralPath $Cue
    $Stamp = Join-Path $Play "prepared.txt"
    $buildId = $null
    $kitVersion = Join-Path $Root "kit-version.txt"
    if (Test-Path $kitVersion) { $buildId = Get-Content -LiteralPath $kitVersion | Where-Object { $_ -match '^build ' } | Select-Object -First 1 }
    $want = "$buildId`ndisc $($disc.Length) $($disc.LastWriteTimeUtc.Ticks) $($disc.FullName)"
    if ($buildId -and (Test-Path (Join-Path $Play "HootersRoadTrip_Recompiled.exe")) -and (Test-Path $Stamp) -and
        ([IO.File]::ReadAllText($Stamp) -eq $want)) {
        Progress 1 "Already built"
        exit 0
    }
    if (Test-Path $Stamp) { Remove-Item -LiteralPath $Stamp -Force }
    # Files in a kit zip all carry the same old date, so after an update Ninja
    # would take changed sources for old ones and keep the last build. Start
    # clean when build-release\ came from another kit; a cancelled build of
    # this one carries on where it stopped.
    if ($buildId) {
        $from = Join-Path $Root "build-release\kit-build.txt"
        if (-not (Test-Path $from) -or [IO.File]::ReadAllText($from) -ne $buildId) {
            foreach ($d in "build-release", "build-recompiler", "generated") {
                if (Test-Path (Join-Path $Root $d)) { Remove-Item -Recurse -Force (Join-Path $Root $d) }
            }
            New-Item -ItemType Directory -Force (Split-Path -Parent $from) | Out-Null
            [IO.File]::WriteAllText($from, $buildId)
        }
    }
}

# --- file dates -----------------------------------------------------------
# A zip made in another time zone can unpack with dates in the future; CMake
# and Ninja then re-run configure forever ("Re-running CMake..."). Bring any
# such file back to now. Skips the downloaded toolchain and the build output.
Step "File dates"
Progress 0.01 "Checking the kit"
$now = Get-Date
$future = @(Get-ChildItem -LiteralPath $Root -Recurse -File -Force -ErrorAction SilentlyContinue |
    Where-Object { $_.LastWriteTime -gt $now -and $_.FullName.Substring($Root.Length) -notmatch '^\\(toolchain|build-release|build-recompiler|HootersRoadTrip)\\' })
foreach ($f in $future) { try { $f.LastWriteTime = $now } catch { } }
Write-Host "  $($future.Count) file(s) had future dates"

# --- toolchain ------------------------------------------------------------
Step "Toolchain"
Progress 0.02 "Getting the build tools (about 200 MB the first time)"
function Test-Toolchain([string]$d) { $d -and (Test-Path "$d\bin\cmake.exe") -and (Test-Path "$d\python\python.exe") }
$tc = $null
foreach ($cand in @($env:PSXRECOMP_TOOLCHAIN_DIR, (Join-Path $Root "toolchain"), "$env:USERPROFILE\retcomm-toolchain")) {
    if (Test-Toolchain $cand) { $tc = $cand; break }
}
if ($tc) {
    Write-Host "  using $tc"
} else {
    $tc = Join-Path $Root "toolchain"
    $zip = Join-Path $Root "toolchain-download.zip"
    Write-Host "  downloading cmake-clang-v1 $TcVersion ($([math]::Round($TcSize / 1MB)) MB)..."
    Write-Host "  from $TcUrl"
    try {
        # curl.exe ships with Windows 10 1803+ and shows progress; fall back to Invoke-WebRequest.
        if (Get-Command curl.exe -ErrorAction SilentlyContinue) {
            $quiet = if ($Prepare) { @("-sS") } else { @() }   # no progress bar in the launcher's log
            & curl.exe @quiet -L --fail --retry 3 -o $zip $TcUrl
            if ($LASTEXITCODE -ne 0) { throw "curl exited $LASTEXITCODE" }
        } else {
            Invoke-WebRequest -Uri $TcUrl -OutFile $zip -UseBasicParsing
        }
    } catch { Fail "toolchain download failed: $_" }
    Write-Host "  checking SHA-256..."
    $h = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLower()
    if ($h -ne $TcSha256) { Remove-Item $zip -Force; Fail "toolchain download is corrupt (SHA-256 $h). Run again." }
    Write-Host "  unpacking..."
    Progress 0.1 "Unpacking the build tools"
    $tmp = Join-Path $Root "toolchain-unpack"
    if (Test-Path $tmp) { Remove-Item -Recurse -Force $tmp }
    Expand-Archive -LiteralPath $zip -DestinationPath $tmp
    # The zip holds either the toolchain itself or one top-level folder.
    $inner = $tmp
    $kids = @(Get-ChildItem $tmp)
    if ($kids.Count -eq 1 -and $kids[0].PSIsContainer) { $inner = $kids[0].FullName }
    if (Test-Path $tc) { Remove-Item -Recurse -Force $tc }
    Move-Item $inner $tc
    if (Test-Path $tmp) { Remove-Item -Recurse -Force $tmp }
    Remove-Item $zip -Force
    if (-not (Test-Toolchain $tc)) { Fail "toolchain unpacked to $tc but cmake.exe / python.exe are missing" }
    Write-Host "  installed to $tc"
}
$env:PSXRECOMP_TOOLCHAIN_DIR = $tc

# --- disc -----------------------------------------------------------------
Step "Disc"
if (-not $Cue) {
    $remembered = Join-Path $Root "disc.cfg"
    Add-Type -AssemblyName System.Windows.Forms
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = "Choose your Hooters - Road Trip (USA) disc image (.cue or .chd)"
    $dlg.Filter = "Disc image (*.cue;*.chd)|*.cue;*.chd"
    if (Test-Path $remembered) {
        $prev = (Get-Content $remembered -TotalCount 1).Trim()
        if ($prev -and (Test-Path -LiteralPath $prev)) { $dlg.InitialDirectory = Split-Path -Parent $prev; $dlg.FileName = Split-Path -Leaf $prev }
    }
    if ($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { Fail "no disc image chosen" }
    $Cue = $dlg.FileName
}
Write-Host "  $Cue"

# --- recompile and build ------------------------------------------------
& powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot "setup.ps1") $Cue
if ($LASTEXITCODE -eq 3 -and $Prepare) {
    FailDisc "This isn't a good copy of Hooters - Road Trip (USA, SLUS-01394), or its .bin is missing. $badDisc"
}
if ($LASTEXITCODE -ne 0) { Fail "the build stopped (see the messages above)" }

# --- tidy play folder -----------------------------------------------------
# Only what the game needs, away from build-release's clutter. Rerunning keeps
# the player's settings there.
Step "Play folder"
Progress 0.97 "Copying the game into its folder"
& powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot "make_play_folder.ps1") -Dest $Play
if ($LASTEXITCODE -ne 0) { Fail "could not make the HootersRoadTrip play folder" }

if ($Prepare) {   # the launcher starts the game itself (recomplauncher.json "start")
    if (-not (Test-Path (Join-Path $Play "HootersRoadTrip_Recompiled.exe"))) { Fail "HootersRoadTrip_Recompiled.exe not found in the HootersRoadTrip play folder" }
    [IO.File]::WriteAllText($Stamp, $want)
    Progress 1 "Hooters Road Trip is built"
    exit 0
}

# --- shortcuts to the game ------------------------------------------------
# The exe finds its disc (disc.cfg) and game.toml beside itself. The shortcut
# adds where memory cards live: %APPDATA%\hooters-road-trip-recomp (standard
# 128 KB .mcd images that emulators can read), the same as HootersRoadTrip.ps1.
Step "Shortcuts"
$exe = Get-ChildItem -Path $Play -Filter "*_Recompiled.exe" -File | Select-Object -First 1
if (-not $exe) { Fail "HootersRoadTrip_Recompiled.exe not found in the HootersRoadTrip play folder" }
$cards = Join-Path $env:APPDATA "hooters-road-trip-recomp"
New-Item -ItemType Directory -Force $cards | Out-Null
function New-GameShortcut([string]$lnkPath) {
    # Shell.Application, not WScript.Shell: that one fails on letters outside the
    # PC's own code page. It fills in an existing (here empty) .lnk file.
    [IO.File]::WriteAllBytes($lnkPath, [byte[]]@())
    $dir = (New-Object -ComObject Shell.Application).NameSpace([string](Split-Path -Parent $lnkPath))
    $l = $dir.ParseName([string](Split-Path -Leaf $lnkPath)).GetLink
    $l.Path = $exe.FullName
    $l.Arguments = "--memcard-dir `"$cards`""
    $l.WorkingDirectory = $exe.DirectoryName
    $l.SetIconLocation($exe.FullName, 0)
    $l.Description = "Hooters Road Trip Recompiled"
    $l.Save($lnkPath)
    Write-Host "  $lnkPath"
}
New-GameShortcut (Join-Path $Root "Hooters Road Trip.lnk")
if (-not $NoPause) {
    $ans = Read-Host "  Add a Hooters Road Trip shortcut to your desktop too? [Y/n]"
    if ($ans -notmatch '^\s*[nN]') {
        New-GameShortcut (Join-Path ([Environment]::GetFolderPath("Desktop")) "Hooters Road Trip.lnk")
    }
}

Write-Host ""
Write-Host "Hooters Road Trip is built. Start it with the 'Hooters Road Trip' shortcut" -ForegroundColor Green
Write-Host "Your memory cards are in $cards." -ForegroundColor Green
if (-not $NoPause) { Read-Host "Press Enter to close" | Out-Null }
