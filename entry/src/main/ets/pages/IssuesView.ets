import { I18n } from '../common/I18n';
import { ThemeTokens } from '../common/ThemeTokens';
import { MarkdownView } from '../components/MarkdownView';
import { WindowInsets } from '../components/WindowInsets';
import { IssueItem, ReviewComment } from '../model/T3Models';
import { T3AppStore } from '../store/T3AppStore';

interface IssueFilterOption {
  id: 'all' | 'open' | 'in_progress' | 'closed';
  zh: string;
  en: string;
}

@ComponentV2
export struct IssuesListView {
  @Param store: T3AppStore = T3AppStore.instance();
  @Param insets: WindowInsets = WindowInsets.connect();
  @Param isSplitList: boolean = false;
  @Local isPullRefreshing: boolean = false;

  @Computed
  get filteredIss(): IssueItem[] {
    const _len = this.store.issues.length;
    const _st = this.store.issueFilterState;
    const _q = this.store.issueSearchQuery;
    const _p = this.store.selectedProjectId;
    if (_len < 0 && _st.length < 0 && _q.length < 0 && _p.length < 0) {
      return [];
    }
    return this.store.filteredIssues();
  }

  private filters: IssueFilterOption[] = [
    { id: 'all', zh: '全部', en: 'All' },
    { id: 'open', zh: '待处理', en: 'Open' },
    { id: 'in_progress', zh: '进行中', en: 'Active' },
    { id: 'closed', zh: '已关闭', en: 'Closed' }
  ];

  aboutToAppear(): void {
    const env = this.store.activeEnvironment();
    if (env !== null && env.status === 'connected') {
      this.store.refreshIssues(this.store.issueFilterState, false).catch((_e: Error) => {});
    }
  }

  private stateDotColor(iss: IssueItem): string {
    if (iss.state === 'closed') {
      return ThemeTokens.purpleText(this.store.isDark);
    }
    if (iss.priority === 'urgent') {
      return ThemeTokens.dangerText(this.store.isDark);
    }
    if (iss.priority === 'high' || iss.state === 'in_progress') {
      return ThemeTokens.warningText(this.store.isDark);
    }
    return ThemeTokens.successText(this.store.isDark);
  }

  build() {
    Column({ space: 6 }) {
      // Collapsible Issues Search Bar (responds to WorkspaceHeader magnifying glass!)
      if (this.store.searchBarOpen || this.store.issueSearchQuery.length > 0) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(14)
            .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
          TextInput({
            text: this.store.issueSearchQuery,
            placeholder: I18n.text('搜索议题编号、标题或仓库…', 'Search issues by key, title, repo…')
          })
            .layoutWeight(1)
            .height(34)
            .fontSize(13)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
            .placeholderColor(ThemeTokens.textTertiary(this.store.isDark))
            .backgroundColor(Color.Transparent)
            .padding({ left: 2, right: 2 })
            .onChange((v: string) => {
              this.store.setIssueSearchQuery(v);
            })
          if (this.store.issueSearchQuery.length > 0) {
            SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
              .fontSize(15)
              .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
              .onClick(() => {
                this.store.setIssueSearchQuery('');
              })
          }
        }
        .width('calc(100% - 24vp)')
        .height(36)
        .padding({ left: 10, right: 10 })
        .margin({ top: 2 })
        .borderRadius(10)
        .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
      }

