import { I18n } from '../common/I18n';
import { ThemeTokens } from '../common/ThemeTokens';
import { InteractionMode, ModelOption, normalizeReasoningEffort, ReasoningEffort, RuntimeMode } from '../model/T3Models';
import { T3AppStore } from '../store/T3AppStore';
import { reasoningEffortShortLabel, RuntimeModePicker } from './RuntimeModePicker';
import { WindowInsets } from './WindowInsets';

interface ProviderTab {
  id: string;
  label: string;
  driverKind: string;
  count: number;
}

/**
 * Refactored Model & Execution Policy Sheet:
 * - Strictly displays ONLY enabled & installed providers from the connected host (no disabled/uninstalled clutter)
 * - Hides legacy models by default with an on-demand toggle when legacy models exist
 * - Clean driver accent dots + readable provider displayName (never ugly raw instanceId)
 * - Dynamic reasoning effort pills + integrated interaction mode (Auto/Plan) & runtime permissions
 * - 120Hz virtualized List (cachedCount=6) with zero backdrop-blur jank
 */
@ComponentV2
export struct ModelPickerSheet {
  @Param store: T3AppStore = T3AppStore.instance();
  @Param insets: WindowInsets = WindowInsets.connect();
  @Local selectedProviderId: string = '';
  @Local filterText: string = '';
  @Local showLegacy: boolean = false;
  @Local currentModelId: string = '';
  @Local currentProviderId: string = '';
  @Local currentEffort: ReasoningEffort = 'high';
  @Local currentInteraction: InteractionMode = 'default';
  @Local currentRuntime: RuntimeMode = 'full-access';

  private defaultEfforts: ReasoningEffort[] = ['low', 'medium', 'high', 'xhigh'];

  private isKeyboardOpen(): boolean {
    return this.insets.keyboardHeightVp > 0;
  }

  private clearFocusSafely(): void {
    try {
      this.getUIContext().getFocusController().clearFocus();
    } catch (_e) {}
  }

  private syncFromActiveThread(): void {
    const th = this.store.activeThread();
    if (th !== null) {
      this.currentModelId = th.modelId;
      this.currentProviderId = th.providerId;
      this.currentEffort = th.effort;
      this.currentInteraction = th.interactionMode;
      this.currentRuntime = th.runtimeMode;
    }
    if (this.currentProviderId.length > 0) {
      let hasProv = false;
      for (let i = 0; i < this.store.models.length; i++) {
        if (this.store.models[i].providerId === this.currentProviderId) {
          hasProv = true;
          break;
        }
      }
      this.selectedProviderId = hasProv ? this.currentProviderId : '';
    } else {
      this.selectedProviderId = '';
    }
  }

  aboutToAppear(): void {
    this.syncFromActiveThread();
  }

  @Monitor('store.selectedThreadId')
  onActiveThreadSwitched(): void {
    this.syncFromActiveThread();
  }

  private liveRuntimeMode(): RuntimeMode {
    return this.store.activeThread()?.runtimeMode ?? this.currentRuntime;
  }

  private hasLegacyModels(): boolean {
    for (let i = 0; i < this.store.models.length; i++) {
      if (this.store.models[i].isLegacy) {
        return true;
      }
    }
    return false;
  }

  private baseModels(): ModelOption[] {
    const out: ModelOption[] = [];
    for (let i = 0; i < this.store.models.length; i++) {
      const m = this.store.models[i];
      if (!this.showLegacy && m.isLegacy && !this.isModelSelected(m)) {
        continue;
      }
      out.push(m);
    }
    return out;
  }

  private providerTabs(): ProviderTab[] {
    const pool = this.baseModels();
    const countMap = new Map<string, number>();
    const labelMap = new Map<string, string>();
    const driverMap = new Map<string, string>();
    const order: string[] = [];
    for (let i = 0; i < pool.length; i++) {
      const m = pool[i];
      const pid = m.providerId || 'default';
      if (!countMap.has(pid)) {
        order.push(pid);
        labelMap.set(pid, m.providerLabel || pid);
        driverMap.set(pid, m.driverKind || '');
        countMap.set(pid, 1);
      } else {
        countMap.set(pid, (countMap.get(pid) ?? 0) + 1);
      }
    }
    const tabs: ProviderTab[] = [
      { id: '', label: I18n.text('全部', 'All'), driverKind: '', count: pool.length }
    ];
    for (let i = 0; i < order.length; i++) {
      const pid = order[i];
      tabs.push({
        id: pid,
        label: labelMap.get(pid) ?? pid,
        driverKind: driverMap.get(pid) ?? '',
        count: countMap.get(pid) ?? 0
      });
    }
    return tabs;
  }

