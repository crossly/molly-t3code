# 华为应用市场（AppGallery 全球 / 海外与国内）上架物料与合规指南

本文档整理了 **茉莉 T3Code（Molly T3Code）** 提交华为应用市场（HarmonyOS NEXT / 7.0，含海外 EU GDPR 与全球区域）所需的标准文案、图片规格、权限说明、审核测试指引与隐私合规核对表。

---

## 一、应用基础信息

- **英文名称（Global Default）**：Molly T3Code
- **中文名称（Simplified Chinese）**：茉莉 T3Code
- **包名（Bundle Name）**：`dev.mollystudio.t3code`
- **Subtitle (English)**：Native HarmonyOS multi-agent coding client for T3 Code
- **一句话简介（中文）**：面向鸿蒙全形态设备的原生 T3 Code 多智能体编程客户端
- **应用分类**：Developer Tools / Productivity（开发工具 / 效率办公）
- **支持设备**：Phone（直板 / 16:10 阔直板 / 折叠屏）、Tablet、2-in-1（HarmonyOS API 12–26）
- **在线隐私政策 URL（海外 / GDPR）**：`https://crossly.github.io/molly-t3code/privacy-policy-en.html`
- **在线隐私政策 URL（双语）**：`https://crossly.github.io/molly-t3code/privacy-policy.html`

---

## 二、应用介绍文案（可直接粘贴至 AppGallery Connect）

### English Description (Global / Overseas Listing)
**Molly T3Code** is a native HarmonyOS client for **T3 Code Protocol v2**, purpose-built across phones, wide-aspect phones, foldables, tablets, and 2-in-1 devices.

Connect directly to your own T3 Code host over LAN, Tailscale, or optional T3 Connect relay to orchestrate Claude Code, Codex, Gemini, and Antigravity coding agents on the go:

- **Adaptive Multi-Form-Factor UI**: Floating pill navigation on phones, side-by-side master-detail workspace on unfolded foldables and tablets, and optional on-device holding-hand ergonomics.
- **Native HarmonyOS Experience**: Liquid Glass floating composer (HarmonyOS 6/7 `ImmersiveMaterial`), zero-permission system Photo & File pickers, Markdown / code blocks / Diff review, and live Pull Request & Issue inspection.
- **Full Project & Permission Control**: Create blank Git projects, browse host directories, clone Git repositories, and switch between official 4-tier Permissions (`Supervised` / `Auto-accept edits` / `Auto` / `Full access`) and 7-level reasoning effort.
- **On-Demand Background Notifications**: Native system notifications and cross-thread banners for task completion or approval prompts. Optional background keep-alive activates strictly while active agent tasks or clones are running and releases automatically when idle.
- **Local-First · Zero Tracking · Zero Dangerous Permissions**: No analytics, advertising, or crash-reporting SDKs. No Microphone, Camera, Location, Contacts, or Storage permissions. Full GDPR compliance with in-app consent withdrawal and permanent T3 Account deletion.

### 中文介绍
**茉莉 T3Code** 是专为 HarmonyOS 全形态设备打造的原生 **T3 Code Protocol v2** 多智能体编程与工作区客户端。

无论在直板手机、16:10 阔直板、折叠屏展开双栏还是大屏平板上，你都可以随时通过局域网直连、Tailscale 或可选的 T3 Connect 云端中继，远程驾驭电脑上的 Claude Code、Codex、Gemini / Antigravity 等 AI 编程智能体：

- **全形态原生自适应**：手机悬浮胶囊底栏、折叠屏展开双栏与悬停折痕避让、平板多栏停靠检查器，以及支持智感握持手势的侧边导轨。
- **液态玻璃悬浮输入体验**：在 HarmonyOS 6/7 上启用原生 `ImmersiveMaterial` 液态玻璃悬浮输入栏，支持系统零权限图片/文件上传与 Markdown / 代码块 / Diff 实时渲染。
- **完整项目管理与 4 档权限控制**：支持新建空白 Git 项目、浏览主机目录添加项目、克隆 Git 仓库与临时沙箱会话；同步桌面版 4 档权限（需审批 / 自动接受编辑 / 自动 / 完全访问）与跨提供方 7 档推理深度。
- **按需后台保活与跨会话通知**：支持鸿蒙系统通知栏提醒与前台跨会话悬浮横幅，点击通知直达对应会话；后台保活仅在存在运行中任务或克隆时自动生效，空闲立即释放。
- **本地优先 · 零追踪 · 零敏感运行时权限**：未集成任何第三方统计、广告或崩溃追踪 SDK；不申请麦克风、相机、定位或存储权限；支持首次启动隐私同意门禁、随时撤回同意与一键永久注销账号。

---

## 三、商店图形资产清单

