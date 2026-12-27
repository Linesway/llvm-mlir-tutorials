func.func @cleanup(%x : i32, %y : i32) -> i32 {
  %zero = arith.constant 0 : i32
  %two = arith.constant 2 : i32
  %three = arith.constant 3 : i32
  %a = arith.addi %x, %zero : i32
  %five = arith.addi %two, %three : i32
  %p = arith.muli %a, %y : i32
  %q = arith.muli %a, %y : i32
  %unused = arith.muli %x, %x : i32
  %s = arith.addi %p, %q : i32
  %r = arith.addi %s, %five : i32
  func.return %r : i32
}
