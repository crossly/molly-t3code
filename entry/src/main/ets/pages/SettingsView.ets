import { pasteboard } from '@kit.BasicServicesKit';
import { APP_PROTOCOL_VERSION, APP_VERSION_NAME } from '../common/AppVersion';
import { I18n, LanguagePreference } from '../common/I18n';
import { MotionTokens } from '../common/MotionTokens';
import { AccentPreset, ThemeTokens } from '../common/ThemeTokens';
import { DiagnosticEvent } from '../model/T3Models';
import { AppearanceMode } from '../store/SettingsStore';
import { T3AppStore } from '../store/T3AppStore';
import { PRIVACY_POLICY_URL_EN, PRIVACY_POLICY_URL_ZH } from '../components/PrivacyDialog';
import { WindowInsets } from '../components/WindowInsets';

interface ChatFontPreset {
  scale: number;
  zh: string;
  en: string;
}

interface SegmentedOption {
  value: string;
  label: string;
}

@ComponentV2
struct SettingsSectionHeader {
  @Param title: string = '';
  @Param isDark: boolean = true;

  build() {
    Text(this.title)
      .fontSize(12.5)
      .fontWeight(FontWeight.Medium)
      .fontColor(ThemeTokens.textSecondary(this.isDark))
      .width('100%')
      .padding({ left: 10, bottom: 6, top: 4 })
  }
}

@ComponentV2
struct SettingsNavRow {
  @Param icon: Resource = $r('sys.symbol.link');
  @Param label: string = '';
  @Param subtitle: string = '';
  @Param isDark: boolean = true;
  @Event onTap: () => void = () => {};

