<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/store_banner_dark_1280x720.png" />
  <source media="(prefers-color-scheme: light)" srcset="assets/store_banner_1280x720.png" />
  <img alt="茉莉 T3Code (Molly T3Code) — 面向 HarmonyOS 全形态设备的原生多智能体编程工作台" src="assets/store_banner_1280x720.png" width="100%" />
</picture>

<br />

# 茉莉 T3Code · Molly T3Code

**面向 HarmonyOS 全形态设备的原生 T3 Code 多智能体编程工作台**

[简体中文](README.md) · [English](README_EN.md) · [架构设计](docs/ARCHITECTURE.md) · [图标规范](docs/ICON_DESIGN_SPEC.md) · [上架指南](docs/APPGALLERY_GUIDE.md) · [更新日志](CHANGELOG.md)

[![HarmonyOS](https://img.shields.io/badge/HarmonyOS-API%2012--26-34397A?style=flat-square&logo=harmonyos&logoColor=white)](https://developer.huawei.com/)
[![ArkUI V2](https://img.shields.io/badge/ArkUI-V2%20State%20%2F%20ArkTS-5B65D8?style=flat-square)](docs/ARCHITECTURE.md)
[![Protocol](https://img.shields.io/badge/T3%20Protocol-v2%20%2B%20DPoP-55B87A?style=flat-square)](docs/ARCHITECTURE.md)
[![CalVer](https://img.shields.io/badge/CalVer-YYYY.0M.0D.MICRO-10B981?style=flat-square)](https://calver.org/)
[![License](https://img.shields.io/badge/License-MIT-2EA043?style=flat-square)](LICENSE)

</div>

---

## ✨ 简介

**茉莉 T3Code（Molly T3Code）** 是「茉莉原生系列」（同系列作品：[茉莉浏览器](https://github.com/crossly/molly-browser) · [茉莉音乐](https://github.com/crossly/molly-music)）的第三款鸿蒙原生应用。

它以 **ArkTS + ArkUI V2** 零混合框架从零构建，完整实现了 **T3 Code Protocol v2** 协议与桌面级多智能体编排能力，让你在 **直板手机、双折叠屏、10.2" 三折叠大屏、平板及 2-in-1 设备** 上，都能通过局域网直连、Tailscale 或可选的 T3 Connect 云端中继，随时随地掌控 **Claude Code / Codex / Gemini / Antigravity** 等 AI 编程智能体。

---

## 📸 全形态实机 / 模拟器界面预览

> 以下所有截图均由华为官方 DevEco Studio **HarmonyOS 7.0 (API 26)** 三类形态模拟器在本地脱敏演示主机下实拍。

### 1. 直板旗舰手机 · Phone（Mate 90 Pro · `1280 × 2832`）

<table>
  <tr>
    <td align="center" width="33%">
      <img src="assets/screenshots/phone/01_threads_dark.jpeg" alt="手机端深色会话列表" width="100%" /><br />
      <sub><b>深色工作区 · 会话与项目分组</b></sub>
    </td>
    <td align="center" width="33%">
      <img src="assets/screenshots/phone/02_thread_chat.jpeg" alt="手机端多智能体会话与液态玻璃输入栏" width="100%" /><br />
      <sub><b>智能体会话 · Markdown/代码与液态玻璃输入</b></sub>
    </td>
    <td align="center" width="33%">
      <img src="assets/screenshots/phone/03_new_thread.jpeg" alt="手机端新建 Agent 会话与四档权限" width="100%" /><br />
      <sub><b>新建 Agent 会话 · 4 档官方权限</b></sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="33%">
      <img src="assets/screenshots/phone/04_model_permissions.jpeg" alt="跨提供方模型选择与 7 档推理深度" width="100%" /><br />
      <sub><b>模型切换 · 7 档推理深度与权限策略</b></sub>
    </td>
    <td align="center" width="33%">
      <img src="assets/screenshots/phone/06_threads_light.jpeg" alt="手机端浅色瓷白主题" width="100%" /><br />
      <sub><b>浅色瓷白模式 · 清晰留白层级</b></sub>
    </td>
    <td align="center" width="33%">
      <img src="assets/screenshots/phone/05_settings_dark.jpeg" alt="手机端设置、通知保活与隐私中心" width="100%" /><br />
      <sub><b>设置中心 · 系统通知、后台保活与诊断</b></sub>
    </td>
  </tr>
</table>

### 2. 双折叠屏展开双栏 · Foldable（Mate X8 · `2340 × 2424`）

<table>
  <tr>
    <td align="center" width="33%">
      <img src="assets/screenshots/foldable/01_foldable_split_dark.jpeg" alt="折叠屏展开深色双栏工作区" width="100%" /><br />
      <sub><b>展开双栏深色工作台（侧边导轨 + 会话列表 + 主对话区）</b></sub>
    </td>
    <td align="center" width="33%">
      <img src="assets/screenshots/foldable/02_foldable_split_light.jpeg" alt="折叠屏展开浅色双栏工作区" width="100%" /><br />
      <sub><b>展开双栏浅色模式（Markdown 表格 + 代码高亮）</b></sub>
    </td>
    <td align="center" width="33%">
      <img src="assets/screenshots/foldable/03_foldable_settings_dark.jpeg" alt="折叠屏设置与主机管理视图" width="100%" /><br />
      <sub><b>宽屏设置 · 通知、保活、归档会话与隐私管理</b></sub>
    </td>
  </tr>
</table>

### 3. 三折叠 10.2" 平板级宽屏 · TripleFold（Mate XT · `3184 × 2232`）

<table>
  <tr>
    <td align="center" width="33%">
      <img src="assets/screenshots/triplefold/01_triplefold_split_dark.jpeg" alt="10.2英寸三折叠深色桌面级双栏工作台" width="100%" /><br />
      <sub><b>10.2" 3K 横屏深色工作台 · 桌面级信息密度</b></sub>
    </td>
    <td align="center" width="33%">
      <img src="assets/screenshots/triplefold/02_triplefold_split_light.jpeg" alt="10.2英寸三折叠浅色桌面级双栏工作台" width="100%" /><br />
      <sub><b>10.2" 3K 横屏浅色工作台 · 悬浮液态玻璃输入</b></sub>
    </td>
    <td align="center" width="33%">
      <img src="assets/screenshots/triplefold/03_triplefold_settings_dark.jpeg" alt="10.2英寸三折叠设置与诊断界面" width="100%" /><br />
      <sub><b>宽屏设置与可检索脱敏诊断日志</b></sub>
    </td>
  </tr>
</table>

---

## 🚀 核心特性

### 1. 完整 T3 Code Protocol v2 与安全直连
- **多模式连接**：支持扫码 / 深度链接（`molly-t3://pair`）配对、局域网自动发现、Tailscale 组网直连，以及可选的 T3 Connect 云端中继（系统浏览器 OAuth 授权 + 应用内永久注销账号）。
- **DPoP 硬件级密钥证明**：基于鸿蒙 `@kit.CryptoArchitectureKit` 生成与持久化 P-256 密钥对，每次 HTTP / WebSocket 请求附带 RFC 9449 DPoP 证明头与主机指纹校验。
- **实时多端状态同步**：毫秒级增量流式输出、实时运行阶段融合计时（`正在生成 · 已运行 2m 14s` → 完成后沉降为 `✓ 工作了 3m 34s`）、子代理进度追踪、Diff 代码对比、PR & Issues 面板。

### 2. 官方对齐的 4 档执行权限与全量模型编排
- **与桌面版完全同步的 4 档权限**：
  - `需审批 / Supervised`：执行命令和修改文件前询问；
  - `自动接受编辑 / Auto-accept edits`：自动批准编辑，其他操作前询问；
  - `自动 / Auto`：支持此模式的提供方自动批准常规操作；
  - `完全访问 / Full access`：允许执行命令和编辑，无需确认。
- **跨提供方 7 档推理深度**：原生保留 `none / minimal / low / medium / high / xhigh / max` 与各提供方专属参数键（`thought_level` / `effort` / `reasoningEffort` / `variant`），切换会话自动双向同步。
- **全能「新建 Agent 会话 & 新建项目」**：告别拥挤横向滑动，纵深分区一步完成「新建空白 Git 项目 / 浏览主机目录（兼容 macOS、Linux、Windows 路径）/ 克隆远程 Git 仓库（含实时克隆进度、取消与失败重试）/ 临时沙箱会话 / Worktree 分支隔离」。

### 3. 苹果级细腻体验与 HarmonyOS 深度特性
- **原生液态玻璃悬浮输入栏**：在 HarmonyOS 6/7（API 26）上调用系统 `uiMaterial.ImmersiveMaterial` 实现 GPU 合成折射液态玻璃与触摸微光反馈；API 12–25 自动降级高饱和磨砂玻璃，遵循 `prefers-reduced-motion` 自动关闭动态模糊。
- **多模态交互**：左对齐紧凑图片/文件上传条（零权限系统选择器）、全屏手势图片画廊（支持原生 `Swiper` 丝滑翻页 + 双击/捏合缩放 + 单击显隐 HUD）。
- **跨会话通知 & 按需后台保活**：接入 `@kit.NotificationKit` 与 `BackgroundTasksKit`（仅在有运行中任务/克隆时自动开启保活，空闲立即释放），其他会话需要审批、等待用户输入或任务完成时，自动发送系统通知栏提醒与前台可点击悬浮横幅，点击直达对应会话。
- **全形态自适应**：全面适配手机、折叠屏（展开双栏 / 90° 悬停避让折痕）、三折叠大屏、平板与 2-in-1 键鼠快捷键，支持智感握持手势切换左右单手导轨。

### 4. 本地优先 · 零追踪 · 零敏感运行时权限
- 零第三方统计、广告、热更新或崩溃上报 SDK；零危险运行时权限（不申请麦克风、相机、定位或存储权限）；所有代码与对话直连你自己的主机。
- 内建首次启动独立隐私声明门禁（同意前零网络、零扫描、零传感器调用），设置页常驻「隐私声明与权限说明」与一键撤回同意入口，附带完整 [在线隐私政策](https://crossly.github.io/molly-t3code/privacy-policy.html)（[English GDPR Policy](https://crossly.github.io/molly-t3code/privacy-policy-en.html)）。

---

## 🛠️ 本地构建与运行

### 环境要求
- **DevEco Studio**：5.0+（推荐 HarmonyOS 6/7 / API 26 SDK，兼容 `compatibleSdkVersion: 5.0.0(12)`）
- **Node.js**：18+（用于运行防回归校验脚本）

### 编译命令

```bash
# 1. 克隆仓库
git clone https://github.com/crossly/molly-t3code.git
cd molly-t3code

# 2. 安装依赖
ohpm install

# 3. 运行静态架构与交互防回归自检（14 项不变量）
node scripts/verify_gallery_invariants.mjs

# 4. 使用 DevEco Studio 打开项目配置自动签名后编译，或命令行构建未签名包
hvigorw assembleHap --mode module -p product=default --no-daemon
```

> 签名证书与密码均在本地 `build-profile.json5` / `.sign/` 中独立管理，仓库中已通过 `.gitignore` 严格隔离，不含任何私人密钥或签名配置。详见 [贡献指南](CONTRIBUTING.md) 与 [华为应用市场上架指南](docs/APPGALLERY_GUIDE.md)。

---

## 📂 项目结构

```text
molly-t3code/
├── AppScope/                     # 应用全局配置（app.json5、多语言名称、应用图标）
├── entry/src/main/
│   ├── ets/
│   │   ├── common/               # 主题 Token（含 API 26 液态玻璃修饰器）、响应式断点、诊断日志
│   │   ├── components/           # 输入栏、时间线卡片、图片画廊、4档权限、新建会话/项目、审批弹窗
│   │   ├── entryability/         # 生命周期、深度链接（molly-t3://）、通知点击直达路由
│   │   ├── model/                # T3 Protocol v2 类型定义与领域模型
│   │   ├── pages/                # 主壳布局、会话列表、会话详情、PR/Issues、用量、设置与归档
│   │   ├── protocol/             # T3 HTTP/WS 客户端、DPoP 签名、LAN 发现、通知与后台保活服务
│   │   └── store/                # @ObservedV2 响应式状态仓库与增量快照引擎
│   └── resources/                # 中英文双语资源、自定义矢量图标、主题色
├── assets/
│   ├── molly_t3_icon.png         # 1024×1024 茉莉 T3Code 母版图标
│   ├── store_banner_*.png        # 16:9（浅/深色）与 AppGallery 50:29（中/英文）商店宣传横幅
│   └── screenshots/              # 三类官方模拟器实拍截图（phone / foldable / triplefold）
├── docs/                         # 架构文档、图标设计规范、AppGallery 上架指南与隐私政策页面
├── scripts/                      # 防回归静态不变量验证套件
└── .github/workflows/            # GitHub Release 发布工作流
```

---

## 🤝 致谢与许可

- 感谢 [T3 Code](https://t3.codes) 提供的优秀开源多智能体协议与桌面端参考体验。
- 图标与设计语言延续自 **茉莉原生系列**（[molly-browser](https://github.com/crossly/molly-browser) · [molly-music](https://github.com/crossly/molly-music)）。
- 本项目基于 [MIT License](LICENSE) 开源。
