import { pasteboard } from '@kit.BasicServicesKit';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import { I18n } from '../common/I18n';
import { MotionTokens } from '../common/MotionTokens';
import { ThemeTokens } from '../common/ThemeTokens';
import {
  ConnectionMethod,
  EnvironmentProfile,
  EnvironmentRoute,
  PrRoutingMode,
  RouteKind,
  ServerProviderInfo
} from '../model/T3Models';
import { DiscoveredLanHost } from '../protocol/LanDiscovery';
import { PairingParser } from '../protocol/PairingParser';
import { T3AppStore } from '../store/T3AppStore';
import { WindowInsets } from './WindowInsets';

/**
 * Redesigned Molly T3 / T3 Code Editorial Environments & Local-First Connection Sheet:
 * - Strictly aligned with T3 Code's monochrome editorial canvas (#FAFAFA / #000000 sheet, #FFFFFF / #111111 inset cards)
 * - Native bottom sheet on phone (drag handle + safe bottom inset) and centered modal on tablet/foldable/2in1
 * - Clear Local-First routing badges (LAN direct preferred, T3 Connect shown clearly as fallback)
 * - Auto-infers LAN / Tailscale / T3 Connect directly from URL (zero redundant manual protocol chips!)
 * - Collapsible manual pairing drawer keeps the default view clean, focused, and clutter-free
 */
@ComponentV2
export struct ConnectionsSheet {
  @Param store: T3AppStore = T3AppStore.instance();
  @Param insets: WindowInsets = WindowInsets.connect();

  @Local detailEnvId: string = '';
  @Local confirmRemoveEnvId: string = '';
  @Local editingRoutes: boolean = false;
  @Local showAddRouteRow: boolean = false;
  @Local newRouteInput: string = '';

  @Local manualFormExpanded: boolean = false;
  @Local hostInput: string = '';
  @Local codeInput: string = '';
  @Local labelInput: string = '';

