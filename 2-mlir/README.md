# MLIR by hand

A hands-on tutorial for MLIR: reading it, running passes on it, and defining a dialect of your own with a rewrite, a
lowering and a correctness check. It is written toward one goal, which is to prepare you to *verify* MLIR dialects
and passes, so it keeps asking "what would you have to prove here?".

Do the LLVM tutorial in `..\1-llvm` first. This one assumes you know SSA, basic blocks, phi nodes, dominance and
poison from there.

Plan on three to four hours. Every command here was run with xDSL 0.81.0 on Windows, and the output shown is what it
printed.

**What you will be able to do at the end**

- Read MLIR in both its generic and its custom syntax.
- Explain operations, regions, blocks, block arguments and dialects.
- Lower a structured loop to a control-flow graph, and a function to RISC-V assembly.
- Define a dialect: an operation, its meaning, a rewrite pattern and a lowering.
- State what "this pass is correct" means, test it by brute force, and say what the proof would need.

## The tool: xDSL

Real MLIR is a C++ library inside the LLVM project, and building it takes an hour and tens of gigabytes. This
tutorial uses **xDSL** instead: a Python implementation of MLIR's core that reads and prints the same textual format
and has the same concepts. Nothing needs to be built, and a dialect is a page of Python.

What you learn carries over. The differences that matter are listed in section 13.

## Setup

