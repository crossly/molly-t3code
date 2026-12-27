import { I18n } from '../common/I18n';
import { MotionTokens } from '../common/MotionTokens';
import { ThemeTokens } from '../common/ThemeTokens';
import { EnvironmentProfile } from '../model/T3Models';
import { T3AppStore } from '../store/T3AppStore';
import { WindowInsets } from './WindowInsets';

/**
 * Authentic T3 Code Workspace Header (mirrors CompactBrandTitle + WorkspaceConnectionTitle + SharedSlotTitle):
 * - Left: Crisp geometric "T3" wordmark + subtle "Code" label (or Pulls / Issues switcher on narrow phones).
 * - Only replaces title with status when offline / reconnecting (just like original T3 Code!).
 * - Right: Minimal monochrome icon buttons (Search toggle, Filter toggle, Host status indicator).
 */
@ComponentV2
export struct WorkspaceHeader {
  @Param store: T3AppStore = T3AppStore.instance();
  @Param insets: WindowInsets = WindowInsets.connect();
  @Param showBackButton: boolean = false;
  @Param titleOverride: string = '';
  @Event onBack: () => void = () => {};

  private envIsHealthy(env: EnvironmentProfile | null): boolean {
    return env !== null && env.status === 'connected';
  }

  private screenTitle(): string {
    if (this.titleOverride.length > 0) {
      return this.titleOverride;
    }
    if (this.store.activeTab === 'pullRequests') {
      return I18n.text('合并请求', 'Pull Requests');
    }
    if (this.store.activeTab === 'issues') {
      return I18n.text('议题', 'Issues');
    }
    if (this.store.activeTab === 'workflows') {
      return I18n.text('工作流', 'Workflows');
    }
    if (this.store.activeTab === 'usage') {
      return I18n.text('用量', 'Usage');
    }
    return I18n.text('设置', 'Settings');
  }