  build() {
    Row({ space: 12 }) {
      SymbolGlyph(this.icon)
        .fontSize(19)
        .fontColor([ThemeTokens.textPrimary(this.isDark)])
      Column({ space: 2 }) {
        Text(this.label)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(ThemeTokens.textPrimary(this.isDark))
        if (this.subtitle.length > 0) {
          Text(this.subtitle)
            .fontSize(12.5)
            .fontColor(ThemeTokens.textSecondary(this.isDark))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(13)
        .fontColor([ThemeTokens.textTertiary(this.isDark)])
    }
    .width('100%')
    .padding({ left: 16, right: 14, top: 13, bottom: 13 })
    .onClick(() => this.onTap())
  }
}

@ComponentV2
struct SettingsSwitchRow {
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param isOn: boolean = false;
  @Param isDark: boolean = true;
  @Param accent: AccentPreset = 't3blue';
  @Event onToggle: (v: boolean) => void = () => {};

  build() {
    Row({ space: 12 }) {
      Column({ space: 2 }) {
        Text(this.title)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(ThemeTokens.textPrimary(this.isDark))
        Text(this.subtitle)
          .fontSize(12.5)
          .fontColor(ThemeTokens.textSecondary(this.isDark))
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Toggle({ type: ToggleType.Switch, isOn: this.isOn })
        .selectedColor(ThemeTokens.accentColor(this.isDark, this.accent))
        .onChange((val: boolean) => this.onToggle(val))
    }
    .width('100%')
    .padding({ left: 16, right: 14, top: 11, bottom: 11 })
  }
}

@ComponentV2
struct SettingsSegmentedRow {
  @Param title: string = '';
  @Param options: SegmentedOption[] = [];
  @Param selected: string = '';
  @Param isDark: boolean = true;
  @Event onSelect: (v: string) => void = () => {};

  build() {
    Row({ space: 10 }) {
      Text(this.title)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(ThemeTokens.textPrimary(this.isDark))
      Blank()
      Row({ space: 2 }) {
        ForEach(this.options, (opt: SegmentedOption) => {
          Text(opt.label)
            .fontSize(12.5)
            .fontWeight(this.selected === opt.value ? 600 : FontWeight.Regular)
            .fontColor(
              this.selected === opt.value
                ? ThemeTokens.textPrimary(this.isDark)
                : ThemeTokens.textSecondary(this.isDark)
            )
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(8)
            .backgroundColor(
              this.selected === opt.value
                ? ThemeTokens.cardBg(this.isDark)
                : Color.Transparent
            )
            .onClick(() => this.onSelect(opt.value))
        }, (opt: SegmentedOption) => `${opt.value}_${opt.label}_${this.selected === opt.value ? 1 : 0}`)
      }
      .padding(3)
      .borderRadius(10)
      .backgroundColor(ThemeTokens.surfaceControlBg(this.isDark))
    }
    .width('100%')
    .padding({ left: 16, right: 14, top: 10, bottom: 10 })
  }
}

const CHAT_FONT_PRESETS: ChatFontPreset[] = [
  { scale: 0.9, zh: '小', en: 'S' },
  { scale: 1.0, zh: '标准', en: 'M' },
  { scale: 1.12, zh: '偏大', en: 'L' },
  { scale: 1.25, zh: '大', en: 'XL' },
  { scale: 1.4, zh: '特大', en: '2XL' }
];

function resolveKeepAliveDotColor(
  enabled: boolean,
  mode: string,
  isDark: boolean,
  accent: AccentPreset
): string {
  if (!enabled) {
    return ThemeTokens.textTertiary(isDark);
  }
  if (mode === 'task_keeping' || mode === 'data_transfer') {
    return ThemeTokens.successText(isDark);
  }
  if (mode === 'transient' || mode === 'reclaimed') {
    return ThemeTokens.warningText(isDark);
  }
  if (mode === 'failed') {
    return ThemeTokens.dangerText(isDark);
  }
  if (mode === 'requesting') {
    return ThemeTokens.accentColor(isDark, accent);
  }
  return ThemeTokens.textTertiary(isDark);
}

/**
 * Authentic T3 Code Grouped Settings List (mirrors SettingsRouteScreen + ListSection + SettingsRow):
 * - Quiet section headers (footnote muted text)
 * - Soft borderless grouped containers (borderRadius 20, --color-grouped-card #F4F4F5 / #1A1B1B)
 * - Crisp monochrome icon + label + value/chevron rows with hairline dividers
 */
@ComponentV2
export struct SettingsView {
  @Param store: T3AppStore = T3AppStore.instance();
  @Param insets: WindowInsets = WindowInsets.connect();

  private appearanceLabel(m: AppearanceMode): string {
    if (m === 'light') {
      return I18n.text('浅色', 'Light');
    }
    if (m === 'dark') {
      return I18n.text('深色', 'Dark');
    }
    return I18n.text('系统', 'Auto');
  }

  private accentLabel(a: AccentPreset): string {
    if (a === 't3blue') {
      return I18n.text('T3 蓝', 'T3 Blue');
    }
    if (a === 'indigo') {
      return I18n.text('靛紫', 'Indigo');
    }
    return I18n.text('茉莉', 'Jasmine');
  }

  private langLabel(l: LanguagePreference): string {
    if (l === 'zh') {
      return '中文';
    }
    if (l === 'en') {
      return 'EN';
    }
    return I18n.text('自动', 'Auto');
  }

  private isChatFontPresetSelected(scale: number): boolean {
    return Math.abs(this.store.settings.chatFontScale - scale) < 0.02;
  }

  private chatFontScaleBadge(): string {
    const s = this.store.settings.chatFontScale;
    const pct = Math.round(s * 100);
    for (let i = 0; i < CHAT_FONT_PRESETS.length; i++) {
      if (Math.abs(CHAT_FONT_PRESETS[i].scale - s) < 0.02) {
        const name = I18n.text(CHAT_FONT_PRESETS[i].zh, CHAT_FONT_PRESETS[i].en);
        return pct === 100 ? name : `${name} · ${pct}%`;
      }
    }
    return `${pct}%`;
  }

  private previewBodyFontSize(): number {
    const base = this.insets.formFactor === 'phone' ? 13.5 : 14;
    return Math.round(base * this.store.settings.chatFontScale * 10) / 10;
  }

  private archivedThreadsRowSubtitle(): string {
    if (this.store.isLoadingArchivedThreads) {
      return I18n.text('正在同步归档列表…', 'Loading archived threads…');
    }
    if (this.store.archivedThreadsLoaded) {
      const count = this.store.archivedThreads.length;
      return count > 0
        ? I18n.text(`共 ${count} 个已归档会话`, `${count} archived thread(s)`)
        : I18n.text('暂无已归档会话', 'No archived threads');
    }
    return I18n.text('从主机拉取历史归档会话', 'Fetch archived threads from host');
  }

  private keepAliveStatusText(): string {
    if (this.store.keepAliveDetail.length > 0) {
      return this.store.keepAliveDetail;
    }
    const mode: string = this.store.keepAliveMode;
    if (mode === 'off') {
      return I18n.text('已待命 · 仅在有运行中任务时自动启用保活', 'Standby · Activates only while tasks are running');
    }
    if (mode === 'reclaimed') {
      return I18n.text('已被系统回收 · 切后台重申', 'Reclaimed · Auto-retry');
    }
    if (mode === 'failed') {
      return I18n.text('保活受限', 'Keep-alive failed');
    }
    return I18n.text('申请中…', 'Requesting…');
  }

  private diagnosticsRowSubtitle(): string {
    const total = this.store.diagnostics.length;
    if (total === 0) {
      return I18n.text('暂无运行记录', 'No log entries yet');
    }
    let errCount = 0;
    let warnCount = 0;
    for (let i = 0; i < total; i++) {
      const lv = this.store.diagnostics[i].level;
      if (lv === 'error') {
        errCount++;
      } else if (lv === 'warn') {
        warnCount++;
      }
    }
    if (errCount > 0) {
      return I18n.text(
        `${total} 条记录 · ${errCount} 错误 · ${warnCount} 警告`,
        `${total} logs · ${errCount} error · ${warnCount} warn`
      );
    }
    if (warnCount > 0) {
      return I18n.text(
        `${total} 条记录 · ${warnCount} 条警告`,
        `${total} logs · ${warnCount} warning(s)`
      );
    }
    return I18n.text(`${total} 条记录 · 运行正常`, `${total} logs · Healthy`);
  }

  @Builder
  private rowDivider() {
    Divider()
      .color(ThemeTokens.separatorColor(this.store.isDark))
      .margin({ left: 16 })
  }

  build() {
    Scroll() {
      Column({ space: 16 }) {
        // Connections Group (exact T3 Code Android top section: T3 Account + Environments)
        Column({ space: 0 }) {
          SettingsSectionHeader({ title: I18n.text('连接与账号', 'Connections'), isDark: this.store.isDark })
          Column() {
            SettingsNavRow({
              icon: $r('sys.symbol.person_crop_circle_fill'),
              label: I18n.text('T3 账号', 'T3 Account'),
              subtitle: this.store.cloudAccount.isSignedIn
                ? `${this.store.cloudAccount.email || this.store.cloudAccount.displayName} · T3 Connect`
                : I18n.text('登录以同步 T3 Connect 主机', 'Sign in'),
              isDark: this.store.isDark,
              onTap: () => {
                this.store.showAccountSheet = true;
              }
            })
            this.rowDivider()
            SettingsNavRow({
              icon: $r('sys.symbol.link'),
              label: I18n.text('环境与主机', 'Environments'),
              subtitle: `${this.store.activeEnvironment()?.label ?? 'None'} · ${this.store.environments.length}`,
              isDark: this.store.isDark,
              onTap: () => {
                this.store.showConnectionsSheet = true;
              }
            })
          }
          .width('100%')
          .borderRadius(20)
          .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
        }
        .width('100%')

        // Notifications Group (HarmonyOS System Notifications + In-App Cross-Thread Alerts)
        Column({ space: 0 }) {
          SettingsSectionHeader({ title: I18n.text('通知提醒', 'Notifications'), isDark: this.store.isDark })
          Column({ space: 0 }) {
            SettingsSwitchRow({
              title: I18n.text('会话通知', 'Thread notifications'),
              subtitle: I18n.text('其他会话需要交互或任务完成时及时提醒，点击直达', 'Alert when another thread needs input or completes'),
              isOn: this.store.settings.notificationsEnabled,
              isDark: this.store.isDark,
              accent: this.store.settings.accent,
              onToggle: (v: boolean) => {
                this.store.setNotificationsEnabled(v);
              }
            })

            if (this.store.settings.notificationsEnabled) {
              this.rowDivider()

              // System notification permission status + 1-tap Allow / Test action
              Row({ space: 10 }) {
                Column()
                  .width(8)
                  .height(8)
                  .borderRadius(99)
                  .backgroundColor(
                    this.store.systemNotificationsGranted
                      ? ThemeTokens.successText(this.store.isDark)
                      : ThemeTokens.warningText(this.store.isDark)
                  )
                Column({ space: 2 }) {
                  Text(
                    this.store.systemNotificationsGranted
                      ? I18n.text('系统通知已授权', 'System notifications allowed')
                      : I18n.text('尚未开启系统通知权限', 'System notification permission needed')
                  )
                    .fontSize(13.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                  Text(
                    this.store.systemNotificationsGranted
                      ? I18n.text('后台时通过系统通知栏提醒，前台跨会话以顶部横幅提醒', 'System shade in background, floating banner in foreground')
                      : I18n.text('开启后，切到后台也能收到系统通知栏提醒', 'Grant permission to receive alerts while in background')
                  )
                    .fontSize(11.5)
                    .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                if (this.store.systemNotificationsGranted) {
                  Text(I18n.text('测试', 'Test'))
                    .fontSize(12)
                    .fontWeight(600)
                    .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
                    .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                    .borderRadius(999)
                    .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))
                    .onClick(() => {
                      this.store.sendTestNotification();
                    })
                } else {
                  Text(I18n.text('去开启', 'Allow'))
                    .fontSize(12)
                    .fontWeight(600)
                    .fontColor('#FFFFFF')
                    .padding({ left: 11, right: 11, top: 5, bottom: 5 })
                    .borderRadius(999)
                    .backgroundColor(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
                    .onClick(() => {
                      this.store.requestSystemNotificationPermission();
                    })
                }
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
              .padding({ left: 16, right: 14, top: 11, bottom: 11 })

              this.rowDivider()
              SettingsSwitchRow({
                title: I18n.text('需要输入与审批', 'Input & approval needed'),
                subtitle: I18n.text('Agent 提问或请求操作审批时提醒', 'Notify when an agent asks a question or needs approval'),
                isOn: this.store.settings.notifyNeedsInput,
                isDark: this.store.isDark,
                accent: this.store.settings.accent,
                onToggle: (v: boolean) => {
                  this.store.settings.notifyNeedsInput = v;
                  this.store.saveSettings();
                }
              })
              this.rowDivider()
              SettingsSwitchRow({
                title: I18n.text('任务完成与异常', 'Task completed & errors'),
                subtitle: I18n.text('后台运行中的会话结束或报错时提醒', 'Notify when a running thread finishes or fails'),
                isOn: this.store.settings.notifyTaskCompleted,
                isDark: this.store.isDark,
                accent: this.store.settings.accent,
                onToggle: (v: boolean) => {
                  this.store.settings.notifyTaskCompleted = v;
                  this.store.saveSettings();
                }
              })
            }

            this.rowDivider()
            SettingsSwitchRow({
              title: I18n.text('后台任务保活', 'Background keep-alive'),
              subtitle: I18n.text(
                '仅在存在运行中任务或克隆时自动申请系统后台保活，空闲时自动释放',
                'Activates only while active tasks or clones are running; releases when idle'
              ),
              isOn: this.store.settings.backgroundKeepAlive,
              isDark: this.store.isDark,
              accent: this.store.settings.accent,
              onToggle: (v: boolean) => {
                this.store.setBackgroundKeepAlive(v);
              }
            })

            if (this.store.settings.backgroundKeepAlive) {
              Row({ space: 8 }) {
                Column()
                  .width(7)
                  .height(7)
                  .borderRadius(99)
                  .backgroundColor(
                    resolveKeepAliveDotColor(
                      true,
                      this.store.keepAliveMode,
                      this.store.isDark,
                      this.store.settings.accent
                    )
                  )
                Text(this.keepAliveStatusText())
                  .fontSize(12)
                  .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
              .padding({ left: 16, right: 16, top: 0, bottom: 12 })
            }
          }
          .width('100%')
          .borderRadius(20)
          .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
        }
        .width('100%')

        // Appearance & Language Group
        Column({ space: 0 }) {
          SettingsSectionHeader({ title: I18n.text('外观与语言', 'Appearance'), isDark: this.store.isDark })
          Column({ space: 0 }) {
            SettingsSegmentedRow({
              title: I18n.text('主题', 'Theme'),
              options: [
                { value: 'system', label: this.appearanceLabel('system') },
                { value: 'light', label: this.appearanceLabel('light') },
                { value: 'dark', label: this.appearanceLabel('dark') }
              ],
              selected: this.store.settings.appearance,
              isDark: this.store.isDark,
              onSelect: (v: string) => this.store.setAppearance(v as AppearanceMode)
            })
            this.rowDivider()
            SettingsSegmentedRow({
              title: I18n.text('强调色', 'Accent'),
              options: [
                { value: 't3blue', label: this.accentLabel('t3blue') },
                { value: 'indigo', label: this.accentLabel('indigo') },
                { value: 'jasmine', label: this.accentLabel('jasmine') }
              ],
              selected: this.store.settings.accent,
              isDark: this.store.isDark,
              onSelect: (v: string) => this.store.setAccent(v as AccentPreset)
            })
            this.rowDivider()
            SettingsSegmentedRow({
              title: I18n.text('语言', 'Language'),
              options: [
                { value: 'system', label: this.langLabel('system') },
                { value: 'zh', label: this.langLabel('zh') },
                { value: 'en', label: this.langLabel('en') }
              ],
              selected: this.store.settings.language,
              isDark: this.store.isDark,
              onSelect: (v: string) => this.store.setLanguage(v as LanguagePreference)
            })

            this.rowDivider()

            // Conversation Font Size Selector + Live Miniature Preview
            Column({ space: 10 }) {
              Row({ space: 8 }) {
                Column({ space: 2 }) {
                  Text(I18n.text('会话字体大小', 'Conversation font size'))
                    .fontSize(15)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                  Text(I18n.text('同步缩放正文、气泡、代码块与任务卡片', 'Scales messages, bubbles, code blocks & tasks'))
                    .fontSize(12)
                    .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Text(this.chatFontScaleBadge())
                  .fontSize(12)
                  .fontWeight(600)
                  .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .borderRadius(999)
                  .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))
              }
              .width('100%')

              // 5-tier tactile preset selector (Small / Standard / Medium-Large / Large / XL)
              Row({ space: 3 }) {
                ForEach(CHAT_FONT_PRESETS, (preset: ChatFontPreset) => {
                  Text(I18n.text(preset.zh, preset.en))
                    .fontSize(12.5)
                    .fontWeight(this.isChatFontPresetSelected(preset.scale) ? 600 : FontWeight.Regular)
                    .fontColor(
                      this.isChatFontPresetSelected(preset.scale)
                        ? ThemeTokens.textPrimary(this.store.isDark)
                        : ThemeTokens.textSecondary(this.store.isDark)
                    )
                    .textAlign(TextAlign.Center)
                    .layoutWeight(1)
                    .padding({ top: 7, bottom: 7 })
                    .borderRadius(8)
                    .backgroundColor(
                      this.isChatFontPresetSelected(preset.scale)
                        ? ThemeTokens.cardBg(this.store.isDark)
                        : Color.Transparent
                    )
                    .onClick(() => {
                      MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
                        this.store.setChatFontScale(preset.scale);
                      });
                    })
                }, (preset: ChatFontPreset) => String(preset.scale))
              }
              .width('100%')
              .padding(3)
              .borderRadius(10)
              .backgroundColor(ThemeTokens.surfaceControlBg(this.store.isDark))

              // Live conversation preview so users immediately feel the exact reading scale
              Column({ space: 6 }) {
                Row() {
                  Blank()
                  Text(I18n.text('帮我检查一下今天的构建日志', 'Check today’s build log for me'))
                    .fontSize(this.previewBodyFontSize())
                    .lineHeight(Math.round(this.previewBodyFontSize() * 1.44 * 10) / 10)
                    .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                    .borderRadius({ topLeft: 13, topRight: 13, bottomLeft: 13, bottomRight: 4 })
                    .backgroundColor(ThemeTokens.userBubbleBg(this.store.isDark))
                    .border({ width: 0.5, color: ThemeTokens.borderSubtle(this.store.isDark) })
                }
                .width('100%')

                Text() {
                  Span(I18n.text('构建已通过，', 'Build passed — '))
                    .fontSize(this.previewBodyFontSize())
                    .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                  Span(' assembleHap ')
                    .fontSize(Math.max(11, Math.round((this.previewBodyFontSize() - 1) * 10) / 10))
                    .fontFamily('monospace')
                    .fontColor(ThemeTokens.inlineCodeText(this.store.isDark))
                    .textBackgroundStyle({ color: ThemeTokens.inlineCodeBg(this.store.isDark), radius: 4 })
                  Span(I18n.text(' 耗时 5.2s，无报错。', ' finished in 5.2s with 0 errors.'))
                    .fontSize(this.previewBodyFontSize())
                    .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                }
                .lineHeight(Math.round(this.previewBodyFontSize() * 1.46 * 10) / 10)
                .width('100%')
              }
              .width('100%')
              .padding({ left: 11, right: 11, top: 9, bottom: 9 })
              .borderRadius(12)
              .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
              .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
            }
            .width('100%')
            .padding({ left: 16, right: 14, top: 12, bottom: 13 })
          }
          .width('100%')
          .borderRadius(20)
          .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
        }
        .width('100%')

        // HarmonyOS Multi-Device & Workspace Group
        Column({ space: 0 }) {
          SettingsSectionHeader({ title: I18n.text('工作区与鸿蒙适配', 'Workspace & HarmonyOS'), isDark: this.store.isDark })
          Column() {
            SettingsSwitchRow({
              title: I18n.text('悬浮胶囊底栏', 'Floating tab bar'),
              subtitle: I18n.text('直板机底部采用 T3 Code 悬浮导航胶囊', 'Floating pill navigation on phones'),
              isOn: this.store.settings.floatingTabs,
              isDark: this.store.isDark,
              accent: this.store.settings.accent,
              onToggle: (v: boolean) => {
                this.store.settings.floatingTabs = v;
                this.store.saveSettings();
              }
            })
            this.rowDivider()
            SettingsSwitchRow({
              title: I18n.text('AI 握持手势自适应', 'Holding-hand ergonomics'),
              subtitle: I18n.text('随左右握持自动适配侧边导轨与一键到底按钮方位', 'Auto-adapt side rail & jump-to-bottom button by holding hand'),
              isOn: this.store.settings.handAdaptive,
              isDark: this.store.isDark,
              accent: this.store.settings.accent,
              onToggle: (v: boolean) => {
                this.store.setHandAdaptive(v);
                if (!v) {
                  this.insets.sideNavEdge = 'left';
                  this.insets.preferredHandEdge = 'right';
                }
              }
            })
            this.rowDivider()
            SettingsSwitchRow({
              title: I18n.text('紧凑列表', 'Compact thread rows'),
              subtitle: I18n.text('隐藏进行中会话的摘要预览行', 'Hide preview snippets in thread list'),
              isOn: this.store.settings.compactList,
              isDark: this.store.isDark,
              accent: this.store.settings.accent,
              onToggle: (v: boolean) => {
                this.store.settings.compactList = v;
                this.store.saveSettings();
              }
            })
            this.rowDivider()
            SettingsSwitchRow({
              title: I18n.text('减弱动态效果', 'Reduce motion'),
              subtitle: I18n.text('使用轻快过渡替代弹性动画', 'Use subtle transitions instead of springs'),
              isOn: this.store.settings.reduceMotion,
              isDark: this.store.isDark,
              accent: this.store.settings.accent,
              onToggle: (v: boolean) => {
                this.store.settings.reduceMotion = v;
                this.store.saveSettings();
              }
            })
          }
          .width('100%')
          .borderRadius(20)
          .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
        }
        .width('100%')

        // Tools & Diagnostics Group
        Column({ space: 0 }) {
          SettingsSectionHeader({ title: I18n.text('更多', 'More'), isDark: this.store.isDark })
          Column() {
            SettingsNavRow({
              icon: $r('sys.symbol.archivebox'),
              label: I18n.text('已归档会话', 'Archived threads'),
              subtitle: this.archivedThreadsRowSubtitle(),
              isDark: this.store.isDark,
              onTap: () => {
                this.store.openArchivedThreads();
              }
            })
            this.rowDivider()
            SettingsNavRow({
              icon: $r('sys.symbol.doc_text'),
              label: I18n.text('诊断日志', 'Diagnostics'),
              subtitle: this.diagnosticsRowSubtitle(),
              isDark: this.store.isDark,
              onTap: () => {
                this.store.showDiagnosticsSheet = true;
              }
            })
            this.rowDivider()
            SettingsNavRow({
              icon: $r('sys.symbol.checkmark_shield'),
              label: I18n.text('隐私声明与权限说明', 'Privacy Policy & Permissions'),
              subtitle: I18n.text('本地优先 · 零追踪 · 查阅与撤回同意', 'Local-first · Zero tracking · Review or withdraw'),
              isDark: this.store.isDark,
              onTap: () => {
                this.store.showPrivacyDialog = true;
              }
            })
            this.rowDivider()
            SettingsNavRow({
              icon: $r('sys.symbol.link'),
              label: I18n.text('在线隐私政策', 'Online Privacy Policy'),
              subtitle: I18n.text('在浏览器中查看完整 GDPR/全球合规隐私政策', 'View full GDPR & Global Privacy Policy in browser'),
              isDark: this.store.isDark,
              onTap: () => {
                this.store.openExternalUrl(
                  I18n.language() === 'zh' ? PRIVACY_POLICY_URL_ZH : PRIVACY_POLICY_URL_EN
                );
              }
            })
            this.rowDivider()
            SettingsNavRow({
              icon: $r('sys.symbol.doc_text'),
              label: I18n.text('开源许可与源码', 'Open Source License (MIT)'),
              subtitle: 'github.com/crossly/molly-t3code · MIT License',
              isDark: this.store.isDark,
              onTap: () => {
                this.store.openExternalUrl('https://github.com/crossly/molly-t3code/blob/main/LICENSE');
              }
            })
          }
          .width('100%')
          .borderRadius(20)
          .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
        }
        .width('100%')

        // Minimal Footer
        Text(
          I18n.text(
            `茉莉 T3Code · v${APP_VERSION_NAME} · T3 Code Protocol v${APP_PROTOCOL_VERSION}`,
            `Molly T3Code · v${APP_VERSION_NAME} · T3 Code Protocol v${APP_PROTOCOL_VERSION}`
          )
        )
          .fontSize(12)
          .fontColor(ThemeTokens.textTertiary(this.store.isDark))
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: 4, bottom: this.insets.formFactor === 'phone' ? 104 : 28 })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8 })
    }
    .align(Alignment.TopStart)
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
  }
}

