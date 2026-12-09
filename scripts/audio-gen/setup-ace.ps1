# One-time setup of ACE-Step 1.5 for scripts\audio-gen (Windows, NVIDIA GPU).
#
# Clones ACE-Step at the commit these scripts were tested with into -AceRoot
# (default: $env:ACE_STEP_ROOT, else %LOCALAPPDATA%\Noirpx\ACE-Step-1.5) and
# builds its Python environment with uv (`uv sync`). Model weights (~10 GB)
# download into <AceRoot>\checkpoints on the first generation.
#
# Needs git and uv on PATH (uv: https://docs.astral.sh/uv/, e.g.
# `winget install astral-sh.uv`). An existing checkout at -AceRoot is reused;
# it is only re-synced, never reset.
#
# If AceRoot is not the default, set ACE_STEP_ROOT to it (the script prints
# the command) so the generator finds it.

param(
    [string] $AceRoot = $(if ($env:ACE_STEP_ROOT) { $env:ACE_STEP_ROOT } else { Join-Path $env:LOCALAPPDATA "Noirpx\ACE-Step-1.5" }),
    [string] $Commit  = "ca1e85f"   # ACE-Step-1.5 commit the generator was tested with
)

$ErrorActionPreference = "Stop"
$repo = "https://github.com/ACE-Step/ACE-Step-1.5"

foreach ($tool in "git", "uv") {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        Write-Error "$tool not found on PATH. Install it first (see the header of this script)."
        exit 1
    }
}

if (Test-Path (Join-Path $AceRoot ".git")) {
    $head = (git -C $AceRoot rev-parse --short HEAD).Trim()
    Write-Host "Using existing ACE-Step checkout at $AceRoot (commit $head)" -ForegroundColor Cyan
    if (-not $head.StartsWith($Commit)) {
        Write-Warning "Expected commit $Commit; the scripts may not match this version."
    }
} else {
    Write-Host "Cloning $repo into $AceRoot ..." -ForegroundColor Cyan
    New-Item -ItemType Directory -Force (Split-Path $AceRoot) | Out-Null
    git clone $repo $AceRoot
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    git -C $AceRoot checkout --quiet $Commit
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

Write-Host "Building the Python environment (uv sync) ..." -ForegroundColor Cyan
Push-Location $AceRoot
try { uv sync; $code = $LASTEXITCODE } finally { Pop-Location }
if ($code -ne 0) { exit $code }

$python = Join-Path $AceRoot ".venv\Scripts\python.exe"
& $python -c "import torch, soundfile; print('torch', torch.__version__, '| CUDA:', torch.cuda.is_available())"

$default = Join-Path $env:LOCALAPPDATA "Noirpx\ACE-Step-1.5"
if ((Resolve-Path $AceRoot).Path -ne $default -and $env:ACE_STEP_ROOT -ne $AceRoot) {
    Write-Host "AceRoot is not the default; make it permanent with:" -ForegroundColor Yellow
    Write-Host "  [Environment]::SetEnvironmentVariable('ACE_STEP_ROOT', '$AceRoot', 'User')"
}
Write-Host "ACE-Step ready. Next: .\scripts\generate-music-bgm.ps1 -DryRun" -ForegroundColor Green
