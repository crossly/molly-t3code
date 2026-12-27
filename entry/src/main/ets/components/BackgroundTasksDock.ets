import { AppLifecycleState } from '../common/AppLifecycleState';
import { I18n } from '../common/I18n';
import { MotionTokens } from '../common/MotionTokens';
import { ThemeTokens } from '../common/ThemeTokens';
import { PendingBackgroundTask } from '../model/T3Models';
import { T3AppStore } from '../store/T3AppStore';

/**
 * Compact Background Tasks / Active Commands Dock mounted right above ThreadComposer
 * (mirrors T3 Code Desktop's `>_ 正在等待 N 条命令 ... 详情  停止` bar):
 * - Shows running / awaited background shell commands, subagents, and monitors
 * - Inline `详情` toggle smoothly expands live task breakdown (command, elapsed time, output tail)
 * - Inline `停止` dispatches `thread.stop` with immediate visual feedback
 */
@ComponentV2
export struct BackgroundTasksDock {
  @Param store: T3AppStore = T3AppStore.instance();
  @Param isActive: boolean = true;
  @Local lifecycle: AppLifecycleState = AppLifecycleState.connect();
  @Local expanded: boolean = false;
  @Local tickNowMs: number = Date.now();
  private timerId: number = -1;
  private isDestroyed: boolean = false;

  aboutToAppear(): void {
    this.isDestroyed = false;
    this.syncTicker();
  }

  aboutToDisappear(): void {
    this.isDestroyed = true;
    this.stopTicker();
  }

  @Monitor('store.backgroundTasks', 'lifecycle.inBackground', 'isActive')
  onTasksChanged(): void {
    this.syncTicker();
  }

  private syncTicker(): void {
    if (!this.isDestroyed && this.isActive && !this.lifecycle.inBackground && this.store.backgroundTasks.length > 0) {
      this.tickNowMs = Date.now();
      if (this.timerId === -1) {
        this.timerId = setInterval(() => {
          if (this.isDestroyed || !this.isActive || this.lifecycle.inBackground || this.store.backgroundTasks.length === 0) {
            this.stopTicker();
            return;
          }
          this.tickNowMs = Date.now();
        }, 1000);
      }
    } else {
      this.stopTicker();
    }
  }

