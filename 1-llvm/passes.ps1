# Show what each optimization pass does to one function.
#
#   .\passes.ps1 02_locals.c poly
#
# Clang runs its -O1 pipeline and prints the function after every pass that
# changed it. This script keeps the passes that work on LLVM IR, stops where
# code generation begins, and skips a pass whose only change was to something
# the filter hides (attributes, metadata).

param(
    [Parameter(Mandatory)][string]$File,
    [Parameter(Mandatory)][string]$Function
)

# Use clang from the PATH if it is there, and the installer's location if not.
$clang = if (Get-Command clang -ErrorAction SilentlyContinue) { "clang" } else { "C:\Program Files\LLVM\bin\clang.exe" }
$dropWord = ' dso_local| noundef| local_unnamed_addr| #\d+|, ![a-z.]+ !\d+'

# The dumps go to the error stream, so merge it in and turn each record back
# into plain text.
$ErrorActionPreference = "Continue"
$lines = & $clang -c -O1 -fno-discard-value-names -Wno-override-module `
    -mllvm -print-changed=quiet -mllvm "-filter-print-funcs=$Function" `
    $File -o NUL 2>&1 | ForEach-Object { "$_" }

$header = $null
$body = @()
$previous = ""

function Show-Block {
    if ($null -eq $script:header) { return }
    $text = ($script:body -join "`n").Trim()
    if ($text -ne $script:previous) {
        $script:header
        $text
        ""
    }
    $script:previous = $text
}

foreach ($line in $lines) {
    if ($line -match '^\*\*\* IR Dump After (.+) on ') {
        Show-Block
        if ($Matches[1] -match 'Instruction Selection') { $header = $null; break }
        $header = "--- after $($Matches[1]) ---"
        $body = @()
    }
    elseif ($null -ne $header -and $line -notmatch '^; Function Attrs|RemoteException') {
        $body += ($line -replace $dropWord, '')
    }
}
Show-Block
