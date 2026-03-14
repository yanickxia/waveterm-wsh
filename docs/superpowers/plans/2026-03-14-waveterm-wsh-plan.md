# WaveTerm WSH Extractor Implementation Plan

> **For agentic workers:** REQUIRED: Use superpowers:subagent-driven-development (if subagents available) or superpowers:executing-plans to implement this plan. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a GitHub repo that extracts wsh binaries from WaveTerm deb packages and re-releases them with an install script.

**Architecture:** Use GitHub Actions workflows to download/deb packages, extract binaries, create releases, and check for updates. Bash scripts handle extraction logic and user installation.

**Tech Stack:** GitHub Actions, Bash, GitHub API

---

## Chunk 1: Repository Setup and Core Scripts

### Task 1: Create extract-wsh.sh script

**Files:**
- Create: `scripts/extract-wsh.sh`

- [ ] **Step 1: Create the script file with shebang and strict mode**

```bash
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
```

- [ ] **Step 2: Make the script executable**

Run: `chmod +x scripts/extract-wsh.sh`

- [ ] **Step 3: Verify script exists and is executable**

Run: `ls -la scripts/`
Expected: `extract-wsh.sh` with `rwxr-xr-x` permissions

---

### Task 2: Create install.sh script

**Files:**
- Create: `scripts/install.sh`

- [ ] **Step 1: Create the install script**

```bash
#!/bin/bash
# WaveTerm WSH 一键安装脚本

set -euo pipefail

REPO_OWNER="${REPO_OWNER:-CHANGE_ME}"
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
```

- [ ] **Step 2: Make the install script executable**

Run: `chmod +x scripts/install.sh`

- [ ] **Step 3: Verify script exists and is executable**

Run: `ls -la scripts/`
Expected: `install.sh` with `rwxr-xr-x` permissions

---

### Task 3: Create README.md

**Files:**
- Create: `README.md`

- [ ] **Step 1: Write README documentation**

```markdown
# WaveTerm WSH Binaries

独立发布的 [WaveTerm](https://github.com/wavetermdev/waveterm) `wsh` 二进制文件。

## 快速安装

### 一键安装脚本

```bash
curl -sSL https://raw.githubusercontent.com/USERNAME/waveterm-wsh/main/scripts/install.sh | REPO_OWNER=USERNAME bash
```

安装后，将 `~/.waveterm/bin` 添加到你的 PATH：

```bash
export PATH="$HOME/.waveterm/bin:$PATH"
```

### 手动下载

从 [Releases](https://github.com/USERNAME/waveterm-wsh/releases) 页面下载适合你平台的二进制文件。

## 支持的平台

| 平台 | 架构 | 文件名 |
|------|------|--------|
| macOS | arm64 (Apple Silicon) | `wsh-{version}-darwin.arm64` |
| macOS | x64 (Intel) | `wsh-{version}-darwin.x64` |
| Linux | arm64 | `wsh-{version}-linux.arm64` |
| Linux | x64 | `wsh-{version}-linux.x64` |
| Linux | mips | `wsh-{version}-linux.mips` |
| Linux | mips64 | `wsh-{version}-linux.mips64` |
| Windows | arm64 | `wsh-{version}-windows.arm64.exe` |
| Windows | x64 | `wsh-{version}-windows.x64.exe` |

## 手动触发提取

你可以通过 GitHub Actions 手动触发提取指定版本的 `wsh` 二进制：

1. 前往 [Actions](../../actions/workflows/extract.yml)
2. 点击 "Run workflow"
3. 输入 WaveTerm 版本号（例如 `0.14.3`）
4. 点击 "Run workflow"

## 自动更新检查

本仓库每天自动检查 WaveTerm 的新版本。如果发现新版本，会自动触发提取并发布。

## 设置说明（仓库维护者）

### 必需的 Secrets

在仓库设置中配置以下 Secrets：

- `PAT`: 具有 `repo` 权限的 Personal Access Token，用于触发工作流

### 安装后配置

推送到 GitHub 后，请修改以下内容：

1. 在 `README.md` 中，将 `USERNAME` 替换为你的 GitHub 用户名
2. 在 `scripts/install.sh` 中，将 `CHANGE_ME` 替换为你的 GitHub 用户名，或者删除默认值让用户通过环境变量指定

## 关于

本仓库仅从官方 WaveTerm 发布包中提取 `wsh` 二进制文件，不修改任何代码。WaveTerm 版权归原作者所有。

- [WaveTerm 官方仓库](https://github.com/wavetermdev/waveterm)
```

