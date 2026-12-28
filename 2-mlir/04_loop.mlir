// The sum 0 + 1 + ... + (n - 1), with a structured loop.

func.func @sum_to(%n : index) -> index {
  %zero = arith.constant 0 : index
  %one = arith.constant 1 : index
  %total = scf.for %i = %zero to %n step %one iter_args(%acc = %zero) -> (index) {
    %next = arith.addi %acc, %i : index
    scf.yield %next : index
  }
  func.return %total : index
}

// mlir-run calls @main and prints what it returns.
func.func @main() -> i64 {
  %five = arith.constant 5 : index
  %r = func.call @sum_to(%five) : (index) -> index
  %r64 = arith.index_cast %r : index to i64
  func.return %r64 : i64
}
