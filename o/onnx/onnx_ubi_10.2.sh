#!/bin/bash -e
# -----------------------------------------------------------------------------
#
# Package          : onnx
# Version          : v1.23.0
# Source repo      : https://github.com/onnx/onnx
# Tested on        : UBI:10.2
# Language         : Python, c++
# Travis-Check     : True
# Script License   : Apache License, Version 2 or later
# Maintainer       : Nayana.Thorat1@ibm.com <Nayana.Thorat1@ibm.com>
#
# Disclaimer: This script has been tested in root mode on given
# ==========  platform using the mentioned version of the package.
#             It may not work as expected with newer versions of the
#             package and/or distribution. In such case, please
#             contact "Maintainer" of this script.
#
# ----------------------------------------------------------------------------

set -ex

PACKAGE_NAME=onnx
PACKAGE_VERSION=${1:-v1.23.0}
PACKAGE_URL=https://github.com/onnx/onnx
PACKAGE_DIR=onnx

CURRENT_DIR=$(pwd)

NUMPY_PACKAGE_NAME=numpy
NUMPY_PACKAGE_VERSION=v2.5.0
NUMPY_PACKAGE_URL=https://github.com/numpy/numpy
NUMPY_PACKAGE_DIR=numpy


OPENBLAS_VERSION=${OPENBLAS_VERSION:-v0.3.33}

PROTO_PACKAGE_NAME=libprotobuf
PROTO_PACKAGE_VERSION="${PROTO_PACKAGE_VERSION:-v33.6}"
PROTO_PACKAGE_URL="https://github.com/protocolbuffers/protobuf"
PROTO_PACKAGE_DIR="protobuf"

echo "=============================================================="
echo "Building ${PACKAGE_NAME} ${PACKAGE_VERSION}"
echo "=============================================================="

echo "Installing system dependencies..."
yum install -y git make cmake wget \
    python3.14 python3.14-devel python3.14-pip \
    gcc-toolset-15 \
    pkgconfig libtool xz zlib-devel openssl-devel \
    bzip2-devel libffi-devel libevent-devel patch ninja-build

export PATH=/opt/rh/gcc-toolset-15/root/usr/bin:$PATH
export LD_LIBRARY_PATH=/opt/rh/gcc-toolset-15/root/usr/lib64:$LD_LIBRARY_PATH

export CC=gcc
export CXX=g++


export C_COMPILER="$(which gcc)"
export CXX_COMPILER="$(which g++)"

# -----------------------------------------------------------------------------
# Build OpenBLAS v0.3.33 from source  (numpy BLAS/LAPACK dependency)
# -----------------------------------------------------------------------------
echo " --------------------------------- OpenBLAS Installing --------------------------------- "

cd "${CURRENT_DIR}"

git clone -b ${OPENBLAS_VERSION} https://github.com/xianyi/OpenBLAS
cd OpenBLAS
git submodule update --init
# Strip linker flag that breaks the OpenBLAS build
LDFLAGS=$(echo "${LDFLAGS}" | sed "s/-Wl,--gc-sections//g")

# See this workaround
# ( https://github.com/xianyi/OpenBLAS/issues/818#issuecomment-207365134 ).
export CF="${CFLAGS} -Wno-unused-parameter -Wno-old-style-declaration"
unset CFLAGS
export USE_OPENMP=1

export PREFIX=${CURRENT_DIR}/local/openblas

#build options
build_opts=()
build_opts+=(USE_OPENMP=${USE_OPENMP})

if [ -n "${FFLAGS}" ]; then
    # Don't use GNU OpenMP, which is not fork-safe
    export FFLAGS="${FFLAGS/-fopenmp/ }"
    export FFLAGS="${FFLAGS} -frecursive"
    export LAPACK_FFLAGS="${FFLAGS}"
fi

build_opts+=(BINARY="64")
build_opts+=(DYNAMIC_ARCH=1)

# Set target platform-/CPU-specific options
# only setting option for x86-cpu platform
build_opts+=(TARGET="PRESCOTT")

# Placeholder for future builds that may include ILP64 variants.
build_opts+=(INTERFACE64=0)
build_opts+=(SYMBOLSUFFIX="")

# Build LAPACK.
build_opts+=(NO_LAPACK=0)

# Enable threading. This can be controlled to a certain number by
# setting OPENBLAS_NUM_THREADS before loading the library.
build_opts+=(USE_THREAD=1)
build_opts+=(NUM_THREADS=64)

# Disable CPU/memory affinity handling to avoid problems with NumPy and R
build_opts+=(NO_AFFINITY=1)

make -j8 "${build_opts[@]}" HOST=${HOST} CROSS_SUFFIX="${HOST}-" CFLAGS="${CF}" FFLAGS="${FFLAGS}"
CFLAGS="${CF}" FFLAGS="${FFLAGS}" make install PREFIX="${PREFIX}" "${build_opts[@]}"

# Verify installation succeeded
[ -d "${PREFIX}" ] || { echo "ERROR: OpenBLAS make install failed — PREFIX dir not created: ${PREFIX}"; exit 1; }

