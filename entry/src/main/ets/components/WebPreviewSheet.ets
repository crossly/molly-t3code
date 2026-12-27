import { webview } from '@kit.ArkWeb';
import { I18n } from '../common/I18n';
import { ThemeTokens } from '../common/ThemeTokens';
import { T3AppStore } from '../store/T3AppStore';
import { WindowInsets } from './WindowInsets';

/**
 * Full-Screen Native HarmonyOS ArkWeb Preview Sheet for:
 * - Host offline HTML pages (e.g. `china-charge-atlas.html`, reports, charts) downloaded via `assets.createUrl`
 * - Host local dev servers (`localhost` / `127.0.0.1` auto-rewritten to connected Mac LAN IP)
 * - LAN / interactive web previews with full JS, DOM storage, pinch-zoom, and page history navigation
 */
@ComponentV2
export struct WebPreviewSheet {
  @Param store: T3AppStore = T3AppStore.instance();
  @Param insets: WindowInsets = WindowInsets.connect();
  @Event onClose: () => void = () => {};

  @Local pageTitle: string = '';
  @Local loadProgress: number = 0;
  @Local canGoBack: boolean = false;

  private webController: webview.WebviewController = new webview.WebviewController();
  private webAttached: boolean = false;
  private lastLoadedUrl: string = '';
  private isDestroyed: boolean = false;

  aboutToAppear(): void {
    this.isDestroyed = false;
  }

  aboutToDisappear(): void {
    this.isDestroyed = true;
    this.webAttached = false;
    try {
      this.webController.stop();
      this.webController.loadUrl('about:blank');
    } catch (_e) {}
  }

  @Monitor('store.webPreviewUrl')
  onPreviewUrlChanged(): void {
    if (this.isDestroyed || !this.webAttached) {
      return;
    }
    const nextUrl = this.store.webPreviewUrl;
    if (nextUrl.length > 0 && nextUrl !== this.lastLoadedUrl) {
      this.lastLoadedUrl = nextUrl;
      this.loadProgress = 0;
      try {
        this.webController.loadUrl(nextUrl);
      } catch (_e) {}
    }
  }

  private displayTitle(): string {
    if (this.pageTitle.trim().length > 0 && !this.pageTitle.startsWith('file://')) {
      return this.pageTitle.trim();
    }
    return this.store.webPreviewTitle.length > 0
      ? this.store.webPreviewTitle
      : I18n.text('网页预览', 'Web Preview');
  }

  private isHttpUrl(): boolean {
    return /^https?:\/\//i.test(this.store.webPreviewUrl);
  }

  private updateNavState(): void {
    try {
      this.canGoBack = this.webController.accessBackward();
    } catch (_e) {}
  }

