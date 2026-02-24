#!/bin/bash
#
# Build all native dependencies for armeabi (ARMv6) using NDK 16.
#
# This cross-compiles: boost (headers-only), flac, ogg, opus, soxr,
# tremor (vorbisidec), vorbis, openssl, and oboe for armeabi.
#
# The deps are installed into ./armeabi-deps/install with cmake config
# files so that build_armeabi.sh can find them via find_package().
#
# Prerequisites:
#   - NDK 16 at $ANDROID_HOME/ndk/16.1.4479499
#   - Source tarballs or git repos for each dep (see SOURCES section below)
#
# Usage:
#   ./build_armeabi_deps.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
DEPS_DIR="$SCRIPT_DIR/armeabi-deps"
SRC_DIR="$DEPS_DIR/src"
BUILD_DIR="$DEPS_DIR/build"
PREFIX="$DEPS_DIR/install"

NDK="${ANDROID_HOME:-$HOME/android_sdk}/ndk/16.1.4479499"
TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake"

BOOSTURL="https://github.com/boostorg/boost/releases/download/boost-1.90.0/boost-1.90.0-b2-nodocs.tar.gz"
OPUSURL="https://github.com/xiph/opus/releases/download/v1.5.2/opus-1.5.2.tar.gz"
FLACURL="https://github.com/xiph/flac/releases/download/1.5.0/flac-1.5.0.tar.xz"
OGGURL="https://github.com/xiph/ogg/archive/refs/tags/v1.3.6.zip"


ANDROID_ABI=armeabi
ANDROID_PLATFORM=android-21
NPROC="$(nproc)"

if [ ! -f "$TOOLCHAIN_FILE" ]; then
    echo "ERROR: NDK 16 toolchain not found at $TOOLCHAIN_FILE"
    exit 1
fi

mkdir -p "$SRC_DIR" "$BUILD_DIR" "$PREFIX"

cmake_build() {
    local name="$1"
    local src="$2"
    shift 2

    echo ""
    echo "=== Building $name ==="
    local bdir="$BUILD_DIR/$name"
    rm -rf "$bdir"
    mkdir -p "$bdir"
    cd "$bdir"

    cmake "$src" \
        -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN_FILE" \
        -DANDROID_ABI="$ANDROID_ABI" \
        -DANDROID_PLATFORM="$ANDROID_PLATFORM" \
        -DANDROID_STL=c++_static \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX="$PREFIX" \
        -DCMAKE_FIND_ROOT_PATH="$PREFIX" \
        -DCMAKE_PREFIX_PATH="$PREFIX" \
        "$@"

    cmake --build . -j "$NPROC"
    cmake --install .
    echo "=== $name done ==="
}

cat <<'GUIDE'
============================================================
  armeabi dependency build helper
============================================================

This script provides the cmake_build() function and common
variables. You need to download/clone each dependency source
and call cmake_build for each one.

Adjust the source paths below to match where you have them.

Dependency sources (matching the versions in build.gradle):
  - ogg      1.3.5   https://github.com/xiph/ogg
  - flac     1.4.2   https://github.com/xiph/flac
  - opus     1.1.2   https://github.com/xiph/opus
  - tremor   1.0.1   https://gitlab.xiph.org/xiph/tremor
  - vorbis   1.3.7   https://github.com/xiph/vorbis
  - soxr     0.1.3   https://sourceforge.net/projects/soxr/
  - openssl  3.2.0   https://github.com/openssl/openssl
  - boost    1.85.0  https://github.com/boostorg/boost (headers-only for snapcast)
  - oboe     1.9.0   https://github.com/google/oboe

Example for each (uncomment and set SRC paths):
============================================================
GUIDE

# --- ogg ---
cmake_build ogg "$SRC_DIR/ogg-1.3.5" \
    -DBUILD_SHARED_LIBS=OFF \
    -DBUILD_TESTING=OFF

