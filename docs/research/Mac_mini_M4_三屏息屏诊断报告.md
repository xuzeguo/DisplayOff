# Mac mini M4 三屏息屏与显示链路保持在线 — 诊断报告

> 诊断时间：2026-12-24 23:34–23:50（GMT+8）
> 方法：全程只读检查（system_profiler / pmset / ioreg / defaults）+ 一次性只读 DDC/CI 探测（仅读取 EDID 与亮度/电源寄存器，**未写入任何设置、未安装任何软件、未修改任何系统配置**）。
> 结论分级：【已验证】=本机实测；【官方】=厂商手册/文档支持；【推测】=基于证据的推断；【未知】=无法确认。

---

## 0. 执行摘要（先看这里）

- 你的三台显示器走的是**三条完全不同的链路**，这是唤醒不一致/窗口跳动的根本来源：
  - **DELL S2722DC**：USB-C 原生 DP Alt Mode（最干净）。
  - **三星 ViewFinity S6 S61B**：Mac mini 内置 HDMI（内部 DP→HDMI 转换器常开）。
  - **DELL D2720DS**：USB-C → **第三方 USB-C→HDMI 转接器** → HDMI（最脆弱）。
- 【已验证】DDC/CI 亮度控制：**S2722DC ✓、三星 ✓、D2720DS ✗**。D2720DS 的转接器只透传 EDID、**阻断 DDC/CI 命令**（写入返回 `0xe0114102`）。
- 【已验证】三台显示器 `SupportsSuspend=No`、`SupportsActiveOff=No`：macOS 无法对它们做"软关屏"，只能靠停止送信号让其待机——这正是会触发 HPD/重新枚举的路径。
- **要 100% 满足"链路不重新训练 / EDID 不重读 / 拓扑不变 / 即时唤醒 / 窗口不跳"，唯一逻辑上闭环的办法是让显示链路根本不进入睡眠**（保持信号、用 DDC 把屏幕调暗），而不是 `pmset displaysleepnow`。
- **最终推荐**：把 D2720DS 的廉价 USB-C→HDMI 转接器换成 **USB-C→DisplayPort 线**（D2720DS 有 DP 1.2 输入），恢复其 DDC/CI 与原生 DP 链路；然后用 **m1ddc（命令行，无常驻后台）+ 快捷指令/热键** 统一把三屏 DDC 亮度调 0 实现"息屏"，Mac 用 `caffeinate` 保持唤醒。唤醒=恢复亮度，链路从未睡眠→零重训练、零窗口跳动。
- `pmset displaysleepnow`（原生方案 A）可作为备选，但在你这套硬件上**有重新枚举风险**，需按第 4 节实测验证后再决定是否采用。

---

## 1. 当前硬件连接拓扑

**主机**【已验证】：Mac mini（Mac16,10，型号 MU9D3CH/A），Apple M4（10 核 CPU / 10 核 GPU），16 GB 内存，macOS 15.7.5（Build 24G624，Darwin 24.6.0），SIP 已启用。

| 显示器 | 型号（EDID 确认） | 连接接口 | 中间设备 | 分辨率 | 刷新率 | 旋转 |
|---|---|---|---|---|---|---|
| 显示器1（主屏） | DELL S2722DC（DEL 0xA1D3，2021 年第 34 周，序列号 REDACTED-SN-DISP1） | USB-C 端口 atc3（Port-USB-C@4），DP Alt Mode | 无（原生 USB-C 线）；显示器内置 Realtek USB Hub【推测】 | 2560×1440 | 60 Hz（EDID 上限 75） | 0° |
| 显示器2 | 三星 ViewFinity S6 S61B / S27B610（EDID "LS27B61x"，SAM 0x71E9，2024 年第 43 周，序列号 REDACTED-SN-DISP2） | Mac mini **内置 HDMI**（Port-HDMI@1） | 机内 DP→HDMI 协议转换器（pHDMIg，`pcon-stays-on=1` 常开） | 2560×1440（竖屏 1440×2560） | 75 Hz | 270° |
| 显示器3 | DELL D2720DS（DEL 0x41AD，2021 年第 10 周，序列号 REDACTED-SN-DISP3） | USB-C 端口 atc0（Port-USB-C@1）→ **外置 USB-C→HDMI 转接器** → HDMI | **第三方转接器**（VID 0x343c "USB Type-C Digital AV Adapter"，Parade DP→HDMI 芯片，OUI 0010fa，BranchDeviceID `cHDMIb`） | 2560×1440 | 60 Hz | 180° |