You need [uv](https://docs.astral.sh/uv/), a Python package manager. It fetches xDSL, and a version of Python that
suits it, the first time you run a command. The commands below are for PowerShell on Windows.

Open PowerShell in this folder (`2-mlir`) and load the short command names:

```powershell
. .\setup.ps1
```

The line starts with a dot and a space. It defines four commands for this session:

| Command | What it does |
|---|---|
| `xopt file.mlir` | Parse a file, run passes on it, print the result. |
| `xrun file.mlir` | Interpret a function in a file. |
| `satopt file.mlir` | `xopt`, plus the `sat` dialect from `sat.py` (section 8 onward). |
| `xpy script.py` | Run a Python script with xDSL available. |

The first run downloads xDSL 0.81.0 and takes a few seconds. The version is pinned so that your output matches.

One PowerShell detail: put a list of passes in quotes, as in `-p "canonicalize,cse"`. Without the quotes PowerShell
splits it at the comma.

## 1. Everything is an operation

`01_add.mlir`:

```mlir
func.func @add(%a : i32, %b : i32) -> i32 {
  %sum = arith.addi %a, %b : i32
  func.return %sum : i32
}
```

After the LLVM tutorial this reads easily: a function, two `i32` arguments, an add, a return. The names have a
prefix and a dot: `func.func`, `arith.addi`, `func.return`.

Now print the same file in MLIR's **generic syntax**:

```powershell
xopt 01_add.mlir --print-op-generic
```

```mlir
"builtin.module"() ({
  "func.func"() <{sym_name = "add", function_type = (i32, i32) -> i32}> ({
  ^bb0(%a: i32, %b: i32):
    %sum = "arith.addi"(%a, %b) <{overflowFlags = #arith.overflow<none>}> : (i32, i32) -> i32
    "func.return"(%sum) : (i32) -> ()
  }) : () -> ()
}) : () -> ()
```

This is what the file really contains. Every line has the same shape:

```text
results = "name"(operands) <{properties}> (regions) : (operand types) -> result types
```

Take the add:

```mlir
%sum = "arith.addi"(%a, %b) <{overflowFlags = #arith.overflow<none>}> : (i32, i32) -> i32
```

- **`%sum`** is its one result.
- **`"arith.addi"`** is its name.
- **`(%a, %b)`** are its operands.
- **`<{overflowFlags = ...}>`** are its properties: constant data attached to the operation. This is where the `nsw`
  and `nuw` flags of LLVM live. Here there are none.
- **`(i32, i32) -> i32`** are the types of the operands and of the result.

The important part is what else has this shape. The function is an operation too: `"func.func"` has no operands and
no results, two properties (its name and its type), and a body in parentheses. So is the whole file,
`"builtin.module"`.

That is the central idea of MLIR. LLVM IR has separate concepts for modules, functions, blocks and instructions, each
with its own rules. MLIR has one concept, the **operation**, and builds the rest from it. An IR built for a new
purpose does not need new kinds of things, only new operations.

The first form you saw, `arith.addi %a, %b : i32`, is a **custom syntax**: a nicer way of writing and printing one
particular operation. Each operation may define one. The generic syntax always works, for every operation, including
ones the tool has never heard of.

## 2. The parts of an operation

An operation has up to six parts. You have seen four:

| Part | What it is | In `arith.addi` |
|---|---|---|
| Name | Dialect, a dot, and the operation | `arith.addi` |
| Operands | SSA values it uses | `%a`, `%b` |
| Results | SSA values it defines. There can be none, or several. | `%sum` |
| Properties and attributes | Constants known at compile time | `overflowFlags` |
| Regions | Nested code that the operation owns (section 6) | none |
| Successors | Blocks it can jump to (section 5) | none |

Properties and attributes are both compile-time constants attached to an operation. The difference is a detail: a
property is part of the operation's definition, and an attribute is an extra annotation. Treat them as one thing for
now.

Types are also open-ended. `i32` is a built-in type, and a dialect can define its own. You will see a register type
in section 7.

As in LLVM, nothing is converted implicitly. `05_bad_types.mlir` adds an `i32` to an `i64`:

```powershell
xopt 05_bad_types.mlir --parsing-diagnostics
```

```text
05_bad_types.mlir:2:25
  %sum = arith.addi %a, %b : i32
                        ^^
                        operand is used with type i32, but has been previously used or defined with type i64
```

## 3. Dialects

A **dialect** is a named group of operations, types and attributes. The prefix before the dot is the dialect:

| Dialect | What is in it |
|---|---|
| `builtin` | The module, and the basic types such as `i32` and `index` |
| `func` | Functions, calls and returns |
| `arith` | Arithmetic on integers and floats |
| `cf` | Unstructured control flow: branches between blocks |
| `scf` | Structured control flow: `for`, `if`, `while` |

The file above already mixes three dialects, and that is normal. A program in MLIR is whatever mixture of dialects
suits the stage of compilation it is at.

LLVM IR, seen from here, is one fixed dialect. MLIR in fact has a dialect called `llvm` that mirrors it, and that is
how MLIR programs leave for LLVM.

## 4. Passes

`02_cleanup.mlir` computes something in a wasteful way:

```mlir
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
```

Run one pass:

```powershell
xopt 02_cleanup.mlir -p canonicalize
```

```mlir
builtin.module {
  func.func @cleanup(%x: i32, %y: i32) -> i32 {
    %five = arith.constant 5 : i32
    %p = arith.muli %x, %y : i32
    %q = arith.muli %x, %y : i32
    %s = arith.addi %p, %q : i32
    %r = arith.addi %s, %five : i32
    func.return %r : i32
  }
}
```

`canonicalize` applies each operation's own simplification rules. It replaced `%x + 0` with `%x`, computed `2 + 3`,
and dropped what was left unused. It did not notice that `%p` and `%q` are the same. Add a second pass:

```powershell
xopt 02_cleanup.mlir -p "canonicalize,cse"
```

```mlir
    %five = arith.constant 5 : i32
    %p = arith.muli %x, %y : i32
    %s = arith.addi %p, %p : i32
    %r = arith.addi %s, %five : i32
```

`cse` is *common subexpression elimination*: two operations with the same name, operands and properties compute the
same value, so one of them can go.

Try `-p cse` and `-p dce` alone to see what each does without the other. (`dce` is *dead code elimination*. It removes
only `%unused` here.)

### How a pass can work on operations it has never seen

`cse` and `dce` are not written for `arith`. They work on any operation from any dialect, and yet the set of
operations is open. How can `dce` know that it is safe to delete an operation it knows nothing about?

The answer is **traits**. An operation's definition can declare facts about it. The one that matters here is called
`Pure`: the operation has no side effects, and its results depend only on its operands. `dce` deletes an unused
operation if it is `Pure`. `cse` merges two identical operations if they are `Pure`. Neither needs to know more.

This is the pattern to remember for verification. A generic pass is correct *given* that each operation keeps the
promise its traits make. So the proof splits in two: the pass is proved once, against the promise, and each dialect
proves that its operations keep it.

## 5. Blocks and block arguments

Here is the absolute-value function from the LLVM tutorial, and the same function in MLIR (`03_blocks.mlir`):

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

```mlir
func.func @myabs(%x : i32) -> i32 {
  %zero = arith.constant 0 : i32
  %neg = arith.cmpi slt, %x, %zero : i32
  cf.cond_br %neg, ^flip, ^done(%x : i32)
^flip:
  %minus = arith.subi %zero, %x : i32
  cf.br ^done(%minus : i32)
^done(%r : i32):
  func.return %r : i32
}
```

Block names start with `^`. Constants are operations (`arith.constant`), not literals written in place. The real
difference is at the join.

**MLIR has no phi nodes.** A block declares **arguments**, as a function does: `^done(%r : i32)`. Whoever jumps to
it passes a value: `cf.br ^done(%minus : i32)`. The two entries of the phi have moved to the two jumps.

This says the same thing as a phi, but it is easier to give a meaning to:

- A phi has to be read as "look at which block we came from", which is a question about the past.
- A block with arguments is a function, and a branch is a call to it. Nothing about the past is needed.

The first block of a function has the function's arguments as its block arguments. You can see that in the generic
form in section 1, where the body starts with `^bb0(%a: i32, %b: i32):`.

Look at the generic form of this file with `xopt 03_blocks.mlir --print-op-generic`. The conditional branch is:

```mlir
"cf.cond_br"(%neg, %x) [^flip, ^done] <{operandSegmentSizes = array<i32: 1, 0, 1>}> : (i1, i32) -> ()
```

The blocks in square brackets are its **successors**, the last part of an operation in the table of section 2. A
block must end in a **terminator**, an operation that passes control on. `cf.br`, `cf.cond_br` and `func.return` are
terminators.

Run the function with the interpreter:

```powershell
xrun 03_blocks.mlir --symbol myabs --args "-7 : i32" --verbose
```

```text
result: 7 : i32
```

## 6. Regions and structured control flow

`04_loop.mlir` adds up the numbers below `n`:

```mlir
func.func @sum_to(%n : index) -> index {
  %zero = arith.constant 0 : index
  %one = arith.constant 1 : index
  %total = scf.for %i = %zero to %n step %one iter_args(%acc = %zero) -> (index) {
    %next = arith.addi %acc, %i : index
    scf.yield %next : index
  }
  func.return %total : index
}
```

There are no blocks and no branches. The loop is a single operation, `scf.for`, and it reads like source code: `%i`
goes from `%zero` up to `%n` in steps of `%one`. The loop carries a running value `%acc`, which starts at `%zero`.
Each trip ends in `scf.yield`, which gives the value of `%acc` for the next trip. After the last trip, that value is
the result of the whole operation, `%total`.

The type `index` is an integer as wide as a pointer on the target machine. It is what loop counters and array
subscripts use.

The generic form shows how this is built:

```powershell
xopt 04_loop.mlir --print-op-generic
```

```mlir
    %total = "scf.for"(%zero, %n, %one, %zero) ({
    ^bb0(%i: index, %acc: index):
      %next = "arith.addi"(%acc, %i) <{overflowFlags = #arith.overflow<none>}> : (index, index) -> index
      "scf.yield"(%next) : (index) -> ()
    }) : (index, index, index, index) -> index
```

`scf.for` takes four operands, the bounds, the step and the starting value, and returns one result. Between the
operands and the types, in `({ ... })`, it holds a **region**.

A region is a list of blocks owned by an operation. This one has a single block with two arguments, `%i` and `%acc`.
The body of a function is a region as well, which is why `func.func` looked the same way in section 1.

So the structure nests:

```text
operation  contains  regions
region     contains  blocks
block      contains  operations
```

A region has no meaning of its own. **The operation that owns it decides what it means.** `func.func` makes its
region callable. `scf.for` runs its region once for each value of the counter, passing the counter and the carried
value as block arguments. `scf.if` holds two regions and runs one of them.

This is what *multi-level* in the name MLIR refers to. In LLVM IR the loop would already be blocks and branches, and
a pass that wanted to treat it as a loop would have to find it again. Here it is still a loop.

Code inside a region can use values defined outside it: `%n` could be used inside the loop body. The dominance rule
from LLVM extends to nesting: a value is visible in the rest of its block, in the blocks that block dominates, and in
any regions nested inside those.

Run it:

```powershell
xrun 04_loop.mlir --symbol sum_to --args "5" --verbose
```

```text
result: 10 : i64
```

## 7. Lowering

A structured loop is convenient to optimize, but a processor has only jumps. **Lowering** rewrites operations of one
dialect into operations of a dialect nearer to the machine:

```powershell
xopt 04_loop.mlir -p convert-scf-to-cf
```

```mlir
builtin.module {
  func.func @sum_to(%n: index) -> index {
    %zero = arith.constant 0 : index
    %one = arith.constant 1 : index
    cf.br ^bb1(%zero, %zero : index, index)
  ^bb1(%i: index, %acc: index):
    %0 = arith.cmpi slt, %i, %n : index
    cf.cond_br %0, ^bb2, ^bb3
  ^bb2:
    %next = arith.addi %acc, %i : index
    %1 = arith.addi %i, %one : index
    cf.br ^bb1(%1, %next : index, index)
  ^bb3:
    func.return %acc : index
  }
}
```

The `scf.for` is gone. In its place are three blocks and the branches between them. Compare with
`..\1-llvm\solutions\sum_to.ll`: it is the same program. The two block arguments of `^bb1` are the two phi nodes
there.

Only the `scf` operation changed. The `arith` and `func` operations were left alone, because this pass does not
concern them. That is **progressive lowering**: each pass removes one dialect, or one operation, and the program
moves down a level at a time.

Check that the meaning survived. Save the lowered program and run it:

```powershell
xopt 04_loop.mlir -p convert-scf-to-cf -o 04_loop_cf.mlir
xrun 04_loop_cf.mlir --symbol sum_to --args "5" --verbose
```

```text
result: 10 : i64
```

One input agreeing is a test, not a proof. The claim you would want is: *for every `n`, the lowered function returns
what the original returns.* Section 11 comes back to this.

### All the way down

The levels continue to assembly, and the lower levels are dialects as well. Lower `01_add.mlir` to RISC-V, stopping
before registers are chosen:

```powershell
xopt 01_add.mlir -p "convert-func-to-riscv-func,convert-arith-to-riscv,reconcile-unrealized-casts"
```

```mlir
builtin.module {
  riscv_func.func public @add(%a: !riscv.reg<a0>, %b: !riscv.reg<a1>) -> !riscv.reg<a0> attributes {p2align = 2 : i8} {
    %sum = riscv.mv %a : (!riscv.reg<a0>) -> !riscv.reg
    %sum_1 = riscv.mv %b : (!riscv.reg<a1>) -> !riscv.reg
    %sum_2 = riscv.add %sum, %sum_1 : (!riscv.reg, !riscv.reg) -> !riscv.reg
    %0 = riscv.parallel_mov %sum_2 [32] : (!riscv.reg) -> !riscv.reg<a0>
    riscv_func.return %0 : !riscv.reg<a0>
  }
}
```

Each operation is now one RISC-V instruction, and it is still SSA. The types have changed: `!riscv.reg<a0>` is the
type "a value that lives in register `a0`", and `!riscv.reg` is "a value in some register not yet chosen". The
exclamation mark starts a type that a dialect defined. Register allocation, in this design, is a pass that fills in
the missing register names.

Add the remaining passes and ask for assembly as the output format:

```powershell
xopt 01_add.mlir -p "convert-func-to-riscv-func,convert-arith-to-riscv,reconcile-unrealized-casts,riscv-allocate-registers,riscv-lower-parallel-mov,canonicalize,lower-riscv-func" -t riscv-asm
```

```asm
.text
.globl add
.p2align 2
add:
    mv t0, a0
    mv t1, a1
    add t0, t0, t1
    mv a0, t0
    ret
```

The code is not good (three of the five instructions are moves that a better allocator would remove), but the point
is the route: every step from `arith.addi` to `add t0, t0, t1` was an MLIR program that you could print, check and
run a pass on.

CompCert does the same thing with a fixed chain: Cminor, RTL, LTL, Linear, Mach, Asm, each a separate language with
its own definition. MLIR makes each level a dialect in one framework.

## 8. Your own dialect: the operation

The rest of the tutorial builds a small dialect, in `sat.py`. Open that file next to this text. It is about 180 lines
and is in the order of the next four sections. The excerpts below leave out a few lines, such as imports and type
annotations.

The dialect is called `sat` and has one operation, **saturating addition** on 8-bit signed integers. An ordinary
8-bit add wraps around: 100 + 100 gives −56. A saturating add sticks at the bound instead: `sat.add` of 100 and 100
gives 127, and of −100 and −100 gives −128. Audio and image code uses it, since a sample that is too loud should clip
and not turn into a very quiet one.

The definition:

```python
@irdl_op_definition
class SatAddOp(IRDLOperation):
    name = "sat.add"

    lhs = operand_def(i8)
    rhs = operand_def(i8)
    res = result_def(i8)

    traits = traits_def(Pure())

    assembly_format = "$lhs `,` $rhs attr-dict"


Sat = Dialect("sat", [SatAddOp], [])
```

It is a declaration, not code:

- **`name`** is the operation's name. The part before the dot is the dialect.
- **`operand_def(i8)`**, twice, says there are two operands and that each must have type `i8`.
- **`result_def(i8)`** says there is one result, of type `i8`.
- **`traits_def(Pure())`** makes the promise from section 4: no side effects.
- **`assembly_format`** describes the custom syntax: the two operands with a comma between them.

`sat_demo.mlir` uses it:

```mlir
func.func @demo(%a : i8, %b : i8) -> i8 {
  %zero = arith.constant 0 : i8
  %x = sat.add %a, %zero
  %y = sat.add %x, %b
  %unused = sat.add %b, %b
  func.return %y : i8
}
```

`xopt` does not know this dialect. `satopt` does, because `sat.py` ends by registering the dialect with a copy of the
tool:

```powershell
satopt sat_demo.mlir --print-op-generic
```

```mlir
    %x = "sat.add"(%a, %zero) : (i8, i8) -> i8
```

### The verifier comes for free

The declaration says the operands must be `i8`. `06_bad_sat.mlir` uses the operation on `i32`, written in the generic
syntax so that it parses:

```powershell
satopt 06_bad_sat.mlir --verify-diagnostics
```

```text
operand 'lhs' at position 0 does not verify:
Expected attribute i8 but got i32
```

Nobody wrote that check. It was derived from the declaration.

This is how operations are defined in real MLIR too. There the declaration is written in a language called TableGen
(the format is known as ODS), and C++ is generated from it. The content is the same: operands, results, types,
traits, syntax.

For verification, the declaration is the operation's **typing rule**. In a Lean model it becomes the type of a
constructor. One common choice is to index operations by their result type (`op : ty → Type`), so that an ill-typed
program cannot even be written.

## 9. Your own dialect: the meaning

The declaration says what a well-formed `sat.add` looks like, and nothing about what it computes. The tool has no
idea yet that it is an addition.

`sat.py` gives it a meaning by telling the interpreter how to run it:

```python
def saturate(n: int) -> int:
    return max(-128, min(127, n))


@register_impls
class SatFunctions(InterpreterFunctions):
    @impl(SatAddOp)
    def run_add(self, interpreter, op, args):
        a = args[0].value.data
        b = args[1].value.data
        return (IntegerAttr(saturate(a + b), i8),)
```

It takes the values of the two operands and returns the value of the result. This function *is* the semantics of
`sat.add`, in executable form. Everything that comes later, whether a rewrite is valid or a lowering correct, is a
statement about this function.

In a Lean model it would be one case of an evaluation function, with one case for each operation.

Notice what is missing in real MLIR. The C++ implementation has no such function for most operations. An operation's
meaning is written down in English in its documentation, and is implicit in the passes that transform it. Supplying
precise semantics is the first task of any effort to verify MLIR, and a large part of the work.

## 10. Your own dialect: a rewrite pattern

Adding zero changes nothing, so `sat.add %a, %zero` can be replaced by `%a`. In MLIR a local replacement like this is
a **rewrite pattern**:

```python
class AddZero(RewritePattern):
    @op_type_rewrite_pattern
    def match_and_rewrite(self, op: SatAddOp, rewriter: PatternRewriter):
        if is_zero(op.rhs):
            rewriter.replace(op, [], [op.lhs])
        elif is_zero(op.lhs):
            rewriter.replace(op, [], [op.rhs])
```

A pattern has two halves:

- **Match.** The type of the parameter `op` says that it applies to `sat.add` operations. The helper `is_zero` then
  looks at where an operand came from (`value.owner` is the operation that defined it) and checks that it is
  `arith.constant 0`.
- **Rewrite.** `rewriter.replace(op, [], [op.lhs])` removes the operation, inserts no new ones (the empty list), and
  makes everything that used its result use `op.lhs` instead.

A pass applies patterns across a whole module until none of them matches any more:

```python
class SatSimplifyPass(ModulePass):
    name = "sat-simplify"

    def apply(self, ctx, op):
        PatternRewriteWalker(AddZero()).rewrite_module(op)
```

Run it:

```powershell
satopt sat_demo.mlir -p sat-simplify
```

```mlir
builtin.module {
  func.func @demo(%a: i8, %b: i8) -> i8 {
    %zero = arith.constant 0 : i8
    %y = sat.add %a, %b
    %unused = sat.add %b, %b
    func.return %y : i8
  }
}
```

`%x` is gone and `%y` uses `%a` directly. The constant and `%unused` are still there, since removing them is not this
pattern's job. The generic pass does it:

```powershell
satopt sat_demo.mlir -p "sat-simplify,dce"
```

```mlir
builtin.module {
  func.func @demo(%a: i8, %b: i8) -> i8 {
    %y = sat.add %a, %b
    func.return %y : i8
  }
}
```

`dce` has never heard of `sat.add`. It removed `%unused` because of the one word `Pure` in the declaration. Delete
`traits = traits_def(Pure())` from `sat.py`, run this again, and `%unused` stays.

### What would you prove?

The pattern is correct if the replacement computes the same value:

```text
for all a : i8,   saturate(a + 0) = a
```

This is true because `a` is already between −128 and 127. It is a one-line proof, and it uses the semantics from
section 9 and nothing else.

Most of MLIR's optimizations are patterns like this one, and each is a small theorem of this kind. Some rules that
look just as obvious are false. Exercise 5 has one.

## 11. Your own dialect: a lowering

No processor targeted here has a saturating add, so `sat.add` must become ordinary arithmetic before code
generation. The idea: do the addition in 16 bits, where it cannot overflow, clamp the result to the 8-bit range, and
narrow it back.

```python
class LowerAdd(RewritePattern):
    @op_type_rewrite_pattern
    def match_and_rewrite(self, op: SatAddOp, rewriter: PatternRewriter):
        a = arith.ExtSIOp(op.lhs, i16)
        b = arith.ExtSIOp(op.rhs, i16)
        total = arith.AddiOp(a, b)
        low = arith.ConstantOp.from_int_and_width(-128, 16)
        high = arith.ConstantOp.from_int_and_width(127, 16)
        at_least_low = arith.MaxSIOp(total, low)
        clamped = arith.MinSIOp(at_least_low, high)
        result = arith.TruncIOp(clamped, i8)
        rewriter.replace(op, [a, b, total, low, high, at_least_low, clamped, result])
```

A lowering is a rewrite pattern like any other. This one replaces one operation with eight. The result of the last
one stands in for the result of the `sat.add`.

```powershell
satopt sat_demo.mlir -p "sat-simplify,dce,lower-sat"
```

```mlir
builtin.module {
  func.func @demo(%a: i8, %b: i8) -> i8 {
    %y = arith.extsi %a : i8 to i16
    %y_1 = arith.extsi %b : i8 to i16
    %y_2 = arith.addi %y, %y_1 : i16
    %y_3 = arith.constant -128 : i16
    %y_4 = arith.constant 127 : i16
    %y_5 = arith.maxsi %y_2, %y_3 : i16
    %y_6 = arith.minsi %y_5, %y_4 : i16
    %y_7 = arith.trunci %y_6 : i16 to i8
    func.return %y_7 : i8
  }
}
```

The program no longer mentions `sat`. It is plain `arith`, and the passes from section 7 could take it on to RISC-V.

### Is it right?

The claim is:

```text
for all a b : i8,   run(lowered)(a, b) = run(original)(a, b)
```

An `i8` has 256 values, so there are 65,536 pairs of inputs, few enough to try them all. `sat_check.py` does that. It
builds a function containing one `sat.add`, makes a lowered copy, and runs both in the interpreter on every pair:

```powershell
xpy sat_check.py
```

```text
all 65536 input pairs agree
```

It takes about twenty seconds. For this operation that is a complete check, as good as a proof.

Now consider the same operation on `i64`. There are 2¹²⁸ pairs of inputs, and no amount of testing covers them. And
the claim as stated is about one function with one `sat.add` in it. What you actually want is stronger: *for every
program, the lowered program behaves as the original does*. That is a statement about all programs, and it needs a
proof by induction over the structure of programs. This is the job of a proof assistant.

## 12. From here to verification

Everything in `sat.py` has a counterpart in a development in a proof assistant such as Lean or Rocq:

| In `sat.py` | In a formal model |
|---|---|
| `SatAddOp`, the declaration | A constructor of an inductive type of operations |
| The operand and result types in it | The type of that constructor, or a separate typing judgment |
| `run_add`, the interpreter function | A case of an evaluation function |
| The trait `Pure` | A lemma about that case: it changes nothing but its result |
| `AddZero`, a rewrite pattern | A function on programs, with a theorem that it preserves evaluation |
| `LowerAdd`, a lowering | A translation between two languages, with a theorem relating their evaluations |
| `sat_check.py` | The statement of that theorem, tested instead of proved |
| The dialect `Sat` | One independent piece of the model: constructors, cases and lemmas |
| Loading `arith`, `func` and `sat` together | Combining those pieces into one language |

The last two rows are where MLIR is hard for a proof assistant. An MLIR program mixes dialects written by different
people, and a generic pass such as `dce` has to be correct for all of them, including ones written later. In a proof
assistant, the type of operations is normally one closed inductive type, so adding `sat.add` means editing that type
and every function and proof about it. What you want instead is for the `sat` dialect to contribute its constructor,
its case of the evaluation function and its lemma for `Pure`, and for the proof that `dce` is correct to apply to it
without being touched. This is a form of the *expression problem*. One line of work on it is family polymorphism for
proof assistants: see *Extensible Metatheory Mechanization via Family Polymorphism* (PLDI 2023) and *Certified
Compilers à la Carte* (PLDI 2025).

The first difficulty you will meet in a model is the shape of the data. Operations contain regions, regions contain
blocks, and blocks contain operations, so the three types are mutually recursive through lists. Every function and
every induction has to follow that shape.

Things that make the real problem harder than this tutorial, each of which you have now seen once:

- **Poison and undefined behaviour.** Correctness is refinement, not equality (LLVM tutorial, section 8).
- **Regions whose meaning depends on their owner.** There is no single rule for running a region (section 6).
- **Dominance.** A pass must leave every use dominated by its definition (LLVM tutorial, section 6).
- **Memory.** Operations with side effects are not `Pure`, and their order matters (LLVM tutorial, section 7).
- **Loops.** A program may not terminate, so an evaluation function cannot be an ordinary total function.

## 13. What is different in real MLIR

xDSL shares MLIR's textual format and concepts, so what you learned about operations, regions, blocks, dialects,
traits, patterns and lowering is how MLIR works. These things differ:

- **Language.** MLIR is C++. Operations are declared in TableGen (ODS), and patterns are written in C++ or in
  TableGen. The Python in `sat.py` would be several files there.
- **Tools.** The command is `mlir-opt`, with flags such as `--canonicalize` and `--convert-scf-to-cf`. Many pass
  names are the same, and some are not.
- **Dialects and passes.** Each side has some that the other lacks. The `riscv` dialects of section 7 exist only in
  xDSL. MLIR normally leaves through its `llvm` dialect and lets LLVM generate the machine code.
- **Checks.** xDSL is more lenient in places. `05_bad_order.mlir` uses a value on the line before its definition,
  and `xopt 05_bad_order.mlir` accepts it. MLIR's verifier checks dominance and rejects it.
- **The interpreter.** `xrun` is an xDSL feature. MLIR runs a program by lowering it to LLVM IR and running that.

When you need the real thing, the two best next steps are the
[MLIR Language Reference](https://mlir.llvm.org/docs/LangRef/), which is short and precise, and the
[Toy tutorial](https://mlir.llvm.org/docs/Tutorials/Toy/), which builds a dialect in C++. After this tutorial both
will be mostly familiar ground.

## Exercises

Solutions are in `solutions\`. Try each one before you look.

**1. Maximum, with blocks.** Write `mymax.mlir`, defining `@mymax(%a : i32, %b : i32) -> i32`, with `arith.cmpi sgt`,
a `cf.cond_br` and a block that takes an argument. Run it:

```powershell
xrun mymax.mlir --symbol mymax --args "3 : i32, 9 : i32" --verbose
```

It can be done with two blocks.

**2. Absolute value, structured.** Rewrite `03_blocks.mlir` with `scf.if` in place of blocks. The syntax is:

```mlir
%r = scf.if %condition -> (i32) {
  ...
  scf.yield %value : i32
} else {
  ...
  scf.yield %other : i32
}
```

Run it with `xrun`. Then lower it with `-p convert-scf-to-cf` and compare the result with `03_blocks.mlir`.

**3. Break the lowering.** In `sat.py`, remove the upper clamp from `LowerAdd`: delete the line that defines
`clamped`, pass `at_least_low` to `TruncIOp`, and take `clamped` out of the list at the end. Predict the first pair of
inputs on which `xpy sat_check.py` will report a mismatch, and what the two results will be. Then run it. Put the
line back afterwards.

<details>
<summary>Answer</summary>

```text
MISMATCH at a=1, b=127: sat.add gives 127 : i8, lowered gives -128 : i8
```

The check tries `a` from −128 upward. With the lower clamp still in place, the first failure is the first sum above
127, which is 1 + 127 = 128. Cut down to 8 bits, 128 is −128.

</details>

**4. Subtraction.** Add `sat.sub` to the dialect: the operation, its interpreter function, and its lowering. Check
the lowering on all pairs of inputs. `solutions\sat_sub.py` is one way to do it.

**5. A rule that is false.** For `arith.addi`, the rewrite `(a + b) + c → a + (b + c)` is valid. Is it valid for
`sat.add`? Find a counterexample by hand, or write a few lines of Python with the function `saturate` from `sat.py`
to search for one.

<details>
<summary>Answer</summary>

It is not valid. Take a = 100, b = 100, c = −100. Then (a + b) + c is 127 + (−100) = 27, and a + (b + c) is
100 + 0 = 100.

Reassociation is one of the most common rewrites in a compiler. An optimizer that applied it to `sat.add`, because it
is "an add", would be wrong. A proof would have caught it: the theorem cannot be proved, and the failed proof attempt
leads to the counterexample.

</details>

**6. A second pattern.** When one `sat.add` feeds another, the lowered code narrows a value to 8 bits with
`arith.trunci` and at once widens it back to 16 with `arith.extsi`. Think of a rewrite that removes that round trip.
It is not valid for every value, so say what you would need to know about the value, and how a pass could know it.
This one has no solution file. It is the kind of question that verifying a real pass raises.

## Quick reference

| Syntax | Meaning |
|---|---|
| `%name` | An SSA value |
| `@name` | A symbol, such as a function |
| `^name` | A block |
| `^name(%x : i32)` | A block with an argument |
| `!dialect.type` | A type defined by a dialect |
| `#dialect.attr` | An attribute defined by a dialect |
| `i32`, `i1`, `index`, `f64` | Built-in types |
| `dialect.op` | An operation, in custom syntax |
| `"dialect.op"(...) : (...) -> ...` | An operation, in generic syntax |
| `({ ... })` | A region, in generic syntax |
| `<{ key = value }>` | Properties, in generic syntax |

| Command | Use |
|---|---|
| `xopt f.mlir` | Parse, check and print |
| `xopt f.mlir --print-op-generic` | Print in generic syntax |
| `xopt f.mlir -p "a,b"` | Run passes `a` then `b` |
| `xopt f.mlir -p "a,b" --print-between-passes` | Also print the program after each pass |
| `xopt f.mlir -o out.mlir` | Write the result to a file |
| `xopt --help` | List every pass |
| `xrun f.mlir --symbol name --args "1 : i32" --verbose` | Interpret a function and print its result |
