# MiniMax Code for Linux (AppImage Builder)

将官方 **MiniMax Code**（原 MiniMax Agent 桌面端）Windows 64 位安装包，一键重新打包为 **100% Linux 原生运行的 `.AppImage`**，支持 **大陆版（`cn`）** 与 **国际版（`global`）**。

> **为什么做这个项目？**
> MiniMax Code 官方目前只提供了 Windows 和 macOS 桌面安装包，没有提供 Linux 桌面端。实际上它的核心应用本身基于跨平台的 Electron，只需要将其中的 `app.asar` 提取出来，换上同版本的 Linux 原生 Electron 外壳，并重新编译几个原生模块（`better-sqlite3`、`node-pty`、`@vscode/ripgrep`），即可在 Ubuntu / Arch / Fedora 等 Linux 发行版上原生流畅运行。

---

## 特性

- **100% Linux 原生体验**：无需 Wine / Bottles / 虚拟机，直接原生运行
- **中文输入法完美跟手**：原生支持 `fcitx5` / `ibus` 输入法光标跟随
- **界面与功能一致**：直接加载官方 `app.asar`，包含完整 UI、M4 模型、Bunny、本地项目、内置终端、插件与技能、远程控制等
- **双版本自动追踪最新**：自动读取官方 `latest.yml`，支持 `--region cn`（大陆版）和 `--region global`（国际版）
- **单文件便携**：输出独立 `.AppImage`，双击或终端直接运行，支持 GitHub Actions 云端自动构建

---

## 快速开始（本地构建）

### 1. 环境依赖（以 Ubuntu / Debian 为例）

```bash
sudo apt update
sudo apt install -y curl p7zip-full python3 build-essential ffmpeg libfuse2t64
```

需要 Node.js 20+（推荐 Node.js 22+）。

### 2. 一键打包 AppImage

```bash
git clone https://github.com/leebbs/minimax-code-linux.git
cd minimax-code-linux
chmod +x build-appimage.sh

# 打包大陆版（默认，自动拉取最新版本）
./build-appimage.sh --region cn

# 或打包国际版
./build-appimage.sh --region global

# 也可以指定版本号，或使用本地已下载的安装包
./build-appimage.sh --region cn --version 3.1.25
./build-appimage.sh --region cn --installer ~/Downloads/MiniMax-Code-Setup-3.1.25-x64.exe
```

打包完成后，会在 `dist/` 目录生成类似：

```text
dist/MiniMax-Code-3.1.25-cn-x86_64.AppImage
```

### 3. 运行

```bash
chmod +x dist/MiniMax-Code-*-x86_64.AppImage
./dist/MiniMax-Code-*-x86_64.AppImage
```

---

## 通过 GitHub Actions 云端构建

Fork 本仓库后，进入 GitHub 仓库的 **Actions → Build MiniMax Code Linux AppImage → Run workflow**：
- 选择 `region`（`cn` 大陆版 / `global` 国际版）
- 可选填 `version`（留空则自动拉取官方最新版）
- 构建完成后在 Workflow 的 **Artifacts** 中下载 `.AppImage` 即可。

---

## 已知说明

1. **Computer Use（桌面操控）**：依赖官方 Windows/macOS 闭源驱动库，Linux 下不可用，不影响编程与日常使用。
2. **版本更新**：不支持直接点击客户端内置的 Windows 自动更新；有新版本时重新执行一次 `./build-appimage.sh` 即可生成新版 AppImage（本地登录态与项目数据保存在 `~/.config/MiniMax` 与 `~/.minimax`，升级不会丢失）。

---

## 免责声明 / Disclaimer

本项目仅提供开源的 Linux 打包构建脚本，**不包含、不分发任何 MiniMax 闭源二进制文件或专有代码**。构建过程直接从 MiniMax 官方公开 CDN 下载官方安装包并在用户本地（或用户自己的 CI 环境）进行重新打包。MiniMax 及 MiniMax Code 商标与软件版权归上海稀宇科技有限公司（MiniMax）所有。

## License

MIT
