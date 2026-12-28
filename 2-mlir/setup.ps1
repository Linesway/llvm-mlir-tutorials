# Dot-source this file to put the MLIR tools on the PATH for this session:
#
#     . .\setup.ps1
#
# It looks for the conda environment named "mlir" that the tutorial's Setup
# section creates. Set $env:MLIR_PREFIX first if yours is somewhere else.

$candidates = @(
    $env:MLIR_PREFIX,
    "$env:APPDATA\mamba\envs\mlir",
    "$env:USERPROFILE\micromamba\envs\mlir",
    "$env:LOCALAPPDATA\mamba\envs\mlir",
    "$env:USERPROFILE\miniforge3\envs\mlir",
    "$env:USERPROFILE\miniconda3\envs\mlir"
) | Where-Object { $_ }

$MlirPrefix = $null
foreach ($c in $candidates) {
    if (Test-Path "$c\Library\bin\mlir-opt.exe") { $MlirPrefix = $c; break }
}

if (-not $MlirPrefix) {
    Write-Host "Could not find the 'mlir' environment. Create it with:" -ForegroundColor Red
    Write-Host "    micromamba create -n mlir -c conda-forge mlir=21.1.8"
    Write-Host "or set `$env:MLIR_PREFIX to the environment's folder."
    return
}

$MlirBin = "$MlirPrefix\Library\bin"
if (($env:PATH -split ';') -notcontains $MlirBin) { $env:PATH = "$MlirBin;$env:PATH" }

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
