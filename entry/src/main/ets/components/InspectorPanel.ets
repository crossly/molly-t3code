import { webview } from '@kit.ArkWeb';
import { I18n } from '../common/I18n';
import { MotionTokens } from '../common/MotionTokens';
import { ThemeTokens } from '../common/ThemeTokens';
import {
  DiffFile,
  DiffLine,
  FileEntry,
  GitCommitInfo,
  InspectorPaneTab,
  PreviewTarget,
  ReviewComment
} from '../model/T3Models';
import { T3AppStore } from '../store/T3AppStore';

interface InspectorTabMeta {
  id: InspectorPaneTab;
  zh: string;
  en: string;
}

/**
 * Multi-purpose Workspace Inspector Panel (docked on Tablet >= 1060vp, modal sheet on compact screens).
 * Hosts Diffs & Inline Review, File Explorer & Viewer, Git Operations, Terminal, and ArkWeb/Device Preview.
 */
@ComponentV2
export struct InspectorPanel {
  @Param store: T3AppStore = T3AppStore.instance();
  @Param isDocked: boolean = false;
  @Local commitMsg: string = '';
  @Local commentDraftByPath: Record<string, string> = {};
  @Local terminalInput: string = '';
  @Local previewUrl: string = '';
  @Local loadedWebUrl: string = '';
  private webController: webview.WebviewController = new webview.WebviewController();
  private terminalScroller: Scroller = new Scroller();
  private termScrollTimer: number = -1;
  private webAttached: boolean = false;
  private isDestroyed: boolean = false;

  aboutToAppear(): void {
    this.isDestroyed = false;
    const initial = this.store.previewActiveUrl.length > 0
      ? this.store.previewActiveUrl
      : (this.store.previews.length > 0 ? this.store.previews[0].url : '');
    if (initial.length > 0) {
      this.previewUrl = initial;
      this.loadedWebUrl = initial;
    }
    this.store.setInspectorTab(this.store.inspectorTab);
  }

  aboutToDisappear(): void {
    this.isDestroyed = true;
    this.webAttached = false;
    if (this.termScrollTimer !== -1) {
      clearTimeout(this.termScrollTimer);
      this.termScrollTimer = -1;
    }
    try {
      this.webController.stop();
    } catch (_e) {}
  }

  @Monitor('store.terminalRevision')
  onTerminalUpdated(): void {
    if (this.isDestroyed || this.store.inspectorTab !== 'terminal') {
      return;
    }
    if (this.termScrollTimer !== -1) {
      clearTimeout(this.termScrollTimer);
    }
    this.termScrollTimer = setTimeout(() => {
      this.termScrollTimer = -1;
      if (this.isDestroyed) {
        return;
      }
      try {
        this.terminalScroller.scrollEdge(Edge.Bottom);
      } catch (_e) {}
    }, 30);
  }

  @Monitor('store.previewActiveUrl')
  onPreviewUrlChanged(): void {
    if (this.isDestroyed) {
      return;
    }
    const next = this.store.previewActiveUrl;
    if (next.length > 0 && next !== this.loadedWebUrl) {
      this.previewUrl = next;
      this.loadedWebUrl = next;
      if (this.webAttached && this.store.inspectorTab === 'preview') {
        try {
          this.webController.loadUrl(next);
        } catch (_e) {}
      }
    }
  }

  private navigatePreview(raw: string): void {
    const resolved = this.store.resolvePreviewUrlForDevice(raw);
    if (resolved.length === 0) {
      return;
    }
    this.previewUrl = resolved;
    this.loadedWebUrl = resolved;
    this.store.previewActiveUrl = resolved;
    if (this.webAttached && this.store.inspectorTab === 'preview') {
      try {
        this.webController.loadUrl(resolved);
      } catch (_e) {}
    }
  }

  private tabs: InspectorTabMeta[] = [
    { id: 'diffs', zh: 'Diff', en: 'Diffs' },
    { id: 'files', zh: '文件', en: 'Files' },
    { id: 'git', zh: 'Git', en: 'Git' },
    { id: 'terminal', zh: '终端', en: 'Terminal' },
    { id: 'preview', zh: '预览', en: 'Preview' }
  ];

