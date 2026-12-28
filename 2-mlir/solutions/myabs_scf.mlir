// Exercise 2: absolute value with scf.if instead of blocks.
//
// scf.if is one operation that holds two regions and returns a value. Each
// region ends in scf.yield, which hands its value back to the scf.if.

func.func @myabs(%x : i32) -> i32 {
  %zero = arith.constant 0 : i32
  %neg = arith.cmpi slt, %x, %zero : i32
  %r = scf.if %neg -> (i32) {
    %minus = arith.subi %zero, %x : i32
    scf.yield %minus : i32
  } else {
    scf.yield %x : i32
  }
  func.return %r : i32
}

func.func @main() -> i32 {
  %input = arith.constant -7 : i32
  %r = func.call @myabs(%input) : (i32) -> i32
  func.return %r : i32
}
