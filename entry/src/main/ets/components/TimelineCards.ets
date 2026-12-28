import { pasteboard } from '@kit.BasicServicesKit';
import { AppLifecycleState } from '../common/AppLifecycleState';
import { I18n } from '../common/I18n';
import { MotionTokens } from '../common/MotionTokens';
import { ThemeTokens } from '../common/ThemeTokens';
import { ComposerAttachment, ThreadMessageItem, TodoItem, ToolCallDetail } from '../model/T3Models';
import { T3AppStore } from '../store/T3AppStore';
import { AdaptiveImageGrid, AdaptiveImageItem } from './AdaptiveImageGrid';
import { MarkdownView } from './MarkdownView';
import { WindowInsets } from './WindowInsets';

/**
 * T3 Code Desktop-style collapsible Tasks X/Y checklist (`任务 0/4 · Active step ... 8:36 PM v`):
 * - Automatically expanded while the checklist is actively running so live step progress is immediately visible
 * - Neatly collapsed once completed (or toggled anytime by tapping the header)
 */
@ComponentV2
struct TodoChecklistView {
  @Param item: ThreadMessageItem = new ThreadMessageItem();
  @Param store: T3AppStore = T3AppStore.instance();
  @Local userHasToggled: boolean = false;
  @Local localExpanded: boolean = false;

  @Monitor('item.id')
  onTodoItemRecycled(): void {
    // Reset local toggle state cleanly when ArkUI Repeat recycles this template for another checklist
    this.userHasToggled = false;
    this.localExpanded = false;
  }

  private isExpandedNow(): boolean {
    if (this.userHasToggled) {
      return this.localExpanded;
    }
    return this.item.expanded || this.item.toolStatus === 'running';
  }

  private doneCount(): number {
    let n = 0;
    for (let i = 0; i < this.item.todoItems.length; i++) {
      if (this.item.todoItems[i].done) {
        n++;
      }
    }
    return n;
  }

  private activeStepLabel(): string {
    for (let i = 0; i < this.item.todoItems.length; i++) {
      if (this.item.todoItems[i].active) {
        return this.item.todoItems[i].label;
      }
    }
    return '';
  }

  private headerLabel(): string {
    const done = this.doneCount();
    const total = this.item.todoItems.length;
    const base = I18n.text(`任务 ${done}/${total}`, `Tasks ${done}/${total}`);
    const active = this.activeStepLabel();
    if (active.length > 0) {
      return `${base} · ${active}`;
    }
    return base;
  }

  build() {
    Column({ space: 5 }) {
      Row({ space: 6 }) {
        SymbolGlyph($r('sys.symbol.list_bullet'))
          .fontSize(13)
          .fontColor([ThemeTokens.textSecondary(this.store.isDark)])

        Text(this.headerLabel())
          .fontSize(this.store.scaledChatFont(12.5, 11, 17.5))
          .fontWeight(FontWeight.Medium)
          .fontColor(ThemeTokens.textPrimary(this.store.isDark))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        if (this.item.timestamp.length > 0) {
          Text(this.item.timestamp)
            .fontSize(11)
            .fontColor(ThemeTokens.textTertiary(this.store.isDark))
        }

        SymbolGlyph(this.isExpandedNow() ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
          .fontSize(10.5)
          .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
      }
      .width('100%')
      .padding({ left: 9, right: 9, top: 6, bottom: 6 })
      .borderRadius(9)
      .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
      .border({ width: 0.5, color: ThemeTokens.borderSubtle(this.store.isDark) })
      .onClick(() => {
        const next = !this.isExpandedNow();
        MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
          this.userHasToggled = true;
          this.localExpanded = next;
        });
      })

      if (this.isExpandedNow()) {
        Column({ space: 5 }) {
          ForEach(this.item.todoItems, (td: TodoItem) => {
            Row({ space: 7 }) {
              if (td.done) {
                SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
                  .fontSize(13)
                  .fontColor([ThemeTokens.successText(this.store.isDark)])
                  .margin({ top: 2 })
              } else if (td.failed) {
                SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
                  .fontSize(13)
                  .fontColor([ThemeTokens.dangerText(this.store.isDark)])
                  .margin({ top: 2 })
              } else if (td.active) {
                // Concentric active-step bullseye indicator matching T3 Code Desktop (`◉`)
                Stack({ alignContent: Alignment.Center }) {
                  Row()
                    .width(12)
                    .height(12)
                    .borderRadius(99)
                    .border({ width: 1.2, color: ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent) })
                  Row()
                    .width(5)
                    .height(5)
                    .borderRadius(99)
                    .backgroundColor(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
                }
                .width(13)
                .height(13)
                .margin({ top: 2 })
              } else {
                SymbolGlyph($r('sys.symbol.circle'))
                  .fontSize(12.5)
                  .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
                  .margin({ top: 2 })
              }

              Text(td.label)
                .fontSize(this.store.scaledChatFont(12, 11, 17))
                .lineHeight(Math.round(this.store.scaledChatFont(12, 11, 17) * 1.44 * 10) / 10)
                .fontWeight(td.active ? FontWeight.Medium : FontWeight.Regular)
                .fontColor(
                  td.done || td.skipped
                    ? ThemeTokens.textTertiary(this.store.isDark)
                    : (td.active
                        ? ThemeTokens.textPrimary(this.store.isDark)
                        : ThemeTokens.textSecondary(this.store.isDark))
                )
                .decoration({
                  type: td.done || td.skipped ? TextDecorationType.LineThrough : TextDecorationType.None
                })
                .layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
          }, (td: TodoItem) => `${td.id}_${td.done}_${td.active}_${td.failed}_${td.skipped}_${td.label.length}`)
        }
        .width('100%')
        .padding({ left: 10, right: 6, top: 2, bottom: 3 })
      }
    }
    .width('100%')
  }
}

