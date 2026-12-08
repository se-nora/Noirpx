# Runs generate_music_ace.py with ACE-Step's own Python environment.
# ACE-Step lives outside the repo: $env:ACE_STEP_ROOT, default
# %LOCALAPPDATA%\Noirpx\ACE-Step-1.5 (install it with setup-ace.ps1).
# All arguments are passed through unchanged, e.g.:
#   .\scripts\audio-gen\generate-music-ace.ps1 --prompt "mystical mines ambient" --seconds 60 --loop --output out\mines.wav
#   .\scripts\audio-gen\generate-music-ace.ps1 --jobs out\jobs.jsonl
#   .\scripts\audio-gen\generate-music-ace.ps1 --help

$aceRoot = if ($env:ACE_STEP_ROOT) { $env:ACE_STEP_ROOT } else { Join-Path $env:LOCALAPPDATA "Noirpx\ACE-Step-1.5" }
$python = Join-Path $aceRoot ".venv\Scripts\python.exe"
$script = Join-Path $PSScriptRoot "generate_music_ace.py"

if (-not (Test-Path $python)) {
    Write-Error "ACE-Step Python not found at $python. Run scripts\audio-gen\setup-ace.ps1 or set ACE_STEP_ROOT."
    exit 1
}

$env:ACE_STEP_ROOT = $aceRoot
# ACE-Step prints non-ASCII characters; avoid UnicodeEncodeError in the Windows console
$env:PYTHONIOENCODING = "utf-8"

& $python $script @args
exit $LASTEXITCODE
