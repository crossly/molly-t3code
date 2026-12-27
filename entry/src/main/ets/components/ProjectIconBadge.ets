import { ProjectInfo, ThreadStatus } from '../model/T3Models';
import { ThemeTokens } from '../common/ThemeTokens';
import { T3AppStore } from '../store/T3AppStore';

const MONOGRAM_BG_LIGHT: string[] = [
  '#E0ECFF', '#DCFCE7', '#FEF3C7', '#FCE7F3',
  '#EDE9FE', '#CFFAFE', '#FFEDD5', '#E0E7FF'
];

const MONOGRAM_FG_LIGHT: string[] = [
  '#1D4ED8', '#15803D', '#B45309', '#BE185D',
  '#6D28D9', '#0E7490', '#C2410C', '#4338CA'
];

const MONOGRAM_BG_DARK: string[] = [
  '#1E3A5F', '#143B28', '#422B0D', '#4A1936',
  '#2E1F54', '#123A46', '#452211', '#22285C'
];

const MONOGRAM_FG_DARK: string[] = [
  '#93C5FD', '#86EFAC', '#FCD34D', '#F9A8D4',
  '#C4B5FD', '#67E8F9', '#FDBA74', '#A5B4FC'
];

function isCjkChar(ch: string): boolean {
  const code = ch.charCodeAt(0);
  return (code >= 0x3040 && code <= 0x30ff) ||
    (code >= 0x3400 && code <= 0x4dbf) ||
    (code >= 0x4e00 && code <= 0x9fff) ||
    (code >= 0xac00 && code <= 0xd7af);
}

function isAlnumChar(ch: string): boolean {
  return (ch >= '0' && ch <= '9') || ch.toLowerCase() !== ch.toUpperCase();
}

function computeInitials(name: string): string {
  const spaced = name.trim().replace(/([a-z])([A-Z])/g, '$1 $2');
  const rawParts = spaced.split(/[\s\-_.\/\\:·,;|+&()\[\]{}]+/);
  const words: string[] = [];
  for (let i = 0; i < rawParts.length; i++) {
    if (rawParts[i].length > 0) {
      words.push(rawParts[i]);
    }
  }
  if (words.length === 0) {
    return '?';
  }
  const lead = words[0].charAt(0);
  if (isCjkChar(lead) || !isAlnumChar(lead)) {
    return lead;
  }
  if (words.length >= 2) {
    const second = words[1].charAt(0);
    if (isAlnumChar(second) && !isCjkChar(second)) {
      return `${lead}${second}`.toUpperCase();
    }
  }
  if (words[0].length > 1) {
    const next = words[0].charAt(1);
    if (isAlnumChar(next) && !isCjkChar(next)) {
      return `${lead}${next}`.toUpperCase();
    }
  }
  return lead.toUpperCase();
}

function toneIndexFor(key: string, explicitColor: string): number {
  const c = explicitColor.trim().toLowerCase();
  if (c === 'blue' || c === 'sky') return 0;
  if (c === 'green' || c === 'emerald' || c === 'lime') return 1;
  if (c === 'amber' || c === 'yellow') return 2;
  if (c === 'pink' || c === 'rose' || c === 'red' || c === 'fuchsia') return 3;
  if (c === 'purple' || c === 'violet') return 4;
  if (c === 'cyan' || c === 'teal') return 5;
  if (c === 'orange') return 6;
  if (c === 'indigo') return 7;
  let hash = 0x811c9dc5;
  for (let i = 0; i < key.length; i++) {
    hash ^= key.charCodeAt(i);
    hash = Math.imul(hash, 0x01000193) >>> 0;
  }
  return (hash >>> 0) % 8;
}

/**
 * Crisp HarmonyOS Project Icon Badge for Thread Rows:
 * - Renders server-provided `project-favicon` when available (cached via assets.createUrl)
 * - Else renders server-configured project emoji or custom monogram
 * - Else renders deterministic 2-letter / CJK colored monogram (`TH`, `MB`, `HN`)
 * - Optional mini live status badge overlay for `working` / `attention` / `error`
 */
@ComponentV2
export struct ProjectIconBadge {
  @Param store: T3AppStore = T3AppStore.instance();
  @Param projectId: string = '';
  @Param projectName: string = '';
  @Param status: ThreadStatus = 'idle';
  @Param boxSize: number = 32;

