# Short names for the three commands the tutorial uses. Load them into your
# PowerShell session with a dot and a space in front:
#
#   . .\setup.ps1
#
# The version of xDSL is pinned so that the output matches the tutorial.

$xdsl = "xdsl==0.81.0"
$here = $PSScriptRoot

# xopt: parse a .mlir file, run passes on it, print the result.
function xopt { uvx --from $xdsl xdsl-opt @args }

# xrun: interpret a function in a .mlir file.
function xrun { uvx --from $xdsl xdsl-run @args }

# satopt: xopt, plus the `sat` dialect and its passes from sat.py.
function satopt { uvx --from $xdsl python "$here\sat.py" @args }

# xpy: run a Python script with xDSL available.
function xpy { uvx --from $xdsl python @args }

"Loaded: xopt, xrun, satopt, xpy"