# --- flac ---
cmake_build flac "$SRC_DIR/flac-1.4.2" \
    -DBUILD_SHARED_LIBS=OFF \
    -DBUILD_TESTING=OFF \
    -DBUILD_PROGRAMS=OFF \
    -DBUILD_EXAMPLES=OFF \
    -DBUILD_DOCS=OFF \
    -DWITH_OGG=OFF

# --- opus ---
cmake_build opus "$SRC_DIR/opus-1.1.2" \
    -DBUILD_SHARED_LIBS=OFF \
    -DBUILD_TESTING=OFF

# --- tremor ---
echo ""
echo "=== Building tremor ==="
cd "$SRC_DIR/tremor-main"   # adjust if your dir is named differently

TC="$NDK/toolchains/arm-linux-androideabi-4.9/prebuilt/linux-x86_64"
# NDK 16 uses unified headers - sysroot is here, not in platforms/
SYSROOT="$NDK/sysroot"

export CC="$TC/bin/arm-linux-androideabi-gcc"
export CXX="$TC/bin/arm-linux-androideabi-g++"
export AR="$TC/bin/arm-linux-androideabi-ar"
export RANLIB="$TC/bin/arm-linux-androideabi-ranlib"
export STRIP="$TC/bin/arm-linux-androideabi-strip"
#
# Sysroot + API level + ogg include path - all in CFLAGS so they reach every compile
# NDK 16: headers come from sysroot, CRT/libs from platforms
SYSROOT="$NDK/sysroot"
PLATFORM_LIB="$NDK/platforms/android-21/arch-arm/usr/lib"
ARCH_INCLUDE="$NDK/sysroot/usr/include/arm-linux-androideabi"

export CFLAGS="-fPIC -DANDROID -D__ANDROID_API__=21 \
    --sysroot=$SYSROOT \
    -I$ARCH_INCLUDE \
    -I$PREFIX/include \
    -B$PLATFORM_LIB"
export CXXFLAGS="-fPIC -DANDROID -D__ANDROID_API__=21 \
    --sysroot=$SYSROOT \
    -I$ARCH_INCLUDE \
    -I$PREFIX/include \
    -B$PLATFORM_LIB"
export LDFLAGS="-L$PREFIX/lib -L$PLATFORM_LIB"



./autogen.sh
./configure \
    --host=arm-linux-androideabi \
    --prefix="$PREFIX" \
    --with-ogg="$PREFIX" \
    --enable-static \
    --disable-shared
make clean
make -j "$NPROC"
make install

unset CC CXX AR RANLIB STRIP CFLAGS CXXFLAGS LDFLAGS
echo "=== tremor done ==="

# --- soxr ---
cmake_build soxr "$SRC_DIR/soxr-0.1.3-Source" \
    -DBUILD_SHARED_LIBS=OFF \
    -DBUILD_TESTS=OFF \
    -DBUILD_EXAMPLES=OFF \
    -DWITH_OPENMP=OFF

# --- openssl ---
# OpenSSL uses its own Configure script, not cmake.
# Cross-compile with something like:
#   cd $SRC_DIR/openssl-3.2.0
#   export ANDROID_NDK_HOME=$NDK
#   ./Configure android-arm -D__ANDROID_API__=21 --prefix=$PREFIX no-shared
#   make -j $NPROC
#   make install_sw

# --- boost ---
# Boost is header-only for snapcast (BOOST_ERROR_CODE_HEADER_ONLY).
# Just copy headers:
wget $BOOSTURL -O $SRC_DIR
mkdir -p "$PREFIX/include"
cp -r "$SRC_DIR/boost-boost-1.85.0" "$PREFIX/include/"

# --- oboe ---
#cmake_build oboe "$SRC_DIR/oboe-1.10.0" \
#    -DBUILD_SHARED_LIBS=OFF

echo ""
#echo "Edit this script to uncomment and set source paths for each dependency."
echo "Install prefix: $PREFIX"
