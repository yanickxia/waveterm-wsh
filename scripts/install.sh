#!/bin/bash
# WaveTerm WSH 一键安装脚本
#
# 使用方法:
#   curl -sSL https://raw.githubusercontent.com/yanickxia/waveterm-wsh/main/scripts/install.sh | bash
#   curl -sSL https://raw.githubusercontent.com/yanickxia/waveterm-wsh/main/scripts/install.sh | VERSION=0.14.3 bash
#   curl -sSL https://raw.githubusercontent.com/yanickxia/waveterm-wsh/main/scripts/install.sh | INSTALL_DIR=/usr/local/bin bash

set -euo pipefail

REPO_OWNER="${REPO_OWNER:-yanickxia}"
REPO_NAME="${REPO_NAME:-waveterm-wsh}"
INSTALL_DIR="${INSTALL_DIR:-$HOME/.waveterm/bin}"
VERSION="${VERSION:-latest}"

# 颜色输出
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

log_info() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# 检测操作系统
detect_os() {
    case "$(uname -s)" in
        Darwin*) echo "darwin" ;;
        Linux*) echo "linux" ;;
        MINGW*|MSYS*|CYGWIN*) echo "windows" ;;
        *)
            log_error "Unsupported OS: $(uname -s)"
            exit 1
            ;;
    esac
}

# 检测架构
detect_arch() {
    local arch
    arch="$(uname -m)"
    case "${arch}" in
        arm64|aarch64) echo "arm64" ;;
        x86_64|amd64) echo "x64" ;;
        mips) echo "mips" ;;
        mips64) echo "mips64" ;;
        *)
            log_error "Unsupported architecture: ${arch}"
            exit 1
            ;;
    esac
}

# 获取最新版本
get_latest_version() {
    local release_data
    release_data="$(curl -sSL "https://api.github.com/repos/${REPO_OWNER}/${REPO_NAME}/releases/latest")"
    echo "${release_data}" | jq -r '.tag_name' | sed 's/^v//'
}

# 下载二进制
download_binary() {
    local version="$1"
    local os="$2"
    local arch="$3"
    local output_file="$4"

    local ext=""
    if [ "${os}" = "windows" ]; then
        ext=".exe"
    fi

    local filename="wsh-${version}-${os}.${arch}${ext}"
    local url="https://github.com/${REPO_OWNER}/${REPO_NAME}/releases/download/v${version}/${filename}"

    log_info "Downloading ${filename}..."
    for i in {1..3}; do
        if curl -sSL -f -o "${output_file}" "${url}"; then
            return 0
        fi
        if [ "${i}" = "3" ]; then
            log_error "Failed to download after 3 attempts"
            return 1
        fi
        log_warn "Retrying download..."
        sleep 2
    done
}

# 主函数
main() {
    local os arch version binary_name

    os="$(detect_os)"
    arch="$(detect_arch)"

    log_info "Detected OS: ${os}, Arch: ${arch}"

    if [ "${VERSION}" = "latest" ]; then
        version="$(get_latest_version)"
        if [ -z "${version}" ] || [ "${version}" = "null" ]; then
            log_error "Could not get latest version"
            exit 1
        fi
    else
        version="${VERSION}"
    fi

    log_info "Installing version: ${version}"
    log_info "Install directory: ${INSTALL_DIR}"

    # 创建安装目录
    mkdir -p "${INSTALL_DIR}"

    binary_name="${INSTALL_DIR}/wsh"
    if ! download_binary "${version}" "${os}" "${arch}" "${binary_name}"; then
        exit 1
    fi

    chmod +x "${binary_name}"

    log_info "Successfully installed to ${binary_name}"
    echo ""
    echo "Add the following to your shell config (~/.bashrc, ~/.zshrc, etc.):"
    echo ""
    echo "  export PATH=\"${INSTALL_DIR}:\$PATH\""
    echo ""
    echo "Or run this command to add it temporarily:"
    echo ""
    echo "  export PATH=\"${INSTALL_DIR}:\$PATH\""
    echo ""
}

main "$@"
