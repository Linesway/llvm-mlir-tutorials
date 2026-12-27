"""
Check that the `lower-sat` pass preserves meaning, by brute force.

It runs `sat.add` and its lowered form on all 65,536 pairs of 8-bit inputs and
compares the results. This is a test of the statement you would prove in Lean:

    for all a b : i8,  run(lowered)(a, b) = run(original)(a, b)

Run it with:

    uvx --from xdsl==0.81.0 python sat_check.py
"""

from xdsl.context import Context
from xdsl.dialects import arith, builtin, func
from xdsl.dialects.builtin import IntegerAttr, i8
from xdsl.interpreter import Interpreter
from xdsl.interpreters.arith import ArithFunctions
from xdsl.interpreters.func import FuncFunctions
from xdsl.parser import Parser

from sat import LowerSatPass, Sat, SatFunctions

SOURCE = """
func.func @f(%a : i8, %b : i8) -> i8 {
  %r = sat.add %a, %b
  func.return %r : i8
}
"""


def load() -> tuple[Context, builtin.ModuleOp]:
    ctx = Context()
    for dialect in (builtin.Builtin, func.Func, arith.Arith, Sat):
        ctx.load_dialect(dialect)
    module = Parser(ctx, SOURCE).parse_module()
    module.verify()
    return ctx, module


def interpreter_for(module: builtin.ModuleOp) -> Interpreter:
    interpreter = Interpreter(module)
    interpreter.register_implementations(FuncFunctions())
    interpreter.register_implementations(ArithFunctions())
    interpreter.register_implementations(SatFunctions())
    return interpreter


def main() -> None:
    _, original = load()
    ctx, lowered = load()
    LowerSatPass().apply(ctx, lowered)
    lowered.verify()

    run_original = interpreter_for(original)
    run_lowered = interpreter_for(lowered)

    checked = 0
    for a in range(-128, 128):
        for b in range(-128, 128):
            args = (IntegerAttr(a, i8), IntegerAttr(b, i8))
            (want,) = run_original.call_op("f", args)
            (got,) = run_lowered.call_op("f", args)
            if want != got:
                print(f"MISMATCH at a={a}, b={b}: sat.add gives {want}, lowered gives {got}")
                return
            checked += 1
    print(f"all {checked} input pairs agree")


if __name__ == "__main__":
    main()