/**
 * Unified Per-Turn Status & Duration Footer (anchored at the BOTTOM of each turn):
 * - Active run: fuses contextual live activity ("正在生成" / "正在执行命令" / "Generating" / "Thinking")
 *   with live 1s ticking duration ("已运行 2 分 14 秒" / "Working for 2m 14s") in one sleek pill right
 *   beneath the latest progress so users never have to scroll back to the top of a long turn.
 * - Completed run: settles smoothly in-place into a calm editorial hairline footer ("工作了 3 分 34 秒" / "Worked for 3m 34s").
 */
@ComponentV2
struct RunDurationFooterView {
  @Param item: ThreadMessageItem = new ThreadMessageItem();
  @Param store: T3AppStore = T3AppStore.instance();
  @Param isActive: boolean = true;
  @Local lifecycle: AppLifecycleState = AppLifecycleState.connect();
  @Local nowMs: number = Date.now();
  private tickTimer: number = -1;

  aboutToAppear(): void {
    this.syncTimer();
  }

  aboutToDisappear(): void {
    this.stopTimer();
  }

  @Monitor('item.id', 'item.runIsActive', 'item.runStartMs', 'lifecycle.inBackground', 'isActive')
  onTimerStateChanged(): void {
    this.syncTimer();
  }

  private stopTimer(): void {
    if (this.tickTimer !== -1) {
      clearInterval(this.tickTimer);
      this.tickTimer = -1;
    }
  }

  private syncTimer(): void {
    if (this.isActive && this.item.runIsActive && !this.lifecycle.inBackground) {
      this.nowMs = Date.now();
      if (this.tickTimer === -1) {
        this.tickTimer = setInterval(() => {
          this.nowMs = Date.now();
        }, 1000);
      }
    } else {
      this.stopTimer();
    }
  }

  private elapsedSpan(): string {
    const elapsedMs = this.item.runIsActive
      ? Math.max(0, this.nowMs - (this.item.runStartMs > 0 ? this.item.runStartMs : this.nowMs))
      : Math.max(0, this.item.runDurationMs);
    const totalSec = Math.max(0, Math.floor(elapsedMs / 1000));
    const hrs = Math.floor(totalSec / 3600);
    const mins = Math.floor((totalSec % 3600) / 60);
    const secs = totalSec % 60;

    let zhSpan = '';
    let enSpan = '';
    if (hrs > 0) {
      zhSpan = secs > 0 ? `${hrs} 小时 ${mins} 分 ${secs} 秒` : `${hrs} 小时 ${mins} 分`;
      enSpan = secs > 0 ? `${hrs}h ${mins}m ${secs}s` : `${hrs}h ${mins}m`;
    } else if (mins > 0) {
      zhSpan = `${mins} 分 ${secs} 秒`;
      enSpan = `${mins}m ${secs}s`;
    } else {
      zhSpan = `${secs} 秒`;
      enSpan = `${secs}s`;
    }
    return I18n.text(zhSpan, enSpan);
  }

  private activePhaseLabel(): string {
    const p = this.item.runPhase;
    if (p === 'generating') {
      return I18n.text('正在生成', 'Generating');
    }
    if (p === 'thinking') {
      return I18n.text('正在思考', 'Thinking');
    }
    if (p === 'command') {
      return I18n.text('正在执行命令', 'Running command');
    }
    if (p === 'edit') {
      return I18n.text('正在修改文件', 'Editing files');
    }
    if (p === 'search') {
      return I18n.text('正在检索', 'Searching');
    }
    if (p === 'tool') {
      return I18n.text('正在调用工具', 'Running tool');
    }
    if (p === 'subagent') {
      return I18n.text('子代理执行中', 'Running subagent');
    }
    return I18n.text('正在处理', 'Working');
  }

