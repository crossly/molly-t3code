import { BreakpointSystem } from '../common/BreakpointSystem';
import { I18n } from '../common/I18n';
import { MotionTokens } from '../common/MotionTokens';
import { ThemeTokens } from '../common/ThemeTokens';
import { WorkspaceTabId } from '../model/T3Models';
import { T3AppStore } from '../store/T3AppStore';
import { WindowInsets } from './WindowInsets';

interface NavTabMeta {
  id: WorkspaceTabId;
  icon: Resource;
  zh: string;
  en: string;
  badgeCount: number;
}

/**
 * Authentic T3 Code Android FloatingWorkspaceTabs + Material 3 Squircle Compose FAB:
 * - Monochrome frosted neutral pill (#FAFAFA light / #1A1B1B dark)
 * - Neutral indicator pill behind selected tab (high-contrast monochrome icon/label, NOT bright purple!)
 * - Material 3 squircle Compose FAB (borderRadius 16, primary blue #1B4ED8 / #346BF1)
 */
@ComponentV2
export struct PhoneWorkspaceBottomNav {
  @Param store: T3AppStore = T3AppStore.instance();
  @Param insets: WindowInsets = WindowInsets.connect();
  @Event onNewThread: () => void = () => {};

  private tabs(): NavTabMeta[] {
    const sharedTab = this.store.sharedPrIssueTab;
    return [
      {
        id: 'threads',
        icon: $r('sys.symbol.ellipsis_message'),
        zh: '会话',
        en: 'Chats',
        badgeCount: this.store.attentionCount()
      },
      {
        id: sharedTab,
        icon: sharedTab === 'issues' ? $r('sys.symbol.exclamationmark_circle') : $r('sys.symbol.link'),
        zh: sharedTab === 'issues' ? '议题' : 'PR',
        en: sharedTab === 'issues' ? 'Issues' : 'Pulls',
        badgeCount: 0
      },
      {
        id: 'usage',
        icon: $r('sys.symbol.doc_text'),
        zh: '用量',
        en: 'Usage',
        badgeCount: 0
      },
      {
        id: 'settings',
        icon: $r('sys.symbol.gearshape'),
        zh: '设置',
        en: 'Settings',
        badgeCount: 0
      }
    ];
  }

  private isTabSelected(tabId: WorkspaceTabId): boolean {
    if (this.store.activeTab === tabId) {
      return true;
    }
    if ((tabId === 'pullRequests' || tabId === 'issues') &&
      (this.store.activeTab === 'pullRequests' || this.store.activeTab === 'issues')) {
      return true;
    }
    return false;
  }