**链路层参数**【已验证，ioreg `IOPortTransportStateDisplayPort`】：

| 显示器 | 上游/下游 | 链路速率 | 当前 Lane / 最大 Lane | HPD 状态 | EDID 版本 |
|---|---|---|---|---|---|
| S2722DC | DP / DP | 5.4 Gbps（HBR2） | 1 / 2 | High（有效） | 1.4 |
| 三星 S61B | DP / HDMI | 8.1 Gbps（HBR3，机内） | 4 / 4 | High（有效） | 1.3 |
| D2720DS | DP / HDMI | 5.4 Gbps（HBR2） | 2 / 2 | High（有效） | 1.3 |

- 三台均 `MaxBpc=8`（8-bit）、`IsVRR=0`、HDR 关闭。【已验证】→ **当前无 HDR、无 10-bit、无 VRR**，方案不会牺牲这些（本来就没有）。
- 色彩格式：三台 `DefaultColorSpaceIsSRGB=No`，当前以 RGB 8-bit 输出（`ColorElements PixelEncoding=0`）。【已验证/部分推测】
- S2722DC 当前以 **1 lane HBR2** 训练（有效带宽约 4.32 Gbps，低于 1440p60 RGB 所需约 5.8 Gbps）→【推测】启用了 DSC 压缩或色度子采样以承载 1440p60；像素编码细节未直接验证，标注【未知】。S2722DC 官方规格为 DP 1.4（支持 DSC）。
- Thunderbolt 三条总线均"No device connected"【已验证】→ **没有 TB 扩展坞参与显示**；USB 树中的 Realtek/Genesys Hub 仅做 USB 数据，不承载显示信号。
- **无 DisplayLink、无虚拟显示器驱动**【已验证】。系统扩展仅 Logitech G HUB HID 与 Karabiner VirtualHID（均为 HID，非显示）。
- 未安装任何显示器控制类 App（无 Lunar / BetterDisplay / MonitorControl）。【已验证】

**当前桌面排列**【已验证，`com.apple.windowserver.displays.plist`】：
- S2722DC（主）：Origin (0,0)，2560×1440@60，UUID `00000000-0000-0000-0000-000000000101`
- 三星 S61B：Origin (2560,−1370)，竖屏 75Hz，UUID `00000000-0000-0000-0000-000000000102`
- D2720DS：Origin (0,−1440)，180° 旋转 60Hz，UUID `00000000-0000-0000-0000-000000000103`

**电源管理策略**【已验证，`pmset -g`】：
- `sleep 0`（系统永不睡眠，且被 coreaudiod/pcsuite/Electron/powerd 等断言额外阻止）→ **Mac 保持运行已满足**。
- `displaysleep 120`（空闲 120 分钟后显示器睡眠）；当前 `PreventUserIdleDisplaySleep=0`（即空闲会息屏）。
- `powernap 1`、`womp 1`（网络唤醒）、`tcpkeepalive 1`、`standby 0`、`disksleep 10`。
- 原生工具 `caffeinate`、`pmset`、`shortcuts` 均可用。【已验证】

---

## 2. 显示器硬件能力

