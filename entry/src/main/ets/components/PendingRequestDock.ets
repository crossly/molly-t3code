import { I18n } from '../common/I18n';
import { MotionTokens } from '../common/MotionTokens';
import { ThemeTokens } from '../common/ThemeTokens';
import {
  PendingApprovalOption,
  PendingQuestionOption,
  PendingRuntimeRequest,
  PendingUserQuestion,
  QueuedMessage
} from '../model/T3Models';
import { T3AppStore } from '../store/T3AppStore';

/**
 * Docked Collapsible Request & Queue Tray (sits cleanly above ThreadComposer):
 * - Multi-question interactive user_input card (single/multi-select, descriptions, previews, custom answer, collapse pill)
 * - Multi-option approval card (Allow once / Allow for session / Decline, scrollable monospace detail)
 * - Compact inline Queued Messages tray (Send now / Remove)
 */
@ComponentV2
export struct PendingRequestDock {
  @Param store: T3AppStore = T3AppStore.instance();

  @Local collapsed: boolean = false;
  @Local queueExpanded: boolean = false;
  @Local trackedRequestId: string = '';
  @Local selectedValues: Record<string, string[]> = {};
  @Local customAnswers: Record<string, string> = {};

  aboutToAppear(): void {
    this.syncActiveRequest();
  }

  private activeRequest(): PendingRuntimeRequest | null {
    if (this.store.pendingRequests.length === 0) {
      return null;
    }
    return this.store.pendingRequests[0];
  }

  @Monitor('store.pendingRequests.length', 'store.selectedThreadId', 'store.streamRevision')
  onPendingChanged(): void {
    this.syncActiveRequest();
  }

  private syncActiveRequest(): void {
    const req = this.activeRequest();
    const nextId = req !== null ? req.requestId : '';
    if (nextId === this.trackedRequestId) {
      return;
    }
    this.trackedRequestId = nextId;
    this.collapsed = false;
    this.selectedValues = {};
    const initialCustom: Record<string, string> = {};
    if (req !== null) {
      for (let i = 0; i < req.questions.length; i++) {
        const q = req.questions[i];
        if (q.allowCustomAnswer && q.initialAnswer.length > 0) {
          initialCustom[q.id] = q.initialAnswer;
        }
      }
    }
    this.customAnswers = initialCustom;
  }

  private optionVal(opt: PendingQuestionOption): string {
    return opt.value.length > 0 ? opt.value : opt.label.trim();
  }

  private hasCustomText(q: PendingUserQuestion): boolean {
    return q.allowCustomAnswer && (this.customAnswers[q.id] ?? '').trim().length > 0;
  }

  private isOptionSelected(q: PendingUserQuestion, opt: PendingQuestionOption): boolean {
    if (this.hasCustomText(q)) {
      return false;
    }
    const list = this.selectedValues[q.id];
    if (list === undefined) {
      return false;
    }
    return list.indexOf(this.optionVal(opt)) >= 0;
  }

  private toggleOption(q: PendingUserQuestion, opt: PendingQuestionOption): void {
    const req = this.activeRequest();
    if (this.store.isRespondingRequest || (req !== null && !req.canRespond)) {
      return;
    }
    const val = this.optionVal(opt);
    const nextSel: Record<string, string[]> = {};
    const keys = Object.keys(this.selectedValues);
    for (let i = 0; i < keys.length; i++) {
      nextSel[keys[i]] = this.selectedValues[keys[i]];
    }
    if (q.multiSelect) {
      const cur = nextSel[q.id] ?? [];
      const updated: string[] = [];
      let existed = false;
      for (let i = 0; i < cur.length; i++) {
        if (cur[i] === val) {
          existed = true;
        } else {
          updated.push(cur[i]);
        }
      }
      if (!existed) {
        updated.push(val);
      }
      nextSel[q.id] = updated;
    } else {
      nextSel[q.id] = [val];
    }
    this.selectedValues = nextSel;

    if ((this.customAnswers[q.id] ?? '').length > 0) {
      const nextCustom: Record<string, string> = {};
      const cKeys = Object.keys(this.customAnswers);
      for (let i = 0; i < cKeys.length; i++) {
        nextCustom[cKeys[i]] = this.customAnswers[cKeys[i]];
      }
      nextCustom[q.id] = '';
      this.customAnswers = nextCustom;
    }
  }

