define i32 @broken(i32 %x) {
entry:
  %neg = icmp slt i32 %x, 0
  br i1 %neg, label %flip, label %done

flip:
  %minus = sub i32 0, %x
  br label %done

done:
  ret i32 %minus
}
