func.func @bad(%a : i32, %b : i64) -> i32 {
  %sum = arith.addi %a, %b : i32
  func.return %sum : i32
}
