#!/usr/bin/env bash
set -euo pipefail

BUILD_TYPE="${1:-Release}"
PROFILE="conan/profiles/linux-armv8-gcc13"
PRESET="conan-$(echo "${BUILD_TYPE}" | tr '[:upper:]' '[:lower:]')"

conan install . --build=missing \
    -pr:h="${PROFILE}" -pr:b="${PROFILE}" \
    -s build_type="${BUILD_TYPE}"

cmake --preset "${PRESET}"
cmake --build --preset "${PRESET}"
ctest --preset "${PRESET}" --output-on-failure
