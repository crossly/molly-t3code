# Changelog

All notable changes to **Molly T3Code（茉莉 T3Code）** are documented in this file.

Starting from `v2026.12.29.1`, Molly T3Code follows **[CalVer](https://calver.org/)** (`YYYY.0M.0D.MICRO`, `versionCode: YYMMDDNN`).

## v2026.12.29.2 (2026-12-29)

### Highlights
- **Global & Overseas Huawei AppGallery (EU GDPR) Compliance Overhaul**:
  - **Zero Dangerous Runtime Permissions**: Completely removed voice dictation (`VoiceInputManager.ets`, composer mic button & waveform banner, `ohos.permission.MICROPHONE`, `mic_permission_reason`) for a cleaner Liquid Glass composer and zero sensitive runtime permissions.
  - **In-App Permanent Account Deletion (AppGallery 7.6 & GDPR Art. 17)**: Added `T3CloudClient.deleteAccount` (`DELETE /v1/me?_is_native=true`) + 2-step confirmed **Delete T3 Account** flow in `T3AccountSheet` (with browser reverification fallback when required by Clerk).
  - **System-Browser OAuth & Hardened WebView**: Migrated third-party OAuth (Google, Apple, GitHub, Microsoft) to the HarmonyOS system browser returning via `com.t3tools.t3code://callback`, removed `MOBILE_CHROME_UA` spoofing, and hardened fallback `Web` views to `MixedMode.None`.
  - **GDPR English-First Privacy Policy & Live HTTPS Hosting**: Added standalone English GDPR policy (`docs/privacy-policy-en.html`), switched bilingual `docs/privacy-policy.html` to default-visible English DOM with Art. 6/13/17/20/77 & international transfer disclosures, wired clickable HTTPS links into `PrivacyDialog` (accessible pre-consent) and `Settings -> More` alongside MIT License info, and hardened consent withdrawal to abort in-flight LAN scans and close all business sheets.
  - **On-Demand Active-Task Background Keep-Alive**: Scoped `KEEP_BACKGROUND_RUNNING` strictly to active working threads, Git clones, or background tasks, releasing automatically when idle.
  - **Localization, Log Privacy & Store Assets**: Defaulted `I18n` fallback and non-Simplified-Chinese locales to English, fixed hardcoded Chinese leaks in `WorkflowsUsageView` and `T3AppStore.compactLabel`, auto-upgraded raw private IP host labels (`10.*` / `172.*` / `192.*` / `127.*`) to server-reported friendly names, redacted `T3CloudClient` Hilog URLs/IDs with `%{private}s`, removed unsafe `-enable-property-obfuscation`, upgraded layered app icons (`AppScope/resources/base/media/{background,foreground}.png`) to `1024×1024` PNG, refreshed 100% English overseas screenshots across 3 HarmonyOS device profiles (`Mate 90 Pro`, `Pura X View`, `Mate X8`) and regenerated `assets/store_banner_50x29_en_1500x870.png`, and expanded static invariants to 22/22 checks.

## v2026.12.29.1 (2026-12-29)

### Highlights
- **Upgraded Versioning to CalVer (`YYYY.0M.0D.MICRO`)**:
  - Aligned release versioning with [CalVer](https://calver.org/) (`versionName: YYYY.0M.0D.MICRO`, `versionCode: YYMMDDNN`, ohpm `entry/oh-package.json5: YYYY.M.D`, Git tags `vYYYY.0M.0D.MICRO`), matching the Molly Native Series (`molly-herdr` / `herdr-molly-relay`).
  - Introduced single-source-of-truth `entry/src/main/ets/common/AppVersion.ets` consumed by `SettingsView.ets` and `T3AppStore.ets` diagnostics, plus `scripts/bump_calver.mjs` (`--dry-run` supported) and strict CalVer invariant enforcement in `scripts/verify_gallery_invariants.mjs` (18/18 checks).

## v0.1.3 (2026-12-28)

### Highlights
- **Composer Send Debounce, Native `TextArea` Reset & Cross-Thread Isolation**:
  - Replaced single-slot `TextArea` with dual-slot `composerEpoch % 2` native `TextAreaController` isolation + `stopEditing()` + `sendBusyLock` so HarmonyOS IME composing/preview echoes and trailing voice ASR frames can never resurrect just-sent text in the input box.
  - Added `400ms` click debounce, `550ms` post-send Stop-button mis-tap guard, and `500ms` store-level identical-payload deduplication so rapid taps never double-send into the queue or accidentally cancel the just-launched turn.
  - Hardened split-view thread switching (auto-cancelling voice dictation, resetting IME slot, clearing revert banners) and cross-thread failed-send draft rollback so unsent drafts are never lost or leaked across threads.
- **Resilient Weak-Network / 5G+VPN Sync Self-Healing**:
  - Propagated WebSocket stream `Exit` frames (`onStreamExit`) from `T3RpcClient` to `T3AppStore` with exponential-backoff auto-resubscription and authoritative HTTP snapshot reconciliation.
  - Added a `10s` WS handshake timeout watchdog (`connectWatchdogTimer`), handshake `connecting` mutex (preventing concurrent `verifyAliveOrReconnect()` probes from killing in-flight or freshly opened sockets), and `ws.send()` failure liveness verification.
  - Added `2.2s` thread-stream resume ACK fallback, Shell-vs-Timeline stale reconciliation (respecting both `working` and `attention` approval states with per-sequence deduplication), a `15s` active-thread silence watchdog, token-gated `threadResyncSeq`/`shellResyncSeq` recovery so hung HTTP snapshots never block subsequent reconnects or thread switches, and `NetworkMonitor` `onOnline`/`onPathChanged` live-socket probing.
- **Anti-Regression Guardrails (18/18 Checks)**:
  - Strengthened composer, WS sync, and Protocol v2 global-sequence invariants and added automated cross-file version consistency verification.

## v0.1.2 (2026-12-28)

### Highlights
- **Native HarmonyOS `PromptAction.showToast` & Theme Synchronization**:
  - Migrated all app feedback toasts (`store.showToast`) from custom floating ArkUI pills to native `UIContext.getPromptAction().showToast(...)` for system-grade dark/light styling, soft-keyboard avoidance, accessibility font scaling, and cross-device safe-area compatibility.
  - Synchronized manual Light / Dark / System appearance switching with `ApplicationContext.setColorMode(...)` so native toasts and system menus always match the active app theme.
  - Added 140-character safety clamping for verbose error strings and full toast presenter/queue cleanup in `T3AppStore.destroy()`.
- **AppGallery-Compliant `PasteButton` Hardening**:
  - Removed clipping/bordered wrappers around HarmonyOS `PasteButton`, explicitly set `ButtonType.Normal`, `SecurityComponentLayoutDirection.VERTICAL`, tight padding, and fixed `12vp` font sizing to prevent `TEMPORARY_AUTHORIZATION_FAILED` under large system fonts or 320vp split/floating windows.
  - Hardened clipboard parsing to support URI/record fallback, pure one-time pairing codes (without clobbering a pre-filled LAN host), and embedded pairing URLs while rejecting arbitrary non-pairing text cleanly.
- **Floating Overlay & Lightbox Polish**:
  - Fixed top In-App Notification Banner right-edge overflow on phones / Pura X and centering on tablets by replacing ArkUI dual-edge `.position({ left, right })` with a centered full-width `HitTestMode.None` container, and expanded the banner close button hit target to `32×32vp`.
  - Made `ImageLightbox` bottom caption width responsive down to `320vp` split/floating windows and strengthened static anti-regression invariants (15/15 checks).

## v0.1.1 (2026-12-28)

### Highlights
- **Desktop-Authentic Auto-Compaction Timeline Notice**:
  - Parses T3 Code Protocol v2 `idleCompaction` (`onReturn` / `beforeCacheExpires`) and `compaction` / `context_compaction` turn items with bidirectional out-of-order run merging, terminal run-status convergence, and initial `beforeTokenCount` preservation.
  - Renders a quiet, borderless single-line notice mirroring T3 Code Desktop (e.g. `Context compacted before sending 954K → 18.5K tokens` / `已在发送前压缩上下文 954K → 18.5K tokens`), suppressing raw `/compact` bubbles and duplicate running spinners, with optional progressive-disclosure summary (WCAG AA contrast + local copy).
- **100% Native HarmonyOS `sys.symbol` UI Icons**:
  - Migrated compaction (`arrow_down_right_and_arrow_up_left`) and official 4-tier permission icons (`lock`, `pencil_line`, `checkmark_shield`, `bolt_shield`) to API 12 built-in HarmonyOS system symbols, removing 5 redundant custom UI SVGs.

## v0.1.0 (2026-12-27)

### Highlights
- **Native HarmonyOS ArkUI V2 Client for T3 Code Protocol v2**: Built with Stage Model, `@ObservedV2` / `@Trace` / `@Computed`, supporting HarmonyOS NEXT through HarmonyOS 7.0 (API 12–26).
- **Full Multi-Device Form-Factor Adaptation**:
  - **Phone**: Floating pill bottom navigation + circular `+` action button + warm-mounted zero-rebuild detail overlay.
  - **Foldable (Mate X / Pura X)**: Expanded two-pane split workspace + 90° tabletop hinge-avoidance split mode + AI holding-hand side-rail ergonomics + seamless focus-safe dynamic fold/unfold route handoff.
  - **10.2" TripleFold / Tablet / 2-in-1**: Wide multi-pane workspace with docked Diff / Files / Terminal / Preview inspector and adaptive expandable side navigation rail.
- **HarmonyOS 6/7 Native Liquid Glass Composer**: Uses `uiMaterial.ImmersiveMaterial` floating over the message list with dynamic bottom inset avoidance and auto-resnap on dock height growth (automatically degrades to `backgroundEffect` frosted glass on API 12–25 and solid surface when Reduce Motion is enabled).
- **Zero-Horizontal-Scroll New Agent Thread & Project Creation**:
  - Create blank managed Git projects (`projects.createNew`), browse and register existing host folders (`filesystem.browse` + `projects.mutate` across macOS, Linux & Windows drive/UNC paths), clone Git repositories with live progress tracking (`projectClone.start` + `subscribeProjectClones`), or launch instant Scratch threads (`projects.ensureScratch`).
  - Official 4-tier Permissions control (`Supervised` / `Auto-accept edits` / `Auto` / `Full access`) synced verbatim in Chinese & English with T3 Code desktop and real-time WS streams.
  - Cross-provider 7-level reasoning effort options (`none` / `minimal` / `low` / `medium` / `high` / `xhigh` / `max`) dynamically mapped to each provider's wire option ID (`thought_level` / `effort` / `reasoningEffort` / `variant`).
- **Local-First Networking & Security**:
  - RFC 9449 ES256 DPoP authentication, automatic LAN discovery (with `%{private}s` Hilog IP redaction), QR/deep-link pairing, local-first route auto-upgrade, and optional T3 Account OAuth (Google / Apple / GitHub / Microsoft) with T3 Connect cloud fallback.
  - Full AppGallery-compliant Privacy Policy gate (`PrivacyDialog` + `docs/privacy-policy.html`) with zero pre-consent network/sensor calls and clean consent withdrawal.
- **Notifications, Keep-Alive & Diagnostics**:
  - Cross-thread HarmonyOS system notifications + in-app floating alert banner with click-to-jump and anti-spam cold-start baseline.
  - 3-tier adaptive HarmonyOS background keep-alive (`TASK_KEEPING` → `DATA_TRANSFER` → `requestSuspendDelay`).
  - Editorial Diagnostics Console with runtime status summary, keyword search, level/module filters, sensitive token/PII sanitization, one-tap report export, and 2-step clear confirmation.
- **Archived Threads & Rich Media**:
  - On-demand archived thread sync (`orchestration.getArchivedShellSnapshot`), real-time archive/unarchive WS synchronization, and detail-page restore banner.
  - Hardware-smooth image gallery lightbox (`ImageLightbox`) with pinch/double-tap zoom, swipe arbitration, and 14/14 static anti-regression guardrails.