type DiagnosticLevelFilter = 'all' | 'error' | 'warn' | 'info';

interface DiagnosticLevelCounts {
  all: number;
  error: number;
  warn: number;
  info: number;
}

interface DiagnosticCategoryChip {
  id: string;
  label: string;
  count: number;
}

@ComponentV2
export struct DiagnosticsSheet {
  @Param store: T3AppStore = T3AppStore.instance();
  @Param insets: WindowInsets = WindowInsets.connect();
  @Local levelFilter: DiagnosticLevelFilter = 'all';
  @Local categoryFilter: string = 'all';
  @Local searchText: string = '';
  @Local confirmClear: boolean = false;
  @Local copiedReport: boolean = false;
  @Local copiedEventId: string = '';
  private copyReportTimer: number = -1;
  private copyEventTimer: number = -1;
  private disposed: boolean = false;

  aboutToDisappear(): void {
    this.disposed = true;
    if (this.copyReportTimer !== -1) {
      clearTimeout(this.copyReportTimer);
      this.copyReportTimer = -1;
    }
    if (this.copyEventTimer !== -1) {
      clearTimeout(this.copyEventTimer);
      this.copyEventTimer = -1;
    }
  }

  private isWideLayout(): boolean {
    return this.insets.widthVp >= 680;
  }