export PKG_CONFIG_PATH="${PREFIX}/lib/pkgconfig:${PKG_CONFIG_PATH}"
export LD_LIBRARY_PATH="${PREFIX}/lib:${PREFIX}/lib64:${LD_LIBRARY_PATH}"

echo " --------------------------------- OpenBLAS Successfully Installed --------------------------------- "

# -----------------------------------------------------------------------------
# Build numpy from source against the source-built OpenBLAS
# -----------------------------------------------------------------------------
echo " --------------------------------- Numpy Installing --------------------------------- "

# Install Python build-time tools
python3.14 -m pip install --upgrade pip setuptools wheel
python3.14 -m pip install build==1.5.0 meson==1.11.1 meson-python==0.19.0 \
    Cython==3.2.0 pybind11 packaging pyproject-metadata ninja "patchelf>=0.11.0" pytest hypothesis

cd $CURRENT_DIR
git clone -b $NUMPY_PACKAGE_VERSION $NUMPY_PACKAGE_URL
cd $NUMPY_PACKAGE_DIR
git submodule update --init

# Explicitly point numpy's meson build at the source-built OpenBLAS.
# PKG_CONFIG_PATH is already set above; also set the direct lib/include vars
# so meson finds openblas even if pkg-config fallback is skipped.
export OPENBLAS_INCLUDE="${PREFIX}/include"
export NPY_BLAS_LIBS="-L${PREFIX}/lib -lopenblas"
export NPY_LAPACK_LIBS="-L${PREFIX}/lib -lopenblas"
export CFLAGS="-I${OPENBLAS_INCLUDE}"

# Build numpy wheel
python3.14 -m build --wheel

# Install the built wheel
NUMPY_WHL=$(ls dist/numpy-*.whl | head -1)

python3.14 -m pip install "${NUMPY_WHL}"

cd $CURRENT_DIR

echo "------------ libprotobuf installing-------------------"

#Build libprotobuf
git clone $PROTO_PACKAGE_URL
cd $PROTO_PACKAGE_DIR
git checkout $PROTO_PACKAGE_VERSION
git submodule update --init --recursive
rm -rf ./third_party/googletest | true


LIBPROTO_DIR=$(pwd)
mkdir -p $LIBPROTO_DIR/local/libprotobuf
LIBPROTO_INSTALL=$LIBPROTO_DIR/local/libprotobuf


mkdir build
cd build

#Building and testing is performed through the same command
cmake -G "Ninja" \
   ${CMAKE_ARGS} \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_CXX_STANDARD=17 \
    -DCMAKE_C_COMPILER=$C_COMPILER \
    -DCMAKE_CXX_COMPILER=$CXX_COMPILER \
    -DCMAKE_INSTALL_PREFIX=$LIBPROTO_INSTALL \
    -Dprotobuf_BUILD_TESTS=OFF \
    -Dprotobuf_BUILD_SHARED_LIBS=ON \
    -Dprotobuf_ABSL_PROVIDER="module" \
    -Dprotobuf_JSONCPP_PROVIDER="package" \
    -Dprotobuf_USE_EXTERNAL_GTEST=OFF \
    ..

cmake --build . --verbose
cmake --install .


cd $CURRENT_DIR

export PROTOC="$LIBPROTO_INSTALL/bin/protoc"
export LD_LIBRARY_PATH="$LIBPROTO_INSTALL/lib64:$LD_LIBRARY_PATH"
export LIBRARY_PATH="$LIBPROTO_INSTALL/lib64:$LD_LIBRARY_PATH"
#export PROTOCOL_BUFFERS_PYTHON_IMPLEMENTATION=cpp
#export PROTOCOL_BUFFERS_PYTHON_IMPLEMENTATION_VERSION=2

python3.14 -m pip install protobuf==6.33.6

python3.14 -m pip install pybind11==3.0.4
#PYBIND11_PREFIX=${VIRTUAL_ENV}/lib/python3.14/site-packages/pybind11
PYBIND11_PREFIX="$(python3.14 -c \ 'import pybind11; print(pybind11.get_cmake_dir())')"

#export CMAKE_PREFIX_PATH="$LIBPROTO_INSTALL;$PYBIND11_PREFIX"
#export LD_LIBRARY_PATH="$(pwd)/../build:$LD_LIBRARY_PATH"
echo "***************************"
echo $LD_LIBRARY_PATH
echo "***************************"


cd $CURRENT_DIR

git clone $PACKAGE_URL
cd $PACKAGE_DIR
git checkout $PACKAGE_VERSION
git submodule update --init --recursive

#Apply patch
#wget https://raw.githubusercontent.com/i-wheels-cpd/build-scripts/refs/heads/main/o/onnx/onnx_1.23.0_fix.patch
#git apply onnx_1.23.0_fix.patch

git apply $CURRENT_DIR/onnx_1.23.0_fix.patch

INSTALL_ROOT="${CURRENT_DIR}/install-deps"
mkdir -p ${INSTALL_ROOT}/onnx
export ONNX_PREFIX="${INSTALL_ROOT}/onnx"

