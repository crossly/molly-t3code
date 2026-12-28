import { uiMaterial } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { BreakpointSystem } from '../common/BreakpointSystem';
import { I18n } from '../common/I18n';
import { MotionTokens } from '../common/MotionTokens';
import { AccentPreset, ThemeTokens } from '../common/ThemeTokens';
import { ComposerAttachment, RuntimeMode } from '../model/T3Models';
import { VoiceInputManager } from '../protocol/VoiceInputManager';
import { T3AppStore } from '../store/T3AppStore';
import { runtimeModeIcon, runtimeModeShortLabel } from './RuntimeModePicker';
import { WindowInsets } from './WindowInsets';

/**
 * Native HarmonyOS 6 Liquid Glass Floating Pill Composer with Image & File Attachments:
 * - API 26+: Real RenderService `uiMaterial.ImmersiveMaterial` (THIN refraction, specular rim, shadow, touch lightEffect)
 * - API 12-25: Translucent `backgroundEffect` frosted glass with specular rim + soft elevation shadow
 * - Reduce Motion: Automatically degrades to solid crisp card with zero blur cost
 * - Photo Picker (@kit.MediaLibraryKit PhotoViewPicker, zero-permission system picker)
 * - Document / File Picker (@kit.CoreFileKit DocumentViewPicker)
 */
const MAX_ATTACHMENT_BYTES: number = 25 * 1024 * 1024;

let cachedImmersiveGlassSupport: boolean | null = null;

function supportsNativeImmersiveGlass(): boolean {
  if (cachedImmersiveGlassSupport !== null) {
    return cachedImmersiveGlassSupport;
  }
  try {
    cachedImmersiveGlassSupport = deviceInfo.sdkApiVersion >= 26 && uiMaterial.isImmersiveMaterialSupported();
  } catch (_e) {
    cachedImmersiveGlassSupport = false;
  }
  return cachedImmersiveGlassSupport;
}

class LiquidGlassComposerModifier implements AttributeModifier<ColumnAttribute> {
  isDark: boolean = true;
  isPlan: boolean = false;
  accent: AccentPreset = 't3blue';
  floatingGlass: boolean = true;
  reduceMotion: boolean = false;

  constructor(isDark: boolean, isPlan: boolean, accent: AccentPreset, floatingGlass: boolean, reduceMotion: boolean) {
    this.isDark = isDark;
    this.isPlan = isPlan;
    this.accent = accent;
    this.floatingGlass = floatingGlass;
    this.reduceMotion = reduceMotion;
  }

  applyNormalAttribute(instance: ColumnAttribute): void {
    if (!this.floatingGlass || this.reduceMotion) {
      instance
        .backgroundColor(ThemeTokens.composerSurfaceBg(this.isDark))
        .border({
          width: this.isPlan ? 0.9 : 0.7,
          color: this.isPlan
            ? ThemeTokens.accentBorderColor(this.isDark, this.accent)
            : ThemeTokens.borderColor(this.isDark)
        })
        .shadow(
          this.floatingGlass
            ? { radius: 18, color: this.isDark ? '#44000000' : '#1A000000', offsetX: 0, offsetY: 6 }
            : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 }
        );
      return;
    }

    if (supportsNativeImmersiveGlass()) {
      try {
        instance.systemMaterial(new uiMaterial.ImmersiveMaterial({
          style: uiMaterial.ImmersiveStyle.THIN,
          materialColor: ThemeTokens.liquidGlassComposerTint(this.isDark, this.isPlan),
          applyShadow: true,
          lightEffect: {
            color: this.isPlan
              ? ThemeTokens.accentColor(this.isDark, this.accent)
              : (this.isDark ? '#3DFFFFFF' : '#66FFFFFF')
          }
        }));
        return;
      } catch (_e) {}
    }

    instance
      .backgroundEffect(ThemeTokens.liquidGlassComposer(this.isDark, this.isPlan))
      .border({
        width: this.isPlan ? 1.0 : 0.75,
        color: ThemeTokens.liquidGlassRimColor(this.isDark, this.isPlan, this.accent)
      })
      .shadow({
        radius: 22,
        color: this.isDark ? '#54000000' : '#1E000000',
        offsetX: 0,
        offsetY: 8
      });
  }
}

class LiquidGlassAttachMenuModifier implements AttributeModifier<ColumnAttribute> {
  isDark: boolean = true;
  floatingGlass: boolean = true;
  reduceMotion: boolean = false;

  constructor(isDark: boolean, floatingGlass: boolean, reduceMotion: boolean) {
    this.isDark = isDark;
    this.floatingGlass = floatingGlass;
    this.reduceMotion = reduceMotion;
  }

  applyNormalAttribute(instance: ColumnAttribute): void {
    if (!this.floatingGlass || this.reduceMotion) {
      instance
        .backgroundColor(ThemeTokens.cardBg(this.isDark))
        .border({ width: 0.7, color: ThemeTokens.borderColor(this.isDark) })
        .shadow({ radius: 18, color: this.isDark ? '#48000000' : '#18000000', offsetX: 0, offsetY: 6 });
      return;
    }

    if (supportsNativeImmersiveGlass()) {
      try {
        instance.systemMaterial(new uiMaterial.ImmersiveMaterial({
          style: uiMaterial.ImmersiveStyle.THIN,
          materialColor: ThemeTokens.liquidGlassComposerTint(this.isDark, false),
          applyShadow: true,
          lightEffect: {
            color: this.isDark ? '#36FFFFFF' : '#66FFFFFF'
          }
        }));
        return;
      } catch (_e) {}
    }

    instance
      .backgroundEffect(ThemeTokens.glassPill(this.isDark))
      .border({ width: 0.75, color: ThemeTokens.liquidGlassRimColor(this.isDark, false, 't3blue') })
      .shadow({ radius: 22, color: this.isDark ? '#54000000' : '#1C000000', offsetX: 0, offsetY: 8 });
  }
}

