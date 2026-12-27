; Exercise 1: the larger of two signed 32-bit integers.

define i32 @mymax(i32 %a, i32 %b) {
entry:
  %a_wins = icmp sgt i32 %a, %b
  br i1 %a_wins, label %take_a, label %take_b

take_a:
  br label %done

take_b:
  br label %done

done:
  %r = phi i32 [ %a, %take_a ], [ %b, %take_b ]
  ret i32 %r
}
