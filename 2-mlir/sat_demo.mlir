func.func @demo(%a : i8, %b : i8) -> i8 {
  %zero = arith.constant 0 : i8
  %x = sat.add %a, %zero
  %y = sat.add %x, %b
  %unused = sat.add %b, %b
  func.return %y : i8
}
