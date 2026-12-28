// Exercise 1: the larger of two signed 32-bit integers, with blocks.
//
// Both branches jump to ^done and pass the value they chose. The block
// argument %r plays the role that a phi node plays in LLVM IR.

func.func @mymax(%a : i32, %b : i32) -> i32 {
  %a_wins = arith.cmpi sgt, %a, %b : i32
  cf.cond_br %a_wins, ^done(%a : i32), ^done(%b : i32)
^done(%r : i32):
  func.return %r : i32
}

func.func @main() -> i32 {
  %three = arith.constant 3 : i32
  %nine = arith.constant 9 : i32
  %r = func.call @mymax(%three, %nine) : (i32, i32) -> i32
  func.return %r : i32
}