  private isGenericEnWorking(): boolean {
    return I18n.language() !== 'zh' && (this.item.runPhase === '' || this.item.runPhase === 'working');
  }

  private completedLabel(): string {
    const span = this.elapsedSpan();
    return I18n.text(`工作了 ${span}`, `Worked for ${span}`);
  }

  build() {
    if (this.item.runIsActive) {
      Row() {
        Row({ space: 7 }) {
          LoadingProgress()
            .width(12.5)
            .height(12.5)
            .color(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
            .flexShrink(0)

          if (this.isGenericEnWorking()) {
            Text() {
              Span('Working')
                .fontWeight(FontWeight.Medium)
                .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
              Span(` for ${this.elapsedSpan()}`)
                .fontWeight(FontWeight.Regular)
                .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            }
            .fontSize(this.store.scaledChatFont(12, 11, 16.5))
            .lineHeight(Math.round(this.store.scaledChatFont(12, 11, 16.5) * 1.35 * 10) / 10)
            .flexShrink(1)
          } else {
            Text() {
              Span(this.activePhaseLabel())
                .fontWeight(FontWeight.Medium)
                .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
              Span(' · ')
                .fontColor(ThemeTokens.textTertiary(this.store.isDark))
              Span(I18n.text(`已运行 ${this.elapsedSpan()}`, `Working for ${this.elapsedSpan()}`))
                .fontWeight(FontWeight.Regular)
                .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            }
            .fontSize(this.store.scaledChatFont(12, 11, 16.5))
            .lineHeight(Math.round(this.store.scaledChatFont(12, 11, 16.5) * 1.35 * 10) / 10)
            .flexShrink(1)
          }
        }
        .alignItems(VerticalAlign.Center)
        .constraintSize({ maxWidth: '100%' })
        .padding({ left: 10, right: 12, top: 5.5, bottom: 5.5 })
        .borderRadius(999)
        .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))
        .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
      }
      .width('100%')
      .padding({ left: 1, right: 1, top: 4, bottom: 2 })
    } else {
      Row({ space: 8 }) {
        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.checkmark'))
            .fontSize(this.store.scaledChatFont(10.5, 10, 14))
            .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
          Text(this.completedLabel())
            .fontSize(this.store.scaledChatFont(11.5, 10.5, 15.5))
            .fontWeight(FontWeight.Regular)
            .fontColor(ThemeTokens.textTertiary(this.store.isDark))
        }
        .alignItems(VerticalAlign.Center)
        .flexShrink(0)

        Divider()
          .layoutWeight(1)
          .strokeWidth(0.5)
          .color(ThemeTokens.borderSubtle(this.store.isDark))
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 2, right: 2, top: 4, bottom: 4 })
    }
  }
}

/**
 * Authentic T3 Code Editorial Thread Timeline Items:
 * - User message: right-aligned soft neutral pill + RemoteImageCard attachments + file chips
 * - Assistant message: full native MarkdownView (headings, code blocks + Copy, tables, quotes, lists, inline images)
 * - Tool groups / Reasoning / Commands / File Edits / Proposed Plans / Approvals / Questions
 */
/**
 * Quiet single-line context compaction notice mirroring T3 Code Desktop:
 * `↘↗ Context compacted before sending 954K → 18.5K tokens`
 * - Zero heavy card chrome or background box; blends calmly into the timeline
 * - Progressive disclosure chevron appears ONLY when the provider attached a summary body
 */
@ComponentV2
struct CompactionNoticeView {
  @Param item: ThreadMessageItem = new ThreadMessageItem();
  @Param store: T3AppStore = T3AppStore.instance();

  private formatTokenCount(count: number): string {
    if (count >= 999500) {
      const m = Math.max(1, count / 1000000);
      return `${(m >= 100 ? Math.round(m).toString() : m.toFixed(1).replace(/\.0$/, ''))}M`;
    }
    if (count >= 1000) {
      const k = count / 1000;
      return `${(k >= 100 ? Math.round(k).toString() : k.toFixed(1).replace(/\.0$/, ''))}K`;
    }
    return `${Math.round(count)}`;
  }

  private hasTokenDelta(): boolean {
    return this.item.toolStatus !== 'running' &&
      !this.item.compactionStopped &&
      this.item.toolStatus !== 'failed' &&
      this.item.compactionBeforeTokens >= 0 &&
      this.item.compactionAfterTokens >= 0;
  }

