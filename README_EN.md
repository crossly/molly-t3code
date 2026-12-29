<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/store_banner_50x29_en_1500x870.png" />
  <source media="(prefers-color-scheme: light)" srcset="assets/store_banner_1280x720.png" />
  <img alt="Molly T3Code — Native HarmonyOS Multi-Agent Coding Workspace" src="assets/store_banner_50x29_en_1500x870.png" width="100%" />
</picture>

<br />

# Molly T3Code · 茉莉 T3Code

**Native HarmonyOS Multi-Agent Coding Client for T3 Code**

[English](README_EN.md) · [简体中文](README.md) · [Architecture](docs/ARCHITECTURE.md) · [Icon Spec](docs/ICON_DESIGN_SPEC.md) · [AppGallery Guide](docs/APPGALLERY_GUIDE.md) · [Changelog](CHANGELOG.md)

[![HarmonyOS](https://img.shields.io/badge/HarmonyOS-API%2012--26-34397A?style=flat-square&logo=harmonyos&logoColor=white)](https://developer.huawei.com/)
[![ArkUI V2](https://img.shields.io/badge/ArkUI-V2%20State%20%2F%20ArkTS-5B65D8?style=flat-square)](docs/ARCHITECTURE.md)
[![Protocol](https://img.shields.io/badge/T3%20Protocol-v2%20%2B%20DPoP-55B87A?style=flat-square)](docs/ARCHITECTURE.md)
[![CalVer](https://img.shields.io/badge/CalVer-YYYY.0M.0D.MICRO-10B981?style=flat-square)](https://calver.org/)
[![License](https://img.shields.io/badge/License-MIT-2EA043?style=flat-square)](LICENSE)

</div>

---

## ✨ Overview

**Molly T3Code** is the third native HarmonyOS application in the **Molly Native Series** (alongside [Molly Browser](https://github.com/crossly/molly-browser) and [Molly Music](https://github.com/crossly/molly-music)).

Built purely with **ArkTS + ArkUI V2**, Molly T3Code implements **T3 Code Protocol v2** end-to-end—bringing desktop-grade multi-agent orchestration (Claude Code, Codex, Gemini, Antigravity) to **Phones, Dual-Screen Foldables, 10.2" TripleFold Widescreens, Tablets, and 2-in-1 HarmonyOS devices** over LAN, Tailscale, or optional T3 Connect relay.

---

## 📸 Multi-Form-Factor Screenshots

> Captured directly on official DevEco Studio **HarmonyOS 7.0 (API 26)** emulators connected to a local privacy-safe demo T3 host.

### 1. Phone · Mate 90 Pro (`1280 × 2832`)

<table>
  <tr>
    <td align="center" width="33%">
      <img src="assets/screenshots/phone/01_threads_dark.jpeg" alt="Phone dark thread list" width="100%" /><br />
      <sub><b>Obsidian Dark · Project Thread Groups</b></sub>
    </td>
    <td align="center" width="33%">
      <img src="assets/screenshots/phone/02_thread_chat.jpeg" alt="Phone chat view with Liquid Glass composer" width="100%" /><br />
      <sub><b>Agent Chat · Markdown, Code & Liquid Glass</b></sub>
    </td>
    <td align="center" width="33%">
      <img src="assets/screenshots/phone/03_new_thread.jpeg" alt="New Agent Thread sheet with 4-tier Permissions" width="100%" /><br />
      <sub><b>New Agent Thread · 4-Tier Permissions</b></sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="33%">
      <img src="assets/screenshots/phone/04_model_permissions.jpeg" alt="Model picker and reasoning effort" width="100%" /><br />
      <sub><b>Cross-Provider Models & 7-Level Effort</b></sub>
    </td>
    <td align="center" width="33%">
      <img src="assets/screenshots/phone/06_threads_light.jpeg" alt="Phone porcelain light theme" width="100%" /><br />
      <sub><b>Porcelain Light Mode</b></sub>
    </td>
    <td align="center" width="33%">
      <img src="assets/screenshots/phone/05_settings_dark.jpeg" alt="Settings, notifications and privacy center" width="100%" /><br />
      <sub><b>Settings · Notifications, Keep-Alive & Privacy</b></sub>
    </td>
  </tr>
</table>

### 2. Foldable · Mate X8 (`2340 × 2424` Unfolded)

<table>
  <tr>
    <td align="center" width="33%">
      <img src="assets/screenshots/foldable/01_foldable_split_dark.jpeg" alt="Foldable dark split workspace" width="100%" /><br />
      <sub><b>Unfolded Split Workspace (Dark)</b></sub>
    </td>
    <td align="center" width="33%">
      <img src="assets/screenshots/foldable/02_foldable_split_light.jpeg" alt="Foldable light split workspace" width="100%" /><br />
      <sub><b>Unfolded Split Workspace (Light · Liquid Glass)</b></sub>
    </td>
    <td align="center" width="33%">
      <img src="assets/screenshots/foldable/03_foldable_settings_dark.jpeg" alt="Foldable settings view" width="100%" /><br />
      <sub><b>Settings, Archived Threads & Diagnostics</b></sub>
    </td>
  </tr>
</table>

### 3. 10.2" TripleFold Widescreen · Mate XT (`3184 × 2232`)

<table>
  <tr>
    <td align="center" width="33%">
      <img src="assets/screenshots/triplefold/01_triplefold_split_dark.jpeg" alt="10.2 inch TripleFold dark workspace" width="100%" /><br />
      <sub><b>10.2" 3K Widescreen Workspace (Dark)</b></sub>
    </td>
    <td align="center" width="33%">
      <img src="assets/screenshots/triplefold/02_triplefold_split_light.jpeg" alt="10.2 inch TripleFold light workspace" width="100%" /><br />
      <sub><b>10.2" 3K Widescreen Workspace (Light)</b></sub>
    </td>
    <td align="center" width="33%">
      <img src="assets/screenshots/triplefold/03_triplefold_settings_dark.jpeg" alt="10.2 inch TripleFold settings view" width="100%" /><br />
      <sub><b>System Settings & Redacted Diagnostics</b></sub>
    </td>
  </tr>
</table>

---

## 🚀 Key Features

- **Full T3 Code Protocol v2 & DPoP Security**: QR / `molly-t3://pair` deep-link pairing, LAN auto-discovery, Tailscale direct routing, optional T3 Connect relay (WebView + browser OAuth), and hardware-backed RFC 9449 DPoP P-256 request proofs.
- **Official 4-Tier Permissions & 7-Level Reasoning Effort**: Syncs desktop T3 Code modes verbatim (`Supervised`, `Auto-accept edits`, `Auto`, `Full access`) plus cross-provider reasoning effort (`none` through `max`) with real-time WebSocket bidirectional state updates.
- **Complete Project & Thread Launcher**: Create blank Git repositories, browse remote host directories (macOS, Linux & Windows path-safe), clone Git repos with live progress/cancel/retry, or launch temporary sandbox & Worktree sessions.
- **Native HarmonyOS Liquid Glass UI**: Uses `uiMaterial.ImmersiveMaterial` on API 26 (HarmonyOS 6/7) with GPU-composited refraction and touch light effects; gracefully falls back to frosted glass on API 12–25 and respects `prefers-reduced-motion`.
- **Cross-Thread Notifications & Background Keep-Alive**: Native `@kit.NotificationKit` alerts + clickable in-app banners when any background thread requires user input, approval, or finishes a run, backed by `DATA_TRANSFER` continuous task keep-alive.
- **Local-First & Zero Tracking**: No analytics, ads, or crash-reporting SDKs. Built-in first-launch privacy consent gate with one-tap withdrawal in Settings and full [Privacy Policy](docs/privacy-policy.html).

---

## 🛠️ Build from Source

```bash
git clone https://github.com/crossly/molly-t3code.git
cd molly-t3code
ohpm install

# Run static anti-regression invariant suite (14 checks)
node scripts/verify_gallery_invariants.mjs

# Build HAP (configure local signing in DevEco Studio for device deployment)
hvigorw assembleHap --mode module -p product=default --no-daemon
```

See [CONTRIBUTING.md](CONTRIBUTING.md), [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md), and [docs/APPGALLERY_GUIDE.md](docs/APPGALLERY_GUIDE.md) for detailed architecture and AppGallery publishing guidelines.

---

## 📄 License

Released under the [MIT License](LICENSE).
