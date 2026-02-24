#!/bin/bash
#
# Build snapclient for armeabi (ARMv6) using NDK 16.
#
# The resulting .so is placed in jniLibs/armeabi/ where Gradle picks it up
# for the armeabi ABI split APK.
#
# Run this AFTER build_armeabi_deps.sh has installed all dependencies.
#
# Usage:
#   ./build_armeabi.sh [deps_prefix]
#
# If deps_prefix is not given, defaults to ./armeabi-deps/install

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SNAPCAST_SRC="$SCRIPT_DIR/Snapcast/src/main/cpp/snapcast"
JNILIBS_DIR="$SCRIPT_DIR/Snapcast/src/main/jniLibs/armeabi"
BUILD_DIR="$SCRIPT_DIR/build-armeabi"
CMAKE_WRAPPERS="$SCRIPT_DIR/armeabi-deps/cmake"

NDK="${ANDROID_HOME:-$HOME/android_sdk}/ndk/16.1.4479499"
TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake"
STRIP="$NDK/toolchains/arm-linux-androideabi-4.9/prebuilt/linux-x86_64/arm-linux-androideabi/bin/strip"

PREFIX="${1:-$SCRIPT_DIR/armeabi-deps/install}"

if [ ! -f "$TOOLCHAIN_FILE" ]; then
    echo "ERROR: NDK 16 toolchain not found at $TOOLCHAIN_FILE"
    exit 1
fi

# ── Step 1: verify boost headers ──────────────────────────────────────────────
if [ ! -f "$PREFIX/include/boost/asio.hpp" ]; then
    echo "ERROR: Boost headers not found at $PREFIX/include/boost/"
    echo ""
    echo "The boost source you have is a shallow git checkout without submodule"
    echo "headers. Download the official release tarball instead:"
    echo ""
    echo "  cd $SCRIPT_DIR/armeabi-deps/src"
    echo "  wget https://boostorg.jfrog.io/artifactory/main/release/1.85.0/source/boost_1_85_0.tar.bz2"
    echo "  tar xf boost_1_85_0.tar.bz2"
    echo "  cp -r boost_1_85_0/boost $PREFIX/include/"
    echo ""
    exit 1
fi

# ── Step 2: generate cmake wrapper configs ────────────────────────────────────
# The installed deps use capitalized target names (Ogg::ogg, FLAC::FLAC,
# Opus::opus) but snapcast's CMakeLists.txt calls find_package with lowercase
# names and expects lowercase namespaced targets (ogg::ogg, flac::flac, etc.).
# Soxr and tremor have no cmake config at all (built with autotools/cmake
# without proper config install).
# We generate thin wrapper configs that present the right names.

mkdir -p \
    "$CMAKE_WRAPPERS/ogg" \
    "$CMAKE_WRAPPERS/flac" \
    "$CMAKE_WRAPPERS/opus" \
    "$CMAKE_WRAPPERS/soxr" \
    "$CMAKE_WRAPPERS/tremor" \
    "$CMAKE_WRAPPERS/boost" \
    "$CMAKE_WRAPPERS/openssl"

# ogg: installed config provides Ogg::ogg, snapcast needs ogg::ogg
cat > "$CMAKE_WRAPPERS/ogg/oggConfig.cmake" << EOF
include("$PREFIX/lib/cmake/Ogg/OggConfig.cmake")
if(NOT TARGET ogg::ogg)
    add_library(ogg::ogg ALIAS Ogg::ogg)
endif()
EOF

# flac: installed config provides FLAC::FLAC, snapcast needs flac::flac
cat > "$CMAKE_WRAPPERS/flac/flacConfig.cmake" << EOF
include("$PREFIX/lib/cmake/FLAC/flac-config.cmake")
if(NOT TARGET flac::flac)
    add_library(flac::flac ALIAS FLAC::FLAC)
endif()
EOF

# opus: installed config provides Opus::opus, snapcast needs opus::opus
cat > "$CMAKE_WRAPPERS/opus/opusConfig.cmake" << EOF
include("$PREFIX/lib/cmake/Opus/OpusConfig.cmake")
if(NOT TARGET opus::opus)
    add_library(opus::opus ALIAS Opus::opus)
endif()
EOF

# soxr: no cmake config installed; define target manually
cat > "$CMAKE_WRAPPERS/soxr/soxrConfig.cmake" << EOF
if(NOT TARGET soxr::soxr)
    add_library(soxr::soxr STATIC IMPORTED)
    set_target_properties(soxr::soxr PROPERTIES
        IMPORTED_LOCATION "$PREFIX/lib/libsoxr.a"
        INTERFACE_INCLUDE_DIRECTORIES "$PREFIX/include"
    )
endif()
EOF