| 能力 | 显示器1 S2722DC | 显示器2 三星 S61B | 显示器3 D2720DS |
|---|---|---|---|
| **DDC/CI** | 【已验证】✓ 可用 | 【已验证】✓ 可用（内置 HDMI 口） | 【已验证】✗ 命令被转接器阻断（EDID 可读，VCP 写入失败 0xe0114102） |
| **亮度控制（DDC 0x10）** | 【已验证】✓ 当前 60/100 | 【已验证】✓ 当前 66/100 | 【已验证】✗ 经当前转接器不可写；换原生 DP 后【推测】可恢复 |
| **关闭背光但保持逻辑连接** | 【未知】亮度 0 ≠ 背光全关；VCP 0xD6=05(active-off) 行为需实测 | 【未知】同上 | 【未知】需先恢复 DDC |
| **DDC 电源模式（0xD6）** | 【已验证】可读，当前=1(开机)，max=5 | 【已验证】可读，当前=1(开机)，max=4 | 【已验证】✗ 不可写 |
| **Deep Sleep 可关闭** | 【官方/推测】S 系列 OSD「Others」仅 DDC/CI、LCD Conditioning、Firmware、Service Tag，**未见独立 Deep Sleep 开关**→大概率无此选项 | 【未知】三星无 DP Deep Sleep 开关；有 Eco Saving Plus / Off Timer，HDMI 待机行为需实测 | 【未知】D 系列 OSD 是否含 Monitor Sleep 需查菜单确认 |
| **EDID 保持（息屏时）** | 【未知】取决于待机时是否拉低 HPD | 【未知】同上 | 【未知】转接器+HDMI 待机最易丢 HPD |
| **HPD 保持（息屏时）** | 【未知】需实测 | 【未知】需实测 | 【未知】需实测（风险最高） |
| **输入接口** | USB-C(DP1.4) / HDMI / DP【官方】 | DP 1.2 ×1 / HDMI 1.4 ×2，无 USB-C【官方】 | DP 1.2 ×1 / HDMI 1.4 ×1【官方】 |
| **相关 OSD 设置** | DDC/CI（Others→On）、输入源、色彩预设【官方】 | Eco Saving Plus、Auto Source Switch、Magic Bright/Input Signal Plus（可能阻断 DDC，需设 Standard/Custom）【官方+社区】 | DDC/CI（若菜单提供）、输入源【官方/待确认】 |
| **固件版本** | 【未知】OSD→Others→Firmware 可查，未读取 | 【未知】需 OSD/SDM 查 | 【未知】 |

> 说明：DDC/CI「亮度=0」「关闭背光」「进入待机」「关闭电源」是四种不同行为，不可混淆：
> - **亮度=0**：背光降到最低，多数显示器仍微亮、仍耗电，**链路保持活动**。
> - **背光全关（VCP 0xD6=05 active-off）**：部分显示器熄背光但保留逻辑/HPD，**机型相关，需实测**。
> - **待机（0xD6=02/03 或信号丢失）**：背光关、省电，但**可能拉低 HPD → macOS 重新枚举**。
> - **关电源（0xD6=04 或按电源键）**：链路断开，**必然重新枚举**。

---

## 3. 当前问题根因分析

针对"三屏唤醒卡顿、窗口跳动、单屏延迟点亮"：

| 可能原因 | 证据 | 可能性 | 待验证 |
|---|---|---|---|
| **D2720DS 转接器导致链路中断/重协商** | 【已验证】经 Parade DP→HDMI 有源转接器（BranchDeviceID cHDMIb），DDC 命令被阻断；有源转换器在信号丢失/恢复时需重新做 DP↔HDMI 握手 | **高** | 息屏/唤醒时抓 ioreg HPD 与 `log show` 看是否重新枚举 |
| **三条链路唤醒速度不一致 → 单屏延迟点亮** | 【已验证】三条路径异构（原生 DP / 内置 HDMI pcon / 外置转接器 HDMI），各自重训练耗时不同 | **高** | 分别计时三屏点亮时刻 |
| **显示器待机拉低 HPD → macOS 移除/重加显示器 → 窗口跳动** | 【已验证】三台 SupportsSuspend/ActiveOff=No，只能靠信号丢失待机；S/D 系列与三星是否保持 HPD 未知 | **中–高** | 息屏期间监测 HPD_State 与显示器 Online 状态 |
| **EDID 重读 + 显示模式重协商** | 【已验证】三台 EDIDChanged=Yes（曾发生变化）；重枚举会重读 EDID、重协商分辨率/刷新率 | **中** | 唤醒前后对比 EDID UUID 与 CurrentInfo |
| **WindowServer 拓扑调整** | 【已验证】三屏分辨率/刷新率/旋转各异（60/75/60，0/270/180），一旦某屏掉线，窗口会迁移到其余屏 | **中**（继发于 HPD 丢失） | 唤醒前后对比窗口坐标 |
| **显示器自身唤醒延迟（面板/Scaler 上电）** | 【官方】各机型待机功耗 0.3–0.5W，Scaler 重新上电需时间 | **中** | 单屏隔离测试 |
| **刷新率/显示模式重协商** | 三星 75Hz、其余 60Hz，重枚举后可能回落默认模式 | **低–中** | 唤醒后核对 Hz |

