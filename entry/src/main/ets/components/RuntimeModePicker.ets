import { I18n } from '../common/I18n';
import { MotionTokens } from '../common/MotionTokens';
import { ThemeTokens } from '../common/ThemeTokens';
import { ReasoningEffort, RuntimeMode } from '../model/T3Models';

export const ALL_RUNTIME_MODES: RuntimeMode[] = [
  'approval-required',
  'auto-accept-edits',
  'auto',
  'full-access'
];

export function runtimeModeLabel(mode: RuntimeMode): string {
  if (mode === 'approval-required') {
    return I18n.text('需审批', 'Supervised');
  }
  if (mode === 'auto-accept-edits') {
    return I18n.text('自动接受编辑', 'Auto-accept edits');
  }
  if (mode === 'auto') {
    return I18n.text('自动', 'Auto');
  }
  return I18n.text('完全访问', 'Full access');
}

export function runtimeModeDescription(mode: RuntimeMode): string {
  if (mode === 'approval-required') {
    return I18n.text(
      '执行命令和修改文件前询问。',
      'Ask before commands and file changes.'
    );
  }
  if (mode === 'auto-accept-edits') {
    return I18n.text(
      '自动批准编辑，其他操作前询问。',
      'Auto-approve edits, ask before other actions.'
    );
  }
  if (mode === 'auto') {
    return I18n.text(
      '支持此模式的提供方会自动批准常规操作，其他提供方仍会询问。',
      'Supported providers approve routine actions; others still ask.'
    );
  }
  return I18n.text(
    '允许执行命令和编辑，无需确认。',
    'Allow commands and edits without prompts.'
  );
}

export function runtimeModeShortLabel(mode: RuntimeMode): string {
  if (mode === 'approval-required') {
    return I18n.text('需审批', 'Supervised');
  }
  if (mode === 'auto-accept-edits') {
    return I18n.text('自动编辑', 'Auto edits');
  }
  if (mode === 'auto') {
    return I18n.text('自动', 'Auto');
  }
  return I18n.text('全权', 'Full');
}

export function reasoningEffortShortLabel(ef: ReasoningEffort): string {
  if (ef === 'none') {
    return I18n.text('关闭', 'Off');
  }
  if (ef === 'minimal') {
    return I18n.text('极简', 'Min');
  }
  if (ef === 'low') {
    return I18n.text('低', 'Low');
  }
  if (ef === 'medium') {
    return I18n.text('中', 'Med');
  }
  if (ef === 'high') {
    return I18n.text('高', 'High');
  }
  if (ef === 'xhigh') {
    return I18n.text('超高', 'X-High');
  }
  return I18n.text('极高', 'Max');
}

export function runtimeModeIcon(mode: RuntimeMode): Resource {
  if (mode === 'approval-required') {
    return $r('app.media.ic_perm_supervised');
  }
  if (mode === 'auto-accept-edits') {
    return $r('app.media.ic_perm_auto_edits');
  }
  if (mode === 'auto') {
    return $r('app.media.ic_perm_auto');
  }
  return $r('app.media.ic_perm_full_access');
}

/**
 * Official T3 Code 4-tier Permissions Card:
 * - Segmented icon track: Supervised / Auto-accept edits / Auto / Full access
 * - Live selected title + official bilingual description synced verbatim with T3 Code desktop
 */
@ComponentV2
export struct RuntimeModePicker {
  @Param selected: RuntimeMode = 'full-access';
  @Param isDark: boolean = true;
  @Param reduceMotion: boolean = false;
  @Param compact: boolean = false;
  @Event onSelect: (mode: RuntimeMode) => void = () => {};

  build() {
    Column({ space: this.compact ? 8 : 10 }) {
      Text(I18n.text('权限', 'Permissions'))
        .fontSize(12.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(ThemeTokens.textSecondary(this.isDark))
        .width('100%')

      // 4-slot equal-width icon segmented control (zero horizontal scroll)
      Row({ space: 2 }) {
        ForEach(ALL_RUNTIME_MODES, (mode: RuntimeMode) => {
          Row() {
            Image(runtimeModeIcon(mode))
              .width(18)
              .height(18)
              .objectFit(ImageFit.Contain)
              .fillColor(
                this.selected === mode
                  ? ThemeTokens.textPrimary(this.isDark)
                  : ThemeTokens.textSecondary(this.isDark)
              )
          }
          .layoutWeight(1)
          .height(this.compact ? 34 : 38)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .borderRadius(9)
          .backgroundColor(
            this.selected === mode
              ? (this.isDark ? '#2C2E33' : '#FFFFFF')
              : Color.Transparent
          )
          .border(
            this.selected === mode
              ? { width: 0.5, color: this.isDark ? '#3E4148' : '#E2E4E9' }
              : { width: 0, color: Color.Transparent }
          )
          .stateStyles({
            normal: { .opacity(1) },
            pressed: { .opacity(0.75) }
          })
          .onClick(() => {
            if (this.selected !== mode) {
              MotionTokens.animateSnappy(this.reduceMotion, () => {
                this.onSelect(mode);
              });
            }
          })
        }, (mode: RuntimeMode) => `${mode}_${this.selected === mode ? 1 : 0}_${this.isDark ? 1 : 0}`)
      }
      .width('100%')
      .padding(3)
      .borderRadius(12)
      .backgroundColor(ThemeTokens.surfaceControlBg(this.isDark))
      .border({ width: 0.5, color: ThemeTokens.borderSubtle(this.isDark) })

      // Live Selected Mode Title + Official Description
      Column({ space: 3 }) {
        Text(runtimeModeLabel(this.selected))
          .fontSize(this.compact ? 14 : 15)
          .fontWeight(600)
          .fontColor(ThemeTokens.textPrimary(this.isDark))
        Text(runtimeModeDescription(this.selected))
          .fontSize(12.5)
          .lineHeight(18)
          .fontColor(ThemeTokens.textSecondary(this.isDark))
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
    }
    .width('100%')
    .padding(this.compact ? { left: 12, right: 12, top: 10, bottom: 11 } : { left: 14, right: 14, top: 12, bottom: 13 })
    .borderRadius(16)
    .backgroundColor(ThemeTokens.groupedCardBg(this.isDark))
    .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.isDark) })
  }
}
