# 茉莉 T3Code · 技术架构与工程说明

本文档说明 **茉莉 T3Code（Molly T3Code）** 的核心技术架构、协议实现、鸿蒙多形态自适应设计以及 120Hz 性能与安全护栏。

---

## 一、总体架构

```mermaid
flowchart TB
  subgraph UI["ArkUI V2 响应式表现层（Stage 模型）"]
    IDX["Index.ets\n热挂载根容器 · 响应式导航 · 浮层调度"]
    TL["ThreadsListView\n项目分组虚拟列表 · 归档同步"]
    TD["ThreadDetailView\n时间线 · 悬浮液态玻璃输入框"]
    NT["NewThreadSheet\n零横滑新建会话 & 新建/导入/克隆项目"]
    MP["ModelPickerSheet + RuntimeModePicker\n跨 Provider 模型 · 7档推理 · 4档权限"]
    INS["InspectorPanel\nDiff · Files · PTY 终端 · ArkWeb 预览"]
    SET["SettingsView + DiagnosticsSheet\n隐私门禁 · 保活 · 通知 · 诊断控制台"]
  end

  subgraph STORE["状态与缓存中枢（@ObservedV2 / @Trace）"]
    APP["T3AppStore\nO(1) 索引 · 增量快照 · 通知基线 · 日志脱敏"]
    DISK["ThreadDiskCache & ImageDiskCache\n私有沙盒持久缓存"]
    PREF["SettingsStore\n持久化偏好 · 主机档案 · 草稿"]
  end

  subgraph PROTO["协议与鸿蒙原生能力层"]
    RPC["T3RpcClient\nProtocol v2 HTTP + WebSocket RPC/Stream"]
    DPOP["DpopSigner\nRFC 9449 ES256 P-256 硬件/系统签名"]
    CLOUD["T3CloudClient\n可选 Clerk OAuth + T3 Connect Relay"]
    LAN["LanDiscoveryService\n并发局域网自动发现 (:3773)"]
    KA["BackgroundKeepAliveService\nTASK_KEEPING → DATA_TRANSFER → 延期"]
    NOTIF["NotificationService\n鸿蒙原生通知栏 + WantAgent 直达"]
  end

  UI --> STORE
  STORE --> PROTO
```

---

## 二、T3 Code Protocol v2 全链路实现

1. **认证与本地优先路由**
   - 支持 **Bearer 局域网直连** 与 **RFC 9449 ES256 DPoP** 绑定凭证（`POST /oauth/token`、`/api/auth/websocket-ticket/rpc`、WebSocket 握手附带 `ath = sha256(wsTicket)`）。
   - 多路由健康探活：当从外网 T3 Connect Relay 回到局域网/Tailscale 环境时，自动探测低延迟本地直连端点并无感升级切换。
2. **增量流式同步与零首帧闪烁**
   - 壳快照（`GET /api/orchestration/shell` + `orchestration.subscribeShell`）与单会话窗口快照（`GET /api/orchestration/threads/:id/bounded` + `orchestration.subscribeThread`）支持 `afterSequence` 增量续传与前台 2.2s 探活快切。
   - `orchestration.launchThread` 直接消费响应携带的初始 `projection` 与 `sequence`，新建带首条指令的会话实现首帧直出、零加载闪烁。
   - 归档会话按需拉取（`orchestration.getArchivedShellSnapshot`）并与实时 `thread.patched` / `thread.updated` 双向联动。
3. **跨 Provider 推理参数与官方 4 档权限**
   - 动态解析每个 Provider 模型的 `reasoningOptionId`（如 Antigravity 的 `thought_level`、Claude/Codex 的 `effort`、Kiro 的 `reasoningEffort`、OpenCode 的 `variant`）与原始合法选项值，精准透传 7 档推理深度（`none` / `minimal` / `low` / `medium` / `high` / `xhigh` / `max`）。
   - 完整支持官方 4 档权限（`approval-required` / `auto-accept-edits` / `auto` / `full-access`），通过 `thread.runtime-mode.set` 与 `thread.runtime-mode-updated` 跨端双向同步。
4. **完整项目管理 RPC**
   - `projects.createNew`（自动初始化托管 Git 项目）、`filesystem.browse` + `projects.mutate`（主机目录浏览与注册）、`projectClone.start` + `subscribeProjectClones`（后台异步克隆与实时进度/取消/重试）、`projects.ensureScratch`（临时沙箱）以及 `vcs.listRefs`（实时本地分支探查）。

---

## 三、鸿蒙多形态设备适配与 120Hz 工程优化

- **响应式断点与形态识别（`BreakpointSystem` + `WindowInsets`）**：
  - **直板手机**：悬浮胶囊底栏 + 独立圆形 `+` 主按钮 + 详情页热挂载零重建切换（`<1ms` 返回/重进）。
  - **折叠屏（Mate X / Pura X）**：展开自动进入左右双栏分屏工作台；半折 90° 自动进入桌摆悬停模式并精确避让物理折痕区；支持鸿蒙 AI 智感握持手势（API 20+）自适应侧边导轨与一键到底按钮方位。
  - **平板 / 2-in-1**：常驻侧边导航导轨 + 双栏列表/对话 + 右侧可停靠检查器（Diff / 文件树 / PTY 终端 / ArkWeb 预览）。
- **API 12–26 分级降级材质**：
  - API 26（HarmonyOS 6/7）采用 `uiMaterial.ImmersiveMaterial` 原生沉浸液态玻璃输入框（带触摸微光反馈）；API 12–25 平滑降级为 `backgroundEffect` 磨砂玻璃；开启「减弱动态效果」自动回退高对比纯色卡片。
- **静态防回归护栏（`scripts/verify_gallery_invariants.mjs`）**：
  - CI 与本地构建前强制校验 13 项 ArkUI / 协议不变量（禁止全屏 `Blank()` 触控遮罩、禁止弹窗外层误用 `HitTestMode.Block`、保证画廊 `parallelGesture` + `onGestureJudgeBegin` 仲裁、`modelsByProvAndId` 索引键一致、搜索态 `ModelPickerSheet` 防坍缩等）。