  private setCustomAnswer(q: PendingUserQuestion, value: string): void {
    const nextCustom: Record<string, string> = {};
    const cKeys = Object.keys(this.customAnswers);
    for (let i = 0; i < cKeys.length; i++) {
      nextCustom[cKeys[i]] = this.customAnswers[cKeys[i]];
    }
    nextCustom[q.id] = value;
    this.customAnswers = nextCustom;

    if (value.trim().length > 0 && (this.selectedValues[q.id]?.length ?? 0) > 0) {
      const nextSel: Record<string, string[]> = {};
      const sKeys = Object.keys(this.selectedValues);
      for (let i = 0; i < sKeys.length; i++) {
        if (sKeys[i] !== q.id) {
          nextSel[sKeys[i]] = this.selectedValues[sKeys[i]];
        }
      }
      this.selectedValues = nextSel;
    }
  }

  private buildAnswers(req: PendingRuntimeRequest): Record<string, Object> | null {
    if (req.questions.length === 0) {
      return null;
    }
    const answers: Record<string, Object> = {};
    for (let i = 0; i < req.questions.length; i++) {
      const q = req.questions[i];
      const custom = q.allowCustomAnswer ? (this.customAnswers[q.id] ?? '').trim() : '';
      const picked = this.selectedValues[q.id] ?? [];
      if (custom.length > 0) {
        answers[q.id] = custom;
      } else if (q.multiSelect) {
        if (picked.length > 0) {
          answers[q.id] = picked.slice();
        } else if (!q.required) {
          answers[q.id] = [] as string[];
        } else {
          return null;
        }
      } else if (picked.length > 0) {
        answers[q.id] = picked[0];
      } else if (!q.required) {
        answers[q.id] = '';
      } else {
        return null;
      }
    }
    return answers;
  }

  private canSubmitAnswers(req: PendingRuntimeRequest): boolean {
    if (this.store.isRespondingRequest || !req.canRespond) {
      return false;
    }
    return this.buildAnswers(req) !== null;
  }

  private approvalBg(decision: string): string {
    if (decision === 'accept') {
      return ThemeTokens.prominentActionBg(this.store.isDark);
    }
    if (decision === 'decline' || decision === 'cancel') {
      return ThemeTokens.dangerBg(this.store.isDark);
    }
    return ThemeTokens.surfaceControlBg(this.store.isDark);
  }

  private approvalFg(decision: string): string {
    if (decision === 'accept') {
      return ThemeTokens.prominentActionFg(this.store.isDark);
    }
    if (decision === 'decline' || decision === 'cancel') {
      return ThemeTokens.dangerText(this.store.isDark);
    }
    return ThemeTokens.textPrimary(this.store.isDark);
  }

