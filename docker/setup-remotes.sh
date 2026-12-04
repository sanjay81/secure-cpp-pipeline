#!/usr/bin/env bash
set -euo pipefail

NEXUS_URL="${NEXUS_URL:-http://nexus:8081}"
REMOTE="nexus"

: "${CONAN_LOGIN_USERNAME:?Set CONAN_LOGIN_USERNAME}"
: "${CONAN_PASSWORD:?Set CONAN_PASSWORD}"

conan remote remove conancenter 2>/dev/null || true
conan remote add "${REMOTE}" "${NEXUS_URL}/repository/conan-group/" --force
conan remote login "${REMOTE}" "${CONAN_LOGIN_USERNAME}" -p "${CONAN_PASSWORD}"
conan remote list