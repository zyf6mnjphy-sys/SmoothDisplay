# SmoothDisplay

**Windows 10/11 x64** · [下载 Windows 版](https://github.com/zyf6mnjphy-sys/SmoothDisplay/releases?q=windows-) · [构建记录](https://github.com/zyf6mnjphy-sys/SmoothDisplay/actions/workflows/windows-release.yml)

解压 SmoothDisplay-windows-x64.zip 后双击 Install.cmd，安装到当前用户。需要 .NET Framework 4.8。主窗口或托盘面板按 Ctrl+Shift+U 手动检查更新。运行中每日匿名检查，确认后核对 GitHub 资产大小与 SHA-256，退出、安装并重启。请先保存工作并等待任务结束。安装包未做 Authenticode 签名。

**SmoothDisplay · macOS**　[下载 Apple Silicon 版](https://github.com/zyf6mnjphy-sys/SmoothDisplay/releases/latest) · [检查更新与发布说明](MacUpdates.md) · [自动构建](https://github.com/zyf6mnjphy-sys/SmoothDisplay/actions/workflows/mac-release.yml)

## Windows 版

支持 Windows 10 / 11 x64 和 .NET Framework 4.8。用 PowerShell 在仓库根目录执行以下命令。

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\windows\build.ps1 -Test
powershell -NoProfile -ExecutionPolicy Bypass -File .\windows\install.ps1
```

悬停托盘图标可查看当前显示器的比例、分辨率、刷新率及可选档位数。点击图标后，用「−」「+」挑选显示器和模式，点击「应用模式」试用。也可在面板里切换收藏模式、撤销、重新检测或打开系统缩放设置。

点击 ToolHub 中的工具名、直接运行程序或传入 `--panel` 打开托盘面板。开始菜单、ToolHub 右侧箭头和 `--show` 打开完整管理窗口。关闭窗口后仍在后台运行，可从面板底部退出。ToolHub 可管理开机自启。卸载请使用「设置 → 应用」，个人设置保留在 `%LOCALAPPDATA%\SmoothDisplay`。

可按显示器选择驱动列出的分辨率与刷新率，支持滑块、微调、比例筛选、刷新率锁定、收藏和撤销。应用时先通过驱动测试，再临时切换。请在 12 秒内确认保留，否则会尝试恢复上个模式。通过系统设置调整 Windows 缩放。此版本不安装虚拟显示驱动，不写入 macOS 专有的 HiDPI 覆盖配置。

管理窗口左侧显示当前模式和收藏，右侧可拖动两条滑块或从列表选取分辨率和刷新率。点击「应用模式」或双击收藏项开始试用。在倒计时窗口中点击「保留更改」才会保存，按 Esc 或「立即恢复」可取消试用。

```powershell
$exe = "$env:LOCALAPPDATA\Programs\SmoothDisplay\SmoothDisplay.exe"
& $exe --list | Out-String
& $exe --set 1920x1080@60
& $exe --set 1920x1080 '\\.\DISPLAY2'
```

`--set` 缺省选择主屏，省略刷新率会要求保留当前 Hz。命令行同样需要确认。自测仅枚举真实显示模式，用模拟驱动验证确认、拒绝及保存失败恢复流程，不改变当前显示模式。

## macOS 版

一款轻量的原生 macOS 菜单栏工具（类似 BetterDisplay 的核心功能），用于：

1. **平滑切换显示器分辨率**：原生 CoreGraphics 滑块与微调步进（`-` / `+`），支持平滑淡入淡出过渡、刷新率锁定、常用收藏快捷切换、一键撤销与 12 秒安全自动恢复。
2. **一键启用 HiDPI 高分辨率**：自动读取当前外接显示器的 `VendorID` / `ProductID`，按屏幕物理比例生成 Apple Silicon / Intel 兼容的 `scale-resolutions` 覆盖配置（支持 16px 超平滑步进、32px 步进、精选档位及自定义分辨率），写入前自动备份旧配置。
3. **虚拟高分屏（Dummy Screen）**：基于 macOS 原生 `CGVirtualDisplay` 在内存中即时创建 HiDPI 虚拟屏，无需重启或修改系统文件，支持一键将主屏镜像到虚拟屏。
4. **命令行支持**：同一二进制支持脚本化查询与切换分辨率。

## 运行与安装

已打包的应用位于 `dist/SmoothDisplay.app`，可直接双击运行或拖入 `/Applications` 目录：

```bash
# 重新编译并打包
./build.sh

# 运行单元测试
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test

# 启动菜单栏应用
open dist/SmoothDisplay.app
```

## 命令行用法

```bash
# 查看在线显示器与 HiDPI 状态
./dist/SmoothDisplay.app/Contents/MacOS/SmoothDisplay --list

# 平滑切换到指定 HiDPI 逻辑分辨率（保持当前刷新率）
./dist/SmoothDisplay.app/Contents/MacOS/SmoothDisplay --set 1920x1080

# 指定刷新率切换
./dist/SmoothDisplay.app/Contents/MacOS/SmoothDisplay --set 2048x1152@144
```
