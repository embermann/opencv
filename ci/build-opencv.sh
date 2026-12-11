#!/usr/bin/env bash
# Builds the OpenCV Java jar and the native library for the machine it runs on.
#
# Usage: ci/build-opencv.sh <OpenCV version> <output directory> [extra CMake arguments]
# Needs: a C++ compiler, cmake, make, curl, ant, python3 and a JDK.
set -euxo pipefail

version=$1
mkdir -p "$2"
out=$(cd "$2" && pwd)
shift 2

# Ubuntu's default-jdk; on the macOS runners setup-java has already set JAVA_HOME.
export JAVA_HOME=${JAVA_HOME:-/usr/lib/jvm/default-java}

# Tell OpenCV where ant is. Left to search, it finds /bin/ant on Ubuntu 20.04, which ant cannot
# start from, and then silently builds the jar another way, without the Java sources.
ANT_DIR=$(dirname "$(dirname "$(command -v ant)")")
export ANT_DIR

src=$(mktemp -d)
curl -fsSL "https://github.com/opencv/opencv/archive/$version.tar.gz" | tar -xz -C "$src"
mkdir "$src/build"
cd "$src/build"

# One static library with everything in it: no dependency on libraries installed on the user's machine.
cmake \
  -D CMAKE_BUILD_TYPE=RELEASE \
  -D BUILD_SHARED_LIBS=OFF \
  -D OPENCV_FORCE_3RDPARTY_BUILD=ON \
  -D OPENCV_ENABLE_NONFREE=ON \
  -D BUILD_JAVA=ON \
  -D BUILD_FAT_JAVA_LIB=ON \
  -D OPENCV_JAVA_CLEANING_API=cleaner \
  -D BUILD_PERF_TESTS=OFF \
  -D BUILD_TESTS=OFF \
  -D BUILD_EXAMPLES=OFF \
  -D BUILD_DOCS=OFF \
  -D BUILD_PACKAGE=OFF \
  -D BUILD_opencv_python2=OFF \
  -D BUILD_opencv_python3=OFF \
  -D BUILD_opencv_apps=OFF \
  -D BUILD_opencv_gapi=OFF \
  "$@" \
  "../opencv-$version"
make -j"$(getconf _NPROCESSORS_ONLN)"

cp bin/opencv-*.jar lib/libopencv_java* "$out"