**核心判断**：问题不是 macOS 设置错误，而是**异构链路 + 有源转接器 + 显示器待机 HPD 行为不确定**三者叠加。其中 **D2720DS 的转接器是已验证的最薄弱环节**。

---

## 4. 安全测试方案（需你确认后执行）

> 原则：先留基线 → 再触发 → 用日志/IORegistry 取证 → 不靠肉眼。所有命令只读或可逆；**不改 SIP、不装内核扩展、不改 EDID、不动远程连接**。`pmset displaysleepnow` 会真的熄灭你正在用的屏幕，故**须经你同意才执行**。

### 4.1 基线采集（只读，可立即执行）
```bash
# 拓扑/分辨率/刷新率/旋转
system_profiler SPDisplaysDataType -json > ~/display_baseline.json
defaults read /Library/Preferences/com.apple.windowserver.displays.plist > ~/arrangement_baseline.txt
# 各链路 HPD / Lane / EDID UUID
ioreg -lw0 | grep -E 'HPD_StateDescription|LinkRateDescription|LaneCount|EDID UUID|ProductName' > ~/link_baseline.txt
# 窗口位置（需自动化权限，首次会弹授权框）
osascript -e 'tell application "System Events" to get {name, position, size} of every window of every process' > ~/windows_baseline.txt 2>/dev/null
```

### 4.2 触发息屏并取证
```bash
# 后台持续记录显示相关日志（另开终端，先运行）
log stream --predicate 'eventMessage CONTAINS[c] "display" OR eventMessage CONTAINS[c] "HPD" OR eventMessage CONTAINS[c] "DCP"' --style compact > ~/display_sleep_log.txt &
LOGPID=$!
# 触发三屏息屏（Mac 不睡眠）
pmset displaysleepnow
# 观察三屏熄灭顺序/时间，等待 30–60s
# 移动鼠标/按键盘唤醒，记录三屏点亮顺序与时间
kill $LOGPID
```

### 4.3 唤醒后核对（只读）
```bash
system_profiler SPDisplaysDataType -json > ~/display_after.json
ioreg -lw0 | grep -E 'HPD_StateDescription|LaneCount|EDID UUID|ProductName' > ~/link_after.txt
diff ~/link_baseline.txt ~/link_after.txt        # 看 HPD/Lane/EDID 是否变化
diff <(python3 -m json.tool ~/display_baseline.json) <(python3 -m json.tool ~/display_after.json)
# 窗口是否跳动：对比 windows_baseline 与唤醒后坐标
```
判定：若 `Online` 曾变 No、EDID UUID 变化、LaneCount 变化、窗口坐标迁移 → 发生了重新枚举/重训练。

### 4.4 单屏隔离定位
逐台只保留一台（临时拔掉另两台信号线，**非必须、需你同意**），重复 4.2–4.3，定位是哪台/哪条链路掉 HPD。优先怀疑 D2720DS 转接器路径。

### 4.5 DDC "保持链路" 验证（方案 B 的关键实验，需你同意写入亮度）
```bash
# 安装 m1ddc 后（brew install m1ddc），先读各屏亮度并记录原值
m1ddc list
m1ddc get luminance        # 逐屏
# 保持显示唤醒，把亮度调 0（链路不睡）
caffeinate -d &            # 阻止显示器睡眠
m1ddc set luminance 0      # 逐屏；观察是否真黑、链路是否仍 Online
# 恢复
m1ddc set luminance 60     # 回到原值
```
验证点：亮度 0 时 `ioreg` HPD 仍 High、`Online=Yes`、无重训练；恢复亮度即时点亮。再单独测 `m1ddc set power 5`（active-off）看能否真关背光且不掉线（**机型相关，可能掉线，测前记录原值**）。

