import { pasteboard } from '@kit.BasicServicesKit';
import { I18n } from '../common/I18n';
import { ThemeTokens } from '../common/ThemeTokens';
import { HostDirEntry } from '../model/T3Models';
import { SyntaxToken, syntaxTokenColor, tokenizeCodeLine } from '../protocol/CodeSyntaxHighlighter';
import { T3AppStore } from '../store/T3AppStore';
import { WindowInsets } from './WindowInsets';

const MAX_INITIAL_PREVIEW_LINES = 250;

/**
 * Native HarmonyOS Host Directory & File Explorer Sheet:
 * - Triggered when tapping any host folder or file link inside a conversation (e.g. `📁 rhythm-monsters`)
 * - Lists arbitrary host directories via `projects.listEntries` with breadcrumb navigation, subfolder drill-down,
 *   parent directory traversal, and instant search filtering
 * - Opens files inline with native syntax highlighting (`projects.readFile`), HTML/SVG in ArkWeb, and images in Lightbox
 */
@ComponentV2
export struct FolderBrowserSheet {
  @Param store: T3AppStore = T3AppStore.instance();
  @Param insets: WindowInsets = WindowInsets.connect();
  @Event onClose: () => void = () => {};

  @Local filterText: string = '';
  @Local showAllLines: boolean = false;

  @Monitor('store.folderBrowserPreviewFile', 'store.folderBrowserRootPath', 'store.folderBrowserSubPath')
  onLocationChanged(): void {
    this.filterText = '';
    this.showAllLines = false;
  }

  private fullDisplayPath(): string {
    const root = this.store.folderBrowserRootPath;
    const sub = this.store.folderBrowserSubPath;
    const sep = root.indexOf('\\') >= 0 ? '\\' : this.store.hostPathSeparator();
    const cleanRoot = (root === '/' || /^[A-Za-z]:[\\/]$/.test(root)) ? root : root.replace(/[\\/]+$/, '');
    const join = (tail: string): string => {
      const normalizedTail = sep === '\\' ? tail.replace(/\//g, '\\') : tail;
      if (cleanRoot.endsWith('/') || cleanRoot.endsWith('\\')) {
        return `${cleanRoot}${normalizedTail}`;
      }
      return `${cleanRoot}${sep}${normalizedTail}`;
    };
    if (this.store.folderBrowserPreviewFile.length > 0) {
      return join(this.store.folderBrowserPreviewFile);
    }
    return sub.length > 0 ? join(sub) : root;
  }

  private headerTitle(): string {
    if (this.store.folderBrowserPreviewFile.length > 0) {
      const f = this.store.folderBrowserPreviewFile;
      const slash = Math.max(f.lastIndexOf('/'), f.lastIndexOf('\\'));
      return slash >= 0 ? f.substring(slash + 1) : f;
    }
    const p = this.fullDisplayPath();
    const trimmed = (p === '/' || /^[A-Za-z]:[\\/]$/.test(p)) ? p : p.replace(/[\\/]+$/, '');
    const slash = Math.max(trimmed.lastIndexOf('/'), trimmed.lastIndexOf('\\'));
    return slash >= 0 && slash < trimmed.length - 1 ? trimmed.substring(slash + 1) : trimmed;
  }

  private fileLang(path: string): string {
    const dot = path.lastIndexOf('.');
    if (dot < 0 || dot >= path.length - 1) return '';
    return path.substring(dot + 1).toLowerCase();
  }

  private fileExtBadge(name: string): string {
    const dot = name.lastIndexOf('.');
    if (dot <= 0 || dot >= name.length - 1) return 'FILE';
    const ext = name.substring(dot + 1).toUpperCase();
    return ext.length > 5 ? ext.substring(0, 5) : ext;
  }

  private filteredEntries(): HostDirEntry[] {
    const all = this.store.folderBrowserEntries;
    const q = this.filterText.trim().toLowerCase();
    if (q.length === 0) {
      return all;
    }
    const out: HostDirEntry[] = [];
    for (let i = 0; i < all.length; i++) {
      if (all[i].name.toLowerCase().indexOf(q) >= 0 || all[i].path.toLowerCase().indexOf(q) >= 0) {
        out.push(all[i]);
      }
    }
    return out;
  }

  private previewLines(): string[] {
    if (this.store.folderBrowserPreviewContent.length === 0) {
      return [];
    }
    const all = this.store.folderBrowserPreviewContent.split('\n');
    if (this.showAllLines || all.length <= MAX_INITIAL_PREVIEW_LINES) {
      return all;
    }
    return all.slice(0, MAX_INITIAL_PREVIEW_LINES);
  }

  private totalPreviewLineCount(): number {
    if (this.store.folderBrowserPreviewContent.length === 0) {
      return 0;
    }
    let count = 1;
    const txt = this.store.folderBrowserPreviewContent;
    for (let i = 0; i < txt.length; i++) {
      if (txt.charCodeAt(i) === 10) count++;
    }
    return count;
  }

  private copyText(text: string, toastZh: string, toastEn: string): void {
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pasteboard.getSystemPasteboard().setData(data).catch((_e: Error) => {});
      this.store.showToast(I18n.text(toastZh, toastEn));
    } catch (_e) {}
  }

