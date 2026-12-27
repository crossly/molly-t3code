import { I18n } from '../common/I18n';
import { ThemeTokens } from '../common/ThemeTokens';
import { MarkdownView } from '../components/MarkdownView';
import { WindowInsets } from '../components/WindowInsets';
import { PullRequestItem, ReviewComment } from '../model/T3Models';
import { T3AppStore } from '../store/T3AppStore';

interface PrFilterOption {
  id: 'all' | 'open' | 'draft' | 'merged' | 'closed';
  zh: string;
  en: string;
}

@ComponentV2
export struct PullRequestsListView {
  @Param store: T3AppStore = T3AppStore.instance();
  @Param insets: WindowInsets = WindowInsets.connect();
  @Param isSplitList: boolean = false;
  @Local isPullRefreshing: boolean = false;

  @Computed
  get filteredPrs(): PullRequestItem[] {
    const _len = this.store.pullRequests.length;
    const _st = this.store.prFilterState;
    const _q = this.store.prSearchQuery;
    const _p = this.store.selectedProjectId;
    if (_len < 0 && _st.length < 0 && _q.length < 0 && _p.length < 0) {
      return [];
    }
    return this.store.filteredPullRequests();
  }

  private filters: PrFilterOption[] = [
    { id: 'all', zh: '全部', en: 'All' },
    { id: 'open', zh: '开放', en: 'Open' },
    { id: 'draft', zh: '草稿', en: 'Draft' },
    { id: 'merged', zh: '已合并', en: 'Merged' },
    { id: 'closed', zh: '已关闭', en: 'Closed' }
  ];

  aboutToAppear(): void {
    const env = this.store.activeEnvironment();
    if (env !== null && env.status === 'connected') {
      this.store.refreshPullRequests(this.store.prFilterState, false).catch((_e: Error) => {});
    }
  }

  private stateColor(state: string): string {
    if (state === 'open') {
      return ThemeTokens.successText(this.store.isDark);
    }
    if (state === 'merged') {
      return ThemeTokens.purpleText(this.store.isDark);
    }
    if (state === 'closed') {
      return ThemeTokens.dangerText(this.store.isDark);
    }
    return ThemeTokens.textTertiary(this.store.isDark);
  }

  private stateLabel(state: string): string {
    if (state === 'open') return I18n.text('开放', 'Open');
    if (state === 'draft') return I18n.text('草稿', 'Draft');
    if (state === 'merged') return I18n.text('已合并', 'Merged');
    return I18n.text('已关闭', 'Closed');
  }

