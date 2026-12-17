# One-command setup: build the recompiler, extract and verify the game's
# executables from YOUR disc image, recompile them, and build the game.
#
#   powershell -ExecutionPolicy Bypass -File scripts\setup.ps1 "C:\path\Hooters - Road Trip (USA).cue"
#
# The disc image is a .cue (with its .bin beside it) or a .chd.
# Exit codes: 0 built, 1 failed, 3 the disc image is missing, damaged or not
# the known release (scripts\install.ps1 asks for another one).
#
# Environment:
#   PSXRECOMP_TOOLCHAIN_DIR  RetroPorting cmake-clang toolchain (default %USERPROFILE%\retcomm-toolchain)
#   PSXRECOMP_FRAMEWORK      use another psxrecomp tree instead of the psxrecomp/ submodule
#   JOBS                     build parallelism (default: one job per 4 GB of RAM, capped at cores)
#   HRT_SKIP_VERIFY=1        skip SHA-1 checks (other disc revisions; untested)
#   BUILD_DIR                build directory (default build-release; gitignored)
#   HRT_PROGRESS=1           print "progress <0-1> <text>" lines (RecompLauncher's setup step)
[CmdletBinding()]
param([Parameter(Mandatory = $true)][string]$Cue)

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
Set-Location $Root
# CMake writes long build commands to UTF-8 .bat files, and cmd reads those in the
# console's code page: without this the build fails in folders with accented letters.
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false } catch { }

# Known retail release: Hooters Road Trip (USA), SLUS-01394.
$KnownTrackSha1 = "6baf0e0ced8dc258122ea7fe87e375217c53c377"
$KnownExeSha1 = @{ "SLUS_013.94" = "8505d75a1987b815b7fdad5fe9370b3fcbaa6784" }

function Step([string]$m) { Write-Host "== $m ==" -ForegroundColor Cyan }
function Progress([double]$at, [string]$m) {
    if ($env:HRT_PROGRESS -eq "1") { [Console]::Out.WriteLine(("progress {0} {1}" -f $at.ToString([Globalization.CultureInfo]::InvariantCulture), $m)) }
}
function Fail([string]$m) { Write-Host "setup: $m" -ForegroundColor Red; exit 1 }
function FailDisc([string]$m) { Write-Host "setup: $m" -ForegroundColor Red; exit 3 }
function Run([string]$exe, [string[]]$argv) {
    & $exe @argv
    if ($LASTEXITCODE -ne 0) { Fail "$exe $($argv -join ' ') exited $LASTEXITCODE" }
}

# --- toolchain ------------------------------------------------------------
$tc = if ($env:PSXRECOMP_TOOLCHAIN_DIR) { $env:PSXRECOMP_TOOLCHAIN_DIR } else { "$env:USERPROFILE\retcomm-toolchain" }
if (-not (Test-Path "$tc\bin\cmake.exe")) {
    Fail "toolchain not found at $tc. Download cmake-clang-v1-windows-x64.zip from https://github.com/RetroPortingToolKit/RetroPorting-Toolchains/releases and unzip it there (or set PSXRECOMP_TOOLCHAIN_DIR)."
}
$env:PSXRECOMP_TOOLCHAIN_DIR = $tc; $env:RETCOMM_TOOLCHAIN_DIR = $tc
$gitBin = @("C:\Program Files\Git\cmd", "C:\Program Files\Git\bin") -join ";"
# Toolchain bin first: a foreign libstdc++ earlier on PATH breaks the tools
# (psxrecomp/docs/WINDOWS_TOOLCHAIN_TRAPS.md).
$env:Path = "$tc\bin;$tc\python;$gitBin;$env:Path"
$env:CC = "$tc\bin\clang.exe"; $env:CXX = "$tc\bin\clang++.exe"
$env:AR = "$tc\bin\llvm-ar.exe"; $env:RANLIB = "$tc\bin\llvm-ranlib.exe"
$env:RETCOMM_PYTHON = "$tc\python\python.exe"
$env:PYTHONHOME = $null; $env:PYTHONPATH = $null; $env:PYTHONNOUSERSITE = "1"
$env:ZLIB_ROOT = "$tc\deps"; $env:SDL3_DIR = "$tc\deps\lib\cmake\SDL3"
$Python = "$tc\python\python.exe"

