define i32 @myabs(i32 %x) {
entry:
  %neg = icmp slt i32 %x, 0
  br i1 %neg, label %flip, label %done

flip:
  %minus = sub i32 0, %x
  br label %done

done:
  %r = phi i32 [ %x, %entry ], [ %minus, %flip ]
  ret i32 %r
}
