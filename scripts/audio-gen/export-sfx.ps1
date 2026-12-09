# Encodes the generated sound effects to AAC .m4a in Assets/audio/sfx/<category>
# (Git LFS) and writes Assets/audio/sfx/manifest.json. Windows only: the encoder
# is Windows' built-in Media Foundation (through mf_transcode.ps1). Run
# sfx_qa.py first so the manifest carries each take's QA score.
#
#   .\scripts\audio-gen\export-sfx.ps1                       # from .audio-out\sfx
#   .\scripts\audio-gen\export-sfx.ps1 -From D:\some\sfx     # another output folder
#   .\scripts\audio-gen\export-sfx.ps1 -Partial              # only the takes present; keeps the rest
#
# Without -Partial the source must hold every take of the catalog, or nothing is
# written (a fresh clone has no .audio-out and would otherwise empty the set).

param(
    [string] $From = $(if ($env:NOIRPX_AUDIO_OUT) { Join-Path $env:NOIRPX_AUDIO_OUT "sfx" } else { Join-Path $PSScriptRoot "..\..\.audio-out\sfx" }),
    [string] $To   = (Join-Path $PSScriptRoot "..\..\Assets\audio\sfx"),
    [int]    $Jobs = [Math]::Max(1, [Math]::Min(8, [int][Math]::Floor([Environment]::ProcessorCount / 2))),   # takes encoded in parallel
    [switch] $Partial
)

$sa3Root = if ($env:STABLE_AUDIO_3_ROOT) { $env:STABLE_AUDIO_3_ROOT } else { Join-Path $env:LOCALAPPDATA "Noirpx\stable-audio-3" }
$python = Join-Path $sa3Root ".venv\Scripts\python.exe"   # has numpy and soundfile
if (-not (Test-Path $python)) {
    Write-Error "stable-audio-3 Python not found at $python. Run scripts\audio-gen\setup-sfx.ps1 or set STABLE_AUDIO_3_ROOT."
    exit 1
}
$extra = if ($Partial) { @("--partial") } else { @() }
& $python -I (Join-Path $PSScriptRoot "export_sfx.py") $From $To --jobs $Jobs @extra
exit $LASTEXITCODE
