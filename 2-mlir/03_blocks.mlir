func.func @myabs(%x : i32) -> i32 {
  %zero = arith.constant 0 : i32
  %neg = arith.cmpi slt, %x, %zero : i32
  cf.cond_br %neg, ^flip, ^done(%x : i32)
^flip:
  %minus = arith.subi %zero, %x : i32
  cf.br ^done(%minus : i32)
^done(%r : i32):
  func.return %r : i32
}
