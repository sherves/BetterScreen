<p align="center">
  <img src="Resources/BrandIcon.png" width="104" height="104" alt="BetterScreen 图标">
</p>

<h1 align="center">BetterScreen</h1>

<p align="center">
  <strong>省下 BetterDisplay + Lunar + Clamshell + HDMI 欺骗器 300+ 元 —— 仅 2 MB、0.0% 后台功耗、纯原生 Swift 零依赖、MIT 完全免费开源的 macOS 显示与电源神器。</strong><br>
  <sub>开盖自动仅外屏 · 全黑真无头远控（免欺骗器） · 永久免密合盖不休眠（内核级防覆盖）</sub>
</p>

<p align="center"><a href="README.md"><strong>🇬🇧 English</strong></a> &nbsp;|&nbsp; <strong>🇨🇳 简体中文</strong></p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Apple%20Silicon-arm64%20原生-38BDF8" alt="Apple Silicon arm64">
  <img src="https://img.shields.io/badge/Intel-x86__64-6366F1" alt="Intel x86_64">
  <img src="https://img.shields.io/badge/Swift-macOS%20原生-F05138?logo=swift&logoColor=white" alt="Swift macOS 原生">
  <img src="https://img.shields.io/badge/空闲功耗-0.0%25%20CPU%20%7C%200%20定时唤醒-4A7C59" alt="0.0% 空闲 CPU">
  <a href="https://github.com/sherves/BetterScreen/releases/tag/v0.12.0"><img src="https://img.shields.io/badge/最新版本-v0.12.0-C96442" alt="最新版本 v0.12.0"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/开源协议-MIT-22C55E" alt="MIT 开源协议"></a>
</p>

<p align="center">
  <a href="#-10-秒最省心一键安装">⚡ 10 秒一键安装</a> &nbsp;·&nbsp;
  <a href="#-为什么选择-betterscreen">🔥 核心卖点与对比</a> &nbsp;·&nbsp;
  <a href="#-真实高频使用场景">🎯 使用场景</a> &nbsp;·&nbsp;
  <a href="#-cli-命令行速查">⌨️ CLI 速查</a> &nbsp;·&nbsp;
  <a href="#-安全架构与隐私承诺">🛡️ 安全架构</a>
</p>

---

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/screenshots/light-overview.png" width="380" alt="BetterScreen 日间护眼模式 — 米白暖纸"><br>
      <sub><strong>米白暖纸 · 日间护眼模式（Day Eye-Care）</strong></sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/screenshots/dark-overview.png" width="380" alt="BetterScreen 夜间护眼模式 — 静谧深蓝"><br>
      <sub><strong>静谧深蓝 · 夜间护眼模式（Night Eye-Care）</strong></sub>
    </td>
  </tr>
</table>

---

## ⚡ 10 秒最省心一键安装

### 方式一：强烈推荐 · 一行命令安装 *（零 Gatekeeper 弹窗拦截 · 零 Xcode / Homebrew / Python 依赖）*

任意全新 macOS 14+ 电脑直接打开「终端」粘贴回车即可——全程只调用苹果系统自带原生工具，严格执行 4 域名 HTTPS 白名单 + root 隔离区 SHA-256 与双重 `codesign` 校验，**只需输一次密码**，自动装好 `/Applications/BetterScreen.app`、启动永久免密 root 后台服务、链接 `/usr/local/bin/betterscreen` 命令行并立即打开菜单栏图标：

```bash
curl -fsSL https://raw.githubusercontent.com/sherves/BetterScreen/main/scripts/install.sh | bash
```

**一行干净卸载**（自动停止登录项、卸载免密后台守护、删除应用与 CLI 链接）：

```bash
curl -fsSL https://raw.githubusercontent.com/sherves/BetterScreen/main/scripts/install.sh | bash -s -- --uninstall
```

### 方式二：一步式原生 `.pkg` 图形安装包 *（一个向导 · 一次密码全部搞定）*

