import { I18n } from '../common/I18n';
import { MotionTokens } from '../common/MotionTokens';
import { ThemeTokens } from '../common/ThemeTokens';
import { ProjectInfo, ThreadSummary } from '../model/T3Models';
import { T3AppStore, ThreadFilterKind, ThreadListRowItem } from '../store/T3AppStore';
import { ProjectIconBadge } from '../components/ProjectIconBadge';
import { WindowInsets } from '../components/WindowInsets';

interface FilterChipItem {
  id: ThreadFilterKind;
  zh: string;
  en: string;
}

@ComponentV2
struct ProjectGroupHeaderRow {
  @Param row: ThreadListRowItem = new ThreadListRowItem();
  @Param store: T3AppStore = T3AppStore.instance();
  @Param isFirst: boolean = false;

  build() {
    Row({ space: 7 }) {
      ProjectIconBadge({
        store: this.store,
        projectId: this.row.projectId,
        projectName: this.row.projectName,
        status: 'idle',
        boxSize: 20
      })

      Text(this.row.projectName)
        .fontSize(13)
        .fontWeight(600)
        .fontColor(
          this.row.collapsed
            ? ThemeTokens.textPrimary(this.store.isDark)
            : ThemeTokens.textSecondary(this.store.isDark)
        )
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)

      if (this.row.attentionCount > 0) {
        Text(I18n.text(`${this.row.attentionCount} 待处理`, `${this.row.attentionCount} waiting`))
          .fontSize(10)
          .fontWeight(600)
          .fontColor(ThemeTokens.warningText(this.store.isDark))
          .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
          .borderRadius(99)
          .backgroundColor(ThemeTokens.warningBg(this.store.isDark))
      } else if (this.row.workingCount > 0) {
        Text(I18n.text(`${this.row.workingCount} 运行中`, `${this.row.workingCount} active`))
          .fontSize(10)
          .fontWeight(600)
          .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
          .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
          .borderRadius(99)
          .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))
      }

      Text(String(this.row.headerCount))
        .fontSize(11)
        .fontWeight(FontWeight.Medium)
        .fontColor(ThemeTokens.textTertiary(this.store.isDark))

      SymbolGlyph(this.row.collapsed ? $r('sys.symbol.chevron_right') : $r('sys.symbol.chevron_down'))
        .fontSize(11)
        .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
    }
    .width('100%')
    .padding(
      this.row.collapsed
        ? { left: 11, right: 11, top: 8, bottom: 8 }
        : { left: 6, right: 6, top: 4, bottom: 4 }
    )
    .margin({ top: this.isFirst ? 2 : 9, bottom: this.row.collapsed ? 2 : 3 })
    .borderRadius(this.row.collapsed ? 13 : 9)
    .backgroundColor(this.row.collapsed ? ThemeTokens.cardBg(this.store.isDark) : Color.Transparent)
    .border(
      this.row.collapsed
        ? { width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) }
        : { width: 0, color: Color.Transparent }
    )
    .stateStyles({
      normal: {
        .opacity(1)
      },
      pressed: {
        .opacity(0.75)
      }
    })
    .onClick(() => {
      MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
        this.store.toggleProjectGroupCollapsed(this.row.groupKey);
      });
    })
  }
}

@ComponentV2
struct ThreadListItemRow {
  @Param th: ThreadSummary = new ThreadSummary();
  @Param store: T3AppStore = T3AppStore.instance();
  @Param isSplitList: boolean = false;
  @Param isFirstInGroup: boolean = false;
  @Param isLastInGroup: boolean = false;

  private statusSubtitle(): string {
    if (this.th.status === 'attention') {
      return I18n.text('需要审批', 'Needs approval');
    }
    if (this.th.backgroundTaskCount > 0) {
      return I18n.text(`后台 ${this.th.backgroundTaskCount} 任务`, `${this.th.backgroundTaskCount} bg task(s)`);
    }
    if (this.th.status === 'working') {
      return I18n.text('运行中…', 'Working…');
    }
    return this.th.branch;
  }