  private buildNoticeText(): string {
    const trigger = this.item.compactionTrigger;
    if (this.item.toolStatus === 'failed') {
      return I18n.text('上下文压缩失败', 'Context compaction failed');
    }
    if (this.item.compactionStopped) {
      return I18n.text('已停止压缩上下文', 'Context compaction stopped');
    }
    if (this.item.toolStatus === 'running') {
      if (trigger === 'beforeCacheExpires') {
        return I18n.text('缓存过期前正在压缩…', 'Compacting before the cache expires…');
      }
      if (trigger === 'onReturn') {
        return I18n.text('正在压缩…', 'Compacting…');
      }
      return I18n.text('正在压缩上下文…', 'Compacting context…');
    }

    let baseLabel = I18n.text('上下文已压缩', 'Context compacted');
    if (trigger === 'onReturn') {
      baseLabel = I18n.text('已在发送前压缩上下文', 'Context compacted before sending');
    } else if (trigger === 'beforeCacheExpires') {
      baseLabel = I18n.text('缓存过期前已自动压缩', 'Auto-compacted before cache expiry');
    }

    if (this.hasTokenDelta()) {
      const beforeStr = this.formatTokenCount(this.item.compactionBeforeTokens);
      const afterStr = this.formatTokenCount(this.item.compactionAfterTokens);
      return `${baseLabel} ${beforeStr}\u00A0→\u00A0${afterStr}\u00A0tokens`;
    }
    return baseLabel;
  }

  private hasSummary(): boolean {
    return this.item.text.trim().length > 0;
  }

  private iconFontSize(): number {
    return this.store.scaledChatFont(14, 13, 17.5);
  }

  @Builder
  private noticeRowContent() {
    if (this.item.toolStatus === 'failed') {
      SymbolGlyph($r('sys.symbol.exclamationmark_circle'))
        .fontSize(this.iconFontSize())
        .fontColor([ThemeTokens.dangerText(this.store.isDark)])
        .flexShrink(0)
    } else if (this.item.compactionStopped) {
      SymbolGlyph($r('sys.symbol.arrow_down_right_and_arrow_up_left'))
        .fontSize(this.iconFontSize())
        .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
        .flexShrink(0)
    } else if (this.item.toolStatus === 'running') {
      LoadingProgress()
        .width(this.iconFontSize())
        .height(this.iconFontSize())
        .color(ThemeTokens.textSecondary(this.store.isDark))
        .flexShrink(0)
    } else {
      SymbolGlyph($r('sys.symbol.arrow_down_right_and_arrow_up_left'))
        .fontSize(this.iconFontSize())
        .fontColor([ThemeTokens.textSecondary(this.store.isDark)])
        .opacity(0.85)
        .flexShrink(0)
    }

    Text(this.buildNoticeText())
      .fontSize(this.store.scaledChatFont(12.5, 11.5, 16.5))
      .fontWeight(FontWeight.Regular)
      .lineHeight(Math.round(this.store.scaledChatFont(12.5, 11.5, 16.5) * 1.42 * 10) / 10)
      .fontColor(
        this.item.toolStatus === 'failed'
          ? ThemeTokens.dangerText(this.store.isDark)
          : ThemeTokens.textSecondary(this.store.isDark)
      )
      .layoutWeight(1)

    if (this.hasSummary()) {
      SymbolGlyph(this.item.expanded ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
        .fontSize(10.5)
        .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
        .flexShrink(0)
    }
  }

  build() {
    Column({ space: 6 }) {
      if (this.hasSummary()) {
        Row({ space: 7 }) {
          this.noticeRowContent()
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ left: 2, right: 2, top: 6, bottom: 6 })
        .stateStyles({
          normal: { .opacity(1) },
          pressed: { .opacity(0.68) }
        })
        .onClick(() => {
          MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
            this.store.toggleTimelineItemExpanded(this.item);
          });
        })
      } else {
        Row({ space: 7 }) {
          this.noticeRowContent()
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ left: 2, right: 2, top: 6, bottom: 6 })
      }

      if (this.item.expanded && this.hasSummary()) {
        Text(this.item.text.trim())
          .fontSize(this.store.scaledChatFont(12, 11, 16))
          .lineHeight(Math.round(this.store.scaledChatFont(12, 11, 16) * 1.48 * 10) / 10)
          .fontColor(ThemeTokens.textSecondary(this.store.isDark))
          .copyOption(CopyOptions.LocalDevice)
          .width('100%')
          .padding({ left: 10, right: 10, top: 8, bottom: 8 })
          .borderRadius(10)
          .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
          .border({ width: 0.5, color: ThemeTokens.borderSubtle(this.store.isDark) })
      }
    }
    .width('100%')
  }
}

@ComponentV2
export struct TimelineItemView {
  @Param item: ThreadMessageItem = new ThreadMessageItem();
  @Param store: T3AppStore = T3AppStore.instance();
  @Param insets: WindowInsets = WindowInsets.connect();
  @Param isActive: boolean = true;