  private stopTicker(): void {
    if (this.timerId !== -1) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  private tasks(): PendingBackgroundTask[] {
    return this.store.backgroundTasks;
  }

  private hasNeedsUserAction(): boolean {
    const list = this.tasks();
    for (let i = 0; i < list.length; i++) {
      if (list[i].needsUserAction) {
        return true;
      }
    }
    return false;
  }

  private allKind(target: string): boolean {
    const list = this.tasks();
    if (list.length === 0) {
      return false;
    }
    for (let i = 0; i < list.length; i++) {
      if (list[i].kind !== target) {
        return false;
      }
    }
    return true;
  }

  private anyAwaited(): boolean {
    const list = this.tasks();
    for (let i = 0; i < list.length; i++) {
      if (list[i].awaited || list[i].status === 'waiting') {
        return true;
      }
    }
    return false;
  }

  private summaryTitle(): string {
    const list = this.tasks();
    const count = list.length;
    if (this.hasNeedsUserAction()) {
      return I18n.text('等待你的操作', 'Waiting on you');
    }
    const waiting = this.anyAwaited();
    if (this.allKind('command')) {
      return waiting
        ? I18n.text(`正在等待 ${count} 条命令`, count === 1 ? 'Waiting on 1 command' : `Waiting on ${count} commands`)
        : I18n.text(`正在运行 ${count} 条命令`, count === 1 ? 'Running 1 command' : `Running ${count} commands`);
    }
    if (this.allKind('subagent')) {
      return waiting
        ? I18n.text(`正在等待 ${count} 个子代理`, count === 1 ? 'Waiting on 1 subagent' : `Waiting on ${count} subagents`)
        : I18n.text(`正在运行 ${count} 个子代理`, count === 1 ? 'Running 1 subagent' : `Running ${count} subagents`);
    }
    if (this.allKind('monitor')) {
      return I18n.text(`正在运行 ${count} 个监控`, count === 1 ? 'Running 1 monitor' : `Running ${count} monitors`);
    }
    return waiting
      ? I18n.text(`正在等待 ${count} 个后台任务`, count === 1 ? 'Waiting on 1 background task' : `Waiting on ${count} background tasks`)
      : I18n.text(`正在运行 ${count} 个后台任务`, count === 1 ? 'Running 1 background task' : `Running ${count} background tasks`);
  }

  private summaryPreview(): string {
    const list = this.tasks();
    const parts: string[] = [];
    for (let i = 0; i < list.length; i++) {
      const label = (list[i].description || list[i].command).replace(/\s+/g, ' ').trim();
      if (label.length > 0) {
        parts.push(label);
      }
    }
    return parts.join(', ');
  }

  private kindLabel(kind: string): string {
    if (kind === 'command') {
      return I18n.text('命令', 'CMD');
    }
    if (kind === 'subagent') {
      return I18n.text('子代理', 'AGENT');
    }
    if (kind === 'monitor') {
      return I18n.text('监控', 'MON');
    }
    return I18n.text('后台', 'TASK');
  }

  private formatElapsed(iso: string): string {
    if (iso.length === 0) {
      return '';
    }
    const ms = Date.parse(iso);
    if (!Number.isFinite(ms)) {
      return '';
    }
    const sec = Math.max(0, Math.floor((this.tickNowMs - ms) / 1000));
    if (sec < 60) {
      return `${sec}s`;
    }
    const min = Math.floor(sec / 60);
    const rem = sec % 60;
    if (min < 60) {
      return `${min}m ${rem}s`;
    }
    const hr = Math.floor(min / 60);
    return `${hr}h ${min % 60}m`;
  }

  build() {
    if (this.tasks().length > 0) {
      Column({ space: 0 }) {
        // Expandable Live Details Drawer
        if (this.expanded) {
          Scroll() {
            Column({ space: 6 }) {
              ForEach(this.tasks(), (task: PendingBackgroundTask) => {
                Column({ space: 4 }) {
                  Row({ space: 6 }) {
                    Text(this.kindLabel(task.kind))
                      .fontSize(10)
                      .fontWeight(600)
                      .fontFamily('monospace')
                      .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
                      .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                      .borderRadius(5)
                      .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))

                    Text(
                      task.needsUserAction
                        ? I18n.text('需处理', 'Action')
                        : (task.awaited || task.status === 'waiting'
                            ? I18n.text('等待中', 'Waiting')
                            : I18n.text('运行中', 'Running'))
                    )
                      .fontSize(10.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(
                        task.needsUserAction
                          ? ThemeTokens.warningText(this.store.isDark)
                          : ThemeTokens.textTertiary(this.store.isDark)
                      )

                    Blank()

                    if (this.formatElapsed(task.startedAt).length > 0) {
                      Text(this.formatElapsed(task.startedAt))
                        .fontSize(10.5)
                        .fontFamily('monospace')
                        .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                    }

                    if (task.kind === 'subagent' && task.childThreadId.length > 0) {
                      Text(I18n.text('查看子会话 ›', 'Open ›'))
                        .fontSize(11)
                        .fontWeight(600)
                        .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
                        .onClick(() => {
                          this.store.openSubagentThread(task.childThreadId, task.description);
                        })
                    }
                  }
                  .width('100%')

                  if (task.description.length > 0 && task.description !== task.command) {
                    Text(task.description)
                      .fontSize(12)
                      .lineHeight(17)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                      .width('100%')
                  }

                  if (task.command.length > 0) {
                    Text(`$ ${task.command}`)
                      .fontSize(11)
                      .lineHeight(15.5)
                      .fontFamily('monospace')
                      .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                      .maxLines(3)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                      .padding({ left: 7, right: 7, top: 4, bottom: 4 })
                      .borderRadius(6)
                      .backgroundColor(ThemeTokens.codeBlockBg(this.store.isDark))
                  }

                  if (task.output.length > 0) {
                    Text(task.output)
                      .fontSize(10.5)
                      .lineHeight(14.5)
                      .fontFamily('monospace')
                      .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                      .maxLines(6)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                      .padding({ left: 7, right: 7, top: 4, bottom: 4 })
                      .borderRadius(6)
                      .backgroundColor(ThemeTokens.codeBlockBg(this.store.isDark))
                  }
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
                .padding({ left: 9, right: 9, top: 7, bottom: 7 })
                .borderRadius(9)
                .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
                .border({ width: 0.5, color: ThemeTokens.borderSubtle(this.store.isDark) })
              }, (task: PendingBackgroundTask) => task.taskId)
            }
            .width('100%')
            .padding({ left: 8, right: 8, top: 8, bottom: 6 })
          }
          .constraintSize({ maxHeight: 220 })
          .scrollBar(BarState.Auto)
          .width('100%')
          .border({ width: { bottom: 0.5 }, color: ThemeTokens.borderSubtle(this.store.isDark) })
        }

        // Compact Summary Row: `>_ 正在等待 N 条命令  preview...   详情  停止`
        Row({ space: 6 }) {
          if (this.allKind('command') && !this.hasNeedsUserAction()) {
            Text('>_')
              .fontSize(11.5)
              .fontWeight(FontWeight.Bold)
              .fontFamily('monospace')
              .fontColor(ThemeTokens.textSecondary(this.store.isDark))
          } else {
            LoadingProgress()
              .width(12.5)
              .height(12.5)
              .color(
                this.hasNeedsUserAction()
                  ? ThemeTokens.warningText(this.store.isDark)
                  : ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent)
              )
          }

          Row({ space: 5 }) {
            Text(this.summaryTitle())
              .fontSize(12)
              .fontWeight(600)
              .fontColor(
                this.hasNeedsUserAction()
                  ? ThemeTokens.warningText(this.store.isDark)
                  : ThemeTokens.textPrimary(this.store.isDark)
              )
              .maxLines(1)

            if (this.summaryPreview().length > 0) {
              Text(this.summaryPreview())
                .fontSize(11.5)
                .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            }
          }
          .layoutWeight(1)
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
              this.expanded = !this.expanded;
            });
          })