  @Builder
  private userInputCard() {
    if (this.collapsed) {
      Row() {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.questionmark_circle'))
            .fontSize(15)
            .fontColor([ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)])
          Text(
            I18n.text(
              `${this.activeRequest()!.questions.length} 个待回答问题`,
              this.activeRequest()!.questions.length === 1 ? '1 question awaiting answer' : `${this.activeRequest()!.questions.length} questions awaiting answers`
            )
          )
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
          SymbolGlyph($r('sys.symbol.chevron_up'))
            .fontSize(12)
            .fontColor([ThemeTokens.textSecondary(this.store.isDark)])
        }
        .height(38)
        .padding({ left: 13, right: 13 })
        .borderRadius(99)
        .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
        .border({ width: 0.8, color: ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent) })
        .shadow({ radius: 10, color: '#22000000', offsetX: 0, offsetY: 3 })
        .onClick(() => {
          MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
            this.collapsed = false;
          });
        })
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
    } else {
      Column({ space: 10 }) {
        Row({ space: 8 }) {
          Text(I18n.text('需要你的回复', 'INPUT NEEDED'))
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
            .layoutWeight(1)

          Row({ space: 3 }) {
            Text(I18n.text('收起', 'Collapse'))
              .fontSize(11.5)
              .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            SymbolGlyph($r('sys.symbol.chevron_down'))
              .fontSize(11)
              .fontColor([ThemeTokens.textSecondary(this.store.isDark)])
          }
          .height(24)
          .padding({ left: 9, right: 8 })
          .borderRadius(99)
          .backgroundColor(ThemeTokens.surfaceControlBg(this.store.isDark))
          .onClick(() => {
            MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
              this.collapsed = true;
            });
          })
        }
        .width('100%')

        Scroll() {
          Column({ space: 12 }) {
            ForEach(this.activeRequest()!.questions, (q: PendingUserQuestion, qIdx: number) => {
              Column({ space: 7 }) {
                Text(this.activeRequest()!.questions.length > 1 ? `${qIdx + 1}. ${q.question}` : q.question)
                  .fontSize(14.5)
                  .fontWeight(600)
                  .lineHeight(21)
                  .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                  .width('100%')

                if (q.multiSelect) {
                  Text(I18n.text('可多选', 'Select all that apply'))
                    .fontSize(11.5)
                    .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                    .width('100%')
                }

                if (q.options.length > 0) {
                  Column({ space: 6 }) {
                    ForEach(q.options, (opt: PendingQuestionOption) => {
                      Column({ space: 4 }) {
                        Row({ space: 9 }) {
                          Text(
                            q.multiSelect
                              ? (this.isOptionSelected(q, opt) ? '☑' : '☐')
                              : (this.isOptionSelected(q, opt) ? '●' : '○')
                          )
                            .fontSize(14)
                            .fontColor(
                              this.isOptionSelected(q, opt)
                                ? ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
                                : ThemeTokens.textTertiary(this.store.isDark)
                            )

                          Column({ space: 2 }) {
                            Text(opt.label)
                              .fontSize(13.5)
                              .fontWeight(FontWeight.Medium)
                              .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                              .width('100%')
                            if (opt.description.length > 0 && opt.description !== opt.label) {
                              Text(opt.description)
                                .fontSize(12)
                                .lineHeight(17)
                                .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                                .width('100%')
                            }
                          }
                          .alignItems(HorizontalAlign.Start)
                          .layoutWeight(1)
                        }
                        .width('100%')

                        if (opt.preview.length > 0) {
                          Text(opt.preview)
                            .fontSize(11.5)
                            .fontFamily('monospace')
                            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                            .width('100%')
                            .padding(8)
                            .borderRadius(8)
                            .backgroundColor(ThemeTokens.codeBlockBg(this.store.isDark))
                        }
                      }
                      .width('100%')
                      .padding({ left: 11, right: 11, top: 9, bottom: 9 })
                      .borderRadius(12)
                      .backgroundColor(
                        this.isOptionSelected(q, opt)
                          ? ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent)
                          : ThemeTokens.cardBg(this.store.isDark)
                      )
                      .border({
                        width: this.isOptionSelected(q, opt) ? 1.2 : 0.7,
                        color: this.isOptionSelected(q, opt)
                          ? ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent)
                          : ThemeTokens.borderColor(this.store.isDark)
                      })
                      .onClick(() => {
                        this.toggleOption(q, opt);
                      })
                    }, (opt: PendingQuestionOption) => `${q.id}_${this.optionVal(opt)}_${this.isOptionSelected(q, opt) ? 1 : 0}`)
                  }
                  .width('100%')
                }

                if (q.allowCustomAnswer) {
                  TextInput({
                    placeholder: I18n.text('或输入自定义回答…', 'Or type a custom answer…'),
                    text: this.customAnswers[q.id] ?? ''
                  })
                    .width('100%')
                    .height(40)
                    .fontSize(13.5)
                    .borderRadius(11)
                    .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
                    .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                    .placeholderColor(ThemeTokens.placeholderColor(this.store.isDark))
                    .border({ width: 0.7, color: ThemeTokens.borderColor(this.store.isDark) })
                    .onChange((v: string) => {
                      this.setCustomAnswer(q, v);
                    })
                }
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            }, (q: PendingUserQuestion) => `${this.activeRequest()!.requestId}_${q.id}`)
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxHeight: 240 })
        .scrollBar(BarState.Auto)

        Row({ space: 8 }) {
          if (this.activeRequest()!.dismissible) {
            Button(I18n.text('跳过', 'Dismiss'))
              .height(40)
              .fontSize(13.5)
              .fontColor(ThemeTokens.textSecondary(this.store.isDark))
              .backgroundColor(ThemeTokens.surfaceControlBg(this.store.isDark))
              .borderRadius(12)
              .onClick(() => {
                const req = this.activeRequest();
                if (req !== null) this.store.dismissRuntimeRequest(req.requestId);
              })
          }

          Button(this.store.isRespondingRequest ? I18n.text('提交中…', 'Submitting…') : I18n.text('提交回答', 'Submit answers'))
            .layoutWeight(1)
            .height(40)
            .fontSize(14)
            .fontWeight(600)
            .borderRadius(12)
            .backgroundColor(
              this.canSubmitAnswers(this.activeRequest()!)
                ? ThemeTokens.prominentActionBg(this.store.isDark)
                : ThemeTokens.surfaceControlBg(this.store.isDark)
            )
            .fontColor(
              this.canSubmitAnswers(this.activeRequest()!)
                ? ThemeTokens.prominentActionFg(this.store.isDark)
                : ThemeTokens.textTertiary(this.store.isDark)
            )
            .enabled(this.canSubmitAnswers(this.activeRequest()!))
            .onClick(() => {
              const req = this.activeRequest();
              if (req !== null) {
                const ans = this.buildAnswers(req);
                if (ans !== null) {
                  this.store.submitUserInputAnswers(req.requestId, ans);
                }
              }
            })
        }
        .width('100%')
      }
      .width('100%')
      .padding(13)
      .borderRadius(18)
      .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
      .border({ width: 0.9, color: ThemeTokens.borderColor(this.store.isDark) })
    }
  }

  @Builder
  private approvalCard() {
    if (this.collapsed) {
      Row() {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.exclamationmark_triangle'))
            .fontSize(15)
            .fontColor([ThemeTokens.warningText(this.store.isDark)])
          Text(I18n.text('1 项待审批操作', '1 approval awaiting decision'))
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
          SymbolGlyph($r('sys.symbol.chevron_up'))
            .fontSize(12)
            .fontColor([ThemeTokens.textSecondary(this.store.isDark)])
        }
        .height(38)
        .padding({ left: 13, right: 13 })
        .borderRadius(99)
        .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
        .border({ width: 0.8, color: ThemeTokens.warningText(this.store.isDark) })
        .onClick(() => {
          MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
            this.collapsed = false;
          });
        })
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
    } else {
      Column({ space: 9 }) {
        Row({ space: 8 }) {
          Text(I18n.text('需要审批确认', 'APPROVAL NEEDED'))
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor(ThemeTokens.warningText(this.store.isDark))
            .layoutWeight(1)

          Row({ space: 3 }) {
            Text(I18n.text('收起', 'Collapse'))
              .fontSize(11.5)
              .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            SymbolGlyph($r('sys.symbol.chevron_down'))
              .fontSize(11)
              .fontColor([ThemeTokens.textSecondary(this.store.isDark)])
          }
          .height(24)
          .padding({ left: 9, right: 8 })
          .borderRadius(99)
          .backgroundColor(ThemeTokens.surfaceControlBg(this.store.isDark))
          .onClick(() => {
            MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
              this.collapsed = true;
            });
          })
        }
        .width('100%')

        Text(this.activeRequest()!.title)
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(ThemeTokens.textPrimary(this.store.isDark))
          .width('100%')

        if (this.activeRequest()!.detail.length > 0) {
          Scroll() {
            Text(this.activeRequest()!.detail)
              .fontSize(12)
              .lineHeight(18)
              .fontFamily('monospace')
              .fontColor(ThemeTokens.textSecondary(this.store.isDark))
              .width('100%')
              .copyOption(CopyOptions.LocalDevice)
          }
          .constraintSize({ maxHeight: 110 })
          .width('100%')
          .padding(9)
          .borderRadius(10)
          .backgroundColor(ThemeTokens.codeBlockBg(this.store.isDark))
        }

        if (this.activeRequest()!.reason.length > 0) {
          Text(this.activeRequest()!.reason)
            .fontSize(12)
            .fontColor(ThemeTokens.warningText(this.store.isDark))
            .width('100%')
        }

        Row({ space: 8 }) {
          ForEach(this.activeRequest()!.options, (opt: PendingApprovalOption) => {
            Button(opt.label)
              .layoutWeight(1)
              .height(38)
              .fontSize(12.5)
              .fontWeight(600)
              .borderRadius(11)
              .backgroundColor(this.approvalBg(opt.decision))
              .fontColor(this.approvalFg(opt.decision))
              .enabled(!this.store.isRespondingRequest && (this.activeRequest()?.canRespond ?? false))
              .onClick(() => {
                const req = this.activeRequest();
                if (req !== null) this.store.respondRuntimeRequest(req.requestId, opt.decision);
              })
          }, (opt: PendingApprovalOption) => `${this.activeRequest()!.requestId}_${opt.decision}`)
        }
        .width('100%')
      }
      .width('100%')
      .padding(13)
      .borderRadius(18)
      .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
      .border({ width: 0.9, color: ThemeTokens.borderColor(this.store.isDark) })
    }
  }

  @Builder
  private queuedMessagesBar() {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        Row()
          .width(7)
          .height(7)
          .borderRadius(99)
          .backgroundColor(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))

        Text(I18n.text(`排队中 (${this.store.currentQueue.length})`, `Queued (${this.store.currentQueue.length})`))
          .fontSize(12)
          .fontWeight(600)
          .fontColor(ThemeTokens.textPrimary(this.store.isDark))

        if (!this.queueExpanded && this.store.currentQueue.length > 0) {
          Text(this.store.currentQueue[0].text)
            .fontSize(12)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        } else {
          Blank()
        }

        SymbolGlyph(this.queueExpanded ? $r('sys.symbol.chevron_down') : $r('sys.symbol.chevron_right'))
          .fontSize(12)
          .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
      }
      .width('100%')
      .onClick(() => {
        MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
          this.queueExpanded = !this.queueExpanded;
        });
      })

      if (this.queueExpanded) {
        Column({ space: 6 }) {
          ForEach(this.store.currentQueue, (item: QueuedMessage, idx: number) => {
            Row({ space: 8 }) {
              Text(`${idx + 1}`)
                .fontSize(10.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                .width(18)
                .height(18)
                .textAlign(TextAlign.Center)
                .borderRadius(9)
                .backgroundColor(ThemeTokens.surfaceControlBg(this.store.isDark))

              Text(item.text)
                .fontSize(12.5)
                .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)

              Text(I18n.text('插队', 'Send'))
                .fontSize(11)
                .fontWeight(600)
                .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .borderRadius(8)
                .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))
                .onClick(() => {
                  this.store.promoteQueuedMessage(item.id);
                })

              SymbolGlyph($r('sys.symbol.xmark'))
                .fontSize(12)
                .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
                .onClick(() => {
                  this.store.removeQueuedMessage(item.id);
                })
            }
            .width('100%')
            .padding({ left: 8, right: 8, top: 7, bottom: 7 })
            .borderRadius(10)
            .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
          }, (item: QueuedMessage) => item.id)
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 8, bottom: 8 })
    .borderRadius(15)
    .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
    .border({ width: 0.7, color: ThemeTokens.borderColor(this.store.isDark) })
  }

  build() {
    if (this.store.pendingRequests.length > 0 || this.store.currentQueue.length > 0) {
      Column({ space: 6 }) {
        if (this.activeRequest() !== null) {
          if (this.activeRequest()!.kind === 'user_input' && this.activeRequest()!.questions.length > 0) {
            this.userInputCard()
          } else {
            this.approvalCard()
          }
        }
        if (this.store.currentQueue.length > 0) {
          this.queuedMessagesBar()
        }
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 4, bottom: 2 })
    }
  }
}
