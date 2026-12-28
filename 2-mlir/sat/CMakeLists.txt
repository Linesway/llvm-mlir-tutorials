cmake_minimum_required(VERSION 3.20)
project(sat LANGUAGES CXX C)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# Find the installed MLIR and load the CMake helpers that come with it.
find_package(MLIR REQUIRED CONFIG)
message(STATUS "Using MLIR from ${MLIR_DIR}")
list(APPEND CMAKE_MODULE_PATH "${MLIR_CMAKE_DIR}" "${LLVM_CMAKE_DIR}")
include(TableGen)
include(AddLLVM)
include(AddMLIR)
include(HandleLLVMOptions)

include_directories(${LLVM_INCLUDE_DIRS} ${MLIR_INCLUDE_DIRS})
include_directories(${CMAKE_CURRENT_SOURCE_DIR} ${CMAKE_CURRENT_BINARY_DIR})
add_definitions(${LLVM_DEFINITIONS})

# Run mlir-tblgen on SatOps.td. This generates SatOps.h.inc, SatOps.cpp.inc,
# SatOpsDialect.h.inc and SatOpsDialect.cpp.inc in the build folder.
add_mlir_dialect(SatOps sat)

add_llvm_executable(sat-opt sat-opt.cpp)
add_dependencies(sat-opt MLIRSatOpsIncGen)
target_link_libraries(sat-opt PRIVATE
  MLIROptLib
  MLIRTransforms
  MLIRArithDialect
  MLIRFuncDialect
  MLIRControlFlowDialect
  MLIRSCFDialect
)