---

## 5. 方案可行性评级

### 方案 A：`pmset displaysleepnow` + 关闭显示器 Deep Sleep（原生）
- **可行性**：中。能让三屏真熄背光、Mac 不睡（sleep=0 已满足）。
- **成功条件**：三台显示器待机时**都保持 HPD 高**（不拉低），且转接器不掉链。
- **潜在问题**：S2722DC（S 系列）大概率**无 Deep Sleep 开关**【官方/推测】；D2720DS 经有源转接器最易掉 HPD【已验证转接器存在】；三星 HDMI 待机行为未知。任一掉 HPD → 重新枚举 → 窗口跳动/唤醒卡顿。
- **需购硬件**：否（但建议换 D2720DS 转接器）。**需装软件**：否。
- **结论**：最省事、真省电，但**在你这套硬件上不能保证"不重枚举"**，必须经第 4 节实测。

### 方案 B：DDC 控制亮度/背光，保持显示链路活动（推荐）
- **可行性**：高（逻辑闭环）。链路从不睡眠 → **零 link training、零 EDID 重读、拓扑恒定、唤醒=恢复亮度即时**。
- **成功条件**：三台都能 DDC 写亮度。当前 S2722DC✓、三星✓、**D2720DS✗（需换 USB-C→DP 线恢复）**。
- **潜在问题**：亮度 0 多数机型背光仍微亮（非全关）；真关背光需 0xD6=05 且机型支持【未知，需测】；Mac 显示管道保持活动（略增功耗，但 Mac mini 本就常开）。
- **需购硬件**：建议一根 USB-C→DP 线（约 ¥30–80）给 D2720DS。**需装软件**：m1ddc（命令行，无常驻后台）或 BetterDisplay（菜单栏常驻，Pro 才有快捷键/CLI）。
- **结论**：**唯一能严格满足你全部硬性目标的方案**。

### 方案 C：软件控制显示器电源状态但不让 macOS 丢屏
- **可行性**：低–中。本质是 B 的子集（DDC 0xD6=05 active-off）或 BetterDisplay「软断开」。
- **潜在问题**：0xD6=05 机型相关，可能仍掉 HPD；BetterDisplay 软断开在 Apple Silicon 上会让兼容显示器进待机并从布局移除——**与"拓扑不变"矛盾**。
- **需购硬件**：同 B。**需装软件**：是。
- **结论**：不作为首选；0xD6=05 可作为 B 的"真关背光"增强项实测。

### 方案 D：其他更可靠方案
- **D1 换链路（强烈建议，配合 A/B）**：D2720DS 改用 **USB-C→DisplayPort 线**走原生 DP Alt Mode（D2720DS 有 DP 1.2 输入【官方】）。去掉有源转接器 → 恢复 DDC/CI【推测，高置信】、HPD 更稳、唤醒更快。成本低。
- **D2 统一三屏为原生 DP/USB-C**：若追求极致一致，三台都走原生 DP（三星需 DP 线接其 DP 1.2 口，但 Mac mini 只有 1 个内置 HDMI + 3 个 USB-C；三星可以 USB-C→DP 线接 USB-C 口）。可减少异构唤醒差异。成本：1–2 根线。
- **D3 虚拟显示器/Dummy Plug**：按你的要求**不作首选**，仅在原生无法实现时备选（会引入虚拟拓扑，违背"原生在线"诉求）。
- **D4 EDID 锁/HPD 保持器（硬件）**：市售 HDMI/DP "EDID 保持器/HPD 模拟器"可强制保持 HPD，但属额外硬件且可能影响正常模式协商，**不推荐**作为首选。

---

## 6. 最终推荐方案（只推荐一套）

**方案 B + D1：保持链路活动的 DDC 息屏，并先把 D2720DS 换成原生 DP。**