  private isKeyboardOpen(): boolean {
    return this.insets.keyboardHeightVp > 0;
  }

  private closeSheet(): void {
    try {
      this.getUIContext().getFocusController().clearFocus();
    } catch (_e) {}
    this.store.showDiagnosticsSheet = false;
  }

  private viewportSummary(): string {
    return `${this.insets.formFactor} · ${Math.round(this.insets.widthVp)}×${Math.round(this.insets.heightVp)}vp`;
  }

  @Computed
  get levelCounts(): DiagnosticLevelCounts {
    const list = this.store.diagnostics;
    let errorCount = 0;
    let warnCount = 0;
    let infoCount = 0;
    for (let i = 0; i < list.length; i++) {
      const lv = list[i].level;
      if (lv === 'error') {
        errorCount++;
      } else if (lv === 'warn') {
        warnCount++;
      } else {
        infoCount++;
      }
    }
    return {
      all: list.length,
      error: errorCount,
      warn: warnCount,
      info: infoCount
    };
  }

  private levelCountFor(level: DiagnosticLevelFilter): number {
    const counts = this.levelCounts;
    if (level === 'error') {
      return counts.error;
    }
    if (level === 'warn') {
      return counts.warn;
    }
    if (level === 'info') {
      return counts.info;
    }
    return counts.all;
  }

