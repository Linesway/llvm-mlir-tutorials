# Lower sat_check.mlir to LLVM IR, link it with sat_check.c, and run the
# result, which tries every pair of 8-bit inputs.
#
#     . .\setup.ps1
#     .\sat_check.ps1

if (-not (Get-Command sat-opt -ErrorAction SilentlyContinue)) {
    Write-Host "sat-opt was not found. Run . .\setup.ps1 and .\build.ps1 first." -ForegroundColor Red
    return
}

Push-Location $PSScriptRoot
try {
    # Start clean, so that a failed step cannot leave an old result behind.
    Remove-Item sat_check.ll, sat_check.exe -ErrorAction SilentlyContinue

    # sat -> arith (your pass), arith -> llvm dialect, llvm dialect -> LLVM IR.
    sat-opt sat_check.mlir --lower-sat -o sat_check.arith.mlir
    if ($LASTEXITCODE -ne 0) { Write-Host "sat-opt failed." -ForegroundColor Red; return }
    mlir-opt sat_check.arith.mlir --convert-to-llvm --reconcile-unrealized-casts -o sat_check.llvm.mlir
    if ($LASTEXITCODE -ne 0) { Write-Host "mlir-opt failed." -ForegroundColor Red; return }
    mlir-translate --mlir-to-llvmir sat_check.llvm.mlir -o sat_check.ll
    if ($LASTEXITCODE -ne 0) { Write-Host "mlir-translate failed." -ForegroundColor Red; return }

    # Link the lowered function with the C program that tests it, and run it.
    & $clang -Wno-override-module sat_check.c sat_check.ll -o sat_check.exe
    if ($LASTEXITCODE -ne 0) { Write-Host "clang failed." -ForegroundColor Red; return }
    .\sat_check.exe
} finally {
    Remove-Item sat_check.arith.mlir, sat_check.llvm.mlir -ErrorAction SilentlyContinue
    Pop-Location
}
