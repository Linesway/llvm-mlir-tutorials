# Exercise 4: `sat.sub`

Three additions, then a rebuild.

## 1. The operation

In `sat\SatOps.td`, before the final `#endif`:

```tablegen
def Sat_SubOp : Op<Sat_Dialect, "sub", [Pure]> {
  let summary = "Saturating subtraction of two i8 values.";

  let arguments = (ins I8:$lhs, I8:$rhs);
  let results = (outs I8:$res);

  let assemblyFormat = "$lhs `,` $rhs attr-dict";
}
```

It has no `hasCanonicalizer`, so no C++ is needed for the operation itself. `mlir-tblgen` generates the class
`sat::SubOp`, and the dialect registers it through the `GET_OP_LIST` include that is already there.

## 2. The lowering

In `sat\sat-opt.cpp`, next to `LowerAdd`. It is the same pattern with `arith::SubIOp` in the middle:

```cpp
struct LowerSub : OpRewritePattern<sat::SubOp> {
  using OpRewritePattern::OpRewritePattern;

  LogicalResult matchAndRewrite(sat::SubOp op,
                                PatternRewriter &rewriter) const override {
    Location loc = op.getLoc();
    Type i8 = rewriter.getI8Type();
    Type i16 = rewriter.getI16Type();

    Value a = rewriter.create<arith::ExtSIOp>(loc, i16, op.getLhs());
    Value b = rewriter.create<arith::ExtSIOp>(loc, i16, op.getRhs());
    Value total = rewriter.create<arith::SubIOp>(loc, a, b);
    Value low = rewriter.create<arith::ConstantIntOp>(loc, i16, -128);
    Value high = rewriter.create<arith::ConstantIntOp>(loc, i16, 127);
    Value atLeastLow = rewriter.create<arith::MaxSIOp>(loc, total, low);
    Value clamped = rewriter.create<arith::MinSIOp>(loc, atLeastLow, high);
    rewriter.replaceOpWithNewOp<arith::TruncIOp>(op, i8, clamped);
    return success();
  }
};
```

## 3. The pass

In `LowerSatPass::runOnOperation`, add the new pattern to the set:

```cpp
patterns.add<LowerAdd, LowerSub>(&getContext());
```

## Checking it

Run `.\build.ps1`. Then make the check test subtraction:

- In `sat_check.mlir`, change `sat.add` to `sat.sub`.
- In `sat_check.c`, change `int sum = a + b;` to `int sum = a - b;`.

```powershell
.\sat_check.ps1
```

```text
all 65536 input pairs agree
```

The 16-bit trick still works because the difference of two 8-bit numbers lies between -255 and 255, which fits in 16
bits just as the sum does.

The two lowering patterns differ in one line. A tidier version would be one template with the arithmetic operation as
a parameter. In a proof, that shows up as one lemma about "compute exactly in 16 bits, then clamp" that both
operations use.