---

## Chunk 2: GitHub Actions Workflows

### Task 4: Create extract.yml workflow

**Files:**
- Create: `.github/workflows/extract.yml`

- [ ] **Step 1: Create the workflow directory**

Run: `mkdir -p .github/workflows`

- [ ] **Step 2: Write the extract.yml workflow**

```yaml
name: Extract and Release WSH Binaries

on:
  workflow_dispatch:
    inputs:
      version:
        description: 'WaveTerm version to extract (e.g., 0.14.3)'
        required: true
        type: string

permissions:
  contents: write

jobs:
  check-release:
    runs-on: ubuntu-latest
    outputs:
      version: ${{ steps.validate.outputs.version }}
      exists: ${{ steps.check_release.outputs.exists }}
    steps:
      - name: Validate version
        id: validate
        run: |
          VERSION="${{ github.event.inputs.version }}"
          # Remove v prefix if present
          VERSION="${VERSION#v}"
          echo "version=${VERSION}" >> "$GITHUB_OUTPUT"

          # Check if version exists on WaveTerm
          HTTP_STATUS=$(curl -sSL -w "%{http_code}" -o /dev/null \
            "https://api.github.com/repos/wavetermdev/waveterm/releases/tags/v${VERSION}")
          if [ "${HTTP_STATUS}" != "200" ]; then
            echo "Error: Version v${VERSION} not found on WaveTerm"
            exit 1
          fi

      - name: Check if release already exists
        id: check_release
        run: |
          VERSION="${{ steps.validate.outputs.version }}"
          HTTP_STATUS=$(curl -sSL -w "%{http_code}" -o /dev/null \
            -H "Authorization: token ${{ github.token }}" \
            "https://api.github.com/repos/${{ github.repository }}/releases/tags/v${VERSION}")
          if [ "${HTTP_STATUS}" = "200" ]; then
            echo "exists=true" >> "$GITHUB_OUTPUT"
          else
            echo "exists=false" >> "$GITHUB_OUTPUT"
          fi

  extract:
    needs: check-release
    if: needs.check-release.outputs.exists == 'false'
    runs-on: ubuntu-latest
    steps:
      - name: Checkout code
        uses: actions/checkout@v4

      - name: Install dependencies
        run: sudo apt-get update && sudo apt-get install -y ar jq file

      - name: Run extract script
        run: scripts/extract-wsh.sh "${{ needs.check-release.outputs.version }}"

      - name: List extracted files
        run: |
          ls -la dist/

      - name: Create release
        id: create_release
        uses: softprops/action-gh-release@v1
        with:
          tag_name: v${{ needs.check-release.outputs.version }}
          name: WaveTerm WSH v${{ needs.check-release.outputs.version }}
          body: |
            WSH binaries extracted from WaveTerm v${{ needs.check-release.outputs.version }}

            Original release: https://github.com/wavetermdev/waveterm/releases/tag/v${{ needs.check-release.outputs.version }}
          files: dist/wsh-*
          draft: false
          prerelease: false
        env:
          GITHUB_TOKEN: ${{ github.token }}

  skip:
    needs: check-release
    if: needs.check-release.outputs.exists == 'true'
    runs-on: ubuntu-latest
    steps:
      - name: Skip message
        run: echo "Release v${{ needs.check-release.outputs.version }} already exists, skipping."
```

---

### Task 5: Create check-updates.yml workflow

**Files:**
- Create: `.github/workflows/check-updates.yml`

- [ ] **Step 1: Write the check-updates.yml workflow**

