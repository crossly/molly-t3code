import { I18n } from '../common/I18n';
import { ThemeTokens } from '../common/ThemeTokens';
import { T3AppStore } from '../store/T3AppStore';

/**
 * Native HarmonyOS remote / server-asset image card.
 * Supports two responsive modes:
 * - Single hero mode (`tileMode = false`): aspect-fit card up to `maxHeight`, optional caption
 * - Multi-column grid tile mode (`tileMode = true`): edge-to-edge `ImageFit.Cover` crisp square/4:3 tile
 */
@ComponentV2
export struct RemoteImageCard {
  @Param store: T3AppStore = T3AppStore.instance();
  @Param kind: 'attachment' | 'markdown' | 'tool_image' = 'markdown';
  @Param urlOrPath: string = '';
  @Param attachmentId: string = '';
  @Param fileName: string = '';
  @Param mimeType: string = '';
  @Param threadId: string = '';
  @Param caption: string = '';
  @Param toolItemId: string = '';
  @Param toolImageIndex: number = 0;
  @Param maxHeight: number = 260;
  @Param tileMode: boolean = false;
  @Param tileHeight: number = 132;
  @Event onResolved: (url: string) => void = () => {};
  @Event onTapImage: (url: string, label: string) => void = () => {};

  @Local resolvedUrl: string = '';
  @Local loading: boolean = true;
  @Local failed: boolean = false;
  private resolveSeq: number = 0;
  private isDestroyed: boolean = false;
  private retriedFreshUrl: boolean = false;
  private triedLocalDownload: boolean = false;

  aboutToAppear(): void {
    this.isDestroyed = false;
    this.resolveSource(false);
  }

  aboutToDisappear(): void {
    this.isDestroyed = true;
    this.resolveSeq++;
  }

  @Monitor('urlOrPath', 'attachmentId', 'threadId', 'store.connectionEpoch')
  onSourceChange(): void {
    if (this.isDestroyed) {
      return;
    }
    const activeTid = this.threadId.length > 0 ? this.threadId : this.store.selectedThreadId;
    const syncHit = this.store.peekCachedImageUriSync(
      this.kind,
      this.urlOrPath,
      this.attachmentId,
      activeTid,
      this.toolItemId,
      this.toolImageIndex
    );
    // Already displaying the exact persistent local file -> NEVER flicker or reload on WS reconnect!
    if (syncHit.length > 0 && syncHit === this.resolvedUrl && !this.failed) {
      this.loading = false;
      return;
    }
    this.retriedFreshUrl = false;
    this.triedLocalDownload = false;
    this.resolveSource(false);
  }

  private resolveSource(forceRefresh: boolean): void {
    const seq = ++this.resolveSeq;
    const raw = this.urlOrPath.trim();
    const activeTid = this.threadId.length > 0 ? this.threadId : this.store.selectedThreadId;

    // Frame-0 synchronous persistent disk cache hit -> ZERO spinner, ZERO RPC, works 100% offline!
    if (!forceRefresh) {
      const syncHit = this.store.peekCachedImageUriSync(
        this.kind,
        raw,
        this.attachmentId,
        activeTid,
        this.toolItemId,
        this.toolImageIndex
      );
      if (syncHit.length > 0) {
        this.resolvedUrl = syncHit;
        this.loading = false;
        this.failed = false;
        this.onResolved(syncHit);
        return;
      }
    }

    if (raw.startsWith('data:image/') || this.store.isDeviceLocalFileUri(raw)) {
      this.resolvedUrl = raw;
      this.loading = false;
      this.failed = false;
      this.onResolved(raw);
      return;
    }

    this.loading = true;
    this.failed = false;
    this.resolvedUrl = '';

    this.store
      .resolveAssetImageUrl(
        this.kind,
        raw,
        this.attachmentId,
        this.fileName,
        this.mimeType,
        activeTid,
        forceRefresh,
        this.toolItemId,
        this.toolImageIndex
      )
      .then((url: string) => {
        if (this.isDestroyed || seq !== this.resolveSeq) {
          return;
        }
        if (url.length > 0) {
          this.resolvedUrl = url;
          this.loading = false;
          this.failed = false;
          this.onResolved(url);
        } else {
          this.loading = false;
          this.failed = true;
        }
      })
      .catch(() => {
        if (this.isDestroyed || seq !== this.resolveSeq) {
          return;
        }
        this.loading = false;
        this.failed = true;
      });
  }

