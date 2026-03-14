#!/bin/bash
# 从 deb 包提取 wsh 二进制文件

set -euo pipefail

# 清理函数
cleanup() {
    if [ -n "${TMP_DIR:-}" ] && [ -d "${TMP_DIR}" ]; then
        rm -rf "${TMP_DIR}"
    fi
}
trap cleanup EXIT

# 版本号处理（去除 v 前缀）
VERSION="${1#v}"
if [ -z "${VERSION}" ]; then
    echo "Usage: $0 <version>"
    exit 1
fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_DIR="$(mktemp -d -t waveterm-extract.XXXXXX)"
OUTPUT_DIR="${REPO_ROOT}/dist"
DEB_URL=""

# 创建目录
mkdir -p "${OUTPUT_DIR}"
cd "${TMP_DIR}"

echo "::group::Fetching release info for v${VERSION}"
# 通过 GitHub API 获取正确的 asset 文件名
RELEASE_DATA="$(curl -sSL "https://api.github.com/repos/wavetermdev/waveterm/releases/tags/v${VERSION}")"
DEB_FILE="$(echo "${RELEASE_DATA}" | jq -r '.assets[].name | select(test(".*linux.*amd64.*\\.deb"))' | head -n1)"
if [ -z "${DEB_FILE}" ] || [ "${DEB_FILE}" = "null" ]; then
    echo "Error: Could not find deb package for v${VERSION}"
    echo "Available assets:"
    echo "${RELEASE_DATA}" | jq -r '.assets[].name'
    exit 1
fi
DEB_URL="https://github.com/wavetermdev/waveterm/releases/download/v${VERSION}/${DEB_FILE}"
echo "Found deb package: ${DEB_FILE}"
echo "::endgroup::"

# 下载 deb 包（重试3次）
echo "::group::Downloading ${DEB_URL}"
for i in {1..3}; do
    if wget --tries=3 --wait=5 -O "${DEB_FILE}" "${DEB_URL}"; then
        break
    fi
    if [ "${i}" = "3" ]; then
        echo "Error: Failed to download after 3 attempts"
        exit 1
    fi
    echo "Retrying download..."
    sleep 5
done
echo "::endgroup::"

# 解压 deb 包
echo "::group::Extracting deb package"
ar x "${DEB_FILE}"
if [ -f data.tar.xz ]; then
    tar -xf data.tar.xz
elif [ -f data.tar.gz ]; then
    tar -xf data.tar.gz
else
    echo "Error: Could not find data.tar.*"
    ls -la
    exit 1
fi
echo "::endgroup::"

# 查找并复制 wsh 二进制文件
echo "::group::Finding wsh binaries"
# shellcheck disable=SC2207
WSH_FILES=($(find . -name "wsh-*" -type f))
if [ ${#WSH_FILES[@]} -eq 0 ]; then
    echo "Error: No wsh-* files found"
    echo "Directory structure:"
    find . -type f | head -50
    exit 1
fi
echo "Found ${#WSH_FILES[@]} files:"
for f in "${WSH_FILES[@]}"; do
    fname="$(basename "${f}")"
    if stat -f%z "${f}" >/dev/null 2>&1; then
        fsize="$(stat -f%z "${f}")"
    else
        fsize="$(stat -c%s "${f}")"
    fi
    echo "  - ${fname} (${fsize} bytes)"
    cp "${f}" "${OUTPUT_DIR}/"
done
echo "::endgroup::"

# 验证文件
echo "::group::Verifying extracted files"
cd "${OUTPUT_DIR}"
for f in wsh-*; do
    if [ -f "${f}" ]; then
        if stat -f%z "${f}" >/dev/null 2>&1; then
            fsize="$(stat -f%z "${f}")"
        else
            fsize="$(stat -c%s "${f}")"
        fi
        echo "  ${f}: ${fsize} bytes"
        if command -v file >/dev/null 2>&1; then
            echo "    Type: $(file "${f}")"
        fi
    fi
done
echo "::endgroup::"

echo "Successfully extracted to ${OUTPUT_DIR}"