  @Builder
  private t3BrandWordmark() {
    Row({ space: 5 }) {
      Text('T3')
        .fontSize(20)
        .fontWeight(FontWeight.Bolder)
        .letterSpacing(-0.8)
        .fontColor(ThemeTokens.textPrimary(this.store.isDark))
      Text('Code')
        .fontSize(20)
        .fontWeight(FontWeight.Regular)
        .letterSpacing(-0.5)
        .fontColor(ThemeTokens.textSecondary(this.store.isDark))
    }
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.store.showConnectionsSheet = true;
    })
  }

  build() {
    Row({ space: 8 }) {
      if (this.showBackButton) {
        Row() {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(19)
            .fontColor([ThemeTokens.textPrimary(this.store.isDark)])
        }
        .width(34)
        .height(34)
        .justifyContent(FlexAlign.Center)
        .borderRadius(99)
        .onClick(() => {
          this.onBack();
        })
      }

      // Left title slot: authentic T3 Code typography
      if (!this.showBackButton &&
        this.insets.formFactor === 'phone' &&
        (this.store.activeTab === 'pullRequests' || this.store.activeTab === 'issues')) {
        // Shared Pulls <-> Issues quiet text switcher (exact original SharedSlotTitle style)
        Row({ space: 14 }) {
          Text(I18n.text('合并请求', 'Pulls'))
            .fontSize(20)
            .fontWeight(this.store.activeTab === 'pullRequests' ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(
              this.store.activeTab === 'pullRequests'
                ? ThemeTokens.textPrimary(this.store.isDark)
                : ThemeTokens.textTertiary(this.store.isDark)
            )
            .onClick(() => {
              this.store.selectTab('pullRequests');
            })

          Text(I18n.text('议题', 'Issues'))
            .fontSize(20)
            .fontWeight(this.store.activeTab === 'issues' ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(
              this.store.activeTab === 'issues'
                ? ThemeTokens.textPrimary(this.store.isDark)
                : ThemeTokens.textTertiary(this.store.isDark)
            )
            .onClick(() => {
              this.store.selectTab('issues');
            })
        }
      } else if (!this.showBackButton && this.store.activeTab === 'threads') {
        if (this.store.activeEnvironment() !== null &&
          (this.store.activeEnvironment()!.status === 'connecting' ||
            this.store.activeEnvironment()!.status === 'reconnecting')) {
          Row({ space: 6 }) {
            LoadingProgress()
              .width(15)
              .height(15)
              .color(ThemeTokens.textSecondary(this.store.isDark))
            Text(I18n.text('正在连接…', 'Connecting…'))
              .fontSize(17)
              .fontWeight(600)
              .fontColor(ThemeTokens.textSecondary(this.store.isDark))
          }
          .onClick(() => {
            this.store.showConnectionsSheet = true;
          })
        } else if (this.store.activeEnvironment() !== null &&
          this.store.activeEnvironment()!.status !== 'connected') {
          Row({ space: 6 }) {
            Row()
              .width(8)
              .height(8)
              .borderRadius(99)
              .backgroundColor(
                this.store.activeEnvironment()!.status === 'auth_error'
                  ? ThemeTokens.dangerText(this.store.isDark)
                  : ThemeTokens.warningText(this.store.isDark)
              )
            Text(
              this.store.activeEnvironment()!.status === 'auth_error'
                ? I18n.text('凭证需重连', 'Auth needed')
                : I18n.text('主机离线', 'Offline')
            )
              .fontSize(16)
              .fontWeight(600)
              .fontColor(ThemeTokens.textSecondary(this.store.isDark))
          }
          .onClick(() => {
            this.store.showConnectionsSheet = true;
          })
        } else {
          this.t3BrandWordmark()
        }
      } else {
        Text(this.screenTitle())
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .letterSpacing(-0.3)
          .fontColor(ThemeTokens.textPrimary(this.store.isDark))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }

      Blank()

      // Right minimal monochrome icon actions (Search, Filter, Environment)
      if (this.store.activeTab === 'threads' ||
        this.store.activeTab === 'pullRequests' ||
        this.store.activeTab === 'issues') {
        Row() {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(18)
            .fontColor([
              this.store.searchBarOpen ||
                (this.store.activeTab === 'threads' && this.store.searchQuery.length > 0) ||
                (this.store.activeTab === 'pullRequests' && this.store.prSearchQuery.length > 0) ||
                (this.store.activeTab === 'issues' && this.store.issueSearchQuery.length > 0)
                ? ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
                : ThemeTokens.textPrimary(this.store.isDark)
            ])
        }
        .width(34)
        .height(34)
        .justifyContent(FlexAlign.Center)
        .borderRadius(99)
        .backgroundColor(
          this.store.searchBarOpen
            ? ThemeTokens.groupedCardBg(this.store.isDark)
            : Color.Transparent
        )
        .onClick(() => {
          MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
            this.store.searchBarOpen = !this.store.searchBarOpen;
            if (!this.store.searchBarOpen) {
              if (this.store.activeTab === 'threads') {
                this.store.searchQuery = '';
              } else if (this.store.activeTab === 'pullRequests') {
                this.store.setPrSearchQuery('');
              } else if (this.store.activeTab === 'issues') {
                this.store.setIssueSearchQuery('');
              }
            }
          });
        })
      }

      if (this.store.activeTab === 'threads') {
        Row() {
          SymbolGlyph($r('sys.symbol.dot_grid_1x2'))
            .fontSize(17)
            .fontColor([
              this.store.filtersBarOpen || this.store.threadFilter !== 'all' || this.store.selectedProjectId.length > 0
                ? ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
                : ThemeTokens.textPrimary(this.store.isDark)
            ])
        }
        .width(34)
        .height(34)
        .justifyContent(FlexAlign.Center)
        .borderRadius(99)
        .backgroundColor(
          this.store.filtersBarOpen
            ? ThemeTokens.groupedCardBg(this.store.isDark)
            : Color.Transparent
        )
        .onClick(() => {
          MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
            this.store.filtersBarOpen = !this.store.filtersBarOpen;
          });
        })
      }

      // Quiet host connection indicator (minimal dot + short host name on wide screens)
      Row({ space: 6 }) {
        Row()
          .width(7)
          .height(7)
          .borderRadius(99)
          .backgroundColor(
            this.envIsHealthy(this.store.activeEnvironment())
              ? ThemeTokens.successText(this.store.isDark)
              : ThemeTokens.warningText(this.store.isDark)
          )
        if (this.insets.widthVp >= 600) {
          Text(this.store.activeEnvironment()?.label ?? '')
            .fontSize(12.5)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            .maxLines(1)
            .constraintSize({ maxWidth: 130 })
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .height(32)
      .padding({ left: 10, right: 10 })
      .borderRadius(99)
      .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
      .onClick(() => {
        this.store.showConnectionsSheet = true;
      })
    }
    .width('100%')
    .padding({
      top: this.insets.statusBarVp + 6,
      bottom: 8,
      left: 16,
      right: 14
    })
    .backgroundColor(ThemeTokens.screenBg(this.store.isDark))
  }
}
