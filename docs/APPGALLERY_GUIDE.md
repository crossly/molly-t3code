# 华为应用市场（AppGallery）上架物料与合规指南

本文档整理了 **茉莉 T3Code（Molly T3Code）** 提交华为应用市场（HarmonyOS NEXT / 7.0）所需的标准文案、图片规格、权限说明与隐私合规核对表。

---

## 一、应用基础信息

- **中文名称**：茉莉 T3Code
- **英文名称**：Molly T3Code
- **包名（Bundle Name）**：`dev.mollystudio.t3code`
- **一句话简介（中文）**：面向鸿蒙全形态设备的原生 T3 Code 多智能体编程客户端
- **Subtitle (English)**：Native HarmonyOS multi-agent coding client for T3 Code
- **应用分类**：开发工具 / 效率办公
- **支持设备**：手机（含阔直板 / 折叠屏）、平板、2-in-1 设备（HarmonyOS API 12–26）

---

## 二、应用介绍文案（可直接粘贴至 AppGallery Connect）

### 中文介绍
**茉莉 T3Code** 是专为 HarmonyOS 全形态设备打造的原生 **T3 Code Protocol v2** 多智能体编程与工作区客户端。

无论在直板手机、折叠屏展开双栏、90° 悬停分屏还是大屏平板上，你都可以随时通过局域网直连、Tailscale 或可选的 T3 Connect 云端中继，远程驾驭电脑上的 Claude Code、Codex、Gemini / Antigravity 等 AI 编程智能体：

- **全形态原生自适应**：手机悬浮胶囊底栏、折叠屏展开双栏与悬停折痕避让、平板多栏停靠检查器，以及支持智感握持手势的侧边导轨。
- **液态玻璃悬浮输入体验**：在 HarmonyOS 6/7 上启用原生 `ImmersiveMaterial` 液态玻璃悬浮输入栏，支持图片/文件上传、语音输入与 Markdown / 代码块 / Diff 实时渲染。
- **完整项目管理与 4 档权限控制**：支持新建空白 Git 项目、浏览主机目录添加项目、克隆 Git 仓库与临时沙箱会话；同步桌面版 4 档权限（需审批 / 自动接受编辑 / 自动 / 完全访问）与跨提供方 7 档推理深度。
- **后台保活与跨会话通知**：支持鸿蒙系统通知栏提醒与前台跨会话悬浮横幅，点击通知直达对应会话；内置计算/传输长时后台任务保活，切后台不错过审批与任务完成提醒。
- **本地优先 · 零追踪隐私保护**：未集成任何第三方统计、广告或崩溃追踪 SDK；所有对话与代码仅直连你自己的主机，支持首次启动隐私同意门禁与设置页随时撤回同意。

### English Description
**Molly T3Code** is a native HarmonyOS client for **T3 Code Protocol v2**, purpose-built across phones, foldables, tablets, and 2-in-1 devices.

Connect directly to your own T3 Code host over LAN, Tailscale, or optional T3 Connect relay to orchestrate Claude Code, Codex, Gemini, and Antigravity coding agents on the go—featuring HarmonyOS native Liquid Glass composer, official 4-tier Permissions (`Supervised` / `Auto-accept edits` / `Auto` / `Full access`), full project creation/browsing/cloning, live Diff & PR review, background keep-alive notifications, and a local-first zero-tracking privacy model.

---

## 三、商店图形资产清单

| 资产路径 | 尺寸 / 比例 | 用途 |
| :--- | :---: | :--- |
| `assets/molly_t3_icon.png` | `1024 × 1024` (1:1) | 应用图标母图 |
| `assets/store_banner_50x29_1500x870.png` | `1500 × 870` (50:29) | AppGallery 顶部推荐横幅（中文） |
| `assets/store_banner_50x29_en_1500x870.png` | `1500 × 870` (50:29) | AppGallery 顶部推荐横幅（英文 / 海外） |
| `assets/store_banner_1280x720.png` | `1280 × 720` (16:9) | 浅色宣传主图（GitHub / 专题推荐） |
| `assets/store_banner_dark_1280x720.png` | `1280 × 720` (16:9) | 深色宣传主图（GitHub 深色模式 / 专题推荐） |
| `assets/screenshots/phone/*.jpeg` | `1280 × 2832` | 直板手机商店截图（Mate 90 Pro 模拟器） |
| `assets/screenshots/foldable/*.jpeg` | `2340 × 2424` | 折叠屏展开态商店截图（Mate X8 模拟器） |
| `assets/screenshots/triplefold/*.jpeg` | `3184 × 2232` | 三折叠 10.2" 平板级宽屏商店截图（Mate XT 模拟器） |

---

## 四、权限声明与隐私合规核对表

- **在线隐私政策页面**：托管 [docs/privacy-policy.html](privacy-policy.html)（可通过 GitHub Pages 发布为公开 HTTPS URL 填入 AppGallery Connect）。
- **声明权限最小化说明**：
  - `ohos.permission.INTERNET` / `GET_NETWORK_INFO` / `GET_WIFI_INFO`：连接用户自行配置的 T3 Code 主机、局域网主机自动发现与本地优先路由探测。
  - `ohos.permission.KEEP_BACKGROUND_RUNNING`：用户手动开启「后台任务保活」后，维持 WebSocket 不断流以接收跨会话系统通知。
  - `ohos.permission.MICROPHONE`：仅在用户主动按住语音输入按钮时申请，用于端侧语音转文字。
- **合规验证项**：
  - [x] 首次启动弹出独立隐私声明弹窗，同意前零网络请求、零 LAN 扫描、零传感器与后台 Kit 调用；
  - [x] 点击「不同意并退出」干净终止应用；
  - [x] 设置页提供「隐私声明与权限说明」常驻入口，支持一键撤回同意（二次确认并立即断开连接与清理定时器）。
