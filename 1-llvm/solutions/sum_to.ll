; Exercise 2: 0 + 1 + ... + (n - 1), with a loop.
;
; The two phi nodes in `loop` are the two loop variables. Each takes its
; starting value when control arrives from `entry`, and its updated value when
; control comes back around from `body`.

define i32 @sum_to(i32 %n) {
entry:
  br label %loop

loop:
  %i = phi i32 [ 0, %entry ], [ %i_next, %body ]
  %total = phi i32 [ 0, %entry ], [ %total_next, %body ]
  %more = icmp slt i32 %i, %n
  br i1 %more, label %body, label %done

body:
  %total_next = add i32 %total, %i
  %i_next = add i32 %i, 1
  br label %loop

done:
  ret i32 %total
}