@ComponentV2
export struct ThreadComposer {
  @Param store: T3AppStore = T3AppStore.instance();
  @Param insets: WindowInsets = WindowInsets.connect();
  @Param isActive: boolean = true;
  @Param floatingGlass: boolean = true;
  @Local pickingBusy: boolean = false;
  @Local voiceListening: boolean = false;
  @Local voiceWaveTick: number = 0;
  @Local composerEpoch: number = 0;

  private composerControllerA: TextAreaController = new TextAreaController();
  private composerControllerB: TextAreaController = new TextAreaController();
  private voiceBaseDraft: string = '';
  private voiceWaveTimer: number = -1;
  private voiceSessionSeq: number = 0;
  private sendBusyLock: boolean = false;
  private lastSendClickMs: number = 0;
  private lastSentSnapshot: string = '';
  private suppressStaleOnChangeUntilMs: number = 0;
  private isDestroyed: boolean = false;

  private activeComposerController(): TextAreaController {
    return this.composerEpoch % 2 === 0 ? this.composerControllerA : this.composerControllerB;
  }

  private activeComposerInputId(): string {
    return this.composerEpoch % 2 === 0 ? 't3_composer_textarea_0' : 't3_composer_textarea_1';
  }

  private focusComposerInput(): void {
    try {
      this.getUIContext().getFocusController().requestFocus(this.activeComposerInputId());
    } catch (_e) {}
  }

  private handleComposerTextChange(val: string, slot: number): void {
    // 1. Suppress synchronous IME commit echoes fired while handleSendClick() is tearing down / swapping slots,
    //    and drop any callback coming from a retired TextArea slot after composerEpoch swap.
    if (this.sendBusyLock || slot !== (this.composerEpoch % 2)) {
      return;
    }
    // 2. Drop exact full-text stale echo if IME flushes within 250ms of clearing composerText
    if (
      this.store.composerText.length === 0 &&
      Date.now() < this.suppressStaleOnChangeUntilMs &&
      val.length > 0 &&
      val === this.lastSentSnapshot
    ) {
      return;
    }
    this.store.setComposerDraft(val);
  }

  private handleSendClick(): void {
    const now = Date.now();
    if (this.sendBusyLock || now - this.lastSendClickMs < 400) {
      return;
    }
    const textToSend = this.store.composerText;
    const wasWorking = this.isWorking();
    if (textToSend.trim().length === 0 && this.store.composerAttachments.length === 0) {
      return;
    }

    this.sendBusyLock = true;
    try {
      if (this.store.composerAttachmentMenuOpen) {
        this.store.composerAttachmentMenuOpen = false;
      }
      if (this.voiceListening) {
        // Invalidate session BEFORE stop() so trailing async ASR final frames cannot resurrect sent text
        this.voiceSessionSeq++;
        this.voiceListening = false;
        this.stopVoiceWave();
        VoiceInputManager.instance().stop().catch((_e: Error) => {});
      }

      // Record suppression window before send/stopEditing so any synchronous IME commit echo is dropped
      this.lastSendClickMs = now;
      this.lastSentSnapshot = textToSend;
      this.suppressStaleOnChangeUntilMs = now + 250;

      const dispatched = this.store.sendMessage(textToSend, wasWorking);
      if (dispatched) {
        // Terminate active IME preview session and swap to a pristine TextArea instance so
        // native TextFieldPattern / Celia IME buffers can NEVER leave sent text behind on screen.
        try {
          this.activeComposerController().stopEditing();
        } catch (_e) {}
        this.composerEpoch++;
      } else {
        // Offline / rejected send: lift suppression so user can keep editing immediately
        this.lastSendClickMs = 0;
        this.suppressStaleOnChangeUntilMs = 0;
      }
    } finally {
      this.sendBusyLock = false;
    }
  }

  aboutToAppear(): void {
    this.isDestroyed = false;
  }

  aboutToDisappear(): void {
    this.isDestroyed = true;
    this.voiceSessionSeq++;
    if (this.store.composerAttachmentMenuOpen) {
      this.store.composerAttachmentMenuOpen = false;
    }
    this.stopVoiceWave();
    if (this.voiceListening) {
      VoiceInputManager.instance().cancel().catch((_e: Error) => {});
      this.voiceListening = false;
    }
  }

  @Monitor('isActive')
  onComposerActiveChanged(): void {
    if (!this.isActive) {
      if (this.store.composerAttachmentMenuOpen) {
        this.store.composerAttachmentMenuOpen = false;
      }
      if (this.voiceListening || this.voiceWaveTimer !== -1) {
        this.voiceSessionSeq++;
        this.stopVoiceWave();
        VoiceInputManager.instance().cancel().catch((_e: Error) => {});
        this.voiceListening = false;
      }
    }
  }