  @Builder
  private tabItem(item: NavTabMeta) {
    Column({ space: 2 }) {
      Stack({ alignContent: Alignment.TopEnd }) {
        SymbolGlyph(item.icon)
          .fontSize(19)
          .fontColor([
            this.isTabSelected(item.id)
              ? ThemeTokens.textPrimary(this.store.isDark)
              : ThemeTokens.textSecondary(this.store.isDark)
          ])
        if (item.badgeCount > 0) {
          Row()
            .width(7)
            .height(7)
            .borderRadius(99)
            .backgroundColor(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
            .offset({ x: 4, y: -2 })
        }
      }
      Text(I18n.text(item.zh, item.en))
        .fontSize(10.5)
        .fontWeight(this.isTabSelected(item.id) ? 600 : FontWeight.Regular)
        .fontColor(
          this.isTabSelected(item.id)
            ? ThemeTokens.textPrimary(this.store.isDark)
            : ThemeTokens.textSecondary(this.store.isDark)
        )
        .maxLines(1)
    }
    .layoutWeight(1)
    .height(46)
    .justifyContent(FlexAlign.Center)
    .borderRadius(ThemeTokens.RADIUS_PILL)
    .backgroundColor(
      this.isTabSelected(item.id)
        ? ThemeTokens.navIndicatorBg(this.store.isDark)
        : Color.Transparent
    )
    .onClick(() => {
      this.store.selectTab(item.id);
    })
  }

  build() {
    if (this.insets.keyboardHeightVp > 80) {
      Blank().height(0)
    } else if (this.store.settings.floatingTabs) {
      Row({ space: 12 }) {
        Row({ space: 2 }) {
          ForEach(this.tabs(), (item: NavTabMeta) => {
            this.tabItem(item)
          }, (item: NavTabMeta) => `${item.id}_${item.badgeCount}_${this.store.language}`)
        }
        .layoutWeight(1)
        .height(56)
        .padding({ left: 5, right: 5 })
        .borderRadius(ThemeTokens.RADIUS_PILL)
        .backgroundEffect(ThemeTokens.glassPill(this.store.isDark))
        .border({ width: 0.6, color: ThemeTokens.borderColor(this.store.isDark) })
        .shadow({
          radius: 18,
          color: this.store.isDark ? '#70000000' : '#1A000000',
          offsetX: 0,
          offsetY: 6
        })

        // Authentic Android T3 Code Material 3 squircle Compose FAB (borderRadius: 16)
        Button({ type: ButtonType.Normal }) {
          SymbolGlyph($r('sys.symbol.plus'))
            .fontSize(22)
            .fontColor(['#FFFFFF'])
        }
        .width(56)
        .height(56)
        .borderRadius(16)
        .backgroundColor(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
        .shadow({
          radius: 14,
          color: this.store.isDark ? '#55000000' : '#281B4ED8',
          offsetX: 0,
          offsetY: 5
        })
        .onClick(() => {
          this.onNewThread();
        })
      }
      .width('100%')
      .padding({
        left: 16 + this.insets.leftInsetVp,
        right: 16 + this.insets.rightInsetVp,
        bottom: Math.max(10, this.insets.navBarVp + 6)
      })
    } else {
      Row({ space: 4 }) {
        ForEach(this.tabs(), (item: NavTabMeta) => {
          this.tabItem(item)
        }, (item: NavTabMeta) => `dock_${item.id}_${item.badgeCount}_${this.store.language}`)
      }
      .width('100%')
      .padding({
        left: 10,
        right: 10,
        top: 6,
        bottom: Math.max(10, this.insets.navBarVp + 4)
      })
      .backgroundEffect(ThemeTokens.glassSurface(this.store.isDark))
      .border({ width: { top: 0.6 }, color: ThemeTokens.borderColor(this.store.isDark) })
    }
  }
}

/**
 * Authentic T3 Code Android 72vp Monochrome Navigation Rail / Expandable Sidebar
 * for WidePhone (Pura X 16:10), Foldable (Mate X), and Tablet / 2-in-1.
 */
@ComponentV2
export struct SideWorkspaceRail {
  @Param store: T3AppStore = T3AppStore.instance();
  @Param insets: WindowInsets = WindowInsets.connect();
  @Event onNewThread: () => void = () => {};

  private railTabs(): NavTabMeta[] {
    const items: NavTabMeta[] = [
      {
        id: 'threads',
        icon: $r('sys.symbol.ellipsis_message'),
        zh: '会话',
        en: 'Threads',
        badgeCount: this.store.attentionCount()
      },
      {
        id: 'pullRequests',
        icon: $r('sys.symbol.link'),
        zh: '合并请求',
        en: 'Pulls',
        badgeCount: 0
      },
      {
        id: 'issues',
        icon: $r('sys.symbol.exclamationmark_circle'),
        zh: '议题',
        en: 'Issues',
        badgeCount: 0
      }
    ];
    if (this.store.settings.showWorkflowsTab && this.store.workflows.length > 0) {
      items.push({
        id: 'workflows',
        icon: $r('sys.symbol.wand_and_stars'),
        zh: '工作流',
        en: 'Workflows',
        badgeCount: 0
      });
    }
    items.push({
      id: 'usage',
      icon: $r('sys.symbol.doc_text'),
      zh: '用量',
      en: 'Usage',
      badgeCount: 0
    });
    return items;
  }

  private isSidebarExpandedEffective(): boolean {
    return this.store.sidebarExpanded &&
      BreakpointSystem.canExpandSidebar(this.insets.formFactor, this.insets.widthVp, this.insets.usesSplitView);
  }

  private railWidth(): number {
    return BreakpointSystem.activeRailWidth(
      this.insets.formFactor,
      this.insets.widthVp,
      this.insets.usesSplitView,
      this.store.sidebarExpanded
    );
  }

  @Builder
  private railItem(item: NavTabMeta) {
    Row({ space: 10 }) {
      Stack({ alignContent: Alignment.TopEnd }) {
        SymbolGlyph(item.icon)
          .fontSize(19)
          .fontColor([
            this.store.activeTab === item.id
              ? ThemeTokens.textPrimary(this.store.isDark)
              : ThemeTokens.textSecondary(this.store.isDark)
          ])
        if (item.badgeCount > 0) {
          Row()
            .width(7)
            .height(7)
            .borderRadius(99)
            .backgroundColor(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
            .offset({ x: 4, y: -2 })
        }
      }
      if (this.isSidebarExpandedEffective()) {
        Text(I18n.text(item.zh, item.en))
          .fontSize(14)
          .fontWeight(this.store.activeTab === item.id ? 600 : FontWeight.Regular)
          .fontColor(
            this.store.activeTab === item.id
              ? ThemeTokens.textPrimary(this.store.isDark)
              : ThemeTokens.textSecondary(this.store.isDark)
          )
          .layoutWeight(1)
          .maxLines(1)
      }
    }
    .width('100%')
    .height(42)
    .padding({ left: this.isSidebarExpandedEffective() ? 12 : 0, right: this.isSidebarExpandedEffective() ? 10 : 0 })
    .justifyContent(this.isSidebarExpandedEffective() ? FlexAlign.Start : FlexAlign.Center)
    .borderRadius(ThemeTokens.RADIUS_SM)
    .backgroundColor(
      this.store.activeTab === item.id
        ? ThemeTokens.navIndicatorBg(this.store.isDark)
        : Color.Transparent
    )
    .onClick(() => {
      this.store.selectTab(item.id);
    })
  }

  build() {
    Column({ space: 8 }) {
      // Minimal monochrome T3 brand trigger (tap to expand/collapse rail when width permits)
      Row({ space: 8 }) {
        Text('T3')
          .fontSize(17)
          .fontWeight(FontWeight.Bolder)
          .letterSpacing(-0.6)
          .fontColor(ThemeTokens.textPrimary(this.store.isDark))
        if (this.isSidebarExpandedEffective()) {
          Text('Code')
            .fontSize(17)
            .fontWeight(FontWeight.Regular)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            .layoutWeight(1)
        }
      }
      .width('100%')
      .height(36)
      .padding({ left: this.isSidebarExpandedEffective() ? 10 : 0 })
      .justifyContent(this.isSidebarExpandedEffective() ? FlexAlign.Start : FlexAlign.Center)
      .onClick(() => {
        if (!BreakpointSystem.canExpandSidebar(this.insets.formFactor, this.insets.widthVp, this.insets.usesSplitView)) {
          this.store.sidebarExpanded = false;
          return;
        }
        MotionTokens.animateSmooth(this.store.settings.reduceMotion, () => {
          this.store.sidebarExpanded = !this.store.sidebarExpanded;
        });
      })

      // Prominent New Thread squircle button (T3 Blue)
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.plus'))
          .fontSize(18)
          .fontColor(['#FFFFFF'])
        if (this.isSidebarExpandedEffective()) {
          Text(I18n.text('新建会话', 'New thread'))
            .fontSize(13.5)
            .fontWeight(600)
            .fontColor('#FFFFFF')
        }
      }
      .width(this.isSidebarExpandedEffective() ? '100%' : 44)
      .height(44)
      .justifyContent(FlexAlign.Center)
      .borderRadius(14)
      .backgroundColor(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
      .onClick(() => {
        this.onNewThread();
      })

      // Primary navigation items (scrollable so RESIZE keyboard never overflows the rail)
      Scroll() {
        Column({ space: 3 }) {
          ForEach(this.railTabs(), (item: NavTabMeta) => {
            this.railItem(item)
          }, (item: NavTabMeta) => `rail_${item.id}_${item.badgeCount}_${this.isSidebarExpandedEffective()}_${this.store.language}`)
        }
        .width('100%')
      }
      .width('100%')
      .layoutWeight(1)
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .margin({ top: 4 })

      // Bottom account & settings
      Row({ space: 8 }) {
        Row()
          .width(8)
          .height(8)
          .borderRadius(99)
          .backgroundColor(
            this.store.activeEnvironment()?.status === 'connected'
              ? ThemeTokens.successText(this.store.isDark)
              : ThemeTokens.warningText(this.store.isDark)
          )
        if (this.isSidebarExpandedEffective()) {
          Text(this.store.activeEnvironment()?.label ?? 'Offline')
            .fontSize(12)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
      }
      .width('100%')
      .height(36)
      .padding({ left: this.isSidebarExpandedEffective() ? 12 : 0, right: this.isSidebarExpandedEffective() ? 10 : 0 })
      .justifyContent(this.isSidebarExpandedEffective() ? FlexAlign.Start : FlexAlign.Center)
      .borderRadius(ThemeTokens.RADIUS_SM)
      .onClick(() => {
        this.store.showConnectionsSheet = true;
      })

      this.railItem({
        id: 'settings',
        icon: $r('sys.symbol.gearshape'),
        zh: '设置',
        en: 'Settings',
        badgeCount: 0
      })

      if (this.insets.formFactor === 'widePhone') {
        Row() {
          SymbolGlyph($r('sys.symbol.arrow_left_arrow_right'))
            .fontSize(14)
            .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
        }
        .width(36)
        .height(30)
        .justifyContent(FlexAlign.Center)
        .borderRadius(ThemeTokens.RADIUS_XS)
        .onClick(() => {
          MotionTokens.animateSmooth(this.store.settings.reduceMotion, () => {
            this.insets.toggleSideNavEdge();
          });
        })
      }
    }
    .width(this.railWidth())
    .height('100%')
    .padding({
      top: this.insets.statusBarVp + 8,
      bottom: this.insets.keyboardHeightVp > 0 ? 6 : Math.max(12, this.insets.navBarVp + 8),
      left: 10,
      right: 10
    })
    .backgroundColor(ThemeTokens.drawerBg(this.store.isDark))
    .border({
      width: {
        right: this.insets.sideNavEdge === 'left' ? 0.6 : 0,
        left: this.insets.sideNavEdge === 'right' ? 0.6 : 0
      },
      color: ThemeTokens.borderSubtle(this.store.isDark)
    })
  }
}
