# MLIR by hand

A hands-on tutorial for MLIR: reading it, running passes on it, lowering it to LLVM IR and to machine code, and
defining a dialect of your own in TableGen and C++ with a rewrite, a lowering and a correctness check. It is written
toward one goal, which is to prepare you to *verify* MLIR dialects and passes, so it keeps asking "what would you have
to prove here?".

Do the LLVM tutorial in `..\1-llvm` first. This one assumes you know SSA, basic blocks, phi nodes, dominance and
poison from there.

Plan on three to four hours. Every command here was run with MLIR 21.1.8 on Windows, and the output shown is what it
printed.

**What you will be able to do at the end**

- Read MLIR in both its generic and its custom syntax.
- Explain operations, regions, blocks, block arguments and dialects.
- Lower a structured loop to a control-flow graph, to LLVM IR and to x86 assembly, and run it.
- Define a dialect the way MLIR projects do: an operation in TableGen, a rewrite pattern and a lowering in C++.
- State what "this pass is correct" means, test it by brute force, and say what the proof would need.

## Setup

This tutorial uses the real MLIR tools: `mlir-opt` and its companions, built from the LLVM project. Building them
yourself takes hours, so the setup installs a ready-made build from [conda-forge](https://conda-forge.org) instead.
The commands are for PowerShell on Windows.

**1. Install the tools.** You need a conda package manager. [micromamba](https://mamba.readthedocs.io) is a single
small program:

```powershell
winget install Mamba.Micromamba
```

Open a new PowerShell window so that the `micromamba` command is found, and create an environment named `mlir`:

```powershell
micromamba create -n mlir -c conda-forge mlir=21.1.8 zlib libxml2-devel
```

This downloads about 800 MB and uses about 4 GB of disk. The version is pinned so that your output matches the text.
The two extra packages are needed only to build the dialect in section 8.

**2. Load them.** Open PowerShell in this folder (`2-mlir`) and run:

```powershell
. .\setup.ps1
```

The line starts with a dot and a space. It puts the tools on the `PATH` for this session, so run it again in each new
window. You now have:

| Command | What it does |
|---|---|
| `mlir-opt file.mlir` | Parse a file, check it, run passes on it, print the result. |
| `mlir-translate` | Convert between MLIR and other formats. Here: MLIR to LLVM IR. |
| `mlir-runner` | Compile lowered MLIR in memory and call a function in it. |
| `opt`, `llc` | LLVM's optimizer and its code generator, which the LLVM tutorial had to do without. |
| `mlir-run file.mlir` | A helper from `setup.ps1`: lower a file, run its `@main`, print the result. |
| `mlir-to-ll file.mlir` | A helper from `setup.ps1`: lower a file all the way to LLVM IR. |

If you have built MLIR from source, you can use that build instead of the conda one. Set `$env:MLIR_BUILD` to its
build folder (the one that contains `bin\mlir-opt.exe`) before you run `setup.ps1`. For the output to match the text,
build the `llvmorg-21.1.8` tag.

Section 7 explains what the two helpers do. Section 8 adds one more command, `sat-opt`, which you build yourself.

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

Run it through `mlir-opt` with no passes. It parses the file, checks it, and prints it back:

```powershell
mlir-opt 01_add.mlir
```

```mlir
module {
  func.func @add(%arg0: i32, %arg1: i32) -> i32 {
    %0 = arith.addi %arg0, %arg1 : i32
    return %0 : i32
  }
}
```

Three things changed, and none of them matters:

- **The names are gone.** `%a` became `%arg0` and `%sum` became `%0`. As in LLVM, a name is only a label for a value.
  MLIR does not store it, and the printer invents new ones.
- **There is a `module` around the function.** A file always holds one module. If you leave it out, the parser adds it.
- **`func.return` is printed as `return`.** Inside a function, the `func.` prefix may be dropped.

Now print the same file in MLIR's **generic syntax**:

```powershell
mlir-opt 01_add.mlir --mlir-print-op-generic
```

```mlir
"builtin.module"() ({
  "func.func"() <{function_type = (i32, i32) -> i32, sym_name = "add"}> ({
  ^bb0(%arg0: i32, %arg1: i32):
    %0 = "arith.addi"(%arg0, %arg1) <{overflowFlags = #arith.overflow<none>}> : (i32, i32) -> i32
    "func.return"(%0) : (i32) -> ()
  }) : () -> ()
}) : () -> ()
```

This is what the file really contains. Every line has the same shape:

```text
results = "name"(operands) <{properties}> (regions) : (operand types) -> result types
```

Take the add:

```mlir
%0 = "arith.addi"(%arg0, %arg1) <{overflowFlags = #arith.overflow<none>}> : (i32, i32) -> i32
```

- **`%0`** is its one result.
- **`"arith.addi"`** is its name.
- **`(%arg0, %arg1)`** are its operands.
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
particular operation. Each operation may define one. The generic syntax always works, for every operation.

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

Types are also open-ended. `i32` is a built-in type, and a dialect can define its own.

As in LLVM, nothing is converted implicitly. `05_bad_types.mlir` adds an `i32` to an `i64`:

```powershell
mlir-opt 05_bad_types.mlir
```

```text
05_bad_types.mlir:2:25: error: use of value '%b' expects different type than prior uses: 'i32' vs 'i64'
  %sum = arith.addi %a, %b : i32
                        ^
05_bad_types.mlir:1:26: note: prior use here
func.func @bad(%a : i32, %b : i64) -> i32 {
                         ^
```

The dominance rule from the LLVM tutorial holds here too. `05_bad_order.mlir` uses a value on the line before its
definition:

```powershell
mlir-opt 05_bad_order.mlir
```

```text
05_bad_order.mlir:2:8: error: operand #1 does not dominate this use
  %y = arith.addi %a, %later : i32
       ^
```

Both checks are done by the **verifier**, which `mlir-opt` runs after parsing and after every pass. A pass that
produces ill-formed code is caught at once.

## 3. Dialects

A **dialect** is a named group of operations, types and attributes. The prefix before the dot is the dialect:

| Dialect | What is in it |
|---|---|
| `builtin` | The module, and the basic types such as `i32` and `index` |
| `func` | Functions, calls and returns |
| `arith` | Arithmetic on integers and floats |
| `cf` | Unstructured control flow: branches between blocks |
| `scf` | Structured control flow: `for`, `if`, `while` |
| `llvm` | A copy of LLVM IR's instructions, as MLIR operations |

The file above already mixes three dialects, and that is normal. A program in MLIR is whatever mixture of dialects
suits the stage of compilation it is at.

LLVM IR, seen from here, is one fixed dialect. The `llvm` dialect mirrors it, and that is how MLIR programs leave for
LLVM. You will do that in section 7.

`mlir-opt --help` begins with the list of dialects it knows, about fifty of them. Most serve machine learning and
numerical code: `tensor`, `linalg`, `tosa`, `sparse_tensor`, `gpu`.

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

A pass is a flag to `mlir-opt`. Run one:

```powershell
mlir-opt 02_cleanup.mlir --canonicalize
```

```mlir
module {
  func.func @cleanup(%arg0: i32, %arg1: i32) -> i32 {
    %c5_i32 = arith.constant 5 : i32
    %0 = arith.muli %arg0, %arg1 : i32
    %1 = arith.muli %arg0, %arg1 : i32
    %2 = arith.addi %0, %1 : i32
    %3 = arith.addi %2, %c5_i32 : i32
    return %3 : i32
  }
}
```

`canonicalize` applies each operation's own simplification rules. It replaced `%x + 0` with `%x`, computed `2 + 3`,
and dropped what was left unused, including `%unused`. It did not notice that the two multiplications are the same.
Add a second pass:

```powershell
mlir-opt 02_cleanup.mlir --canonicalize --cse
```

```mlir
    %c5_i32 = arith.constant 5 : i32
    %0 = arith.muli %arg0, %arg1 : i32
    %1 = arith.addi %0, %0 : i32
    %2 = arith.addi %1, %c5_i32 : i32
```

`cse` is *common subexpression elimination*: two operations with the same name, operands and properties compute the
same value, so one of them can go.

Passes run in the order you write them. Try `--cse` alone to see what it does without `canonicalize`. To watch a
pipeline step by step, add `--mlir-print-ir-after-all`, which prints the program after each pass.

Unlike Clang, `mlir-opt` has no `-O2`. There is no default pipeline. Every compiler built on MLIR chooses its own
passes and their order, because every compiler has different dialects.

### How a pass can work on operations it has never seen

`canonicalize` and `cse` are not written for `arith`. They work on any operation from any dialect, and yet the set of
operations is open. How can a pass know that it is safe to delete an operation it knows nothing about?

The answer is **traits**. An operation's definition can declare facts about it. The one that matters here is called
`Pure`: the operation has no side effects, and its results depend only on its operands. A pass may delete an unused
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
form in section 1, where the body starts with `^bb0(%arg0: i32, %arg1: i32):`.

Look at the generic form of this file with `mlir-opt 03_blocks.mlir --mlir-print-op-generic`. The conditional branch
is:

```mlir
"cf.cond_br"(%3, %arg0)[^bb1, ^bb2] <{operandSegmentSizes = array<i32: 1, 0, 1>}> : (i1, i32) -> ()
```

The blocks in square brackets are its **successors**, the last part of an operation in the table of section 2. A
block must end in a **terminator**, an operation that passes control on. `cf.br`, `cf.cond_br` and `func.return` are
terminators.

The file ends with a second function, `@main`, which calls `@myabs` with −7. Run it:

```powershell
mlir-run 03_blocks.mlir
```

```text
7
```

`mlir-run` lowers the file, compiles it in memory, calls `@main` and prints what it returns. Change the constant in
`@main` and run it again. Section 7 shows what the helper does.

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
mlir-opt 04_loop.mlir --mlir-print-op-generic
```

```mlir
    %2 = "scf.for"(%0, %arg0, %1, %0) ({
    ^bb0(%arg1: index, %arg2: index):
      %3 = "arith.addi"(%arg2, %arg1) <{overflowFlags = #arith.overflow<none>}> : (index, index) -> index
      "scf.yield"(%3) : (index) -> ()
    }) : (index, index, index, index) -> index
```

`scf.for` takes four operands, the bounds, the step and the starting value, and returns one result. Between the
operands and the types, in `({ ... })`, it holds a **region**.

A region is a list of blocks owned by an operation. This one has a single block with two arguments, the counter and
the carried value. The body of a function is a region as well, which is why `func.func` looked the same way in
section 1.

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

The file's `@main` calls `@sum_to` with 5. Its result is 64 bits wide, so tell the helper:

```powershell
mlir-run 04_loop.mlir -Result i64
```

```text
10
```

## 7. Lowering

A structured loop is convenient to optimize, but a processor has only jumps. **Lowering** rewrites operations of one
dialect into operations of a dialect nearer to the machine:

```powershell
mlir-opt 04_loop.mlir --convert-scf-to-cf
```

```mlir
  func.func @sum_to(%arg0: index) -> index {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    cf.br ^bb1(%c0, %c0 : index, index)
  ^bb1(%0: index, %1: index):  // 2 preds: ^bb0, ^bb2
    %2 = arith.cmpi slt, %0, %arg0 : index
    cf.cond_br %2, ^bb2, ^bb3
  ^bb2:  // pred: ^bb1
    %3 = arith.addi %1, %0 : index
    %4 = arith.addi %0, %c1 : index
    cf.br ^bb1(%4, %3 : index, index)
  ^bb3:  // pred: ^bb1
    return %1 : index
  }
```

The `scf.for` is gone. In its place are three blocks and the branches between them: `^bb1` tests the counter, `^bb2`
is the body, `^bb3` is the exit. The two block arguments of `^bb1` are the counter and the running total.

Only the `scf` operation changed. The `arith` and `func` operations were left alone, because this pass does not
concern them. That is **progressive lowering**: each pass removes one dialect, or one operation, and the program
moves down a level at a time.

### Down to the `llvm` dialect

One more pass replaces every remaining dialect with the `llvm` dialect:

```powershell
mlir-opt 04_loop.mlir --convert-scf-to-cf --convert-to-llvm
```

```mlir
  llvm.func @sum_to(%arg0: i64) -> i64 {
    %0 = llvm.mlir.constant(0 : index) : i64
    %1 = llvm.mlir.constant(1 : index) : i64
    llvm.br ^bb1(%0, %0 : i64, i64)
  ^bb1(%2: i64, %3: i64):  // 2 preds: ^bb0, ^bb2
    %4 = llvm.icmp "slt" %2, %arg0 : i64
    llvm.cond_br %4, ^bb2, ^bb3
  ^bb2:  // pred: ^bb1
    %5 = llvm.add %3, %2 : i64
    %6 = llvm.add %2, %1 : i64
    llvm.br ^bb1(%6, %5 : i64, i64)
  ^bb3:  // pred: ^bb1
    llvm.return %3 : i64
  }
```

This is still MLIR: operations, blocks with arguments, the same file format. But each operation now stands for
exactly one LLVM instruction, and `index` has become `i64`, since this is a 64-bit machine.

### Out of MLIR

`mlir-translate` writes that program out as actual LLVM IR. The helper `mlir-to-ll` runs all three steps:

```powershell
mlir-to-ll 04_loop.mlir
```

```llvm
define i64 @sum_to(i64 %0) {
  br label %2

2:                                                ; preds = %6, %1
  %3 = phi i64 [ %8, %6 ], [ 0, %1 ]
  %4 = phi i64 [ %7, %6 ], [ 0, %1 ]
  %5 = icmp slt i64 %3, %0
  br i1 %5, label %6, label %9

6:                                                ; preds = %2
  %7 = add i64 %4, %3
  %8 = add i64 %3, 1
  br label %2

9:                                                ; preds = %2
  ret i64 %4
}
```

You can read this from the LLVM tutorial. The two block arguments of `^bb1` have become two phi nodes, which is the
translation section 5 promised. Compare with `..\1-llvm\solutions\sum_to.ll`: it is the same program.

The helper is these two commands joined by a pipe. Open `setup.ps1` to see it:

```powershell
mlir-opt 04_loop.mlir --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts |
    mlir-translate --mlir-to-llvmir
```

The extra pass, `reconcile-unrealized-casts`, removes temporary type conversions that the lowering passes leave for
each other.

### LLVM takes over

From here it is LLVM's job, and you now have its tools. Hand the IR to the optimizer:

```powershell
mlir-to-ll 04_loop.mlir | opt -S -O2
```

```llvm
define i64 @sum_to(i64 %0) local_unnamed_addr #0 {
  %2 = icmp sgt i64 %0, 0
  br i1 %2, label %.lr.ph.preheader, label %._crit_edge

.lr.ph.preheader:                                 ; preds = %1
  %3 = add nsw i64 %0, -1
  %4 = zext nneg i64 %3 to i65
  %5 = add nsw i64 %0, -2
  %6 = zext i64 %5 to i65
  %7 = mul i65 %4, %6
  %8 = lshr i65 %7, 1
  %9 = trunc nuw i65 %8 to i64
  %10 = add i64 %0, %9
  %11 = add i64 %10, -1
  br label %._crit_edge

._crit_edge:                                      ; preds = %.lr.ph.preheader, %1
  %.lcssa = phi i64 [ 0, %1 ], [ %11, %.lr.ph.preheader ]
  ret i64 %.lcssa
}
```

The loop is gone. LLVM recognized the sum 0 + 1 + … + (n − 1) and replaced it with a formula: a multiplication and a
shift, with no branch back. (It multiplies in 65 bits so that the product cannot overflow before it is halved.)
Further down in the output, `@main` has become `ret i64 10`.

Or hand it to the code generator for assembly:

```powershell
mlir-to-ll 04_loop.mlir | llc --x86-asm-syntax=intel -o -
```

```asm
sum_to:                                 # @sum_to
	xor	edx, edx
	xor	eax, eax
	cmp	rdx, rcx
	jge	.LBB0_3
.LBB0_2:                                # =>This Inner Loop Header: Depth=1
	add	rax, rdx
	inc	rdx
	cmp	rdx, rcx
	jl	.LBB0_2
.LBB0_3:
	ret
```

That is the part of the output for `sum_to`, with the assembler directives left out. `llc` generates code without
running the optimizer first, so this is the loop as written.

That is the whole route, and every stage of it was a program you could print:

```text
scf.for  →  blocks and cf.br  →  llvm dialect  →  LLVM IR  →  optimized LLVM IR  →  x86
(mlir-opt)     (mlir-opt)       (mlir-translate)    (opt)          (llc)
```

`mlir-run` follows the same route and ends in `mlir-runner`, which compiles the result in memory and calls `@main`.

CompCert does the same thing with a fixed chain: Cminor, RTL, LTL, Linear, Mach, Asm, each a separate language with
its own definition. MLIR makes each level a dialect in one framework.

### Did the meaning survive?

`mlir-run 04_loop.mlir -Result i64` printed 10, and the structured loop adds up to 10 by hand. One input agreeing is
a test, not a proof. The claim you would want is: *for every `n`, the lowered function returns what the original
returns.* Section 11 comes back to this.

## 8. Your own dialect: the operation

The rest of the tutorial builds a small dialect, in the folder `sat`. It has three files:

| File | What it is |
|---|---|
| `sat\SatOps.td` | The dialect and its operation, declared in TableGen |
| `sat\sat-opt.cpp` | A rewrite pattern, a lowering, and a `main`, in C++. About 150 lines. |
| `sat\CMakeLists.txt` | How to build them against the installed MLIR |

This is how a dialect is written in any MLIR project, cut down to the minimum. Open the first two files next to this
text. `sat-opt.cpp` is in the order of the next four sections.

The dialect is called `sat` and has one operation, **saturating addition** on 8-bit signed integers. An ordinary
8-bit add wraps around: 100 + 100 gives −56. A saturating add sticks at the bound instead: `sat.add` of 100 and 100
gives 127, and of −100 and −100 gives −128. Audio and image code uses it, since a sample that is too loud should clip
and not turn into a very quiet one.

### The declaration

`SatOps.td`, without its comments:

```tablegen
def Sat_Dialect : Dialect {
  let name = "sat";
  let cppNamespace = "::sat";
}

def Sat_AddOp : Op<Sat_Dialect, "add", [Pure]> {
  let arguments = (ins I8:$lhs, I8:$rhs);
  let results = (outs I8:$res);

  let assemblyFormat = "$lhs `,` $rhs attr-dict";

  let hasCanonicalizer = 1;
}
```

The language is **TableGen**, and this way of describing operations is called **ODS** (operation definition
specification). It is a declaration, not code:

- **`Op<Sat_Dialect, "add", [Pure]>`** names the operation `sat.add` and lists its traits. `Pure` is the promise from
  section 4: no side effects.
- **`arguments`** says there are two operands, called `lhs` and `rhs`, and that each must have type `i8`.
- **`results`** says there is one result, of type `i8`.
- **`assemblyFormat`** describes the custom syntax: the two operands with a comma between them. The types need not be
  written, since they can only be `i8`.
- **`hasCanonicalizer`** says the operation has rewrite patterns to offer to the `canonicalize` pass (section 10).

A tool called `mlir-tblgen` reads this file and generates C++ from it: a class `sat::AddOp` with accessors such as
`getLhs()`, a parser and a printer for the custom syntax, and a verifier. `sat-opt.cpp` includes the generated code
near its top, and registers the operation with the dialect.

### Building it

You need the C++ compiler from Visual Studio 2022 (or its Build Tools, with the "Desktop development with C++"
workload), plus CMake and Ninja, which come with it.

```powershell
.\build.ps1
```

```text
[1/8] Building SatOps.cpp.inc...
...
[7/8] Building CXX object CMakeFiles\sat-opt.dir\sat-opt.cpp.obj
[8/8] Linking CXX executable sat-opt.exe

Built ...\2-mlir\sat\build\sat-opt.exe
```

The first six steps are `mlir-tblgen` generating C++ from `SatOps.td`. The whole build takes under a minute, and a
rebuild after an edit takes about ten seconds.

The result, `sat-opt`, is a small `mlir-opt`: the same command-line tool, made from the same library, knowing the
dialects `func`, `arith`, `cf`, `scf` and now `sat`. `setup.ps1` has already put it on your `PATH`.

### Using it

`sat_demo.mlir`:

```mlir
func.func @demo(%a : i8, %b : i8) -> i8 {
  %zero = arith.constant 0 : i8
  %x = sat.add %a, %zero
  %y = sat.add %x, %b
  %unused = sat.add %b, %b
  func.return %y : i8
}
```

The stock tool has never heard of this dialect:

```powershell
mlir-opt sat_demo.mlir
```

```text
sat_demo.mlir:3:8: error: Dialect `sat' not found for custom op 'sat.add'
```

Yours has:

```powershell
sat-opt sat_demo.mlir --mlir-print-op-generic
```

```mlir
    %1 = "sat.add"(%arg0, %0) : (i8, i8) -> i8
```

### The verifier comes for free

The declaration says the operands must be `i8`. `06_bad_sat.mlir` uses the operation on `i32`, written in the generic
syntax so that it parses:

```powershell
sat-opt 06_bad_sat.mlir
```

```text
06_bad_sat.mlir:2:8: error: 'sat.add' op operand #0 must be 8-bit signless integer, but got 'i32'
  %r = "sat.add"(%a, %b) : (i32, i32) -> i32
       ^
```

Nobody wrote that check. It was generated from the declaration.

("Signless" means what it meant in LLVM: an `i8` is eight bits, and whether they are read as signed is decided by
each operation, not by the type.)

For verification, the declaration is the operation's **typing rule**. In a Lean model it becomes the type of a
constructor. One common choice is to index operations by their result type (`op : ty → Type`), so that an ill-typed
program cannot even be written.

## 9. Your own dialect: the meaning

The declaration says what a well-formed `sat.add` looks like. It says nothing about what the operation computes.
MLIR has no idea that it is an addition.

Look through `SatOps.td` and `sat-opt.cpp` for the place where saturation is defined. The only candidates are:

- **The `description` in `SatOps.td`.** It is English, for people to read.
- **The lowering in section 11.** It says how to compute the result with other operations.

There is nowhere else to write it down, and that is how MLIR is. An operation's meaning lives in its documentation and
is implicit in the passes that transform it. MLIR has no interpreter that would need a definition, and no place to put
one.

Supplying precise semantics is therefore the first task of any effort to verify MLIR, and a large part of the work.
So write it down now, before anything depends on it. In mathematics:

```text
sat.add(a, b) = max(−128, min(127, a + b))        where a + b is computed without overflow
```

And in C, in `sat_check.c`, which section 11 uses as the reference:

```c
static int reference(int a, int b) {
    int sum = a + b;
    if (sum > 127) return 127;
    if (sum < -128) return -128;
    return sum;
}
```

This function *is* the semantics of `sat.add`. Everything that comes later, whether a rewrite is valid or a lowering
correct, is a statement about it. In a Lean model it would be one case of an evaluation function, with one case for
each operation.

## 10. Your own dialect: a rewrite pattern

Adding zero changes nothing, so `sat.add %a, %zero` can be replaced by `%a`. In MLIR a local replacement like this is
a **rewrite pattern**. From `sat-opt.cpp`:

```cpp
struct AddZero : OpRewritePattern<sat::AddOp> {
  using OpRewritePattern::OpRewritePattern;

  LogicalResult matchAndRewrite(sat::AddOp op,
                                PatternRewriter &rewriter) const override {
    if (matchPattern(op.getRhs(), m_Zero())) {
      rewriter.replaceOp(op, op.getLhs());
      return success();
    }
    if (matchPattern(op.getLhs(), m_Zero())) {
      rewriter.replaceOp(op, op.getRhs());
      return success();
    }
    return failure();
  }
};
```

A pattern has two halves:

- **Match.** `OpRewritePattern<sat::AddOp>` says that it applies to `sat.add` operations. Then
  `matchPattern(op.getRhs(), m_Zero())` asks whether the right operand is a constant zero. It looks at the operation
  that defined the value and checks that it is a constant with value 0.
- **Rewrite.** `rewriter.replaceOp(op, op.getLhs())` removes the operation and makes everything that used its result
  use the left operand instead.

The function returns `success()` if it changed something and `failure()` if the pattern did not match.

All changes go through the `rewriter`. That is how the pass that drives the patterns knows what changed, and which
operations are worth looking at again.

The pattern is handed to MLIR a few lines further down:

```cpp
void sat::AddOp::getCanonicalizationPatterns(RewritePatternSet &patterns,
                                             MLIRContext *context) {
  patterns.add<AddZero>(context);
}
```

This is the function that `hasCanonicalizer = 1` asked for. The `canonicalize` pass calls it for every operation
that has one, collects the patterns, and applies them until none matches. So there is no new pass to write. The
generic pass picks up the dialect's own rules:

```powershell
sat-opt sat_demo.mlir --canonicalize
```

```mlir
module {
  func.func @demo(%arg0: i8, %arg1: i8) -> i8 {
    %0 = sat.add %arg0, %arg1
    return %0 : i8
  }
}
```

Three things happened:

- **`%x` is gone**, by the pattern: the remaining `sat.add` uses `%a` directly.
- **The constant is gone**, because nothing uses it any more.
- **`%unused` is gone**, because `sat.add` is `Pure` and its result was not used.

The pass removed `%unused` without knowing what `sat.add` does. It relied on the one word `Pure` in the declaration.
Exercise 3 has you take the word out and watch `%unused` stay.

### What would you prove?

The pattern is correct if the replacement computes the same value:

```text
for all a : i8,   sat.add(a, 0) = a
```

With the definition from section 9, that is `max(−128, min(127, a + 0)) = a`, which is true because `a` is already
between −128 and 127. It is a one-line proof, and it uses the semantics and nothing else.

Most of MLIR's optimizations are patterns like this one, and each is a small theorem of this kind. Some rules that
look just as obvious are false. Exercise 6 has one.

The promise `Pure` needs a proof of its own: that running `sat.add` changes nothing except its result. For an
operation that only does arithmetic that is immediate. The point is that it is a separate obligation, discharged once
per operation, and the generic pass relies on it.

## 11. Your own dialect: a lowering

No processor has an instruction called `sat.add`, and neither does LLVM IR, so the operation must become ordinary
arithmetic before code generation. The idea: do the addition in 16 bits, where it cannot overflow, clamp the result
to the 8-bit range, and narrow it back.

```cpp
struct LowerAdd : OpRewritePattern<sat::AddOp> {
  using OpRewritePattern::OpRewritePattern;

  LogicalResult matchAndRewrite(sat::AddOp op,
                                PatternRewriter &rewriter) const override {
    Location loc = op.getLoc();
    Type i8 = rewriter.getI8Type();
    Type i16 = rewriter.getI16Type();

    Value a = rewriter.create<arith::ExtSIOp>(loc, i16, op.getLhs());
    Value b = rewriter.create<arith::ExtSIOp>(loc, i16, op.getRhs());
    Value total = rewriter.create<arith::AddIOp>(loc, a, b);
    Value low = rewriter.create<arith::ConstantIntOp>(loc, i16, -128);
    Value high = rewriter.create<arith::ConstantIntOp>(loc, i16, 127);
    Value atLeastLow = rewriter.create<arith::MaxSIOp>(loc, total, low);
    Value clamped = rewriter.create<arith::MinSIOp>(loc, atLeastLow, high);
    rewriter.replaceOpWithNewOp<arith::TruncIOp>(op, i8, clamped);
    return success();
  }
};
```

A lowering is a rewrite pattern like any other. This one always matches, and replaces one operation with eight. Each
`rewriter.create` inserts a new operation just before the `sat.add`. The last line creates the eighth and puts its
result in place of the result of the `sat.add`.

`loc` is the position of the original operation in the source file. New operations inherit it, so that an error
message or a debugger can still point at the line that wrote `sat.add`.

This pattern must not go into `canonicalize`, since it removes the operation that the other patterns are for. It gets
a pass of its own, `LowerSatPass`, which the file registers under the flag `--lower-sat`:

```powershell
sat-opt sat_demo.mlir --canonicalize --lower-sat
```

```mlir
module {
  func.func @demo(%arg0: i8, %arg1: i8) -> i8 {
    %0 = arith.extsi %arg0 : i8 to i16
    %1 = arith.extsi %arg1 : i8 to i16
    %2 = arith.addi %0, %1 : i16
    %c-128_i16 = arith.constant -128 : i16
    %c127_i16 = arith.constant 127 : i16
    %3 = arith.maxsi %2, %c-128_i16 : i16
    %4 = arith.minsi %3, %c127_i16 : i16
    %5 = arith.trunci %4 : i16 to i8
    return %5 : i8
  }
}
```

The program no longer mentions `sat`. It is plain `arith`, so the stock tools can take it the rest of the way. Pipe
it into the route from section 7:

```powershell
sat-opt sat_demo.mlir --canonicalize --lower-sat |
    mlir-opt --convert-to-llvm --reconcile-unrealized-casts |
    mlir-translate --mlir-to-llvmir
```

```llvm
define i8 @demo(i8 %0, i8 %1) {
  %3 = sext i8 %0 to i16
  %4 = sext i8 %1 to i16
  %5 = add i16 %3, %4
  %6 = call i16 @llvm.smax.i16(i16 %5, i16 -128)
  %7 = call i16 @llvm.smin.i16(i16 %6, i16 127)
  %8 = trunc i16 %7 to i8
  ret i8 %8
}
```

Your dialect has been compiled to LLVM IR. `sext` and `trunc` are the widening and narrowing instructions from the
LLVM tutorial, and `llvm.smax` and `llvm.smin` are LLVM's built-in signed maximum and minimum.

Progressive lowering is what made this cheap. You wrote one step, from `sat` to `arith`. Every step below that
already existed.

### Is it right?

The claim is:

```text
for all a b : i8,   run(lowered code)(a, b) = sat.add(a, b)
```

where the right-hand side is the definition from section 9. An `i8` has 256 values, so there are 65,536 pairs of
inputs, few enough to try them all.

`sat_check.mlir` is a function with a single `sat.add`. `sat_check.ps1` lowers it to LLVM IR, links it with
`sat_check.c`, and runs the result. The C program calls the compiled function on every pair and compares it with
`reference`:

```powershell
.\sat_check.ps1
```

```text
all 65536 input pairs agree
```

For this operation that is a complete check, as good as a proof. It also covers more than your pattern: the code that
ran had been through `convert-to-llvm`, `mlir-translate` and Clang as well.

Now consider the same operation on `i64`. There are 2¹²⁸ pairs of inputs, and no amount of testing covers them. And
the claim as stated is about one function with one `sat.add` in it. What you actually want is stronger: *for every
program, the lowered program behaves as the original does*. That is a statement about all programs, and it needs a
proof by induction over the structure of programs. This is the job of a proof assistant.

## 12. From here to verification

Everything in the `sat` folder has a counterpart in a development in a proof assistant such as Lean or Rocq:

| In the `sat` dialect | In a formal model |
|---|---|
| `Sat_AddOp`, the declaration in TableGen | A constructor of an inductive type of operations |
| The operand and result types in it | The type of that constructor, or a separate typing judgment |
| The `description`, and `reference` in `sat_check.c` | A case of an evaluation function. In MLIR this is the part that is missing. |
| The trait `Pure` | A lemma about that case: it changes nothing but its result |
| `AddZero`, a rewrite pattern | A function on programs, with a theorem that it preserves evaluation |
| `LowerAdd`, a lowering | A translation between two languages, with a theorem relating their evaluations |
| `sat_check.ps1` | The statement of that theorem, tested instead of proved |
| The dialect `sat` | One independent piece of the model: constructors, cases and lemmas |
| Registering `arith`, `func` and `sat` in `main` | Combining those pieces into one language |

The last two rows are where MLIR is hard for a proof assistant. An MLIR program mixes dialects written by different
people, and a generic pass such as `canonicalize` has to be correct for all of them, including ones written later. In
a proof assistant, the type of operations is normally one closed inductive type, so adding `sat.add` means editing
that type and every function and proof about it. What you want instead is for the `sat` dialect to contribute its
constructor, its case of the evaluation function and its lemma for `Pure`, and for the proof that dead code
elimination is correct to apply to it without being touched. This is a form of the *expression problem*. One line of
work on it is family polymorphism for proof assistants: see *Extensible Metatheory Mechanization via Family
Polymorphism* (PLDI 2023) and *Certified Compilers à la Carte* (PLDI 2025).

The first difficulty you will meet in a model is the shape of the data. Operations contain regions, regions contain
blocks, and blocks contain operations, so the three types are mutually recursive through lists. Every function and
every induction has to follow that shape.

Things that make the real problem harder than this tutorial, each of which you have now seen once:

- **Semantics that nobody wrote down.** For most operations you must first decide what they mean (section 9).
- **Poison and undefined behaviour.** Correctness is refinement, not equality (LLVM tutorial, section 8).
- **Regions whose meaning depends on their owner.** There is no single rule for running a region (section 6).
- **Dominance.** A pass must leave every use dominated by its definition (section 2).
- **Memory.** Operations with side effects are not `Pure`, and their order matters (LLVM tutorial, section 7).
- **Loops.** A program may not terminate, so an evaluation function cannot be an ordinary total function.

## 13. Where to go next

You have used the real tools and written a dialect the standard way. What is left is breadth:

- **The [MLIR Language Reference](https://mlir.llvm.org/docs/LangRef/)** is short and precise. After this tutorial it
  is mostly familiar ground.
- **The [Toy tutorial](https://mlir.llvm.org/docs/Tutorials/Toy/)** builds a compiler for a small language, with a
  dialect, shape inference, and lowering to LLVM. It is the official introduction.
- **The [dialect documentation](https://mlir.llvm.org/docs/Dialects/)** lists every operation of every built-in
  dialect. This is where the English descriptions that stand in for semantics are.
- **Other ways to write patterns.** `AddZero` is C++. MLIR can also express patterns declaratively, in TableGen
  (DRR) or in a pattern language (PDLL). A declarative pattern is data, which makes it easier to check mechanically.
- **Other ways to define dialects.** [IRDL](https://mlir.llvm.org/docs/Dialects/IRDL/) is a dialect for describing
  dialects, loaded at run time with `mlir-opt --irdl-file`. No C++ is involved.
- **A bigger `sat-opt`.** Real projects register every built-in dialect and pass in their tool, so that one command
  does the whole pipeline. `sat-opt` registers four dialects to keep the build short.

## Exercises

Solutions are in `solutions\`. Try each one before you look.

**1. Maximum, with blocks.** Write `mymax.mlir`, defining `@mymax(%a : i32, %b : i32) -> i32`, with `arith.cmpi sgt`,
a `cf.cond_br` and a block that takes an argument. Add a `@main` that calls it, as `03_blocks.mlir` does, and run it:

```powershell
mlir-run mymax.mlir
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

Run it with `mlir-run`. Then lower it with `--convert-scf-to-cf` and compare the result with `03_blocks.mlir`. Then
add `--canonicalize` after it and compare again.

**3. Take away the promise.** In `sat\SatOps.td`, change `Op<Sat_Dialect, "add", [Pure]>` to
`Op<Sat_Dialect, "add">`. Predict what `sat-opt sat_demo.mlir --canonicalize` will now print. Then run `.\build.ps1`
and try it. Put the trait back afterwards and rebuild.

<details>
<summary>Answer</summary>

```mlir
module {
  func.func @demo(%arg0: i8, %arg1: i8) -> i8 {
    %0 = sat.add %arg0, %arg1
    %1 = sat.add %arg1, %arg1
    return %0 : i8
  }
}
```

The pattern `AddZero` still fires, since it does not depend on the trait. But the unused `sat.add` stays. Without
`Pure`, the pass must assume that the operation might do something besides compute its result, such as write to
memory or print, and deleting it would lose that.

</details>

**4. Break the lowering.** In `sat\sat-opt.cpp`, remove the upper clamp from `LowerAdd`: delete the line that defines
`clamped`, and pass `atLeastLow` to `TruncIOp` instead. Predict the first pair of inputs on which `.\sat_check.ps1`
will report a mismatch, and what the two results will be. Then run `.\build.ps1` and `.\sat_check.ps1`. Put the line
back afterwards and rebuild.

<details>
<summary>Answer</summary>

```text
MISMATCH at a=1, b=127: sat.add means 127, lowered code gives -128
```

The check tries `a` from −128 upward. With the lower clamp still in place, the first failure is the first sum above
127, which is 1 + 127 = 128. Cut down to 8 bits, 128 is −128.

</details>

**5. Subtraction.** Add `sat.sub` to the dialect: the operation in `SatOps.td`, and its lowering in `sat-opt.cpp`.
Check the lowering on all pairs of inputs by adapting `sat_check.mlir` and `sat_check.c`. `solutions\sat_sub.md` is
one way to do it.

**6. A rule that is false.** For `arith.addi`, the rewrite `(a + b) + c → a + (b + c)` is valid. Is it valid for
`sat.add`? Find a counterexample by hand, using the definition in section 9.

<details>
<summary>Answer</summary>

It is not valid. Take a = 100, b = 100, c = −100. Then (a + b) + c is 127 + (−100) = 27, and a + (b + c) is
100 + 0 = 100.

Reassociation is one of the most common rewrites in a compiler. LLVM's `ReassociatePass` did it to a multiplication
in section 2 of the LLVM tutorial. An optimizer that applied it to `sat.add`, because it is "an add", would be wrong.
A proof would have caught it: the theorem cannot be proved, and the failed proof attempt leads to the counterexample.

</details>

**7. A second pattern.** When one `sat.add` feeds another, the lowered code narrows a value to 8 bits with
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
| `mlir-opt f.mlir` | Parse, check and print |
| `mlir-opt f.mlir --mlir-print-op-generic` | Print in generic syntax |
| `mlir-opt f.mlir --pass-a --pass-b` | Run `pass-a`, then `pass-b` |
| `mlir-opt f.mlir ... --mlir-print-ir-after-all` | Also print the program after each pass |
| `mlir-opt f.mlir -o out.mlir` | Write the result to a file |
| `mlir-opt --help` | List every dialect and pass |
| `mlir-translate --mlir-to-llvmir f.mlir` | Turn a program in the `llvm` dialect into LLVM IR |
| `mlir-run f.mlir` | Lower a file, run its `@main`, print the result (`-Result i64` for a 64-bit result) |
| `mlir-to-ll f.mlir` | Lower a file to LLVM IR |
| `opt -S -O2 f.ll` | Optimize LLVM IR |
| `llc --x86-asm-syntax=intel f.ll -o -` | Compile LLVM IR to assembly |
| `.\build.ps1` | Build or rebuild `sat-opt` |
| `sat-opt f.mlir --canonicalize --lower-sat` | `mlir-opt` with the `sat` dialect |
| `.\sat_check.ps1` | Check the lowering of `sat.add` on every input |