  @Monitor('store.selectedThreadId')
  onSelectedThreadChanged(): void {
    if (this.store.composerAttachmentMenuOpen) {
      this.store.composerAttachmentMenuOpen = false;
    }
    if (this.voiceListening || this.voiceWaveTimer !== -1) {
      this.voiceSessionSeq++;
      this.stopVoiceWave();
      VoiceInputManager.instance().cancel().catch((_e: Error) => {});
      this.voiceListening = false;
    }
    this.suppressStaleOnChangeUntilMs = 0;
    this.lastSendClickMs = 0;
    this.sendBusyLock = true;
    try {
      try {
        this.activeComposerController().stopEditing();
      } catch (_e) {}
      this.composerEpoch++;
    } finally {
      this.sendBusyLock = false;
    }
  }

  private startVoiceWave(): void {
    if (this.voiceWaveTimer === -1) {
      this.voiceWaveTimer = setInterval(() => {
        this.voiceWaveTick = (this.voiceWaveTick + 1) % 1000;
      }, 170);
    }
  }

  private stopVoiceWave(): void {
    if (this.voiceWaveTimer !== -1) {
      clearInterval(this.voiceWaveTimer);
      this.voiceWaveTimer = -1;
    }
  }

  private voiceBarHeight(idx: number): number {
    const phase = this.voiceWaveTick * 0.85 + idx * 0.9;
    return Math.round(5 + Math.abs(Math.sin(phase)) * 11);
  }

  private toggleVoiceDictation(): void {
    if (this.voiceListening) {
      this.voiceListening = false;
      this.stopVoiceWave();
      VoiceInputManager.instance().stop().catch((_e: Error) => {});
      return;
    }
    const sessionId = ++this.voiceSessionSeq;
    this.voiceBaseDraft = this.store.composerText;
    this.startVoiceWave();
    VoiceInputManager.instance().start(
      this.store.getAbilityContext(),
      (spoken: string, _isFinal: boolean) => {
        if (this.isDestroyed || sessionId !== this.voiceSessionSeq) {
          return;
        }
        const base = this.voiceBaseDraft;
        const sep = base.length > 0 && !base.endsWith(' ') && !base.endsWith('\n') ? ' ' : '';
        this.store.setComposerDraft(`${base}${sep}${spoken}`);
      },
      (listening: boolean, err: string) => {
        if (this.isDestroyed || sessionId !== this.voiceSessionSeq) {
          return;
        }
        this.voiceListening = listening;
        if (!listening) {
          this.stopVoiceWave();
        }
        if (err.length > 0) {
          this.store.showToast(err, true);
        }
      }
    ).catch((_e: Error) => {
      if (this.isDestroyed || sessionId !== this.voiceSessionSeq) {
        return;
      }
      this.voiceListening = false;
      this.stopVoiceWave();
    });
  }

  private cancelVoiceDictation(): void {
    this.voiceSessionSeq++;
    this.voiceListening = false;
    this.stopVoiceWave();
    VoiceInputManager.instance().cancel().catch((_e: Error) => {});
    this.store.setComposerDraft(this.voiceBaseDraft);
  }

  private isWorking(): boolean {
    return this.store.activeThread()?.status === 'working';
  }

  private isPlanMode(): boolean {
    return this.store.activeThread()?.interactionMode === 'plan';
  }

  private composerPlaceholder(): string {
    if (this.isWorking()) {
      return I18n.text('输入追问以排队或引导…', 'Follow up or steer…');
    }
    if (this.isPlanMode()) {
      return I18n.text('描述需要规划的任务…', 'Describe what to plan…');
    }
    return I18n.text('给 Agent 发消息…', 'Message agent…');
  }

  private composerFontSize(): number {
    return this.store.scaledChatFont(14.5, 13, 18.5);
  }

  @Computed
  get composerGlassModifier(): LiquidGlassComposerModifier {
    return new LiquidGlassComposerModifier(
      this.store.isDark,
      this.isPlanMode(),
      this.store.settings.accent,
      this.floatingGlass,
      this.store.settings.reduceMotion
    );
  }

  @Computed
  get attachMenuGlassModifier(): LiquidGlassAttachMenuModifier {
    return new LiquidGlassAttachMenuModifier(
      this.store.isDark,
      this.floatingGlass,
      this.store.settings.reduceMotion
    );
  }

  private chipSurfaceBg(): string {
    return this.floatingGlass && !this.store.settings.reduceMotion
      ? ThemeTokens.glassChipBg(this.store.isDark)
      : ThemeTokens.surfaceControlBg(this.store.isDark);
  }

  private activeRuntimeMode(): RuntimeMode {
    return this.store.activeThread()?.runtimeMode ?? 'full-access';
  }

  private permissionIconTint(mode: RuntimeMode): string {
    if (mode === 'approval-required') {
      return ThemeTokens.warningText(this.store.isDark);
    }
    if (mode === 'auto-accept-edits' || mode === 'auto') {
      return ThemeTokens.accentText(this.store.isDark, this.store.settings.accent);
    }
    return ThemeTokens.textSecondary(this.store.isDark);
  }

