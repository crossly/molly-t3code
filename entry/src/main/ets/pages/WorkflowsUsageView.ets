import { I18n } from '../common/I18n';
import { AccentPreset, ThemeTokens } from '../common/ThemeTokens';
import {
  UsageBreakdownRow,
  UsageDailyPoint,
  UsageLimitItem,
  WorkflowRunItem
} from '../model/T3Models';
import { T3AppStore } from '../store/T3AppStore';
import { WindowInsets } from '../components/WindowInsets';

interface UsageTabChip {
  id: 'cost' | 'tokens' | 'limits';
  zh: string;
  en: string;
}

interface UsagePeriodOption {
  days: number;
  zh: string;
  en: string;
}

function formatUsageUsd(val: number): string {
  if (!Number.isFinite(val) || val <= 0) {
    return '$0.00';
  }
  if (val >= 100) {
    return `$${val.toFixed(1)}`;
  }
  if (val >= 0.01) {
    return `$${val.toFixed(2)}`;
  }
  return `$${val.toFixed(4)}`;
}

function formatUsageTokens(n: number): string {
  if (!Number.isFinite(n) || n <= 0) {
    return '0';
  }
  if (n >= 1000000000) {
    return `${(n / 1000000000).toFixed(2)}B`;
  }
  if (n >= 1000000) {
    return `${(n / 1000000).toFixed(2)}M`;
  }
  if (n >= 1000) {
    return `${(n / 1000).toFixed(1)}K`;
  }
  return String(Math.round(n));
}

function usageProviderColor(prov: string, isDark: boolean, accent: 't3blue' | 'indigo' | 'jasmine'): string {
  const p = prov.toLowerCase();
  if (p.indexOf('claude') >= 0) {
    return '#D97757';
  }
  if (p.indexOf('codex') >= 0 || p.indexOf('openai') >= 0) {
    return '#10A37F';
  }
  if (p.indexOf('antigravity') >= 0 || p.indexOf('gemini') >= 0) {
    return '#4285F4';
  }
  if (p.indexOf('cursor') >= 0) {
    return '#7C3AED';
  }
  return ThemeTokens.accentColor(isDark, accent);
}

/**
 * Reactive @ComponentV2 breakdown card so ArkUI Repeat virtualScroll recycling ALWAYS
 * updates every field in-place when period (7d/30d/90d) or tab (cost/tokens) changes.
 */
@ComponentV2
struct UsageKpiCard {
  @Param label: string = '';
  @Param value: string = '';
  @Param subtitle: string = '';
  @Param useAccent: boolean = false;
  @Param muted: boolean = false;
  @Param isDark: boolean = true;
  @Param accent: AccentPreset = 't3blue';

  build() {
    Column({ space: 2 }) {
      Text(this.label)
        .fontSize(11.5)
        .fontColor(ThemeTokens.textSecondary(this.isDark))
        .maxLines(1)
      Text(this.value)
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor(
          this.muted
            ? ThemeTokens.textTertiary(this.isDark)
            : (this.useAccent
                ? ThemeTokens.accentColor(this.isDark, this.accent)
                : ThemeTokens.textPrimary(this.isDark))
        )
        .maxLines(1)
      Text(this.subtitle)
        .fontSize(10.5)
        .fontColor(ThemeTokens.textTertiary(this.isDark))
        .maxLines(1)
    }
    .alignItems(HorizontalAlign.Start)
    .layoutWeight(1)
    .padding({ left: 11, right: 11, top: 10, bottom: 10 })
    .borderRadius(12)
    .backgroundColor(ThemeTokens.cardBg(this.isDark))
    .border({ width: 0.6, color: ThemeTokens.borderColor(this.isDark) })
  }
}

@ComponentV2
struct UsageProgressBar {
  @Param percent: number = 0;
  @Param fillColor: string = '#346BF1';
  @Param heightVp: number = 4;
  @Param isDark: boolean = true;

  build() {
    Stack({ alignContent: Alignment.Start }) {
      Row()
        .width('100%')
        .height(this.heightVp)
        .borderRadius(this.heightVp)
        .backgroundColor(ThemeTokens.groupedCardBg(this.isDark))
      if (this.percent > 0) {
        Row()
          .width(`${Math.max(2, Math.min(100, this.percent))}%`)
          .height(this.heightVp)
          .borderRadius(this.heightVp)
          .backgroundColor(this.fillColor)
      }
    }
    .width('100%')
    .height(this.heightVp)
  }
}

@ComponentV2
struct UsageBreakdownCard {
  @Param row: UsageBreakdownRow = new UsageBreakdownRow();
  @Param usageTab: 'cost' | 'tokens' | 'limits' = 'cost';
  @Param isDark: boolean = false;
  @Param accent: 't3blue' | 'indigo' | 'jasmine' = 't3blue';

