# WaveTerm WSH Binary Extractor - Design Spec

**Date**: 2026-03-14
**Author**: Claude
**Status**: Draft

## 概述

本项目创建一个 GitHub repo，用于从官方 WaveTerm 发布包中提取 `wsh` 二进制文件，并通过 GitHub Releases 独立重新发布。

### 目标

1. 从 WaveTerm 的 .deb 安装包中提取所有平台的 `wsh` 二进制文件
2. 通过 GitHub Releases 重新发布这些二进制文件
3. 提供一键安装脚本供用户使用
4. 自动检测 WaveTerm 新版本并自动发布

## 需求总结

| 项 | 值 |
|---|---|
| Repo 名称 | waveterm-wsh |
| 二进制命名 | 保持原名（带版本号） |
| 触发方式 | extract.yml (workflow_dispatch), check-updates.yml (schedule) |
| 新版本处理 | 自动创建 release |
| 安装脚本 | 通用一键安装脚本 |

## 架构设计

### Repo 结构

```
waveterm-wsh/
├── .github/
│   └── workflows/
│       ├── extract.yml        # 主工作流：提取并发布
│       └── check-updates.yml  # 定时检查新版本
├── scripts/
│   ├── extract-wsh.sh         # 从 deb 包提取二进制的脚本
│   └── install.sh             # 用户的一键安装脚本
└── README.md                  # 使用说明
```

### 工作流设计

#### 1. extract.yml (主工作流)

**触发方式**: `workflow_dispatch`

**输入参数**:
- `version`: WaveTerm 版本号 (例如 `0.14.3`，不带 `v` 前缀)

**步骤**:
1. 检出代码
2. 验证版本号格式，检查该版本在 WaveTerm 是否存在
3. 通过 GitHub API 获取正确的 deb 包文件名
4. 下载 deb 包
5. 使用 `ar` 和 `tar` 解压 deb 包
6. 查找并提取所有 `wsh-*` 二进制文件
7. 验证提取的文件（检查文件大小、使用 `file` 命令确认类型）
8. 创建 GitHub Release (tag: `v{version}`)，如果已存在则跳过
9. 上传所有二进制文件作为 release assets

**需要提取的文件列表**:
- `wsh-{version}-darwin.arm64`
- `wsh-{version}-darwin.x64`
- `wsh-{version}-linux.arm64`
- `wsh-{version}-linux.x64`
- `wsh-{version}-linux.mips`
- `wsh-{version}-linux.mips64`
- `wsh-{version}-windows.arm64.exe`
- `wsh-{version}-windows.x64.exe`

#### 2. check-updates.yml (定时检查)

**触发方式**: `schedule` (每天 UTC 00:00)

**步骤**:
1. 调用 GitHub API 获取 `wavetermdev/waveterm` 的最新 release
2. 检查该版本是否已在本 repo 发布过 (比较 tag)
3. 如果未发布过，使用 Personal Access Token (PAT) 通过 `workflow_dispatch` 触发 `extract.yml` 工作流
4. 如果失败，创建 issue 通知

**Secret 配置**:
- 需要配置 `PAT` secret: 具有 `repo` 权限的 Personal Access Token

### 核心脚本设计

#### extract-wsh.sh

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
WSH_FILES=($(find . -name "wsh-*" -type f))
if [ ${#WSH_FILES[@]} -eq 0 ]; then
    echo "Error: No wsh-* files found"
    echo "Directory structure:"
    find . -type f | head -50
    exit 1
fi
echo "Found ${#WSH_FILES[@]} files:"
for f in "${WSH_FILES[@]}"; do
    echo "  - $(basename "${f}") ($(stat -f%z "${f}" 2>/dev/null || stat -c%s "${f}") bytes)"
    cp "${f}" "${OUTPUT_DIR}/"
done
echo "::endgroup::"

# 验证文件
echo "::group::Verifying extracted files"
cd "${OUTPUT_DIR}"
for f in wsh-*; do
    if [ -f "${f}" ]; then
        echo "  ${f}: $(stat -f%z "${f}" 2>/dev/null || stat -c%s "${f}") bytes"
        if command -v file >/dev/null 2>&1; then
            echo "    Type: $(file "${f}")"
        fi
    fi
done
echo "::endgroup::"

echo "Successfully extracted to ${OUTPUT_DIR}"
```

#### install.sh

一键安装脚本，功能：
- 自动检测操作系统 (`$(uname -s)`)
- 自动检测架构 (`$(uname -m)`)
- 映射到对应的二进制文件名
- 下载最新版本或指定版本
- 安装到 `~/.waveterm/bin/` 并添加执行权限
- 提示用户如何添加到 PATH

**平台映射表**:

| uname -s | uname -m | 文件名后缀 |
|---|---|---|
| Darwin | arm64, aarch64 | darwin.arm64 |
| Darwin | x86_64, amd64 | darwin.x64 |
| Linux | aarch64, arm64 | linux.arm64 |
| Linux | x86_64, amd64 | linux.x64 |
| Linux | mips | linux.mips |
| Linux | mips64 | linux.mips64 |
| MINGW*, MSYS*, CYGWIN* | aarch64, arm64 | windows.arm64.exe |
| MINGW*, MSYS*, CYGWIN* | x86_64, amd64 | windows.x64.exe |

### GitHub Releases 配置

- Release tag: `v{version}` (与 WaveTerm 保持一致)
- Release title: `WaveTerm WSH v{version}`
- Release body: 自动生成，包含对官方 release 的链接
- Assets: 所有提取的 `wsh-*` 二进制文件

### 权限配置

GitHub Actions 需要的权限:
- `contents: write` - 用于创建 release 和上传 assets
- `actions: write` - 用于 check-updates.yml 触发 extract.yml (需要 PAT)

### 错误处理

1. **下载失败**: 重试 3 次，每次间隔 5 秒
2. **解压失败**: 清理临时文件，退出并报错
3. **找不到二进制文件**: 列出解压后的目录结构，便于调试
4. **Release 已存在**: 跳过创建，提示用户
5. **定时检查失败**: 创建 issue 通知

### Race Condition 防护

- 在创建 release 前再次检查是否已存在
- 使用 GitHub API 的幂等性 (`soft-save`)

## 非目标 (YAGNI)

- 不构建 WaveTerm 从源码
- 不修改 wsh 二进制文件内容
- 不提供除 wsh 之外的其他 WaveTerm 组件
- 不支持通过 issue 评论触发 (暂时不需要)
- 不提供 repository_dispatch API 触发 (暂时不需要)
- 不提供 rollback/delete release 工作流 (手动处理)

## 成功标准

- [ ] 可以通过手动触发 workflow 提取指定版本的 wsh 二进制
- [ ] 可以定时检查并自动发布新版本
- [ ] 所有目标平台的二进制文件都正确上传到 release
- [ ] 安装脚本可以在各平台正确下载并安装 wsh
- [ ] README 文档清晰说明如何使用