# tremor: no cmake config installed; define target manually
cat > "$CMAKE_WRAPPERS/tremor/tremorConfig.cmake" << EOF
if(NOT TARGET tremor::tremor)
    add_library(tremor::tremor STATIC IMPORTED)
    set_target_properties(tremor::tremor PROPERTIES
        IMPORTED_LOCATION "$PREFIX/lib/libvorbisidec.a"
        INTERFACE_INCLUDE_DIRECTORIES "$PREFIX/include/tremor"
    )
endif()
EOF

# boost: header-only interface target
cat > "$CMAKE_WRAPPERS/boost/boostConfig.cmake" << EOF
if(NOT TARGET boost::boost)
    add_library(boost::boost INTERFACE IMPORTED)
    set_target_properties(boost::boost PROPERTIES
        INTERFACE_INCLUDE_DIRECTORIES "$PREFIX/include"
    )
endif()
EOF

# openssl: wrapper for when libssl.a / libcrypto.a are built.
# BUILD_WITH_SSL=OFF is passed below so this is not used unless you build
# OpenSSL for armeabi and re-enable SSL.
# To build OpenSSL for armeabi with NDK 16:
#   export ANDROID_NDK_HOME=$NDK
#   export PATH=$NDK/toolchains/arm-linux-androideabi-4.9/prebuilt/linux-x86_64/bin:$PATH
#   cd armeabi-deps/src/openssl-3.2.0
#   ./Configure android-arm -D__ANDROID_API__=21 --prefix=$PREFIX no-shared
#   make -j$(nproc)
#   make install_sw
# Then change -DBUILD_WITH_SSL=OFF to -DBUILD_WITH_SSL=ON below.
cat > "$CMAKE_WRAPPERS/openssl/opensslConfig.cmake" << EOF
if(NOT TARGET openssl::ssl)
    add_library(openssl::ssl STATIC IMPORTED)
    set_target_properties(openssl::ssl PROPERTIES
        IMPORTED_LOCATION "$PREFIX/lib/libssl.a"
        INTERFACE_INCLUDE_DIRECTORIES "$PREFIX/include"
    )
endif()
if(NOT TARGET openssl::crypto)
    add_library(openssl::crypto STATIC IMPORTED)
    set_target_properties(openssl::crypto PROPERTIES
        IMPORTED_LOCATION "$PREFIX/lib/libcrypto.a"
        INTERFACE_INCLUDE_DIRECTORIES "$PREFIX/include"
    )
endif()
EOF

echo "cmake wrapper configs generated in $CMAKE_WRAPPERS"

# ── Step 3: build snapclient ──────────────────────────────────────────────────
echo ""
echo "=== Building snapclient for armeabi (ARMv6) ==="
echo "NDK:          $NDK"
echo "Source:       $SNAPCAST_SRC"
echo "Deps prefix:  $PREFIX"
echo "Build dir:    $BUILD_DIR"
echo "Output:       $JNILIBS_DIR/libsnapclient.so"
echo ""

mkdir -p "$BUILD_DIR"
cd "$BUILD_DIR"

cmake "$SNAPCAST_SRC" \
    -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN_FILE" \
    -DANDROID_ABI=armeabi \
    -DANDROID_PLATFORM=android-21 \
    -DANDROID_STL=c++_static \
    -DANDROID_TOOLCHAIN=clang \
    -DCMAKE_BUILD_TYPE=Release \
    -DBUILD_SERVER=OFF \
    -DBUILD_TESTS=OFF \
    -DBUILD_CLIENT=ON \
    -DBUILD_WITH_SSL=OFF \
    -DCMAKE_FIND_ROOT_PATH="$PREFIX;$CMAKE_WRAPPERS" \
    -DCMAKE_PREFIX_PATH="$PREFIX;$CMAKE_WRAPPERS" \
    -Dogg_DIR="$CMAKE_WRAPPERS/ogg" \
    -Dflac_DIR="$CMAKE_WRAPPERS/flac" \
    -Dopus_DIR="$CMAKE_WRAPPERS/opus" \
    -Dsoxr_DIR="$CMAKE_WRAPPERS/soxr" \
    -Dtremor_DIR="$CMAKE_WRAPPERS/tremor" \
    -Dboost_DIR="$CMAKE_WRAPPERS/boost" \
    -Dopenssl_DIR="$CMAKE_WRAPPERS/openssl"

cmake --build . -j "$(nproc)"

mkdir -p "$JNILIBS_DIR"
cp client/libsnapclient.so "$JNILIBS_DIR/libsnapclient.so"
"$STRIP" "$JNILIBS_DIR/libsnapclient.so"

echo ""
echo "=== Done ==="
echo "armeabi libsnapclient.so installed to: $JNILIBS_DIR/libsnapclient.so"
echo ""
echo "Now build the APK splits with:"
echo "  ./gradlew assembleRelease"
