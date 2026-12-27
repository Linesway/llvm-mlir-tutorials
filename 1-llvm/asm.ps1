# Print the x86-64 assembly for a C file (or an .ll file), in Intel syntax,
# without the assembler directives and debug records.
#
#   .\asm.ps1 01_add.c
#
# This is Windows, so the first two integer arguments arrive in ecx and edx,
# not in edi and esi as on Linux.

param([Parameter(Mandatory)][string]$File)

# Use clang from the PATH if it is there, and the installer's location if not.
$clang = if (Get-Command clang -ErrorAction SilentlyContinue) { "clang" } else { "C:\Program Files\LLVM\bin\clang.exe" }
$out = & $clang -S -O1 -masm=intel -Wno-override-module $File -o -

foreach ($line in $out) {
    if ($line -match 'Debug section magic') { break }
    if ($line -match '^\s*\.|^@feat|^\s*$|^\s*# kill') { if ($line -notmatch '^\.L') { continue } }
    $line
}
