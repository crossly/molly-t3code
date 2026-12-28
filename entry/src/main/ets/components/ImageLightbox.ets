import { I18n } from '../common/I18n';
import { MotionTokens } from '../common/MotionTokens';
import { T3AppStore } from '../store/T3AppStore';
import { WindowInsets } from './WindowInsets';

/**
 * Native HarmonyOS Gallery-Grade Full-Screen Image Lightbox:
 * - Native Swiper for 120Hz finger-tracking left/right swipe between gallery images
 * - REGRESSION GUARD (HarmonyOS Gesture Arena & Hit-Testing):
 *     1. NEVER wrap top & bottom HUD bars in a full-screen `Column() { TopBar; Blank(); BottomBar }`
 *        overlay above `Swiper` — in ArkUI, `Blank()` keeps `HitTestMode.Default` even when its
 *        parent has `HitTestMode.None`, silently swallowing ALL center-screen swipes and taps.
 *        Top HUD and Bottom HUD MUST remain independent `.position(...)`-anchored siblings.
 *     2. TapGesture & PinchGesture MUST stay on `.parallelGesture(...)` so they NEVER steal
 *        horizontal drags from the parent `Swiper`.
 *     3. One-finger PanGesture for zoomed panning MUST be gated by `.onGestureJudgeBegin(...)`
 *        returning `GestureJudgeResult.REJECT` whenever `!this.isZoomed()`, so `Swiper` gets
 *        100% unobstructed horizontal swipe recognition at 1x zoom on all HarmonyOS API versions.
 *     4. Dynamic gallery hydration updates `SwiperController.changeIndex(target, false)` cleanly
 *        with brief spurious-onChange suppression so expanding 1 -> N images never snaps back to 0.
 */
@ComponentV2
export struct ImageLightbox {
  @Param store: T3AppStore = T3AppStore.instance();
  @Param insets: WindowInsets = WindowInsets.connect();
  @Event onClose: () => void = () => {};

  @Local zoomScale: number = 1;
  @Local offsetX: number = 0;
  @Local offsetY: number = 0;
  @Local chromeVisible: boolean = true;

  private swiperController: SwiperController = new SwiperController();
  private pinchBaseScale: number = 1;
  private panBaseX: number = 0;
  private panBaseY: number = 0;
  private lastPanEndMs: number = 0;
  private suppressOnChangeUntilMs: number = 0;
  private syncIndexTimer: number = -1;
  private isDestroyed: boolean = false;

  aboutToAppear(): void {
    this.isDestroyed = false;
  }

  aboutToDisappear(): void {
    this.isDestroyed = true;
    if (this.syncIndexTimer !== -1) {
      clearTimeout(this.syncIndexTimer);
      this.syncIndexTimer = -1;
    }
  }

  @Monitor('store.lightboxImages')
  onGalleryListChanged(): void {
    if (this.isDestroyed) {
      return;
    }
    const targetIdx = this.store.lightboxIndex;
    this.suppressOnChangeUntilMs = Date.now() + 220;
    if (this.syncIndexTimer !== -1) {
      clearTimeout(this.syncIndexTimer);
    }
    this.syncIndexTimer = setTimeout(() => {
      this.syncIndexTimer = -1;
      if (this.isDestroyed) {
        return;
      }
      try {
        this.swiperController.changeIndex(targetIdx, false);
      } catch (_e) {}
    }, 16);
  }

  private galleryUrls(): string[] {
    if (this.store.lightboxImages.length > 0) {
      return this.store.lightboxImages;
    }
    return this.store.lightboxImageUrl.length > 0 ? [this.store.lightboxImageUrl] : [];
  }

  private hasGallery(): boolean {
    return this.galleryUrls().length > 1;
  }

  private isZoomed(): boolean {
    return this.zoomScale > 1.05;
  }

  private resetTransform(animate: boolean): void {
    const apply = (): void => {
      this.zoomScale = 1;
      this.offsetX = 0;
      this.offsetY = 0;
    };
    if (animate) {
      MotionTokens.animateSnappy(this.store.settings.reduceMotion, apply);
    } else {
      apply();
    }
  }