  private imageAttachments(): AdaptiveImageItem[] {
    const out: AdaptiveImageItem[] = [];
    for (let i = 0; i < this.item.attachments.length; i++) {
      const a = this.item.attachments[i];
      if (a.kind === 'image' || a.kind === 'tool_image') {
        out.push({
          id: a.id,
          kind: a.kind === 'tool_image' ? 'tool_image' : 'attachment',
          urlOrPath: a.uri.length > 0 ? a.uri : a.dataUrl,
          attachmentId: a.id,
          fileName: a.name,
          mimeType: a.mimeType,
          caption: '',
          toolItemId: a.toolItemId,
          toolImageIndex: a.toolImageIndex
        });
      }
    }
    return out;
  }

  private fileAttachments(): ComposerAttachment[] {
    const out: ComposerAttachment[] = [];
    for (let i = 0; i < this.item.attachments.length; i++) {
      if (this.item.attachments[i].kind === 'file') {
        out.push(this.item.attachments[i]);
      }
    }
    return out;
  }

  private toolCategorySymbol(cat: string): Resource {
    if (cat === 'command') {
      return $r('sys.symbol.chevron_right');
    }
    if (cat === 'edit') {
      return $r('sys.symbol.doc_plaintext');
    }
    if (cat === 'search') {
      return $r('sys.symbol.magnifyingglass');
    }
    if (cat === 'thinking') {
      return $r('sys.symbol.wand_and_stars');
    }
    return $r('sys.symbol.doc_text');
  }

