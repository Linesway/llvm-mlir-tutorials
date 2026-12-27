define i32 @broken(i32 %x, i64 %big) {
entry:
  %y = add i32 %x, %big
  ret i32 %y
}