  @Local faviconUrl: string = '';
  @Local faviconFailed: boolean = false;
  private resolvedKey: string = '';
  private isDestroyed: boolean = false;

  aboutToAppear(): void {
    this.isDestroyed = false;
    this.resolveFavicon();
  }

  aboutToDisappear(): void {
    this.isDestroyed = true;
    this.resolvedKey = '';
  }

  @Monitor('projectId', 'store.connectionEpoch')
  onProjectOrConnChanged(): void {
    if (this.isDestroyed) {
      return;
    }
    this.resolveFavicon();
  }

  private project(): ProjectInfo | null {
    return this.store.findProjectById(this.projectId);
  }

  private resolveFavicon(): void {
    const p = this.project();
    if (p === null || p.path.length === 0) {
      this.faviconUrl = '';
      return;
    }
    const key = `${p.id}|${p.path}|${p.faviconPath}|${this.store.connectionEpoch}`;
    if (key === this.resolvedKey && this.faviconUrl.length > 0) {
      return;
    }
    this.resolvedKey = key;
    this.faviconFailed = false;
    this.store.resolveProjectFaviconUrl(p.path, p.faviconPath).then((url: string) => {
      if (!this.isDestroyed && this.resolvedKey === key && url.length > 0) {
        this.faviconUrl = url;
      }
    }).catch(() => {});
  }

  private tone(): number {
    const p = this.project();
    return toneIndexFor(this.projectId.length > 0 ? this.projectId : this.projectName, p?.iconColor ?? '');
  }

  private bgColor(): string {
    const idx = this.tone();
    return this.store.isDark ? MONOGRAM_BG_DARK[idx] : MONOGRAM_BG_LIGHT[idx];
  }

  private fgColor(): string {
    const idx = this.tone();
    return this.store.isDark ? MONOGRAM_FG_DARK[idx] : MONOGRAM_FG_LIGHT[idx];
  }

  private badgeGlyphText(): string {
    const p = this.project();
    if (p !== null) {
      if (p.iconKind === 'emoji' && p.iconEmoji.length > 0) {
        return p.iconEmoji;
      }
      if (p.iconKind === 'monogram' && p.iconText.length > 0) {
        return p.iconText.substring(0, 2).toUpperCase();
      }
    }
    return computeInitials(this.projectName || p?.name || '?');
  }

  private isEmoji(): boolean {
    const p = this.project();
    return p !== null && p.iconKind === 'emoji' && p.iconEmoji.length > 0;
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Row() {
        if (this.faviconUrl.length > 0 && !this.faviconFailed) {
          Image(this.faviconUrl)
            .width(this.boxSize - 6)
            .height(this.boxSize - 6)
            .borderRadius(6)
            .objectFit(ImageFit.Contain)
            .onError(() => {
              this.faviconFailed = true;
              this.store.markProjectFaviconFailed(this.faviconUrl);
            })
        } else {
          Text(this.badgeGlyphText())
            .fontSize(this.isEmoji() ? Math.round(this.boxSize * 0.54) : Math.round(this.boxSize * 0.38))
            .fontWeight(FontWeight.Bold)
            .fontColor(this.fgColor())
            .maxLines(1)
        }
      }
      .width(this.boxSize)
      .height(this.boxSize)
      .borderRadius(10)
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .backgroundColor(
        this.faviconUrl.length > 0 && !this.faviconFailed
          ? ThemeTokens.groupedCardBg(this.store.isDark)
          : this.bgColor()
      )
      .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })

      // Mini live status overlay badge
      if (this.status === 'working') {
        Row() {
          LoadingProgress()
            .width(10)
            .height(10)
            .color('#FFFFFF')
        }
        .width(14)
        .height(14)
        .borderRadius(99)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
        .border({ width: 1.5, color: ThemeTokens.screenBg(this.store.isDark) })
        .margin({ right: -2, bottom: -2 })
      } else if (this.status === 'attention' || this.status === 'error') {
        Row()
          .width(10)
          .height(10)
          .borderRadius(99)
          .backgroundColor(
            this.status === 'error'
              ? ThemeTokens.dangerText(this.store.isDark)
              : ThemeTokens.warningText(this.store.isDark)
          )
          .border({ width: 1.5, color: ThemeTokens.screenBg(this.store.isDark) })
          .margin({ right: -1, bottom: -1 })
      }
    }
    .width(this.boxSize)
    .height(this.boxSize)
  }
}
