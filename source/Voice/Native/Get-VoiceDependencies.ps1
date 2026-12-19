# 只在项目构建目录解包，避免修改全局工具链。
$ErrorActionPreference = 'Stop'
$cache = (New-Item -ItemType Directory -Force "$PSScriptRoot/../../../build/VoiceDeps").FullName
foreach ($line in Get-Content -LiteralPath "$PSScriptRoot/Packages.txt") {
    if ($line -notmatch '^(mingw-w64-ucrt-x86_64-[A-Za-z0-9.+_-]+\.pkg\.tar\.zst) ([0-9a-f]{64})$') {
        throw "Unexpected package entry: $line"
    }
    $name = $Matches[1]
    $hash = $Matches[2]
    $file = Join-Path $cache $name
    if (!(Test-Path -LiteralPath $file)) {
        Invoke-WebRequest -Uri "https://repo.msys2.org/mingw/ucrt64/$name" -OutFile $file
    }
    if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $hash) {
        throw "SHA-256 mismatch: $name"
    }
    & tar.exe -xf $file -C $cache ucrt64
    if ($LASTEXITCODE) { throw "Unable to extract $name" }
}
