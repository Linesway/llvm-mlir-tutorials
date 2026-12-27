# Print the LLVM IR for a C file (or an .ll file), with the noise filtered out.
#
#   .\ir.ps1 01_add.c            optimized IR (-O1)
#   .\ir.ps1 01_add.c -O 0       unoptimized IR
#   .\ir.ps1 01_add.c -Raw       everything Clang prints, unfiltered
#
# The filter drops lines and keywords that matter to the code generator but not
# to a first reading: target description, function attributes, metadata.

param(
    [Parameter(Mandatory)][string]$File,
    [string]$O = "1",
    [switch]$Raw
)

# Use clang from the PATH if it is there, and the installer's location if not.
$clang = if (Get-Command clang -ErrorAction SilentlyContinue) { "clang" } else { "C:\Program Files\LLVM\bin\clang.exe" }
$out = & $clang -S -emit-llvm "-O$O" -fno-discard-value-names -Wno-override-module `
    -Xclang -disable-O0-optnone $File -o -

if ($Raw) {
    $out
    return
}

$dropLine = '^(attributes |!|; ModuleID|source_filename|target |; Function Attrs|\$|declare .*@llvm\.lifetime)'
$dropWord = ' dso_local| noundef| local_unnamed_addr| #\d+|, ![a-z.]+ !\d+| nocapture| captures\(none\)'

$text = ($out | Where-Object { $_ -notmatch $dropLine } |
    ForEach-Object { $_ -replace $dropWord, '' }) -join "`n"

# Collapse runs of blank lines left behind by the filter.
($text -replace "(\r?\n){3,}", "`n`n").Trim()