  private driverColor(driverOrId: string): string {
    const d = driverOrId.toLowerCase();
    if (d.indexOf('claude') >= 0) {
      return '#D97757';
    }
    if (d.indexOf('codex') >= 0 || d.indexOf('openai') >= 0) {
      return '#10A37F';
    }
    if (d.indexOf('antigravity') >= 0 || d.indexOf('gemini') >= 0) {
      return '#4285F4';
    }
    return ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent);
  }

  private compactModelLabel(): string {
    const model = this.th.modelLabel.length > 0
      ? this.th.modelLabel
      : this.store.resolveModelDisplayName(this.th.modelId, this.th.providerId);
    if (model.length > 0) {
      return model;
    }
    return this.th.providerLabel.length > 0
      ? this.th.providerLabel
      : this.store.resolveProviderDisplayName(this.th.providerId);
  }

  private statusDotColor(): string {
    if (this.th.status === 'attention') {
      return ThemeTokens.warningText(this.store.isDark);
    }
    if (this.th.status === 'error') {
      return ThemeTokens.dangerText(this.store.isDark);
    }
    if (this.th.status === 'settled') {
      return ThemeTokens.successText(this.store.isDark);
    }
    return ThemeTokens.borderColor(this.store.isDark);
  }

  private isSelected(): boolean {
    return this.isSplitList && this.store.selectedThreadId === this.th.id;
  }

  build() {
    Column({ space: 0 }) {
      // Hairline divider between sibling threads inside the same project card
      if (!this.isFirstInGroup) {
        Divider()
          .strokeWidth(0.5)
          .color(ThemeTokens.separatorColor(this.store.isDark))
          .margin({ left: 32, right: 12 })
      }

      Row({ space: 9 }) {
        // Compact status indicator aligned to Line 1
        Row() {
          if (this.th.status === 'working') {
            LoadingProgress()
              .width(12)
              .height(12)
              .color(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
          } else {
            Row()
              .width(this.th.status === 'attention' || this.th.status === 'error' ? 7 : 6)
              .height(this.th.status === 'attention' || this.th.status === 'error' ? 7 : 6)
              .borderRadius(99)
              .backgroundColor(this.statusDotColor())
          }
        }
        .width(14)
        .height(19)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)

        // High-density 2-line editorial body (optional 3rd line ONLY for live attention/working preview)
        Column({ space: 2.5 }) {
          // Line 1: Title + Pin + Timestamp
          Row({ space: 6 }) {
            Text(this.th.title)
              .fontSize(14.5)
              .fontWeight(
                this.th.status === 'attention' || this.th.status === 'working' || this.th.unreadCount > 0
                  ? 600
                  : FontWeight.Medium
              )
              .fontColor(ThemeTokens.textPrimary(this.store.isDark))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            if (this.th.pinned) {
              SymbolGlyph($r('sys.symbol.pin_fill'))
                .fontSize(10.5)
                .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
            }

            Text(this.th.updatedAt)
              .fontSize(11.5)
              .fontColor(ThemeTokens.textTertiary(this.store.isDark))
          }
          .width('100%')

          // Line 2: Unified inline metadata strip (Status/Branch · Driver+Model | PR · Diff)
          Row({ space: 5 }) {
            Text(this.statusSubtitle())
              .fontSize(11.5)
              .fontColor(
                this.th.status === 'attention'
                  ? ThemeTokens.warningText(this.store.isDark)
                  : this.th.status === 'working'
                    ? ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
                    : ThemeTokens.textSecondary(this.store.isDark)
              )
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: '46%' })

            if (this.compactModelLabel().length > 0) {
              Text('·')
                .fontSize(11)
                .fontColor(ThemeTokens.textTertiary(this.store.isDark))

              Row()
                .width(5.5)
                .height(5.5)
                .borderRadius(99)
                .backgroundColor(this.driverColor(this.th.providerDriver || this.th.providerId))

              Text(this.compactModelLabel())
                .fontSize(11.5)
                .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            } else {
              Blank()
            }

            if (this.th.linkedPrNumber > 0) {
              Text(`#${this.th.linkedPrNumber}`)
                .fontSize(10.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                .padding({ left: 5, right: 5, top: 0.5, bottom: 0.5 })
                .borderRadius(5)
                .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
            }

            if (this.th.diffAdded > 0 || this.th.diffRemoved > 0) {
              Row({ space: 3 }) {
                Text(`+${this.th.diffAdded}`)
                  .fontSize(11)
                  .fontColor(ThemeTokens.diffAddText(this.store.isDark))
                Text(`-${this.th.diffRemoved}`)
                  .fontSize(11)
                  .fontColor(ThemeTokens.diffDelText(this.store.isDark))
              }
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          // Optional single-line live preview ONLY for attention/working rows when not compact
          if (!this.store.settings.compactList &&
            (this.th.status === 'attention' || this.th.status === 'working') &&
            this.th.previewText.length > 0) {
            Text(this.th.previewText)
              .fontSize(11.5)
              .fontColor(ThemeTokens.textTertiary(this.store.isDark))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
      .padding({
        left: 11,
        right: 12,
        top: this.store.settings.compactList ? 6 : 8,
        bottom: this.store.settings.compactList ? 6 : 8
      })
    }
    .width('100%')
    .borderRadius({
      topLeft: this.isFirstInGroup ? 14 : 0,
      topRight: this.isFirstInGroup ? 14 : 0,
      bottomLeft: this.isLastInGroup ? 14 : 0,
      bottomRight: this.isLastInGroup ? 14 : 0
    })
    .backgroundColor(
      this.isSelected()
        ? ThemeTokens.navIndicatorBg(this.store.isDark)
        : ThemeTokens.cardBg(this.store.isDark)
    )
    .border({
      width: {
        left: 0.6,
        right: 0.6,
        top: this.isFirstInGroup ? 0.6 : 0,
        bottom: this.isLastInGroup ? 0.6 : 0
      },
      color: ThemeTokens.borderSubtle(this.store.isDark)
    })
    .stateStyles({
      normal: {
        .opacity(1)
      },
      pressed: {
        .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
      }
    })
    .onClick(() => {
      // Zero-lag Frame-0 selection
      this.store.selectThread(this.th.id, !this.isSplitList);
    })
  }
}

/**
 * 120fps High-Density Project-Grouped T3 Code Home / Threads List:
 * - Compact project section headers (icon + name + active badge + count + collapse toggle)
 * - Seamless editorial grouped inset cards with razor-sharp 2-line thread rows (~50vp/row)
 * - ArkUI V2 `Repeat(...).virtualScroll(...)` + native `Refresh` pull-to-refresh + swipe Pin/Archive
 */
@ComponentV2
export struct ThreadsListView {
  @Param store: T3AppStore = T3AppStore.instance();
  @Param insets: WindowInsets = WindowInsets.connect();
  @Param isSplitList: boolean = false;
  @Local isPullRefreshing: boolean = false;
  private listScroller: ListScroller = new ListScroller();

  @Computed
  get threadRows(): ThreadListRowItem[] {
    // Establish explicit ArkUI V2 reactive tracking without mutating @Trace state during build
    const _rev = this.store.threadListRevision;
    const _len = this.store.threads.length;
    const _archLen = this.store.archivedThreads.length;
    const _flt = this.store.threadFilter;
    const _proj = this.store.selectedProjectId;
    const _q = this.store.searchQuery;
    const _lang = this.store.language;
    if (_rev < 0 && _len < 0 && _archLen < 0 && _flt.length < 0 && _proj.length < 0 && _q.length < 0 && _lang.length < 0) {
      return [];
    }
    return this.store.threadListRows();
  }

  private filterChips: FilterChipItem[] = [
    { id: 'all', zh: '全部', en: 'All' },
    { id: 'working', zh: '运行中', en: 'Working' },
    { id: 'attention', zh: '待处理', en: 'Needs input' },
    { id: 'pinned', zh: '已置顶', en: 'Pinned' },
    { id: 'archived', zh: '归档', en: 'Archived' }
  ];

  build() {
    Column({ space: 0 }) {
      // On-demand Search bar (only shown when user taps Search icon in header)
      if (this.store.searchBarOpen || this.store.searchQuery.length > 0) {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(15)
            .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
          TextInput({
            text: this.store.searchQuery,
            placeholder: I18n.text('搜索会话、项目或分支…', 'Search threads, projects, branches…')
          })
            .layoutWeight(1)
            .height(36)
            .fontSize(14)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
            .placeholderColor(ThemeTokens.placeholderColor(this.store.isDark))
            .backgroundColor(Color.Transparent)
            .padding({ left: 0, right: 0 })
            .onChange((val: string) => {
              this.store.searchQuery = val;
            })
          if (this.store.searchQuery.length > 0) {
            SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
              .fontSize(15)
              .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
              .onClick(() => {
                this.store.searchQuery = '';
              })
          }
        }
        .width('calc(100% - 24vp)')
        .height(38)
        .padding({ left: 12, right: 12 })
        .margin({ bottom: 6 })
        .borderRadius(ThemeTokens.RADIUS_SM)
        .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
      }

      // On-demand Filters bar (only shown when toggled or active filter applied)
      if (this.store.filtersBarOpen ||
        this.store.threadFilter !== 'all' ||
        this.store.selectedProjectId.length > 0) {
        Column({ space: 6 }) {
          Scroll() {
            Row({ space: 6 }) {
              ForEach(this.filterChips, (chip: FilterChipItem) => {
                Text(I18n.text(chip.zh, chip.en))
                  .fontSize(12)
                  .fontWeight(this.store.threadFilter === chip.id ? 600 : FontWeight.Regular)
                  .fontColor(
                    this.store.threadFilter === chip.id
                      ? ThemeTokens.prominentActionFg(this.store.isDark)
                      : ThemeTokens.textSecondary(this.store.isDark)
                  )
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .borderRadius(ThemeTokens.RADIUS_PILL)
                  .backgroundColor(
                    this.store.threadFilter === chip.id
                      ? ThemeTokens.prominentActionBg(this.store.isDark)
                      : ThemeTokens.groupedCardBg(this.store.isDark)
                  )
                  .onClick(() => {
                    this.store.setThreadFilter(chip.id);
                  })
              }, (chip: FilterChipItem) => `${chip.id}_${this.store.language}`)
            }
            .padding({ left: 12, right: 12 })
          }
          .align(Alignment.Start)
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')

          Scroll() {
            Row({ space: 6 }) {
              Text(I18n.text('全部项目', 'All projects'))
                .fontSize(11.5)
                .fontWeight(this.store.selectedProjectId === '' ? 600 : FontWeight.Regular)
                .fontColor(
                  this.store.selectedProjectId === ''
                    ? ThemeTokens.textPrimary(this.store.isDark)
                    : ThemeTokens.textSecondary(this.store.isDark)
                )
                .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                .borderRadius(8)
                .backgroundColor(
                  this.store.selectedProjectId === ''
                    ? ThemeTokens.navIndicatorBg(this.store.isDark)
                    : Color.Transparent
                )
                .onClick(() => {
                  this.store.selectedProjectId = '';
                })

              ForEach(this.store.projects, (proj: ProjectInfo) => {
                Text(proj.name)
                  .fontSize(11.5)
                  .fontWeight(this.store.selectedProjectId === proj.id ? 600 : FontWeight.Regular)
                  .fontColor(
                    this.store.selectedProjectId === proj.id
                      ? ThemeTokens.textPrimary(this.store.isDark)
                      : ThemeTokens.textSecondary(this.store.isDark)
                  )
                  .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                  .borderRadius(8)
                  .backgroundColor(
                    this.store.selectedProjectId === proj.id
                      ? ThemeTokens.navIndicatorBg(this.store.isDark)
                      : Color.Transparent
                  )
                  .onClick(() => {
                    this.store.selectedProjectId = this.store.selectedProjectId === proj.id ? '' : proj.id;
                  })
              }, (proj: ProjectInfo) => proj.id)

              Row({ space: 3 }) {
                SymbolGlyph($r('sys.symbol.plus'))
                  .fontSize(11)
                  .fontColor([ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)])
                Text(I18n.text('新建项目', 'New project'))
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
              }
              .padding({ left: 8, right: 9, top: 4, bottom: 4 })
              .borderRadius(8)
              .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))
              .onClick(() => {
                this.store.openNewThreadSheet(true);
              })
            }
            .padding({ left: 12, right: 12 })
          }
          .align(Alignment.Start)
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')
        }
        .padding({ bottom: 6 })
      }

      // Quiet non-blocking background sync strip when cached threads are already visible
      if (this.store.isSyncingShell && this.threadRows.length > 0) {
        Row({ space: 6 }) {
          LoadingProgress()
            .width(12)
            .height(12)
            .color(ThemeTokens.textTertiary(this.store.isDark))
          Text(I18n.text('正在同步增量更新…', 'Syncing updates…'))
            .fontSize(11.5)
            .fontColor(ThemeTokens.textTertiary(this.store.isDark))
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 2, bottom: 4 })
      }

      // Non-blocking archived list sync / error strip when some archived rows are already visible
      if (this.store.threadFilter === 'archived' && this.threadRows.length > 0) {
        if (this.store.isLoadingArchivedThreads) {
          Row({ space: 6 }) {
            LoadingProgress()
              .width(12)
              .height(12)
              .color(ThemeTokens.textTertiary(this.store.isDark))
            Text(I18n.text('正在同步完整归档列表…', 'Syncing full archive…'))
              .fontSize(11.5)
              .fontColor(ThemeTokens.textTertiary(this.store.isDark))
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 2, bottom: 4 })
        } else if (this.store.archivedThreadsError.length > 0) {
          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.exclamationmark_circle'))
              .fontSize(13)
              .fontColor([ThemeTokens.warningText(this.store.isDark)])
            Text(this.store.archivedThreadsError)
              .fontSize(11.5)
              .fontColor(ThemeTokens.warningText(this.store.isDark))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            Text(I18n.text('重试', 'Retry'))
              .fontSize(11.5)
              .fontWeight(600)
              .fontColor(ThemeTokens.warningText(this.store.isDark))
              .padding({ left: 9, right: 9, top: 3, bottom: 3 })
              .borderRadius(99)
              .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
              .border({ width: 0.5, color: ThemeTokens.warningBorder(this.store.isDark) })
              .flexShrink(0)
              .onClick(() => {
                this.store.refreshArchivedThreads(true);
              })
          }
          .width('calc(100% - 24vp)')
          .alignItems(VerticalAlign.Center)
          .padding({ left: 11, right: 9, top: 6, bottom: 6 })
          .margin({ bottom: 4 })
          .borderRadius(10)
          .backgroundColor(ThemeTokens.warningBg(this.store.isDark))
          .border({ width: 0.5, color: ThemeTokens.warningBorder(this.store.isDark) })
        }
      }

      // Main 120fps High-Density Virtualized Project-Grouped Thread List
      if (this.threadRows.length === 0) {
        Column({ space: 10 }) {
          if (this.store.threadFilter === 'archived' && this.store.isLoadingArchivedThreads) {
            LoadingProgress()
              .width(26)
              .height(26)
              .color(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
            Text(I18n.text('正在加载已归档会话…', 'Loading archived threads…'))
              .fontSize(14.5)
              .fontColor(ThemeTokens.textSecondary(this.store.isDark))
          } else if (this.store.threadFilter === 'archived' && this.store.archivedThreadsError.length > 0) {
            SymbolGlyph($r('sys.symbol.exclamationmark_circle'))
              .fontSize(28)
              .fontColor([ThemeTokens.warningText(this.store.isDark)])
            Text(I18n.text('拉取已归档会话失败', 'Failed to load archived threads'))
              .fontSize(15)
              .fontWeight(600)
              .fontColor(ThemeTokens.textPrimary(this.store.isDark))
            Text(this.store.archivedThreadsError)
              .fontSize(12.5)
              .fontColor(ThemeTokens.textSecondary(this.store.isDark))
              .textAlign(TextAlign.Center)
              .padding({ left: 28, right: 28 })
            Row({ space: 10 }) {
              Button(I18n.text('重试', 'Retry'))
                .height(38)
                .fontSize(13.5)
                .fontWeight(FontWeight.Medium)
                .backgroundColor(ThemeTokens.prominentActionBg(this.store.isDark))
                .fontColor(ThemeTokens.prominentActionFg(this.store.isDark))
                .borderRadius(ThemeTokens.RADIUS_PILL)
                .onClick(() => {
                  this.store.refreshArchivedThreads(true);
                })
              Button(I18n.text('返回全部', 'All threads'))
                .height(38)
                .fontSize(13.5)
                .fontWeight(FontWeight.Medium)
                .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
                .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                .borderRadius(ThemeTokens.RADIUS_PILL)
                .onClick(() => {
                  this.store.setThreadFilter('all');
                })
            }
            .margin({ top: 4 })
          } else if (this.store.threadFilter === 'archived' &&
            (this.store.searchQuery.trim().length > 0 || this.store.selectedProjectId.length > 0)) {
            SymbolGlyph($r('sys.symbol.magnifyingglass'))
              .fontSize(28)
              .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
            Text(I18n.text('没有匹配的已归档会话', 'No matching archived threads'))
              .fontSize(15)
              .fontWeight(600)
              .fontColor(ThemeTokens.textPrimary(this.store.isDark))
            Text(I18n.text('清除搜索关键词或项目筛选以查看全部归档会话', 'Clear search or project filters to view all archived threads'))
              .fontSize(12.5)
              .fontColor(ThemeTokens.textSecondary(this.store.isDark))
              .textAlign(TextAlign.Center)
              .padding({ left: 28, right: 28 })
            Button(I18n.text('清除筛选', 'Clear filters'))
              .height(38)
              .fontSize(13.5)
              .fontWeight(FontWeight.Medium)
              .backgroundColor(ThemeTokens.prominentActionBg(this.store.isDark))
              .fontColor(ThemeTokens.prominentActionFg(this.store.isDark))
              .borderRadius(ThemeTokens.RADIUS_PILL)
              .margin({ top: 4 })
              .onClick(() => {
                this.store.searchQuery = '';
                this.store.selectedProjectId = '';
              })
          } else if (this.store.threadFilter === 'archived') {
            SymbolGlyph($r('sys.symbol.archivebox'))
              .fontSize(30)
              .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
            Text(I18n.text('暂无已归档会话', 'No archived threads'))
              .fontSize(15)
              .fontWeight(600)
              .fontColor(ThemeTokens.textPrimary(this.store.isDark))
            Text(I18n.text('在会话列表左滑任意会话即可归档或恢复', 'Swipe left on any thread to archive or restore it'))
              .fontSize(12.5)
              .fontColor(ThemeTokens.textSecondary(this.store.isDark))
              .textAlign(TextAlign.Center)
              .padding({ left: 28, right: 28 })
            Button(I18n.text('返回全部会话', 'Back to all threads'))
              .height(38)
              .fontSize(13.5)
              .fontWeight(FontWeight.Medium)
              .backgroundColor(ThemeTokens.prominentActionBg(this.store.isDark))
              .fontColor(ThemeTokens.prominentActionFg(this.store.isDark))
              .borderRadius(ThemeTokens.RADIUS_PILL)
              .margin({ top: 4 })
              .onClick(() => {
                this.store.setThreadFilter('all');
              })
          } else if (this.store.isSyncingShell) {
            LoadingProgress()
              .width(26)
              .height(26)
              .color(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
            Text(I18n.text('正在同步会话列表…', 'Syncing threads…'))
              .fontSize(14.5)
              .fontColor(ThemeTokens.textSecondary(this.store.isDark))
          } else if (this.store.environments.length === 0 || this.store.activeEnvironment() === null) {
            SymbolGlyph($r('sys.symbol.link'))
              .fontSize(30)
              .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
            Text(I18n.text('尚未连接主机', 'No host connected'))
              .fontSize(15)
              .fontWeight(600)
              .fontColor(ThemeTokens.textPrimary(this.store.isDark))
            Text(I18n.text('通过局域网自动发现、扫码配对或 T3 账号连接你的电脑', 'Connect via LAN discovery, QR scan, or your T3 account'))
              .fontSize(12.5)
              .fontColor(ThemeTokens.textSecondary(this.store.isDark))
              .textAlign(TextAlign.Center)
              .padding({ left: 28, right: 28 })
            Button(I18n.text('连接主机', 'Connect host'))
              .height(38)
              .fontSize(13.5)
              .fontWeight(FontWeight.Medium)
              .backgroundColor(ThemeTokens.prominentActionBg(this.store.isDark))
              .fontColor(ThemeTokens.prominentActionFg(this.store.isDark))
              .borderRadius(ThemeTokens.RADIUS_PILL)
              .margin({ top: 4 })
              .onClick(() => {
                this.store.showConnectionsSheet = true;
              })
          } else {
            SymbolGlyph($r('sys.symbol.ellipsis_message'))
              .fontSize(28)
              .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
            Text(I18n.text('暂无会话', 'No threads'))
              .fontSize(14.5)
              .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            Row({ space: 10 }) {
              Button(I18n.text('新建会话', 'New thread'))
                .height(38)
                .fontSize(13.5)
                .fontWeight(FontWeight.Medium)
                .backgroundColor(ThemeTokens.prominentActionBg(this.store.isDark))
                .fontColor(ThemeTokens.prominentActionFg(this.store.isDark))
                .borderRadius(ThemeTokens.RADIUS_PILL)
                .onClick(() => {
                  this.store.openNewThreadSheet(false);
                })
              Button(I18n.text('新建项目', 'New project'))
                .height(38)
                .fontSize(13.5)
                .fontWeight(FontWeight.Medium)
                .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
                .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                .borderRadius(ThemeTokens.RADIUS_PILL)
                .onClick(() => {
                  this.store.openNewThreadSheet(true);
                })
            }
            .margin({ top: 4 })
          }
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        Refresh({ refreshing: $$this.isPullRefreshing }) {
          List({ space: 0, scroller: this.listScroller }) {
            Repeat<ThreadListRowItem>(this.threadRows)
              .each((ri: RepeatItem<ThreadListRowItem>) => {
                ListItem() {
                  if (ri.item.kind === 'header') {
                    ProjectGroupHeaderRow({
                      row: ri.item,
                      store: this.store,
                      isFirst: ri.index === 0
                    })
                  } else if (ri.item.thread !== null) {
                    ThreadListItemRow({
                      th: ri.item.thread,
                      store: this.store,
                      isSplitList: this.isSplitList,
                      isFirstInGroup: ri.item.isFirstInGroup,
                      isLastInGroup: ri.item.isLastInGroup
                    })
                  }
                }
                .padding({ left: 12, right: 12 })
                .swipeAction(
                  ri.item.kind === 'thread' && ri.item.thread !== null
                    ? { end: this.threadSwipeActions(ri.item.thread) }
                    : undefined
                )
              })
              .key((row: ThreadListRowItem) => row.key)
              .virtualScroll({ totalCount: this.threadRows.length, reusable: false })
          }
          .width('100%')
          .height('100%')
          .cachedCount(6)
          .contentEndOffset(this.insets.formFactor === 'phone' ? 96 : 24)
          .edgeEffect(EdgeEffect.Spring)
          .scrollBar(BarState.Off)
        }
        .width('100%')
        .layoutWeight(1)
        .onRefreshing(() => {
          this.isPullRefreshing = true;
          this.store.manualRefreshThreads().finally(() => {
            this.isPullRefreshing = false;
          });
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.isSplitList ? ThemeTokens.drawerBg(this.store.isDark) : ThemeTokens.screenBg(this.store.isDark))
  }

  @Builder
  private threadSwipeActions(th: ThreadSummary | null) {
    if (th !== null) {
      Row({ space: 4 }) {
        if (!th.archived) {
          Button(th.pinned ? I18n.text('取消置顶', 'Unpin') : I18n.text('置顶', 'Pin'))
            .type(ButtonType.Normal)
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
            .backgroundColor(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
            .borderRadius(8)
            .height(36)
            .padding({ left: 10, right: 10 })
            .onClick(() => {
              try {
                this.listScroller.closeAllSwipeActions();
              } catch (_e) {}
              const tid = th.id;
              setTimeout(() => {
                this.store.togglePinThread(tid);
              }, 24);
            })
        }

        Button(th.archived ? I18n.text('恢复', 'Restore') : I18n.text('归档', 'Archive'))
          .type(ButtonType.Normal)
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(ThemeTokens.warningSolidFg(this.store.isDark))
          .backgroundColor(ThemeTokens.warningSolidBg(this.store.isDark))
          .borderRadius(8)
          .height(36)
          .padding({ left: 10, right: 10 })
          .onClick(() => {
            try {
              this.listScroller.closeAllSwipeActions();
            } catch (_e) {}
            const tid = th.id;
            setTimeout(() => {
              this.store.toggleArchiveThread(tid);
            }, 24);
          })
      }
      .padding({ left: 6, right: 4 })
    }
  }
}