  build() {
    Column({ space: 6 }) {
      // Collapsible PR Search Bar (responds to WorkspaceHeader magnifying glass!)
      if (this.store.searchBarOpen || this.store.prSearchQuery.length > 0) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(14)
            .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
          TextInput({
            text: this.store.prSearchQuery,
            placeholder: I18n.text('搜索 PR 标题、编号、仓库或作者…', 'Search PRs by title, #number, repo…')
          })
            .layoutWeight(1)
            .height(34)
            .fontSize(13)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
            .placeholderColor(ThemeTokens.textTertiary(this.store.isDark))
            .backgroundColor(Color.Transparent)
            .padding({ left: 2, right: 2 })
            .onChange((v: string) => {
              this.store.setPrSearchQuery(v);
            })
          if (this.store.prSearchQuery.length > 0) {
            SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
              .fontSize(15)
              .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
              .onClick(() => {
                this.store.setPrSearchQuery('');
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

      // Filter pills + Refresh trigger
      Row({ space: 6 }) {
        Scroll() {
          Row({ space: 6 }) {
            ForEach(this.filters, (opt: PrFilterOption) => {
              Text(I18n.text(opt.zh, opt.en))
                .fontSize(12)
                .fontWeight(this.store.prFilterState === opt.id ? 600 : FontWeight.Regular)
                .fontColor(
                  this.store.prFilterState === opt.id
                    ? ThemeTokens.prominentActionFg(this.store.isDark)
                    : ThemeTokens.textSecondary(this.store.isDark)
                )
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .borderRadius(ThemeTokens.RADIUS_PILL)
                .backgroundColor(
                  this.store.prFilterState === opt.id
                    ? ThemeTokens.prominentActionBg(this.store.isDark)
                    : ThemeTokens.groupedCardBg(this.store.isDark)
                )
                .onClick(() => {
                  this.store.prFilterState = opt.id;
                  this.store.refreshPullRequests(opt.id, false).catch((_e: Error) => {});
                })
            }, (opt: PrFilterOption) => `${opt.id}_${this.store.prFilterState}_${this.store.language}`)
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .layoutWeight(1)

        Row({ space: 4 }) {
          if (this.store.isLoadingPrs) {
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
          this.store.refreshPullRequests(this.store.prFilterState, true).catch((_e: Error) => {});
        })
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 4, bottom: 2 })

      if (this.store.prError.length > 0) {
        Text(this.store.prError)
          .fontSize(11.5)
          .fontColor(ThemeTokens.dangerText(this.store.isDark))
          .width('100%')
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .backgroundColor(ThemeTokens.dangerBg(this.store.isDark))
      }

      if (this.store.isLoadingPrs && this.filteredPrs.length === 0) {
        Column({ space: 10 }) {
          LoadingProgress()
            .width(24)
            .height(24)
            .color(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
          Text(I18n.text('正在拉取合并请求…', 'Loading pull requests…'))
            .fontSize(13)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.filteredPrs.length === 0) {
        Column({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.link'))
            .fontSize(28)
            .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
          Text(I18n.text('暂无合并请求', 'No pull requests'))
            .fontSize(14.5)
            .fontWeight(600)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
          Text(
            this.store.prStatusHint.length > 0
              ? this.store.prStatusHint
              : I18n.text('当前筛选条件下没有匹配的 PR，点击刷新可重新同步 GitHub / Git 宿主仓库', 'No matching PRs in current filter. Tap Refresh to sync GitHub / Git repos.')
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
              this.store.refreshPullRequests(this.store.prFilterState, true).catch((_e: Error) => {});
            })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        Refresh({ refreshing: $$this.isPullRefreshing }) {
          List({ space: 2 }) {
            Repeat<PullRequestItem>(this.filteredPrs)
              .each((ri: RepeatItem<PullRequestItem>) => {
                ListItem() {
                  this.prRow(ri.item)
                }
              })
              .key((pr: PullRequestItem) => pr.id)
              .virtualScroll({ totalCount: this.filteredPrs.length, reusable: false })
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
          this.store.refreshPullRequests(this.store.prFilterState, true).finally(() => {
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
  private prRow(pr: PullRequestItem) {
    Row({ space: 10 }) {
      Row()
        .width(8)
        .height(8)
        .borderRadius(99)
        .backgroundColor(this.stateColor(pr.state))
        .margin({ top: 6 })

      Column({ space: 3 }) {
        Row({ space: 6 }) {
          Text(pr.title)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text(pr.updatedAt)
            .fontSize(11.5)
            .fontColor(ThemeTokens.textTertiary(this.store.isDark))
        }
        .width('100%')

        Row({ space: 6 }) {
          Text(`#${pr.number}`)
            .fontSize(11.5)
            .fontFamily('monospace')
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
          Text(pr.repo)
            .fontSize(11.5)
            .fontColor(ThemeTokens.textTertiary(this.store.isDark))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text(this.stateLabel(pr.state))
            .fontSize(10.5)
            .fontColor(this.stateColor(pr.state))
            .padding({ left: 6, right: 6, top: 1, bottom: 1 })
            .borderRadius(5)
            .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
          if (pr.checksStatus !== 'none') {
            Text(pr.checksStatus === 'passing' ? '✓' : pr.checksStatus === 'failing' ? '✕' : '•')
              .fontSize(11.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(
                pr.checksStatus === 'passing'
                  ? ThemeTokens.successText(this.store.isDark)
                  : pr.checksStatus === 'failing'
                    ? ThemeTokens.dangerText(this.store.isDark)
                    : ThemeTokens.warningText(this.store.isDark)
              )
          }
          if (pr.additions > 0 || pr.deletions > 0) {
            Text(`+${pr.additions}`)
              .fontSize(11)
              .fontColor(ThemeTokens.diffAddText(this.store.isDark))
            Text(`-${pr.deletions}`)
              .fontSize(11)
              .fontColor(ThemeTokens.diffDelText(this.store.isDark))
          }
        }
        .width('100%')

        if (pr.branch.length > 0 || pr.author.length > 0) {
          Row({ space: 6 }) {
            if (pr.author.length > 0) {
              Text(`@${pr.author}`)
                .fontSize(11)
                .fontColor(ThemeTokens.textTertiary(this.store.isDark))
            }
            if (pr.branch.length > 0) {
              Text(`${pr.branch} → ${pr.baseBranch}`)
                .fontSize(10.5)
                .fontFamily('monospace')
                .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            }
          }
          .width('100%')
        }
      }
      .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ left: 12, right: 12, top: 9, bottom: 9 })
    .borderRadius(12)
    .backgroundColor(
      this.isSplitList && this.store.selectedPrId === pr.id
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
      this.store.selectPullRequest(pr.id, !this.isSplitList);
    })
  }
}

@ComponentV2
export struct PullRequestDetailView {
  @Param store: T3AppStore = T3AppStore.instance();
  @Param insets: WindowInsets = WindowInsets.connect();
  @Param showBackButton: boolean = false;
  @Event onBack: () => void = () => {};
  @Local reviewBody: string = '';
  @Local isSubmitting: boolean = false;

  @Computed
  get activePr(): PullRequestItem | null {
    return this.store.activePullRequest();
  }

  private async submitAction(decision: string): Promise<void> {
    const pr = this.activePr;
    if (pr === null || this.isSubmitting) {
      return;
    }
    this.isSubmitting = true;
    try {
      const ok = await this.store.submitPrReview(pr.id, decision, this.reviewBody);
      if (ok) {
        this.reviewBody = '';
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
          Text(`#${this.activePr?.number ?? ''} · ${this.activePr?.repo ?? ''}`)
            .fontSize(14)
            .fontWeight(600)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if ((this.activePr?.branch ?? '').length > 0) {
            Text(`${this.activePr?.branch} → ${this.activePr?.baseBranch}`)
              .fontSize(11)
              .fontFamily('monospace')
              .fontColor(ThemeTokens.textTertiary(this.store.isDark))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if ((this.activePr?.url ?? '').length > 0) {
          Button(I18n.text('网页', 'Web'))
            .height(28)
            .fontSize(11.5)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
            .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
            .borderRadius(ThemeTokens.RADIUS_PILL)
            .onClick(() => {
              const u = this.activePr?.url ?? '';
              if (u.length > 0) {
                this.store.openExternalUrl(u);
              }
            })
        }

        if ((this.activePr?.linkedThreadId ?? '').length > 0) {
          Button(I18n.text('会话', 'Thread'))
            .height(28)
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(ThemeTokens.prominentActionFg(this.store.isDark))
            .backgroundColor(ThemeTokens.prominentActionBg(this.store.isDark))
            .borderRadius(ThemeTokens.RADIUS_PILL)
            .onClick(() => {
              const tid = this.activePr?.linkedThreadId ?? '';
              if (tid.length > 0) {
                this.store.activeTab = 'threads';
                this.store.selectThread(tid, true);
              }
            })
        } else if (this.activePr !== null) {
          Button(I18n.text('Agent 审查', 'Review'))
            .height(28)
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(ThemeTokens.prominentActionFg(this.store.isDark))
            .backgroundColor(ThemeTokens.prominentActionBg(this.store.isDark))
            .borderRadius(ThemeTokens.RADIUS_PILL)
            .onClick(() => {
              if (this.activePr !== null) {
                this.store.startThreadFromPullRequest(this.activePr).catch((_e: Error) => {});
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

      if (this.activePr !== null) {
        Scroll() {
          Column({ space: 10 }) {
            Column({ space: 8 }) {
              Text(this.activePr.title)
                .fontSize(15.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                .width('100%')

              Row({ space: 8 }) {
                if (this.activePr.author.length > 0) {
                  Text(`@${this.activePr.author}`)
                    .fontSize(11.5)
                    .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                }
                Text(`${this.activePr.changedFilesCount} files`)
                  .fontSize(11.5)
                  .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                Text(`+${this.activePr.additions}`)
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(ThemeTokens.diffAddText(this.store.isDark))
                Text(`-${this.activePr.deletions}`)
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(ThemeTokens.diffDelText(this.store.isDark))
                Blank()
                if (this.activePr.url.length > 0) {
                  Button(I18n.text('查看变更', 'Files'))
                    .height(26)
                    .fontSize(11.5)
                    .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                    .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
                    .borderRadius(ThemeTokens.RADIUS_PILL)
                    .onClick(() => {
                      const base = this.activePr!.url;
                      const filesUrl = base.endsWith('/files') ? base : `${base}/files`;
                      this.store.openExternalUrl(filesUrl);
                    })
                }
              }
              .width('100%')

              if (this.activePr.reviewDecision.length > 0 ||
                (this.activePr.mergeability.length > 0 && this.activePr.mergeability !== 'unknown') ||
                this.activePr.labels.length > 0) {
                Flex({ wrap: FlexWrap.Wrap }) {
                  if (this.activePr.reviewDecision.length > 0) {
                    Text(this.activePr.reviewDecision)
                      .fontSize(10.5)
                      .fontWeight(600)
                      .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
                      .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                      .margin({ right: 5, bottom: 4 })
                      .borderRadius(6)
                      .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))
                  }
                  if (this.activePr.mergeability.length > 0 && this.activePr.mergeability !== 'unknown') {
                    Text(this.activePr.mergeability)
                      .fontSize(10.5)
                      .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                      .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                      .margin({ right: 5, bottom: 4 })
                      .borderRadius(6)
                      .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
                  }
                  ForEach(this.activePr.labels, (lbl: string) => {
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

              if (this.store.isLoadingPrDetail && this.activePr.body.length === 0) {
                Row({ space: 6 }) {
                  LoadingProgress()
                    .width(14)
                    .height(14)
                    .color(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
                  Text(I18n.text('正在加载 PR 详情…', 'Loading PR details…'))
                    .fontSize(12)
                    .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                }
                .width('100%')
              } else if (this.activePr.body.length > 0) {
                MarkdownView({
                  text: this.activePr.body,
                  store: this.store,
                  insets: this.insets,
                  fontSize: 13.5
                })
              } else {
                Text(I18n.text('暂无 PR 描述', 'No description provided'))
                  .fontSize(12.5)
                  .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                  .width('100%')
              }
            }
            .width('100%')
            .padding(12)
            .borderRadius(14)
            .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))

            if (this.activePr.comments.length > 0) {
              Column({ space: 6 }) {
                Text(I18n.text(`讨论与评审 (${this.activePr.comments.length})`, `Discussion & Reviews (${this.activePr.comments.length})`))
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                  .width('100%')

                ForEach(this.activePr.comments, (c: ReviewComment) => {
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
              Text(I18n.text('提交评审或评论', 'Submit review or comment'))
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                .width('100%')
              TextArea({
                text: this.reviewBody,
                placeholder: I18n.text('填写评审意见…', 'Leave a comment…')
              })
                .height(70)
                .fontSize(13.5)
                .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
                .borderRadius(12)
                .onChange((v: string) => {
                  this.reviewBody = v;
                })
              Row({ space: 6 }) {
                Button(I18n.text('评论', 'Comment'))
                  .layoutWeight(1)
                  .height(36)
                  .fontSize(12.5)
                  .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                  .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
                  .borderRadius(10)
                  .enabled(!this.isSubmitting && this.reviewBody.trim().length > 0)
                  .opacity(!this.isSubmitting && this.reviewBody.trim().length > 0 ? 1 : 0.45)
                  .onClick(() => {
                    this.submitAction('Commented').catch((_e: Error) => {});
                  })
                Button(I18n.text('请求修改', 'Changes'))
                  .layoutWeight(1)
                  .height(36)
                  .fontSize(12.5)
                  .fontColor(ThemeTokens.dangerText(this.store.isDark))
                  .backgroundColor(ThemeTokens.dangerBg(this.store.isDark))
                  .borderRadius(10)
                  .enabled(!this.isSubmitting)
                  .onClick(() => {
                    this.submitAction('Changes Requested').catch((_e: Error) => {});
                  })
                Button(this.isSubmitting ? I18n.text('提交中…', 'Sending…') : I18n.text('批准 PR', 'Approve'))
                  .layoutWeight(1)
                  .height(36)
                  .fontSize(12.5)
                  .fontWeight(600)
                  .fontColor(ThemeTokens.prominentActionFg(this.store.isDark))
                  .backgroundColor(ThemeTokens.prominentActionBg(this.store.isDark))
                  .borderRadius(10)
                  .enabled(!this.isSubmitting)
                  .onClick(() => {
                    this.submitAction('Approved').catch((_e: Error) => {});
                  })
              }
              .width('100%')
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
