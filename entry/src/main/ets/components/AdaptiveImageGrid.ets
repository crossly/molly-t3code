import { BreakpointSystem } from '../common/BreakpointSystem';
import { T3AppStore } from '../store/T3AppStore';
import { RemoteImageCard } from './RemoteImageCard';
import { WindowInsets } from './WindowInsets';

export interface AdaptiveImageItem {
  id: string;
  kind: 'attachment' | 'markdown' | 'tool_image';
  urlOrPath: string;
  attachmentId: string;
  fileName: string;
  mimeType: string;
  caption: string;
  toolItemId?: string;
  toolImageIndex?: number;
}

/**
 * Responsive Multi-Column Image Grid adapted to HarmonyOS Phone, WidePhone (16:10),
 * Foldable Split View, and Tablet / 2-in-1 reading columns:
 * - 1 image: sleek aspect-fit hero card capped to comfortable width
 * - 2 images: 2-column side-by-side grid
 * - 3 images: 3-column strip on >=400vp or 2+1 on ultra-narrow screens
 * - 4 images: 2x2 grid on phones (<520vp), 4-column gallery on foldables/tablets (>=520vp)
 * - 5+ images: 3-column grid on phones (<520vp), 4-column grid on foldables/tablets (>=520vp)
 * Tapping any image opens the multi-image ImageLightbox with Prev / Next & Zoom.
 */
@ComponentV2
export struct AdaptiveImageGrid {
  @Param items: AdaptiveImageItem[] = [];
  @Param store: T3AppStore = T3AppStore.instance();
  @Param insets: WindowInsets = WindowInsets.connect();
  @Param threadId: string = '';
  @Param alignEnd: boolean = false;

  private resolvedUrlsById: Map<string, string> = new Map();

  private availablePaneWidthVp(): number {
    let w = this.insets.widthVp > 0 ? this.insets.widthVp : 390;
    if (BreakpointSystem.usesSideNav(this.insets.formFactor) && this.insets.usesSplitView) {
      w -= 68;
    }
    if (this.insets.usesSplitView) {
      w -= BreakpointSystem.listPaneWidth(this.insets.widthVp);
    }
    if (this.store.inspectorOpen && this.insets.supportsDockedInspector) {
      w -= BreakpointSystem.INSPECTOR_WIDTH_TABLET;
    }
    const maxCol = this.insets.widthVp >= 960 ? 920 : 820;
    const proseMax = Math.min(maxCol, Math.max(280, w - 20));
    return this.alignEnd ? Math.min(proseMax * 0.86, 480) : proseMax;
  }

  private columnCount(): number {
    const count = this.items.length;
    if (count <= 1) {
      return 1;
    }
    const avail = this.availablePaneWidthVp();
    if (count === 2) {
      return 2;
    }
    if (count === 3) {
      return avail >= 320 ? 3 : 2;
    }
    if (count === 4) {
      return avail >= 520 ? 4 : 2;
    }
    // 5+ images
    if (avail >= 600) {
      return 4;
    }
    if (avail >= 320) {
      return 3;
    }
    return 2;
  }

  private tileHeightVp(): number {
    const cols = this.columnCount();
    const avail = this.availablePaneWidthVp();
    const gap = 6;
    const tileW = (avail - gap * (cols - 1)) / cols;
    // Slight 4:3 / 1:1 balanced aspect ratio clamped to comfortable bounds
    const ratio = cols === 2 ? 0.82 : 0.94;
    return Math.round(Math.max(92, Math.min(196, tileW * ratio)));
  }

  private buildRows(): AdaptiveImageItem[][] {
    const cols = this.columnCount();
    const rows: AdaptiveImageItem[][] = [];
    for (let i = 0; i < this.items.length; i += cols) {
      rows.push(this.items.slice(i, i + cols));
    }
    return rows;
  }

