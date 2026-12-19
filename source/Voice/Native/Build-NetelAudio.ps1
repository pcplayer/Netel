param([string]$Ucrt = "$PSScriptRoot/../../../build/VoiceDeps/ucrt64",
      [string]$Output = "$PSScriptRoot/../../../build/NetelWin64")
$ErrorActionPreference = 'Stop'
$Ucrt = (Resolve-Path -LiteralPath $Ucrt).Path
$Output = (New-Item -Force -ItemType Directory -Path $Output).FullName
$bin = Join-Path $Ucrt 'bin'
$original = $env:Path
try {
    $env:Path = "$bin;$original"
    & "$bin/g++.exe" -O2 -std=c++17 -shared -DWEBRTC_LIBRARY_IMPL -DWEBRTC_WIN -DNOMINMAX `
        -D__STDC_FORMAT_MACROS=1 -D_USE_MATH_DEFINES "-I$Ucrt/include/webrtc-audio-processing-1" `
        "$PSScriptRoot/NetelAudio.cpp" "-L$Ucrt/lib" -lwebrtc-audio-processing-1 -o "$Output/NetelAudio.dll"
    if ($LASTEXITCODE) { throw 'NetelAudio build failed' }
} finally { $env:Path = $original }
foreach ($dll in 'libwebrtc-audio-processing-1-3.dll','libstdc++-6.dll','libgcc_s_seh-1.dll','libwinpthread-1.dll') {
    Copy-Item -LiteralPath "$bin/$dll" -Destination $Output
}
Copy-Item "$Ucrt/share/licenses/webrtc-audio-processing-1/COPYING" "$Output/WebRTC-APM-LICENSE.txt"
Copy-Item "$Ucrt/share/licenses/libgcc/COPYING.RUNTIME" "$Output/GCC-Runtime-Exception.txt"
Copy-Item "$Ucrt/share/licenses/libgcc/COPYING3" "$Output/GCC-GPL3.txt"
Copy-Item "$Ucrt/share/licenses/libwinpthread/COPYING" "$Output/Winpthreads-LICENSE.txt"
Copy-Item "$bin/libopus-0.dll" "$Output/opus.dll"
Copy-Item "$Ucrt/share/licenses/opus/COPYING" "$Output/Opus-LICENSE.txt"