          Text(this.expanded ? I18n.text('收起', 'Hide') : I18n.text('详情', 'Details'))
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            .padding({ left: 6, right: 6, top: 3, bottom: 3 })
            .borderRadius(6)
            .backgroundColor(
              this.expanded
                ? ThemeTokens.surfaceControlBg(this.store.isDark)
                : Color.Transparent
            )
            .onClick(() => {
              MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
                this.expanded = !this.expanded;
              });
            })

          Text(
            this.store.isStoppingBackgroundTasks
              ? I18n.text('停止中…', 'Stopping…')
              : I18n.text('停止', 'Stop')
          )
            .fontSize(11.5)
            .fontWeight(600)
            .fontColor(
              this.store.isStoppingBackgroundTasks
                ? ThemeTokens.textTertiary(this.store.isDark)
                : ThemeTokens.dangerText(this.store.isDark)
            )
            .padding({ left: 6, right: 6, top: 3, bottom: 3 })
            .borderRadius(6)
            .enabled(!this.store.isStoppingBackgroundTasks)
            .onClick(() => {
              this.store.stopBackgroundTasks();
            })
        }
        .width('100%')
        .padding({ left: 10, right: 8, top: 6, bottom: 6 })
        .alignItems(VerticalAlign.Center)
      }
      .width('calc(100% - 20vp)')
      .borderRadius(12)
      .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
      .border({ width: 0.6, color: ThemeTokens.borderColor(this.store.isDark) })
      .margin({ top: 2, bottom: 2 })
    }
  }
}