  @Computed
  get categoryChips(): DiagnosticCategoryChip[] {
    const lang = this.store.language;
    const list = this.store.diagnostics;
    const levelFilter = this.levelFilter;
    const counts = new Map<string, number>();
    const order: string[] = [];
    let matchedTotal = 0;
    for (let i = 0; i < list.length; i++) {
      const ev = list[i];
      if (levelFilter !== 'all' && ev.level !== levelFilter) {
        continue;
      }
      matchedTotal++;
      const cat = ev.category.toLowerCase() || 'general';
      const cur = counts.get(cat);
      if (cur === undefined) {
        counts.set(cat, 1);
        order.push(cat);
      } else {
        counts.set(cat, cur + 1);
      }
    }
    const allLabel = lang === 'zh' ? '全部模块' : 'All';
    const chips: DiagnosticCategoryChip[] = [
      { id: 'all', label: allLabel, count: matchedTotal }
    ];
    for (let i = 0; i < order.length; i++) {
      const cat = order[i];
      chips.push({
        id: cat,
        label: cat.toUpperCase(),
        count: counts.get(cat) ?? 0
      });
    }
    return chips;
  }

  @Computed
  get filteredEvents(): DiagnosticEvent[] {
    const list = this.store.diagnostics;
    const levelFilter = this.levelFilter;
    const categoryFilter = this.categoryFilter;
    const q = this.searchText.trim().toLowerCase();
    const out: DiagnosticEvent[] = [];
    for (let i = 0; i < list.length; i++) {
      const ev = list[i];
      if (levelFilter !== 'all' && ev.level !== levelFilter) {
        continue;
      }
      if (categoryFilter !== 'all' && ev.category.toLowerCase() !== categoryFilter) {
        continue;
      }
      if (q.length > 0) {
        const hay = `${ev.fullTimestamp} ${ev.timestamp} ${ev.level} ${ev.category} ${ev.message}`.toLowerCase();
        if (hay.indexOf(q) < 0) {
          continue;
        }
      }
      out.push(ev);
    }
    return out;
  }

  private hasActiveFilters(): boolean {
    return this.levelFilter !== 'all' || this.categoryFilter !== 'all' || this.searchText.trim().length > 0;
  }

  private resetFilters(): void {
    this.levelFilter = 'all';
    this.categoryFilter = 'all';
    this.searchText = '';
  }