  private handleImageLoadError(): void {
    if (this.isDestroyed) {
      return;
    }
    const failedUrl = this.resolvedUrl;
    // Step 0: If a persisted local file became stale/corrupt, evict it and re-download cleanly once
    if (!this.retriedFreshUrl && this.store.isDeviceLocalFileUri(failedUrl)) {
      this.retriedFreshUrl = true;
      this.store.evictCachedImageByUri(failedUrl);
      this.resolveSource(true);
      return;
    }
    // Step 1: If this is a server-minted asset and we haven't refreshed the HMAC token yet, re-mint fresh!
    if (!this.retriedFreshUrl && (this.attachmentId.length > 0 || !/^https?:\/\//i.test(this.urlOrPath.trim()))) {
      this.retriedFreshUrl = true;
      this.resolveSource(true);
      return;
    }
    // Step 2: Bulletproof HarmonyOS local cache fallback via @kit.NetworkKit http.createHttp()
    if (!this.triedLocalDownload && /^https?:\/\//i.test(failedUrl)) {
      this.triedLocalDownload = true;
      const seq = ++this.resolveSeq;
      this.loading = true;
      this.failed = false;
      this.store.downloadImageToLocalCache(failedUrl, this.displayLabel()).then((localUri: string) => {
        if (this.isDestroyed || seq !== this.resolveSeq) {
          return;
        }
        if (localUri.length > 0) {
          this.resolvedUrl = localUri;
          this.loading = false;
          this.failed = false;
          this.onResolved(localUri);
        } else {
          this.loading = false;
          this.failed = true;
        }
      }).catch(() => {
        if (this.isDestroyed || seq !== this.resolveSeq) {
          return;
        }
        this.loading = false;
        this.failed = true;
      });
      return;
    }
    this.failed = true;
  }

  private displayLabel(): string {
    if (this.caption.length > 0) {
      return this.caption;
    }
    if (this.fileName.length > 0) {
      return this.fileName;
    }
    const norm = this.urlOrPath.replace(/\\/g, '/');
    const slash = norm.lastIndexOf('/');
    return slash >= 0 ? norm.substring(slash + 1) : norm;
  }

  private handleTap(): void {
    if (this.resolvedUrl.length === 0) {
      return;
    }
    const label = this.displayLabel();
    this.onTapImage(this.resolvedUrl, label);
  }

  build() {
    Column({ space: this.tileMode ? 0 : 4 }) {
      if (this.loading) {
        Column({ space: 6 }) {
          LoadingProgress()
            .width(18)
            .height(18)
            .color(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
          if (!this.tileMode) {
            Text(I18n.text('正在加载图片…', 'Loading image…'))
              .fontSize(12)
              .fontColor(ThemeTokens.textSecondary(this.store.isDark))
              .maxLines(1)
          }
        }
        .width('100%')
        .height(this.tileMode ? this.tileHeight : 96)
        .borderRadius(this.tileMode ? 12 : 14)
        .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
        .border({ width: 0.6, color: ThemeTokens.borderColor(this.store.isDark) })
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else if (!this.failed && this.resolvedUrl.length > 0) {
        if (this.tileMode) {
          Image(this.resolvedUrl)
            .width('100%')
            .height(this.tileHeight)
            .objectFit(ImageFit.Cover)
            .borderRadius(12)
            .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
            .border({ width: 0.6, color: ThemeTokens.borderColor(this.store.isDark) })
            .onError(() => {
              this.handleImageLoadError();
            })
            .onClick(() => {
              this.handleTap();
            })
        } else {
          Image(this.resolvedUrl)
            .width('100%')
            .constraintSize({ minHeight: 96, maxHeight: this.maxHeight })
            .objectFit(ImageFit.Contain)
            .borderRadius(14)
            .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
            .border({ width: 0.6, color: ThemeTokens.borderColor(this.store.isDark) })
            .onError(() => {
              this.handleImageLoadError();
            })
            .onClick(() => {
              this.handleTap();
            })

          if (this.caption.length > 0) {
            Text(this.caption)
              .fontSize(11.5)
              .fontColor(ThemeTokens.textTertiary(this.store.isDark))
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .padding({ left: 4, right: 4 })
          }
        }
      } else {
        Column({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.picture'))
            .fontSize(this.tileMode ? 18 : 15)
            .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
          Text(this.tileMode ? I18n.text('重试', 'Retry') : `${this.displayLabel() || I18n.text('图片', 'Image')} · ${I18n.text('点击重试', 'Tap to retry')}`)
            .fontSize(11.5)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')
        .height(this.tileMode ? this.tileHeight : 64)
        .padding({ left: 10, right: 10 })
        .borderRadius(this.tileMode ? 12 : 14)
        .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
        .border({ width: 0.6, color: ThemeTokens.borderColor(this.store.isDark) })
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .onClick(() => {
          this.retriedFreshUrl = false;
          this.triedLocalDownload = false;
          this.resolveSource(true);
        })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
