// sat-opt: a small copy of mlir-opt that also knows the `sat` dialect.
//
// The file is in the order of sections 8 to 11 of the tutorial:
//   1. the dialect and its operation (generated from SatOps.td)
//   2. a rewrite pattern, sat.add(x, 0) -> x
//   3. a lowering, sat.add -> arith, and the pass that applies it
//   4. main

#include "mlir/Bytecode/BytecodeOpInterface.h"
#include "mlir/Dialect/Arith/IR/Arith.h"
#include "mlir/Dialect/ControlFlow/IR/ControlFlowOps.h"
#include "mlir/Dialect/Func/IR/FuncOps.h"
#include "mlir/Dialect/SCF/IR/SCF.h"
#include "mlir/IR/Dialect.h"
#include "mlir/IR/Matchers.h"
#include "mlir/IR/OpDefinition.h"
#include "mlir/IR/OpImplementation.h"
#include "mlir/IR/PatternMatch.h"
#include "mlir/Interfaces/SideEffectInterfaces.h"
#include "mlir/Pass/Pass.h"
#include "mlir/Tools/mlir-opt/MlirOptMain.h"
#include "mlir/Transforms/Passes.h"
#include "mlir/Transforms/WalkPatternRewriteDriver.h"

using namespace mlir;

//===----------------------------------------------------------------------===//
// 1. The dialect and its operation
//===----------------------------------------------------------------------===//

// The four files included here are generated from SatOps.td when you build.
// They declare and define the classes sat::SatDialect and sat::AddOp.
#include "SatOpsDialect.h.inc"
#define GET_OP_CLASSES
#include "SatOps.h.inc"

#include "SatOpsDialect.cpp.inc"
#define GET_OP_CLASSES
#include "SatOps.cpp.inc"

// Called once when the dialect is loaded. It registers the operations.
void sat::SatDialect::initialize() {
  addOperations<
#define GET_OP_LIST
#include "SatOps.cpp.inc"
      >();
}

//===----------------------------------------------------------------------===//
// 2. A rewrite pattern: adding zero changes nothing
//===----------------------------------------------------------------------===//

namespace {

struct AddZero : OpRewritePattern<sat::AddOp> {
  using OpRewritePattern::OpRewritePattern;

  LogicalResult matchAndRewrite(sat::AddOp op,
                                PatternRewriter &rewriter) const override {
    // Match: is one of the operands the constant 0?
    // Rewrite: make every user of the result use the other operand.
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

} // namespace

// SatOps.td says `hasCanonicalizer = 1`, so the `canonicalize` pass calls this
// to collect the patterns of sat.add.
void sat::AddOp::getCanonicalizationPatterns(RewritePatternSet &patterns,
                                             MLIRContext *context) {
  patterns.add<AddZero>(context);
}

//===----------------------------------------------------------------------===//
// 3. A lowering: sat.add in terms of ordinary arithmetic
//===----------------------------------------------------------------------===//

namespace {

// Add in 16 bits, where the sum cannot overflow, clamp the result to the
// 8-bit range, and narrow it back to 8 bits.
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

// The pass `--lower-sat` applies that pattern to every sat.add.
struct LowerSatPass : PassWrapper<LowerSatPass, OperationPass<>> {
  MLIR_DEFINE_EXPLICIT_INTERNAL_INLINE_TYPE_ID(LowerSatPass)

  StringRef getArgument() const final { return "lower-sat"; }
  StringRef getDescription() const final {
    return "Lower the sat dialect to the arith dialect";
  }

  // The pass creates arith operations, so that dialect must be loaded.
  void getDependentDialects(DialectRegistry &registry) const override {
    registry.insert<arith::ArithDialect>();
  }

  void runOnOperation() override {
    RewritePatternSet patterns(&getContext());
    patterns.add<LowerAdd>(&getContext());
    walkAndApplyPatterns(getOperation(), std::move(patterns));
  }
};

} // namespace

//===----------------------------------------------------------------------===//
// 4. main: the dialects and passes this tool knows
//===----------------------------------------------------------------------===//

int main(int argc, char **argv) {
  DialectRegistry registry;
  registry.insert<func::FuncDialect, arith::ArithDialect, cf::ControlFlowDialect,
                  scf::SCFDialect, sat::SatDialect>();

  registerTransformsPasses(); // canonicalize, cse and the other generic passes
  PassRegistration<LowerSatPass>();

  return asMainReturnCode(
      MlirOptMain(argc, argv, "sat-opt: mlir-opt with the sat dialect\n",
                  registry));
}
