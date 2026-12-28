// Absolute value, with blocks. The same function as 05_myabs.ll in the LLVM
// tutorial: the block argument %r takes the place of the phi node.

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

// mlir-run calls @main and prints what it returns.
func.func @main() -> i32 {
  %input = arith.constant -7 : i32
  %r = func.call @myabs(%input) : (i32) -> i32
  func.return %r : i32
}
