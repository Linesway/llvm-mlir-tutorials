# Dot-source this file to put the MLIR tools on the PATH for this session:
#
#     . .\setup.ps1
#
# It looks for the conda environment named "mlir" that the tutorial's Setup
# section creates. Set $env:MLIR_PREFIX first if yours is somewhere else.
#
# To use an MLIR that you built from source instead, set $env:MLIR_BUILD to
# its build folder first, and run .\build.ps1 again to rebuild sat-opt with it.

$MlirBin = $null
$MlirCMake = $null      # the folder that holds the mlir and llvm CMake packages
$MlirPrefixPath = $null # where CMake should look for zlib and the other libraries

if ($env:MLIR_BUILD) {
    # A build of MLIR from source: the folder passed to CMake as -B.
    if (-not (Test-Path "$env:MLIR_BUILD\bin\mlir-opt.exe")) {
        Write-Host "`$env:MLIR_BUILD is set, but $env:MLIR_BUILD\bin\mlir-opt.exe does not exist." -ForegroundColor Red
        return
    }
    $MlirBin = "$env:MLIR_BUILD\bin"
    $MlirCMake = "$env:MLIR_BUILD\lib\cmake"
} else {
    $candidates = @(
        $env:MLIR_PREFIX,
        "$env:APPDATA\mamba\envs\mlir",
        "$env:USERPROFILE\micromamba\envs\mlir",
        "$env:LOCALAPPDATA\mamba\envs\mlir",
        "$env:USERPROFILE\miniforge3\envs\mlir",
        "$env:USERPROFILE\miniconda3\envs\mlir"
    ) | Where-Object { $_ }

    foreach ($c in $candidates) {
        if (Test-Path "$c\Library\bin\mlir-opt.exe") {
            $MlirBin = "$c\Library\bin"
            $MlirCMake = "$c\Library\lib\cmake"
            $MlirPrefixPath = "$c\Library"
            break
        }
    }

    if (-not $MlirBin) {
        Write-Host "Could not find the 'mlir' environment. Create it with:" -ForegroundColor Red
        Write-Host "    micromamba create -n mlir -c conda-forge mlir=21.1.8 zlib libxml2-devel"
        Write-Host "or set `$env:MLIR_PREFIX to the environment's folder,"
        Write-Host "or set `$env:MLIR_BUILD to the build folder of an MLIR built from source."
        return
    }
}

# Put the chosen tools first on the PATH.
$env:PATH = "$MlirBin;" + (($env:PATH -split ';' | Where-Object { $_ -and $_ -ne $MlirBin }) -join ';')

# Put sat-opt on the PATH too, once build.ps1 has made it (section 8 onward).
$SatBin = "$PSScriptRoot\sat\build"
if (($env:PATH -split ';') -notcontains $SatBin) { $env:PATH = "$SatBin;$env:PATH" }

# On a system set to UTF-8, Windows PowerShell puts a byte-order mark in front
# of text that it pipes into a program, and the MLIR tools reject it. This
# turns the mark off for this session, so that `mlir-opt ... | mlir-translate`
# works. The text is still UTF-8.
$OutputEncoding = New-Object System.Text.UTF8Encoding $false
try { [Console]::InputEncoding = New-Object System.Text.UTF8Encoding $false } catch { }

# Use clang from the PATH if it is there, and the installer's location if not.
$clang = if (Get-Command clang -ErrorAction SilentlyContinue) { "clang" } else { "C:\Program Files\LLVM\bin\clang.exe" }

# Lower a file all the way to LLVM IR: structured control flow to branches,
# every dialect to the llvm dialect, and then out of MLIR.
function mlir-to-ll {
    param([Parameter(Mandatory)][string]$File)
    mlir-opt $File --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts |
        mlir-translate --mlir-to-llvmir
}

# Run a file: lower it the same way, then let mlir-runner compile it in memory,
# call its @main, and print what @main returns.
function mlir-run {
    param([Parameter(Mandatory)][string]$File, [string]$Result = "i32")
    mlir-opt $File --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts |
        mlir-runner -e main "--entry-point-result=$Result"
}

if (-not $SetupQuiet) {
    Write-Host "MLIR tools from $MlirBin"
    Write-Host (mlir-opt --version | Select-String "LLVM version").Line.Trim()
}
