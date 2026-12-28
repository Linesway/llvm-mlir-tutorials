# LLVM IR by hand

A hands-on tutorial for reading and writing LLVM IR. It assumes you know C and x86-64 assembly, and nothing about
compilers. Every command here was run with Clang 21.1.8 on Windows, and the output shown is what it printed.

Plan on two to three hours. Do the sections in order, and type the commands rather than only reading the output.

**What you will be able to do at the end**

- Read the IR that Clang produces for a C function, and say what each line does.
- Write a small function in IR by hand, with branches and a loop, and run it.
- Explain SSA, basic blocks, phi nodes and dominance.
- Explain what `nsw` and poison are, and why they matter when you prove an optimization correct.

**What this tutorial leaves out** is everything about turning IR into machine code: instruction selection, register
allocation and target descriptions. That is most of LLVM's source code, and none of it is needed to work on MLIR.

## Setup

You need Clang. On Windows, install LLVM from the [LLVM releases page](https://github.com/llvm/llvm-project/releases)
or with `winget install LLVM.LLVM`. Section 5 also links a program, which on Windows needs the Visual Studio Build
Tools. The commands below are for PowerShell.

Open PowerShell in this folder (`1-llvm`) and set a variable for Clang. The installer puts it here, and does not add
it to your PATH unless you ask:

```powershell
$clang = "C:\Program Files\LLVM\bin\clang.exe"
```

If `clang` is on your PATH, use `$clang = "clang"` instead. The scripts find it either way.

Three scripts in this folder wrap the Clang commands you will use most:

| Script | What it prints |
|---|---|
| `.\ir.ps1 file.c` | The LLVM IR for a file, with noise removed. Add `-O 0` for unoptimized IR, `-Raw` for everything. |
| `.\passes.ps1 file.c name` | Function `name` after each optimization pass that changed it. |
| `.\asm.ps1 file.c` | The x86-64 assembly for a file, in Intel syntax. |

All three also accept an `.ll` file, which is IR written as text.

## 1. A first function

`01_add.c` is this:

```c
int add(int a, int b) {
    return a + b;
}
```

Ask for its IR:

```powershell
.\ir.ps1 01_add.c
```

```llvm
define i32 @add(i32 %a, i32 %b) {
entry:
  %add = add nsw i32 %b, %a
  ret i32 %add
}
```

Line by line:

- **`define i32 @add(i32 %a, i32 %b)`** defines a function that returns an `i32` and takes two. Names that start with
  `@` are global (functions, global variables). Names that start with `%` are local to the function.
- **`i32`** is a 32-bit integer. Integer types can have any width: `i1` is a boolean, `i8` a byte, `i64` a quadword.
  The type does not say signed or unsigned. Signedness belongs to the operation: there is a signed division `sdiv` and
  an unsigned one `udiv`, but only one `add`, because two's-complement addition is the same for both.
- **`entry:`** is a label. It names the first block of the function.
- **`%add = add nsw i32 %b, %a`** is an instruction. It adds two `i32` values and names the result `%add`. Ignore
  `nsw` until section 8.
- **`ret i32 %add`** returns.

Every instruction states the type of what it works on. Nothing is inferred, so you can read any line on its own.

The script hid some lines. To see everything Clang prints, add `-Raw`:

```powershell
.\ir.ps1 01_add.c -Raw
```

The extra lines describe the target machine (`target triple`), give hints to the optimizer (`attributes`), and carry
debug information (the lines that start with `!`). You can read IR for a long time without needing any of them.

## 2. Every value is assigned once

`02_locals.c` assigns to the same variable three times:

```c
int poly(int x) {
    int y = x * x;
    y = y + x;
    y = y * 2;
    return y;
}
```

Look first at the unoptimized IR:

```powershell
.\ir.ps1 02_locals.c -O 0
```

```llvm
define i32 @poly(i32 %x) {
entry:
  %x.addr = alloca i32, align 4
  %y = alloca i32, align 4
  store i32 %x, ptr %x.addr, align 4
  %0 = load i32, ptr %x.addr, align 4
  %1 = load i32, ptr %x.addr, align 4
  %mul = mul nsw i32 %0, %1
  store i32 %mul, ptr %y, align 4
  %2 = load i32, ptr %y, align 4
  %3 = load i32, ptr %x.addr, align 4
  %add = add nsw i32 %2, %3
  store i32 %add, ptr %y, align 4
  %4 = load i32, ptr %y, align 4
  %mul1 = mul nsw i32 %4, 2
  store i32 %mul1, ptr %y, align 4
  %5 = load i32, ptr %y, align 4
  ret i32 %5
}
```

This is how unoptimized x86 looks too: every C variable lives in a stack slot, and every use reads it back.

- **`alloca i32`** reserves a stack slot for one `i32` and returns a pointer to it.
- **`store i32 %x, ptr %x.addr`** writes a value through a pointer.
- **`load i32, ptr %y`** reads a value through a pointer.

Here `%y` is not the value of `y`. It is the *address* of `y`'s slot. The slot is written three times, which is how
the C variable gets to change.

Now watch the optimizer work on it:

```powershell
.\passes.ps1 02_locals.c poly
```

The first block of output is:

```llvm
--- after SROAPass ---
define i32 @poly(i32 %x) {
entry:
  %mul = mul nsw i32 %x, %x
  %add = add nsw i32 %mul, %x
  %mul1 = mul nsw i32 %add, 2
  ret i32 %mul1
}
```

The stack slots are gone. The one C variable `y` has become three separate names, `%mul`, `%add` and `%mul1`, one for
each assignment.

This form is called **SSA**, for *static single assignment*: every `%name` is defined by exactly one instruction and
never changes. The pass that got us here, SROA, moves variables out of memory and into SSA values. You will also see
this step called *mem2reg*.

SSA is why IR is pleasant to analyze. To find out what `%add` is, you look at its one definition. In assembly you
would have to ask "what was the last write to `eax` on every path that reaches here?". If you know Lean, an SSA block
is close to a chain of `let` bindings:

```lean
let mul  := x * x
let add  := mul + x
let mul1 := add * 2
mul1
```

The remaining blocks of output show later passes rewriting the arithmetic. The names are real: they are the C++ class
names of the passes in LLVM's source. The script prints only the passes that changed the function, and many more ran
without changing anything.

```llvm
--- after InstCombinePass ---
define i32 @poly(i32 %x) {
entry:
  %x6 = add i32 %x, 1
  %add = mul i32 %x, %x6
  %mul1 = shl nsw i32 %add, 1
  ret i32 %mul1
}
```

`InstCombinePass` is LLVM's peephole optimizer, a large collection of small algebraic rewrites. Two fired here:
`x*x + x` became `x * (x + 1)`, which saves an operation, and the multiplication by 2 became a shift left by one bit
(`shl`). The first two lines lost their `nsw` flags because the pass does not try to prove that the new intermediate
values cannot overflow, so it drops the promise.

```llvm
--- after ReassociatePass ---
define i32 @poly(i32 %x) {
entry:
  %x6 = add i32 %x, 1
  %add = mul i32 %x, 2
  %mul1 = mul i32 %add, %x6
  ret i32 %mul1
}
```

`ReassociatePass` reorders chains of `+` and `*` into a standard order so that later passes can recognize matching
expressions. It regrouped `(x * (x + 1)) * 2` as `(x * 2) * (x + 1)`. To treat the whole thing as one chain of
multiplications it turned the shift back into a `mul`. The names are now misleading: `%add` holds a product. Names
carry no meaning, and passes reuse them freely.

```llvm
--- after InstCombinePass ---
define i32 @poly(i32 %x) {
entry:
  %x6 = add i32 %x, 1
  %add = shl i32 %x, 1
  %mul1 = mul i32 %add, %x6
  ret i32 %mul1
}
```

`InstCombinePass` runs a second time and turns the `mul` by 2 that Reassociate left behind into a shift again. Passes
routinely leave work for each other like this, so LLVM's pipeline repeats the cheap cleanup passes many times. The
order of the pipeline is fixed for each optimization level; it does not depend on the code being compiled.

## 3. Branches, blocks and phi

`03_branch.c` has an `if`:

```c
int f(int);
int g(int);

int pick(int c, int x) {
    int r;
    if (c)
        r = f(x);
    else
        r = g(x);
    return r;
}
```

```powershell
.\ir.ps1 03_branch.c
```

```llvm
define i32 @pick(i32 %c, i32 %x) {
entry:
  %tobool.not = icmp eq i32 %c, 0
  br i1 %tobool.not, label %if.else, label %if.then

if.then:                                          ; preds = %entry
  %call = tail call i32 @f(i32 %x)
  br label %if.end

if.else:                                          ; preds = %entry
  %call1 = tail call i32 @g(i32 %x)
  br label %if.end

if.end:                                           ; preds = %if.else, %if.then
  %r.0 = phi i32 [ %call, %if.then ], [ %call1, %if.else ]
  ret i32 %r.0
}

declare i32 @f(i32)

declare i32 @g(i32)
```

The function now has four **basic blocks**: `entry`, `if.then`, `if.else` and `if.end`. A basic block is a run of
instructions with one way in, at the top, and one way out, at the bottom. Its last instruction is a **terminator**,
which says where control goes next:

- **`br label %if.end`** jumps to a block.
- **`br i1 %cond, label %a, label %b`** jumps to `%a` if the `i1` is 1, and to `%b` otherwise.
- **`ret`** leaves the function.

The blocks and the jumps between them form the **control-flow graph**. The comments `; preds = ...` list each block's
predecessors, the blocks that can jump to it.

Other new instructions:

- **`icmp eq i32 %c, 0`** compares two integers and gives an `i1`. Other conditions are `ne`, `slt` (signed less
  than), `sgt`, `ult` (unsigned less than), and so on.
- **`call i32 @f(i32 %x)`** calls a function. The `tail` in front marks a call that could reuse the caller's stack
  frame.
- **`declare i32 @f(i32)`** says that `@f` exists and gives its type, without a body.

### The phi node

The variable `r` is assigned in two places, but SSA allows one definition for each name. So each branch defines its
own value, `%call` and `%call1`, and the block where the branches meet has this:

```llvm
%r.0 = phi i32 [ %call, %if.then ], [ %call1, %if.else ]
```

Read it as: "`%r.0` is `%call` if control arrived from `if.then`, and `%call1` if it arrived from `if.else`."

A **phi node** picks a value according to which predecessor the block was entered from. Two rules:

- Phi nodes come first in their block, before any other instruction.
- A phi has exactly one entry for each predecessor of its block.

Compare with the unoptimized version (`.\ir.ps1 03_branch.c -O 0`). There, `r` is a stack slot, both branches store
into it, and `if.end` loads it. No phi is needed, because memory can be written more than once. A phi is what a
variable that is assigned on several paths turns into once it leaves memory.

## 4. Loops

`04_loop.c` counts the steps of the Collatz sequence:

```c
int collatz(int n) {
    int steps = 0;
    while (n != 1) {
        if (n % 2 == 0)
            n = n / 2;
        else
            n = 3 * n + 1;
        steps++;
    }
    return steps;
}
```

```powershell
.\ir.ps1 04_loop.c
```

```llvm
define i32 @collatz(i32 %n) {
entry:
  %cmp.not6 = icmp eq i32 %n, 1
  br i1 %cmp.not6, label %while.end, label %while.body

while.body:                                       ; preds = %entry, %while.body
  %steps.08 = phi i32 [ %inc, %while.body ], [ 0, %entry ]
  %n.addr.07 = phi i32 [ %n.addr.1, %while.body ], [ %n, %entry ]
  %0 = and i32 %n.addr.07, 1
  %cmp1 = icmp eq i32 %0, 0
  %div = ashr exact i32 %n.addr.07, 1
  %mul = mul nsw i32 %n.addr.07, 3
  %add = add nsw i32 %mul, 1
  %n.addr.1 = select i1 %cmp1, i32 %div, i32 %add
  %inc = add nuw nsw i32 %steps.08, 1
  %cmp.not = icmp eq i32 %n.addr.1, 1
  br i1 %cmp.not, label %while.end, label %while.body

while.end:                                        ; preds = %while.body, %entry
  %steps.0.lcssa = phi i32 [ 0, %entry ], [ %inc, %while.body ]
  ret i32 %steps.0.lcssa
}
```

A loop is a block that can jump back to itself: `while.body` lists itself among its predecessors.

The two phi nodes at the top of `while.body` are the two loop variables, `steps` and `n`. Each has two entries:

- from `%entry`, the value on the first trip around: `0` for `steps`, and `%n` for `n`;
- from `%while.body`, the value computed on the previous trip: `%inc` and `%n.addr.1`.

A phi may use a value that is defined later in its own block, as `%steps.08` uses `%inc`. That is how SSA expresses
"the value from the last iteration". By the time control comes back to the top, `%inc` has been computed.

Two more instructions:

- **`select i1 %cmp1, i32 %div, i32 %add`** is a conditional without a branch: it gives `%div` if the condition is 1
  and `%add` otherwise. The optimizer replaced the inner `if` with it because both sides are cheap to compute. It
  becomes a `cmov` in assembly.
- **`ashr`** is an arithmetic shift right. The optimizer replaced `n / 2` with it, which is correct here because that
  branch only runs when `n` is even.

## 5. Writing IR by hand

IR has a text form, a file ending in `.ll`, which Clang compiles like any other source file. `05_myabs.ll` is a
hand-written absolute value:

```llvm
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
```

`05_main.c` is a C program that declares `int myabs(int);` and calls it. Compile the two together and run the result:

```powershell
& $clang -Wno-override-module 05_main.c 05_myabs.ll -o 05_myabs.exe
.\05_myabs.exe
```

```text
myabs(-7) = 7
myabs(5)  = 5
```

The flag `-Wno-override-module` silences a warning that the `.ll` file does not name a target machine.

You can also hand your own IR to the optimizer:

```powershell
.\ir.ps1 05_myabs.ll
```

```llvm
define range(i32 0, -2147483647) i32 @myabs(i32 %x) {
entry:
  %spec.select = tail call i32 @llvm.abs.i32(i32 %x, i1 false)
  ret i32 %spec.select
}

declare i32 @llvm.abs.i32(i32, i1 immarg)
```

It recognized the three blocks as an absolute value and replaced them with one call to `@llvm.abs.i32`. Functions
whose names start with `@llvm.` are **intrinsics**: operations that LLVM knows the meaning of, written as calls. To see
the steps it took, run `.\passes.ps1 05_myabs.ll myabs`.

## 6. What the verifier rejects

Not every text that looks like IR is IR. LLVM checks a set of rules before it does anything else, and the four files
named `06_broken_*.ll` each break one. Try each:

```powershell
& $clang -S -emit-llvm -Wno-override-module 06_broken_a.ll -o NUL
```

**`06_broken_a.ll`** defines `%y` twice.

```text
06_broken_a.ll:4:3: error: multiple definition of local value named 'y'
```

This is the single-assignment rule.

**`06_broken_b.ll`** adds an `i32` to an `i64`.

```text
06_broken_b.ll:3:20: error: '%big' defined with type 'i64' but expected 'i32'
```

There are no implicit conversions. To mix widths you must convert with `sext`, `zext` or `trunc`.

**`06_broken_c.ll`** returns `%minus` from `done`, but `%minus` is defined in `flip`, and `done` can also be reached
straight from `entry`.

```text
error: invalid LLVM IR input: Instruction does not dominate all uses!
  %minus = sub i32 0, %x
  ret i32 %minus
```

This is the **dominance** rule. A block *A* dominates a block *B* if every path from the function's entry to *B*
passes through *A*. A value may be used only where its definition dominates the use, which guarantees that it has
been computed whenever it is read. Here one path reaches `done` without passing through `flip`.

Phi nodes are the exception that makes this workable: a phi's entry for predecessor *P* only needs its definition to
dominate the end of *P*.

**`06_broken_d.ll`** has a block that ends in an `add`.

```text
06_broken_d.ll:4:1: error: expected instruction opcode
```

Every block must end in a terminator. Control never falls off the end of a block into the next one.

Keep these four rules in mind. In a formal model they are the well-formedness conditions that a program must meet
before you can say what it means, and a proof that a pass is correct has to show that the pass preserves them.

## 7. Memory

`07_memory.c`:

```c
struct point {
    int x;
    int y;
};

int get_y(struct point *p) {
    return p->y;
}

void set(int *a, long long i, int v) {
    a[i] = v;
}
```

```powershell
.\ir.ps1 07_memory.c
```

```llvm
define i32 @get_y(ptr readonly %p) {
entry:
  %y = getelementptr inbounds nuw i8, ptr %p, i64 4
  %0 = load i32, ptr %y, align 4
  ret i32 %0
}

define void @set(ptr writeonly %a, i64 %i, i32 %v) {
entry:
  %arrayidx = getelementptr inbounds i32, ptr %a, i64 %i
  store i32 %v, ptr %arrayidx, align 4
  ret void
}
```

- **`ptr`** is the one pointer type. It does not say what it points to. The type of the data is given at each `load`
  and `store` instead.
- **`getelementptr`** computes an address and nothing else. It never reads or writes memory. It is the IR's `lea`.
  - `getelementptr i32, ptr %a, i64 %i` is "`%a` plus `%i` elements of size `i32`", that is, `a + 4*i`.
  - `getelementptr i8, ptr %p, i64 4` is "`%p` plus 4 bytes", which is where the field `y` lives.

The unoptimized IR (`.\ir.ps1 07_memory.c -O 0`) writes the field access in a form that names the struct:

```llvm
%struct.point = type { i32, i32 }
...
%y = getelementptr inbounds nuw %struct.point, ptr %0, i32 0, i32 1
```

Read the indices from left to right: "treat the pointer as pointing to a `%struct.point`, take element 0 of that
(the struct itself), then field 1 of it". The optimizer reduced this to the byte offset.

SSA covers only the `%` values. Memory is not in SSA form: the same address can be stored to many times, and what a
`load` returns depends on which stores came before it. This is the reason optimizations on memory are harder to write,
and harder to prove correct, than optimizations on `%` values.

## 8. Overflow, poison and undefined behaviour

`08_overflow.c` has the same expression twice, once signed and once unsigned:

```c
int always(int x) {
    return x + 1 > x;
}

int sometimes(unsigned x) {
    return x + 1 > x;
}
```

```powershell
.\ir.ps1 08_overflow.c
```

```llvm
define i32 @always(i32 %x) {
entry:
  ret i32 1
}

define range(i32 0, 2) i32 @sometimes(i32 %x) {
entry:
  %cmp = icmp ne i32 %x, -1
  %conv = zext i1 %cmp to i32
  ret i32 %conv
}
```

The signed version returns 1 without looking at `x`. The unsigned version checks whether `x` is the largest value.

To see why, look at what the signed version was before optimization (`.\passes.ps1 08_overflow.c always`):

```llvm
%add = add nsw i32 %x, 1
%cmp = icmp sgt i32 %add, %x
```

**`nsw`** stands for *no signed wrap*. It is a promise that this addition does not overflow as a signed number. Clang
adds it because signed overflow is undefined behaviour in C. The flag `nuw`, *no unsigned wrap*, is the same for
unsigned overflow. An `add` with neither flag wraps around, as on the machine.

If an `nsw` addition does overflow, its result is **poison**. Poison is a special value that stands for "a result
that must not be relied on":

- Most instructions that take poison give poison.
- If poison reaches a point where the program's behaviour would depend on it, such as the condition of a branch, the
  program has **undefined behaviour**, and the compiler may do anything.

So the optimizer reasons like this: if `x + 1` does not overflow, then `x + 1 > x` is true. If it does overflow, the
result is poison, and any answer is allowed, including true. Either way, returning 1 is correct.

The unsigned version has no flag on its `add`, so overflow wraps to 0 and the comparison can be false, exactly when
`x` is the largest value. That is the `icmp ne i32 %x, -1`.

### Why this matters for verification

Two things to take from this section:

- **Correctness is not equality.** The optimized `always` does not compute the same thing as the original on every
  input: for the largest `int`, the original gives poison and the optimized one gives 1. The right statement is
  **refinement**: for every input, the behaviours of the new program are among those the old program allowed. A
  compiler may make a program *more* defined, never less.
- **The semantics must say what overflow does.** A formal model that treats `add nsw` as plain addition modulo 2³²
  cannot justify this optimization. One that treats it as mathematical addition cannot model the unsigned case. Flags
  and poison have to be part of the model.

You saw a small case of this in section 2. When InstCombine rewrote `x*x + x` as `x * (x + 1)`, the `nsw` flags
disappeared. The pass could not show that the new instructions never overflow whenever the old ones did not, so it
dropped the promise.

MLIR's integer operations carry the same flags, so all of this returns in the MLIR tutorial.

## 9. Down to assembly

The last stage turns IR into machine code. You know this end already, so here it is for two of the examples:

```powershell
.\asm.ps1 01_add.c
```

```asm
add:                                    # @add
# %bb.0:
	lea	eax, [rcx + rdx]
	ret
```

```powershell
.\asm.ps1 04_loop.c
```

```asm
collatz:                                # @collatz
# %bb.0:
	xor	eax, eax
	cmp	ecx, 1
	je	.LBB0_3
# %bb.1:
	xor	eax, eax
.LBB0_2:                                # =>This Inner Loop Header: Depth=1
	mov	edx, ecx
	sar	edx
	test	cl, 1
	lea	ecx, [rcx + 2*rcx + 1]
	cmove	ecx, edx
	inc	eax
	cmp	ecx, 1
	jne	.LBB0_2
.LBB0_3:
	ret
```

This is Windows, so the first two integer arguments arrive in `ecx` and `edx`.

Match it against the IR from section 4:

- The two phi nodes became two registers that are updated in place: `eax` holds `steps` and `ecx` holds `n`. Going
  from SSA back to registers that are overwritten is the job of register allocation.
- `select` became `cmove`.
- `3 * n + 1` became one `lea`.
- The basic blocks became labels, and the terminators became `je`, `jne` and `ret`.

## 10. Where LLVM IR sits next to CompCert and MLIR

| | LLVM IR | CompCert RTL | MLIR |
|---|---|---|---|
| Shape | Control-flow graph of basic blocks | Control-flow graph, one instruction per node | Operations that can hold nested regions of blocks |
| Values | SSA, unlimited `%` values | Unlimited pseudo-registers, **not** SSA: a register can be assigned many times | SSA |
| Merging values at a join | Phi nodes | Not needed: both paths write the same register | Block arguments |
| Instruction set | Fixed | Fixed | Open: anyone can add operations in a dialect |
| Overflow | Flags and poison | Always wraps | Flags and poison, as in LLVM |

CompCert is a C compiler with a machine-checked proof that it compiles correctly. RTL is the one of its intermediate
languages that is closest to what you just learned. It is where CompCert runs its optimizations, as LLVM IR is where
LLVM runs its own.

MLIR keeps SSA, types on everything and dominance. It changes three things: phi nodes become block arguments, blocks
can be nested inside operations, and the set of operations is open. The next tutorial starts from there.

## Exercises

Solutions are in `solutions\`. Try each one before you look.

**1. Maximum.** Write `mymax.ll`, defining `i32 @mymax(i32 %a, i32 %b)`, which returns the larger of two signed
integers. Use `icmp sgt`, two branches and a phi.

**2. A loop.** Write `sum_to.ll`, defining `i32 @sum_to(i32 %n)`, which returns 0 + 1 + … + (n − 1) with a loop. You
will need three or four blocks, and two phi nodes in the block at the top of the loop.

Test both with the program in `solutions\check.c`:

```powershell
& $clang -Wno-override-module solutions\check.c mymax.ll sum_to.ll -o check.exe
.\check.exe
```

It should print 9, −2, 10 and 0.

**3. Repair.** Fix each of the four `06_broken_*.ll` files so that
`& $clang -S -emit-llvm -Wno-override-module <file> -o NUL` prints nothing. For `06_broken_c.ll`, there are two
different repairs. Find both.

<details>
<summary>Answer for <code>06_broken_c.ll</code></summary>

Either add a phi to `done`, as in `05_myabs.ll`, or move the `sub` up into `entry`, where it dominates `done`, and
choose between `%x` and `%minus` with a `select`.

</details>

**4. Read the optimizer's answer.** Run `.\ir.ps1 solutions\sum_to.ll`. The loop is gone, replaced by arithmetic.
Work out by hand what the block `done.loopexit` computes for `n = 5`, and check that it is 10. Why does it use the
type `i33`?

<details>
<summary>Answer</summary>

It computes (n − 1)(n − 2)/2 + (n − 1). For n = 5 that is 4 · 3 / 2 + 4 = 10. The product of the two factors has to be
halved before it is cut back down to 32 bits, and the one extra bit keeps the bit that the halving needs.

</details>

**5. Predict.** Change `int` to `unsigned` in `02_locals.c`. Before you run `.\ir.ps1 02_locals.c -O 0`, say which
flags the `mul` and `add` instructions will carry. Then check.

<details>
<summary>Answer</summary>

None. Unsigned overflow is defined in C, as wrapping, so Clang makes no promise: the instructions are plain `mul i32`
and `add i32`.

</details>

**6. Your own.** Write a C function with a `for` loop over an array (`int sum(int *a, int n)`), and read its IR with
`.\ir.ps1`. Find the phi nodes, the `getelementptr` and the `load`. Then read it with `-O 2` and see what changes.

## Quick reference

| Instruction | Meaning |
|---|---|
| `add`, `sub`, `mul` | Integer arithmetic. Optional `nsw`, `nuw`. |
| `sdiv`, `udiv`, `srem`, `urem` | Signed and unsigned division and remainder. |
| `and`, `or`, `xor`, `shl`, `lshr`, `ashr` | Bitwise operations and shifts (`lshr` logical, `ashr` arithmetic). |
| `icmp <cond> T a, b` | Compare integers, giving an `i1`. Conditions: `eq ne slt sle sgt sge ult ule ugt uge`. |
| `select i1 c, T a, T b` | `a` if `c`, otherwise `b`. |
| `zext`, `sext`, `trunc` | Widen with zeros, widen with the sign bit, narrow. |
| `alloca T` | Reserve a stack slot; gives a `ptr`. |
| `load T, ptr p` | Read a `T` from memory. |
| `store T v, ptr p` | Write a `T` to memory. |
| `getelementptr T, ptr p, i64 i` | The address `p + i * sizeof(T)`. No memory access. |
| `call T @f(args)` | Call a function. |
| `phi T [ v1, %b1 ], [ v2, %b2 ]` | `v1` if control came from `%b1`, `v2` if from `%b2`. |
| `br label %b` | Jump. |
| `br i1 c, label %t, label %f` | Conditional jump. |
| `ret T v`, `ret void` | Return. |

The full list is the [LLVM Language Reference](https://llvm.org/docs/LangRef.html). Use it to look things up; it is
not meant to be read from start to finish.
