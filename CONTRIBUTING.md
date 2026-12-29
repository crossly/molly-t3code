# Contributing to Molly T3Code（茉莉 T3Code）

Thank you for your interest in contributing to **Molly T3Code**!

## Development Prerequisites

- **DevEco Studio** (HarmonyOS SDK API 12–26 / HarmonyOS NEXT ~ 7.0)
- **Node.js 20+** (for anti-regression verification scripts)
- Optional: a running **T3 Code** desktop/server host on your LAN or Tailscale network

## Local Build & Verification

```bash
# 1. Run static anti-regression checks (18/18 invariants must pass)
node scripts/verify_gallery_invariants.mjs

# 2. Bump CalVer version (YYYY.0M.0D.MICRO) before cutting a release
node scripts/bump_calver.mjs --dry-run
node scripts/bump_calver.mjs

# 3. Build unsigned HAP via Hvigor
hvigorw assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
```

> **Signing Notice**: Never commit personal `.p12`, `.cer`, `.p7b`, `.csr`, or passwords into `build-profile.json5`. Configure signing locally in DevEco Studio or keep local signing files in `.sign/` (ignored by `.gitignore`).

## Engineering & ArkUI V2 Guardrails

1. **ArkTS Strict Mode**: Avoid `any`/`unknown`, untyped object literals, and dynamic indexed property access. Always use `@ObservedV2`, `@Trace`, `@Local`, `@Param`, `@Event`, and `@Computed` for reactive state.
2. **Zero Hit-Test Traps**:
   - Never place a full-screen `Column() { ...; Blank(); ... }` overlay above interactive content (`Blank()` swallows touches even inside `HitTestMode.None`).
   - Never set `.hitTestBehavior(HitTestMode.Block)` on modal wrapper `Column` containers in `Index.ets` (in ArkUI, `Block` prevents descendant nodes from receiving touches).
   - Always add `.align(Alignment.Start)` to horizontal `Scroll()` containers.
3. **API 12–26 Graceful Degradation**: Guard API 15+ / 20+ / 26+ APIs (such as `uiMaterial.ImmersiveMaterial`, `motion` holding-hand detection, `continuousTaskCancel`) with `deviceInfo.sdkApiVersion` / `canIUse` checks and clean fallbacks.
4. **Respect Accessibility & Privacy**:
   - Honor `store.settings.reduceMotion` across animations and liquid glass transitions.
   - Never initiate network calls, LAN scans, sensors, or background tasks before `store.privacyAccepted === true`.
   - Never log raw tokens, JWTs, or OAuth nonces; always route diagnostics through `T3AppStore.addDiagnostic()`.

## Pull Request Checklist

- [ ] `node scripts/verify_gallery_invariants.mjs` passes all checks
- [ ] `hvigorw assembleHap` succeeds with 0 errors and 0 new warnings
- [ ] Tested on dark & light themes and across narrow/wide layouts
- [ ] No secrets, personal emails, private IPs, or keystore credentials committed