  build() {
    Column({ space: 0 }) {
      // Top Header
      Row({ space: 8 }) {
        if (this.store.folderBrowserPreviewFile.length > 0 || this.store.folderBrowserSubPath.length > 0) {
          Row() {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(18)
              .fontColor([ThemeTokens.textPrimary(this.store.isDark)])
          }
          .width(32)
          .height(32)
          .justifyContent(FlexAlign.Center)
          .borderRadius(99)
          .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
          .onClick(() => {
            this.store.navigateFolderBrowserUp();
          })
        } else {
          Row() {
            SymbolGlyph($r('sys.symbol.folder_fill'))
              .fontSize(17)
              .fontColor([ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)])
          }
          .width(32)
          .height(32)
          .justifyContent(FlexAlign.Center)
          .borderRadius(9)
          .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))
        }

        Column({ space: 1 }) {
          Text(this.headerTitle())
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.fullDisplayPath())
            .fontSize(11)
            .fontFamily('monospace')
            .fontColor(ThemeTokens.textTertiary(this.store.isDark))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (this.store.folderBrowserPreviewFile.length > 0 && this.store.folderBrowserPreviewContent.length > 0) {
          Row({ space: 3 }) {
            SymbolGlyph($r('sys.symbol.doc_text'))
              .fontSize(12)
              .fontColor([ThemeTokens.textSecondary(this.store.isDark)])
            Text(I18n.text('复制', 'Copy'))
              .fontSize(11.5)
              .fontColor(ThemeTokens.textSecondary(this.store.isDark))
          }
          .height(28)
          .padding({ left: 9, right: 9 })
          .borderRadius(99)
          .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
          .onClick(() => {
            this.copyText(this.store.folderBrowserPreviewContent, '已复制文件内容', 'File content copied');
          })
        } else {
          Row() {
            SymbolGlyph($r('sys.symbol.arrow_up'))
              .fontSize(14)
              .fontColor([ThemeTokens.textSecondary(this.store.isDark)])
          }
          .width(30)
          .height(30)
          .justifyContent(FlexAlign.Center)
          .borderRadius(99)
          .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
          .onClick(() => {
            this.store.navigateFolderBrowserUp();
          })
        }