  aboutToAppear(): void {
    this.store.setConnectionsSheetBackHandler(() => {
      if (this.detailEnvId.length > 0) {
        MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
          this.detailEnvId = '';
          this.editingRoutes = false;
          this.showAddRouteRow = false;
        });
        return true;
      }
      return false;
    });
    this.consumePendingPairingPrefill();
    if (this.store.discoveredLanHosts.length === 0) {
      this.store.scanLanHosts(true);
    }
    // Only auto-expand manual input when there is a prefilled link/host or zero saved hosts
    if (this.hostInput.length > 0 || (this.store.environments.length === 0 && this.store.discoveredLanHosts.length === 0)) {
      this.manualFormExpanded = true;
    }
  }

  aboutToDisappear(): void {
    this.store.setConnectionsSheetBackHandler(null);
  }

  @Monitor('store.pendingDeepLinkPairingUrl', 'store.pendingPairHostPrefill')
  onPendingPrefillChanged(): void {
    this.consumePendingPairingPrefill();
  }

  private consumePendingPairingPrefill(): void {
    if (this.store.pendingDeepLinkPairingUrl.length > 0) {
      const parsed = PairingParser.parsePairingUrl(this.store.pendingDeepLinkPairingUrl);
      this.hostInput = parsed.host;
      this.codeInput = parsed.code;
      this.store.pairingError = '';
      this.store.pendingDeepLinkPairingUrl = '';
      this.manualFormExpanded = true;
    } else if (this.store.pendingPairHostPrefill.length > 0) {
      this.hostInput = this.store.pendingPairHostPrefill;
      this.labelInput = this.store.pendingPairLabelPrefill;
      this.store.pendingPairHostPrefill = '';
      this.store.pendingPairLabelPrefill = '';
      this.manualFormExpanded = true;
    }
  }

  private isWideLayout(): boolean {
    return this.insets.widthVp >= 680;
  }

  /**
   * Auto-infer connection method from URL (UX Rule #1: never ask users to pick what the system can infer!)
   */
  private inferConnectionMethod(rawUrl: string): ConnectionMethod {
    const lower = rawUrl.trim().toLowerCase();
    if (
      lower.indexOf('.t3.codes') >= 0 ||
      lower.indexOf('t3connect') >= 0 ||
      lower.indexOf('relay.') >= 0
    ) {
      return 'relay';
    }
    if (lower.indexOf('.ts.net') >= 0 || /100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\./.test(lower)) {
      return 'tailscale';
    }
    return 'lan';
  }

  private inferRouteKind(rawUrl: string): RouteKind {
    const m = this.inferConnectionMethod(rawUrl);
    if (m === 'relay') return 'relay';
    if (m === 'tailscale') return 'tailscale';
    return 'lan';
  }

  private inferredMethodHint(rawUrl: string): string {
    const trimmed = rawUrl.trim();
    if (trimmed.length === 0) {
      return '';
    }
    const m = this.inferConnectionMethod(trimmed);
    if (m === 'relay') return I18n.text('自动识别：T3 Connect 中继', 'Auto-detected: T3 Connect');
    if (m === 'tailscale') return I18n.text('自动识别：Tailscale 直连', 'Auto-detected: Tailscale');
    return I18n.text('自动识别：局域网本地直连', 'Auto-detected: Local LAN');
  }

  private formatCompactHost(url: string): string {
    return url.replace(/^https?:\/\//i, '').replace(/\/$/, '');
  }

  private isRelayHostUrl(url: string): boolean {
    return this.inferConnectionMethod(url) === 'relay';
  }

  private openEnvironmentDetail(envId: string): void {
    MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
      this.detailEnvId = envId;
      this.editingRoutes = false;
      this.showAddRouteRow = false;
    });
    this.store.probeAllRoutesForEnvironment(envId, false, true);
  }

  private detailEnv(): EnvironmentProfile | null {
    if (this.detailEnvId.length === 0) {
      return null;
    }
    return this.store.findEnvironment(this.detailEnvId);
  }

  private routeKindLabel(k: RouteKind): string {
    if (k === 'lan') return I18n.text('本地局域网', 'Local LAN');
    if (k === 'tailscale') return 'Tailscale';
    if (k === 'relay') return I18n.text('T3 Connect（回退）', 'T3 Connect (Fallback)');
    return I18n.text('自定义直连', 'Direct');
  }

  private envRouteBadgeText(env: EnvironmentProfile): string {
    if (!env.enabled) {
      return I18n.text('已停用', 'Off');
    }
    if (env.status === 'connecting') {
      return I18n.text('连接中…', 'Connecting…');
    }
    if (env.status === 'reconnecting') {
      return I18n.text('重连中…', 'Reconnecting…');
    }
    if (env.status !== 'connected') {
      return I18n.text('离线', 'Offline');
    }
    const isRelay = env.connectionMethod === 'relay' || this.isRelayHostUrl(env.hostUrl);
    if (isRelay) {
      return env.lastLatencyMs > 0
        ? `T3 Connect · ${env.lastLatencyMs}ms`
        : 'T3 Connect';
    }
    const kind = env.connectionMethod === 'tailscale' ? 'Tailscale' : I18n.text('本地直连', 'LAN');
    return env.lastLatencyMs > 0 ? `${kind} · ${env.lastLatencyMs}ms` : kind;
  }

  private envStatusColor(env: EnvironmentProfile): string {
    if (!env.enabled) return ThemeTokens.textTertiary(this.store.isDark);
    if (env.status === 'connected') {
      const isRelay = env.connectionMethod === 'relay' || this.isRelayHostUrl(env.hostUrl);
      return isRelay
        ? ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
        : ThemeTokens.successText(this.store.isDark);
    }
    if (env.status === 'connecting' || env.status === 'reconnecting') {
      return ThemeTokens.warningText(this.store.isDark);
    }
    return ThemeTokens.textTertiary(this.store.isDark);
  }

  private envBadgeBg(env: EnvironmentProfile): string {
    if (!env.enabled) return ThemeTokens.groupedCardBg(this.store.isDark);
    if (env.status === 'connected') {
      const isRelay = env.connectionMethod === 'relay' || this.isRelayHostUrl(env.hostUrl);
      return isRelay
        ? ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent)
        : ThemeTokens.successBg(this.store.isDark);
    }
    if (env.status === 'connecting' || env.status === 'reconnecting') {
      return ThemeTokens.warningBg(this.store.isDark);
    }
    return ThemeTokens.groupedCardBg(this.store.isDark);
  }

  private routeProbeBadgeText(route: EnvironmentRoute): string {
    if (route.probeState === 'probing') return I18n.text('探测中…', 'Probing…');
    if (route.probeState === 'reachable') {
      return route.latencyMs > 0 ? `${route.latencyMs}ms` : I18n.text('可用', 'Ready');
    }
    if (route.probeState === 'unreachable') return I18n.text('不可达', 'Offline');
    return '';
  }

  private isHostAlreadySaved(host: DiscoveredLanHost): boolean {
    const norm = PairingParser.normalizeHostUrl(host.httpBaseUrl);
    for (let i = 0; i < this.store.environments.length; i++) {
      const env = this.store.environments[i];
      if (PairingParser.normalizeHostUrl(env.hostUrl) === norm) {
        return true;
      }
      if (host.environmentId.length > 0 && env.relayEnvironmentId === host.environmentId) {
        return true;
      }
      for (let r = 0; r < env.routes.length; r++) {
        if (PairingParser.normalizeHostUrl(env.routes[r].url) === norm) {
          return true;
        }
      }
    }
    return false;
  }

  private async scanPairingQr(): Promise<void> {
    let supported = false;
    try {
      supported = canIUse('SystemCapability.Multimedia.Scan.ScanBarcode');
    } catch (_e) {
      supported = false;
    }
    if (!supported) {
      this.manualFormExpanded = true;
      this.store.showToast(
        I18n.text('当前设备不支持扫码，请粘贴配对链接或手动输入', 'QR scanner unavailable — paste or enter URL below'),
        true
      );
      return;
    }
    const ctx = this.store.getAbilityContext();
    if (ctx === null) {
      return;
    }
    try {
      const options: scanBarcode.ScanOptions = {
        scanTypes: [scanCore.ScanType.QR_CODE],
        enableMultiMode: false,
        enableAlbum: true
      };
      const result = await scanBarcode.startScanForResult(ctx, options);
      const raw = (result?.originalValue ?? '').trim();
      if (raw.length === 0) {
        return;
      }
      const parsed = PairingParser.parsePairingUrl(raw);
      if (parsed.host.length === 0) {
        this.store.showToast(I18n.text('二维码不是有效的 T3 配对地址', 'Invalid T3 pairing QR code'), true);
        return;
      }
      this.hostInput = parsed.host;
      if (parsed.code.length > 0) {
        this.codeInput = parsed.code;
      }
      this.manualFormExpanded = true;
      const inferred = this.inferConnectionMethod(this.hostInput);
      this.store.showToast(I18n.text('已扫码识别主机，正在连接…', 'QR scanned — connecting…'));
      await this.store.pairAndAddEnvironment(this.hostInput, this.codeInput, this.labelInput, inferred);
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      if (msg.indexOf('cancel') < 0 && msg.indexOf('1000500002') < 0) {
        this.store.addDiagnostic('warn', 'scan', `QR scan: ${msg}`);
      }
    }
  }

  private applyPastedPairingText(text: string, hasNonTextRecords: boolean = false): void {
    const trimmed = (text || '').trim();
    if (trimmed.length === 0) {
      if (hasNonTextRecords) {
        this.manualFormExpanded = true;
        this.store.showToast(I18n.text('剪贴板中无文本配对信息', 'No text pairing info in clipboard'));
      } else {
        this.store.showToast(I18n.text('剪贴板为空', 'Clipboard is empty'));
      }
      return;
    }

    // Pure one-time pairing code / token (e.g. "8F3K9A"): fill codeInput without clobbering a pre-filled LAN host
    const lower = trimmed.toLowerCase();
    if (
      lower !== 'localhost' &&
      trimmed.indexOf('://') < 0 &&
      trimmed.indexOf('.') < 0 &&
      trimmed.indexOf(':') < 0 &&
      trimmed.indexOf('/') < 0 &&
      /^[A-Za-z0-9_-]{4,128}$/.test(trimmed)
    ) {
      this.codeInput = trimmed;
      this.manualFormExpanded = true;
      this.store.showToast(I18n.text('已填入剪贴板中的配对码', 'Filled pairing code from clipboard'));
      return;
    }

    let candidate = trimmed;
    if (/\s/.test(candidate)) {
      const embedded = candidate.match(/(?:https?|t3code|t3code-dev|t3code-preview|molly-t3):\/\/[^\s"'<>]+/i);
      if (embedded && embedded[0]) {
        candidate = embedded[0];
      } else {
        this.manualFormExpanded = true;
        this.store.showToast(I18n.text('剪贴板内容不是有效的配对地址', 'Clipboard text is not a valid pairing address'), true);
        return;
      }
    }

    const parsed = PairingParser.parsePairingUrl(candidate);
    const hostBody = parsed.host.replace(/^https?:\/\//i, '').split('/')[0];
    const looksLikeHost =
      hostBody.length > 0 &&
      (hostBody.toLowerCase() === 'localhost' ||
        hostBody.toLowerCase().startsWith('localhost:') ||
        hostBody.indexOf('.') >= 0 ||
        hostBody.indexOf(':') >= 0);

    if (!looksLikeHost && parsed.code.length === 0) {
      this.manualFormExpanded = true;
      this.store.showToast(I18n.text('剪贴板内容不是有效的配对地址', 'Clipboard text is not a valid pairing address'), true);
      return;
    }

    if (looksLikeHost) {
      this.hostInput = parsed.host;
    }
    if (parsed.code.length > 0) {
      this.codeInput = parsed.code;
    }
    this.manualFormExpanded = true;
    this.store.showToast(I18n.text('已解析剪贴板中的配对信息', 'Parsed pairing link from clipboard'));
  }

  @Builder
  private sectionLabel(title: string) {
    Text(title)
      .fontSize(12)
      .fontWeight(600)
      .fontColor(ThemeTokens.textTertiary(this.store.isDark))
      .padding({ left: 6, right: 6 })
      .width('100%')
  }

  @Builder
  private prRoutingRadioRow(env: EnvironmentProfile, mode: PrRoutingMode, title: string, subtitle: string) {
    Row({ space: 12 }) {
      Column({ space: 2 }) {
        Text(title)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(ThemeTokens.textPrimary(this.store.isDark))
        Text(subtitle)
          .fontSize(11.5)
          .fontColor(ThemeTokens.textSecondary(this.store.isDark))
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Row() {
        if (env.prRouting === mode) {
          Row()
            .width(9)
            .height(9)
            .borderRadius(99)
            .backgroundColor(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
        }
      }
      .width(19)
      .height(19)
      .borderRadius(99)
      .justifyContent(FlexAlign.Center)
      .border({
        width: env.prRouting === mode ? 1.8 : 1.3,
        color: env.prRouting === mode
          ? ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent)
          : ThemeTokens.textTertiary(this.store.isDark)
      })
    }
    .width('100%')
    .padding({ top: 10, bottom: 10 })
    .onClick(() => {
      this.store.setEnvironmentPrRouting(env.id, mode);
    })
  }

  @Builder
  private environmentDetailView(env: EnvironmentProfile) {
    Column({ space: 12 }) {
      // Clean Editorial Push Header
      Row({ space: 8 }) {
        Row({ space: 3 }) {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(16)
            .fontColor([ThemeTokens.textPrimary(this.store.isDark)])
          Text(I18n.text('主机', 'Hosts'))
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
        }
        .height(32)
        .padding({ left: 4, right: 8 })
        .borderRadius(99)
        .onClick(() => {
          MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
            this.detailEnvId = '';
            this.editingRoutes = false;
            this.showAddRouteRow = false;
          });
        })

        Text(env.label)
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(ThemeTokens.textPrimary(this.store.isDark))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .textAlign(TextAlign.Center)
          .layoutWeight(1)

        Row() {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(14)
            .fontColor([ThemeTokens.textSecondary(this.store.isDark)])
        }
        .width(30)
        .height(30)
        .borderRadius(99)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
        .onClick(() => {
          this.store.showConnectionsSheet = false;
        })
      }
      .width('100%')

      Scroll() {
        Column({ space: 16 }) {
          // 1. Connection Status Card
          Column({ space: 6 }) {
            this.sectionLabel(I18n.text('连接状态', 'CONNECTION'))
            Row({ space: 12 }) {
              Column({ space: 4 }) {
                Row({ space: 6 }) {
                  Row()
                    .width(8)
                    .height(8)
                    .borderRadius(99)
                    .backgroundColor(this.envStatusColor(env))
                  Text(this.envRouteBadgeText(env))
                    .fontSize(13.5)
                    .fontWeight(600)
                    .fontColor(this.envStatusColor(env))
                  if (env.status === 'connected' && env.tokenType.length > 0) {
                    Text(env.tokenType)
                      .fontSize(10.5)
                      .fontFamily('monospace')
                      .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                      .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
                      .borderRadius(5)
                      .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
                  }
                }
                Text(this.formatCompactHost(env.hostUrl))
                  .fontSize(12)
                  .fontFamily('monospace')
                  .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Toggle({ type: ToggleType.Switch, isOn: env.enabled })
                .selectedColor(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
                .onChange((isOn: boolean) => {
                  this.store.toggleEnvironmentEnabled(env.id, isOn);
                })
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 12 })
            .borderRadius(16)
            .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
            .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
          }
          .width('100%')

          // 2. Routes Card (Strict Local-First Policy)
          Column({ space: 6 }) {
            Row({ space: 8 }) {
              Text(I18n.text('连接路由 · 本地优先', 'ROUTES · LOCAL FIRST'))
                .fontSize(12)
                .fontWeight(600)
                .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                .layoutWeight(1)

              Row({ space: 4 }) {
                if (this.store.isProbingRoutes) {
                  LoadingProgress()
                    .width(11)
                    .height(11)
                    .color(ThemeTokens.textSecondary(this.store.isDark))
                } else {
                  SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                    .fontSize(11.5)
                    .fontColor([ThemeTokens.textSecondary(this.store.isDark)])
                }
                Text(this.store.isProbingRoutes ? I18n.text('探测中', 'Probing') : I18n.text('测速', 'Probe'))
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(ThemeTokens.textSecondary(this.store.isDark))
              }
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(99)
              .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
              .onClick(() => {
                this.store.probeAllRoutesForEnvironment(env.id, true, true);
              })

              Text(this.editingRoutes ? I18n.text('完成', 'Done') : I18n.text('管理', 'Edit'))
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
                .padding({ left: 4, right: 4 })
                .onClick(() => {
                  this.editingRoutes = !this.editingRoutes;
                })
            }
            .width('100%')
            .padding({ left: 6, right: 4 })

            Column({ space: 0 }) {
              ForEach(env.routes, (route: EnvironmentRoute, idx: number) => {
                Column() {
                  if (idx > 0) {
                    Divider()
                      .strokeWidth(0.5)
                      .color(ThemeTokens.borderSubtle(this.store.isDark))
                      .margin({ left: 46 })
                  }
                  Row({ space: 10 }) {
                    Row() {
                      SymbolGlyph(route.kind === 'relay' ? $r('sys.symbol.cloud') : $r('sys.symbol.wifi'))
                        .fontSize(15)
                        .fontColor([
                          route.inUse
                            ? (route.kind === 'relay'
                                ? ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
                                : ThemeTokens.successText(this.store.isDark))
                            : ThemeTokens.textSecondary(this.store.isDark)
                        ])
                    }
                    .width(30)
                    .height(30)
                    .borderRadius(8)
                    .justifyContent(FlexAlign.Center)
                    .backgroundColor(
                      route.inUse
                        ? (route.kind === 'relay'
                            ? ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent)
                            : ThemeTokens.successBg(this.store.isDark))
                        : ThemeTokens.groupedCardBg(this.store.isDark)
                    )

                    Column({ space: 2 }) {
                      Row({ space: 6 }) {
                        Text(this.routeKindLabel(route.kind))
                          .fontSize(13.5)
                          .fontWeight(600)
                          .fontColor(
                            route.probeState === 'unreachable'
                              ? ThemeTokens.textTertiary(this.store.isDark)
                              : ThemeTokens.textPrimary(this.store.isDark)
                          )
                        if (route.inUse) {
                          Text(
                            route.latencyMs > 0
                              ? I18n.text(`当前 · ${route.latencyMs}ms`, `Active · ${route.latencyMs}ms`)
                              : I18n.text('当前', 'Active')
                          )
                            .fontSize(10.5)
                            .fontWeight(600)
                            .fontColor(
                              route.kind === 'relay'
                                ? ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
                                : ThemeTokens.successText(this.store.isDark)
                            )
                            .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
                            .borderRadius(99)
                            .backgroundColor(
                              route.kind === 'relay'
                                ? ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent)
                                : ThemeTokens.successBg(this.store.isDark)
                            )
                        } else if (this.routeProbeBadgeText(route).length > 0) {
                          Text(this.routeProbeBadgeText(route))
                            .fontSize(10.5)
                            .fontFamily('monospace')
                            .fontColor(
                              route.probeState === 'reachable'
                                ? ThemeTokens.successText(this.store.isDark)
                                : ThemeTokens.textTertiary(this.store.isDark)
                            )
                        }
                      }
                      Text(this.formatCompactHost(route.url))
                        .fontSize(11.5)
                        .fontFamily('monospace')
                        .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)

                    if (this.editingRoutes && env.routes.length > 1) {
                      SymbolGlyph($r('sys.symbol.trash'))
                        .fontSize(15)
                        .fontColor([ThemeTokens.dangerText(this.store.isDark)])
                        .padding(6)
                        .hitTestBehavior(HitTestMode.Block)
                        .onClick(() => {
                          this.store.removeEnvironmentRoute(env.id, route.url);
                        })
                    } else if (this.store.switchingRouteUrl === PairingParser.normalizeHostUrl(route.url)) {
                      LoadingProgress()
                        .width(15)
                        .height(15)
                        .color(ThemeTokens.textSecondary(this.store.isDark))
                    } else if (route.inUse) {
                      SymbolGlyph($r('sys.symbol.checkmark'))
                        .fontSize(14)
                        .fontColor([ThemeTokens.successText(this.store.isDark)])
                    } else {
                      Text(I18n.text('切换', 'Use'))
                        .fontSize(12)
                        .fontWeight(600)
                        .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                        .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                        .borderRadius(99)
                        .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
                        .hitTestBehavior(HitTestMode.Block)
                        .onClick(() => {
                          this.store.switchEnvironmentRoute(env.id, route.url, false, true);
                        })
                    }
                  }
                  .width('100%')
                  .padding({ left: 12, right: 12, top: 10, bottom: 10 })
                  .onClick(() => {
                    if (!this.editingRoutes && !route.inUse) {
                      this.store.switchEnvironmentRoute(env.id, route.url, false, true);
                    }
                  })
                }
              }, (route: EnvironmentRoute) => `${route.url}_${route.inUse}_${route.probeState}_${route.latencyMs}_${this.editingRoutes}_${this.store.switchingRouteUrl}`)

              Divider()
                .strokeWidth(0.5)
                .color(ThemeTokens.borderSubtle(this.store.isDark))

              if (this.showAddRouteRow) {
                Column({ space: 8 }) {
                  TextInput({
                    text: this.newRouteInput,
                    placeholder: '192.168.1.100:3773'
                  })
                    .height(38)
                    .fontSize(13)
                    .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                    .placeholderColor(ThemeTokens.placeholderColor(this.store.isDark))
                    .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
                    .borderRadius(10)
                    .onChange((val: string) => {
                      this.newRouteInput = val;
                    })
                  Row({ space: 8 }) {
                    Button(I18n.text('取消', 'Cancel'))
                      .layoutWeight(1)
                      .height(34)
                      .fontSize(12.5)
                      .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                      .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
                      .borderRadius(10)
                      .onClick(() => {
                        this.showAddRouteRow = false;
                      })
                    Button(I18n.text('添加并探测', 'Add Route'))
                      .layoutWeight(1)
                      .height(34)
                      .fontSize(12.5)
                      .fontWeight(600)
                      .fontColor(ThemeTokens.prominentActionFg(this.store.isDark))
                      .backgroundColor(ThemeTokens.prominentActionBg(this.store.isDark))
                      .borderRadius(10)
                      .onClick(() => {
                        const kind = this.inferRouteKind(this.newRouteInput);
                        this.store.addEnvironmentRoute(env.id, this.newRouteInput, kind).then((ok: boolean) => {
                          if (ok) {
                            this.newRouteInput = '';
                            this.showAddRouteRow = false;
                          }
                        });
                      })
                  }
                  .width('100%')
                }
                .width('100%')
                .padding(12)
              } else {
                Row({ space: 8 }) {
                  SymbolGlyph($r('sys.symbol.plus'))
                    .fontSize(14)
                    .fontColor([ThemeTokens.textSecondary(this.store.isDark)])
                  Text(I18n.text('添加本地或 Tailscale 路由', 'Add local or Tailscale route'))
                    .fontSize(13.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 11, bottom: 11 })
                .onClick(() => {
                  this.showAddRouteRow = true;
                })
              }
            }
            .width('100%')
            .borderRadius(16)
            .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
            .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
          }
          .width('100%')

          // 3. Server & Providers Card
          Column({ space: 6 }) {
            Row() {
              Text(I18n.text('服务端与 Providers', 'SERVER & PROVIDERS'))
                .fontSize(12)
                .fontWeight(600)
                .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                .layoutWeight(1)
              Text(I18n.text('刷新', 'Refresh'))
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
                .onClick(() => {
                  this.store.refreshEnvironmentProviders(env.id);
                })
            }
            .width('100%')
            .padding({ left: 6, right: 6 })

            Column({ space: 0 }) {
              Row() {
                Text('T3 Code')
                  .fontSize(13.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                Blank()
                Text(
                  env.serverVersion.length > 0
                    ? `v${env.serverVersion}${env.osName.length > 0 ? ' · ' + env.osName : ''}`
                    : 'Protocol v2'
                )
                  .fontSize(12)
                  .fontFamily('monospace')
                  .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .constraintSize({ maxWidth: 210 })
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 11, bottom: 11 })

              ForEach(env.providers, (prov: ServerProviderInfo) => {
                Column() {
                  Divider()
                    .strokeWidth(0.5)
                    .color(ThemeTokens.borderSubtle(this.store.isDark))
                  Row({ space: 10 }) {
                    Column({ space: 2 }) {
                      Text(prov.label)
                        .fontSize(13.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                      Text(prov.statusText)
                        .fontSize(11.5)
                        .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)

                    if (prov.version.length > 0) {
                      Text(prov.version)
                        .fontSize(11.5)
                        .fontFamily('monospace')
                        .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                    }
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 10, bottom: 10 })
                }
              }, (prov: ServerProviderInfo) => prov.id)
            }
            .width('100%')
            .borderRadius(16)
            .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
            .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
          }
          .width('100%')

          // 4. Pull Request Routing
          Column({ space: 6 }) {
            this.sectionLabel(I18n.text('PULL REQUEST 跨机路由', 'PULL REQUEST ROUTING'))
            Column() {
              this.prRoutingRadioRow(
                env,
                'off',
                I18n.text('仅本机', 'This host only'),
                I18n.text('不跨主机共享 PR 数据', 'Keep source control requests on this host.')
              )
              Divider().strokeWidth(0.5).color(ThemeTokens.borderSubtle(this.store.isDark))
              this.prRoutingRadioRow(
                env,
                'read',
                I18n.text('只读共享', 'Read PRs'),
                I18n.text('与其他已启用主机共享 PR 列表', 'Share PR read data across enabled hosts.')
              )
              Divider().strokeWidth(0.5).color(ThemeTokens.borderSubtle(this.store.isDark))
              this.prRoutingRadioRow(
                env,
                'read_and_act',
                I18n.text('读取与操作', 'Read and act'),
                I18n.text('允许跨主机评审与合并', 'Allow cross-host PR reviews and merges.')
              )
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 2, bottom: 2 })
            .borderRadius(16)
            .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
            .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
          }
          .width('100%')

          // 5. Two-Step Destructive Action Confirmation (UX Rule #7: prevent accidental host deletion)
          if (this.confirmRemoveEnvId === env.id) {
            Column({ space: 8 }) {
              Text(
                I18n.text(
                  `确定移除「${env.label}」及其本地会话缓存与配对凭证？`,
                  `Remove "${env.label}", its cached threads, and saved pairing credentials?`
                )
              )
                .fontSize(12.5)
                .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                .textAlign(TextAlign.Center)
                .width('100%')
              Row({ space: 8 }) {
                Button(I18n.text('取消', 'Cancel'))
                  .layoutWeight(1)
                  .height(40)
                  .fontSize(13.5)
                  .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                  .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
                  .borderRadius(12)
                  .onClick(() => {
                    this.confirmRemoveEnvId = '';
                  })
                Button(I18n.text('确认移除', 'Remove'))
                  .layoutWeight(1)
                  .height(40)
                  .fontSize(13.5)
                  .fontWeight(600)
                  .fontColor('#FFFFFF')
                  .backgroundColor(ThemeTokens.dangerText(this.store.isDark))
                  .borderRadius(12)
                  .onClick(() => {
                    this.confirmRemoveEnvId = '';
                    this.store.removeEnvironment(env.id);
                    this.detailEnvId = '';
                  })
              }
              .width('100%')
            }
            .width('100%')
            .padding(12)
            .borderRadius(14)
            .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
            .border({ width: 0.7, color: ThemeTokens.dangerText(this.store.isDark) })
          } else {
            Row() {
              Text(I18n.text('移除此主机', 'Remove Host'))
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(ThemeTokens.dangerText(this.store.isDark))
            }
            .width('100%')
            .height(44)
            .justifyContent(FlexAlign.Center)
            .borderRadius(14)
            .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
            .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
            .onClick(() => {
              this.confirmRemoveEnvId = env.id;
            })
          }
        }
        .width('100%')
        .padding({ bottom: 16 })
      }
      .align(Alignment.TopStart)
      .layoutWeight(1)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .layoutWeight(1)
  }

  build() {
    Column({ space: 12 }) {
      // Subtle top sheet grabber handle on phone bottom-sheet layout
      if (!this.isWideLayout()) {
        Row()
          .width(36)
          .height(4)
          .borderRadius(99)
          .backgroundColor(ThemeTokens.borderColor(this.store.isDark))
          .margin({ top: -4, bottom: -2 })
      }

      if (this.detailEnv() !== null) {
        this.environmentDetailView(this.detailEnv()!)
      } else {
        // Minimal Editorial Header
        Row({ space: 10 }) {
          Column({ space: 2 }) {
            Text(I18n.text('主机与连接', 'Environments'))
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor(ThemeTokens.textPrimary(this.store.isDark))
            Text(
              this.store.localDeviceIp.length > 0
                ? I18n.text(`Wi-Fi ${this.store.localDeviceIp} · 优先本地局域网直连`, `Wi-Fi ${this.store.localDeviceIp} · Local LAN first`)
                : I18n.text('优先本地局域网直连，T3 Connect 自动回退', 'Local LAN first · T3 Connect fallback')
            )
              .fontSize(11.5)
              .fontColor(ThemeTokens.textSecondary(this.store.isDark))
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Row() {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(14)
              .fontColor([ThemeTokens.textSecondary(this.store.isDark)])
          }
          .width(30)
          .height(30)
          .borderRadius(99)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
          .onClick(() => {
            this.store.showConnectionsSheet = false;
          })
        }
        .width('100%')

        Scroll() {
          Column({ space: 16 }) {
            // 1. Saved Environments (Grouped Inset List)
            if (this.store.environments.length > 0) {
              Column({ space: 6 }) {
                this.sectionLabel(I18n.text('我的主机', 'MY HOSTS'))

                Column({ space: 0 }) {
                  ForEach(this.store.environments, (env: EnvironmentProfile, idx: number) => {
                    Column() {
                      if (idx > 0) {
                        Divider()
                          .strokeWidth(0.5)
                          .color(ThemeTokens.borderSubtle(this.store.isDark))
                          .margin({ left: 56 })
                      }
                      Row({ space: 11 }) {
                        // Crisp Device Icon Badge with live status dot
                        Stack({ alignContent: Alignment.BottomEnd }) {
                          Row() {
                            SymbolGlyph($r('sys.symbol.pc'))
                              .fontSize(18)
                              .fontColor([
                                this.store.activeEnvironmentId === env.id && env.status === 'connected'
                                  ? ThemeTokens.textPrimary(this.store.isDark)
                                  : ThemeTokens.textSecondary(this.store.isDark)
                              ])
                          }
                          .width(36)
                          .height(36)
                          .borderRadius(10)
                          .justifyContent(FlexAlign.Center)
                          .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))

                          Row()
                            .width(9)
                            .height(9)
                            .borderRadius(99)
                            .backgroundColor(this.envStatusColor(env))
                            .border({ width: 1.5, color: ThemeTokens.cardBg(this.store.isDark) })
                        }
                        .width(36)
                        .height(36)

                        Column({ space: 3 }) {
                          Row({ space: 6 }) {
                            Text(env.label)
                              .fontSize(14.5)
                              .fontWeight(600)
                              .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                              .maxLines(1)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                              .layoutWeight(1)

                            Text(this.envRouteBadgeText(env))
                              .fontSize(10.5)
                              .fontWeight(600)
                              .fontColor(this.envStatusColor(env))
                              .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
                              .borderRadius(99)
                              .backgroundColor(this.envBadgeBg(env))
                              .maxLines(1)
                          }
                          .width('100%')

                          Text(
                            env.routes.length > 1
                              ? `${this.formatCompactHost(env.hostUrl)} · ${env.routes.length} ${I18n.text('条路由', 'routes')}`
                              : this.formatCompactHost(env.hostUrl)
                          )
                            .fontSize(11.5)
                            .fontFamily('monospace')
                            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .width('100%')
                        }
                        .alignItems(HorizontalAlign.Start)
                        .layoutWeight(1)

                        if (this.store.activeEnvironmentId === env.id && env.enabled) {
                          SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
                            .fontSize(16)
                            .fontColor([this.envStatusColor(env)])
                        }

                        SymbolGlyph($r('sys.symbol.chevron_right'))
                          .fontSize(13)
                          .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
                      }
                      .width('100%')
                      .padding({ left: 12, right: 12, top: 11, bottom: 11 })
                      .onClick(() => {
                        if (this.store.activeEnvironmentId !== env.id || !env.enabled) {
                          this.store.switchEnvironment(env.id);
                        } else {
                          this.openEnvironmentDetail(env.id);
                        }
                      })
                    }
                  }, (env: EnvironmentProfile) => `${env.id}_${env.status}_${env.enabled}_${env.hostUrl}_${env.lastLatencyMs}_${this.store.activeEnvironmentId === env.id ? 1 : 0}_${env.routes.length}`)
                }
                .width('100%')
                .borderRadius(16)
                .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
                .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
              }
              .width('100%')
            }

            // 2. Local Network Auto-Discovery (Clean Grouped Inset Card)
            Column({ space: 6 }) {
              Row() {
                Text(I18n.text('局域网发现', 'LOCAL NETWORK'))
                  .fontSize(12)
                  .fontWeight(600)
                  .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                  .layoutWeight(1)

                Row({ space: 4 }) {
                  if (this.store.isScanningLan) {
                    LoadingProgress()
                      .width(11)
                      .height(11)
                      .color(ThemeTokens.textSecondary(this.store.isDark))
                  } else {
                    SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                      .fontSize(11.5)
                      .fontColor([ThemeTokens.textSecondary(this.store.isDark)])
                  }
                  Text(this.store.isScanningLan ? I18n.text('扫描中', 'Scanning') : I18n.text('扫描', 'Scan'))
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                }
                .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                .borderRadius(99)
                .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
                .onClick(() => {
                  this.store.scanLanHosts(false);
                })
              }
              .width('100%')
              .padding({ left: 6, right: 2 })

              if (this.store.discoveredLanHosts.length > 0) {
                Column({ space: 0 }) {
                  ForEach(this.store.discoveredLanHosts, (host: DiscoveredLanHost, idx: number) => {
                    Column() {
                      if (idx > 0) {
                        Divider()
                          .strokeWidth(0.5)
                          .color(ThemeTokens.borderSubtle(this.store.isDark))
                          .margin({ left: 52 })
                      }
                      Row({ space: 10 }) {
                        Row() {
                          SymbolGlyph($r('sys.symbol.wifi'))
                            .fontSize(15)
                            .fontColor([ThemeTokens.successText(this.store.isDark)])
                        }
                        .width(32)
                        .height(32)
                        .borderRadius(9)
                        .justifyContent(FlexAlign.Center)
                        .backgroundColor(ThemeTokens.successBg(this.store.isDark))

                        Column({ space: 2 }) {
                          Text(host.label)
                            .fontSize(14)
                            .fontWeight(600)
                            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                          Text(`${this.formatCompactHost(host.httpBaseUrl)} · ${host.latencyMs}ms`)
                            .fontSize(11.5)
                            .fontFamily('monospace')
                            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                        }
                        .alignItems(HorizontalAlign.Start)
                        .layoutWeight(1)

                        Text(this.isHostAlreadySaved(host) ? I18n.text('切换', 'Switch') : I18n.text('直连', 'Connect'))
                          .fontSize(12)
                          .fontWeight(600)
                          .fontColor(
                            this.isHostAlreadySaved(host)
                              ? ThemeTokens.textPrimary(this.store.isDark)
                              : ThemeTokens.prominentActionFg(this.store.isDark)
                          )
                          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                          .borderRadius(99)
                          .backgroundColor(
                            this.isHostAlreadySaved(host)
                              ? ThemeTokens.groupedCardBg(this.store.isDark)
                              : ThemeTokens.prominentActionBg(this.store.isDark)
                          )
                          .onClick(() => {
                            this.hostInput = host.httpBaseUrl;
                            this.labelInput = host.label;
                            this.manualFormExpanded = true;
                            this.store.openLanPairingForHost(host);
                          })
                      }
                      .width('100%')
                      .padding({ left: 12, right: 12, top: 10, bottom: 10 })
                    }
                  }, (host: DiscoveredLanHost) => `${host.httpBaseUrl}_${host.environmentId}_${this.store.environments.length}`)
                }
                .width('100%')
                .borderRadius(16)
                .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
                .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
              } else {
                Row({ space: 8 }) {
                  if (this.store.isScanningLan) {
                    LoadingProgress()
                      .width(13)
                      .height(13)
                      .color(ThemeTokens.textTertiary(this.store.isDark))
                  } else {
                    SymbolGlyph($r('sys.symbol.wifi'))
                      .fontSize(13.5)
                      .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
                  }
                  Text(
                    this.store.isScanningLan
                      ? I18n.text('正在局域网内搜索 T3 主机 (:3773)…', 'Searching local network for T3 hosts…')
                      : I18n.text('未在当前 Wi-Fi 发现局域网主机，可扫码或手动添加', 'No local hosts found — scan QR or add manually')
                  )
                    .fontSize(12)
                    .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                    .layoutWeight(1)
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 12, bottom: 12 })
                .borderRadius(14)
                .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
                .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
              }
            }
            .width('100%')

            // 3. Add New Host — Unified 3-Action Strip + Collapsible Manual Input Drawer
            Column({ space: 8 }) {
              this.sectionLabel(I18n.text('添加主机', 'ADD HOST'))

              Row({ space: 8 }) {
                // Action 1: Scan QR
                Column({ space: 5 }) {
                  SymbolGlyph($r('sys.symbol.line_viewfinder'))
                    .fontSize(17)
                    .fontColor([ThemeTokens.textPrimary(this.store.isDark)])
                  Text(I18n.text('扫码配对', 'Scan QR'))
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                }
                .layoutWeight(1)
                .height(60)
                .justifyContent(FlexAlign.Center)
                .borderRadius(14)
                .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
                .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
                .onClick(() => {
                  this.scanPairingQr();
                })

                // Action 2: Paste Pairing Link (HarmonyOS Security Component PasteButton — zero READ_PASTEBOARD permission,
                // NO clipping wrapper, explicit ButtonType.Normal + tight padding + vp fontSize so system font scaling
                // and 320vp split/floating windows never trigger TEMPORARY_AUTHORIZATION_FAILED)
                Column() {
                  PasteButton({
                    icon: PasteIconStyle.LINES,
                    text: PasteDescription.PASTE,
                    buttonType: ButtonType.Normal
                  })
                    .width('100%')
                    .height(60)
                    .padding({ left: 8, right: 8, top: 6, bottom: 6 })
                    .layoutDirection(SecurityComponentLayoutDirection.VERTICAL)
                    .textIconSpace(5)
                    .fontSize('12vp')
                    .fontWeight(FontWeight.Medium)
                    .iconSize(16)
                    .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                    .iconColor(ThemeTokens.textPrimary(this.store.isDark))
                    .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
                    .borderRadius(14)
                    .borderWidth(0.6)
                    .borderColor(ThemeTokens.borderSubtle(this.store.isDark))
                    .onClick((_event: ClickEvent, result: PasteButtonOnClickResult) => {
                      if (result !== PasteButtonOnClickResult.SUCCESS) {
                        this.manualFormExpanded = true;
                        this.store.showToast(I18n.text('请在下方输入框中长按粘贴', 'Long-press the input field below to paste'));
                        return;
                      }
                      try {
                        pasteboard.getSystemPasteboard().getData().then((data: pasteboard.PasteData) => {
                          let raw = '';
                          try {
                            raw = data.getPrimaryText() || '';
                          } catch (_e) {}
                          if (raw.trim().length === 0) {
                            try {
                              raw = data.getPrimaryUri() || '';
                            } catch (_e) {}
                          }
                          let recordCount = 0;
                          try {
                            recordCount = data.getRecordCount();
                            if (raw.trim().length === 0 && recordCount > 0) {
                              const rec = data.getRecord(0);
                              if (rec) {
                                raw = rec.toPlainText() || '';
                              }
                            }
                          } catch (_e) {}
                          this.applyPastedPairingText(raw, recordCount > 0);
                        }).catch((_e: Error) => {
                          this.manualFormExpanded = true;
                          this.store.showToast(I18n.text('请在下方输入框中长按粘贴', 'Long-press the input field below to paste'));
                        });
                      } catch (_e) {
                        this.manualFormExpanded = true;
                        this.store.showToast(I18n.text('请在下方输入框中长按粘贴', 'Long-press the input field below to paste'));
                      }
                    })
                }
                .layoutWeight(1)

                // Action 3: Manual Input Toggle
                Column({ space: 5 }) {
                  SymbolGlyph(this.manualFormExpanded ? $r('sys.symbol.chevron_up') : $r('sys.symbol.keyboard'))
                    .fontSize(17)
                    .fontColor([
                      this.manualFormExpanded
                        ? ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
                        : ThemeTokens.textPrimary(this.store.isDark)
                    ])
                  Text(I18n.text('手动输入', 'Manual'))
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(
                      this.manualFormExpanded
                        ? ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
                        : ThemeTokens.textPrimary(this.store.isDark)
                    )
                }
                .layoutWeight(1)
                .height(60)
                .justifyContent(FlexAlign.Center)
                .borderRadius(14)
                .backgroundColor(
                  this.manualFormExpanded
                    ? ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent)
                    : ThemeTokens.cardBg(this.store.isDark)
                )
                .border({
                  width: 0.6,
                  color: this.manualFormExpanded
                    ? ThemeTokens.accentBorderColor(this.store.isDark, this.store.settings.accent)
                    : ThemeTokens.borderSubtle(this.store.isDark)
                })
                .onClick(() => {
                  MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
                    this.manualFormExpanded = !this.manualFormExpanded;
                  });
                })
              }
              .width('100%')

              // Clean Collapsible Manual Pairing Card (zero redundant protocol chips!)
              if (this.manualFormExpanded) {
                Column({ space: 9 }) {
                  TextInput({
                    text: this.hostInput,
                    placeholder: I18n.text('主机地址或配对链接（如 192.168.1.100:3773）', 'Host URL or pairing link (e.g. 192.168.1.100:3773)')
                  })
                    .height(42)
                    .fontSize(13.5)
                    .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                    .placeholderColor(ThemeTokens.placeholderColor(this.store.isDark))
                    .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
                    .borderRadius(11)
                    .onChange((val: string) => {
                      this.hostInput = val;
                      if (val.indexOf('#token=') >= 0 || val.indexOf('?token=') >= 0 || val.indexOf('pairingUrl=') >= 0) {
                        const parsed = PairingParser.parsePairingUrl(val);
                        if (parsed.code.length > 0) {
                          this.codeInput = parsed.code;
                        }
                      }
                    })

                  if (this.inferredMethodHint(this.hostInput).length > 0) {
                    Text(this.inferredMethodHint(this.hostInput))
                      .fontSize(11)
                      .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                      .padding({ left: 4 })
                      .width('100%')
                  }

                  TextInput({
                    text: this.codeInput,
                    placeholder: I18n.text('配对码 / Token（局域网免密可留空）', 'Pairing code or token (optional on open LAN)')
                  })
                    .height(42)
                    .fontSize(13.5)
                    .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                    .placeholderColor(ThemeTokens.placeholderColor(this.store.isDark))
                    .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
                    .borderRadius(11)
                    .onChange((val: string) => {
                      this.codeInput = val;
                    })

                  if (this.hostInput.trim().length > 0) {
                    TextInput({
                      text: this.labelInput,
                      placeholder: I18n.text('主机备注名（可选）', 'Display name (optional)')
                    })
                      .height(40)
                      .fontSize(13)
                      .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                      .placeholderColor(ThemeTokens.placeholderColor(this.store.isDark))
                      .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
                      .borderRadius(11)
                      .onChange((val: string) => {
                        this.labelInput = val;
                      })
                  }

                  if (this.store.pairingError.length > 0) {
                    Text(this.store.pairingError)
                      .fontSize(12)
                      .lineHeight(17)
                      .fontColor(ThemeTokens.dangerText(this.store.isDark))
                      .width('100%')
                  }

                  Button(
                    this.store.isPairingBusy
                      ? I18n.text('正在握手连接…', 'Connecting…')
                      : I18n.text('配对并连接主机', 'Pair & Connect')
                  )
                    .width('100%')
                    .height(42)
                    .fontSize(14)
                    .fontWeight(600)
                    .fontColor(ThemeTokens.prominentActionFg(this.store.isDark))
                    .backgroundColor(ThemeTokens.prominentActionBg(this.store.isDark))
                    .borderRadius(12)
                    .enabled(!this.store.isPairingBusy)
                    .onClick(() => {
                      const method = this.inferConnectionMethod(this.hostInput);
                      this.store.pairAndAddEnvironment(this.hostInput, this.codeInput, this.labelInput, method);
                    })
                }
                .width('100%')
                .padding(12)
                .borderRadius(16)
                .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
                .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
              }
            }
            .width('100%')

            // 4. T3 Account & Cloud Fallback Row (Restrained Editorial Card)
            Column({ space: 6 }) {
              this.sectionLabel(I18n.text('T3 账号与云端回退', 'T3 ACCOUNT & FALLBACK'))

              Row({ space: 11 }) {
                Row() {
                  SymbolGlyph($r('sys.symbol.person_crop_circle_fill'))
                    .fontSize(19)
                    .fontColor([
                      this.store.cloudAccount.isSignedIn
                        ? ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
                        : ThemeTokens.textSecondary(this.store.isDark)
                    ])
                }
                .width(34)
                .height(34)
                .borderRadius(10)
                .justifyContent(FlexAlign.Center)
                .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))

                Column({ space: 2 }) {
                  Text(
                    this.store.cloudAccount.isSignedIn
                      ? (this.store.cloudAccount.displayName || this.store.cloudAccount.email)
                      : I18n.text('登录 T3 账号', 'Sign in to T3 Account')
                  )
                    .fontSize(14)
                    .fontWeight(600)
                    .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(
                    this.store.cloudAccount.isSignedIn
                      ? I18n.text(`已同步 ${this.store.relayEnvironments.length} 台云端主机 · 本地不可达时自动回退`, `${this.store.relayEnvironments.length} cloud host(s) · automatic fallback`)
                      : I18n.text('同步云端主机并在外网自动通过 T3 Connect 回退', 'Sync hosts & fallback to T3 Connect off-LAN')
                  )
                    .fontSize(11.5)
                    .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                SymbolGlyph($r('sys.symbol.chevron_right'))
                  .fontSize(13)
                  .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 11, bottom: 11 })
              .borderRadius(16)
              .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
              .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
              .onClick(() => {
                this.store.showConnectionsSheet = false;
                this.store.showAccountSheet = true;
              })
            }
            .width('100%')
          }
          .padding({ bottom: 14 })
        }
        .align(Alignment.TopStart)
        .layoutWeight(1)
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .height(this.isWideLayout() ? '84%' : '82%')
    .constraintSize({ maxWidth: this.isWideLayout() ? 520 : 680 })
    .padding({
      left: 16,
      right: 16,
      top: 14,
      bottom: this.isWideLayout() ? 16 : Math.max(14, this.insets.navBarVp + 6)
    })
    .borderRadius(
      this.isWideLayout()
        ? 24
        : { topLeft: 26, topRight: 26, bottomLeft: 0, bottomRight: 0 }
    )
    .backgroundColor(ThemeTokens.drawerBg(this.store.isDark))
    .border({
      width: this.isWideLayout() ? 0.7 : { top: 0.7 },
      color: ThemeTokens.borderColor(this.store.isDark)
    })
    .shadow({ radius: 28, color: '#38000000', offsetX: 0, offsetY: -4 })
  }
}
