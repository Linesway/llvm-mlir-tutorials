// One sat.add in a function, for sat_check.ps1 to lower and test.

func.func @sat_add(%a : i8, %b : i8) -> i8 {
  %r = sat.add %a, %b
  func.return %r : i8
}