  @Builder
  private diffsPane() {
    Column({ space: 0 }) {
      // Diff summary header + Refresh trigger
      Row({ space: 8 }) {
        Text(
          this.store.diffSourceTitle.length > 0
            ? `${this.store.diffSourceTitle} (${this.store.diffs.length})`
            : I18n.text(`工作区变更 (${this.store.diffs.length})`, `Workspace Diff (${this.store.diffs.length})`)
        )
          .fontSize(12)
          .fontWeight(600)
          .fontColor(ThemeTokens.textSecondary(this.store.isDark))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        if ((this.store.activeThread()?.diffAdded ?? 0) > 0 || (this.store.activeThread()?.diffRemoved ?? 0) > 0) {
          Text(`+${this.store.activeThread()?.diffAdded ?? 0}`)
            .fontSize(11.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(ThemeTokens.diffAddText(this.store.isDark))
          Text(`-${this.store.activeThread()?.diffRemoved ?? 0}`)
            .fontSize(11.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(ThemeTokens.diffDelText(this.store.isDark))
        }

        Row({ space: 4 }) {
          if (this.store.isLoadingDiffs) {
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
            .fontSize(11)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
        }
        .height(26)
        .padding({ left: 8, right: 8 })
        .borderRadius(99)
        .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
        .onClick(() => {
          this.store.refreshWorkspaceDiff().catch((_e: Error) => {});
        })
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 8, bottom: 6 })
      .border({ width: { bottom: 0.5 }, color: ThemeTokens.borderSubtle(this.store.isDark) })

      if (this.store.diffError.length > 0) {
        Text(this.store.diffError)
          .fontSize(11.5)
          .fontColor(ThemeTokens.dangerText(this.store.isDark))
          .width('100%')
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .backgroundColor(ThemeTokens.dangerBg(this.store.isDark))
      }

      if (this.store.isLoadingDiffs && this.store.diffs.length === 0) {
        Column({ space: 10 }) {
          LoadingProgress()
            .width(24)
            .height(24)
            .color(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
          Text(I18n.text('正在拉取工作区 Diff…', 'Loading workspace diff…'))
            .fontSize(13)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.store.diffs.length === 0) {
        Column({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.doc_plaintext'))
            .fontSize(26)
            .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
          Text(I18n.text('暂无本地未提交变更', 'No local diff hunks'))
            .fontSize(13.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
          Button(I18n.text('重新检测', 'Refresh Diff'))
            .height(32)
            .fontSize(12)
            .fontColor(ThemeTokens.prominentActionFg(this.store.isDark))
            .backgroundColor(ThemeTokens.prominentActionBg(this.store.isDark))
            .borderRadius(99)
            .onClick(() => {
              this.store.refreshWorkspaceDiff().catch((_e: Error) => {});
            })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        Scroll() {
          Column({ space: 10 }) {
            ForEach(this.store.diffs, (df: DiffFile) => {
          Column({ space: 8 }) {
            // File header
            Row({ space: 8 }) {
              Text(df.path)
                .fontSize(12.5)
                .fontFamily('monospace')
                .fontWeight(600)
                .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)

              Text(`+${df.additions}`)
                .fontSize(11)
                .fontWeight(FontWeight.Bold)
                .fontColor(ThemeTokens.diffAddText(this.store.isDark))
              Text(`-${df.deletions}`)
                .fontSize(11)
                .fontWeight(FontWeight.Bold)
                .fontColor(ThemeTokens.diffDelText(this.store.isDark))

              Text(df.viewed ? I18n.text('已阅', 'Viewed') : I18n.text('标记已阅', 'Mark'))
                .fontSize(10.5)
                .fontColor(
                  df.viewed
                    ? ThemeTokens.successText(this.store.isDark)
                    : ThemeTokens.textSecondary(this.store.isDark)
                )
                .padding({ left: 7, right: 7, top: 3, bottom: 3 })
                .borderRadius(6)
                .backgroundColor(
                  df.viewed
                    ? ThemeTokens.successBg(this.store.isDark)
                    : ThemeTokens.surfaceControlBg(this.store.isDark)
                )
                .onClick(() => {
                  this.store.toggleDiffViewed(df.path);
                })
            }
            .width('100%')

            // Diff hunks
            Column({ space: 1 }) {
              ForEach(df.lines, (ln: DiffLine, idx: number) => {
                Row({ space: 6 }) {
                  Text(ln.lineType === 'add' ? '+' : ln.lineType === 'del' ? '-' : ln.lineType === 'hunk' ? '@' : ' ')
                    .fontSize(this.store.settings.codeFontSize - 1)
                    .fontFamily('monospace')
                    .fontColor(
                      ln.lineType === 'add'
                        ? ThemeTokens.diffAddText(this.store.isDark)
                        : ln.lineType === 'del'
                          ? ThemeTokens.diffDelText(this.store.isDark)
                          : ln.lineType === 'hunk'
                            ? ThemeTokens.diffHunkText(this.store.isDark)
                            : ThemeTokens.textTertiary(this.store.isDark)
                    )
                    .width(12)
                  Text(ln.text)
                    .fontSize(this.store.settings.codeFontSize - 1)
                    .fontFamily('monospace')
                    .fontColor(
                      ln.lineType === 'add'
                        ? ThemeTokens.diffAddText(this.store.isDark)
                        : ln.lineType === 'del'
                          ? ThemeTokens.diffDelText(this.store.isDark)
                          : ln.lineType === 'hunk'
                            ? ThemeTokens.diffHunkText(this.store.isDark)
                            : ThemeTokens.textPrimary(this.store.isDark)
                    )
                    .layoutWeight(1)
                    .copyOption(CopyOptions.LocalDevice)
                }
                .width('100%')
                .padding({ left: 6, right: 6, top: 3, bottom: 3 })
                .backgroundColor(
                  ln.lineType === 'add'
                    ? ThemeTokens.diffAddBg(this.store.isDark)
                    : ln.lineType === 'del'
                      ? ThemeTokens.diffDelBg(this.store.isDark)
                      : ln.lineType === 'hunk'
                        ? ThemeTokens.diffHunkBg(this.store.isDark)
                        : Color.Transparent
                )
              }, (ln: DiffLine, idx: number) => `${df.path}_${idx}_${ln.text}`)
            }
            .width('100%')
            .borderRadius(8)
            .clip(true)
            .backgroundColor(ThemeTokens.codeBlockBg(this.store.isDark))

            // Existing inline review comments
            ForEach(df.comments, (rc: ReviewComment) => {
              Column({ space: 3 }) {
                Row() {
                  Text(`${rc.author} · L${rc.lineNumber}`)
                    .fontSize(11)
                    .fontWeight(600)
                    .fontColor(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
                  Blank()
                  Text(rc.createdAt)
                    .fontSize(10.5)
                    .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                }
                .width('100%')
                Text(rc.body)
                  .fontSize(12.5)
                  .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                  .width('100%')
              }
              .width('100%')
              .padding(9)
              .borderRadius(8)
              .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
            }, (rc: ReviewComment) => rc.id)

            // Quick inline review comment input
            Row({ space: 6 }) {
              TextInput({
                text: this.commentDraftByPath[df.path] ?? '',
                placeholder: I18n.text('添加行内 Review 批注…', 'Add inline review comment...')
              })
                .layoutWeight(1)
                .height(34)
                .fontSize(12.5)
                .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                .placeholderColor(ThemeTokens.placeholderColor(this.store.isDark))
                .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
                .borderRadius(8)
                .onChange((val: string) => {
                  this.commentDraftByPath[df.path] = val;
                })
              Button(I18n.text('批注', 'Post'))
                .height(34)
                .fontSize(12)
                .fontColor('#FFFFFF')
                .backgroundColor(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
                .borderRadius(8)
                .onClick(() => {
                  const draft = (this.commentDraftByPath[df.path] ?? '').trim();
                  if (draft.length > 0) {
                    this.store.addInlineReviewComment(df.path, 25, draft);
                    this.commentDraftByPath[df.path] = '';
                  }
                })
            }
            .width('100%')
          }
          .width('100%')
          .padding(11)
          .borderRadius(ThemeTokens.RADIUS_MD)
          .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
          .border({ width: 0.7, color: ThemeTokens.borderColor(this.store.isDark) })
          }, (df: DiffFile) => `${df.path}_${df.viewed}_${df.comments.length}_${df.lines.length}`)
          }
          .width('100%')
          .padding(12)
        }
        .layoutWeight(1)
        .scrollBar(BarState.Auto)
      }
    }
    .width('100%')
    .layoutWeight(1)
  }

  @Builder
  private filesPane() {
    Column({ space: 10 }) {
      // File Tree
      Scroll() {
        Column({ space: 3 }) {
          ForEach(this.store.files, (f: FileEntry) => {
            Row({ space: 6 }) {
              SymbolGlyph(f.isDir ? $r('sys.symbol.folder_fill') : $r('sys.symbol.doc_plaintext'))
                .fontSize(14)
                .fontColor([
                  f.isDir
                    ? ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent)
                    : ThemeTokens.textSecondary(this.store.isDark)
                ])
              Text(f.name)
                .fontSize(13)
                .fontFamily(f.isDir ? '' : 'monospace')
                .fontWeight(this.store.selectedFilePath === f.path ? 600 : FontWeight.Regular)
                .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                .layoutWeight(1)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              if (f.gitStatus.length > 0) {
                Text(f.gitStatus)
                  .fontSize(10.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(
                    f.gitStatus === 'A'
                      ? ThemeTokens.diffAddText(this.store.isDark)
                      : ThemeTokens.warningText(this.store.isDark)
                  )
              }
            }
            .width('100%')
            .padding({ left: 10 + f.depth * 14, right: 10, top: 6, bottom: 6 })
            .borderRadius(8)
            .backgroundColor(
              this.store.selectedFilePath === f.path
                ? ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent)
                : Color.Transparent
            )
            .onClick(() => {
              if (!f.isDir) {
                this.store.selectFile(f.path);
              }
            })
          }, (f: FileEntry) => `${f.path}_${this.store.selectedFilePath === f.path ? 1 : 0}`)
        }
        .width('100%')
      }
      .height('40%')
      .padding({ left: 10, right: 10, top: 6 })
      .scrollBar(BarState.Off)

      Divider().color(ThemeTokens.borderColor(this.store.isDark))

      // File Preview
      Column({ space: 6 }) {
        Text(this.store.selectedFilePath)
          .fontSize(11.5)
          .fontFamily('monospace')
          .fontWeight(600)
          .fontColor(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
          .width('100%')
        Scroll() {
          Text(this.store.selectedFileContent)
            .fontSize(this.store.settings.codeFontSize)
            .fontFamily('monospace')
            .lineHeight(19)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
            .copyOption(CopyOptions.LocalDevice)
            .width('100%')
        }
        .layoutWeight(1)
        .width('100%')
        .padding(10)
        .borderRadius(ThemeTokens.RADIUS_SM)
        .backgroundColor(ThemeTokens.codeBlockBg(this.store.isDark))
      }
      .layoutWeight(1)
      .width('100%')
      .padding({ left: 12, right: 12, bottom: 12 })
    }
    .layoutWeight(1)
    .width('100%')
  }

  @Builder
  private gitPane() {
    Scroll() {
      Column({ space: 12 }) {
        // Branch & Push/Pull Card
        Column({ space: 10 }) {
          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.link'))
              .fontSize(16)
              .fontColor([ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent)])
            Column({ space: 2 }) {
              Text(this.store.gitStatus.branch)
                .fontSize(14.5)
                .fontFamily('monospace')
                .fontWeight(FontWeight.Bold)
                .fontColor(ThemeTokens.textPrimary(this.store.isDark))
              Text(`${this.store.gitStatus.upstream} · ↑${this.store.gitStatus.ahead} ↓${this.store.gitStatus.behind}`)
                .fontSize(11.5)
                .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            Button(I18n.text('请 Agent 推送', 'Ask to Push'))
              .height(32)
              .fontSize(12)
              .fontColor(ThemeTokens.prominentActionFg(this.store.isDark))
              .backgroundColor(ThemeTokens.prominentActionBg(this.store.isDark))
              .borderRadius(ThemeTokens.RADIUS_PILL)
              .onClick(() => {
                this.store.setComposerDraft(
                  I18n.text(
                    `请帮我将当前分支 ${this.store.gitStatus.branch} 推送到远程。`,
                    `Please push the current branch ${this.store.gitStatus.branch} to remote.`
                  )
                );
                this.store.closeInspector();
                this.store.showToast(I18n.text('已填入输入框，确认后即可让 Agent 推送', 'Drafted push request in composer'));
              })
          }
          .width('100%')

          if (this.store.gitStatus.branches.length > 0) {
            Scroll() {
              Row({ space: 6 }) {
                ForEach(this.store.gitStatus.branches, (br: string) => {
                  Text(br)
                    .fontSize(11.5)
                    .fontFamily('monospace')
                    .fontColor(
                      this.store.gitStatus.branch === br
                        ? '#FFFFFF'
                        : ThemeTokens.textSecondary(this.store.isDark)
                    )
                    .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                    .borderRadius(ThemeTokens.RADIUS_PILL)
                    .backgroundColor(
                      this.store.gitStatus.branch === br
                        ? ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent)
                        : ThemeTokens.groupedCardBg(this.store.isDark)
                    )
                    .onClick(() => {
                      this.store.switchGitBranch(br);
                    })
                }, (br: string) => `${br}_${this.store.gitStatus.branch === br ? 1 : 0}`)
              }
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
          }
        }
        .width('100%')
        .padding(12)
        .borderRadius(ThemeTokens.RADIUS_MD)
        .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
        .border({ width: 0.7, color: ThemeTokens.borderColor(this.store.isDark) })

        // Quick Commit Card
        Column({ space: 8 }) {
          Text(I18n.text('快速提交变更', 'Commit Changes'))
            .fontSize(13)
            .fontWeight(600)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
            .width('100%')

          Text(
            I18n.text(
              `已暂存 ${this.store.gitStatus.stagedFiles.length} · 已修改 ${this.store.gitStatus.unstagedFiles.length} · 未跟踪 ${this.store.gitStatus.untrackedFiles.length}`,
              `Staged ${this.store.gitStatus.stagedFiles.length} · Modified ${this.store.gitStatus.unstagedFiles.length} · Untracked ${this.store.gitStatus.untrackedFiles.length}`
            )
          )
            .fontSize(11.5)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            .width('100%')

          TextInput({
            text: this.commitMsg,
            placeholder: I18n.text('输入提交信息 (feat: ...)', 'Commit message (feat: ...)')
          })
            .height(40)
            .fontSize(13)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
            .placeholderColor(ThemeTokens.placeholderColor(this.store.isDark))
            .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
            .borderRadius(ThemeTokens.RADIUS_SM)
            .onChange((val: string) => {
              this.commitMsg = val;
            })

          Button(I18n.text('发送给 Agent 协助提交', 'Ask Agent to Commit'))
            .width('100%')
            .height(38)
            .fontSize(13)
            .fontWeight(600)
            .fontColor('#FFFFFF')
            .backgroundColor(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
            .borderRadius(ThemeTokens.RADIUS_SM)
            .onClick(() => {
              const msg = this.commitMsg.trim();
              const prompt = msg.length > 0
                ? I18n.text(`请帮我检查并提交当前 Git 变更，Commit 信息：${msg}`, `Please review and commit the current Git changes with message: ${msg}`)
                : I18n.text('请帮我检查当前 Git 变更并生成合适的 Commit 信息后提交', 'Please review the current Git changes and commit with an appropriate message');
              this.store.setComposerDraft(prompt);
              this.store.closeInspector();
              this.store.showToast(I18n.text('已填入输入框，确认后即可让 Agent 执行提交', 'Drafted commit request in composer'));
            })
        }
        .width('100%')
        .padding(12)
        .borderRadius(ThemeTokens.RADIUS_MD)
        .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
        .border({ width: 0.7, color: ThemeTokens.borderColor(this.store.isDark) })

        // Recent Commits (only displayed when populated)
        if (this.store.gitStatus.recentCommits.length > 0) {
          Column({ space: 8 }) {
            Text(I18n.text('近期提交', 'Recent Commits'))
              .fontSize(13)
              .fontWeight(600)
              .fontColor(ThemeTokens.textPrimary(this.store.isDark))
              .width('100%')

            ForEach(this.store.gitStatus.recentCommits, (c: GitCommitInfo) => {
              Row({ space: 8 }) {
                Text(c.hash)
                  .fontSize(11.5)
                  .fontFamily('monospace')
                  .fontColor(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
                Column({ space: 2 }) {
                  Text(c.message)
                    .fontSize(12.5)
                    .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(`${c.author} · ${c.date}`)
                    .fontSize(11)
                    .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
              }
              .width('100%')
            }, (c: GitCommitInfo) => c.hash)
          }
          .width('100%')
          .padding(12)
          .borderRadius(ThemeTokens.RADIUS_MD)
          .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
          .border({ width: 0.7, color: ThemeTokens.borderColor(this.store.isDark) })
        }
      }
      .width('100%')
      .padding(12)
    }
    .layoutWeight(1)
    .scrollBar(BarState.Off)
  }

  @Builder
  private terminalPane() {
    Column({ space: 8 }) {
      // Live PTY status header
      Row({ space: 6 }) {
        if (this.store.terminalStatus === 'connecting') {
          LoadingProgress()
            .width(12)
            .height(12)
            .color(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
        } else {
          Row()
            .width(8)
            .height(8)
            .borderRadius(99)
            .backgroundColor(
              this.store.terminalStatus === 'running'
                ? ThemeTokens.successText(this.store.isDark)
                : (this.store.terminalStatus === 'error'
                    ? ThemeTokens.dangerText(this.store.isDark)
                    : ThemeTokens.textTertiary(this.store.isDark))
            )
        }
        Text(
          this.store.terminalCwd.length > 0
            ? this.store.terminalCwd
            : (this.store.terminalStatus === 'connecting'
                ? I18n.text('正在附加远程 PTY 终端…', 'Attaching remote PTY…')
                : I18n.text('远程终端', 'Remote Terminal'))
        )
          .fontSize(11)
          .fontFamily('monospace')
          .fontColor(ThemeTokens.textSecondary(this.store.isDark))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        Text(I18n.text('重连', 'Reconnect'))
          .fontSize(11)
          .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
          .padding({ left: 7, right: 7, top: 3, bottom: 3 })
          .borderRadius(6)
          .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))
          .onClick(() => {
            this.store.attachRemoteTerminal(true);
          })

        Text(I18n.text('清屏', 'Clear'))
          .fontSize(11)
          .fontColor(ThemeTokens.textSecondary(this.store.isDark))
          .padding({ left: 7, right: 7, top: 3, bottom: 3 })
          .borderRadius(6)
          .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
          .onClick(() => {
            this.store.clearRemoteTerminal();
          })
      }
      .width('100%')

      if (this.store.terminalError.length > 0) {
        Text(this.store.terminalError)
          .fontSize(11.5)
          .fontColor(ThemeTokens.dangerText(this.store.isDark))
          .width('100%')
          .padding({ left: 8, right: 8, top: 5, bottom: 5 })
          .borderRadius(8)
          .backgroundColor(ThemeTokens.dangerBg(this.store.isDark))
      }

      // Real PTY output console
      Scroll(this.terminalScroller) {
        Column({ space: 2 }) {
          if (this.store.terminals.length > 0 && this.store.terminals[0].lines.length > 0) {
            ForEach(this.store.terminals[0].lines, (line: string, idx: number) => {
              Text(line.length > 0 ? line : ' ')
                .fontSize(11.5)
                .fontFamily('monospace')
                .lineHeight(16.5)
                .fontColor(
                  line.startsWith('$') || line.indexOf('➜') >= 0 || line.indexOf('% ') >= 0
                    ? '#93C5FD'
                    : (line.indexOf('error') >= 0 || line.indexOf('ERR') >= 0 ? '#FCA5A5' : '#E5E7EB')
                )
                .width('100%')
                .copyOption(CopyOptions.LocalDevice)
            }, (line: string, idx: number) => `${idx}_${line}`)
          } else {
            Text(
              this.store.terminalStatus === 'connecting'
                ? I18n.text('正在连接宿主 Shell…', 'Connecting to host shell…')
                : I18n.text('终端已就绪，输入下方命令或点击快捷指令开始执行', 'Terminal ready — run a command below')
            )
              .fontSize(12)
              .fontFamily('monospace')
              .fontColor('#9CA3AF')
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.TopStart)
      .padding(10)
      .borderRadius(ThemeTokens.RADIUS_MD)
      .backgroundColor('#0D0E12')
      .scrollBar(BarState.Auto)

      // Mobile developer shortcut keys + preset commands
      Scroll() {
        Row({ space: 6 }) {
          Text('Ctrl+C')
            .fontSize(11)
            .fontWeight(600)
            .fontFamily('monospace')
            .fontColor(ThemeTokens.dangerText(this.store.isDark))
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .borderRadius(6)
            .backgroundColor(ThemeTokens.dangerBg(this.store.isDark))
            .onClick(() => {
              this.store.sendTerminalRawInput('\x03');
            })
          Text('Tab')
            .fontSize(11)
            .fontFamily('monospace')
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .borderRadius(6)
            .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
            .onClick(() => {
              this.store.sendTerminalRawInput('\t');
            })
          Text('↑')
            .fontSize(11)
            .fontFamily('monospace')
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .borderRadius(6)
            .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
            .onClick(() => {
              this.store.sendTerminalRawInput('\x1b[A');
            })
          ForEach(['git status', 'ls -la', 'pwd'], (preset: string) => {
            Text(preset)
              .fontSize(11)
              .fontFamily('monospace')
              .fontColor(ThemeTokens.textSecondary(this.store.isDark))
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .borderRadius(6)
              .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
              .onClick(() => {
                this.store.runTerminalCommand(preset);
              })
          }, (preset: string) => preset)
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')

      // Command input
      Row({ space: 8 }) {
        TextInput({
          text: this.terminalInput,
          placeholder: I18n.text('输入真实宿主终端命令…', 'Send command to host PTY…')
        })
          .layoutWeight(1)
          .height(36)
          .fontSize(13)
          .fontFamily('monospace')
          .fontColor(ThemeTokens.textPrimary(this.store.isDark))
          .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
          .borderRadius(ThemeTokens.RADIUS_SM)
          .onChange((val: string) => {
            this.terminalInput = val;
          })
          .onSubmit(() => {
            this.store.runTerminalCommand(this.terminalInput);
            this.terminalInput = '';
          })
        Button(I18n.text('执行', 'Run'))
          .height(36)
          .fontSize(12.5)
          .fontColor('#FFFFFF')
          .backgroundColor(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
          .borderRadius(ThemeTokens.RADIUS_SM)
          .onClick(() => {
            this.store.runTerminalCommand(this.terminalInput);
            this.terminalInput = '';
          })
      }
      .width('100%')
    }
    .layoutWeight(1)
    .width('100%')
    .padding(10)
  }

  @Builder
  private previewPane() {
    Column({ space: 8 }) {
      // Auto-discovered Mac local dev servers & open preview sessions
      Row({ space: 6 }) {
        Scroll() {
          Row({ space: 6 }) {
            ForEach(this.store.previews, (pt: PreviewTarget) => {
              Row({ space: 4 }) {
                Row()
                  .width(6)
                  .height(6)
                  .borderRadius(99)
                  .backgroundColor(ThemeTokens.successText(this.store.isDark))
                Text(pt.title)
                  .fontSize(11.5)
                  .fontWeight(this.loadedWebUrl === pt.url ? 600 : FontWeight.Regular)
                  .fontColor(
                    this.loadedWebUrl === pt.url
                      ? ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
                      : ThemeTokens.textPrimary(this.store.isDark)
                  )
                  .maxLines(1)
              }
              .height(26)
              .padding({ left: 8, right: 9 })
              .borderRadius(99)
              .backgroundColor(
                this.loadedWebUrl === pt.url
                  ? ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent)
                  : ThemeTokens.groupedCardBg(this.store.isDark)
              )
              .onClick(() => {
                this.navigatePreview(pt.url);
              })
            }, (pt: PreviewTarget) => `${pt.id}_${pt.url}`)

            if (this.store.previews.length === 0) {
              Text(
                this.store.isLoadingPreviews
                  ? I18n.text('正在扫描主机本地服务…', 'Scanning host dev servers…')
                  : I18n.text('可在下方直接输入 localhost:端口 预览', 'Enter localhost:port below to preview')
              )
                .fontSize(11.5)
                .fontColor(ThemeTokens.textTertiary(this.store.isDark))
            }
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .layoutWeight(1)

        Row() {
          SymbolGlyph($r('sys.symbol.arrow_clockwise'))
            .fontSize(13)
            .fontColor([ThemeTokens.textSecondary(this.store.isDark)])
        }
        .width(26)
        .height(26)
        .justifyContent(FlexAlign.Center)
        .borderRadius(99)
        .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
        .onClick(() => {
          this.store.refreshPreviewTargets().catch((_e: Error) => {});
        })
      }
      .width('100%')

      // URL Bar (automatically rewrites localhost -> Mac LAN IP!) + Fullscreen
      Row({ space: 6 }) {
        TextInput({
          text: this.previewUrl,
          placeholder: I18n.text('输入 URL 或 localhost:端口…', 'Enter URL or localhost:port…')
        })
          .layoutWeight(1)
          .height(34)
          .fontSize(12)
          .fontFamily('monospace')
          .fontColor(ThemeTokens.textPrimary(this.store.isDark))
          .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
          .borderRadius(8)
          .onChange((v: string) => {
            this.previewUrl = v;
          })
          .onSubmit(() => {
            this.navigatePreview(this.previewUrl);
          })

        Button(I18n.text('打开', 'Go'))
          .height(34)
          .fontSize(11.5)
          .fontColor('#FFFFFF')
          .backgroundColor(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
          .borderRadius(8)
          .onClick(() => {
            this.navigatePreview(this.previewUrl);
          })

        if (this.loadedWebUrl.length > 0) {
          Button(I18n.text('全屏', 'Full'))
            .height(34)
            .fontSize(11.5)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
            .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
            .borderRadius(8)
            .onClick(() => {
              this.store.openUrlInWebPreviewSheet(this.loadedWebUrl, this.loadedWebUrl);
            })
        }
      }
      .width('100%')

      if (this.loadedWebUrl.length > 0) {
        Web({ src: this.loadedWebUrl, controller: this.webController })
          .width('100%')
          .layoutWeight(1)
          .borderRadius(ThemeTokens.RADIUS_MD)
          .javaScriptAccess(true)
          .domStorageAccess(true)
          .mixedMode(MixedMode.Compatible)
          .zoomAccess(true)
          .onControllerAttached(() => {
            this.webAttached = true;
          })
      } else {
        Column({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.link'))
            .fontSize(30)
            .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
          Text(I18n.text('实时网页 / 本地开发服预览', 'Live Web & Local Dev Server Preview'))
            .fontSize(14)
            .fontWeight(600)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
          Text(
            I18n.text(
              '选择上方自动发现的主机端口，或直接输入 localhost:端口（将自动映射为主机局域网地址并在内置浏览器打开）。',
              'Tap a discovered host port above or type localhost:port (auto-rewritten to your host LAN IP).'
            )
          )
            .fontSize(12)
            .textAlign(TextAlign.Center)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            .padding({ left: 18, right: 18 })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .borderRadius(ThemeTokens.RADIUS_MD)
        .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
      }
    }
    .layoutWeight(1)
    .width('100%')
    .padding(10)
  }

  build() {
    Column() {
      // Top Tabs + Close button
      Row({ space: 6 }) {
        Scroll() {
          Row({ space: 4 }) {
            ForEach(this.tabs, (tab: InspectorTabMeta) => {
              Text(I18n.text(tab.zh, tab.en))
                .fontSize(12.5)
                .fontWeight(this.store.inspectorTab === tab.id ? 600 : FontWeight.Medium)
                .fontColor(
                  this.store.inspectorTab === tab.id
                    ? '#FFFFFF'
                    : ThemeTokens.textSecondary(this.store.isDark)
                )
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .borderRadius(ThemeTokens.RADIUS_PILL)
                .backgroundColor(
                  this.store.inspectorTab === tab.id
                    ? ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent)
                    : Color.Transparent
                )
                .onClick(() => {
                  MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
                    this.store.setInspectorTab(tab.id);
                  });
                })
            }, (tab: InspectorTabMeta) => `${tab.id}_${this.store.inspectorTab}_${this.store.language}`)
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .layoutWeight(1)

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(14)
            .fontColor([ThemeTokens.textPrimary(this.store.isDark)])
        }
        .width(30)
        .height(30)
        .backgroundColor(ThemeTokens.surfaceControlBg(this.store.isDark))
        .onClick(() => {
          MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
            this.store.closeInspector();
          });
        })
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 10, bottom: 8 })
      .border({ width: { bottom: 0.6 }, color: ThemeTokens.borderColor(this.store.isDark) })

      if (this.store.inspectorTab === 'diffs') {
        this.diffsPane()
      } else if (this.store.inspectorTab === 'files') {
        this.filesPane()
      } else if (this.store.inspectorTab === 'git') {
        this.gitPane()
      } else if (this.store.inspectorTab === 'terminal') {
        this.terminalPane()
      } else {
        this.previewPane()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.isDocked ? ThemeTokens.drawerBg(this.store.isDark) : Color.Transparent)
    .border({
      width: { left: this.isDocked ? 0.7 : 0 },
      color: ThemeTokens.borderColor(this.store.isDark)
    })
  }
}
