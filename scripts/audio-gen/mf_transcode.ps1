# Transcode one audio file with Windows' built-in Media Foundation encoders.
# Windows PowerShell 5.1 only (WinRT projection). Usage:
#   powershell.exe -File mf_transcode.ps1 <in> <out> m4a|wav [bitrate] [sample rate]
param([string]$In, [string]$Out, [string]$Kind = "m4a", [int]$Bitrate = 192000, [int]$SampleRate = 48000)
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$ext = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 }
function Await($op, [Type]$t) {
    $m = ($ext | Where-Object { $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0].MakeGenericMethod($t)
    $task = $m.Invoke($null, @($op)); $task.Wait(-1) | Out-Null; $task.Result
}
function AwaitProgress($op) {
    $m = ($ext | Where-Object { $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncActionWithProgress`1' })[0].MakeGenericMethod([double])
    $task = $m.Invoke($null, @($op)); $task.Wait(-1) | Out-Null
}
[Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime] | Out-Null
[Windows.Media.Transcoding.MediaTranscoder, Windows.Media.Transcoding, ContentType = WindowsRuntime] | Out-Null
[Windows.Media.MediaProperties.MediaEncodingProfile, Windows.Media.MediaProperties, ContentType = WindowsRuntime] | Out-Null

$src = Await ([Windows.Storage.StorageFile]::GetFileFromPathAsync((Resolve-Path $In).Path)) ([Windows.Storage.StorageFile])
$dir = Split-Path ([IO.Path]::GetFullPath($Out))
New-Item -ItemType Directory -Force $dir | Out-Null
$folder = Await ([Windows.Storage.StorageFolder]::GetFolderFromPathAsync($dir)) ([Windows.Storage.StorageFolder])
$dst = Await ($folder.CreateFileAsync((Split-Path $Out -Leaf), [Windows.Storage.CreationCollisionOption]::ReplaceExisting)) ([Windows.Storage.StorageFile])

if ($Kind -eq "m4a") {
    $profile = [Windows.Media.MediaProperties.MediaEncodingProfile]::CreateM4a([Windows.Media.MediaProperties.AudioEncodingQuality]::High)
    $profile.Audio.SampleRate = $SampleRate; $profile.Audio.ChannelCount = 2; $profile.Audio.Bitrate = $Bitrate
} else {
    $profile = [Windows.Media.MediaProperties.MediaEncodingProfile]::CreateWav([Windows.Media.MediaProperties.AudioEncodingQuality]::High)
    $profile.Audio.SampleRate = $SampleRate; $profile.Audio.ChannelCount = 2; $profile.Audio.BitsPerSample = 16
}
$tc = New-Object Windows.Media.Transcoding.MediaTranscoder
$prep = Await ($tc.PrepareFileTranscodeAsync($src, $dst, $profile)) ([Windows.Media.Transcoding.PrepareTranscodeResult])
if (-not $prep.CanTranscode) { throw "Cannot transcode: $($prep.FailureReason)" }
AwaitProgress ($prep.TranscodeAsync())
"ok $Out"
