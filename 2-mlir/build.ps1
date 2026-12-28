# Build sat-opt, the copy of mlir-opt that knows the `sat` dialect.
#
#     .\build.ps1          configure (the first time) and build
#     .\build.ps1 -Clean   delete the build folder first
#
# Needs Visual Studio 2022 or its Build Tools with the C++ workload, CMake and
# Ninja. The result is sat\build\sat-opt.exe.

param([switch]$Clean)

$SetupQuiet = $true
. "$PSScriptRoot\setup.ps1"
if (-not $MlirBin) { exit 1 }

# Load the Visual Studio compiler into this session.
if (-not (Get-Command cl -ErrorAction SilentlyContinue)) {
    $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
    if (-not (Test-Path $vswhere)) { throw "Visual Studio was not found. Install the Build Tools for Visual Studio with the C++ workload." }
    $vs = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if (-not $vs) { throw "Visual Studio is installed without the C++ tools. Add the 'Desktop development with C++' workload." }
    $env:PATH = "$(Split-Path $vswhere);$env:PATH"
    Import-Module "$vs\Common7\Tools\Microsoft.VisualStudio.DevShell.dll"
    Enter-VsDevShell -VsInstallPath $vs -SkipAutomaticLocation -DevCmdArguments "-arch=x64 -host_arch=x64" | Out-Null
}

$src = "$PSScriptRoot\sat"
$build = "$src\build"
if ($Clean -and (Test-Path $build)) { Remove-Item -Recurse -Force $build }

# If the build folder was configured for a different MLIR, start over.
$mlirDir = ("$MlirCMake\mlir" -replace '\\', '/')
if (Test-Path "$build\CMakeCache.txt") {
    $cached = (Select-String -Path "$build\CMakeCache.txt" -Pattern '^MLIR_DIR:\w+=(.*)$').Matches.Groups[1].Value
    if (($cached -replace '\\', '/') -ne $mlirDir) {
        Write-Host "The MLIR in use has changed. Rebuilding sat-opt from scratch."
        Remove-Item -Recurse -Force $build
    }
}

if (-not (Test-Path "$build\build.ninja")) {
    cmake -G Ninja -S $src -B $build `
        -DCMAKE_BUILD_TYPE=Release `
        -DCMAKE_C_COMPILER=cl -DCMAKE_CXX_COMPILER=cl `
        "-DCMAKE_PREFIX_PATH=$MlirPrefixPath" `
        "-DMLIR_DIR=$MlirCMake\mlir" `
        "-DLLVM_DIR=$MlirCMake\llvm"
    if ($LASTEXITCODE -ne 0) { throw "CMake configuration failed." }
}

cmake --build $build
if ($LASTEXITCODE -ne 0) { throw "The build failed." }

Write-Host ""
Write-Host "Built $build\sat-opt.exe"
