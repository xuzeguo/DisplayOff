# DisplayOff

macOS 菜单栏一键息屏工具（Apple Silicon / macOS 13+，本机验证于 Mac mini M4 + macOS 15.7.5）。

**左键点击菜单栏月亮图标 → 所有显示器背光立即熄灭；移动鼠标或按键盘 → 显示立即恢复。**
系统保持运行、不进入睡眠，后台程序与网络不受影响。

## 功能

- 菜单栏常驻（无 Dock 图标，`LSUIElement`），左键点击立即息屏
- 右键（或 Control+点击）菜单：立即息屏 / 开机自启 / 关于 / 退出
- 开机自启通过 `SMAppService`（macOS 13+ 原生登录项）
- 唤醒完全由 macOS 原生处理（鼠标 / 键盘 / 触控板），无需任何额外代码

## 原理

调用 macOS 原生命令：

```bash
/usr/bin/pmset displaysleepnow
```

- 停止向显示器送信号 → 显示器进入待机 → **背光真正熄灭**（区别于 DDC 亮度调 0 的微亮状态）
- 仅显示器睡眠，系统不睡眠（配合 `pmset sleep 0` 或现有电源设置）
- 无需管理员权限、无需内核扩展、不修改 SIP、不安装驱动

## 已知特性（来自实机调研，详见 docs/）

在三屏实测（DELL S2722DC / 三星 ViewFinity S6 S61B / DELL D2720DS）中：

- 背光真熄、Mac 保持运行、唤醒后分辨率/刷新率/桌面拓扑不变 —— 已验证
- 三星 S61B（内置 HDMI）在待机期间与唤醒瞬间会短暂拉低 HPD（约 1 秒），
  可能引起个别窗口位置变化；两台 Dell 链路全程稳定
- 若追求"绝对零窗口跳动"，需让显示链路不进入睡眠（DDC 调暗方案），
  详见 `docs/research/Mac_mini_M4_三屏息屏诊断报告.md` 第 5–8 节

## 构建与安装

仅依赖系统自带 `clang`（Command Line Tools），无需 Xcode 工程：

```bash
./install.sh        # 构建 + 安装到 ~/Applications + 启动
```

或分步：

```bash
./build.sh                      # 产物 build/DisplayOff.app
cp -R build/DisplayOff.app ~/Applications/
open ~/Applications/DisplayOff.app
```

## 使用

| 操作 | 效果 |
|---|---|
| 左键点击菜单栏月亮图标 | 三屏立即息屏（背光熄灭） |
| 移动鼠标 / 按键盘 | 显示恢复 |
| 右键图标 | 菜单：立即息屏 / 开机自启 / 关于 / 退出 |

## 回滚 / 卸载

1. 右键图标 → 退出 DisplayOff
2. 若开过开机自启：先在菜单关闭"开机自启"（或 系统设置 > 通用 > 登录项 移除）
3. 删除 `~/Applications/DisplayOff.app`

本工具不修改任何系统设置；`pmset displaysleepnow` 为一次性动作，无残留配置。

## 项目结构

```
DisplayOff/
├── Sources/DisplayOff/main.m       # 全部源码（Objective-C / AppKit 菜单栏应用）
├── Info.plist                      # LSUIElement 菜单栏应用配置
├── build.sh                        # 构建脚本
├── install.sh                      # 构建 + 安装 + 启动
├── README.md
└── docs/
    ├── research/                   # 三屏息屏调研报告与实测证据
    │   ├── Mac_mini_M4_三屏息屏诊断报告.md
    │   ├── evidence/               # pmset displaysleepnow 实测原始数据
    │   └── tools/ddc_probe.c       # 只读 DDC/CI + EDID 探测工具源码
    └── ...
```

## 许可

私有项目，保留所有权利。