# Encodes the generated music to AAC .m4a in Assets/audio/music (Git LFS)
# and writes Assets/audio/music/manifest.json. Windows only: the encoder is
# Windows' built-in Media Foundation (through mf_transcode.ps1).
#
#   .\scripts\audio-gen\export-music.ps1                       # from .audio-out\music
#   .\scripts\audio-gen\export-music.ps1 -From D:\some\music  # another output folder

param(
    [string] $From = $(if ($env:NOIRPX_AUDIO_OUT) { Join-Path $env:NOIRPX_AUDIO_OUT "music" } else { Join-Path $PSScriptRoot "..\..\.audio-out\music" }),
    [string] $To   = (Join-Path $PSScriptRoot "..\..\Assets\audio\music"),
    [int]    $Jobs = [Math]::Max(1, [Math]::Min(8, [int][Math]::Floor([Environment]::ProcessorCount / 2)))   # tracks encoded in parallel
)

$aceRoot = if ($env:ACE_STEP_ROOT) { $env:ACE_STEP_ROOT } else { Join-Path $env:LOCALAPPDATA "Noirpx\ACE-Step-1.5" }
$python = Join-Path $aceRoot ".venv\Scripts\python.exe"   # has numpy and soundfile
if (-not (Test-Path $python)) {
    Write-Error "ACE-Step Python not found at $python. Run scripts\audio-gen\setup-ace.ps1 or set ACE_STEP_ROOT."
    exit 1
}
& $python -I (Join-Path $PSScriptRoot "export_music.py") $From $To --jobs $Jobs
exit $LASTEXITCODE