  private levelAccentColor(level: 'info' | 'warn' | 'error'): string {
    if (level === 'error') {
      return ThemeTokens.dangerText(this.store.isDark);
    }
    if (level === 'warn') {
      return ThemeTokens.warningText(this.store.isDark);
    }
    return ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent);
  }

  private levelBadgeBg(level: 'info' | 'warn' | 'error'): string {
    if (level === 'error') {
      return ThemeTokens.dangerBg(this.store.isDark);
    }
    if (level === 'warn') {
      return ThemeTokens.warningBg(this.store.isDark);
    }
    return ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent);
  }

  private eventCardBorderColor(level: 'info' | 'warn' | 'error'): string {
    if (level === 'error') {
      return this.store.isDark ? ThemeTokens.dangerBg(true) : '#F5C2C7';
    }
    return ThemeTokens.borderSubtle(this.store.isDark);
  }

  private levelLabel(level: DiagnosticLevelFilter): string {
    if (level === 'error') {
      return I18n.text('错误', 'Error');
    }
    if (level === 'warn') {
      return I18n.text('警告', 'Warn');
    }
    if (level === 'info') {
      return I18n.text('信息', 'Info');
    }
    return I18n.text('全部', 'All');
  }

  private connectionDotColor(): string {
    const env = this.store.activeEnvironment();
    if (env === null) {
      return ThemeTokens.textTertiary(this.store.isDark);
    }
    if (env.status === 'connected') {
      return ThemeTokens.successText(this.store.isDark);
    }
    if (env.status === 'connecting' || env.status === 'reconnecting') {
      return ThemeTokens.warningText(this.store.isDark);
    }
    return ThemeTokens.dangerText(this.store.isDark);
  }

  private connectionSummary(): string {
    const env = this.store.activeEnvironment();
    if (env === null) {
      return I18n.text('未配置主机', 'No host');
    }
    const statusTxt = env.status === 'connected'
      ? I18n.text('已连接', 'Connected')
      : (env.status === 'connecting' || env.status === 'reconnecting'
          ? I18n.text('连接中', 'Connecting')
          : (env.status === 'auth_error'
              ? I18n.text('需重新认证', 'Auth required')
              : I18n.text('未连接', 'Offline')));
    return `${env.label} · ${statusTxt}`;
  }

  private keepAliveSummary(): string {
    if (!this.store.settings.backgroundKeepAlive) {
      return I18n.text('保活未开启', 'Keep-alive off');
    }
    const mode: string = this.store.keepAliveMode;
    if (mode === 'task_keeping') {
      return I18n.text('计算长时保活', 'TASK_KEEPING');
    }
    if (mode === 'data_transfer') {
      return I18n.text('传输长时保活', 'DATA_TRANSFER');
    }
    if (mode === 'transient') {
      return I18n.text('短时延期保活', 'Suspend delay');
    }
    if (mode === 'reclaimed') {
      return I18n.text('已被系统回收 · 切后台重申', 'Reclaimed · Auto-retry');
    }
    if (mode === 'failed') {
      return I18n.text('保活受限', 'Keep-alive failed');
    }
    return I18n.text('申请中…', 'Requesting…');
  }

  private keepAliveDotColor(): string {
    return resolveKeepAliveDotColor(
      this.store.settings.backgroundKeepAlive,
      this.store.keepAliveMode,
      this.store.isDark,
      this.store.settings.accent
    );
  }

  private copyTextToClipboard(text: string, okMsg: string, onSuccess?: () => void): void {
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pasteboard.getSystemPasteboard().setData(data).then(() => {
        if (this.disposed) {
          return;
        }
        this.store.showToast(okMsg);
        if (onSuccess !== undefined) {
          onSuccess();
        }
      }).catch((_e: Error) => {
        if (this.disposed) {
          return;
        }
        this.store.showToast(I18n.text('复制失败，请重试', 'Copy failed'), true);
      });
    } catch (_e) {
      this.store.showToast(I18n.text('复制失败，请重试', 'Copy failed'), true);
    }
  }

  private copyFullReport(): void {
    const list = this.filteredEvents;
    const report = this.store.buildDiagnosticsReportText(list, this.viewportSummary());
    this.copyTextToClipboard(
      report,
      I18n.text(`已复制诊断报告（${list.length} 条日志）`, `Copied diagnostics report (${list.length} logs)`),
      () => {
        this.copiedReport = true;
        if (this.copyReportTimer !== -1) {
          clearTimeout(this.copyReportTimer);
        }
        this.copyReportTimer = setTimeout(() => {
          this.copyReportTimer = -1;
          this.copiedReport = false;
        }, 1800);
      }
    );
  }

  private copySingleEvent(ev: DiagnosticEvent): void {
    const ts = ev.fullTimestamp.length > 0 ? ev.fullTimestamp : ev.timestamp;
    const line = `[${ts}] [${ev.level.toUpperCase()}] [${ev.category.toUpperCase()}] ${ev.message}`;
    this.copyTextToClipboard(
      line,
      I18n.text('已复制该条日志', 'Log entry copied'),
      () => {
        this.copiedEventId = ev.id;
        if (this.copyEventTimer !== -1) {
          clearTimeout(this.copyEventTimer);
        }
        this.copyEventTimer = setTimeout(() => {
          this.copyEventTimer = -1;
          if (this.copiedEventId === ev.id) {
            this.copiedEventId = '';
          }
        }, 1400);
      }
    );
  }

  @Builder
  private levelPill(level: DiagnosticLevelFilter) {
    Row({ space: 5 }) {
      if (level !== 'all') {
        Column()
          .width(6)
          .height(6)
          .borderRadius(99)
          .backgroundColor(this.levelAccentColor(level))
      }
      Text(this.levelLabel(level))
        .fontSize(12)
        .fontWeight(this.levelFilter === level ? 600 : FontWeight.Medium)
        .fontColor(
          this.levelFilter === level
            ? ThemeTokens.prominentActionFg(this.store.isDark)
            : ThemeTokens.textSecondary(this.store.isDark)
        )
      Text(String(this.levelCountFor(level)))
        .fontSize(11)
        .fontFamily('monospace')
        .fontWeight(600)
        .fontColor(
          this.levelFilter === level
            ? ThemeTokens.prominentActionFg(this.store.isDark)
            : (level === 'error' && this.levelCounts.error > 0
                ? ThemeTokens.dangerText(this.store.isDark)
                : (level === 'warn' && this.levelCounts.warn > 0
                    ? ThemeTokens.warningText(this.store.isDark)
                    : ThemeTokens.textTertiary(this.store.isDark)))
        )
    }
    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
    .borderRadius(ThemeTokens.RADIUS_PILL)
    .backgroundColor(
      this.levelFilter === level
        ? ThemeTokens.prominentActionBg(this.store.isDark)
        : ThemeTokens.groupedCardBg(this.store.isDark)
    )
    .border({
      width: 0.6,
      color: this.levelFilter === level
        ? Color.Transparent
        : ThemeTokens.borderSubtle(this.store.isDark)
    })
    .onClick(() => {
      MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
        this.levelFilter = level;
        this.categoryFilter = 'all';
      });
    })
  }

  build() {
    Column({ space: 10 }) {
      // Bottom sheet grabber on narrow screens
      if (!this.isWideLayout()) {
        Row() {
          Column()
            .width(36)
            .height(4)
            .borderRadius(99)
            .backgroundColor(ThemeTokens.borderColor(this.store.isDark))
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ top: 2, bottom: 2 })
      }

      // Header: Title + Count + Copy Report + Clear + Close
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text(I18n.text('诊断日志', 'Diagnostics'))
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
          Text(
            this.hasActiveFilters()
              ? I18n.text(
                  `显示 ${this.filteredEvents.length} / ${this.store.diagnostics.length} 条记录`,
                  `Showing ${this.filteredEvents.length} of ${this.store.diagnostics.length} logs`
                )
              : I18n.text(
                  `共 ${this.store.diagnostics.length} 条运行记录 · 点按任意条目复制`,
                  `${this.store.diagnostics.length} log entries · Tap any row to copy`
                )
          )
            .fontSize(12)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        // One-tap Copy full report button
        Row({ space: 5 }) {
          SymbolGlyph(this.copiedReport ? $r('sys.symbol.checkmark') : $r('sys.symbol.doc_plaintext'))
            .fontSize(13.5)
            .fontColor([
              this.copiedReport
                ? ThemeTokens.successText(this.store.isDark)
                : ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
            ])
          Text(this.copiedReport ? I18n.text('已复制', 'Copied') : I18n.text('复制报告', 'Copy'))
            .fontSize(12)
            .fontWeight(600)
            .fontColor(
              this.copiedReport
                ? ThemeTokens.successText(this.store.isDark)
                : ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
            )
        }
        .height(32)
        .padding({ left: 10, right: 11 })
        .borderRadius(99)
        .backgroundColor(
          this.copiedReport
            ? ThemeTokens.successBg(this.store.isDark)
            : ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent)
        )
        .onClick(() => {
          this.copyFullReport();
        })

        // Clear logs trigger (only when logs exist; opens 2-step confirmation banner)
        if (this.store.diagnostics.length > 0) {
          Row() {
            SymbolGlyph($r('sys.symbol.trash'))
              .fontSize(14.5)
              .fontColor([
                this.confirmClear
                  ? ThemeTokens.dangerText(this.store.isDark)
                  : ThemeTokens.textSecondary(this.store.isDark)
              ])
          }
          .width(32)
          .height(32)
          .justifyContent(FlexAlign.Center)
          .borderRadius(99)
          .backgroundColor(
            this.confirmClear
              ? ThemeTokens.dangerBg(this.store.isDark)
              : ThemeTokens.groupedCardBg(this.store.isDark)
          )
          .onClick(() => {
            MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
              this.confirmClear = !this.confirmClear;
            });
          })
        }

        // Close button (clears focus before dismissing sheet)
        Row() {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(14.5)
            .fontColor([ThemeTokens.textPrimary(this.store.isDark)])
        }
        .width(32)
        .height(32)
        .justifyContent(FlexAlign.Center)
        .borderRadius(99)
        .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
        .onClick(() => {
          this.closeSheet();
        })
      }
      .width('100%')

      // 2-step destructive clear confirmation strip
      if (this.confirmClear && this.store.diagnostics.length > 0) {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.exclamationmark_triangle_fill'))
            .fontSize(15)
            .fontColor([ThemeTokens.dangerText(this.store.isDark)])
          Text(I18n.text(`确认清空全部 ${this.store.diagnostics.length} 条本地诊断日志？`, `Clear all ${this.store.diagnostics.length} local diagnostic logs?`))
            .fontSize(12.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
            .layoutWeight(1)
          Text(I18n.text('取消', 'Cancel'))
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            .padding({ left: 8, right: 8, top: 5, bottom: 5 })
            .onClick(() => {
              this.confirmClear = false;
            })
          Text(I18n.text('确认清空', 'Clear'))
            .fontSize(12)
            .fontWeight(600)
            .fontColor('#FFFFFF')
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(99)
            .backgroundColor(ThemeTokens.dangerText(this.store.isDark))
            .onClick(() => {
              this.store.clearDiagnostics();
              this.resetFilters();
              this.confirmClear = false;
            })
        }
        .width('100%')
        .padding({ left: 12, right: 10, top: 9, bottom: 9 })
        .borderRadius(14)
        .backgroundColor(ThemeTokens.dangerBg(this.store.isDark))
        .border({ width: 0.6, color: ThemeTokens.dangerText(this.store.isDark) })
      }

      // Live Runtime Status Summary Card (auto-hidden when soft keyboard is open to free list space)
      if (!this.isKeyboardOpen()) {
        Column({ space: 7 }) {
          Row({ space: 8 }) {
            Row({ space: 6 }) {
              Column()
                .width(7)
                .height(7)
                .borderRadius(99)
                .backgroundColor(this.connectionDotColor())
              Text(this.connectionSummary())
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            }
            .layoutWeight(1)

            Text(this.viewportSummary())
              .fontSize(11)
              .fontFamily('monospace')
              .fontColor(ThemeTokens.textTertiary(this.store.isDark))
          }
          .width('100%')

          Row({ space: 10 }) {
            Row({ space: 5 }) {
              Column()
                .width(6)
                .height(6)
                .borderRadius(99)
                .backgroundColor(this.keepAliveDotColor())
              Text(this.keepAliveSummary())
                .fontSize(11.5)
                .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .layoutWeight(1)

            Row({ space: 5 }) {
              Column()
                .width(6)
                .height(6)
                .borderRadius(99)
                .backgroundColor(
                  this.store.settings.notificationsEnabled && this.store.systemNotificationsGranted
                    ? ThemeTokens.successText(this.store.isDark)
                    : ThemeTokens.textTertiary(this.store.isDark)
                )
              Text(
                this.store.settings.notificationsEnabled && this.store.systemNotificationsGranted
                  ? I18n.text('系统通知就绪', 'Notify ready')
                  : I18n.text('通知未就绪', 'Notify off')
              )
                .fontSize(11.5)
                .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            }

            Text(
              I18n.text(
                `会话 ${this.store.threads.length} · 归档 ${this.store.archivedThreads.length}`,
                `${this.store.threads.length} active · ${this.store.archivedThreads.length} arch`
              )
            )
              .fontSize(11)
              .fontFamily('monospace')
              .fontColor(ThemeTokens.textTertiary(this.store.isDark))
          }
          .width('100%')
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .borderRadius(14)
        .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
        .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
      }

      // Search Input
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.magnifyingglass'))
          .fontSize(14)
          .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
        TextInput({
          text: this.searchText,
          placeholder: I18n.text('搜索关键字、模块名或错误详情…', 'Filter by keyword, module, or error…')
        })
          .layoutWeight(1)
          .height(34)
          .fontSize(13)
          .fontColor(ThemeTokens.textPrimary(this.store.isDark))
          .placeholderColor(ThemeTokens.textTertiary(this.store.isDark))
          .backgroundColor(Color.Transparent)
          .padding(0)
          .onChange((val: string) => {
            this.searchText = val;
          })
        if (this.searchText.length > 0) {
          SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
            .fontSize(15)
            .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
            .onClick(() => {
              this.searchText = '';
            })
        }
      }
      .width('100%')
      .padding({ left: 11, right: 10, top: 2, bottom: 2 })
      .borderRadius(12)
      .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
      .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })

      // Level Filter Pills (All / Error / Warn / Info with live counts)
      Scroll() {
        Row({ space: 6 }) {
          this.levelPill('all')
          this.levelPill('error')
          this.levelPill('warn')
          this.levelPill('info')
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .align(Alignment.Start)
      .width('100%')

      // Dynamic Module / Category Chips (stays visible when a single module filter is active so user can switch back)
      if (this.categoryChips.length > 2 || this.categoryFilter !== 'all') {
        Scroll() {
          Row({ space: 6 }) {
            ForEach(this.categoryChips, (chip: DiagnosticCategoryChip) => {
              Text(`${chip.label} ${chip.count}`)
                .fontSize(11)
                .fontFamily('monospace')
                .fontWeight(this.categoryFilter === chip.id ? 600 : FontWeight.Medium)
                .fontColor(
                  this.categoryFilter === chip.id
                    ? ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
                    : ThemeTokens.textSecondary(this.store.isDark)
                )
                .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                .borderRadius(8)
                .backgroundColor(
                  this.categoryFilter === chip.id
                    ? ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent)
                    : ThemeTokens.surfaceControlBg(this.store.isDark)
                )
                .onClick(() => {
                  this.categoryFilter = chip.id;
                })
            }, (chip: DiagnosticCategoryChip) => `${chip.id}_${chip.label}_${chip.count}_${this.categoryFilter === chip.id ? 1 : 0}`)
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .align(Alignment.Start)
        .width('100%')
      }

      // Structured Log List or Empty State
      if (this.filteredEvents.length === 0) {
        Column({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.doc_text'))
            .fontSize(28)
            .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
          Text(
            this.hasActiveFilters()
              ? I18n.text('没有匹配的诊断日志', 'No matching log entries')
              : I18n.text('暂无诊断日志', 'No diagnostic logs yet')
          )
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
          if (this.hasActiveFilters()) {
            Button(I18n.text('重置筛选', 'Reset filters'))
              .height(34)
              .fontSize(12.5)
              .fontWeight(FontWeight.Medium)
              .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
              .fontColor(ThemeTokens.textPrimary(this.store.isDark))
              .borderRadius(ThemeTokens.RADIUS_PILL)
              .onClick(() => {
                this.resetFilters();
              })
          }
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: 7 }) {
          ForEach(this.filteredEvents, (ev: DiagnosticEvent) => {
            ListItem() {
              Column({ space: 4 }) {
                Row({ space: 6 }) {
                  Row({ space: 6 }) {
                    Text(ev.category.toUpperCase())
                      .fontSize(10.5)
                      .fontWeight(700)
                      .fontFamily('monospace')
                      .fontColor(this.levelAccentColor(ev.level))
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .borderRadius(5)
                      .backgroundColor(this.levelBadgeBg(ev.level))

                    Text(ev.level.toUpperCase())
                      .fontSize(10)
                      .fontWeight(600)
                      .fontFamily('monospace')
                      .fontColor(
                        ev.level === 'info'
                          ? ThemeTokens.textTertiary(this.store.isDark)
                          : this.levelAccentColor(ev.level)
                      )
                  }
                  .layoutWeight(1)

                  if (this.copiedEventId === ev.id) {
                    Text(I18n.text('已复制', 'Copied'))
                      .fontSize(10.5)
                      .fontWeight(600)
                      .fontColor(ThemeTokens.successText(this.store.isDark))
                  } else {
                    Text(ev.timestamp)
                      .fontSize(11)
                      .fontFamily('monospace')
                      .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                  }
                }
                .width('100%')

                Text(ev.message)
                  .fontSize(12.5)
                  .lineHeight(18)
                  .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                  .width('100%')
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')
              .padding({ left: 11, right: 12, top: 9, bottom: 9 })
              .borderRadius(12)
              .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
              .border({
                width: { left: 3, top: 0.6, right: 0.6, bottom: 0.6 },
                color: {
                  left: this.levelAccentColor(ev.level),
                  top: this.eventCardBorderColor(ev.level),
                  right: this.eventCardBorderColor(ev.level),
                  bottom: this.eventCardBorderColor(ev.level)
                }
              })
              .stateStyles({
                normal: { .opacity(1) },
                pressed: { .opacity(0.76) }
              })
              .onClick(() => {
                this.copySingleEvent(ev);
              })
            }
          }, (ev: DiagnosticEvent) => `${ev.id}_${this.copiedEventId === ev.id ? 1 : 0}`)
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Auto)
        .edgeEffect(EdgeEffect.Spring)
      }
    }
    .width('100%')
    .height(this.isKeyboardOpen() ? '96%' : (this.isWideLayout() ? '84%' : '86%'))
    .constraintSize({
      maxWidth: this.isWideLayout() ? 580 : '100%',
      maxHeight: this.isWideLayout() ? '88%' : `calc(100% - ${Math.round(this.insets.statusBarVp + 8)}vp)`
    })
    .padding({
      left: 16,
      right: 16,
      top: this.isWideLayout() ? 18 : 10,
      bottom: this.isKeyboardOpen()
        ? 8
        : (this.isWideLayout() ? 16 : Math.max(16, this.insets.navBarVp + 8))
    })
    .borderRadius(
      this.isWideLayout()
        ? 24
        : { topLeft: 26, topRight: 26, bottomLeft: 0, bottomRight: 0 }
    )
    .backgroundEffect(ThemeTokens.glassSheet(this.store.isDark))
    .border({ width: 0.7, color: ThemeTokens.borderColor(this.store.isDark) })
  }
}