  build() {
    Column({ space: 0 }) {
      // Compact Top Toolbar (safe-area aware)
      Row({ space: 6 }) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(15)
            .fontColor([ThemeTokens.textPrimary(this.store.isDark)])
        }
        .width(32)
        .height(32)
        .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
        .onClick(() => {
          this.onClose();
        })

        if (this.canGoBack) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(15)
              .fontColor([ThemeTokens.textPrimary(this.store.isDark)])
          }
          .width(30)
          .height(30)
          .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
          .onClick(() => {
            try {
              this.webController.backward();
            } catch (_e) {}
          })
        }

        Column({ space: 1 }) {
          Text(this.displayTitle())
            .fontSize(14)
            .fontWeight(600)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.store.webPreviewSubtitle.length > 0) {
            Text(this.store.webPreviewSubtitle)
              .fontSize(10.5)
              .fontFamily('monospace')
              .fontColor(ThemeTokens.textTertiary(this.store.isDark))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        .clip(true)

        if (this.store.webPreviewUrl.length > 0 && !this.store.webPreviewLoading) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.arrow_clockwise'))
              .fontSize(14)
              .fontColor([ThemeTokens.textPrimary(this.store.isDark)])
          }
          .width(30)
          .height(30)
          .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
          .onClick(() => {
            try {
              this.webController.refresh();
            } catch (_e) {}
          })
        }

        if (this.isHttpUrl()) {
          Text(I18n.text('浏览器', 'Browser'))
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
            .padding({ left: 9, right: 9, top: 6, bottom: 6 })
            .borderRadius(99)
            .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))
            .onClick(() => {
              this.store.openExternalUrl(this.store.webPreviewUrl);
            })
        }
      }
      .width('100%')
      .padding({
        left: 10,
        right: 10,
        top: this.insets.statusBarVp + 5,
        bottom: 7
      })
      .backgroundColor(ThemeTokens.screenBg(this.store.isDark))
      .border({ width: { bottom: 0.5 }, color: ThemeTokens.borderColor(this.store.isDark) })

      // Thin progress indicator
      if (this.loadProgress > 0 && this.loadProgress < 100) {
        Progress({ value: this.loadProgress, total: 100, type: ProgressType.Linear })
          .width('100%')
          .height(2)
          .color(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
          .backgroundColor(Color.Transparent)
      }

      // Main Stage: Loading / Error / ArkWeb
      if (this.store.webPreviewLoading) {
        Column({ space: 10 }) {
          LoadingProgress()
            .width(28)
            .height(28)
            .color(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
          Text(I18n.text('正在从主机拉取网页…', 'Loading page from host…'))
            .fontSize(13)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
          if (this.store.webPreviewSubtitle.length > 0) {
            Text(this.store.webPreviewSubtitle)
              .fontSize(11)
              .fontFamily('monospace')
              .fontColor(ThemeTokens.textTertiary(this.store.isDark))
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .textAlign(TextAlign.Center)
              .padding({ left: 24, right: 24 })
          }
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(ThemeTokens.screenBg(this.store.isDark))
      } else if (this.store.webPreviewError.length > 0) {
        Column({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.exclamationmark_triangle_fill'))
            .fontSize(28)
            .fontColor([ThemeTokens.dangerText(this.store.isDark)])
          Text(I18n.text('网页加载失败', 'Failed to open page'))
            .fontSize(14.5)
            .fontWeight(600)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
          Text(this.store.webPreviewError)
            .fontSize(12)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            .textAlign(TextAlign.Center)
            .padding({ left: 24, right: 24 })
          Button(I18n.text('关闭', 'Close'))
            .height(36)
            .fontSize(13)
            .backgroundColor(ThemeTokens.prominentActionBg(this.store.isDark))
            .fontColor(ThemeTokens.prominentActionFg(this.store.isDark))
            .borderRadius(99)
            .onClick(() => {
              this.onClose();
            })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(ThemeTokens.screenBg(this.store.isDark))
      } else if (this.store.webPreviewUrl.length > 0) {
        Web({ src: this.store.webPreviewUrl, controller: this.webController })
          .width('100%')
          .layoutWeight(1)
          .javaScriptAccess(true)
          .domStorageAccess(true)
          .databaseAccess(false)
          .fileAccess(this.store.webPreviewUrl.startsWith('file://'))
          .imageAccess(true)
          .zoomAccess(true)
          .overviewModeAccess(true)
          .mixedMode(MixedMode.Compatible)
          .onControllerAttached(() => {
            this.webAttached = true;
            this.lastLoadedUrl = this.store.webPreviewUrl;
          })
          .onProgressChange((event) => {
            if (!this.isDestroyed && event) {
              this.loadProgress = event.newProgress;
            }
          })
          .onTitleReceive((event) => {
            if (!this.isDestroyed && event && event.title.length > 0) {
              this.pageTitle = event.title;
            }
          })
          .onPageEnd(() => {
            if (!this.isDestroyed) {
              this.loadProgress = 100;
              this.updateNavState();
            }
          })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(ThemeTokens.screenBg(this.store.isDark))
  }
}