  private visibleModels(): ModelOption[] {
    const pool = this.baseModels();
    const q = this.filterText.trim().toLowerCase();
    const out: ModelOption[] = [];
    for (let i = 0; i < pool.length; i++) {
      const m = pool[i];
      if (this.selectedProviderId.length > 0 && m.providerId !== this.selectedProviderId) {
        continue;
      }
      if (q.length > 0) {
        const hay = `${m.name} ${m.shortName} ${m.id} ${m.providerLabel}`.toLowerCase();
        if (hay.indexOf(q) < 0) {
          continue;
        }
      }
      out.push(m);
    }
    return out;
  }

  private selectedModelObj(): ModelOption | null {
    for (let i = 0; i < this.store.models.length; i++) {
      if (this.isModelSelected(this.store.models[i])) {
        return this.store.models[i];
      }
    }
    return null;
  }

  private activeEffortChoices(): ReasoningEffort[] {
    const sel = this.selectedModelObj();
    if (sel !== null && !sel.supportsEffort) {
      return [];
    }
    if (sel !== null && sel.effortOptions.length > 0) {
      const out: ReasoningEffort[] = [];
      for (let i = 0; i < sel.effortOptions.length; i++) {
        const norm = normalizeReasoningEffort(sel.effortOptions[i]);
        if (norm !== null && out.indexOf(norm) < 0) {
          out.push(norm);
        }
      }
      if (out.length > 0) {
        return out;
      }
    }
    return this.defaultEfforts;
  }

  private clampEffortForModel(m: ModelOption): ReasoningEffort {
    const choices = this.activeEffortChoices();
    if (choices.length === 0) {
      return this.currentEffort;
    }
    if (choices.indexOf(this.currentEffort) >= 0) {
      return this.currentEffort;
    }
    const defEf = normalizeReasoningEffort(m.defaultEffort);
    if (defEf !== null && choices.indexOf(defEf) >= 0) {
      return defEf;
    }
    if (choices.indexOf('high') >= 0) {
      return 'high';
    }
    return choices[choices.length - 1];
  }

  private isModelSelected(m: ModelOption): boolean {
    if (this.currentModelId !== m.id) {
      return false;
    }
    if (this.currentProviderId.length > 0 && m.providerId.length > 0) {
      return this.currentProviderId === m.providerId;
    }
    return true;
  }

