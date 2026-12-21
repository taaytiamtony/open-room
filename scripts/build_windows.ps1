param(
    [string]$BuildType = "Release",
    [string]$Version = "1.0.0"
)

$ErrorActionPreference = "Stop"

$RootDir = Split-Path -Parent $PSScriptRoot
$BuildDir = Join-Path $RootDir "build-win64"
$DistDir = Join-Path $RootDir "dist"
$StageDir = Join-Path $DistDir "OpenRoom-$Version-Windows-x64"
$ZipPath = Join-Path $DistDir "OpenRoom-$Version-Windows-x64.zip"

Write-Host "=== Open Room Windows x64 Builder ==="
Write-Host "Root      : $RootDir"
Write-Host "Build Dir : $BuildDir"
Write-Host "Output Zip: $ZipPath"

cmake -S $RootDir -B $BuildDir -A x64 -DCMAKE_BUILD_TYPE=$BuildType
cmake --build $BuildDir --config $BuildType --parallel

Write-Host "[Test] Running OpenRoomDSPTestsCpp..."
$TestExe = Join-Path $BuildDir "$BuildType\OpenRoomDSPTestsCpp.exe"
& $TestExe
if ($LASTEXITCODE -ne 0) { throw "OpenRoomDSPTestsCpp failed with exit code $LASTEXITCODE" }

Write-Host "[Package] Staging Windows portable archive..."
if (Test-Path $StageDir) { Remove-Item -Recurse -Force $StageDir }
if (Test-Path $ZipPath) { Remove-Item -Force $ZipPath }
New-Item -ItemType Directory -Force -Path $StageDir | Out-Null

$AppExe = Join-Path $BuildDir "$BuildType\OpenRoomDesktop.exe"
Copy-Item $AppExe (Join-Path $StageDir "OpenRoom.exe")
Copy-Item -Recurse (Join-Path $RootDir "CrossPlatform\ui") (Join-Path $StageDir "ui")
Copy-Item (Join-Path $RootDir "LICENSE") (Join-Path $StageDir "LICENSE.txt")
Copy-Item (Join-Path $RootDir "docs\CROSS_PLATFORM.md") (Join-Path $StageDir "README-WINDOWS.md")

Compress-Archive -Path "$StageDir\*" -DestinationPath $ZipPath -Force
Write-Host "=== WINDOWS BUILD COMPLETE ==="
Write-Host "Archive: $ZipPath"