- **Apple Silicon（M 系列芯片，v0.12.0）直链下载**：[**`BetterScreen-0.12.0-macOS-arm64.pkg`**](https://github.com/sherves/BetterScreen/releases/latest/download/BetterScreen-0.12.0-macOS-arm64.pkg) · [仓库镜像](Downloads/0.12.0/BetterScreen-0.12.0-macOS-arm64.pkg) · [SHA256](Downloads/0.12.0/SHA256SUMS.txt)
- 双击一路下一步、输一次开机密码，自动完成 `/Applications/BetterScreen.app` 安装、`com.betterscreen.helper` 免密后台服务部署、`/usr/local/bin/betterscreen` 链接并自动启动。
- *坦诚提示*：因为本项目为完全免费的开源软件、未购买苹果付费公证签名，首次双击 `.pkg` 若遇系统拦截，只需**右键 → 打开**（或在「系统设置 → 隐私与安全性」点击「仍要打开」）。想全程零弹窗，直接用上面**方式一**即可。

### 方式三：便携 `.zip` 压缩包

- **Apple Silicon（M 系列 Mac，v0.12.0）**：[**`BetterScreen-0.12.0-macOS-arm64.zip`**](https://github.com/sherves/BetterScreen/releases/latest/download/BetterScreen-0.12.0-macOS-arm64.zip) · [仓库镜像](Downloads/0.12.0/BetterScreen-0.12.0-macOS-arm64.zip) · [SHA256](Downloads/0.12.0/SHA256SUMS.txt)
- **Intel Mac（`x86_64`，旧版 v0.5.0 历史包）**：[`Downloads/0.5.0/DisplayFocus-0.5.0-macOS-x86_64.zip`](Downloads/0.5.0/DisplayFocus-0.5.0-macOS-x86_64.zip) · [SHA256](Downloads/0.5.0/SHA256SUMS.txt) *（也可在 Intel Mac 上几秒内[从源码编译 v0.12.0](#-源码编译与自动化验证)）*

解压后把**完整** `BetterScreen.app`（保留内部的 `Contents/MacOS/BetterScreenRecovery`）拖入「应用程序」打开；如需开启重启保留的永久合盖不休眠与后续免密切换，点击菜单栏 **「开启免密管理员服务（仅授权一次 · 重启保留）」**（或终端运行 `betterscreen helper install`）授权一次即可。

> **🔄 开机自动检查 GitHub 更新 · 一键校验安全自更新**  
> 应用启动约 8 秒后静默检查一次 GitHub Releases（**零后台轮询**，休眠唤醒后最多 24 小时复检一次；设置页可随时关闭实现纯离线运行）。发现新版本时，菜单栏顶部出现陶土红提醒条，点击 **「立即更新」**（或终端运行 `betterscreen update install`）即可自动完成 **SHA-256 流式校验 + 双重 `codesign` 校验 + 原生 Mach-O 架构校验 + 带回滚原子替换重启**。

---

## 🔥 为什么选择 BetterScreen？

想让 MacBook **开着盖外接高刷屏**（保留散热、键盘、触控板与 Touch ID），或者把 MacBook 变成 **物理全黑防窥、合盖不断网的 RustDesk / AI 远程挂机主机**——你真的需要花 300+ 元买一堆闭源付费软件、插个硬件 HDMI 显卡欺骗器、再忍受好几个常驻后台进程偷跑电量吗？

**BetterScreen** 把这些高频刚需全部浓缩进一个 **约 2 MB、纯原生 Swift 零第三方依赖、0.0% 空闲 CPU、MIT 完全免费开源** 的轻量菜单栏工具 + 命令行中。

### 对比 300+ 元收费软件全家桶

| 核心能力 | **BetterScreen** *（MIT 免费开源 · ~2 MB）* | **常见收费全家桶（¥300+）** *（BetterDisplay Pro + Lunar Pro + Clamshell + HDMI 欺骗器）* |
| --- | --- | --- |
| **价格与透明度** | **¥0 · 100% 开源（MIT）· 零遥测** | 多款闭源买断/订阅 + 实体硬件欺骗器，合计 ¥300+ |
| **体积与依赖** | **约 2 MB · 纯原生 Swift · 零依赖** | 多个后台 App / 常驻组件 + 占用一个物理接口 |
| **后台空闲功耗** | **0.0% 空闲 CPU · 0 定时唤醒** *（Darwin 内核 `notify(3)` + `poll(-1)`）* | 多个后台轮询定时器和状态栏常驻重绘 |
| **开盖自动仅外屏（144Hz+）** | **内置** — 自动关内屏保散热/键盘/Touch ID，原样保留高刷；**拔线 ~1 秒自动恢复**（攻克 Apple Silicon 无头兜底） | 需付费解锁 BlackOut / 断屏高级版 |
| **全黑真无头模式（免欺骗器）** | **内置** — 原生 Retina `CGVirtualDisplay`，**无需硬件欺骗器**，RustDesk/AI 挂机即用，**重启 100% 安全恢复** | 需买硬件 HDMI 欺骗器或付费虚拟屏授权 |
| **全局热键 + 防误触倒计时** | **内置** — `⌃⌥⌘H`（Carbon 原生热键，**无需辅助功能权限**），支持 3/5/8/10s 自动生效倒计时与 `Esc` 取消 | 往往需开启辅助功能权限，或缺少远控免手点自动确认 |
| **永久合盖不休眠 + 防覆盖** | **内置** — 关机重启自动保持 + **内核事件驱动防覆盖守护**，毫秒级拦截第三方远控在电池下偷偷改回 `pmset` | 系统 `pmset` 重启即失效；部分远控软件在电池供电时会静默重置 |
| **一次授权 · 永久免密** | **内置** — 受限 `root` 后台守护（`0660` Unix Socket + `getpeereid` 校验 + 严格白名单，零任意 shell） | 频繁弹 `sudo`/密码框，或权限边界不透明 |
| **实用显示工具箱** | **内置** — 免密码 IOKit 防息屏、HiDPI/刷新率切换、Gamma 软件调光与护眼色温场景、全局系统字体预设 | 需额外安装多个独立小工具 |
| **安装与更新体验** | **一行零拦截脚本 + `.pkg` 图形向导 + 一键 SHA-256 校验自更新** | 手动翻网页下载、过 Gatekeeper 或闭源更新器 |

### 八大核心卖点详解

1. **开盖自动仅外屏 · 拔线 1 秒秒回内屏**  
   插上外接显示器稳定 4 秒后自动逻辑停用 MacBook 内建屏，**保持开盖散热、原生键盘、触控板与 Touch ID 完整可用**，原样保留外屏原生分辨率与 144Hz+ 高刷新率。专门攻克 Apple Silicon 两大底层难题（停用内屏后 UUID 变 `nil` 的硬件特征匹配 + 拔掉最后一个外屏触发 WindowServer 无头兜底导致内屏从 `CGSGetDisplayList` 消失），由独立守护进程 `BetterScreenRecovery` 监控，即使主界面意外退出也能在拔线后 ~1 秒亮回内屏。
2. **全黑真无头模式 · 免 HDMI 欺骗器 · 重启 100% 取消**  
   一键或快捷键创建与 MacBook 内建屏**原生 Retina 分辨率一致**的软件虚拟屏（如 `1512×982 HiDPI / 3024×1964`），自动保持系统唤醒并停用全部实体屏幕（内屏 + 外屏）。物理机身全黑防窥、RustDesk / 远程桌面与 AI Agent 画面清晰顺滑；所有物理屏停用均严格限定 `.forSession` 会话级，**重启 Mac 100% 恢复实体屏幕**，绝不锁死黑屏。
3. **全局快捷键（`⌃⌥⌘H`）+ 防误触倒计时弹窗**  
   基于系统 Carbon `RegisterEventHotKey`（**无需辅助功能权限**，设置页可自由录制或关闭）。任意软件或远控中按下即弹出置顶确认框：默认 5 秒（可选 3/5/8/10 秒）无操作自动生效，远控无需再点鼠标；本地误按可随时按 `Esc` 或点「取消」秒撤回。
4. **真正永久的「合盖不休眠」· 重启保留 + 内核级防第三方覆盖**  
   macOS 原生 `pmset -a disablesleep 1` 重启就会被系统清零，且部分远控工具在拔电使用电池时会定期把它悄悄改回 `0` 导致合盖断线。BetterScreen 将配置持久化到 `/Library/Application Support/BetterScreen/power.json`，每次开机自动恢复，并以**纯内核事件驱动（`notify(3)` + `poll(-1)`）**在毫秒内拦截第三方软件或电源切换引发的意外重置。
5. **一次授权，后续永久免输密码**  
   首次通过 Touch ID / 开机密码安装受限 `root` 后台服务（`com.betterscreen.helper`，`root:wheel 0755`，`root:admin 0660` Unix Socket + `getpeereid` 管理员校验 + 严格 JSON 白名单，**绝不执行任意 shell**）后，无论在菜单栏还是终端切换「合盖不休眠」或写入/移除 HiDPI 覆盖文件，全部零弹窗秒切。
6. **真正的超低功耗（`0.0%` 空闲 CPU · `0` 空闲定时唤醒）**  
   root 守护进程全程阻塞在 `poll(-1)` 上，仅在系统内核投递电源配置变化通知时唤醒（`<10ms` 响应，空闲每秒 0 次定时唤醒）；菜单栏 App 静态缓存图标、零后台状态栏重绘，并在面板关闭时彻底停止显示模式轮询与 IPC 探测。
7. **Claude 风格暖色调原生界面 + 内置实用显示工具箱**  
   自适应暖羊皮纸浅色与暖浓缩炭黑深色主题，集成了免密码 IOKit 防空闲息屏/休眠、按显示器独立切换刷新率与分辨率/HiDPI 缩放、Gamma 软件压暗与日间/阅读/观影/夜间色温场景，以及全局系统文字大小快捷预设。
8. **10 秒分享给朋友即装即用 + 一键校验安全自更新**  
   把一行 `install.sh` 命令或 `.pkg` 安装包发给朋友，10 秒搞定 App + 免密后台 + CLI 全家桶；此后每次发布新版都能在菜单栏一键 SHA-256 + 双重签名校验无缝升级。

---

## 🎯 真实高频使用场景

- **桌面外接高刷屏（开盖替代合盖模式）**：接上 2K 144Hz / 4K 外接屏，4 秒后自动关闭内屏、外屏满血高刷运行，继续用 MacBook 键盘与 Touch ID 且散热更好；拔线带走笔记本，内屏约 1 秒自动点亮。
- **RustDesk / AI Agent / 夜间跑任务挂机箱**：开启一次 **「合盖不休眠」**（关机重启自动保持，拔电也不怕被第三方软件偷偷覆盖），再按 `⌃⌥⌘H` 或执行 `betterscreen headless on` 进入 **全黑真无头模式**——机身漆黑防窥、远控端独享原生 Retina 高分屏；随时按 `⌃⌥⌘H`、执行 `betterscreen headless off` 或重启即可退出。
- **发给朋友 10 秒装好即用**：不用教配置环境、不用折腾 Homebrew 或 Xcode，也不用点一堆隐私权限——一行命令（零 Gatekeeper 弹窗）输一次密码，菜单栏、免密后台守护与命令行全部就绪。

---

## ⌨️ CLI 命令行速查

命令行内置于 `/Applications/BetterScreen.app/Contents/MacOS/BetterScreenRecovery`，通过 `install.sh` 或 `.pkg` 安装时会自动软链接到 `/usr/local/bin/betterscreen`。

```bash
# 查看状态与只读诊断
betterscreen status
betterscreen diagnose
betterscreen list

# 检查 GitHub 更新 & SHA-256 校验安全自更新
betterscreen update check                      # 运行 `betterscreen update` 默认执行检查
betterscreen update install [--gui]            # 下载、SHA-256 + codesign 校验、原子替换并重启

# 全黑真无头模式（仅当前会话有效，重启 100% 恢复实体屏幕）
betterscreen headless on [1512x982] [--no-hidpi] [--nosleep]
betterscreen headless off                      # 快捷别名：betterscreen headless-off
betterscreen headless status

# 永久合盖不休眠 & 免密 root 后台守护
betterscreen helper install                    # 仅需授权一次：安装 root LaunchDaemon
betterscreen helper status
betterscreen helper uninstall
betterscreen nosleep on                        # 安装后台守护后关机重启自动保留
betterscreen nosleep off                       # 快捷别名：betterscreen allowsleep（装包前请执行！）
betterscreen nosleep status

# 免密码防空闲息屏/休眠（IOKit 断言）
betterscreen awake on|off|status

# 外接自动仅外屏、分辨率/刷新率/HiDPI 与软件调光色温
betterscreen auto on|off|status
betterscreen enable-builtin
betterscreen login on|off|status
betterscreen res <displayID> 2560x1440@144
betterscreen hz <displayID> 144
betterscreen scale <displayID> [1920x1080]
betterscreen hidpi <displayID> on|off|status
betterscreen light <displayID> 80              # 软件 Gamma 调光（0-100）
betterscreen temp <displayID> warm             # 色温调节（cool|standard|warm|0-100）
betterscreen scene <displayID> day|read|movie|night
betterscreen light-reset <displayID>
```

彻底停用登录自启并恢复内建屏：

```bash
"/Applications/BetterScreen.app/Contents/MacOS/BetterScreenRecovery" login off
"/Applications/BetterScreen.app/Contents/MacOS/BetterScreenRecovery" enable-builtin
```

---

## 🛠️ 源码编译与自动化验证

环境要求：**macOS 14+**、Xcode 或 Swift 6 工具链（测试需在亮屏图形会话中运行）。自动按当前本机架构（`arm64` 或 `x86_64`）编译。

```bash
git clone https://github.com/sherves/BetterScreen.git
cd BetterScreen
bash scripts/check.sh       # 运行 45 项自动化安全/IPC/更新/防覆盖测试 + 2 个独立守护进程实测 + SOURCE-SHA256 校验
swift test                  # 运行 733 项 Swift Testing 单元与远控适配契约测试
bash scripts/build.sh       # 构建 build/BetterScreen.app 与 Release 版 betterscreen CLI
bash scripts/build-pkg.sh   # 可选：生成原生 build/BetterScreen-<version>-macOS-<arch>.pkg 安装包
```

---

## 🛡️ 安全架构与隐私承诺

- **独立恢复守护进程（Watchdog）**：停用内建屏前，`DisplayTrial` 先写入绑定开机周期（`kern.bootsessionuuid`）与随机令牌的恢复凭据，并与独立进程 `BetterScreenRecovery` 完成就绪握手。即便主界面退出或异常崩溃，守护进程依然存活并在外屏断开时自动恢复内屏。
- **Apple Silicon 离线与无头兜底恢复**：针对 Apple Silicon 停用内屏后 `CGDisplayCreateUUIDFromDisplayID` 返回 `nil`、以及拔掉最后一台外屏后 WindowServer 进入无头兜底将内屏从 `CGSGetDisplayList` 隐藏的现象，BetterScreen 结合 `vendor`/`model`/`serial` 与安全非冲突 ID 唤醒，并严格验证精确 UUID 回读。
- **会话级无头 vs. 持久化合盖不休眠**：全黑无头模式严格限定 `.forSession` 与开机 UUID，确保**重启必恢复实体屏幕**；仅「合盖不休眠」写入 `/Library/Application Support/BetterScreen/power.json` 并在开机由受限 root 守护自动恢复。
- **最小权限 root 后台服务**：root 守护二进制在 `/Library/PrivilegedHelperTools` 内以 `umask 022` 原子暂存并校验 SHA-256 与 `codesign --verify --strict`（`root:wheel 0755`，绝不从用户可写临时目录复制 plist/配置）；Unix Socket 在 `umask 0177` 下创建并经 `lstat`/`lchown` 设为 `root:admin 0660`，通过 `getpeereid` 验证管理员身份，对 HiDPI 覆盖 plist 做严格键名与类型白名单重序列化，**禁止执行任何任意 shell 命令**。
- **端到端加密校验自更新**：`UpdateManager` 在请求前与每一次 HTTP 重定向均强制校验 4 域名 HTTPS 白名单（`api.github.com`、`github.com`、`objects.githubusercontent.com`、`release-assets.githubusercontent.com`）与硬性下载体积上限（2 MB API / 1 MB 校验表 / 100 MB 压缩包）；下载后强制比对 `SHA256SUMS.txt` 流式 `CryptoKit.SHA256`，递归 `lstat` 拒绝任何符号链接与特殊文件，校验 `CFBundleIdentifier`、SemVer 禁降级、纯 Swift 原生 Mach-O `MH_EXECUTE` 切片边界（不触发系统 CLT 弹窗）及 `BetterScreen` / `BetterScreenRecovery` 双重 `codesign --verify --strict`，再执行带回滚保护的同步原子替换（提权路径在 root 独占目录内复验 SHA-256）并通过 `launchctl kickstart -k` 平滑重启。
- **零遥测与本地隐私**：不包含任何统计埋点或第三方 SDK。唯一可选联网请求为启动约 8 秒后的一次 GitHub Releases 版本检查（可在设置页关闭 **「启动时自动检查 GitHub 更新」** 以完全离线运行）。所有偏好、恢复凭据与电源配置均仅保存于本机。

延伸文档：[设计文档 DESIGN.md](DESIGN.md) · [验证记录 TESTING.md](TESTING.md) · [更新日志 CHANGELOG.md](CHANGELOG.md) · [贡献指南 CONTRIBUTING.md](CONTRIBUTING.md)

---

## ✅ 实测验证与已知边界

- **v0.12.0（Apple Silicon `arm64`）**：全面完成 **低视力友好排版重构 + 8 套 WCAG 护眼主题配色**（全面消除 `< 12pt` 字号、加宽至 `448pt` 齐平对齐，默认日间「米白暖纸」/ 夜间「静谧深蓝 `#3C3F4E`」且支持设置页自由选色），并内置 **无头模式三层离线防锁死保护**（低电量 `≤ 10%` 提前亮屏、休眠唤醒自动恢复、合盖再开盖物理急救，锁屏无网均生效）。通过 **47 项 `DisplayCore` 测试 + 733 项 `swift test` 测试 + `SOURCE-SHA256.json` 校验 + `pkgutil --expand-full` 拆包验证**。
- **v0.11.0（Apple Silicon `arm64`）**：模块化集成 **远控显示与触控增强引擎**（基于 MIT 开源项目 Snug v2.15.0），支持 RustDesk（自建）、UU远程、CrossDesk、连连控的手机/平板专属 HiDPI 虚拟屏、App 资源库、单指滑动滚动手势与程序坞隔离；统一 `VirtualDisplay` 安全白名单；新增菜单栏 **「远控」** 标签页（关闭后 0 远控唤醒）并完成 Codex（`gpt-6.2-astra`）17 项深度审计加固。通过 **45 项 `DisplayCore` 测试 + 733 项 `swift test` 测试 + `SOURCE-SHA256.json` 校验 + `pkgutil --expand-full` 拆包验证**。
- **v0.10.0（Apple Silicon `arm64`）**：新增开机/启动自动检查 GitHub 更新与一键安全自更新（`UpdateManager` + `betterscreen update`）、零 Gatekeeper 拦截一键脚本（`scripts/install.sh`）及原生 `.pkg` 图形安装包（`scripts/build-pkg.sh`）。通过 **45 项自动化测试 + 2 个独立守护进程实测 + `SOURCE-SHA256.json` 完整性校验** + 零警告 SwiftPM/`swiftc` 发布构建 + `pkgutil --expand-full` 拆包验证 + 完整对抗式安全审计。
- **v0.9.1（`arm64`）**：全面重绘 Claude 风格暖色调浅/深色 UI 与应用图标；后台守护协议保持 `0.9.0`，老版本升级零重新授权。
- **v0.9.0（`arm64`）**：完整升级品牌为 **BetterScreen**，支持从旧版 `DisplayFocus` 登录项、root 守护、`power.json` 与恢复凭据无感自动迁移。
- **v0.8.3–v0.8.4（`arm64`）**：落地纯内核事件驱动超低功耗架构（`0.0%` 空闲 CPU、`0` 空闲定时唤醒）、零空闲状态栏重绘，并完成 19 项安全/黑屏恢复/并发加固。
- **v0.6.0–v0.7.0（`arm64`）与 v0.5.0（`x86_64`）**：实机验证开盖停用/确认/恢复完整保留 `2560×1440@144Hz`、物理拔 HDMI 线无头兜底秒级恢复，以及 `CGVirtualDisplay` 运行时验证。
- **已知边界**：底层使用了 macOS 私有 SkyLight（`CGSConfigureDisplayEnabled` / `SLSConfigureDisplayEnabled`）与 CoreGraphics（`CGVirtualDisplay`）接口，未来 macOS 大版本更新可能调整其行为。**安全提醒**：将 MacBook 装入背包携带前，请务必关闭 **「合盖不休眠」**（或运行 `betterscreen allowsleep`），避免合盖运行导致机包内闷热。

---

## 📄 开源协议

基于 [MIT](LICENSE) 协议开源。由作者结合 AI 辅助开发并完成实机测试。内含来自开源项目 [Snug](https://github.com/zephyr4123/snug)（MIT License，`© 2026 AoyamaShou, © 2026 zephyr4123`）及 `PermissionFlow`（MIT License，`© 2026 小弟调调`）的远控显示与权限引导组件。BetterScreen 为独立开源项目，与 Apple、BetterDisplay、Lunar、RustDesk 或任何商业显示工具均无隶属关系。