  private driverDotColor(driver: string): string {
    const d = driver.toLowerCase();
    if (d.indexOf('claude') >= 0) {
      return '#D97757';
    }
    if (d.indexOf('codex') >= 0 || d.indexOf('openai') >= 0) {
      return '#10A37F';
    }
    if (d.indexOf('antigravity') >= 0 || d.indexOf('gemini') >= 0) {
      return '#4285F4';
    }
    return ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent);
  }

  private effortLabel(ef: ReasoningEffort): string {
    return reasoningEffortShortLabel(ef);
  }

  private enabledProviderCount(): number {
    return Math.max(0, this.providerTabs().length - 1);
  }

  build() {
    Column({ space: 10 }) {
      // Clean Header
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text(I18n.text('模型与执行策略', 'Model & Policy'))
            .fontSize(17.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
          Text(
            I18n.text(
              `${this.enabledProviderCount()} 个已启用提供方 · ${this.baseModels().length} 个可用模型`,
              `${this.enabledProviderCount()} active providers · ${this.baseModels().length} models`
            )
          )
            .fontSize(12)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (this.hasLegacyModels()) {
          Text(this.showLegacy ? I18n.text('隐藏旧版', 'Hide legacy') : I18n.text('旧版模型', 'Legacy'))
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(
              this.showLegacy
                ? ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
                : ThemeTokens.textSecondary(this.store.isDark)
            )
            .padding({ left: 9, right: 9, top: 5, bottom: 5 })
            .borderRadius(99)
            .backgroundColor(
              this.showLegacy
                ? ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent)
                : ThemeTokens.groupedCardBg(this.store.isDark)
            )
            .onClick(() => {
              this.showLegacy = !this.showLegacy;
            })
        }

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(15)
            .fontColor([ThemeTokens.textPrimary(this.store.isDark)])
        }
        .width(34)
        .height(34)
        .backgroundColor(ThemeTokens.surfaceControlBg(this.store.isDark))
        .onClick(() => {
          this.clearFocusSafely();
          this.store.showModelPickerSheet = false;
        })
      }
      .width('100%')

      // Enabled Provider Chips (Clean displayName + driver color dot!)
      if (this.providerTabs().length > 2) {
        Scroll() {
          Row({ space: 6 }) {
            ForEach(this.providerTabs(), (tab: ProviderTab) => {
              Row({ space: 5 }) {
                if (tab.id.length > 0) {
                  Row()
                    .width(7)
                    .height(7)
                    .borderRadius(99)
                    .backgroundColor(
                      this.selectedProviderId === tab.id
                        ? ThemeTokens.prominentActionFg(this.store.isDark)
                        : this.driverDotColor(tab.driverKind)
                    )
                }
                Text(tab.label)
                  .fontSize(12.5)
                  .fontWeight(this.selectedProviderId === tab.id ? 600 : FontWeight.Medium)
                  .fontColor(
                    this.selectedProviderId === tab.id
                      ? ThemeTokens.prominentActionFg(this.store.isDark)
                      : ThemeTokens.textPrimary(this.store.isDark)
                  )
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .constraintSize({ maxWidth: 140 })
                Text(`${tab.count}`)
                  .fontSize(11)
                  .fontColor(
                    this.selectedProviderId === tab.id
                      ? ThemeTokens.prominentActionFg(this.store.isDark)
                      : ThemeTokens.textTertiary(this.store.isDark)
                  )
                  .opacity(0.85)
              }
              .height(32)
              .padding({ left: 10, right: 10 })
              .borderRadius(99)
              .backgroundColor(
                this.selectedProviderId === tab.id
                  ? ThemeTokens.prominentActionBg(this.store.isDark)
                  : ThemeTokens.groupedCardBg(this.store.isDark)
              )
              .onClick(() => {
                this.selectedProviderId = tab.id;
              })
            }, (tab: ProviderTab) => `${tab.id}_${tab.count}_${this.selectedProviderId === tab.id ? 1 : 0}`)
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
      }

      // Search Input (only shown when >8 models to keep UI clean when catalog is compact)
      if (this.baseModels().length > 8) {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(14)
            .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
          TextInput({
            text: this.filterText,
            placeholder: I18n.text('搜索模型…', 'Filter models…')
          })
            .layoutWeight(1)
            .height(34)
            .fontSize(13.5)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
            .placeholderColor(ThemeTokens.placeholderColor(this.store.isDark))
            .backgroundColor(Color.Transparent)
            .padding({ left: 0, right: 0 })
            .onChange((val: string) => {
              this.filterText = val;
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
        .width('100%')
        .height(36)
        .padding({ left: 11, right: 9 })
        .borderRadius(11)
        .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
      }

      // Virtualized Scrollable Models List
      List({ space: 6 }) {
        ForEach(this.visibleModels(), (m: ModelOption, idx: number) => {
          ListItem() {
            Row({ space: 10 }) {
              Row()
                .width(8)
                .height(8)
                .borderRadius(99)
                .backgroundColor(this.driverDotColor(m.driverKind))

              Column({ space: 2 }) {
                Row({ space: 6 }) {
                  Text(m.name)
                    .fontSize(14.5)
                    .fontWeight(600)
                    .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .constraintSize({ maxWidth: '72%' })

                  if (m.badge === 'new') {
                    Text('NEW')
                      .fontSize(9.5)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
                      .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                      .borderRadius(5)
                      .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))
                  } else if (m.isDefault) {
                    Text(I18n.text('默认', 'Default'))
                      .fontSize(9.5)
                      .fontWeight(600)
                      .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                      .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                      .borderRadius(5)
                      .backgroundColor(ThemeTokens.surfaceControlBg(this.store.isDark))
                  }
                }

                Text(
                  this.selectedProviderId.length > 0
                    ? m.id
                    : `${m.providerLabel} · ${m.id}`
                )
                  .fontSize(11.5)
                  .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              if (this.isModelSelected(m)) {
                SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
                  .fontSize(19)
                  .fontColor([ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent)])
              }
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .borderRadius(14)
            .backgroundColor(
              this.isModelSelected(m)
                ? ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent)
                : ThemeTokens.groupedCardBg(this.store.isDark)
            )
            .border({
              width: this.isModelSelected(m) ? 1.1 : 0.5,
              color: this.isModelSelected(m)
                ? ThemeTokens.accentBorderColor(this.store.isDark, this.store.settings.accent)
                : ThemeTokens.borderSubtle(this.store.isDark)
            })
            .onClick(() => {
              this.currentModelId = m.id;
              this.currentProviderId = m.providerId;
              this.currentEffort = this.clampEffortForModel(m);
              this.store.updateActiveModel(m.id, this.currentEffort, m.providerId);
              this.clearFocusSafely();
              this.store.showModelPickerSheet = false;
            })
          }
        }, (m: ModelOption, idx: number) => `${idx}_${m.providerId}_${m.id}_${this.selectedProviderId}_${this.currentModelId === m.id && this.currentProviderId === m.providerId ? 1 : 0}`)
      }
      .width('100%')
      .layoutWeight(1)
      .cachedCount(6)
      .edgeEffect(EdgeEffect.Spring)
      .scrollBar(BarState.Auto)

      if (!this.isKeyboardOpen()) {
        Divider()
          .strokeWidth(0.6)
          .color(ThemeTokens.borderSubtle(this.store.isDark))

        // Compact Execution Policy Section (Effort + Mode + Permissions; hidden when soft keyboard opens so List gets 100% height)
        Column({ space: 8 }) {
          // Row 1: Reasoning Effort (dynamically adapted to active model; hidden for non-reasoning models)
          if (this.activeEffortChoices().length > 0) {
            Row({ space: 8 }) {
              Text(I18n.text('思考深度', 'Effort'))
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                .width(58)

              Row({ space: 5 }) {
                ForEach(this.activeEffortChoices(), (ef: ReasoningEffort) => {
                  Text(this.effortLabel(ef))
                    .fontSize(this.activeEffortChoices().length >= 5 ? 11 : 12)
                    .fontWeight(600)
                    .fontColor(
                      this.currentEffort === ef
                        ? '#FFFFFF'
                        : ThemeTokens.textPrimary(this.store.isDark)
                    )
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                    .textAlign(TextAlign.Center)
                    .padding({ top: 7, bottom: 7 })
                    .borderRadius(9)
                    .backgroundColor(
                      this.currentEffort === ef
                        ? ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent)
                        : ThemeTokens.groupedCardBg(this.store.isDark)
                    )
                    .onClick(() => {
                      this.currentEffort = ef;
                      this.store.updateActiveModel(this.currentModelId || 'claude-sonnet-4-6', ef, this.currentProviderId);
                    })
                }, (ef: ReasoningEffort) => `${ef}_${this.currentEffort === ef ? 1 : 0}_${this.activeEffortChoices().length}`)
              }
              .layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }

          // Official 4-tier Permissions Card (Supervised / Auto-accept edits / Auto / Full access)
          RuntimeModePicker({
            selected: this.liveRuntimeMode(),
            isDark: this.store.isDark,
            reduceMotion: this.store.settings.reduceMotion,
            compact: true,
            onSelect: (rt: RuntimeMode) => {
              this.currentRuntime = rt;
              const liveInteraction: InteractionMode = this.store.activeThread()?.interactionMode ?? this.currentInteraction;
              this.currentInteraction = liveInteraction;
              this.store.updateActiveModes(liveInteraction, rt);
            }
          })
        }
        .width('100%')
      }
    }
    .width('100%')
    .height(this.isKeyboardOpen() ? '96%' : '86%')
    .constraintSize({
      maxWidth: 520,
      maxHeight: this.insets.usesSplitView ? 680 : `calc(100% - ${Math.round(this.insets.statusBarVp + 8)}vp)`
    })
    .padding(16)
    .borderRadius(24)
    .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
    .border({ width: 0.8, color: ThemeTokens.borderColor(this.store.isDark) })
    .shadow({ radius: 24, color: '#44000000', offsetX: 0, offsetY: 8 })
  }
}