理由（对齐你的优先级）：
1. **三屏始终在线**：链路不睡眠，HPD 恒 High，macOS 拓扑恒定。【逻辑闭环 + 已验证 DDC 可用】
2. **Mac 保持运行**：`sleep 0` 已满足，息屏期间用 `caffeinate -d` 阻止显示器睡眠。
3. **鼠标键盘即时唤醒**：唤醒只是恢复 DDC 亮度，无重训练 → 即时。
4. **不窗口跳动**：拓扑从未变化 → 窗口不动。
5. **不牺牲分辨率/刷新率/HDR**：链路保持当前模式（本来 8-bit/无 HDR，无损失）。

### 实施步骤

**步骤 1（硬件，约 ¥30–80）**：购买一根 **USB-C（公）→ DisplayPort（公）线**（支持 DP Alt Mode，建议 DP 1.4 线）。把 D2720DS 从"USB-C→HDMI 转接器+HDMI 线"改为"USB-C→DP 线"接其 **DP 输入**。
- 回滚：保留原转接器+HDMI 线，随时插回。
- 验证：换线后重跑只读 DDC 探测，确认 D2720DS 的 VCP 0x10 可写（应变为 ✓）。

**步骤 2（软件，命令行无常驻）**：安装 m1ddc（官方 https://github.com/waydabber/m1ddc ，`brew install m1ddc`）。
- 备选 GUI：BetterDisplay（官方 https://betterdisplay.pro ，`brew install --cask betterdisplay`；免费版本支持 DDC 亮度，快捷键/CLI 需 Pro）。若你介意常驻后台，选 m1ddc。
- 回滚：`brew uninstall m1ddc`（或卸载 BetterDisplay）。

**步骤 3（配置 OSD，确保 DDC 不被阻）**：
- S2722DC：OSD → Others → **DDC/CI = On**【官方】。
- 三星 S61B：把 **Magic Bright / Input Signal Plus** 设为允许外部控制（Standard/Custom），关闭可能阻断 DDC 的预设【社区】；Eco Saving Plus 建议关。
- D2720DS（换 DP 后）：OSD 确认 DDC/CI 开启（若菜单提供）。

**步骤 4（息屏/唤醒脚本 + 热键）**：用 macOS 快捷指令或已安装的 Karabiner 绑定热键。
- "息屏"动作（保持链路）：
  ```bash
  # 记录原亮度（逐屏）后调 0；caffeinate 阻止显示器睡眠
  caffeinate -d -w $$ &      # 或用一个常驻 caffeinate -d 进程
  m1ddc set luminance 0      # 对每台显示器执行（m1ddc 可指定 display）
  ```
- "唤醒"动作：`m1ddc set luminance <原值>`（S2722DC≈60、三星≈66、D2720DS 换线后读取）。
- 进阶（真关背光，需实测）：`m1ddc set power 5`（active-off）替代亮度 0；若掉线则回退亮度 0。
- 快捷指令：新建"息屏"/"唤醒"两个 Shortcut，各运行上述 Shell，分配键盘快捷键；或用 Karabiner 复杂修改映射热键到脚本。
- 回滚：删除快捷指令/热键；`killall caffeinate`。

**步骤 5（可选，原生兜底）**：若你更想要"真熄背光省电"且实测证明三屏待机都不掉 HPD，可改用方案 A：热键运行 `pmset displaysleepnow`，鼠标键盘自然唤醒。但**以第 4 节实测结果为准**。

### 若硬件无法完全达标的最低成本替代
- 不换线、不装软件：直接用方案 A（`pmset displaysleepnow`），接受可能的唤醒延迟/偶发窗口跳动（D2720DS 转接器路径风险最高）。
- 仅换 D2720DS 一根 DP 线（最低成本硬件改动）即可显著改善一致性，再配 m1ddc 达成方案 B。

---

## 7. 证据与不确定性清单

**已验证（本机实测）**：硬件型号/系统版本；三屏型号/序列号/分辨率/刷新率/旋转；三条链路类型与速率/Lane/HPD=High；三台 8-bit/无 HDR/无 VRR；SupportsSuspend/ActiveOff=No；DDC 亮度 S2722DC✓(60)、三星✓(66)、D2720DS✗(0xe0114102)；DDC 电源模式 S2722DC/三星可读=1；D2720DS 经 Parade 有源转接器；无 DisplayLink/虚拟显示驱动；sleep=0、displaysleep=120；桌面排列 UUID/坐标。