  private openGalleryAt(clickedUrl: string, clickedLabel: string): void {
    const urls: string[] = [];
    const captions: string[] = [];
    for (let i = 0; i < this.items.length; i++) {
      const it = this.items[i];
      const u = this.resolvedUrlsById.get(it.id) ?? (
        it.urlOrPath.startsWith('http://') ||
        it.urlOrPath.startsWith('https://') ||
        it.urlOrPath.startsWith('data:image/') ||
        it.urlOrPath.startsWith('file://')
          ? it.urlOrPath
          : ''
      );
      if (u.length > 0) {
        urls.push(u);
        captions.push(it.caption || it.fileName);
      }
    }
    this.store.openThreadImageGallery(clickedUrl, clickedLabel, urls, captions);
  }

  build() {
    if (this.items.length === 1) {
      Row() {
        if (this.alignEnd) {
          Blank()
        }
        Column() {
          RemoteImageCard({
            store: this.store,
            kind: this.items[0].kind,
            urlOrPath: this.items[0].urlOrPath,
            attachmentId: this.items[0].attachmentId,
            fileName: this.items[0].fileName,
            mimeType: this.items[0].mimeType,
            threadId: this.threadId,
            caption: this.items[0].caption,
            toolItemId: this.items[0].toolItemId ?? '',
            toolImageIndex: this.items[0].toolImageIndex ?? 0,
            maxHeight: Math.round(Math.min(this.insets.widthVp >= 600 ? 250 : 215, this.availablePaneWidthVp() * 0.62)),
            tileMode: false,
            onResolved: (url: string) => {
              this.resolvedUrlsById.set(this.items[0].id, url);
            },
            onTapImage: (url: string, label: string) => {
              this.openGalleryAt(url, label);
            }
          })
        }
        .width(Math.round(Math.min(this.availablePaneWidthVp() * (this.alignEnd ? 0.86 : 0.94), 400)))
      }
      .width('100%')
    } else if (this.items.length > 1) {
      Row() {
        if (this.alignEnd) {
          Blank()
        }
        Column({ space: 6 }) {
          ForEach(this.buildRows(), (rowItems: AdaptiveImageItem[], rIdx: number) => {
            Row({ space: 6 }) {
              ForEach(rowItems, (img: AdaptiveImageItem) => {
                Column() {
                  RemoteImageCard({
                    store: this.store,
                    kind: img.kind,
                    urlOrPath: img.urlOrPath,
                    attachmentId: img.attachmentId,
                    fileName: img.fileName,
                    mimeType: img.mimeType,
                    threadId: this.threadId,
                    caption: img.caption,
                    toolItemId: img.toolItemId ?? '',
                    toolImageIndex: img.toolImageIndex ?? 0,
                    tileMode: true,
                    tileHeight: this.tileHeightVp(),
                    onResolved: (url: string) => {
                      this.resolvedUrlsById.set(img.id, url);
                    },
                    onTapImage: (url: string, label: string) => {
                      this.openGalleryAt(url, label);
                    }
                  })
                }
                .layoutWeight(1)
              }, (img: AdaptiveImageItem) => `${img.id}_${this.columnCount()}_${this.tileHeightVp()}`)

              // Fill trailing cells in the last incomplete row so tile widths stay uniform
              if (rowItems.length < this.columnCount()) {
                ForEach(
                  new Array<number>(this.columnCount() - rowItems.length).fill(0),
                  (_pad: number, pIdx: number) => {
                    Column()
                      .layoutWeight(1)
                  },
                  (_pad: number, pIdx: number) => `pad_${rIdx}_${pIdx}`
                )
              }
            }
            .width('100%')
          }, (_row: AdaptiveImageItem[], rIdx: number) => `row_${rIdx}_${this.items.length}_${this.columnCount()}`)
        }
        .width(this.alignEnd ? Math.round(this.availablePaneWidthVp()) : '100%')
      }
      .width('100%')
    }
  }
}
