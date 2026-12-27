import { I18n } from '../common/I18n';
import { MotionTokens } from '../common/MotionTokens';
import { ThemeTokens } from '../common/ThemeTokens';
import { SubagentThreadRecord } from '../model/T3Models';
import { T3AppStore } from '../store/T3AppStore';
import { WindowInsets } from './WindowInsets';

/**
 * Interactive Subagents History & Quick-Switcher Sheet:
 * - Lists ALL subagents spawned in the current thread family (running + historical completed/failed)
 * - Allows jumping directly into any subagent conversation or hopping back to the parent thread in 1 tap
 */
@ComponentV2
export struct SubagentsSheet {
  @Param store: T3AppStore = T3AppStore.instance();
  @Param insets: WindowInsets = WindowInsets.connect();
  @Event onClose: () => void = () => {};

  private driverShortCode(driver: string): string {
    const d = driver.toLowerCase();
    if (d.indexOf('antigravity') >= 0) return 'AG';
    if (d.indexOf('claude') >= 0 || d.indexOf('anthropic') >= 0) return 'CL';
    if (d.indexOf('codex') >= 0 || d.indexOf('openai') >= 0) return 'OA';
    if (d.indexOf('gemini') >= 0 || d.indexOf('google') >= 0) return 'GM';
    return 'AI';
  }

