# Launch the recompiled game. Extra arguments pass through to the runtime
# (e.g. --no-launcher, --renderer software, --headless).
#
#   HRT_DISC      disc image (.cue) to stream from; default: the one scripts\setup.ps1 recorded
#   BUILD_DIR     build directory (default build-release)
$ErrorActionPreference = "Stop"
$Root = $PSScriptRoot
$BuildDir = if ($env:BUILD_DIR) { $env:BUILD_DIR } else { Join-Path $Root "build-release" }
$exe = Get-ChildItem -Path $BuildDir -Filter "*_Recompiled.exe" -File -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $exe) { Write-Error "No build found in $BuildDir. Run scripts\setup.ps1 <your .cue> first."; exit 1 }

$disc = $env:HRT_DISC
if (-not $disc) {
    $cfg = Join-Path $exe.DirectoryName "disc.cfg"
    if (Test-Path $cfg) { $disc = (Get-Content $cfg -TotalCount 1).Trim() }
}
$argv = @("--game", (Join-Path $exe.DirectoryName "game.toml"))
if ($disc) { $argv += @("--disc", $disc) }
& $exe.FullName @argv @args
exit $LASTEXITCODE