  build() {
    Column({ space: 5 }) {
      Row({ space: 7 }) {
        Row()
          .width(7)
          .height(7)
          .borderRadius(99)
          .backgroundColor(usageProviderColor(this.row.provider, this.isDark, this.accent))
        Column({ space: 1 }) {
          Text(this.row.label)
            .fontSize(13)
            .fontWeight(600)
            .fontColor(ThemeTokens.textPrimary(this.isDark))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.row.subLabel.length > 0) {
            Text(this.row.subLabel)
              .fontSize(10.5)
              .fontColor(ThemeTokens.textTertiary(this.isDark))
              .maxLines(1)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Column({ space: 1 }) {
          Text(this.usageTab === 'tokens' ? formatUsageTokens(this.row.totalTokens) : formatUsageUsd(this.row.costUsd))
            .fontSize(13.5)
            .fontWeight(600)
            .fontColor(ThemeTokens.textPrimary(this.isDark))
          Text(
            this.usageTab === 'tokens'
              ? I18n.text(
                  `${formatUsageUsd(this.row.costUsd)} · ${this.row.records} 次`,
                  `${formatUsageUsd(this.row.costUsd)} · ${this.row.records} ${this.row.records === 1 ? 'run' : 'runs'}`
                )
              : `${formatUsageTokens(this.row.totalTokens)} · ${this.row.sharePercent}%`
          )
            .fontSize(10.5)
            .fontColor(ThemeTokens.textTertiary(this.isDark))
        }
        .alignItems(HorizontalAlign.End)
      }
      .width('100%')

      Stack({ alignContent: Alignment.Start }) {
        Row()
          .width('100%')
          .height(4)
          .borderRadius(4)
          .backgroundColor(ThemeTokens.groupedCardBg(this.isDark))
        Row()
          .width(`${Math.max(2, Math.min(100, this.row.sharePercent))}%`)
          .height(4)
          .borderRadius(4)
          .backgroundColor(usageProviderColor(this.row.provider, this.isDark, this.accent))
      }
      .width('100%')
      .height(4)

      if (this.row.cacheSavingsUsd > 0.005 || this.row.cachedInputTokens > 0) {
        Row() {
          Text(
            I18n.text(
              `输入 ${formatUsageTokens(this.row.inputTokens)} · 缓存 ${formatUsageTokens(this.row.cachedInputTokens)} · 输出 ${formatUsageTokens(this.row.outputTokens)}`,
              `In ${formatUsageTokens(this.row.inputTokens)} · Cache ${formatUsageTokens(this.row.cachedInputTokens)} · Out ${formatUsageTokens(this.row.outputTokens)}`
            )
          )
            .fontSize(10.5)
            .fontColor(ThemeTokens.textTertiary(this.isDark))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (this.row.cacheSavingsUsd > 0.005) {
            Text(I18n.text(`省 ${formatUsageUsd(this.row.cacheSavingsUsd)}`, `Saved ${formatUsageUsd(this.row.cacheSavingsUsd)}`))
              .fontSize(10.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(ThemeTokens.successText(this.isDark))
          }
        }
        .width('100%')
      }
    }
    .width('100%')
    .constraintSize({ maxWidth: 880 })
    .padding({ left: 11, right: 11, top: 9, bottom: 9 })
    .borderRadius(12)
    .backgroundColor(ThemeTokens.cardBg(this.isDark))
    .border({ width: 0.6, color: ThemeTokens.borderColor(this.isDark) })
  }
}

@ComponentV2
export struct WorkflowsView {
  @Param store: T3AppStore = T3AppStore.instance();
  @Param insets: WindowInsets = WindowInsets.connect();

  private statusColor(st: string): string {
    if (st === 'running') {
      return ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent);
    }
    if (st === 'waiting') {
      return ThemeTokens.warningText(this.store.isDark);
    }
    if (st === 'completed') {
      return ThemeTokens.successText(this.store.isDark);
    }
    return ThemeTokens.dangerText(this.store.isDark);
  }

  build() {
    if (this.store.workflows.length === 0) {
      Column({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.wand_and_stars'))
          .fontSize(28)
          .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
        Text(I18n.text('暂无运行中的工作流', 'No active workflows'))
          .fontSize(14)
          .fontColor(ThemeTokens.textSecondary(this.store.isDark))
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
    } else {
      List({ space: 10 }) {
        ForEach(this.store.workflows, (wf: WorkflowRunItem) => {
          ListItem() {
            Column({ space: 9 }) {
              Row({ space: 8 }) {
                Row()
                  .width(9)
                  .height(9)
                  .borderRadius(99)
                  .backgroundColor(this.statusColor(wf.status))
                Text(wf.name)
                  .fontSize(14.5)
                  .fontWeight(600)
                  .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                  .layoutWeight(1)
                Text(wf.startedAt)
                  .fontSize(11.5)
                  .fontColor(ThemeTokens.textTertiary(this.store.isDark))
              }
              .width('100%')

              Text(wf.stepSummary)
                .fontSize(12.5)
                .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                .width('100%')

              if (wf.pendingPrompt.length > 0) {
                Column({ space: 8 }) {
                  Text(wf.pendingPrompt)
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(ThemeTokens.warningText(this.store.isDark))
                    .width('100%')
                  Row({ space: 8 }) {
                    Button(I18n.text('取消', 'Cancel'))
                      .layoutWeight(1)
                      .height(34)
                      .fontSize(12.5)
                      .fontColor(ThemeTokens.dangerText(this.store.isDark))
                      .backgroundColor(ThemeTokens.dangerBg(this.store.isDark))
                      .onClick(() => {
                        this.store.answerWorkflow(wf.id, false);
                      })
                    Button(I18n.text('批准继续', 'Approve'))
                      .layoutWeight(1)
                      .height(34)
                      .fontSize(12.5)
                      .fontWeight(600)
                      .fontColor('#FFFFFF')
                      .backgroundColor(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
                      .onClick(() => {
                        this.store.answerWorkflow(wf.id, true);
                      })
                  }
                  .width('100%')
                }
                .width('100%')
                .padding(10)
                .borderRadius(ThemeTokens.RADIUS_SM)
                .backgroundColor(ThemeTokens.warningBg(this.store.isDark))
              }
            }
            .width('100%')
            .padding(12)
            .borderRadius(ThemeTokens.RADIUS_MD)
            .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
            .border({ width: 0.7, color: ThemeTokens.borderColor(this.store.isDark) })
          }
        }, (wf: WorkflowRunItem) => `${wf.id}_${wf.status}_${wf.pendingPrompt}`)
      }
      .width('100%')
      .height('100%')
      .padding({ left: 12, right: 12, top: 8 })
      .contentEndOffset(this.insets.formFactor === 'phone' ? 96 : 24)
      .edgeEffect(EdgeEffect.Spring)
      .scrollBar(BarState.Off)
    }
  }
}

/**
 * Live Production Usage View wired directly to T3 Code `server.getUsageSummary`
 * + `server.refreshUsageRates` + `server.getConfig` (`providers[].usageLimits`):
 * - Cost / Tokens / Limits segmented tabs (mirrors official T3 Code Desktop)
 * - 24h / 7d / 30d / 90d period switcher with real refresh & cache-hit KPIs
 * - Interactive native trend bar chart + Provider & Model ranked breakdowns
 * - Actionable Desktop "Usage Access" guidance when a provider hasn't granted access
 */
@ComponentV2
export struct UsageView {
  @Param store: T3AppStore = T3AppStore.instance();
  @Param insets: WindowInsets = WindowInsets.connect();
  @Local selectedBarKey: string = '';

  private modeTabs: UsageTabChip[] = [
    { id: 'cost', zh: '费用', en: 'Cost' },
    { id: 'tokens', zh: 'Token', en: 'Tokens' },
    { id: 'limits', zh: '额度', en: 'Limits' }
  ];

  private periods: UsagePeriodOption[] = [
    { days: 1, zh: '24h', en: '24h' },
    { days: 7, zh: '7天', en: '7d' },
    { days: 30, zh: '30天', en: '30d' },
    { days: 90, zh: '90天', en: '90d' }
  ];

  private placeholderBars: number[] = [0, 1, 2, 3, 4, 5, 6];

  aboutToAppear(): void {
    const env = this.store.activeEnvironment();
    if (env !== null && env.status === 'connected' && !this.store.isLoadingUsage) {
      this.store.refreshUsageData(this.store.usagePeriodDays, false).catch((_e: Error) => {});
    }
  }

  private isConnected(): boolean {
    const env = this.store.activeEnvironment();
    return env !== null && env.status === 'connected';
  }

  /**
   * True when the connected T3 host has NOT enabled usage reporting (or usage RPC failed / is unavailable).
   * In this state, ONLY the prompt notice is informative — all numbers & charts render strictly as 0 / placeholders.
   */
  private isUsageNotEnabled(): boolean {
    if (this.store.usageError.length > 0) {
      return true;
    }
    if (this.store.usageConfigKnown && !this.store.usageEnabled) {
      return true;
    }
    if (this.store.usageAccessRequests.length > 0 &&
      this.store.usageTotalRecords === 0 &&
      this.store.usageTotalTokens === 0 &&
      this.store.usageDailySeries.length === 0) {
      return true;
    }
    return false;
  }

  private disabledProviderList(): string[] {
    const names: string[] = [];
    for (let i = 0; i < this.store.usageAccessRequests.length; i++) {
      const p = this.store.usageAccessRequests[i].provider;
      if (p.length > 0 && names.indexOf(p) < 0) {
        names.push(p);
      }
    }
    for (let i = 0; i < this.store.usageDisabledProviders.length; i++) {
      const p = this.store.usageDisabledProviders[i];
      if (p.length > 0 && names.indexOf(p) < 0) {
        names.push(p);
      }
    }
    return names;
  }

  private chartAxisLabel(pt: UsageDailyPoint, index: number, total: number): string {
    const raw = pt.shortLabel;
    if (total <= 8) {
      return raw;
    }
    // For MM-DD labels on dense charts, display the day ("08", "12", ...) so narrow columns never clip to "12 12 12"
    const compact = (raw.length === 5 && raw.charAt(2) === '-') ? raw.substring(3) : raw;
    if (total > 12) {
      const isEdge = index === 0 || index === total - 1;
      return (isEdge || index % 2 === 0) ? compact : '';
    }
    return compact;
  }

  private cacheHitPercent(): number {
    const totalIn = this.store.usageInputTokens + this.store.usageCachedInputTokens + this.store.usageCacheWriteTokens;
    if (totalIn <= 0) {
      return 0;
    }
    return Math.round((this.store.usageCachedInputTokens / totalIn) * 100);
  }

  private barColor(u: UsageLimitItem): string {
    if (u.usedPercent >= 85) {
      return ThemeTokens.dangerText(this.store.isDark);
    }
    if (u.usedPercent >= 65) {
      return ThemeTokens.warningText(this.store.isDark);
    }
    return ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent);
  }

  @Computed
  get chartSeries(): UsageDailyPoint[] {
    const series = this.store.usageDailySeries;
    const cap = this.insets.widthVp >= 600 ? 30 : 18;
    if (series.length <= cap) {
      return series;
    }
    return series.slice(series.length - cap);
  }

  @Computed
  get chartMax(): number {
    let maxVal = 0;
    const series = this.chartSeries;
    const isTokens = this.store.usageTab === 'tokens';
    for (let i = 0; i < series.length; i++) {
      const v = isTokens ? series[i].totalTokens : series[i].costUsd;
      if (v > maxVal) {
        maxVal = v;
      }
    }
    return maxVal > 0 ? maxVal : 1;
  }

  @Computed
  get selectedChartPoint(): UsageDailyPoint | null {
    const series = this.chartSeries;
    if (series.length === 0) {
      return null;
    }
    if (this.selectedBarKey.length > 0) {
      for (let i = 0; i < series.length; i++) {
        if (series[i].key === this.selectedBarKey) {
          return series[i];
        }
      }
    }
    return series[series.length - 1];
  }

  private barHeightVp(pt: UsageDailyPoint): number {
    const v = this.store.usageTab === 'tokens' ? pt.totalTokens : pt.costUsd;
    if (v <= 0) {
      return 3;
    }
    return Math.max(5, Math.round((v / this.chartMax) * 88));
  }

  build() {
    if (!this.isConnected()) {
      Column({ space: 10 }) {
        SymbolGlyph($r('sys.symbol.doc_text'))
          .fontSize(30)
          .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
        Text(I18n.text('连接主机后查看实时用量', 'Connect a host to view live usage'))
          .fontSize(14.5)
          .fontWeight(600)
          .fontColor(ThemeTokens.textPrimary(this.store.isDark))
        Text(I18n.text('自动统计各模型费用、Token 消耗、缓存节省与提供方实时额度窗口', 'Live cost, token breakdown, cache savings, and provider rate limits'))
          .fontSize(12)
          .fontColor(ThemeTokens.textSecondary(this.store.isDark))
          .textAlign(TextAlign.Center)
          .padding({ left: 28, right: 28 })
        Button(I18n.text('连接主机', 'Connect host'))
          .height(36)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .backgroundColor(ThemeTokens.prominentActionBg(this.store.isDark))
          .fontColor(ThemeTokens.prominentActionFg(this.store.isDark))
          .borderRadius(ThemeTokens.RADIUS_PILL)
          .margin({ top: 4 })
          .onClick(() => {
            this.store.showConnectionsSheet = true;
          })
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
    } else {
      Column() {
        // Pinned Top Mode Switcher (Cost / Tokens / Limits) + Refresh Trigger (always reachable at any scroll offset)
        Row({ space: 8 }) {
          Row({ space: 3 }) {
            ForEach(this.modeTabs, (tab: UsageTabChip) => {
              Text(I18n.text(tab.zh, tab.en))
                .fontSize(12.5)
                .fontWeight(this.store.usageTab === tab.id ? 600 : FontWeight.Medium)
                .fontColor(
                  this.store.usageTab === tab.id
                    ? ThemeTokens.prominentActionFg(this.store.isDark)
                    : ThemeTokens.textSecondary(this.store.isDark)
                )
                .layoutWeight(1)
                .height(30)
                .textAlign(TextAlign.Center)
                .borderRadius(9)
                .backgroundColor(
                  this.store.usageTab === tab.id
                    ? ThemeTokens.prominentActionBg(this.store.isDark)
                    : Color.Transparent
                )
                .onClick(() => {
                  this.store.usageTab = tab.id;
                })
            }, (tab: UsageTabChip) => tab.id)
          }
          .layoutWeight(1)
          .padding(3)
          .borderRadius(12)
          .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))

          Row({ space: 4 }) {
            if (this.store.isLoadingUsage) {
              LoadingProgress()
                .width(13)
                .height(13)
                .color(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
            } else {
              SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                .fontSize(13.5)
                .fontColor([ThemeTokens.textPrimary(this.store.isDark)])
            }
            Text(I18n.text('刷新', 'Refresh'))
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(ThemeTokens.textPrimary(this.store.isDark))
          }
          .height(34)
          .padding({ left: 10, right: 10 })
          .borderRadius(11)
          .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
          .border({ width: 0.6, color: ThemeTokens.borderColor(this.store.isDark) })
          .onClick(() => {
            this.store.refreshUsageData(this.store.usagePeriodDays, true).catch((_e: Error) => {});
          })
        }
        .width('100%')
        .constraintSize({ maxWidth: 880 })
        .padding({ left: 12, right: 12, top: 6, bottom: 8 })

        List({ space: 10 }) {

        // Period Selector (24h / 7d / 30d / 90d) for Cost & Tokens
        if (this.store.usageTab !== 'limits') {
          ListItem() {
            Row({ space: 6 }) {
              ForEach(this.periods, (p: UsagePeriodOption) => {
                Text(I18n.text(p.zh, p.en))
                  .fontSize(12)
                  .fontWeight(this.store.usagePeriodDays === p.days ? 600 : FontWeight.Regular)
                  .fontColor(
                    this.store.usagePeriodDays === p.days
                      ? ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
                      : ThemeTokens.textSecondary(this.store.isDark)
                  )
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .borderRadius(99)
                  .backgroundColor(
                    this.store.usagePeriodDays === p.days
                      ? ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent)
                      : ThemeTokens.groupedCardBg(this.store.isDark)
                  )
                  .onClick(() => {
                    this.selectedBarKey = '';
                    this.store.refreshUsageData(p.days, false).catch((_e: Error) => {});
                  })
              }, (p: UsagePeriodOption) => `per_${p.days}`)

              Blank()

              if (this.isUsageNotEnabled()) {
                Text('--')
                  .fontSize(10.5)
                  .fontColor(ThemeTokens.textTertiary(this.store.isDark))
              } else if (this.store.usageReadAt.length > 0) {
                Text(I18n.text(`更新于 ${this.store.usageReadAt}`, `Updated ${this.store.usageReadAt}`))
                  .fontSize(10.5)
                  .fontColor(ThemeTokens.textTertiary(this.store.isDark))
              }
            }
            .width('100%')
            .constraintSize({ maxWidth: 880 })
          }
        }

        // Error Banner / Not-Enabled Prompt / Partial Access Notice
        if (this.store.usageError.length > 0) {
          ListItem() {
            Column({ space: 4 }) {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.exclamationmark_triangle_fill'))
                  .fontSize(14)
                  .fontColor([ThemeTokens.dangerText(this.store.isDark)])
                Text(I18n.text('无法读取 T3 用量信息', 'Unable to read T3 usage'))
                  .fontSize(12)
                  .fontWeight(600)
                  .fontColor(ThemeTokens.dangerText(this.store.isDark))
              }
              Text(this.store.usageError)
                .fontSize(11)
                .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                .width('100%')
            }
            .width('100%')
            .constraintSize({ maxWidth: 880 })
            .alignItems(HorizontalAlign.Start)
            .padding(10)
            .borderRadius(10)
            .backgroundColor(ThemeTokens.dangerBg(this.store.isDark))
          }
        } else if (this.isUsageNotEnabled() || (this.store.usageTab === 'limits' && this.store.usageLimitsAccessNeeded)) {
          ListItem() {
            Column({ space: 4 }) {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.info_circle_fill'))
                  .fontSize(14)
                  .fontColor([ThemeTokens.warningText(this.store.isDark)])
                Text(I18n.text('T3 尚未开启用量信息', 'Usage reporting is not enabled on T3'))
                  .fontSize(12.5)
                  .fontWeight(600)
                  .fontColor(ThemeTokens.warningText(this.store.isDark))
              }
              Text(
                this.disabledProviderList().length > 0
                  ? I18n.text(
                      `请在电脑端 T3 Code「设置 → 智能体提供方」中开启「用量访问」（${this.disabledProviderList().join('、')}）。开启前以下统计仅以 0 / 占位符展示。`,
                      `Enable "Usage access" in Desktop T3 Code Settings → Providers (${this.disabledProviderList().join(', ')}). All metrics below show 0 / placeholders until enabled.`
                    )
                  : I18n.text(
                      '请在电脑端 T3 Code「设置 → 智能体提供方」中开启「用量访问」，开启后点击右上角刷新即可查看真实数据。开启前以下统计仅以 0 / 占位符展示。',
                      'Enable "Usage access" in Desktop T3 Code Settings → Providers, then tap Refresh. All metrics below show 0 / placeholders until enabled.'
                    )
              )
                .fontSize(11.5)
                .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                .width('100%')
            }
            .width('100%')
            .constraintSize({ maxWidth: 880 })
            .alignItems(HorizontalAlign.Start)
            .padding(11)
            .borderRadius(12)
            .backgroundColor(ThemeTokens.warningBg(this.store.isDark))
          }
        } else if (this.disabledProviderList().length > 0) {
          ListItem() {
            Column({ space: 4 }) {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.info_circle_fill'))
                  .fontSize(13.5)
                  .fontColor([ThemeTokens.warningText(this.store.isDark)])
                Text(
                  I18n.text(
                    `${this.disabledProviderList().length} 个提供方尚未开启「用量访问」`,
                    `${this.disabledProviderList().length} provider(s) need Usage Access`
                  )
                )
                  .fontSize(12)
                  .fontWeight(600)
                  .fontColor(ThemeTokens.warningText(this.store.isDark))
              }
              Text(
                I18n.text(
                  `请在电脑端 T3 Code 设置 → 智能体提供方中开启「用量访问」以统计：${this.disabledProviderList().join('、')}`,
                  `Enable "Usage access" in Desktop Settings for: ${this.disabledProviderList().join(', ')}`
                )
              )
                .fontSize(11)
                .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                .width('100%')
            }
            .width('100%')
            .constraintSize({ maxWidth: 880 })
            .alignItems(HorizontalAlign.Start)
            .padding(10)
            .borderRadius(10)
            .backgroundColor(ThemeTokens.warningBg(this.store.isDark))
          }
        }

        // === LIMITS TAB ===
        if (this.store.usageTab === 'limits') {
          if (this.isUsageNotEnabled() || this.store.usageLimits.length === 0) {
            ListItem() {
              Column({ space: 8 }) {
                Row({ space: 8 }) {
                  Row()
                    .width(7)
                    .height(7)
                    .borderRadius(99)
                    .backgroundColor(ThemeTokens.textTertiary(this.store.isDark))
                  Column({ space: 1 }) {
                    Text('--')
                      .fontSize(13.5)
                      .fontWeight(600)
                      .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                    Text(
                      (this.isUsageNotEnabled() || this.store.usageLimitsAccessNeeded)
                        ? I18n.text('用量访问未开启', 'Usage access disabled')
                        : (this.store.usageLimitsUnavailableReason.length > 0
                            ? this.store.usageLimitsUnavailableReason
                            : I18n.text('暂无配额窗口数据', 'No active rate-limit windows'))
                    )
                      .fontSize(11.5)
                      .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  Column({ space: 1 }) {
                    Text('0%')
                      .fontSize(16)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                    Text(I18n.text('剩余 --', '-- left'))
                      .fontSize(10.5)
                      .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                  }
                  .alignItems(HorizontalAlign.End)
                }
                .width('100%')

                UsageProgressBar({ percent: 0, fillColor: ThemeTokens.textTertiary(this.store.isDark), heightVp: 6, isDark: this.store.isDark })

                Row() {
                  Text(
                    (this.isUsageNotEnabled() || this.store.usageLimitsAccessNeeded)
                      ? I18n.text('开启用量访问后自动同步提供方额度窗口', 'Quota windows will sync once Usage access is enabled')
                      : I18n.text('点击右上角「刷新」可重新探测主机额度窗口', 'Tap Refresh to probe latest limits from host')
                  )
                    .fontSize(11)
                    .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                  Blank()
                  Text('--')
                    .fontSize(11)
                    .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                }
                .width('100%')
              }
              .width('100%')
              .constraintSize({ maxWidth: 880 })
              .padding(12)
              .borderRadius(12)
              .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
              .border({ width: 0.6, color: ThemeTokens.borderColor(this.store.isDark) })
            }
          } else {
            Repeat<UsageLimitItem>(this.store.usageLimits)
              .each((ri: RepeatItem<UsageLimitItem>) => {
                ListItem() {
                  Column({ space: 7 }) {
                    Row({ space: 8 }) {
                      Row()
                        .width(7)
                        .height(7)
                        .borderRadius(99)
                        .backgroundColor(usageProviderColor(ri.item.driverKind || ri.item.providerLabel, this.store.isDark, this.store.settings.accent))
                      Column({ space: 1 }) {
                        Text(ri.item.providerLabel)
                          .fontSize(13.5)
                          .fontWeight(600)
                          .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                        Text(ri.item.windowLabel)
                          .fontSize(11.5)
                          .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)

                      Column({ space: 1 }) {
                        Text(`${ri.item.usedPercent}%`)
                          .fontSize(16)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(this.barColor(ri.item))
                        Text(I18n.text(`剩余 ${Math.max(0, 100 - ri.item.usedPercent)}%`, `${Math.max(0, 100 - ri.item.usedPercent)}% left`))
                          .fontSize(10.5)
                          .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                      }
                      .alignItems(HorizontalAlign.End)
                    }
                    .width('100%')

                    UsageProgressBar({
                      percent: ri.item.usedPercent,
                      fillColor: this.barColor(ri.item),
                      heightVp: 6,
                      isDark: this.store.isDark
                    })

                    Row() {
                      Text(ri.item.resetText.length > 0 ? ri.item.resetText : I18n.text('实时配额监控中', 'Live quota window'))
                        .fontSize(11)
                        .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                      Blank()
                      if (ri.item.tokensMillions > 0 || ri.item.costUsd > 0) {
                        Text(`${ri.item.tokensMillions.toFixed(2)}M · ${formatUsageUsd(ri.item.costUsd)}`)
                          .fontSize(11)
                          .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                      }
                    }
                    .width('100%')
                  }
                  .width('100%')
                  .constraintSize({ maxWidth: 880 })
                  .padding(12)
                  .borderRadius(12)
                  .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
                  .border({ width: 0.6, color: ThemeTokens.borderColor(this.store.isDark) })
                }
              })
              .key((u: UsageLimitItem) => u.id)
          }
        } else {
          // === COST & TOKENS TABS ===
          // 2x2 Real KPI Grid (strictly 0 & placeholders when T3 usage is not enabled)
          ListItem() {
            Column({ space: 8 }) {
              Row({ space: 8 }) {
                UsageKpiCard({
                  label: this.store.usageTab === 'cost' ? I18n.text('估算费用', 'Total Cost') : I18n.text('总 Token', 'Total Tokens'),
                  value: this.isUsageNotEnabled()
                    ? (this.store.usageTab === 'cost' ? '$0.00' : '0')
                    : (this.store.usageTab === 'cost'
                        ? formatUsageUsd(this.store.usageTotalCostUsd)
                        : formatUsageTokens(this.store.usageTotalTokens)),
                  subtitle: this.isUsageNotEnabled()
                    ? (this.store.usageTab === 'cost' ? I18n.text('0 次调用', '0 calls') : I18n.text('费用 $0.00', 'Cost $0.00'))
                    : (this.store.usageTab === 'cost'
                        ? I18n.text(`${this.store.usageTotalRecords} 次调用`, `${this.store.usageTotalRecords} calls`)
                        : I18n.text(`费用 ${formatUsageUsd(this.store.usageTotalCostUsd)}`, `Cost ${formatUsageUsd(this.store.usageTotalCostUsd)}`)),
                  useAccent: this.store.usageTab === 'tokens',
                  muted: this.isUsageNotEnabled(),
                  isDark: this.store.isDark,
                  accent: this.store.settings.accent
                })
                UsageKpiCard({
                  label: this.store.usageTab === 'cost' ? I18n.text('缓存节省', 'Cache Saved') : I18n.text('缓存命中率', 'Cache Hit'),
                  value: this.isUsageNotEnabled()
                    ? (this.store.usageTab === 'cost' ? '$0.00' : '0%')
                    : (this.store.usageTab === 'cost'
                        ? formatUsageUsd(this.store.usageCacheSavingsUsd)
                        : `${this.cacheHitPercent()}%`),
                  subtitle: this.isUsageNotEnabled()
                    ? (this.store.usageTab === 'cost' ? I18n.text('命中率 0%', '0% hit rate') : I18n.text('缓存读 0', 'Cached 0'))
                    : (this.store.usageTab === 'cost'
                        ? I18n.text(`命中率 ${this.cacheHitPercent()}%`, `${this.cacheHitPercent()}% hit rate`)
                        : I18n.text(`缓存读 ${formatUsageTokens(this.store.usageCachedInputTokens)}`, `Cached ${formatUsageTokens(this.store.usageCachedInputTokens)}`)),
                  useAccent: this.store.usageTab === 'cost',
                  muted: this.isUsageNotEnabled(),
                  isDark: this.store.isDark,
                  accent: this.store.settings.accent
                })
              }
              .width('100%')

              Row({ space: 8 }) {
                UsageKpiCard({
                  label: this.store.usageTab === 'cost' ? I18n.text('总 Token', 'Total Tokens') : I18n.text('未缓存输入', 'Uncached In'),
                  value: this.isUsageNotEnabled()
                    ? '0'
                    : (this.store.usageTab === 'cost'
                        ? formatUsageTokens(this.store.usageTotalTokens)
                        : formatUsageTokens(this.store.usageInputTokens)),
                  subtitle: this.isUsageNotEnabled()
                    ? (this.store.usageTab === 'cost' ? I18n.text('输出 0', 'Out 0') : I18n.text('缓存写 0', 'Write 0'))
                    : (this.store.usageTab === 'cost'
                        ? I18n.text(`输出 ${formatUsageTokens(this.store.usageOutputTokens)}`, `Out ${formatUsageTokens(this.store.usageOutputTokens)}`)
                        : I18n.text(`缓存写 ${formatUsageTokens(this.store.usageCacheWriteTokens)}`, `Write ${formatUsageTokens(this.store.usageCacheWriteTokens)}`)),
                  useAccent: false,
                  muted: this.isUsageNotEnabled(),
                  isDark: this.store.isDark,
                  accent: this.store.settings.accent
                })
                UsageKpiCard({
                  label: this.store.usageTab === 'cost' ? I18n.text('统计会话', 'Sessions') : I18n.text('输出 Token', 'Output'),
                  value: this.isUsageNotEnabled()
                    ? '0'
                    : (this.store.usageTab === 'cost'
                        ? String(this.store.usageTotalSessions)
                        : formatUsageTokens(this.store.usageOutputTokens)),
                  subtitle: this.isUsageNotEnabled()
                    ? '--'
                    : (this.store.usageTab === 'cost'
                        ? (this.store.usagePricingStatus.length > 0
                            ? I18n.text(`费率: ${this.store.usagePricingStatus}`, `Rates: ${this.store.usagePricingStatus}`)
                            : I18n.text(`近 ${this.store.usagePeriodDays} 天`, `Past ${this.store.usagePeriodDays}d`))
                        : (this.store.usageReasoningTokens > 0
                            ? I18n.text(`含推理 ${formatUsageTokens(this.store.usageReasoningTokens)}`, `Reasoning ${formatUsageTokens(this.store.usageReasoningTokens)}`)
                            : I18n.text(`${this.store.usageTotalRecords} 次调用`, `${this.store.usageTotalRecords} calls`))),
                  useAccent: false,
                  muted: this.isUsageNotEnabled(),
                  isDark: this.store.isDark,
                  accent: this.store.settings.accent
                })
              }
              .width('100%')
            }
            .width('100%')
            .constraintSize({ maxWidth: 880 })
          }

          // Interactive Native Trend Bar Chart (or strict zero-baseline placeholder when disabled)
          if (!this.isUsageNotEnabled() && this.chartSeries.length > 0) {
            ListItem() {
              Column({ space: 8 }) {
                Row() {
                  Text(
                    this.store.usageTab === 'tokens'
                      ? I18n.text('Token 趋势', 'Token Trend')
                      : I18n.text('费用趋势', 'Spend Trend')
                  )
                    .fontSize(12.5)
                    .fontWeight(600)
                    .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                  Blank()
                  if (this.selectedChartPoint !== null) {
                    Text(
                      `${this.selectedChartPoint.label} · ${formatUsageUsd(this.selectedChartPoint.costUsd)} · ${formatUsageTokens(this.selectedChartPoint.totalTokens)}`
                    )
                      .fontSize(11)
                      .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
                  }
                }
                .width('100%')

                Row({ space: 4 }) {
                  Repeat<UsageDailyPoint>(this.chartSeries)
                    .each((ri: RepeatItem<UsageDailyPoint>) => {
                      Column({ space: 3 }) {
                        Blank()
                        Column()
                          .width('100%')
                          .height(this.barHeightVp(ri.item))
                          .borderRadius({ topLeft: 4, topRight: 4 })
                          .backgroundColor(
                            this.selectedChartPoint?.key === ri.item.key
                              ? ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent)
                              : ThemeTokens.accentBorderColor(this.store.isDark, this.store.settings.accent)
                          )
                        Text(this.chartAxisLabel(ri.item, ri.index, this.chartSeries.length))
                          .fontSize(9)
                          .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                          .maxLines(1)
                          .height(12)
                      }
                      .layoutWeight(1)
                      .height(106)
                      .onClick(() => {
                        this.selectedBarKey = ri.item.key;
                      })
                    })
                    .key((pt: UsageDailyPoint) => pt.key)
                }
                .width('100%')
                .alignItems(VerticalAlign.Bottom)
              }
              .width('100%')
              .constraintSize({ maxWidth: 880 })
              .padding(11)
              .borderRadius(12)
              .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
              .border({ width: 0.6, color: ThemeTokens.borderColor(this.store.isDark) })
            }
          } else if (this.isUsageNotEnabled()) {
            ListItem() {
              Column({ space: 8 }) {
                Row() {
                  Text(
                    this.store.usageTab === 'tokens'
                      ? I18n.text('Token 趋势', 'Token Trend')
                      : I18n.text('费用趋势', 'Spend Trend')
                  )
                    .fontSize(12.5)
                    .fontWeight(600)
                    .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                  Blank()
                  Text('--')
                    .fontSize(11)
                    .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                }
                .width('100%')

                Row({ space: 8 }) {
                  ForEach(this.placeholderBars, (slot: number) => {
                    Column({ space: 4 }) {
                      Blank()
                      Column()
                        .width('100%')
                        .height(4)
                        .borderRadius(2)
                        .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
                      Text('--')
                        .fontSize(9)
                        .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                        .maxLines(1)
                    }
                    .layoutWeight(1)
                    .height(74)
                  }, (slot: number) => `ph_bar_${slot}`)
                }
                .width('100%')
                .alignItems(VerticalAlign.Bottom)
              }
              .width('100%')
              .constraintSize({ maxWidth: 880 })
              .padding(11)
              .borderRadius(12)
              .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
              .border({ width: 0.6, color: ThemeTokens.borderColor(this.store.isDark) })
            }
          }

          // Provider Breakdown (virtualized ListItems with stable keys)
          if (!this.isUsageNotEnabled() && this.store.usageProviderBreakdown.length > 0) {
            ListItem() {
              Text(I18n.text('按提供方分布', 'By Provider'))
                .fontSize(12)
                .fontWeight(600)
                .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                .width('100%')
                .constraintSize({ maxWidth: 880 })
                .padding({ left: 2, top: 2 })
            }

            Repeat<UsageBreakdownRow>(this.store.usageProviderBreakdown)
              .each((ri: RepeatItem<UsageBreakdownRow>) => {
                ListItem() {
                  UsageBreakdownCard({
                    row: ri.item,
                    usageTab: this.store.usageTab,
                    isDark: this.store.isDark,
                    accent: this.store.settings.accent
                  })
                }
              })
              .key((row: UsageBreakdownRow) => row.id)
          } else if (this.isUsageNotEnabled()) {
            ListItem() {
              Column({ space: 6 }) {
                Text(I18n.text('按提供方分布', 'By Provider'))
                  .fontSize(12)
                  .fontWeight(600)
                  .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                  .width('100%')
                  .padding({ left: 2, top: 2 })

                Column({ space: 5 }) {
                  Row({ space: 7 }) {
                    Row()
                      .width(7)
                      .height(7)
                      .borderRadius(99)
                      .backgroundColor(ThemeTokens.textTertiary(this.store.isDark))
                    Text('--')
                      .fontSize(13)
                      .fontWeight(600)
                      .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                      .layoutWeight(1)
                    Column({ space: 1 }) {
                      Text(this.store.usageTab === 'tokens' ? '0' : '$0.00')
                        .fontSize(13.5)
                        .fontWeight(600)
                        .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                      Text('0 · 0%')
                        .fontSize(10.5)
                        .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                    }
                    .alignItems(HorizontalAlign.End)
                  }
                  .width('100%')

                  UsageProgressBar({ percent: 0, fillColor: ThemeTokens.textTertiary(this.store.isDark), heightVp: 4, isDark: this.store.isDark })
                }
                .width('100%')
                .padding({ left: 11, right: 11, top: 9, bottom: 9 })
                .borderRadius(12)
                .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
                .border({ width: 0.6, color: ThemeTokens.borderColor(this.store.isDark) })
              }
              .width('100%')
              .constraintSize({ maxWidth: 880 })
            }
          }

          // Model Breakdown (virtualized Repeat so 50+ models only mount visible viewport rows!)
          if (!this.isUsageNotEnabled() && this.store.usageModelBreakdown.length > 0) {
            ListItem() {
              Text(I18n.text('按模型明细', 'By Model'))
                .fontSize(12)
                .fontWeight(600)
                .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                .width('100%')
                .constraintSize({ maxWidth: 880 })
                .padding({ left: 2, top: 2 })
            }

            Repeat<UsageBreakdownRow>(this.store.usageModelBreakdown)
              .each((ri: RepeatItem<UsageBreakdownRow>) => {
                ListItem() {
                  UsageBreakdownCard({
                    row: ri.item,
                    usageTab: this.store.usageTab,
                    isDark: this.store.isDark,
                    accent: this.store.settings.accent
                  })
                }
              })
              .key((row: UsageBreakdownRow) => row.id)
              .virtualScroll({ totalCount: this.store.usageModelBreakdown.length })
          } else if (this.isUsageNotEnabled()) {
            ListItem() {
              Column({ space: 6 }) {
                Text(I18n.text('按模型明细', 'By Model'))
                  .fontSize(12)
                  .fontWeight(600)
                  .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                  .width('100%')
                  .padding({ left: 2, top: 2 })

                Column({ space: 5 }) {
                  Row({ space: 7 }) {
                    Row()
                      .width(7)
                      .height(7)
                      .borderRadius(99)
                      .backgroundColor(ThemeTokens.textTertiary(this.store.isDark))
                    Text('--')
                      .fontSize(13)
                      .fontWeight(600)
                      .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                      .layoutWeight(1)
                    Column({ space: 1 }) {
                      Text(this.store.usageTab === 'tokens' ? '0' : '$0.00')
                        .fontSize(13.5)
                        .fontWeight(600)
                        .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                      Text('0 · 0%')
                        .fontSize(10.5)
                        .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                    }
                    .alignItems(HorizontalAlign.End)
                  }
                  .width('100%')

                  UsageProgressBar({ percent: 0, fillColor: ThemeTokens.textTertiary(this.store.isDark), heightVp: 4, isDark: this.store.isDark })
                }
                .width('100%')
                .padding({ left: 11, right: 11, top: 9, bottom: 9 })
                .borderRadius(12)
                .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
                .border({ width: 0.6, color: ThemeTokens.borderColor(this.store.isDark) })
              }
              .width('100%')
              .constraintSize({ maxWidth: 880 })
            }
          }

          // Empty data state (only when usage IS enabled on T3, loading finished, and genuinely 0 buckets in range)
          if (!this.store.isLoadingUsage &&
            !this.isUsageNotEnabled() &&
            this.store.usageProviderBreakdown.length === 0 &&
            this.store.usageModelBreakdown.length === 0 &&
            this.store.usageError.length === 0) {
            ListItem() {
              Column({ space: 6 }) {
                Text(I18n.text(`近 ${this.store.usagePeriodDays === 1 ? '24 小时' : `${this.store.usagePeriodDays} 天`}暂无用量记录`, 'No usage recorded in this window'))
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                Text(I18n.text('可切换更长时间范围（30天 / 90天）或在「额度」页查看提供方实时配额', 'Try a wider period (30d / 90d) or check live provider limits'))
                  .fontSize(11.5)
                  .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                  .textAlign(TextAlign.Center)
              }
              .width('100%')
              .constraintSize({ maxWidth: 880 })
              .padding({ left: 16, right: 16, top: 24, bottom: 24 })
              .borderRadius(12)
              .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
              .border({ width: 0.6, color: ThemeTokens.borderColor(this.store.isDark) })
            }
          }
        }
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: 12, right: 12, top: 2 })
      .alignListItem(ListItemAlign.Center)
      .cachedCount(4)
      .contentEndOffset(this.insets.formFactor === 'phone' ? 96 : 24)
      .edgeEffect(EdgeEffect.Spring)
      .scrollBar(BarState.Off)
      .onScrollStart(() => {
        this.store.setTimelineScrolling(true);
      })
      .onScrollStop(() => {
        this.store.setTimelineScrolling(false);
      })
      }
      .width('100%')
      .height('100%')
      .alignItems(HorizontalAlign.Center)
    }
  }
}