  private driverBadgeBg(driver: string): string {
    const d = driver.toLowerCase();
    if (d.indexOf('antigravity') >= 0) return this.store.isDark ? '#1B2A4A' : '#EBF2FF';
    if (d.indexOf('claude') >= 0) return this.store.isDark ? '#352216' : '#FFF1E6';
    if (d.indexOf('codex') >= 0 || d.indexOf('openai') >= 0) return this.store.isDark ? '#163024' : '#E9F8F0';
    return ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent);
  }

  private driverBadgeFg(driver: string): string {
    const d = driver.toLowerCase();
    if (d.indexOf('antigravity') >= 0) return this.store.isDark ? '#7EB2FF' : '#2563EB';
    if (d.indexOf('claude') >= 0) return this.store.isDark ? '#F5A567' : '#C2591A';
    if (d.indexOf('codex') >= 0 || d.indexOf('openai') >= 0) return this.store.isDark ? '#58D69B' : '#0F8A5F';
    return ThemeTokens.accentText(this.store.isDark, this.store.settings.accent);
  }

  private statusLabel(status: string): string {
    if (status === 'running') return I18n.text('运行中', 'Running');
    if (status === 'failed') return I18n.text('已失败', 'Failed');
    if (status === 'queued') return I18n.text('排队中', 'Queued');
    return I18n.text('已完成', 'Done');
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(ThemeTokens.modalBackdropColor(this.store.isDark))
        .onClick(() => {
          this.onClose();
        })

      Column({ space: 0 }) {
        // Drag handle
        Row() {
          Column()
            .width(36)
            .height(4)
            .borderRadius(99)
            .backgroundColor(ThemeTokens.borderColor(this.store.isDark))
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ top: 10, bottom: 6 })

        // Header
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.wand_and_stars'))
            .fontSize(17)
            .fontColor([ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)])
          Text(I18n.text('子智能体', 'Subagents'))
            .fontSize(16.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
          Text(String(this.store.currentThreadSubagents.length))
            .fontSize(12)
            .fontWeight(600)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            .padding({ left: 7, right: 7, top: 2, bottom: 2 })
            .borderRadius(99)
            .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))

          Blank()

          Row() {
            if (this.store.isLoadingSubagentFamily) {
              LoadingProgress()
                .width(14)
                .height(14)
                .color(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
            } else {
              SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                .fontSize(14)
                .fontColor([ThemeTokens.textSecondary(this.store.isDark)])
            }
          }
          .width(30)
          .height(30)
          .justifyContent(FlexAlign.Center)
          .borderRadius(99)
          .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
          .onClick(() => {
            this.store.refreshThreadFamily(this.store.selectedThreadId).catch((_e: Error) => {});
          })

          Row() {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(14)
              .fontColor([ThemeTokens.textSecondary(this.store.isDark)])
          }
          .width(30)
          .height(30)
          .justifyContent(FlexAlign.Center)
          .borderRadius(99)
          .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
          .onClick(() => {
            this.onClose();
          })
        }
        .width('100%')
        .padding({ left: 16, right: 14, top: 2, bottom: 10 })
        .border({ width: { bottom: 0.5 }, color: ThemeTokens.borderSubtle(this.store.isDark) })

        // Return-to-parent shortcut when currently inside a subagent
        if (this.store.isViewingSubagent()) {
          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(14)
              .fontColor([ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)])
            Column({ space: 1 }) {
              Text(I18n.text('返回主会话', 'Back to parent thread'))
                .fontSize(12)
                .fontWeight(600)
                .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
              if (this.store.activeSubagentParentTitle.length > 0) {
                Text(this.store.activeSubagentParentTitle)
                  .fontSize(12)
                  .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(13)
              .fontColor([ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)])
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 10, bottom: 10 })
          .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))
          .border({ width: { bottom: 0.5 }, color: ThemeTokens.borderSubtle(this.store.isDark) })
          .onClick(() => {
            this.onClose();
            MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
              this.store.returnToParentThread();
            });
          })
        }

        if (this.store.currentThreadSubagents.length === 0) {
          Column({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.wand_and_stars'))
              .fontSize(26)
              .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
            Text(I18n.text('当前会话暂无子智能体记录', 'No subagents in this thread yet'))
              .fontSize(13.5)
              .fontColor(ThemeTokens.textSecondary(this.store.isDark))
          }
          .width('100%')
          .padding({ top: 36, bottom: 44 })
          .justifyContent(FlexAlign.Center)
        } else {
          List({ space: 6 }) {
            ForEach(this.store.currentThreadSubagents, (sub: SubagentThreadRecord) => {
              ListItem() {
                Row({ space: 10 }) {
                  // Driver monogram badge
                  Row() {
                    Text(this.driverShortCode(sub.driver || sub.providerLabel))
                      .fontSize(10.5)
                      .fontWeight(FontWeight.Bold)
                      .fontFamily('monospace')
                      .fontColor(this.driverBadgeFg(sub.driver || sub.providerLabel))
                  }
                  .width(30)
                  .height(30)
                  .justifyContent(FlexAlign.Center)
                  .borderRadius(9)
                  .backgroundColor(this.driverBadgeBg(sub.driver || sub.providerLabel))
                  .margin({ top: 2 })

                  Column({ space: 3 }) {
                    Row({ space: 6 }) {
                      Text(sub.title || I18n.text('子智能体任务', 'Subagent'))
                        .fontSize(13.5)
                        .fontWeight(600)
                        .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .layoutWeight(1)

                      if (sub.childThreadId.length > 0 && sub.childThreadId === this.store.selectedThreadId) {
                        Text(I18n.text('当前', 'Viewing'))
                          .fontSize(10)
                          .fontWeight(600)
                          .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
                          .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
                          .borderRadius(5)
                          .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))
                      }

                      Row({ space: 3 }) {
                        if (sub.status === 'running') {
                          LoadingProgress()
                            .width(10)
                            .height(10)
                            .color(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
                        }
                        Text(this.statusLabel(sub.status))
                          .fontSize(10.5)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(
                            sub.status === 'running'
                              ? ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
                              : (sub.status === 'failed'
                                  ? ThemeTokens.dangerText(this.store.isDark)
                                  : ThemeTokens.successText(this.store.isDark))
                          )
                      }
                      .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
                      .borderRadius(5)
                      .backgroundColor(
                        sub.status === 'running'
                          ? ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent)
                          : (sub.status === 'failed'
                              ? ThemeTokens.dangerBg(this.store.isDark)
                              : ThemeTokens.successBg(this.store.isDark))
                      )
                    }
                    .width('100%')

                    if (sub.summary.length > 0) {
                      Text(sub.summary)
                        .fontSize(12)
                        .lineHeight(16.5)
                        .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                        .maxLines(2)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .width('100%')
                    }

                    Row({ space: 6 }) {
                      if (sub.modelLabel.length > 0) {
                        Text(sub.modelLabel)
                          .fontSize(10.5)
                          .fontFamily('monospace')
                          .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                      }
                      if (sub.role.length > 0) {
                        Text(`· ${sub.role}`)
                          .fontSize(10.5)
                          .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                      }
                      Blank()
                      if (sub.updatedAt.length > 0) {
                        Text(sub.updatedAt)
                          .fontSize(10.5)
                          .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                      }
                    }
                    .width('100%')
                  }
                  .layoutWeight(1)

                  if (sub.childThreadId.length > 0) {
                    SymbolGlyph($r('sys.symbol.chevron_right'))
                      .fontSize(13)
                      .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
                      .margin({ top: 6 })
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Top)
                .padding({ left: 11, right: 10, top: 10, bottom: 10 })
                .borderRadius(12)
                .backgroundColor(
                  sub.childThreadId.length > 0 && sub.childThreadId === this.store.selectedThreadId
                    ? ThemeTokens.threadSelectedBg(this.store.isDark)
                    : ThemeTokens.groupedCardBg(this.store.isDark)
                )
                .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
                .onClick(() => {
                  if (sub.childThreadId.length > 0) {
                    this.store.openSubagentThread(sub.childThreadId, sub.title, sub.driver, sub.modelLabel);
                  } else {
                    this.store.showToast(I18n.text('该子智能体无独立会话日志', 'No child thread available'), true);
                  }
                })
              }
            }, (sub: SubagentThreadRecord) => sub.childThreadId || sub.id)
          }
          .width('100%')
          .constraintSize({ maxHeight: 460 })
          .padding({ left: 12, right: 12, top: 10, bottom: Math.max(16, this.insets.navBarVp + 10) })
          .scrollBar(BarState.Auto)
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: 560 })
      .borderRadius({ topLeft: 22, topRight: 22 })
      .backgroundColor(ThemeTokens.screenBg(this.store.isDark))
      .border({ width: { top: 0.7 }, color: ThemeTokens.borderColor(this.store.isDark) })
      .shadow({ radius: 24, color: '#44000000', offsetX: 0, offsetY: -6 })
    }
    .width('100%')
    .height('100%')
  }
}