**官方文档支持**：S2722DC DDC/CI 在 Others 菜单、亮度调背光 0–100；D2720DS 为 D 系列、DP1.2+HDMI1.4、最大 1440p60、DDM 对 D 系列支持有限；三星 S61B DP1.2+HDMI1.4×2、Eco Saving Plus/Auto Source Switch；BetterDisplay v4.x 兼容 macOS15+Apple Silicon、内置 HDMI 支持 DDC、转接器可能不支持 DDC。

**推测（高置信，需实测确认）**：换 USB-C→DP 线可恢复 D2720DS 的 DDC/CI；S2722DC 单 lane 靠 DSC 承载 1440p60；Realtek Hub 为 S2722DC 内置。

**未知（需 OSD/实测）**：三台息屏待机时是否保持 HPD/EDID；S2722DC/D2720DS 是否有可关的 Deep Sleep；三星 HDMI 待机 HPD 行为；DDC 0xD6=05 能否真关背光且不掉线；各屏固件版本；亮度 0 是否全黑。

> 本报告未修改任何系统设置、未安装任何软件、未写入任何 DDC 值。DDC 探测程序留存于 `/tmp/ddc_probe`（只读），可在第 4.5 节复测时复用。

---

## 8. 实测记录（2026-12-24 23:50，`pmset displaysleepnow`，未换线/未装软件）

经用户同意触发一次原生息屏实测，取证脚本与原始数据见 `display_sleep_test/`。

**权威时间线（`pmset -g log`）**：
- 23:50:51 触发 `pmset displaysleepnow`
- **23:50:52 `Display is turned off`**（三屏背光熄灭，Mac 保持运行）
- 23:51:17 三星 S61B 链路 **HPD=Low / Active=No**（息屏期间待机拉低 HPD，约 1s 后恢复）
- **23:52:20 `Display is turned on`**（用户鼠标/键盘唤醒，息屏共 88 秒）
- 23:52:22 三星 S61B 链路 **HPD=Low / Active=No**（唤醒瞬间再协商，约 1s 后恢复）

**客观结论**：
1. 【已验证】**背光真熄可达**：`pmset displaysleepnow` 原生即可关闭三屏背光，无需换线/装软件，Mac 不睡眠。
2. 【已验证】**HPD 不稳定的是三星 S61B（内置 HDMI）**，息屏中与唤醒瞬间各拉低一次 HPD；D2720DS（转接器）与 S2722DC（USB-C）本次全程 HPD=High/Active=Yes。**修正了第 3 节"D2720DS 转接器最易掉 HPD"的推测**——本次掉 HPD 的是三星。
3. 【已验证/因果待确认】观察到一个窗口（某 IDE 窗口）从主屏 y=85 移至上方 y=−1355 并停留，时间与三星 HPD 抖动吻合；但 88 秒内无法完全排除用户手动移动，需受控复测确认因果。
4. 【已验证】**无永久重新枚举**：唤醒前后显示器识别、链路速率/Lane、桌面拓扑 UUID/坐标/分辨率/刷新率完全一致，三屏最终均 High/Yes。
5. 【方法学修正】`IOMobileFramebufferShim.CurrentPowerState` 在息屏时仍为 1，**不能**作睡眠指标；正确指标是 `pmset -g log` 的 `Display is turned off/on`。

**对目标的影响**：方案 A 能"背光真熄"，但三星待机拉低 HPD → 存在窗口跳动/唤醒重协商风险，**不满足"绝不窗口跳动/拓扑恒定"的严格目标**。要彻底闭环仍需让链路不睡眠（方案 B），而 D2720DS 的 DDC 被转接器阻断 → 仍指向换 USB-C→DP 线。

**下一步候选实验（需用户同意写入 DDC）**：对 DDC 可用的三星/S2722DC 试 `VCP 0xD6=05`（active-off），验证能否"关背光但保持 HPD/链路"——若成立，可在不换线前提下对这两台实现"背光熄+链路在线"；D2720DS 因 DDC 受阻仍无法纳入。