  @Computed
  get memoCleanedUserText(): string {
    const raw = this.item.text;
    if (raw.length === 0) {
      return '';
    }
    // Strip inline T3 context attachment markers (`![name](t3-context://...)` or `[name](t3-context://...)`)
    return raw
      .replace(/!?\[[^\]]*\]\(t3-context:\/\/[^)]+\)/g, '')
      .replace(/[ \t]{2,}/g, ' ')
      .replace(/([，。！？；：,.!?;:])\s+([，。！？；：,.!?;:])/g, '$1$2')
      .replace(/\n{3,}/g, '\n\n')
      .trim();
  }

  @Computed
  get memoImageAttachments(): AdaptiveImageItem[] {
    return this.imageAttachments();
  }

  @Computed
  get memoFileAttachments(): ComposerAttachment[] {
    return this.fileAttachments();
  }

  private subagentDriverCode(driver: string): string {
    const d = driver.toLowerCase();
    if (d.indexOf('antigravity') >= 0) return 'AG';
    if (d.indexOf('claude') >= 0 || d.indexOf('anthropic') >= 0) return 'CL';
    if (d.indexOf('codex') >= 0 || d.indexOf('openai') >= 0) return 'OA';
    if (d.indexOf('gemini') >= 0 || d.indexOf('google') >= 0) return 'GM';
    return 'AI';
  }

  private subagentBadgeBg(driver: string): string {
    const d = driver.toLowerCase();
    if (d.indexOf('antigravity') >= 0) return this.store.isDark ? '#1B2A4A' : '#EBF2FF';
    if (d.indexOf('claude') >= 0) return this.store.isDark ? '#352216' : '#FFF1E6';
    if (d.indexOf('codex') >= 0 || d.indexOf('openai') >= 0) return this.store.isDark ? '#163024' : '#E9F8F0';
    return ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent);
  }

  private subagentBadgeFg(driver: string): string {
    const d = driver.toLowerCase();
    if (d.indexOf('antigravity') >= 0) return this.store.isDark ? '#7EB2FF' : '#2563EB';
    if (d.indexOf('claude') >= 0) return this.store.isDark ? '#F5A567' : '#C2591A';
    if (d.indexOf('codex') >= 0 || d.indexOf('openai') >= 0) return this.store.isDark ? '#58D69B' : '#0F8A5F';
    return ThemeTokens.accentText(this.store.isDark, this.store.settings.accent);
  }

  private copyUserText(): void {
    const txt = this.memoCleanedUserText;
    if (txt.length === 0) {
      return;
    }
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, txt);
      pasteboard.getSystemPasteboard().setData(data).catch((_e: Error) => {});
    } catch (_e) {}
    this.store.showToast(I18n.text('已复制消息', 'Message copied'));
  }

  private bodyFontSize(): number {
    const base = this.insets.formFactor === 'phone' ? 13.5 : 14;
    return this.store.scaledChatFont(base, 11.5, 21);
  }

  build() {
    if (this.item.kind === 'run_duration') {
      RunDurationFooterView({ item: this.item, store: this.store, isActive: this.isActive })
    } else if (this.item.kind === 'user_message') {
      Column({ space: 6 }) {
        // Adaptive Multi-Column Image Grid (1 hero / 2 side-by-side / 3-4 responsive gallery)
        if (this.memoImageAttachments.length > 0) {
          AdaptiveImageGrid({
            items: this.memoImageAttachments,
            store: this.store,
            insets: this.insets,
            threadId: this.store.selectedThreadId,
            alignEnd: true
          })
        }

        // Wrapped compact file chips
        if (this.memoFileAttachments.length > 0) {
          Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.End }) {
            ForEach(this.memoFileAttachments, (att: ComposerAttachment) => {
              Row({ space: 5 }) {
                SymbolGlyph($r('sys.symbol.doc_text'))
                  .fontSize(12.5)
                  .fontColor([ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)])
                Text(att.name)
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .constraintSize({ maxWidth: 180 })
              }
              .padding({ left: 10, right: 10, top: 6, bottom: 6 })
              .margin({ left: 6, bottom: 4 })
              .borderRadius(10)
              .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
              .border({ width: 0.6, color: ThemeTokens.borderColor(this.store.isDark) })
            }, (att: ComposerAttachment) => att.id)
          }
          .width('100%')
        }

        if (this.memoCleanedUserText.length > 0) {
          Row() {
            Blank()
            Text(this.memoCleanedUserText)
              .fontSize(this.bodyFontSize())
              .lineHeight(Math.round(this.bodyFontSize() * 1.45 * 10) / 10)
              .fontColor(ThemeTokens.textPrimary(this.store.isDark))
              .copyOption(CopyOptions.LocalDevice)
              .constraintSize({ maxWidth: '90%' })
              .padding({ left: 11, right: 11, top: 7, bottom: 7 })
              .borderRadius({ topLeft: 16, topRight: 16, bottomLeft: 16, bottomRight: 5 })
              .backgroundColor(ThemeTokens.userBubbleBg(this.store.isDark))
              .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
          }
          .width('100%')

          // Compact mobile message actions: Copy, Edit (& Revert), and Checkpoint Revert
          Row({ space: 10 }) {
            Blank()

            Row({ space: 3 }) {
              SymbolGlyph($r('sys.symbol.doc_text'))
                .fontSize(11)
                .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
              Text(I18n.text('复制', 'Copy'))
                .fontSize(11)
                .fontColor(ThemeTokens.textTertiary(this.store.isDark))
            }
            .height(22)
            .padding({ left: 5, right: 5 })
            .borderRadius(6)
            .onClick(() => {
              this.copyUserText();
            })

            Row({ space: 3 }) {
              SymbolGlyph($r('sys.symbol.square_and_pencil'))
                .fontSize(11)
                .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
              Text(
                this.item.revertCheckpointId.length > 0
                  ? I18n.text('编辑并回退', 'Edit & Revert')
                  : I18n.text('编辑重发', 'Edit')
              )
                .fontSize(11)
                .fontColor(ThemeTokens.textTertiary(this.store.isDark))
            }
            .height(22)
            .padding({ left: 5, right: 5 })
            .borderRadius(6)
            .onClick(() => {
              this.store.openRevertForMessage(this.item, true);
            })

            if (this.item.revertCheckpointId.length > 0) {
              Row({ space: 3 }) {
                SymbolGlyph($r('sys.symbol.arrow_counterclockwise'))
                  .fontSize(11)
                  .fontColor([ThemeTokens.warningText(this.store.isDark)])
                Text(I18n.text('回退', 'Revert'))
                  .fontSize(11)
                  .fontColor(ThemeTokens.warningText(this.store.isDark))
              }
              .height(22)
              .padding({ left: 5, right: 5 })
              .borderRadius(6)
              .onClick(() => {
                this.store.openRevertForMessage(this.item, false);
              })
            }
          }
          .width('100%')
          .padding({ right: 2 })
        }
      }
      .width('100%')
      .padding({ top: 1, bottom: 1 })
    } else if (this.item.kind === 'assistant_message') {
      Column({ space: 5 }) {
        if (this.item.text.length > 0) {
          MarkdownView({
            text: this.item.text,
            store: this.store,
            insets: this.insets,
            fontSize: this.bodyFontSize(),
            threadId: this.store.selectedThreadId,
            isStreaming: this.item.isStreaming
          })
        }

        if (this.memoImageAttachments.length > 0) {
          AdaptiveImageGrid({
            items: this.memoImageAttachments,
            store: this.store,
            insets: this.insets,
            threadId: this.store.selectedThreadId,
            alignEnd: false
          })
        }

        if (this.memoFileAttachments.length > 0) {
          Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
            ForEach(this.memoFileAttachments, (att: ComposerAttachment) => {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.doc_text'))
                  .fontSize(13)
                  .fontColor([ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)])
                Text(att.name)
                  .fontSize(12.5)
                  .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .constraintSize({ maxWidth: 200 })
              }
              .padding({ left: 10, right: 10, top: 7, bottom: 7 })
              .margin({ right: 6, bottom: 6 })
              .borderRadius(10)
              .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
              .border({ width: 0.6, color: ThemeTokens.borderColor(this.store.isDark) })
            }, (att: ComposerAttachment) => att.id)
          }
          .width('100%')
        }
      }
      .width('100%')
      .padding({ left: 1, right: 1, top: 1, bottom: 1 })
    } else if (this.item.kind === 'subagent') {
      // First-class interactive Mobile Subagent Card (mirrors T3 Desktop subagent row, tappable to enter child thread!)
      Row({ space: 9 }) {
        Row() {
          Text(this.subagentDriverCode(this.item.subagentDriver || this.item.subagentModel))
            .fontSize(10)
            .fontWeight(FontWeight.Bold)
            .fontFamily('monospace')
            .fontColor(this.subagentBadgeFg(this.item.subagentDriver || this.item.subagentModel))
        }
        .width(28)
        .height(28)
        .justifyContent(FlexAlign.Center)
        .borderRadius(8)
        .backgroundColor(this.subagentBadgeBg(this.item.subagentDriver || this.item.subagentModel))
        .margin({ top: 1 })

        Column({ space: 3 }) {
          Row({ space: 6 }) {
            Text(this.item.title || I18n.text('子智能体任务', 'Subagent'))
              .fontSize(this.store.scaledChatFont(13, 11.5, 18))
              .fontWeight(600)
              .fontColor(ThemeTokens.textPrimary(this.store.isDark))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            Row({ space: 3 }) {
              if (this.item.toolStatus === 'running') {
                LoadingProgress()
                  .width(10)
                  .height(10)
                  .color(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
              }
              Text(
                this.item.toolStatus === 'running'
                  ? I18n.text('运行中', 'Running')
                  : (this.item.toolStatus === 'failed'
                      ? I18n.text('已失败', 'Failed')
                      : I18n.text('已完成', 'Done'))
              )
                .fontSize(10)
                .fontWeight(FontWeight.Medium)
                .fontColor(
                  this.item.toolStatus === 'running'
                    ? ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
                    : (this.item.toolStatus === 'failed'
                        ? ThemeTokens.dangerText(this.store.isDark)
                        : ThemeTokens.successText(this.store.isDark))
                )
            }
            .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
            .borderRadius(5)
            .backgroundColor(
              this.item.toolStatus === 'running'
                ? ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent)
                : (this.item.toolStatus === 'failed'
                    ? ThemeTokens.dangerBg(this.store.isDark)
                    : ThemeTokens.successBg(this.store.isDark))
            )

            if (this.item.timestamp.length > 0) {
              Text(this.item.timestamp)
                .fontSize(10.5)
                .fontColor(ThemeTokens.textTertiary(this.store.isDark))
            }
          }
          .width('100%')

          if (this.item.subagentSummary.length > 0) {
            Text(this.item.subagentSummary)
              .fontSize(this.store.scaledChatFont(12, 11, 17))
              .lineHeight(Math.round(this.store.scaledChatFont(12, 11, 17) * 1.42 * 10) / 10)
              .fontColor(ThemeTokens.textSecondary(this.store.isDark))
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }

          if (this.item.subagentModel.length > 0 || this.item.subagentRole.length > 0 || this.item.subagentChildThreadId.length > 0) {
            Row({ space: 6 }) {
              if (this.item.subagentModel.length > 0) {
                Text(this.item.subagentModel)
                  .fontSize(10.5)
                  .fontFamily('monospace')
                  .fontColor(ThemeTokens.textTertiary(this.store.isDark))
              }
              if (this.item.subagentRole.length > 0) {
                Text(`· ${this.item.subagentRole}`)
                  .fontSize(10.5)
                  .fontColor(ThemeTokens.textTertiary(this.store.isDark))
              }
              Blank()
              if (this.item.subagentChildThreadId.length > 0) {
                Text(I18n.text('进入子会话 ›', 'Open ›'))
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
              }
            }
            .width('100%')
          }
        }
        .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
      .padding({ left: 10, right: 10, top: 9, bottom: 9 })
      .borderRadius(12)
      .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
      .border({ width: 0.7, color: ThemeTokens.borderColor(this.store.isDark) })
      .onClick(() => {
        if (this.item.subagentChildThreadId.length > 0) {
          MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
            this.store.openSubagentThread(
              this.item.subagentChildThreadId,
              this.item.title,
              this.item.subagentDriver,
              this.item.subagentModel
            );
          });
        } else {
          this.store.showSubagentsSheet = true;
        }
      })
    } else if (this.item.kind === 'tool_group') {
      Column({ space: 4 }) {
        // Compact developer activity chip
        Row({ space: 6 }) {
          if (this.item.toolStatus === 'running') {
            LoadingProgress()
              .width(12.5)
              .height(12.5)
              .color(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
          } else {
            SymbolGlyph(
              this.item.toolCalls.length > 0
                ? this.toolCategorySymbol(this.item.toolCalls[0].category)
                : $r('sys.symbol.wand_and_stars')
            )
              .fontSize(12.5)
              .fontColor([
                this.item.toolStatus === 'failed'
                  ? ThemeTokens.dangerText(this.store.isDark)
                  : ThemeTokens.textSecondary(this.store.isDark)
              ])
          }

          Text(this.item.title || I18n.text('工具调用', 'Tool activity'))
            .fontSize(this.store.scaledChatFont(12, 11, 16.5))
            .fontWeight(FontWeight.Medium)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          if (this.item.subtitle.length > 0) {
            Text(this.item.subtitle)
              .fontSize(11)
              .fontColor(ThemeTokens.textTertiary(this.store.isDark))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: 145 })
          }

          SymbolGlyph(this.item.expanded ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
            .fontSize(10.5)
            .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
        }
        .width('100%')
        .padding({ left: 9, right: 9, top: 5, bottom: 5 })
        .borderRadius(9)
        .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
        .border({ width: 0.5, color: ThemeTokens.borderSubtle(this.store.isDark) })
        .onClick(() => {
          MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
            this.store.toggleTimelineItemExpanded(this.item);
          });
        })

        if (this.item.expanded && this.item.toolCalls.length > 0) {
          Column({ space: 5 }) {
            ForEach(this.item.toolCalls, (tc: ToolCallDetail) => {
              Column({ space: 3 }) {
                Row({ space: 5 }) {
                  Row()
                    .width(5.5)
                    .height(5.5)
                    .borderRadius(99)
                    .backgroundColor(
                      tc.status === 'failed'
                        ? ThemeTokens.dangerText(this.store.isDark)
                        : tc.status === 'running'
                          ? ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent)
                          : ThemeTokens.successText(this.store.isDark)
                    )
                  Text(tc.title)
                    .fontSize(this.store.scaledChatFont(11.5, 10.5, 16))
                    .fontWeight(FontWeight.Medium)
                    .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                }
                .width('100%')

                if (tc.command.length > 0) {
                  Text(`$ ${tc.command}`)
                    .fontSize(11)
                    .fontFamily('monospace')
                    .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                } else if (tc.filePath.length > 0) {
                  Text(tc.filePath)
                    .fontSize(11)
                    .fontFamily('monospace')
                    .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                }

                if (tc.output.length > 0) {
                  Text(tc.output)
                    .fontSize(this.store.scaledChatFont(11, 10.5, 15.5))
                    .fontFamily(tc.category === 'thinking' ? 'sans-serif' : 'monospace')
                    .lineHeight(Math.round(this.store.scaledChatFont(11, 10.5, 15.5) * 1.44 * 10) / 10)
                    .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                    .maxLines(10)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                    .padding(7)
                    .borderRadius(8)
                    .backgroundColor(ThemeTokens.codeBlockBg(this.store.isDark))
                }
              }
              .width('100%')
            }, (tc: ToolCallDetail) => `${tc.id}_${tc.status}_${tc.output.length}`)
          }
          .width('100%')
          .padding({ left: 10, top: 2, bottom: 2 })
          .border({ width: { left: 1.5 }, color: ThemeTokens.borderColor(this.store.isDark) })
          .margin({ left: 6 })
        }
      }
      .width('100%')
    } else if (this.item.kind === 'todo_list') {
      TodoChecklistView({ item: this.item, store: this.store })
    } else if (this.item.kind === 'compaction') {
      CompactionNoticeView({ item: this.item, store: this.store })
    } else if (this.item.kind === 'proposed_plan') {
      Column({ space: 8 }) {
        Row({ space: 6 }) {
          Text(I18n.text('实施计划', 'Proposed plan'))
            .fontSize(13)
            .fontWeight(600)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
            .layoutWeight(1)
          Button(I18n.text('执行计划', 'Approve plan'))
            .height(28)
            .fontSize(12)
            .fontColor(ThemeTokens.prominentActionFg(this.store.isDark))
            .backgroundColor(ThemeTokens.prominentActionBg(this.store.isDark))
            .borderRadius(ThemeTokens.RADIUS_PILL)
            .onClick(() => {
              this.store.sendMessage(I18n.text('批准计划，请开始实施。', 'Approved, proceed.'));
            })
        }
        .width('100%')

        MarkdownView({
          text: this.item.text,
          store: this.store,
          insets: this.insets,
          fontSize: this.bodyFontSize(),
          threadId: this.store.selectedThreadId
        })
      }
      .width('100%')
      .padding(14)
      .borderRadius(16)
      .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
    } else {
      Text(this.item.text)
        .fontSize(this.store.scaledChatFont(12, 11, 16.5))
        .fontColor(
          this.item.kind === 'error'
            ? ThemeTokens.dangerText(this.store.isDark)
            : ThemeTokens.textTertiary(this.store.isDark)
        )
        .width('100%')
        .textAlign(TextAlign.Center)
        .padding({ top: 4, bottom: 4 })
    }
  }
}