```yaml
name: Check for WaveTerm Updates

on:
  schedule:
    # 每天 UTC 00:00 运行
    - cron: '0 0 * * *'
  workflow_dispatch:

permissions:
  issues: write

jobs:
  check:
    runs-on: ubuntu-latest
    steps:
      - name: Checkout code
        uses: actions/checkout@v4

      - name: Get latest WaveTerm release
        id: waveterm_latest
        run: |
          RELEASE_DATA=$(curl -sSL "https://api.github.com/repos/wavetermdev/waveterm/releases/latest")
          TAG_NAME=$(echo "${RELEASE_DATA}" | jq -r '.tag_name')
          VERSION="${TAG_NAME#v}"
          echo "version=${VERSION}" >> "$GITHUB_OUTPUT"
          echo "tag_name=${TAG_NAME}" >> "$GITHUB_OUTPUT"

      - name: Check if version exists in this repo
        id: check_exists
        run: |
          VERSION="${{ steps.waveterm_latest.outputs.version }}"
          HTTP_STATUS=$(curl -sSL -w "%{http_code}" -o /dev/null \
            "https://api.github.com/repos/${{ github.repository }}/releases/tags/v${VERSION}")
          if [ "${HTTP_STATUS}" = "200" ]; then
            echo "exists=true" >> "$GITHUB_OUTPUT"
          else
            echo "exists=false" >> "$GITHUB_OUTPUT"
          fi

      - name: Exit if already exists
        if: steps.check_exists.outputs.exists == 'true'
        run: |
          echo "Version v${{ steps.waveterm_latest.outputs.version }} already exists, nothing to do."
          exit 0

      - name: Trigger extract workflow
        id: trigger
        uses: benc-uk/workflow-dispatch@v1
        with:
          workflow: extract.yml
          token: ${{ secrets.PAT }}
          inputs: |
            {
              "version": "${{ steps.waveterm_latest.outputs.version }}"
            }

      - name: Create issue on failure
        if: failure()
        uses: dacbd/create-issue-action@v1
        with:
          token: ${{ github.token }}
          title: "Failed to process WaveTerm update v${{ steps.waveterm_latest.outputs.version }}"
          body: |
            Automatic update to WaveTerm v${{ steps.waveterm_latest.outputs.version }} failed.

            Please check the Actions logs for more details.

            **Setup required:**
            - Make sure the `PAT` secret is configured in repository settings
            - The PAT should have `repo` scope permissions
          labels: |
            bug
            automation
```

- [ ] **Step 2: Remember to configure PAT secret**

After pushing to GitHub, go to **Settings > Secrets and variables > Actions > New repository secret** and add:

- Name: `PAT`
- Value: Your Personal Access Token with `repo` scope

---

## Chunk 3: Final Setup and Verification

### Task 6: Create .gitignore

**Files:**
- Create: `.gitignore`

- [ ] **Step 1: Write .gitignore**

```
# Build output
dist/

# Temporary files
*.tmp
*.temp
.DS_Store

# IDE
.vscode/
.idea/
*.swp
*.swo
*~
```

### Task 7: Initialize git repository and push to GitHub

**Files:**
- Modify: local git repo

- [ ] **Step 1: Initialize git repo**

Run:
```bash
git init
git add .
git commit -m "Initial commit: WaveTerm WSH extractor"
```

- [ ] **Step 2: Create repository on GitHub**

Go to https://github.com/new and create a new repository named `waveterm-wsh`.

- [ ] **Step 3: Push to GitHub**

```bash
git remote add origin https://github.com/YOUR_USERNAME/waveterm-wsh.git
git branch -M main
git push -u origin main
```

- [ ] **Step 4: Update placeholder values**

After pushing, update these files with your actual GitHub username:
1. `README.md` - replace `USERNAME`
2. `scripts/install.sh` - replace `CHANGE_ME` or remove the default

---

## Summary

| Component | File |
|-----------|------|
| Extraction script | `scripts/extract-wsh.sh` |
| Install script | `scripts/install.sh` |
| Extract workflow | `.github/workflows/extract.yml` |
| Check updates workflow | `.github/workflows/check-updates.yml` |
| Documentation | `README.md` |
| Git ignore | `.gitignore` |

**Important Post-Setup Steps:**
1. Configure `PAT` secret in repository settings
2. Update placeholder values in README and install.sh
