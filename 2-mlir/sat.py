"""
The `sat` dialect: 8-bit signed saturating addition.

`sat.add` adds two i8 values. Where an ordinary add would overflow, the result
sticks at the nearest bound: 100 + 100 = 127, and -100 + -100 = -128.

This file holds everything a dialect needs, in the order the tutorial covers it:

  1. the operation            (section 8)
  2. its meaning              (section 9)
  3. a rewrite pattern        (section 10)
  4. a lowering to `arith`    (section 11)
  5. a command-line tool that knows about all of the above

Run it like xdsl-opt:

    uvx --from xdsl==0.81.0 python sat.py sat_demo.mlir -p sat-simplify
"""

from xdsl.context import Context
from xdsl.dialects import arith
from xdsl.dialects.builtin import IntegerAttr, ModuleOp, i8, i16
from xdsl.interpreter import (
    Interpreter,
    InterpreterFunctions,
    PythonValues,
    impl,
    register_impls,
)
from xdsl.ir import Dialect, Operation, SSAValue
from xdsl.irdl import (
    IRDLOperation,
    irdl_op_definition,
    operand_def,
    result_def,
    traits_def,
)
from xdsl.passes import ModulePass
from xdsl.pattern_rewriter import (
    PatternRewriter,
    PatternRewriteWalker,
    RewritePattern,
    op_type_rewrite_pattern,
)
from xdsl.traits import Pure
from xdsl.xdsl_opt_main import xDSLOptMain

# ---------------------------------------------------------------------------
# 1. The operation
# ---------------------------------------------------------------------------


@irdl_op_definition
class SatAddOp(IRDLOperation):
    """`%r = sat.add %a, %b`: both operands and the result are i8."""

    name = "sat.add"

    lhs = operand_def(i8)
    rhs = operand_def(i8)
    res = result_def(i8)

    # Pure: no side effects. This one line is what lets the generic `dce` and
    # `cse` passes work on `sat.add` without knowing anything else about it.
    traits = traits_def(Pure())

    # The custom syntax. Without this line only the generic form would parse.
    assembly_format = "$lhs `,` $rhs attr-dict"

    def __init__(self, lhs: SSAValue | Operation, rhs: SSAValue | Operation):
        super().__init__(operands=[lhs, rhs], result_types=[i8])


Sat = Dialect("sat", [SatAddOp], [])


# ---------------------------------------------------------------------------
# 2. Its meaning
# ---------------------------------------------------------------------------


def saturate(n: int) -> int:
    """Clamp an integer to what a signed 8-bit value can hold."""
    return max(-128, min(127, n))


@register_impls
class SatFunctions(InterpreterFunctions):
    """Tells the interpreter what `sat.add` computes."""

    @impl(SatAddOp)
    def run_add(
        self, interpreter: Interpreter, op: SatAddOp, args: PythonValues
    ) -> PythonValues:
        a = args[0].value.data
        b = args[1].value.data
        return (IntegerAttr(saturate(a + b), i8),)


# ---------------------------------------------------------------------------
# 3. A rewrite pattern: sat.add(x, 0) -> x
# ---------------------------------------------------------------------------


def is_zero(value: SSAValue) -> bool:
    """True if `value` is the result of `arith.constant 0`."""
    op = value.owner
    return (
        isinstance(op, arith.ConstantOp)
        and isinstance(op.value, IntegerAttr)
        and op.value.value.data == 0
    )


class AddZero(RewritePattern):
    @op_type_rewrite_pattern
    def match_and_rewrite(self, op: SatAddOp, rewriter: PatternRewriter):
        if is_zero(op.rhs):
            # No new operations; every use of the result now uses `lhs`.
            rewriter.replace(op, [], [op.lhs])
        elif is_zero(op.lhs):
            rewriter.replace(op, [], [op.rhs])


class SatSimplifyPass(ModulePass):
    name = "sat-simplify"

    def apply(self, ctx: Context, op: ModuleOp) -> None:
        PatternRewriteWalker(AddZero()).rewrite_module(op)


# ---------------------------------------------------------------------------
# 4. A lowering: sat.add -> arith
# ---------------------------------------------------------------------------


class LowerAdd(RewritePattern):
    """
    Widen both operands to 16 bits, where the sum cannot overflow, clamp it to
    [-128, 127], and narrow it back to 8 bits.
    """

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
        rewriter.replace(
            op, [a, b, total, low, high, at_least_low, clamped, result]
        )


class LowerSatPass(ModulePass):
    name = "lower-sat"

    def apply(self, ctx: Context, op: ModuleOp) -> None:
        PatternRewriteWalker(LowerAdd()).rewrite_module(op)


# ---------------------------------------------------------------------------
# 5. A command-line tool: xdsl-opt plus this dialect and its two passes
# ---------------------------------------------------------------------------


class SatOptMain(xDSLOptMain):
    def register_all_dialects(self):
        super().register_all_dialects()
        self.ctx.register_dialect("sat", lambda: Sat)

    def register_all_passes(self):
        super().register_all_passes()
        self.register_pass("sat-simplify", lambda: SatSimplifyPass)
        self.register_pass("lower-sat", lambda: LowerSatPass)


if __name__ == "__main__":
    SatOptMain().run()