  private toggleZoom(): void {
    MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
      if (this.zoomScale > 1.15) {
        this.zoomScale = 1;
        this.offsetX = 0;
        this.offsetY = 0;
      } else {
        this.zoomScale = 2.5;
        this.offsetX = 0;
        this.offsetY = 0;
      }
    });
  }

  private clampOffsets(x: number, y: number, scale: number): void {
    const w = this.insets.widthVp > 0 ? this.insets.widthVp : 390;
    const h = this.insets.heightVp > 0 ? this.insets.heightVp : 760;
    const maxX = Math.max(0, (w * (scale - 1)) / 2);
    const maxY = Math.max(0, (h * 0.72 * (scale - 1)) / 2);
    this.offsetX = Math.max(-maxX, Math.min(maxX, x));
    this.offsetY = Math.max(-maxY, Math.min(maxY, y));
  }

  private zoomLabel(): string {
    if (this.zoomScale <= 1.05) {
      return '2×';
    }
    return `${this.zoomScale.toFixed(1).replace(/\.0$/, '')}× → 1×`;
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      // Swipeable Full-Screen Gallery Stage
      Swiper(this.swiperController) {
        ForEach(this.galleryUrls(), (url: string, idx: number) => {
          Stack({ alignContent: Alignment.Center }) {
            Image(url)
              .width('100%')
              .height('100%')
              .objectFit(ImageFit.Contain)
              .draggable(false)
              .scale({
                x: idx === this.store.lightboxIndex ? this.zoomScale : 1,
                y: idx === this.store.lightboxIndex ? this.zoomScale : 1
              })
              .translate({
                x: idx === this.store.lightboxIndex ? this.offsetX : 0,
                y: idx === this.store.lightboxIndex ? this.offsetY : 0
              })
          }
          .width('100%')
          .height('100%')
          .clip(true)
          // Tap & Pinch run in parallel so they NEVER compete with Swiper horizontal swipe
          .parallelGesture(
            GestureGroup(GestureMode.Parallel,
              GestureGroup(GestureMode.Exclusive,
                TapGesture({ count: 2 })
                  .onAction(() => {
                    this.toggleZoom();
                  }),
                TapGesture({ count: 1 })
                  .onAction(() => {
                    if (Date.now() - this.lastPanEndMs < 280) {
                      return;
                    }
                    MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
                      this.chromeVisible = !this.chromeVisible;
                    });
                  })
              ),
              PinchGesture({ fingers: 2, distance: 3 })
                .onActionStart(() => {
                  this.pinchBaseScale = this.zoomScale;
                })
                .onActionUpdate((event: GestureEvent) => {
                  const next = Math.max(0.85, Math.min(4.0, this.pinchBaseScale * event.scale));
                  this.zoomScale = next;
                  this.clampOffsets(this.offsetX, this.offsetY, Math.max(1, next));
                })
                .onActionEnd(() => {
                  if (this.zoomScale < 1.05) {
                    this.resetTransform(true);
                  }
                })
            )
          )
          // Zoomed 1-finger PanGesture — REJECTED at 1x via onGestureJudgeBegin so Swiper ALWAYS swipes freely!
          .gesture(
            PanGesture({ fingers: 1, direction: PanDirection.All, distance: 4 })
              .onActionStart(() => {
                if (this.isZoomed()) {
                  this.panBaseX = this.offsetX;
                  this.panBaseY = this.offsetY;
                }
              })
              .onActionUpdate((event: GestureEvent) => {
                if (this.isZoomed()) {
                  this.clampOffsets(
                    this.panBaseX + event.offsetX,
                    this.panBaseY + event.offsetY,
                    this.zoomScale
                  );
                }
              })
              .onActionEnd(() => {
                this.lastPanEndMs = Date.now();
              })
          )
          .onGestureJudgeBegin((gestureInfo: GestureInfo, _event: BaseGestureEvent): GestureJudgeResult => {
            if (!gestureInfo.isSystemGesture && gestureInfo.type === GestureControl.GestureType.PAN_GESTURE && !this.isZoomed()) {
              return GestureJudgeResult.REJECT;
            }
            return GestureJudgeResult.CONTINUE;
          })
        }, (url: string, idx: number) => `${idx}_${url}`)
      }
      .index(this.store.lightboxIndex)
      .loop(false)
      .indicator(false)
      .cachedCount(2)
      .duration(this.store.settings.reduceMotion ? 0 : 240)
      .curve(Curve.FastOutSlowIn)
      .disableSwipe(this.isZoomed())
      .width('100%')
      .height('100%')
      .onChange((index: number) => {
        if (Date.now() < this.suppressOnChangeUntilMs && index !== this.store.lightboxIndex) {
          return;
        }
        this.resetTransform(false);
        this.store.setLightboxIndex(index);
      })

      // Floating Top HUD Bar (independent top-only bar; ZERO full-screen Column/Blank overlay above Swiper!)
      if (this.chromeVisible) {
        Row({ space: 10 }) {
          Column({ space: 2 }) {
            Text(
              this.store.lightboxCaption.length > 0
                ? this.store.lightboxCaption
                : I18n.text('图片预览', 'Image Preview')
            )
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            if (this.hasGallery()) {
              Text(`${this.store.lightboxIndex + 1} / ${this.galleryUrls().length}`)
                .fontSize(12)
                .fontColor('#B8FFFFFF')
            }
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Button(this.zoomLabel())
            .fontSize(12.5)
            .fontWeight(600)
            .height(34)
            .padding({ left: 12, right: 12, top: 0, bottom: 0 })
            .borderRadius(17)
            .backgroundColor(this.isZoomed() ? '#D92563EB' : '#99000000')
            .border({ width: 0.8, color: '#44FFFFFF' })
            .fontColor('#FFFFFF')
            .onClick(() => {
              this.toggleZoom();
            })

          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(15)
              .fontColor(['#FFFFFF'])
          }
          .width(34)
          .height(34)
          .backgroundColor('#99000000')
          .border({ width: 0.8, color: '#44FFFFFF' })
          .onClick(() => {
            this.onClose();
          })
        }
        .width('100%')
        .position({ left: 0, top: 0 })
        .padding({
          left: 16,
          right: 16,
          top: this.insets.statusBarVp + 10,
          bottom: 18
        })
        .linearGradient({
          direction: GradientDirection.Bottom,
          colors: [['#E6000000', 0.0], ['#99000000', 0.62], ['#00000000', 1.0]]
        })
      }

      // Floating Bottom Gallery Indicator + Prev/Next Controls (independent bottom-only bar)
      if (this.chromeVisible && this.hasGallery()) {
        Column({ space: 10 }) {
          Row({ space: 6 }) {
            ForEach(this.galleryUrls(), (_u: string, dIdx: number) => {
              Row()
                .width(dIdx === this.store.lightboxIndex ? 18 : 6)
                .height(6)
                .borderRadius(3)
                .backgroundColor(dIdx === this.store.lightboxIndex ? '#FFFFFF' : '#66FFFFFF')
            }, (_u: string, dIdx: number) => `dot_${dIdx}_${dIdx === this.store.lightboxIndex ? 1 : 0}`)
          }
          .justifyContent(FlexAlign.Center)

          Row({ space: 20 }) {
            Button({ type: ButtonType.Circle }) {
              SymbolGlyph($r('sys.symbol.chevron_left'))
                .fontSize(17)
                .fontColor([this.store.lightboxIndex > 0 ? '#FFFFFF' : '#55FFFFFF'])
            }
            .width(40)
            .height(40)
            .backgroundColor('#99000000')
            .border({ width: 0.8, color: '#3DFFFFFF' })
            .enabled(this.store.lightboxIndex > 0)
            .onClick(() => {
              this.resetTransform(false);
              this.swiperController.showPrevious();
            })

            Text(
              this.isZoomed()
                ? I18n.text('双指捏合 / 拖拽查看 · 双击还原', 'Pinch or drag · Double-tap to reset')
                : I18n.text('左右滑动切换 · 双击放大', 'Swipe to switch · Double-tap to zoom')
            )
              .fontSize(11.5)
              .fontColor('#E6FFFFFF')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: Math.min(210, Math.max(80, this.insets.widthVp - 152)) })

            Button({ type: ButtonType.Circle }) {
              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(17)
                .fontColor([this.store.lightboxIndex < this.galleryUrls().length - 1 ? '#FFFFFF' : '#55FFFFFF'])
            }
            .width(40)
            .height(40)
            .backgroundColor('#99000000')
            .border({ width: 0.8, color: '#3DFFFFFF' })
            .enabled(this.store.lightboxIndex < this.galleryUrls().length - 1)
            .onClick(() => {
              this.resetTransform(false);
              this.swiperController.showNext();
            })
          }
          .padding({ left: 16, right: 16 })
          .justifyContent(FlexAlign.Center)
        }
        .width('100%')
        .position({ left: 0, bottom: 0 })
        .padding({ top: 18, bottom: Math.max(18, this.insets.navBarVp + 14) })
        .linearGradient({
          direction: GradientDirection.Top,
          colors: [['#E6000000', 0.0], ['#99000000', 0.65], ['#00000000', 1.0]]
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#F8000000')
  }
}
