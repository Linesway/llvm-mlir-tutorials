func.func @bad(%a : i32) -> i32 {
  %y = arith.addi %a, %later : i32
  %later = arith.constant 1 : i32
  func.return %y : i32
}
