#!/bin/bash -e
# -----------------------------------------------------------------------------
#
# Package       : uriparser
# Version       : 0.9.8
# Source repo   : https://github.com/uriparser/uriparser
# Tested on     : UBI:10.2
# Language      : C/C++
# Ci-Check      : True
# Script License: BSD 3-Clause License
# Maintainer    : Nayana Thorat <Nayana.Thorat1@ibm.com>
# Disclaimer    : This script has been tested in root mode on given
# ==========      platform using the mentioned version of the package.
#                 It may not work as expected with newer versions of the
#                 package and/or distribution. In such case, please
#                 contact "Maintainer" of this script.
#
# ----------------------------------------------------------------------------

PACKAGE_NAME=uriparser
PACKAGE_DIR=uriparser
PACKAGE_VERSION=${1:-uriparser-0.9.8}
PACKAGE_URL=https://github.com/uriparser/uriparser.git

yum install -y python3.14 python3.14-pip git make cmake gcc-toolset-15 pkgconf-pkg-config

export PATH=/opt/rh/gcc-toolset-15/root/usr/bin:$PATH

python3.14 -m pip install ninja setuptools

SCRIPT_DIR=$(pwd)

echo "------- ${PACKAGE_NAME} installing ----------------------"

# Set compiler
export CC=$(which gcc)
export CXX=$(which g++)

export CFLAGS="${CFLAGS} -fPIC"
export CXXFLAGS="${CXXFLAGS} -fPIC"

# Clone source repository
git clone --depth 1 --branch "${PACKAGE_VERSION}" "${PACKAGE_URL}"
cd "${PACKAGE_DIR}"

# Configure installation prefix
export PREFIX=$(pwd)/prefix
mkdir -p "${PREFIX}"
mkdir -p build
cd build

# Build and install uriparser
cmake .. \
    -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="${PREFIX}" \
    -DCMAKE_INSTALL_LIBDIR=lib \
    -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
    -DCMAKE_C_COMPILER="${CC}" \
    -DCMAKE_CXX_COMPILER="${CXX}" \
    -DBUILD_SHARED_LIBS=ON \
    -DURIPARSER_BUILD_TESTS=OFF \
    -DURIPARSER_BUILD_DOCS=OFF \
    -DURIPARSER_BUILD_TOOLS=OFF \
    -DURIPARSER_BUILD_WCHAR_T=OFF \
    -DURIPARSER_ENABLE_INSTALL=ON

cmake --build . --parallel "$(nproc)"
cmake --install .

# Configure discovery paths
export CMAKE_PREFIX_PATH="${PREFIX}:${CMAKE_PREFIX_PATH}"
export PKG_CONFIG_PATH="${PREFIX}/lib/pkgconfig:${PKG_CONFIG_PATH}"
export LD_LIBRARY_PATH="${PREFIX}/lib:${LD_LIBRARY_PATH}"

# Verify installation
if ! pkg-config --exists liburiparser; then
    echo "------------------${PACKAGE_NAME}:Build_fails------------------"
    echo "ERROR: liburiparser.pc was not installed under ${PREFIX}/lib/pkgconfig"
    find "${PREFIX}" -maxdepth 4 \( -type f -o -type l \) | sort
    exit 1
fi

echo "uriparser version: $(pkg-config --modversion liburiparser)"
echo "uriparser libs:    $(pkg-config --libs liburiparser)"
echo "uriparser cflags:  $(pkg-config --cflags liburiparser)"

# Copy installation to local directory
cd "${SCRIPT_DIR}"
mkdir -p local/${PACKAGE_NAME}
cp -r "${PACKAGE_DIR}/prefix/"* "local/${PACKAGE_NAME}/"

# Create Python package marker
touch local/${PACKAGE_NAME}/__init__.py

# Verify shared library
if ! find "local/${PACKAGE_NAME}/lib" -name 'liburiparser.so*' | grep -q .; then
    echo "ERROR: uriparser shared library not found"
    exit 1
fi

echo "------------------${PACKAGE_NAME}:Build_success------------------"
echo "${PACKAGE_NAME} | ${PACKAGE_URL} | ${PACKAGE_VERSION} | GitHub | Pass | Build_Success"
# Build wheel
python3.14 -m pip wheel \
    -w "${SCRIPT_DIR}" \
    -vv \
    --no-build-isolation \
    --no-deps \
    .
