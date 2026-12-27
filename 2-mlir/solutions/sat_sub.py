"""
Exercise 4: add `sat.sub` to the dialect, with its meaning and its lowering,
and check the lowering on every pair of inputs.

Run from the 2-mlir folder:

    uvx --from xdsl==0.81.0 python solutions\\sat_sub.py
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from xdsl.context import Context
from xdsl.dialects import arith, builtin, func
from xdsl.dialects.builtin import IntegerAttr, ModuleOp, i8, i16
from xdsl.interpreter import (
    Interpreter,
    InterpreterFunctions,
    PythonValues,
    impl,
    register_impls,
)
from xdsl.interpreters.arith import ArithFunctions
from xdsl.interpreters.func import FuncFunctions
from xdsl.ir import Dialect, Operation, SSAValue
from xdsl.irdl import (
    IRDLOperation,
    irdl_op_definition,
    operand_def,
    result_def,
    traits_def,
)
from xdsl.parser import Parser
from xdsl.pattern_rewriter import (
    PatternRewriter,
    PatternRewriteWalker,
    RewritePattern,
    op_type_rewrite_pattern,
)
from xdsl.traits import Pure

from sat import SatAddOp, saturate


# The operation: the same shape as SatAddOp.
@irdl_op_definition
class SatSubOp(IRDLOperation):
    name = "sat.sub"

    lhs = operand_def(i8)
    rhs = operand_def(i8)
    res = result_def(i8)
    traits = traits_def(Pure())
    assembly_format = "$lhs `,` $rhs attr-dict"

    def __init__(self, lhs: SSAValue | Operation, rhs: SSAValue | Operation):
        super().__init__(operands=[lhs, rhs], result_types=[i8])


# The dialect now has two operations.
Sat = Dialect("sat", [SatAddOp, SatSubOp], [])


# Its meaning.
@register_impls
class SatSubFunctions(InterpreterFunctions):
    @impl(SatSubOp)
    def run_sub(
        self, interpreter: Interpreter, op: SatSubOp, args: PythonValues
    ) -> PythonValues:
        return (IntegerAttr(saturate(args[0].value.data - args[1].value.data), i8),)


# Its lowering: the same as for sat.add, with a subtraction in the middle.
class LowerSub(RewritePattern):
    @op_type_rewrite_pattern
    def match_and_rewrite(self, op: SatSubOp, rewriter: PatternRewriter):
        a = arith.ExtSIOp(op.lhs, i16)
        b = arith.ExtSIOp(op.rhs, i16)
        difference = arith.SubiOp(a, b)
        low = arith.ConstantOp.from_int_and_width(-128, 16)
        high = arith.ConstantOp.from_int_and_width(127, 16)
        at_least_low = arith.MaxSIOp(difference, low)
        clamped = arith.MinSIOp(at_least_low, high)
        result = arith.TruncIOp(clamped, i8)
        rewriter.replace(
            op, [a, b, difference, low, high, at_least_low, clamped, result]
        )


SOURCE = """
func.func @f(%a : i8, %b : i8) -> i8 {
  %r = sat.sub %a, %b
  func.return %r : i8
}
"""


def load() -> ModuleOp:
    ctx = Context()
    for dialect in (builtin.Builtin, func.Func, arith.Arith, Sat):
        ctx.load_dialect(dialect)
    module = Parser(ctx, SOURCE).parse_module()
    module.verify()
    return module


def interpreter_for(module: ModuleOp) -> Interpreter:
    interpreter = Interpreter(module)
    interpreter.register_implementations(FuncFunctions())
    interpreter.register_implementations(ArithFunctions())
    interpreter.register_implementations(SatSubFunctions())
    return interpreter


def main() -> None:
    original = load()
    lowered = load()
    PatternRewriteWalker(LowerSub()).rewrite_module(lowered)
    lowered.verify()
    print(lowered)

    run_original = interpreter_for(original)
    run_lowered = interpreter_for(lowered)
    for a in range(-128, 128):
        for b in range(-128, 128):
            args = (IntegerAttr(a, i8), IntegerAttr(b, i8))
            if run_original.call_op("f", args) != run_lowered.call_op("f", args):
                print(f"MISMATCH at a={a}, b={b}")
                return
    print("all 65536 input pairs agree")


if __name__ == "__main__":
    main()