$jobs = $env:JOBS
if (-not $jobs) {
    $gb = [math]::Floor((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
    $jobs = [math]::Max(1, [math]::Min([math]::Floor($gb / 4), [Environment]::ProcessorCount))
}
$env:CMAKE_BUILD_PARALLEL_LEVEL = "$jobs"
$BuildDir = if ($env:BUILD_DIR) { $env:BUILD_DIR } else { "build-release" }

# --- framework ------------------------------------------------------------
Step "Framework"
if ($env:PSXRECOMP_FRAMEWORK) {
    $Fw = (Resolve-Path $env:PSXRECOMP_FRAMEWORK).Path
    Write-Host "  using PSXRECOMP_FRAMEWORK=$Fw"
} else {
    $Fw = Join-Path $Root "psxrecomp"
    if (-not (Test-Path "$Fw\runtime\runtime.cmake") -or -not (Test-Path "$Root\recomp-ui\src")) {
        if (-not (Get-Command git -ErrorAction SilentlyContinue)) { Fail "git not found (install Git for Windows) and psxrecomp/ or recomp-ui/ is missing" }
        Write-Host "  fetching submodules"
        Run git @("-C", $Root, "submodule", "update", "--init", "--recursive")
    }
}
Progress 0.2 "Building the recompiler"
# The recompiler itself, as the framework's tools/ci/build_emitters.sh builds
# it, but without bash: players may not have Git, the toolchain's busybox bash
# cannot run that script, and Git's bash hands CMake /e/... paths when a folder
# name starts with "~".
$tcFwd = $tc.Replace("\", "/")
Run "$tc\bin\cmake.exe" @("-S", "$Fw\recompiler".Replace("\", "/"), "-B", "build-recompiler", "-G", "Ninja",
    "-DCMAKE_BUILD_TYPE=Release", "-DPSXRECOMP_STATIC_CLI=ON",
    "-DCMAKE_C_COMPILER=$tcFwd/bin/clang.exe", "-DCMAKE_CXX_COMPILER=$tcFwd/bin/clang++.exe")
Run "$tc\bin\cmake.exe" @("--build", "build-recompiler", "--target", "psxrecomp-game", "psxrecomp-bios", "-j$jobs")

# --- disc -----------------------------------------------------------------
Step "Disc"
Progress 0.3 "Checking your disc image"
if (-not (Test-Path -LiteralPath $Cue)) { FailDisc "disc image not found: $Cue" }
$CueAbs = (Resolve-Path -LiteralPath $Cue).Path
$skip = $env:HRT_SKIP_VERIFY -eq "1"
$extract = @("-I", (Join-Path $PSScriptRoot "extract_disc.py"), $CueAbs)
if ($CueAbs -match '\.chd$') {
    # A .chd is read through the libchdr the recompiler tree builds.
    Run "$tc\bin\cmake.exe" @("--build", (Join-Path $Root "build-recompiler"), "--target", "chdr", "-j", "$jobs")
    $extract += @("--framework", $Fw)
    $trackHash = { $h = & $Python @extract --track-sha1; if ($LASTEXITCODE -ne 0) { FailDisc "could not read $CueAbs" }; "$h".Trim() }
} else {
    $trackLine = Select-String -LiteralPath $CueAbs -Pattern 'FILE\s+"(.+)"' | Select-Object -First 1
    if (-not $trackLine) { FailDisc "no FILE line in $CueAbs" }
    $Bin = Join-Path (Split-Path -Parent $CueAbs) $trackLine.Matches[0].Groups[1].Value
    if (-not (Test-Path -LiteralPath $Bin)) { FailDisc "data track missing: $Bin" }
    $trackHash = { (Get-FileHash -LiteralPath $Bin -Algorithm SHA1).Hash.ToLower() }
}
if (-not $skip) {
    Write-Host "  hashing data track (SHA-1)..."
    $h = & $trackHash
    if ($h -ne $KnownTrackSha1) { FailDisc "data track SHA-1 $h is not the known USA retail release ($KnownTrackSha1). Set HRT_SKIP_VERIFY=1 to try anyway." }
    Write-Host "  data track OK"
}

Step "Extract executables"
$DiscDir = Join-Path $Root "disc"
$lines = & $Python @extract --out $DiscDir
if ($LASTEXITCODE -ne 0) { FailDisc "extract_disc.py failed" }
foreach ($l in $lines) {
    Write-Host "  $l"
    $parts = $l -split ' '
    if ($parts[0] -eq "boot") { continue }
    $want = $KnownExeSha1[$parts[0]]
    if ($skip) { continue }
    if (-not $want) { FailDisc "unexpected executable $($parts[0]) on disc; set HRT_SKIP_VERIFY=1 to continue" }
    if ($parts[1] -ne $want) { FailDisc "$($parts[0]) SHA-1 $($parts[1]) != $want" }
}

# --- recompile ------------------------------------------------------------
Step "Recompile (generate)"
Progress 0.35 "Recompiling the game code from your disc"
Run $Python @("$Fw\psxrecomp_cli.py", "generate", "--config", "game.toml", "--project-root", ".", "--disc", $CueAbs)

# --- build ----------------------------------------------------------------
Step "Build ($jobs jobs) -> $BuildDir"
Progress 0.45 "Building the game (the longest part)"
$rebuild = @("$Fw\psxrecomp_cli.py", "rebuild", "--config", "game.toml", "--project-root", ".", "--build-dir", $BuildDir, "--no-pgo")
if ($env:PSXRECOMP_FRAMEWORK) { $rebuild += @("--cmake-extra", "-DPSXRECOMP_ROOT=$Fw") }
Run $Python $rebuild

# --- remember the disc so the game streams levels / XA / STR from it -----
$exe = Get-ChildItem -Path $BuildDir -Filter "*_Recompiled.exe" -File | Select-Object -First 1
if (-not $exe) { Fail "built executable not found in $BuildDir" }
[IO.File]::WriteAllText((Join-Path $exe.DirectoryName "disc.cfg"), $CueAbs + "`n")
[IO.File]::WriteAllText((Join-Path $Root "disc.cfg"), $CueAbs + "`n")

$left = Get-Process -Name cc1, cc1plus, clang, "clang++", ninja, cmake -ErrorAction SilentlyContinue
if ($left) { Write-Warning "compiler processes still running: $(($left | ForEach-Object { "$($_.Name)#$($_.Id)" }) -join ', ')" }

Step "Done"
Write-Host "  game: $($exe.FullName)"
Write-Host "  play: .\HootersRoadTrip.ps1"