export CC="${C_COMPILER}"
export CXX="${CXX_COMPILER}"

export ONNX_ML=1

AR=/usr/bin/ar
LD=/usr/bin/ld
NM=/usr/bin/nm
OBJCOPY=/usr/bin/objcopy
OBJDUMP=/usr/bin/objdump
RANLIB=/usr/bin/ranlib
STRIP=/usr/bin/strip

export PROTOBUF_ROOT="${LIBPROTO_INSTALL}"
export PROTOC="${LIBPROTO_INSTALL}/bin/protoc"
export Protobuf_ROOT="${LIBPROTO_INSTALL}"
export Protobuf_DIR="${LIBPROTO_INSTALL}/lib64/cmake/protobuf"
export ABSL_DIR="${LIBPROTO_INSTALL}/lib64/cmake/absl"
export LD_LIBRARY_PATH="${LIBPROTO_INSTALL}/lib64:${LD_LIBRARY_PATH:-}"
export LIBRARY_PATH="${LIBPROTO_INSTALL}/lib64:${LIBRARY_PATH:-}"

export CMAKE_PREFIX_PATH="${LIBPROTO_INSTALL}:${LIBPROTO_INSTALL}/lib64/cmake/absl:${LIBPROTO_INSTALL}/lib64/cmake/protobuf:${PYBIND11_PREFIX}:${CMAKE_PREFIX_PATH:-}"

export CMAKE_ARGS="\
-DCMAKE_INSTALL_PREFIX=${ONNX_PREFIX} \
-DCMAKE_BUILD_TYPE=Release \
-DCMAKE_C_COMPILER=${C_COMPILER} \
-DCMAKE_CXX_COMPILER=${CXX_COMPILER} \
-DCMAKE_CXX_STANDARD=17 \
-DCMAKE_AR=${AR} \
-DCMAKE_LINKER=${LD} \
-DCMAKE_NM=${NM} \
-DCMAKE_OBJCOPY=${OBJCOPY} \
-DCMAKE_OBJDUMP=${OBJDUMP} \
-DCMAKE_RANLIB=${RANLIB} \
-DCMAKE_STRIP=${STRIP} \
-DONNX_ML=1 \
-DONNX_BUILD_PYTHON=ON \
-DONNX_USE_PROTOBUF_SHARED_LIBS=OFF \
-DProtobuf_PROTOC_EXECUTABLE=${PROTOC} \
-DProtobuf_LIBRARY=${LIBPROTO_INSTALL}/lib64/libprotobuf.so \
-DProtobuf_INCLUDE_DIR=${LIBPROTO_INSTALL}/include \
-DProtobuf_DIR=${LIBPROTO_INSTALL}/lib64/cmake/protobuf \
-Dabsl_DIR=${LIBPROTO_INSTALL}/lib64/cmake/absl \
-Dpybind11_DIR=${PYBIND11_PREFIX} \
-DCMAKE_PREFIX_PATH=${LIBPROTO_INSTALL}/lib64/cmake/absl;${LIBPROTO_INSTALL};${LIBPROTO_INSTALL}/lib64/cmake/protobuf;${PYBIND11_PREFIX}"

python3.14 -m pip install "scikit-build-core>=0.11"

python3.14 -m pip install meson==1.11.1  parameterized==0.9.0  pytest==9.0.3  nbval==0.11.0   pythran==0.18.1  mypy-protobuf==5.1.0  pandas==3.0.3  setuptools==82.0.1

python3.14 -m pip install protobuf==6.33.6

python3.14 -m pip show scikit-build-core
python3.14 -m pip show protobuf
python3.14 -m pip show numpy


rm -rf dist
mkdir -p dist

python3.14 -m pip wheel . -v --no-deps  --no-build-isolation  -w dist

ONNX_WHL="$(ls -1 dist/onnx-*.whl 2>/dev/null | head -1 || true)"
if [ -z "${ONNX_WHL}" ]; then
   echo "ERROR: ONNX wheel was not generated"
   exit 1
fi

python3.14 -m zipfile -l "${ONNX_WHL}" | grep -E "onnx_cpp2py_export|onnx_pb|onnx_ml_pb2|onnx_data_pb|onnx_operators"


# Make sure the compiled C++ Python extension exists.
if ! python3.14 -m zipfile -l "${ONNX_WHL}" | grep -q "onnx_cpp2py_export"; then
     echo "ERROR: onnx_cpp2py_export was not found in the wheel"
     exit 1
fi

python3.14 -m pip install "${ONNX_WHL}"

cd /tmp

python3.14 - <<'PY'
import onnx
import google.protobuf
import numpy

print("ONNX version :", onnx.__version__)
print("protobuf version :", google.protobuf.__version__)
print("NumPy version :", numpy.__version__)
print("ONNX path :", onnx.__file__)
PY

ONNX_INSTALL_DIR="$(python3.14 -c 'import onnx, os; print(os.path.dirname(onnx.__file__))')"

find "${ONNX_INSTALL_DIR}" -maxdepth 1 -type f -name "*.so" -o -name "*.py"

cd "${CURRENT_DIR}"