        Row() {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(15)
            .fontColor([ThemeTokens.textPrimary(this.store.isDark)])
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
      .padding({
        top: this.insets.statusBarVp + 6,
        bottom: 8,
        left: 12,
        right: 12
      })
      .backgroundColor(ThemeTokens.screenBg(this.store.isDark))
      .border({ width: { bottom: 0.5 }, color: ThemeTokens.borderSubtle(this.store.isDark) })

      // Error banner
      if (this.store.folderBrowserError.length > 0) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.exclamationmark_circle_fill'))
            .fontSize(14)
            .fontColor([ThemeTokens.dangerText(this.store.isDark)])
          Text(this.store.folderBrowserError)
            .fontSize(12)
            .fontColor(ThemeTokens.dangerText(this.store.isDark))
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 8, bottom: 8 })
        .backgroundColor(ThemeTokens.dangerBg(this.store.isDark))
      }

      // BODY: File Reader Mode OR Directory Listing Mode
      if (this.store.folderBrowserPreviewFile.length > 0) {
        if (this.store.folderBrowserPreviewLoading) {
          Column({ space: 10 }) {
            LoadingProgress()
              .width(26)
              .height(26)
              .color(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
            Text(I18n.text('正在读取文件内容…', 'Reading file…'))
              .fontSize(13)
              .fontColor(ThemeTokens.textSecondary(this.store.isDark))
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          Column({ space: 0 }) {
            Row({ space: 8 }) {
              Text(`${this.totalPreviewLineCount()} ${I18n.text('行', 'lines')}`)
                .fontSize(11)
                .fontFamily('monospace')
                .fontColor(ThemeTokens.textTertiary(this.store.isDark))
              if (this.store.folderBrowserPreviewTruncated) {
                Text(I18n.text('服务端已截断大文件', 'Truncated by server'))
                  .fontSize(10.5)
                  .fontColor(ThemeTokens.warningText(this.store.isDark))
              }
              Blank()
              Text(I18n.text('复制路径', 'Copy path'))
                .fontSize(11)
                .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
                .onClick(() => {
                  this.copyText(this.fullDisplayPath(), '已复制路径', 'Path copied');
                })
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))

            Scroll() {
              Scroll() {
                Column({ space: 1 }) {
                  ForEach(this.previewLines(), (line: string, idx: number) => {
                    Row({ space: 8 }) {
                      Text(String(idx + 1))
                        .width(34)
                        .fontSize(11)
                        .fontFamily('monospace')
                        .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                        .textAlign(TextAlign.End)
                      Text() {
                        ForEach(
                          tokenizeCodeLine(line, this.fileLang(this.store.folderBrowserPreviewFile)),
                          (tok: SyntaxToken) => {
                            Span(tok.text)
                              .fontColor(
                                syntaxTokenColor(tok.kind, this.store.isDark, ThemeTokens.textPrimary(this.store.isDark))
                              )
                          },
                          (tok: SyntaxToken, tIdx: number) => `${idx}_${tIdx}_${tok.text.length}`
                        )
                      }
                      .fontSize(Math.max(11.5, this.store.settings.codeFontSize - 0.5))
                      .lineHeight(Math.max(17, this.store.settings.codeFontSize + 4.5))
                      .fontFamily('monospace')
                      .copyOption(CopyOptions.LocalDevice)
                    }
                    .alignItems(VerticalAlign.Top)
                  }, (line: string, idx: number) => `${idx}_${line.length}`)

                  if (!this.showAllLines && this.totalPreviewLineCount() > MAX_INITIAL_PREVIEW_LINES) {
                    Button(
                      I18n.text(
                        `展开全部 ${this.totalPreviewLineCount()} 行`,
                        `Show all ${this.totalPreviewLineCount()} lines`
                      )
                    )
                      .height(34)
                      .fontSize(12.5)
                      .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
                      .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))
                      .borderRadius(10)
                      .margin({ top: 10, left: 42 })
                      .onClick(() => {
                        this.showAllLines = true;
                      })
                  }
                }
                .alignItems(HorizontalAlign.Start)
                .padding({ left: 6, right: 14, top: 8, bottom: Math.max(24, this.insets.navBarVp + 16) })
              }
              .scrollable(ScrollDirection.Horizontal)
              .scrollBar(BarState.Auto)
            }
            .layoutWeight(1)
            .width('100%')
            .backgroundColor(ThemeTokens.codeBlockBg(this.store.isDark))
            .scrollBar(BarState.Auto)
          }
          .width('100%')
          .layoutWeight(1)
        }
      } else {
        // Directory Mode
        Column({ space: 6 }) {
          // Quick filter box
          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.magnifyingglass'))
              .fontSize(14)
              .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
            TextInput({
              text: this.filterText,
              placeholder: I18n.text('筛选当前目录的文件或文件夹…', 'Filter files and folders…')
            })
              .layoutWeight(1)
              .height(34)
              .fontSize(13)
              .fontColor(ThemeTokens.textPrimary(this.store.isDark))
              .placeholderColor(ThemeTokens.textTertiary(this.store.isDark))
              .backgroundColor(Color.Transparent)
              .padding({ left: 2, right: 2 })
              .onChange((v: string) => {
                this.filterText = v;
              })
            if (this.filterText.length > 0) {
              SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
                .fontSize(15)
                .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
                .onClick(() => {
                  this.filterText = '';
                })
            }
          }
        .width('calc(100% - 24vp)')
        .height(36)
        .padding({ left: 10, right: 10 })
        .margin({ top: 8 })
        .borderRadius(10)
        .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))

          if (this.store.folderBrowserLoading) {
            Column({ space: 10 }) {
              LoadingProgress()
                .width(24)
                .height(24)
                .color(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
              Text(I18n.text('正在列出目录内容…', 'Listing directory…'))
                .fontSize(13)
                .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            }
            .width('100%')
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
          } else if (this.filteredEntries().length === 0) {
            Column({ space: 8 }) {
              SymbolGlyph($r('sys.symbol.folder'))
                .fontSize(28)
                .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
              Text(I18n.text('此目录为空或无匹配项', 'Empty directory or no matches'))
                .fontSize(13.5)
                .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            }
            .width('100%')
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
          } else {
            List({ space: 2 }) {
              ForEach(this.filteredEntries(), (entry: HostDirEntry) => {
                ListItem() {
                  Row({ space: 10 }) {
                    if (entry.isDir) {
                      Row() {
                        SymbolGlyph($r('sys.symbol.folder_fill'))
                          .fontSize(16)
                          .fontColor([
                            entry.ignored
                              ? ThemeTokens.textTertiary(this.store.isDark)
                              : ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
                          ])
                      }
                      .width(28)
                      .height(28)
                      .justifyContent(FlexAlign.Center)
                      .borderRadius(8)
                      .backgroundColor(
                        entry.ignored
                          ? ThemeTokens.groupedCardBg(this.store.isDark)
                          : ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent)
                      )
                    } else {
                      Row() {
                        Text(this.fileExtBadge(entry.name))
                          .fontSize(8.5)
                          .fontWeight(FontWeight.Bold)
                          .fontFamily('monospace')
                          .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                      }
                      .width(28)
                      .height(28)
                      .justifyContent(FlexAlign.Center)
                      .borderRadius(8)
                      .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
                    }

                    Column({ space: 1 }) {
                      Text(entry.name)
                        .fontSize(13.5)
                        .fontWeight(entry.isDir ? 600 : FontWeight.Normal)
                        .fontColor(
                          entry.ignored
                            ? ThemeTokens.textTertiary(this.store.isDark)
                            : ThemeTokens.textPrimary(this.store.isDark)
                        )
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      if (entry.path !== entry.name) {
                        Text(entry.path)
                          .fontSize(10.5)
                          .fontFamily('monospace')
                          .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      }
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)

                    if (entry.isDir) {
                      SymbolGlyph($r('sys.symbol.chevron_right'))
                        .fontSize(13)
                        .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
                    }
                  }
                  .width('100%')
                  .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                  .borderRadius(10)
                  .onClick(() => {
                    if (entry.isDir) {
                      this.store.openHostFolderBrowser(this.store.folderBrowserRootPath, entry.path).catch((_e: Error) => {});
                    } else {
                      this.store.openHostFileInBrowser(entry.path).catch((_e: Error) => {});
                    }
                  })
                }
              }, (entry: HostDirEntry) => entry.path)
            }
            .width('100%')
            .layoutWeight(1)
            .cachedCount(12)
            .padding({ left: 8, right: 8, top: 4 })
            .contentEndOffset(Math.max(20, this.insets.navBarVp + 16))
            .edgeEffect(EdgeEffect.Spring)
            .scrollBar(BarState.Auto)
          }

          if (this.store.folderBrowserTruncated) {
            Text(I18n.text('目录条目较多，已展示前部分结果，可进入子目录或筛选查找', 'Listing truncated — open a subfolder or filter'))
              .fontSize(11)
              .fontColor(ThemeTokens.textTertiary(this.store.isDark))
              .width('100%')
              .textAlign(TextAlign.Center)
              .padding({ top: 4, bottom: Math.max(8, this.insets.navBarVp) })
          }
        }
        .width('100%')
        .layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(ThemeTokens.screenBg(this.store.isDark))
  }
}
