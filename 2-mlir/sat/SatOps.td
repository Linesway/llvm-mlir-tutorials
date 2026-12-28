// The `sat` dialect: saturating arithmetic on 8-bit signed integers.
//
// This file is TableGen. It is a declaration, not code: mlir-tblgen reads it
// and generates the C++ classes sat::SatDialect and sat::AddOp from it.

#ifndef SAT_OPS
#define SAT_OPS

include "mlir/IR/OpBase.td"
include "mlir/Interfaces/SideEffectInterfaces.td"

def Sat_Dialect : Dialect {
  let name = "sat";
  let cppNamespace = "::sat";
  let summary = "Saturating 8-bit arithmetic.";
}

def Sat_AddOp : Op<Sat_Dialect, "add", [Pure]> {
  let summary = "Saturating addition of two i8 values.";
  let description = [{
    Adds two signed 8-bit integers. A sum above 127 gives 127, and a sum below
    -128 gives -128.
  }];

  let arguments = (ins I8:$lhs, I8:$rhs);
  let results = (outs I8:$res);

  let assemblyFormat = "$lhs `,` $rhs attr-dict";

  // The operation contributes rewrite patterns to the `canonicalize` pass.
  // They are in sat-opt.cpp.
  let hasCanonicalizer = 1;
}

#endif // SAT_OPS
