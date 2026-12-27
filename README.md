# LLVM and MLIR, two tutorials

Two hands-on tutorials for learning LLVM IR and MLIR by reading, writing and running small programs. They assume you
know C and x86-64 assembly, and nothing about compilers. Do them in order.

| | Tutorial | Time | Tool |
|---|---|---|---|
| 1 | [LLVM IR by hand](1-llvm/README.md) | 2 to 3 hours | Clang |
| 2 | [MLIR by hand](2-mlir/README.md) | 3 to 4 hours | [xDSL](https://xdsl.dev), fetched on first use by `uv` |

Neither needs LLVM to be built from source. Every command in both tutorials was run, and the output shown in the text
is what it printed (Clang 21.1.8 and xDSL 0.81.0, on Windows).

Both lean toward one question: what would you have to prove to show that a compiler pass is correct? If you are
interested in verified compilers, that thread runs through both. If you are not, the tutorials still stand on their
own.

## What each one covers

**1. LLVM IR by hand.** Reading the IR that Clang produces; SSA; basic blocks and phi nodes; loops; writing IR by
hand and running it; what the verifier rejects, and dominance; memory; overflow flags, poison and why correctness
means refinement; the assembly that comes out. Six exercises.

**2. MLIR by hand.** Operations and the generic syntax; dialects; passes and traits; block arguments; regions and
structured control flow; lowering, down to RISC-V assembly; then a dialect of your own, with an operation, its
meaning, a rewrite pattern, a lowering, and an exhaustive check that the lowering is correct; and how each of those
pieces maps onto a development in a proof assistant. Six exercises.

## What you need

- **Windows and PowerShell.** The helper scripts are PowerShell. The Clang and xDSL commands inside them are the same
  on Linux and macOS, if you want to adapt them.
- **For tutorial 1:** Clang, from the [LLVM releases page](https://github.com/llvm/llvm-project/releases) or
  `winget install LLVM.LLVM`. One section links a program, which on Windows needs the Visual Studio Build Tools.
- **For tutorial 2:** [uv](https://docs.astral.sh/uv/). It downloads xDSL and a suitable Python by itself.

## Layout

```text
1-llvm\
  README.md          the tutorial
  ir.ps1             print a file's LLVM IR, filtered
  passes.ps1         print a function after each optimization pass
  asm.ps1            print a file's assembly
  01_ ... 08_        the examples, in the order the text uses them
  solutions\         answers to the exercises

2-mlir\
  README.md          the tutorial
  setup.ps1          defines the commands xopt, xrun, satopt and xpy
  01_ ... 06_        the examples
  sat.py             a small dialect: saturating 8-bit addition
  sat_demo.mlir      a program that uses it
  sat_check.py       checks its lowering on every pair of inputs
  solutions\         answers to the exercises
```