      Row({ space: 6 }) {
        Scroll() {
          Row({ space: 6 }) {
            ForEach(this.filters, (opt: IssueFilterOption) => {
              Text(I18n.text(opt.zh, opt.en))
                .fontSize(12)
                .fontWeight(this.store.issueFilterState === opt.id ? 600 : FontWeight.Regular)
                .fontColor(
                  this.store.issueFilterState === opt.id
                    ? ThemeTokens.prominentActionFg(this.store.isDark)
                    : ThemeTokens.textSecondary(this.store.isDark)
                )
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .borderRadius(ThemeTokens.RADIUS_PILL)
                .backgroundColor(
                  this.store.issueFilterState === opt.id
                    ? ThemeTokens.prominentActionBg(this.store.isDark)
                    : ThemeTokens.groupedCardBg(this.store.isDark)
                )
                .onClick(() => {
                  this.store.issueFilterState = opt.id;
                  this.store.refreshIssues(opt.id, false).catch((_e: Error) => {});
                })
            }, (opt: IssueFilterOption) => `${opt.id}_${this.store.issueFilterState}_${this.store.language}`)
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .layoutWeight(1)

        Row({ space: 4 }) {
          if (this.store.isLoadingIssues) {
            LoadingProgress()
              .width(12)
              .height(12)
              .color(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
          } else {
            SymbolGlyph($r('sys.symbol.arrow_clockwise'))
              .fontSize(13)
              .fontColor([ThemeTokens.textSecondary(this.store.isDark)])
          }
          Text(I18n.text('刷新', 'Refresh'))
            .fontSize(11.5)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
        }
        .height(28)
        .padding({ left: 9, right: 9 })
        .borderRadius(99)
        .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
        .onClick(() => {
          this.store.refreshIssues(this.store.issueFilterState, true).catch((_e: Error) => {});
        })
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 4, bottom: 2 })

      if (this.store.issueError.length > 0) {
        Text(this.store.issueError)
          .fontSize(11.5)
          .fontColor(ThemeTokens.dangerText(this.store.isDark))
          .width('100%')
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .backgroundColor(ThemeTokens.dangerBg(this.store.isDark))
      }

      if (this.store.isLoadingIssues && this.filteredIss.length === 0) {
        Column({ space: 10 }) {
          LoadingProgress()
            .width(24)
            .height(24)
            .color(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
          Text(I18n.text('正在拉取议题列表…', 'Loading issues…'))
            .fontSize(13)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.filteredIss.length === 0) {
        Column({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.exclamationmark_circle'))
            .fontSize(28)
            .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
          Text(I18n.text('暂无议题', 'No issues'))
            .fontSize(14.5)
            .fontWeight(600)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
          Text(
            this.store.issueStatusHint.length > 0
              ? this.store.issueStatusHint
              : I18n.text('当前筛选条件下没有匹配的议题，点击刷新可重新同步 GitHub / Linear / Jira', 'No matching issues. Tap Refresh to sync GitHub / Linear / Jira.')
          )
            .fontSize(12)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            .textAlign(TextAlign.Center)
            .padding({ left: 26, right: 26 })
          Button(I18n.text('重新同步', 'Refresh'))
            .height(34)
            .fontSize(12.5)
            .fontColor(ThemeTokens.prominentActionFg(this.store.isDark))
            .backgroundColor(ThemeTokens.prominentActionBg(this.store.isDark))
            .borderRadius(ThemeTokens.RADIUS_PILL)
            .margin({ top: 4 })
            .onClick(() => {
              this.store.refreshIssues(this.store.issueFilterState, true).catch((_e: Error) => {});
            })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        Refresh({ refreshing: $$this.isPullRefreshing }) {
          List({ space: 2 }) {
            Repeat<IssueItem>(this.filteredIss)
              .each((ri: RepeatItem<IssueItem>) => {
                ListItem() {
                  this.issueRow(ri.item)
                }
              })
              .key((iss: IssueItem) => iss.id)
              .virtualScroll({ totalCount: this.filteredIss.length, reusable: false })
          }
          .width('100%')
          .height('100%')
          .cachedCount(5)
          .padding({ left: 6, right: 6 })
          .edgeEffect(EdgeEffect.Spring)
          .scrollBar(BarState.Off)
          .contentEndOffset(this.insets.formFactor === 'phone' ? 96 : 20)
        }
        .width('100%')
        .layoutWeight(1)
        .onRefreshing(() => {
          this.isPullRefreshing = true;
          this.store.refreshIssues(this.store.issueFilterState, true).finally(() => {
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
  private issueRow(iss: IssueItem) {
    Row({ space: 10 }) {
      Row()
        .width(8)
        .height(8)
        .borderRadius(99)
        .backgroundColor(this.stateDotColor(iss))
        .margin({ top: 6 })

      Column({ space: 3 }) {
        Row({ space: 6 }) {
          Text(iss.title)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text(iss.updatedAt)
            .fontSize(11.5)
            .fontColor(ThemeTokens.textTertiary(this.store.isDark))
        }
        .width('100%')

        Row({ space: 6 }) {
          Text(iss.displayKey || iss.key)
            .fontSize(11.5)
            .fontFamily('monospace')
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
          Text(iss.repo)
            .fontSize(11.5)
            .fontColor(ThemeTokens.textTertiary(this.store.isDark))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (iss.commentsCount > 0) {
            Text(`${iss.commentsCount} 💬`)
              .fontSize(10.5)
              .fontColor(ThemeTokens.textTertiary(this.store.isDark))
          }
          if (iss.linkedThreadId.length > 0) {
            Text(I18n.text('已关联', 'Linked'))
              .fontSize(10.5)
              .fontColor(ThemeTokens.successText(this.store.isDark))
          }
        }
        .width('100%')
      }
      .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ left: 12, right: 12, top: 9, bottom: 9 })
    .borderRadius(12)
    .backgroundColor(
      this.isSplitList && this.store.selectedIssueId === iss.id
        ? ThemeTokens.threadSelectedBg(this.store.isDark)
        : Color.Transparent
    )
    .stateStyles({
      normal: {
        .scale({ x: 1, y: 1 })
      },
      pressed: {
        .scale(this.store.settings.reduceMotion ? { x: 1, y: 1 } : { x: 0.988, y: 0.988 })
        .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
      }
    })
    .onClick(() => {
      this.store.selectIssue(iss.id, !this.isSplitList);
    })
  }
}

@ComponentV2
export struct IssueDetailView {
  @Param store: T3AppStore = T3AppStore.instance();
  @Param insets: WindowInsets = WindowInsets.connect();
  @Param showBackButton: boolean = false;
  @Event onBack: () => void = () => {};
  @Local commentDraft: string = '';
  @Local isSubmitting: boolean = false;

  @Computed
  get activeIss(): IssueItem | null {
    return this.store.activeIssue();
  }

  private async postComment(): Promise<void> {
    const iss = this.activeIss;
    if (iss === null || this.isSubmitting || this.commentDraft.trim().length === 0) {
      return;
    }
    this.isSubmitting = true;
    try {
      const ok = await this.store.submitIssueComment(iss.id, this.commentDraft);
      if (ok) {
        this.commentDraft = '';
      }
    } finally {
      this.isSubmitting = false;
    }
  }

  build() {
    Column() {
      Row({ space: 6 }) {
        if (this.showBackButton) {
          Row() {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(18)
              .fontColor([ThemeTokens.textPrimary(this.store.isDark)])
          }
          .width(30)
          .height(30)
          .justifyContent(FlexAlign.Center)
          .borderRadius(99)
          .onClick(() => {
            this.onBack();
          })
        }
        Column({ space: 1 }) {
          Text(this.activeIss?.displayKey || this.activeIss?.key || 'Issue')
            .fontSize(14.5)
            .fontWeight(600)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
          if ((this.activeIss?.repo ?? '').length > 0) {
            Text(this.activeIss?.repo ?? '')
              .fontSize(11)
              .fontColor(ThemeTokens.textTertiary(this.store.isDark))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if ((this.activeIss?.url ?? '').length > 0) {
          Button(I18n.text('网页', 'Web'))
            .height(28)
            .fontSize(11.5)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
            .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
            .borderRadius(ThemeTokens.RADIUS_PILL)
            .onClick(() => {
              const u = this.activeIss?.url ?? '';
              if (u.length > 0) {
                this.store.openExternalUrl(u);
              }
            })
        }
      }
      .width('100%')
      .padding({
        top: this.showBackButton ? this.insets.statusBarVp + 4 : 8,
        bottom: 7,
        left: 10,
        right: 10
      })
      .border({ width: { bottom: 0.5 }, color: ThemeTokens.borderSubtle(this.store.isDark) })

      if (this.activeIss !== null) {
        Scroll() {
          Column({ space: 10 }) {
            Column({ space: 8 }) {
              Text(this.activeIss.title)
                .fontSize(15.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                .width('100%')

              if (this.activeIss.labels.length > 0 || this.activeIss.author.length > 0) {
                Flex({ wrap: FlexWrap.Wrap }) {
                  if (this.activeIss.author.length > 0) {
                    Text(`@${this.activeIss.author}`)
                      .fontSize(11)
                      .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                      .margin({ right: 6, bottom: 4 })
                  }
                  ForEach(this.activeIss.labels, (lbl: string) => {
                    Text(lbl)
                      .fontSize(10.5)
                      .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                      .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                      .margin({ right: 5, bottom: 4 })
                      .borderRadius(6)
                      .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
                  }, (lbl: string) => lbl)
                }
                .width('100%')
              }

              if (this.store.isLoadingIssueDetail && this.activeIss.body.length === 0) {
                Row({ space: 6 }) {
                  LoadingProgress()
                    .width(14)
                    .height(14)
                    .color(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
                  Text(I18n.text('正在加载议题详情…', 'Loading issue details…'))
                    .fontSize(12)
                    .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                }
                .width('100%')
              } else if (this.activeIss.body.length > 0) {
                MarkdownView({
                  text: this.activeIss.body,
                  store: this.store,
                  insets: this.insets,
                  fontSize: 13.5
                })
              } else {
                Text(I18n.text('暂无议题详情描述', 'No issue description'))
                  .fontSize(12.5)
                  .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                  .width('100%')
              }

              if (this.activeIss.linkedThreadId.length > 0) {
                Button(I18n.text('打开关联会话', 'Open linked thread'))
                  .width('100%')
                  .height(38)
                  .fontSize(13.5)
                  .fontWeight(600)
                  .fontColor(ThemeTokens.prominentActionFg(this.store.isDark))
                  .backgroundColor(ThemeTokens.prominentActionBg(this.store.isDark))
                  .borderRadius(10)
                  .onClick(() => {
                    const tid = this.activeIss?.linkedThreadId ?? '';
                    if (tid.length > 0) {
                      this.store.activeTab = 'threads';
                      this.store.selectThread(tid, true);
                    }
                  })
              } else {
                Button(I18n.text('分配给 Agent 处理', 'Start agent thread'))
                  .width('100%')
                  .height(38)
                  .fontSize(13.5)
                  .fontWeight(600)
                  .fontColor(ThemeTokens.prominentActionFg(this.store.isDark))
                  .backgroundColor(ThemeTokens.prominentActionBg(this.store.isDark))
                  .borderRadius(10)
                  .onClick(() => {
                    if (this.activeIss !== null) {
                      this.store.startThreadFromIssue(this.activeIss).catch((_e: Error) => {});
                    }
                  })
              }
            }
            .width('100%')
            .padding(12)
            .borderRadius(14)
            .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))

            if (this.activeIss.comments.length > 0) {
              Column({ space: 6 }) {
                Text(I18n.text(`评论 (${this.activeIss.comments.length})`, `Comments (${this.activeIss.comments.length})`))
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                  .width('100%')

                ForEach(this.activeIss.comments, (c: ReviewComment) => {
                  Column({ space: 4 }) {
                    Row() {
                      Text(c.author)
                        .fontSize(12)
                        .fontWeight(600)
                        .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                      Blank()
                      Text(c.createdAt)
                        .fontSize(10.5)
                        .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                    }
                    .width('100%')
                    MarkdownView({
                      text: c.body,
                      store: this.store,
                      insets: this.insets,
                      fontSize: 13
                    })
                  }
                  .width('100%')
                  .padding(10)
                  .borderRadius(12)
                  .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
                }, (c: ReviewComment) => c.id)
              }
              .width('100%')
            }

            Column({ space: 6 }) {
              TextArea({
                text: this.commentDraft,
                placeholder: I18n.text('添加议题评论…', 'Add a comment…')
              })
                .height(66)
                .fontSize(13.5)
                .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
                .borderRadius(12)
                .onChange((v: string) => {
                  this.commentDraft = v;
                })
              Button(this.isSubmitting ? I18n.text('发送中…', 'Posting…') : I18n.text('发表评论', 'Post comment'))
                .width('100%')
                .height(36)
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(ThemeTokens.prominentActionFg(this.store.isDark))
                .backgroundColor(ThemeTokens.prominentActionBg(this.store.isDark))
                .borderRadius(10)
                .enabled(!this.isSubmitting && this.commentDraft.trim().length > 0)
                .opacity(!this.isSubmitting && this.commentDraft.trim().length > 0 ? 1 : 0.45)
                .onClick(() => {
                  this.postComment().catch((_e: Error) => {});
                })
            }
            .width('100%')
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 10, bottom: Math.max(24, this.insets.navBarVp + 16) })
        }
        .align(Alignment.TopStart)
        .layoutWeight(1)
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(ThemeTokens.screenBg(this.store.isDark))
  }
}
