# WaveTerm WSH Binaries

独立发布的 [WaveTerm](https://github.com/wavetermdev/waveterm) `wsh` 二进制文件。

## 快速安装

### 一键安装脚本

安装最新版本到 `~/.waveterm/bin/`:

```bash
curl -sSL https://raw.githubusercontent.com/yanickxia/waveterm-wsh/main/scripts/install.sh | bash
```

**其他用法：**

```bash
# 安装指定版本
curl -sSL https://raw.githubusercontent.com/yanickxia/waveterm-wsh/main/scripts/install.sh | VERSION=0.14.3 bash

# 安装到自定义目录
curl -sSL https://raw.githubusercontent.com/yanickxia/waveterm-wsh/main/scripts/install.sh | INSTALL_DIR=/usr/local/bin bash
```

安装后，将 `~/.waveterm/bin` 添加到你的 PATH：

```bash
export PATH="$HOME/.waveterm/bin:$PATH"
```

### 手动下载

从 [Releases](https://github.com/yanickxia/waveterm-wsh/releases) 页面下载适合你平台的二进制文件，保存为 `wsh` 并放到 PATH 目录中。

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

## 关于

本仓库仅从官方 WaveTerm 发布包中提取 `wsh` 二进制文件，不修改任何代码。WaveTerm 版权归原作者所有。

- [WaveTerm 官方仓库](https://github.com/wavetermdev/waveterm)
