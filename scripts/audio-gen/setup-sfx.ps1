# One-time setup of Stable Audio 3 for generate_sfx.py (Windows, NVIDIA GPU).
#
# Clones Stability AI's stable-audio-3 at the commit the generator was tested with
# into -Root (default: $env:STABLE_AUDIO_3_ROOT, else %LOCALAPPDATA%\Noirpx\stable-audio-3)
# and builds its Python environment with uv. On Windows `uv sync` alone would install
# CPU-only torch, so the CUDA build is installed first. The Medium weights and the
# SAME-L autoencoder download into the Hugging Face cache on the first generation;
# they are gated: accept the licence on
# https://huggingface.co/stabilityai/stable-audio-3-medium (and on
# https://huggingface.co/stabilityai/SAME-L if asked), and log in once
# (`hf auth login`).
#
# Needs git and uv on PATH (uv: https://docs.astral.sh/uv/, e.g.
# `winget install astral-sh.uv`). An existing checkout at -Root is reused; it is only
# re-synced, never reset. If Root is not the default, set STABLE_AUDIO_3_ROOT to it
# (the script prints the command) so generate-sfx.ps1 finds it.

param(
    [string] $Root   = $(if ($env:STABLE_AUDIO_3_ROOT) { $env:STABLE_AUDIO_3_ROOT } else { Join-Path $env:LOCALAPPDATA "Noirpx\stable-audio-3" }),
    [string] $Commit = "4007b6f",   # stable-audio-3 commit the generator was tested with
    [string] $Cuda   = "cu126"      # PyTorch CUDA build (torch 2.7.1 has cu118, cu126, cu128)
)

$ErrorActionPreference = "Stop"
$repo = "https://github.com/Stability-AI/stable-audio-3"

foreach ($tool in "git", "uv") {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        Write-Error "$tool not found on PATH. Install it first (see the header of this script)."
        exit 1
    }
}

if (Test-Path (Join-Path $Root ".git")) {
    $head = (git -C $Root rev-parse --short HEAD).Trim()
    Write-Host "Using existing stable-audio-3 checkout at $Root (commit $head)" -ForegroundColor Cyan
    if (-not $head.StartsWith($Commit)) {
        Write-Warning "Expected commit $Commit; the generator may not match this version."
    }
} else {
    Write-Host "Cloning $repo into $Root ..." -ForegroundColor Cyan
    New-Item -ItemType Directory -Force (Split-Path $Root) | Out-Null
    git clone $repo $Root
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    git -C $Root checkout --quiet $Commit
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

$python = Join-Path $Root ".venv\Scripts\python.exe"
Push-Location $Root
try {
    if (-not (Test-Path $python)) {
        uv venv --python 3.12 .venv
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    }
    Write-Host "Installing CUDA torch ($Cuda) ..." -ForegroundColor Cyan
    uv pip install --python $python torch==2.7.1 torchaudio==2.7.1 --index-url "https://download.pytorch.org/whl/$Cuda"
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    Write-Host "Installing the rest (uv sync) ..." -ForegroundColor Cyan
    $env:UV_PYTHON = $python
    uv sync --inexact --no-install-package torch --no-install-package torchaudio
    $code = $LASTEXITCODE
} finally {
    Remove-Item Env:UV_PYTHON -ErrorAction SilentlyContinue
    Pop-Location
}
if ($code -ne 0) { exit $code }
& $python -c "import torch, soundfile, stable_audio_3; print('torch', torch.__version__, '| CUDA:', torch.cuda.is_available())"

$default = Join-Path $env:LOCALAPPDATA "Noirpx\stable-audio-3"
if ((Resolve-Path $Root).Path -ne $default -and $env:STABLE_AUDIO_3_ROOT -ne $Root) {
    Write-Host "Root is not the default; make it permanent with:" -ForegroundColor Yellow
    Write-Host "  [Environment]::SetEnvironmentVariable('STABLE_AUDIO_3_ROOT', '$Root', 'User')"
}
