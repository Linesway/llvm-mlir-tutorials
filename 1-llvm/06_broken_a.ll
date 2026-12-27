define i32 @broken(i32 %x) {
entry:
  %y = add i32 %x, 1
  %y = mul i32 %y, 2
  ret i32 %y
}