  private permissionPillBg(mode: RuntimeMode): string {
    if (mode === 'approval-required') {
      return ThemeTokens.warningBg(this.store.isDark);
    }
    if (mode === 'auto-accept-edits' || mode === 'auto') {
      return ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent);
    }
    return this.chipSurfaceBg();
  }

  private permissionPillBorder(mode: RuntimeMode): string {
    if (mode === 'approval-required') {
      return ThemeTokens.warningBorder(this.store.isDark);
    }
    if (mode === 'auto-accept-edits' || mode === 'auto') {
      return ThemeTokens.accentBorderColor(this.store.isDark, this.store.settings.accent);
    }
    return ThemeTokens.borderSubtle(this.store.isDark);
  }

  private composerPaneWidthVp(): number {
    if (!this.insets.usesSplitView) {
      return this.insets.widthVp;
    }
    const railW = BreakpointSystem.activeRailWidth(
      this.insets.formFactor,
      this.insets.widthVp,
      this.insets.usesSplitView,
      this.store.sidebarExpanded
    );
    const listW = BreakpointSystem.listPaneWidth(this.insets.widthVp);
    const inspW = this.store.inspectorOpen && this.insets.supportsDockedInspector
      ? BreakpointSystem.INSPECTOR_WIDTH_TABLET
      : 0;
    return Math.max(240, this.insets.widthVp - railW - listW - inspW);
  }

  private showPermissionLabel(mode: RuntimeMode): boolean {
    const paneW = this.composerPaneWidthVp();
    if (this.store.currentQueue.length > 0 && mode === 'full-access' && paneW < 520) {
      return false;
    }
    if (paneW >= 380) {
      return true;
    }
    return mode !== 'full-access' && this.store.currentQueue.length === 0;
  }

  private canSend(): boolean {
    return this.store.composerText.trim().length > 0 || this.store.composerAttachments.length > 0;
  }

  private shortModelName(): string {
    const th = this.store.activeThread();
    const id = th?.modelId ?? 'claude-sonnet-4-6';
    const pid = th?.providerId ?? '';
    return this.store.resolveModelDisplayName(id, pid);
  }

  private guessMimeType(name: string, fallbackKind: 'image' | 'file'): string {
    const lower = name.toLowerCase();
    if (lower.endsWith('.png')) {
      return 'image/png';
    }
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) {
      return 'image/jpeg';
    }
    if (lower.endsWith('.webp')) {
      return 'image/webp';
    }
    if (lower.endsWith('.gif')) {
      return 'image/gif';
    }
    if (lower.endsWith('.pdf')) {
      return 'application/pdf';
    }
    if (lower.endsWith('.json')) {
      return 'application/json';
    }
    if (lower.endsWith('.md') || lower.endsWith('.txt') || lower.endsWith('.ts') || lower.endsWith('.ets') || lower.endsWith('.py')) {
      return 'text/plain';
    }
    return fallbackKind === 'image' ? 'image/jpeg' : 'application/octet-stream';
  }

  private extractFileName(uri: string, fallbackPrefix: string): string {
    try {
      const decoded = decodeURIComponent(uri);
      const slash = decoded.lastIndexOf('/');
      const name = slash >= 0 ? decoded.substring(slash + 1) : decoded;
      if (name.trim().length > 0) {
        return name.trim();
      }
    } catch (_e) {}
    return `${fallbackPrefix}-${Date.now()}`;
  }

  private formatBytes(bytes: number): string {
    if (bytes <= 0) {
      return '';
    }
    if (bytes < 1024) {
      return `${bytes} B`;
    }
    if (bytes < 1024 * 1024) {
      return `${(bytes / 1024).toFixed(1)} KB`;
    }
    return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
  }

  private async readAttachmentFromUri(uri: string, kind: 'image' | 'file'): Promise<ComposerAttachment> {
    const att = new ComposerAttachment();
    att.id = `att_${Date.now()}_${Math.floor(Math.random() * 10000)}`;
    att.kind = kind;
    att.uri = uri;
    att.name = this.extractFileName(uri, kind === 'image' ? 'photo' : 'file');
    att.mimeType = this.guessMimeType(att.name, kind);

    // Async stat only (zero main-thread sync reads or wasteful 30MB Base64 copies — previews use att.uri & upload streams raw bytes!)
    let file: fileIo.File | null = null;
    try {
      file = await fileIo.open(uri, fileIo.OpenMode.READ_ONLY);
      const stat = await fileIo.stat(file.fd);
      att.sizeBytes = stat.size;
    } catch (_e) {
      // Keep URI & filename even if stat fails on restricted sandbox URIs
    } finally {
      if (file !== null) {
        try {
          await fileIo.close(file);
        } catch (_e) {}
      }
    }
    return att;
  }

  private async pickImages(): Promise<void> {
    if (this.pickingBusy) {
      return;
    }
    this.pickingBusy = true;
    this.store.composerAttachmentMenuOpen = false;
    try {
      const photoPicker = new photoAccessHelper.PhotoViewPicker();
      const opts = new photoAccessHelper.PhotoSelectOptions();
      opts.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      opts.maxSelectNumber = 5;
      const targetThreadId = this.store.selectedThreadId;
      const result = await photoPicker.select(opts);
      if (this.isDestroyed || this.store.selectedThreadId !== targetThreadId) {
        return;
      }
      const uris = result?.photoUris ?? [];
      let added = 0;
      let skippedLarge = 0;
      for (let i = 0; i < uris.length; i++) {
        const att = await this.readAttachmentFromUri(uris[i], 'image');
        if (this.isDestroyed || this.store.selectedThreadId !== targetThreadId) {
          return;
        }
        if (att.sizeBytes > MAX_ATTACHMENT_BYTES) {
          skippedLarge++;
          continue;
        }
        this.store.addComposerAttachment(att);
        added++;
      }
      if (skippedLarge > 0) {
        this.store.showToast(I18n.text('部分图片超过 25MB 上限已跳过', 'Skipped image(s) over 25MB limit'), true);
      } else if (added > 0) {
        this.store.showToast(I18n.text(`已添加 ${added} 张图片`, `Added ${added} image(s)`));
      }
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      this.store.addDiagnostic('warn', 'attach', `Photo picker: ${msg}`);
    } finally {
      if (!this.isDestroyed) {
        this.pickingBusy = false;
      }
    }
  }

  private async pickFiles(): Promise<void> {
    if (this.pickingBusy) {
      return;
    }
    this.pickingBusy = true;
    this.store.composerAttachmentMenuOpen = false;
    try {
      const ctx = this.store.getAbilityContext();
      const docPicker = ctx !== null ? new picker.DocumentViewPicker(ctx) : new picker.DocumentViewPicker();
      const opts = new picker.DocumentSelectOptions();
      opts.maxSelectNumber = 5;
      const targetThreadId = this.store.selectedThreadId;
      const uris = await docPicker.select(opts);
      if (this.isDestroyed || this.store.selectedThreadId !== targetThreadId) {
        return;
      }
      if (Array.isArray(uris)) {
        let added = 0;
        let skippedLarge = 0;
        for (let i = 0; i < uris.length; i++) {
          const att = await this.readAttachmentFromUri(uris[i], 'file');
          if (this.isDestroyed || this.store.selectedThreadId !== targetThreadId) {
            return;
          }
          if (att.sizeBytes > MAX_ATTACHMENT_BYTES) {
            skippedLarge++;
            continue;
          }
          this.store.addComposerAttachment(att);
          added++;
        }
        if (skippedLarge > 0) {
          this.store.showToast(I18n.text('部分文件超过 25MB 上限已跳过', 'Skipped file(s) over 25MB limit'), true);
        } else if (added > 0) {
          this.store.showToast(I18n.text(`已添加 ${added} 个文件`, `Added ${added} file(s)`));
        }
      }
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      this.store.addDiagnostic('warn', 'attach', `File picker: ${msg}`);
    } finally {
      if (!this.isDestroyed) {
        this.pickingBusy = false;
      }
    }
  }

  build() {
    Column({ space: 6 }) {
      // Reverted-message Editing Context Banner
      if (this.store.editingRevertedHint.length > 0) {
        Row({ space: 7 }) {
          SymbolGlyph($r('sys.symbol.arrow_counterclockwise'))
            .fontSize(12.5)
            .fontColor([ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)])
          Text(this.store.editingRevertedHint)
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(11)
            .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
            .padding(4)
            .onClick(() => {
              this.store.clearEditingRevertedHint();
            })
        }
        .width('100%')
        .padding({ left: 11, right: 8, top: 5, bottom: 5 })
        .borderRadius(12)
        .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))
        .border({ width: 0.6, color: ThemeTokens.accentBorderColor(this.store.isDark, this.store.settings.accent) })
      }

      // Live Voice Dictation Banner
      if (this.voiceListening) {
        Row({ space: 10 }) {
          Row({ space: 3 }) {
            ForEach([0, 1, 2, 3, 4], (idx: number) => {
              Column()
                .width(3)
                .height(this.voiceBarHeight(idx))
                .borderRadius(2)
                .backgroundColor(ThemeTokens.dangerText(this.store.isDark))
            }, (idx: number) => `vw_${idx}`)
          }
          .height(18)
          .alignItems(VerticalAlign.Center)

          Text(I18n.text('正在聆听，说完点击停止…', 'Listening… tap stop when done'))
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(ThemeTokens.dangerText(this.store.isDark))
            .layoutWeight(1)

          Text(I18n.text('取消', 'Cancel'))
            .fontSize(11.5)
            .fontWeight(600)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            .padding({ left: 9, right: 9, top: 4, bottom: 4 })
            .borderRadius(99)
            .backgroundColor(ThemeTokens.surfaceControlBg(this.store.isDark))
            .onClick(() => {
              this.cancelVoiceDictation();
            })
        }
        .width('100%')
        .padding({ left: 12, right: 10, top: 7, bottom: 7 })
        .borderRadius(14)
        .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
        .border({ width: 0.9, color: ThemeTokens.dangerText(this.store.isDark) })
      }

      // Left-anchored Liquid-Glass Attachment Popover (emerges directly above the left '+' trigger!)
      if (this.store.composerAttachmentMenuOpen) {
        Row() {
          Column({ space: 0 }) {
            Row({ space: 11 }) {
              Row() {
                SymbolGlyph($r('sys.symbol.picture'))
                  .fontSize(15.5)
                  .fontColor([ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)])
              }
              .width(32)
              .height(32)
              .borderRadius(10)
              .justifyContent(FlexAlign.Center)
              .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))

              Column({ space: 1 }) {
                Text(I18n.text('相册图片', 'Photos'))
                  .fontSize(13.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                Text(I18n.text('选择截图或照片', 'Images & screenshots'))
                  .fontSize(11)
                  .fontColor(ThemeTokens.textTertiary(this.store.isDark))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
            }
            .width('100%')
            .padding({ left: 10, right: 12, top: 9, bottom: 9 })
            .borderRadius({ topLeft: 18, topRight: 18 })
            .onClick(() => {
              this.pickImages();
            })

            Divider()
              .strokeWidth(0.5)
              .color(ThemeTokens.borderSubtle(this.store.isDark))
              .margin({ left: 52, right: 10 })

            Row({ space: 11 }) {
              Row() {
                SymbolGlyph($r('sys.symbol.doc_text'))
                  .fontSize(15.5)
                  .fontColor([ThemeTokens.textPrimary(this.store.isDark)])
              }
              .width(32)
              .height(32)
              .borderRadius(10)
              .justifyContent(FlexAlign.Center)
              .backgroundColor(this.chipSurfaceBg())

              Column({ space: 1 }) {
                Text(I18n.text('本地文件', 'Files'))
                  .fontSize(13.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                Text(I18n.text('代码、文档或日志', 'Code, docs or logs'))
                  .fontSize(11)
                  .fontColor(ThemeTokens.textTertiary(this.store.isDark))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
            }
            .width('100%')
            .padding({ left: 10, right: 12, top: 9, bottom: 9 })
            .borderRadius({ bottomLeft: 18, bottomRight: 18 })
            .onClick(() => {
              this.pickFiles();
            })
          }
          .width(206)
          .borderRadius(18)
          .attributeModifier(this.attachMenuGlassModifier)
          .transition(
            this.store.settings.reduceMotion
              ? TransitionEffect.IDENTITY
              : TransitionEffect.OPACITY
                  .combine(TransitionEffect.translate({ y: 10 }))
                  .combine(TransitionEffect.scale({ x: 0.94, y: 0.94, centerX: '12%', centerY: '100%' }))
                  .animation({ duration: 190, curve: Curve.FastOutSlowIn })
          )
        }
        .width('100%')
        .justifyContent(FlexAlign.Start)
        .padding({ left: 2 })
      }

      Column({ space: 6 }) {
        // Pending Attachments Preview Strip (strictly left-aligned via Scroll.align(Alignment.Start)!)
        if (this.store.composerAttachments.length > 0) {
          Scroll() {
            Row({ space: 8 }) {
              ForEach(this.store.composerAttachments, (att: ComposerAttachment) => {
                if (att.kind === 'image') {
                  Stack({ alignContent: Alignment.TopEnd }) {
                    Image(att.uri)
                      .width(62)
                      .height(62)
                      .borderRadius(12)
                      .objectFit(ImageFit.Cover)
                      .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
                      .border({ width: 0.6, color: ThemeTokens.borderColor(this.store.isDark) })
                      .onClick(() => {
                        this.store.openImageLightbox(att.uri);
                      })

                    Row() {
                      SymbolGlyph($r('sys.symbol.xmark'))
                        .fontSize(9.5)
                        .fontColor(['#FFFFFF'])
                    }
                    .width(19)
                    .height(19)
                    .borderRadius(99)
                    .justifyContent(FlexAlign.Center)
                    .backgroundColor('#B8000000')
                    .border({ width: 0.6, color: '#40FFFFFF' })
                    .margin(3)
                    .onClick(() => {
                      this.store.removeComposerAttachment(att.id);
                    })
                  }
                  .width(62)
                  .height(62)
                } else {
                  Row({ space: 8 }) {
                    Row() {
                      SymbolGlyph($r('sys.symbol.doc_text'))
                        .fontSize(14.5)
                        .fontColor([ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)])
                    }
                    .width(30)
                    .height(30)
                    .borderRadius(9)
                    .justifyContent(FlexAlign.Center)
                    .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))

                    Column({ space: 1.5 }) {
                      Text(att.name)
                        .fontSize(12)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .constraintSize({ maxWidth: 132 })
                      if (att.sizeBytes > 0) {
                        Text(this.formatBytes(att.sizeBytes))
                          .fontSize(10)
                          .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                      }
                    }
                    .alignItems(HorizontalAlign.Start)

                    Row() {
                      SymbolGlyph($r('sys.symbol.xmark'))
                        .fontSize(9.5)
                        .fontColor([ThemeTokens.textSecondary(this.store.isDark)])
                    }
                    .width(20)
                    .height(20)
                    .borderRadius(99)
                    .justifyContent(FlexAlign.Center)
                    .backgroundColor(this.chipSurfaceBg())
                    .onClick(() => {
                      this.store.removeComposerAttachment(att.id);
                    })
                  }
                  .height(48)
                  .alignItems(VerticalAlign.Center)
                  .padding({ left: 8, right: 8 })
                  .borderRadius(12)
                  .backgroundColor(this.chipSurfaceBg())
                  .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
                }
              }, (att: ComposerAttachment) => att.id)
            }
            .justifyContent(FlexAlign.Start)
            .alignItems(VerticalAlign.Center)
            .padding({ left: 2, right: 4, top: 2, bottom: 2 })
          }
          .align(Alignment.Start)
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')
        }

        // Prompt Editor (generous tap zone + explicit focus fallback; dual-slot epoch swap guarantees
        // 100% native TextArea + IME preview-text reset after send with zero controller collision)
        Column() {
          if (this.composerEpoch % 2 === 0) {
            TextArea({
              text: this.store.composerText,
              placeholder: this.composerPlaceholder(),
              controller: this.composerControllerA
            })
              .id('t3_composer_textarea_0')
              .width('100%')
              .constraintSize({ minHeight: 42, maxHeight: 124 })
              .fontSize(this.composerFontSize())
              .lineHeight(Math.round(this.composerFontSize() * 1.42 * 10) / 10)
              .fontColor(ThemeTokens.textPrimary(this.store.isDark))
              .placeholderColor(ThemeTokens.placeholderColor(this.store.isDark))
              .backgroundColor(Color.Transparent)
              .padding({ left: 4, right: 4, top: 6, bottom: 6 })
              .onFocus(() => {
                if (this.store.composerAttachmentMenuOpen) {
                  this.store.composerAttachmentMenuOpen = false;
                }
              })
              .onChange((val: string) => {
                this.handleComposerTextChange(val, 0);
              })
          } else {
            TextArea({
              text: this.store.composerText,
              placeholder: this.composerPlaceholder(),
              controller: this.composerControllerB
            })
              .id('t3_composer_textarea_1')
              .width('100%')
              .constraintSize({ minHeight: 42, maxHeight: 124 })
              .fontSize(this.composerFontSize())
              .lineHeight(Math.round(this.composerFontSize() * 1.42 * 10) / 10)
              .fontColor(ThemeTokens.textPrimary(this.store.isDark))
              .placeholderColor(ThemeTokens.placeholderColor(this.store.isDark))
              .backgroundColor(Color.Transparent)
              .padding({ left: 4, right: 4, top: 6, bottom: 6 })
              .onFocus(() => {
                if (this.store.composerAttachmentMenuOpen) {
                  this.store.composerAttachmentMenuOpen = false;
                }
              })
              .onChange((val: string) => {
                this.handleComposerTextChange(val, 1);
              })
          }
        }
        .width('100%')
        .onClick(() => {
          if (this.store.composerAttachmentMenuOpen) {
            this.store.composerAttachmentMenuOpen = false;
          }
          this.focusComposerInput();
        })

        // Bottom Controls Bar inside the pill
        Row({ space: 5 }) {
          // + Attachment Trigger Button (clean ghost button at rest, tinted when expanded)
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph(this.store.composerAttachmentMenuOpen ? $r('sys.symbol.xmark') : $r('sys.symbol.plus'))
              .fontSize(this.store.composerAttachmentMenuOpen ? 13 : 16)
              .fontColor([
                this.store.composerAttachmentMenuOpen
                  ? ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
                  : ThemeTokens.textSecondary(this.store.isDark)
              ])
          }
          .width(30)
          .height(30)
          .flexShrink(0)
          .backgroundColor(
            this.store.composerAttachmentMenuOpen
              ? ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent)
              : Color.Transparent
          )
          .onClick(() => {
            MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
              this.store.composerAttachmentMenuOpen = !this.store.composerAttachmentMenuOpen;
            });
          })

          // Contextual Pills Strip (left-aligned, zero-overflow safe so Mic & Send stay pinned on every screen size)
          Scroll() {
            Row({ space: 5 }) {
              // Model Selector Pill (single-line ellipsis protected against narrow screens)
              Row({ space: 4 }) {
                Text(this.shortModelName())
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .constraintSize({ maxWidth: this.insets.widthVp < 390 ? 108 : 136 })
                SymbolGlyph($r('sys.symbol.chevron_down'))
                  .fontSize(9.5)
                  .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
                  .flexShrink(0)
              }
              .height(30)
              .alignItems(VerticalAlign.Center)
              .padding({ left: 10, right: 8 })
              .borderRadius(999)
              .backgroundColor(this.chipSurfaceBg())
              .border({ width: 0.5, color: ThemeTokens.borderSubtle(this.store.isDark) })
              .onClick(() => {
                if (this.store.composerAttachmentMenuOpen) {
                  this.store.composerAttachmentMenuOpen = false;
                }
                this.store.showModelPickerSheet = true;
              })

              // Chat / Plan Mode Toggle Pill (properly vertically centered Row with clear semantic icon)
              Row({ space: 4 }) {
                SymbolGlyph(this.isPlanMode() ? $r('sys.symbol.list_bullet') : $r('sys.symbol.message'))
                  .fontSize(12)
                  .fontColor([
                    this.isPlanMode()
                      ? ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
                      : ThemeTokens.textTertiary(this.store.isDark)
                  ])
                Text(
                  this.isPlanMode()
                    ? I18n.text('规划', 'Plan')
                    : I18n.text('对话', 'Chat')
                )
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(
                    this.isPlanMode()
                      ? ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
                      : ThemeTokens.textSecondary(this.store.isDark)
                  )
                  .maxLines(1)
              }
              .height(30)
              .alignItems(VerticalAlign.Center)
              .padding({ left: 9, right: 10 })
              .borderRadius(999)
              .backgroundColor(
                this.isPlanMode()
                  ? ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent)
                  : this.chipSurfaceBg()
              )
              .border({
                width: this.isPlanMode() ? 0.7 : 0.5,
                color: this.isPlanMode()
                  ? ThemeTokens.accentBorderColor(this.store.isDark, this.store.settings.accent)
                  : ThemeTokens.borderSubtle(this.store.isDark)
              })
              .onClick(() => {
                const th = this.store.activeThread();
                if (th !== null) {
                  MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
                    const next = th.interactionMode === 'plan' ? 'default' : 'plan';
                    this.store.updateActiveModes(next, th.runtimeMode);
                  });
                }
              })

              // 4-Tier Permission Badge Pill (at-a-glance Supervised / Auto edits / Auto / Full visibility)
              Row({ space: 4 }) {
                SymbolGlyph(runtimeModeIcon(this.activeRuntimeMode()))
                  .fontSize(13.5)
                  .fontColor([this.permissionIconTint(this.activeRuntimeMode())])

                if (this.showPermissionLabel(this.activeRuntimeMode())) {
                  Text(runtimeModeShortLabel(this.activeRuntimeMode()))
                    .fontSize(11.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.permissionIconTint(this.activeRuntimeMode()))
                    .maxLines(1)
                }
              }
              .height(30)
              .constraintSize({ minWidth: 30 })
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .padding(
                this.showPermissionLabel(this.activeRuntimeMode())
                  ? { left: 8.5, right: 9.5 }
                  : { left: 8.25, right: 8.25 }
              )
              .borderRadius(999)
              .backgroundColor(this.permissionPillBg(this.activeRuntimeMode()))
              .border({
                width: this.activeRuntimeMode() === 'full-access' ? 0.5 : 0.7,
                color: this.permissionPillBorder(this.activeRuntimeMode())
              })
              .onClick(() => {
                if (this.store.composerAttachmentMenuOpen) {
                  this.store.composerAttachmentMenuOpen = false;
                }
                this.store.showModelPickerSheet = true;
              })

              // Queue Pill if present (properly vertically centered Row)
              if (this.store.currentQueue.length > 0) {
                Row({ space: 4 }) {
                  Column()
                    .width(5)
                    .height(5)
                    .borderRadius(99)
                    .backgroundColor(ThemeTokens.warningText(this.store.isDark))
                  Text(I18n.text(`队列 ${this.store.currentQueue.length}`, `${this.store.currentQueue.length} queued`))
                    .fontSize(11.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(ThemeTokens.warningText(this.store.isDark))
                    .maxLines(1)
                }
                .height(30)
                .alignItems(VerticalAlign.Center)
                .padding({ left: 9, right: 9 })
                .borderRadius(999)
                .backgroundColor(ThemeTokens.warningBg(this.store.isDark))
                .border({ width: 0.6, color: ThemeTokens.warningBorder(this.store.isDark) })
                .onClick(() => {
                  if (this.store.composerAttachmentMenuOpen) {
                    this.store.composerAttachmentMenuOpen = false;
                  }
                  this.store.showQueueSheet = true;
                })
              }
            }
            .alignItems(VerticalAlign.Center)
          }
          .align(Alignment.Start)
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.None)
          .layoutWeight(1)

          // Native HarmonyOS CoreSpeechKit Voice Input Button (clean ghost button at rest, active red stop square while listening)
          Button({ type: ButtonType.Circle }) {
            if (this.voiceListening) {
              Column()
                .width(9)
                .height(9)
                .borderRadius(2)
                .backgroundColor('#FFFFFF')
            } else {
              SymbolGlyph($r('sys.symbol.mic'))
                .fontSize(15)
                .fontColor([ThemeTokens.textSecondary(this.store.isDark)])
            }
          }
          .width(30)
          .height(30)
          .flexShrink(0)
          .backgroundColor(
            this.voiceListening
              ? ThemeTokens.dangerText(this.store.isDark)
              : Color.Transparent
          )
          .onClick(() => {
            this.toggleVoiceDictation();
          })

          // Prominent Monochrome Send / Stop Circle (crisp rounded stop square instead of pause bars!)
          if (this.isWorking() && !this.canSend()) {
            Button({ type: ButtonType.Circle }) {
              Column()
                .width(10)
                .height(10)
                .borderRadius(2.5)
                .backgroundColor(ThemeTokens.prominentActionFg(this.store.isDark))
            }
            .width(32)
            .height(32)
            .flexShrink(0)
            .backgroundColor(ThemeTokens.prominentActionBg(this.store.isDark))
            .onClick(() => {
              // Guard against accidental second tap hitting the Stop square right after Send
              if (Date.now() - this.lastSendClickMs < 550) {
                return;
              }
              this.store.interruptActiveThread();
            })
          } else {
            Button({ type: ButtonType.Circle }) {
              SymbolGlyph($r('sys.symbol.arrow_up'))
                .fontSize(15.5)
                .fontColor([
                  this.canSend()
                    ? ThemeTokens.prominentActionFg(this.store.isDark)
                    : ThemeTokens.textTertiary(this.store.isDark)
                ])
            }
            .width(32)
            .height(32)
            .flexShrink(0)
            .backgroundColor(
              this.canSend()
                ? ThemeTokens.prominentActionBg(this.store.isDark)
                : this.chipSurfaceBg()
            )
            .enabled(this.canSend())
            .onClick(() => {
              this.handleSendClick();
            })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ left: 1, right: 1 })
      }
      .width('100%')
      .padding({ left: 11, right: 11, top: 9, bottom: 8 })
      .borderRadius(24)
      .attributeModifier(this.composerGlassModifier)
    }
    .width('100%')
    .padding({
      left: 10,
      right: 10,
      top: 4,
      bottom: this.insets.keyboardHeightVp > 0 ? 6 : Math.max(8, this.insets.navBarVp + 2)
    })
    .backgroundColor(this.floatingGlass ? Color.Transparent : ThemeTokens.screenBg(this.store.isDark))
  }
}
