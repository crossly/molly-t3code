import { I18n } from '../common/I18n';
import { ThemeTokens } from '../common/ThemeTokens';
import { QueuedMessage } from '../model/T3Models';
import { T3AppStore } from '../store/T3AppStore';

@ComponentV2
export struct QueueSheet {
  @Param store: T3AppStore = T3AppStore.instance();

  build() {
    Column({ space: 12 }) {
      Row() {
        Text(I18n.text('排队追问管理', 'Queued Follow-ups'))
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(ThemeTokens.textPrimary(this.store.isDark))
          .layoutWeight(1)

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(15)
            .fontColor([ThemeTokens.textPrimary(this.store.isDark)])
        }
        .width(32)
        .height(32)
        .backgroundColor(ThemeTokens.surfaceControlBg(this.store.isDark))
        .onClick(() => {
          this.store.showQueueSheet = false;
        })
      }
      .width('100%')

      if (this.store.currentQueue.length === 0) {
        Text(I18n.text('当前没有排队消息', 'No queued follow-up messages'))
          .fontSize(13.5)
          .fontColor(ThemeTokens.textSecondary(this.store.isDark))
          .padding({ top: 18, bottom: 18 })
      } else {
        ForEach(this.store.currentQueue, (q: QueuedMessage) => {
          Column({ space: 8 }) {
            Text(q.text)
              .fontSize(14)
              .fontColor(ThemeTokens.textPrimary(this.store.isDark))
              .width('100%')
            Row({ space: 8 }) {
              Text(q.createdAt)
                .fontSize(11)
                .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                .layoutWeight(1)
              Button(I18n.text('立即插队引导', 'Steer Now'))
                .height(30)
                .fontSize(12)
                .fontColor('#FFFFFF')
                .backgroundColor(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
                .borderRadius(ThemeTokens.RADIUS_PILL)
                .onClick(() => {
                  this.store.promoteQueuedMessage(q.id);
                  this.store.showQueueSheet = false;
                })
              Button(I18n.text('取消', 'Cancel'))
                .height(30)
                .fontSize(12)
                .fontColor(ThemeTokens.dangerText(this.store.isDark))
                .backgroundColor(ThemeTokens.dangerBg(this.store.isDark))
                .borderRadius(ThemeTokens.RADIUS_PILL)
                .onClick(() => {
                  this.store.removeQueuedMessage(q.id);
                })
            }
            .width('100%')
          }
          .width('100%')
          .padding(12)
          .borderRadius(ThemeTokens.RADIUS_MD)
          .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
          .border({ width: 0.7, color: ThemeTokens.borderColor(this.store.isDark) })
        }, (q: QueuedMessage) => q.id)
      }
    }
    .width('100%')
    .constraintSize({ maxWidth: 480 })
    .padding(18)
    .borderRadius(ThemeTokens.RADIUS_XL)
    .backgroundEffect(ThemeTokens.glassSheet(this.store.isDark))
    .border({ width: 0.8, color: ThemeTokens.borderColor(this.store.isDark) })
  }
}
