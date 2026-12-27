func.func @bad(%a : i32, %b : i32) -> i32 {
  %r = "sat.add"(%a, %b) : (i32, i32) -> i32
  func.return %r : i32
}