| 资产路径 | 尺寸 / 比例 | 用途 |
| :--- | :---: | :--- |
| `assets/molly_t3_icon.png` | `1024 × 1024` (PNG) | 应用图标母图（AppGallery 图标） |
| `AppScope/resources/base/media/{background,foreground}.png` | `1024 × 1024` (PNG) | 应用内原生分层图标（API 12+ 规范） |
| `assets/store_banner_50x29_en_1500x870.png` | `1500 × 870` (50:29) | AppGallery 全球 / 海外顶部推荐横幅（纯英文 UI） |
| `assets/store_banner_50x29_1500x870.png` | `1500 × 870` (50:29) | AppGallery 中文顶部推荐横幅 |
| `assets/store_banner_1280x720.png` | `1280 × 720` (16:9) | 浅色宣传主图（GitHub / 专题推荐） |
| `assets/store_banner_dark_1280x720.png` | `1280 × 720` (16:9) | 深色宣传主图（GitHub 深色模式 / 专题推荐） |
| `assets/screenshots/en/phone/*.png` | `960 × 2124` | 海外英文直板手机商店截图（Mate 90 Pro） |
| `assets/screenshots/en/wide/*.png` | `992 × 1676` | 海外英文 16:10 宽屏直板商店截图（Pura X View） |
| `assets/screenshots/en/foldable/*.png` | `1684 × 1744` | 海外英文折叠屏展开双栏商店截图（Mate X8） |

---

## 四、声明权限精确清单（对应 `entry/src/main/module.json5`）

本应用声明 **0 项危险运行时权限**（已彻底移除麦克风 / 语音识别权限），全部 4 项普通/系统授权权限均按最小化原则使用：

| 权限名称 | 用途与触发条件 | 是否上传个人数据 |
| :--- | :--- | :---: |
| `ohos.permission.INTERNET` | 连接用户自行配置的 T3 Code 主机、局域网直连及可选 T3 Account / Relay | 仅发往用户配置主机或用户主动登录的 Clerk/T3 Connect |
| `ohos.permission.GET_NETWORK_INFO` | 监听 Wi-Fi / 蜂窝网络切换以自动恢复主机连接，并在 Wi-Fi 下执行局域网发现 | 否（仅端侧网络状态检测） |
| `ohos.permission.KEEP_BACKGROUND_RUNNING` | 用户在设置手动开启后，**仅当存在运行中 Agent 任务或 Git 克隆时**申请数据传输/计算长时任务，全部任务空闲即自动停止 | 否 |
| `ohos.permission.DETECT_GESTURE` | 用户在设置开启「单手握持自适应」后，纯端侧感知左右手握持以调整侧栏与回底按钮位置 | 否（绝不记录或上传） |

---

## 五、AppGallery 海外上架审核指引（Review Notes 模板）

提交 AppGallery Connect 时建议在 **Remarks / Review Notes** 中粘贴以下说明：

> **App Review Notes (Molly T3Code):**
> 1. **Self-Hosted Client — No Account Required**: Molly T3Code is a companion client for self-hosted T3 Code Protocol v2 servers (`https://t3.codes`). Users can connect directly over LAN or Tailscale without signing in.
> 2. **Optional T3 Account & Account Deletion**: T3 Account sign-in uses Email/OTP or system-browser OAuth (Google/Apple/GitHub/Microsoft returning via `com.t3tools.t3code://callback`). Signed-in users can permanently delete their account directly in-app via **Settings → T3 Account → Delete T3 Account**.
> 3. **Privacy & Permissions**: First launch shows a GDPR-compliant privacy consent gate with a clickable HTTPS Privacy Policy link (`https://crossly.github.io/molly-t3code/privacy-policy-en.html`). Zero network calls or scans execute before consent. Zero dangerous runtime permissions are declared.
> 4. **Background Keep-Alive**: Disabled by default. When enabled in Settings, `KEEP_BACKGROUND_RUNNING` is requested strictly while active coding tasks or repository clones are running and released automatically once idle.

---

## 六、海外上架合规核对表

- [x] 首次启动弹出独立隐私声明弹窗，同意前零网络请求、零 LAN 扫描、零传感器与后台 Kit 调用；
- [x] 首次启动弹窗与设置页均提供可点击的公开 HTTPS 英文隐私政策（GDPR 第 6/13/17/20/77 条完整披露）；
- [x] 点击「不同意并退出」干净终止应用；设置页支持随时「撤回隐私声明同意」（中止在途 LAN 扫描、关闭所有业务弹窗、断开连接并停止传感器/保活）；
- [x] 已彻底移除语音识别与 `ohos.permission.MICROPHONE`（零危险运行时权限）；
- [x] 已提供应用内永久注销账号（`T3 Account -> Delete T3 Account`，二次确认调用 Clerk `DELETE /v1/me`）；
- [x] 第三方 OAuth 登录通过鸿蒙系统浏览器拉起并通过 `com.t3tools.t3code://callback` 回跳，零伪造 Android Chrome UA，WebView `MixedMode.None`；
- [x] 后台保活严格限定在有活跃运行任务/克隆期间开启，空闲自动释放；
- [x] 英文界面零中文硬编码泄漏，非简体中文系统语言默认回退英文；
- [x] `AppScope/resources/base/media/{background,foreground}.png` 为 `1024×1024` 标准 PNG；
- [x] 海外商店截图与横幅为 100% 英文界面且不含调试地址（如 `10.0.2.2`）。
