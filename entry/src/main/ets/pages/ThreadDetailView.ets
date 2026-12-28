import { I18n } from '../common/I18n';
import { MotionTokens } from '../common/MotionTokens';
import { ThemeTokens } from '../common/ThemeTokens';
import { ThreadMessageItem } from '../model/T3Models';
import { T3AppStore } from '../store/T3AppStore';
import { BackgroundTasksDock } from '../components/BackgroundTasksDock';
import { PendingRequestDock } from '../components/PendingRequestDock';
import { ThreadComposer } from '../components/ThreadComposer';
import { TimelineItemView } from '../components/TimelineCards';
import { WindowInsets } from '../components/WindowInsets';

/**
 * Editorial T3 Code Thread Screen with True Virtualization & Multi-Device Responsive Reading Column:
 * - ArkUI V2 `Repeat(...).virtualScroll(...)` lazy timeline (O(1) mount & zero jank on 200+ message threads)
 * - Opens directly at the latest message (`initialIndex` + post-layout bottom edge alignment)
 * - Incremental sync guidance pill (`↓ N 条新消息 · 查看最新`) when scrolled up reading history
 * - Instant zero-lag jump-to-bottom for long distances (smooth glide only when nearby)
 * - Full HarmonyOS 90-degree Foldable Hover Tabletop Split support
 */
@ComponentV2
export struct ThreadDetailView {
  @Param store: T3AppStore = T3AppStore.instance();
  @Param insets: WindowInsets = WindowInsets.connect();
  @Param showBackButton: boolean = false;
  @Param isActive: boolean = true;
  @Event onBack: () => void = () => {};

  @Local showScrollToBottom: boolean = false;
  @Local unreadNewCount: number = 0;
  @Local hasNewStreamBelow: boolean = false;
  @Local floatingDockHeightVp: number = 128;
  private lastFloatingDockHeightVp: number = 128;

  private listScroller: Scroller = new Scroller();
  private isDestroyed: boolean = false;
  private needsSnapOnResume: boolean = false;
  private pinnedToBottom: boolean = true;
  private needsInitialBottomSnap: boolean = true;
  private isProgrammaticBottomSnap: boolean = false;
  private visibleEndIndex: number = 0;
  private lastThreadId: string = '';
  private lastObservedCount: number = 0;
  private lastObservedStreamRev: number = 0;
  private lastObservedWindowVersion: number = 0;
  private lastTailId: string = '';
  private lastTailTextLen: number = 0;
  private lastKeyboardHeightVp: number = 0;
  private localScrollingActive: boolean = false;
  private lastScrollKeepAliveMs: number = 0;
  private snapTimer1: number = -1;
  private snapTimer2: number = -1;
  private snapReleaseTimer: number = -1;

  aboutToAppear(): void {
    this.isDestroyed = false;
    const estimatedDockH = Math.round(103 + Math.max(8, this.insets.navBarVp + 2));
    this.floatingDockHeightVp = estimatedDockH;
    this.lastFloatingDockHeightVp = estimatedDockH;
    this.syncInitialBaseline();
  }

  aboutToDisappear(): void {
    this.isDestroyed = true;
    this.releaseScrollFreeze();
    this.clearBottomSnapTimers();
  }

  private hasEarlierBanner(): boolean {
    return this.store.hiddenMessageCount > 0 || this.store.hasMoreRemoteHistory;
  }

  private listTotalCount(): number {
    return this.store.currentMessages.length + (this.hasEarlierBanner() ? 1 : 0);
  }

  private lastListIndex(): number {
    return Math.max(0, this.listTotalCount() - 1);
  }

  private markScrollFreezeActive(): void {
    const now = Date.now();
    if (!this.localScrollingActive || (now - this.lastScrollKeepAliveMs) >= 220) {
      this.localScrollingActive = true;
      this.lastScrollKeepAliveMs = now;
      this.store.setTimelineScrolling(true);
    }
  }

  private releaseScrollFreeze(): void {
    if (this.localScrollingActive) {
      this.localScrollingActive = false;
      this.lastScrollKeepAliveMs = 0;
      this.store.setTimelineScrolling(false);
    }
  }

  private clearBottomSnapTimers(): void {
    if (this.snapTimer1 !== -1) {
      clearTimeout(this.snapTimer1);
      this.snapTimer1 = -1;
    }
    if (this.snapTimer2 !== -1) {
      clearTimeout(this.snapTimer2);
      this.snapTimer2 = -1;
    }
    if (this.snapReleaseTimer !== -1) {
      clearTimeout(this.snapReleaseTimer);
      this.snapReleaseTimer = -1;
    }
  }

  private resolveContentTail(msgs: ThreadMessageItem[]): ThreadMessageItem | null {
    for (let i = msgs.length - 1; i >= 0; i--) {
      if (msgs[i].kind !== 'run_duration' && msgs[i].kind !== 'compaction') {
        return msgs[i];
      }
    }
    return msgs.length > 0 ? msgs[msgs.length - 1] : null;
  }

  private syncInitialBaseline(): void {
    const msgs = this.store.currentMessages;
    const count = msgs.length;
    const tail = this.resolveContentTail(msgs);
    this.lastThreadId = this.store.selectedThreadId;
    this.lastObservedCount = count;
    this.lastObservedStreamRev = this.store.streamRevision;
    this.lastObservedWindowVersion = this.store.timelineWindowVersion;
    this.lastTailId = tail !== null ? tail.id : '';
    this.lastTailTextLen = tail !== null ? tail.text.length : 0;
    this.lastKeyboardHeightVp = this.insets.keyboardHeightVp;
    this.pinnedToBottom = true;
    this.showScrollToBottom = false;
    this.unreadNewCount = 0;
    this.hasNewStreamBelow = false;
    this.visibleEndIndex = this.lastListIndex();
    if (count > 0) {
      this.needsInitialBottomSnap = false;
      this.scheduleBottomSnap(true);
    } else {
      this.needsInitialBottomSnap = true;
    }
  }

  @Monitor('floatingDockHeightVp')
  onFloatingDockHeightChanged(): void {
    if (this.isDestroyed) {
      return;
    }
    const prev = this.lastFloatingDockHeightVp;
    const next = this.floatingDockHeightVp;
    this.lastFloatingDockHeightVp = next;
    // When composer grows (initial real measure, PendingRequestDock, multiline draft, attachment bar),
    // ArkUI List expands contentEndOffset without moving scrollOffset; re-snap cleanly if pinned at bottom.
    if (next > prev && this.isActive && this.pinnedToBottom && !this.localScrollingActive && this.store.currentMessages.length > 0) {
      this.scheduleStreamingBottomNudge();
    }
  }

  @Monitor('isActive')
  onActiveChanged(): void {
    if (this.isDestroyed) {
      return;
    }
    if (!this.isActive) {
      this.releaseScrollFreeze();
      this.clearBottomSnapTimers();
      this.isProgrammaticBottomSnap = false;
      return;
    }
    // Just became visible again:
    // - Same thread with unchanged window -> ZERO scroll/layout work (already at exact previous scroll pixel!)
    // - Switched to a different thread or compacted an oversized history window while hidden -> single crisp bottom snap!
    if (this.needsSnapOnResume || this.store.currentMessages.length !== this.lastObservedCount) {
      this.needsSnapOnResume = false;
      const msgs = this.store.currentMessages;
      const count = msgs.length;
      const tail = this.resolveContentTail(msgs);
      this.lastObservedCount = count;
      this.lastObservedStreamRev = this.store.streamRevision;
      this.lastObservedWindowVersion = this.store.timelineWindowVersion;
      this.lastTailId = tail !== null ? tail.id : '';
      this.lastTailTextLen = tail !== null ? tail.text.length : 0;
      if (count > 0) {
        this.scheduleBottomSnap(true);
      }
    }
  }

  @Monitor('store.selectedThreadId', 'store.currentMessages.length', 'store.streamRevision', 'insets.keyboardHeightVp')
  onMessagesChanged(): void {
    if (this.isDestroyed) {
      return;
    }
    const tid = this.store.selectedThreadId;
    const msgs = this.store.currentMessages;
    const count = msgs.length;
    const tail = this.resolveContentTail(msgs);
    const tailId = tail !== null ? tail.id : '';
    const tailTextLen = tail !== null ? tail.text.length : 0;
    const rev = this.store.streamRevision;

    // 1) Switched to a different thread (e.g. tablet/foldable split view or entering subagent)
    if (tid !== this.lastThreadId) {
      this.releaseScrollFreeze();
      this.clearBottomSnapTimers();
      this.lastThreadId = tid;
      this.lastObservedCount = count;
      this.lastObservedStreamRev = rev;
      this.lastObservedWindowVersion = this.store.timelineWindowVersion;
      this.lastTailId = tailId;
      this.lastTailTextLen = tailTextLen;
      this.pinnedToBottom = true;
      this.showScrollToBottom = false;
      this.unreadNewCount = 0;
      this.hasNewStreamBelow = false;
      this.visibleEndIndex = this.lastListIndex();
      if (count > 0) {
        this.needsInitialBottomSnap = false;
        if (this.isActive) {
          this.scheduleBottomSnap(true);
        } else {
          this.needsSnapOnResume = true;
        }
      } else {
        this.needsInitialBottomSnap = true;
      }
      return;
    }

    if (!this.isActive) {
      return;
    }

    // 2) First hydration after opening an uncached thread (0 -> N messages)
    if (this.needsInitialBottomSnap && count > 0) {
      this.lastObservedCount = count;
      this.lastObservedStreamRev = rev;
      this.lastObservedWindowVersion = this.store.timelineWindowVersion;
      this.lastTailId = tailId;
      this.lastTailTextLen = tailTextLen;
      this.needsInitialBottomSnap = false;
      this.pinnedToBottom = true;
      this.showScrollToBottom = false;
      this.unreadNewCount = 0;
      this.hasNewStreamBelow = false;
      this.visibleEndIndex = this.lastListIndex();
      this.scheduleBottomSnap(true);
      return;
    }

    // 2.5) User manually expanded earlier turns -> NEVER treat prepended older history as new bottom messages!
    if (this.store.timelineWindowVersion !== this.lastObservedWindowVersion) {
      this.lastObservedWindowVersion = this.store.timelineWindowVersion;
      this.lastObservedCount = count;
      this.lastObservedStreamRev = rev;
      this.lastTailId = tailId;
      this.lastTailTextLen = tailTextLen;
      return;
    }

    // 3) Same thread, already hydrated -> check for incremental messages or streaming deltas
    const addedMessages = count > this.lastObservedCount ? (count - this.lastObservedCount) : 0;
    const tailChanged = (tailId !== this.lastTailId) || (tailTextLen > this.lastTailTextLen);
    const hasIncrementalUpdate = addedMessages > 0 || (rev !== this.lastObservedStreamRev && tailChanged);

    this.lastObservedCount = count;
    this.lastObservedStreamRev = rev;
    this.lastTailId = tailId;
    this.lastTailTextLen = tailTextLen;

    if (hasIncrementalUpdate && count > 0) {
      if (this.pinnedToBottom && this.store.settings.autoScrollStream) {
        if (addedMessages > 0) {
          this.scheduleBottomSnap(false);
        } else {
          // Lightweight single edge-align for in-place text streaming (no timer churn!)
          this.scheduleStreamingBottomNudge();
        }
      } else if (!this.pinnedToBottom) {
        // User is reading earlier history -> NEVER yank their scroll position; guide via floating pill!
        if (addedMessages > 0) {
          this.unreadNewCount += addedMessages;
        }
        this.hasNewStreamBelow = true;
        this.showScrollToBottom = true;
      }
    }

    // 4) Soft keyboard opened while pinned to bottom -> keep latest reply visible above composer
    if (this.insets.keyboardHeightVp !== this.lastKeyboardHeightVp) {
      const kbOpened = this.insets.keyboardHeightVp > this.lastKeyboardHeightVp;
      this.lastKeyboardHeightVp = this.insets.keyboardHeightVp;
      if (kbOpened && this.pinnedToBottom && count > 0) {
        this.scheduleBottomSnap(false);
      }
    }
  }

  /**
   * Ultra-lightweight bottom edge follow for live streaming text chunks (zero double-snap churn).
   */
  private scheduleStreamingBottomNudge(): void {
    if (this.isDestroyed || !this.pinnedToBottom || this.localScrollingActive) {
      return;
    }
    if (this.snapTimer1 !== -1) {
      return;
    }
    this.isProgrammaticBottomSnap = true;
    this.snapTimer1 = setTimeout(() => {
      this.snapTimer1 = -1;
      if (!this.isDestroyed && this.isActive && this.pinnedToBottom && !this.localScrollingActive) {
        try {
          this.listScroller.scrollEdge(Edge.Bottom);
        } catch (_e) {}
      }
      this.isProgrammaticBottomSnap = false;
    }, 16);
  }

  /**
   * Aligns the list to the very bottom of the latest message without laying out intermediate items.
   * Uses a two-stage tick (index snap -> bottom-edge settle) so tall final Markdown blocks always land flush.
   */
  private scheduleBottomSnap(isInitial: boolean): void {
    if (this.isDestroyed) {
      return;
    }
    const count = this.store.currentMessages.length;
    if (count <= 0) {
      return;
    }
    this.clearBottomSnapTimers();
    this.isProgrammaticBottomSnap = true;
    this.pinnedToBottom = true;
    this.showScrollToBottom = false;
    this.unreadNewCount = 0;
    this.hasNewStreamBelow = false;

    const snapOnce = (): void => {
      if (this.isDestroyed) {
        return;
      }
      const curCount = this.store.currentMessages.length;
      if (curCount <= 0 || !this.pinnedToBottom) {
        return;
      }
      try {
        this.listScroller.scrollToIndex(this.lastListIndex(), false, ScrollAlign.END);
      } catch (_e) {}
    };

    const alignEdge = (): void => {
      if (this.isDestroyed) {
        return;
      }
      const curCount = this.store.currentMessages.length;
      if (curCount <= 0 || !this.pinnedToBottom) {
        return;
      }
      try {
        this.listScroller.scrollEdge(Edge.Bottom);
      } catch (_e) {}
    };

    // Immediate snap + single post-frame settle (eliminates redundant triple layout passes!)
    snapOnce();

    this.snapTimer1 = setTimeout(() => {
      this.snapTimer1 = -1;
      if (this.isDestroyed || !this.isActive) {
        return;
      }
      snapOnce();
      alignEdge();
    }, 16);

    if (isInitial) {
      this.snapTimer2 = setTimeout(() => {
        this.snapTimer2 = -1;
        if (this.isDestroyed || !this.isActive) {
          return;
        }
        alignEdge();
      }, 64);
    }

    this.snapReleaseTimer = setTimeout(() => {
      this.snapReleaseTimer = -1;
      if (this.isDestroyed) {
        return;
      }
      this.isProgrammaticBottomSnap = false;
    }, isInitial ? 120 : 60);
  }

  private anchorScrollAfterEarlierPrepend(added: number): void {
    const msgs = this.store.currentMessages;
    const count = msgs.length;
    const tail = this.resolveContentTail(msgs);
    this.lastObservedCount = count;
    this.lastObservedWindowVersion = this.store.timelineWindowVersion;
    this.lastTailId = tail !== null ? tail.id : '';
    this.lastTailTextLen = tail !== null ? tail.text.length : 0;

    // Anchor at the exact item that was previously index 0 of currentMessages
    const anchorListIndex = added + (this.hasEarlierBanner() ? 1 : 0);
    const anchorNow = (): void => {
      if (this.isDestroyed) {
        return;
      }
      try {
        this.listScroller.scrollToIndex(anchorListIndex, false, ScrollAlign.START);
      } catch (_e) {}
    };
    anchorNow();
    this.snapTimer1 = setTimeout(() => {
      this.snapTimer1 = -1;
      anchorNow();
    }, 16);
    this.snapReleaseTimer = setTimeout(() => {
      this.snapReleaseTimer = -1;
      if (!this.isDestroyed) {
        this.isProgrammaticBottomSnap = false;
      }
    }, 120);
  }

  /**
   * Expands earlier conversation turns from local RAM cache (0ms, zero network)
   * or fetches older turns from the host on demand when viewing a bounded snapshot,
   * anchoring the viewport at the exact previously top-visible message so the list never jumps!
   */
  private handleLoadEarlier(loadAll: boolean): void {
    if (this.isDestroyed) {
      return;
    }
    this.releaseScrollFreeze();
    this.clearBottomSnapTimers();
    this.isProgrammaticBottomSnap = true;
    this.pinnedToBottom = false;

    if (this.store.hiddenMessageCount === 0 && this.store.hasMoreRemoteHistory) {
      this.store.loadMoreRemoteHistory().then((addedRemote: number) => {
        if (this.isDestroyed) {
          return;
        }
        if (addedRemote > 0) {
          this.anchorScrollAfterEarlierPrepend(addedRemote);
        } else {
          this.isProgrammaticBottomSnap = false;
        }
      }).catch((_e: Error) => {
        this.isProgrammaticBottomSnap = false;
      });
      return;
    }

    const added = loadAll ? this.store.loadAllEarlierTurns() : this.store.loadEarlierTurns(5);
    if (added <= 0) {
      this.isProgrammaticBottomSnap = false;
      return;
    }
    this.anchorScrollAfterEarlierPrepend(added);
  }

  /**
   * User-initiated jump to latest:
   * - Long distance (> 6 items): O(1) instant jump + bottom edge settle (ZERO lag / ZERO intermediate layout!)
   * - Short distance (<= 6 items): smooth glide (respecting reduceMotion)
   */
  private jumpToBottomFromUser(): void {
    const count = this.store.currentMessages.length;
    if (count <= 0) {
      return;
    }
    this.releaseScrollFreeze();
    // If user previously expanded a deep history window (>80 items), compact back to crisp 40-item tail
    // right as they jump back to latest — 0ms instant snap & immediate memory reclamation!
    if (count > 80) {
      this.store.compactTimelineWindowToTail();
    }
    const lastIdx = this.lastListIndex();
    const distance = lastIdx - this.visibleEndIndex;
    this.pinnedToBottom = true;
    this.showScrollToBottom = false;
    this.unreadNewCount = 0;
    this.hasNewStreamBelow = false;

    if (distance > 6 || this.store.settings.reduceMotion) {
      this.scheduleBottomSnap(false);
    } else {
      this.clearBottomSnapTimers();
      this.isProgrammaticBottomSnap = true;
      try {
        this.listScroller.scrollToIndex(lastIdx, true, ScrollAlign.END);
      } catch (_e) {}
      this.snapTimer1 = setTimeout(() => {
        this.snapTimer1 = -1;
        if (!this.isDestroyed && this.pinnedToBottom) {
          try {
            this.listScroller.scrollEdge(Edge.Bottom);
          } catch (_e) {}
        }
      }, 180);
      this.snapReleaseTimer = setTimeout(() => {
        this.snapReleaseTimer = -1;
        if (!this.isDestroyed) {
          this.isProgrammaticBottomSnap = false;
        }
      }, 260);
    }
  }

  private readingMaxWidthVp(): number {
    return this.insets.widthVp >= 960 ? 940 : 840;
  }

  private hasRunningSubagent(): boolean {
    const subs = this.store.currentThreadSubagents;
    for (let i = 0; i < subs.length; i++) {
      if (subs[i].status === 'running') {
        return true;
      }
    }
    return false;
  }

  private dismissComposerAttachmentMenuIfOpen(): void {
    if (this.store.composerAttachmentMenuOpen) {
      MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
        this.store.composerAttachmentMenuOpen = false;
      });
    }
  }

  @Builder
  private archivedThreadBanner() {
    if (this.store.activeThread()?.archived === true) {
      Row({ space: 8 }) {
        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.archivebox'))
            .fontSize(12.5)
            .fontColor([ThemeTokens.warningText(this.store.isDark)])
          Text(I18n.text('已归档', 'Archived'))
            .fontSize(11.5)
            .fontWeight(600)
            .fontColor(ThemeTokens.warningText(this.store.isDark))
          Text(I18n.text('· 恢复后将回到主会话列表', '· Restore to return to active list'))
            .fontSize(11.5)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .layoutWeight(1)
        .alignItems(VerticalAlign.Center)

        Text(I18n.text('恢复会话', 'Restore'))
          .fontSize(11.5)
          .fontWeight(600)
          .fontColor(ThemeTokens.warningSolidFg(this.store.isDark))
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .borderRadius(99)
          .backgroundColor(ThemeTokens.warningSolidBg(this.store.isDark))
          .flexShrink(0)
          .onClick(() => {
            const th = this.store.activeThread();
            if (th !== null) {
              this.store.toggleArchiveThread(th.id);
            }
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
      .backgroundColor(ThemeTokens.warningBg(this.store.isDark))
      .border({ width: { bottom: 0.5 }, color: ThemeTokens.warningBorder(this.store.isDark) })
    }
  }

  @Builder
  private subagentParentBanner() {
    if (this.store.isViewingSubagent()) {
      Row({ space: 6 }) {
        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(12.5)
            .fontColor([ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)])
          Text(I18n.text('返回主会话', 'Parent'))
            .fontSize(11.5)
            .fontWeight(600)
            .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
          if (this.store.activeSubagentParentTitle.length > 0) {
            Text(`· ${this.store.activeSubagentParentTitle}`)
              .fontSize(11.5)
              .fontColor(ThemeTokens.textSecondary(this.store.isDark))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
        }
        .layoutWeight(1)
        .onClick(() => {
          this.store.returnToParentThread();
        })

        if (this.store.currentThreadSubagents.length > 1) {
          Row({ space: 3 }) {
            Text(I18n.text(`子代理 ${this.store.currentThreadSubagents.length}`, `Agents ${this.store.currentThreadSubagents.length}`))
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(ThemeTokens.textPrimary(this.store.isDark))
            SymbolGlyph($r('sys.symbol.chevron_down'))
              .fontSize(10)
              .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
          }
          .height(24)
          .padding({ left: 8, right: 7 })
          .borderRadius(99)
          .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
          .onClick(() => {
            this.store.showSubagentsSheet = true;
          })
        }
      }
      .width('100%')
      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
      .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))
      .border({ width: { bottom: 0.5 }, color: ThemeTokens.borderSubtle(this.store.isDark) })
    }
  }

  @Builder
  private threadHeader() {
    Row({ space: 6 }) {
      if (this.showBackButton || this.store.isViewingSubagent()) {
        Row() {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(18)
            .fontColor([ThemeTokens.textPrimary(this.store.isDark)])
        }
        .width(30)
        .height(30)
        .justifyContent(FlexAlign.Center)
        .borderRadius(99)
        .onClick(() => {
          // P0-3 fix: fall back to onBack() if thread has no resolvable parent
          if (!this.store.isViewingSubagent() || !this.store.returnToParentThread()) {
            this.onBack();
          }
        })
      }

      Column({ space: 1 }) {
        Text(this.store.activeThread()?.title ?? I18n.text('未选择会话', 'Select a thread'))
          .fontSize(14.5)
          .fontWeight(600)
          .fontColor(ThemeTokens.textPrimary(this.store.isDark))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Row({ space: 4 }) {
          Text(this.store.activeThread()?.projectName ?? '')
            .fontSize(11.5)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            .maxLines(1)
          Text('·')
            .fontSize(11.5)
            .fontColor(ThemeTokens.textTertiary(this.store.isDark))
          Text(this.store.activeThread()?.branch ?? 'main')
            .fontSize(11.5)
            .fontFamily('monospace')
            .fontColor(ThemeTokens.textTertiary(this.store.isDark))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .clip(true)

      if (this.store.currentThreadSubagents.length > 0) {
        Row({ space: 4 }) {
          if (this.hasRunningSubagent()) {
            LoadingProgress()
              .width(11)
              .height(11)
              .color(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
          } else {
            SymbolGlyph($r('sys.symbol.wand_and_stars'))
              .fontSize(12.5)
              .fontColor([ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)])
          }
          Text(String(this.store.currentThreadSubagents.length))
            .fontSize(11.5)
            .fontWeight(600)
            .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
        }
        .height(28)
        .padding({ left: 8, right: 8 })
        .borderRadius(99)
        .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))
        .onClick(() => {
          this.store.showSubagentsSheet = true;
        })
      }

      if ((this.store.activeThread()?.diffAdded ?? 0) > 0 || (this.store.activeThread()?.diffRemoved ?? 0) > 0) {
        Row({ space: 3 }) {
          Text(`+${this.store.activeThread()?.diffAdded ?? 0}`)
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(ThemeTokens.diffAddText(this.store.isDark))
          Text(`-${this.store.activeThread()?.diffRemoved ?? 0}`)
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(ThemeTokens.diffDelText(this.store.isDark))
        }
        .height(28)
        .padding({ left: 8, right: 8 })
        .borderRadius(99)
        .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
        .onClick(() => {
          MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
            this.store.openInspector('diffs');
          });
        })
      }

      Row() {
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(14)
          .fontColor([
            this.store.inspectorOpen && this.store.inspectorTab === 'terminal'
              ? ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
              : ThemeTokens.textPrimary(this.store.isDark)
          ])
      }
      .width(29)
      .height(29)
      .justifyContent(FlexAlign.Center)
      .borderRadius(99)
      .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
      .onClick(() => {
        MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
          if (this.store.inspectorOpen && this.store.inspectorTab === 'terminal') {
            this.store.closeInspector();
          } else {
            this.store.openInspector('terminal');
          }
        });
      })

      Row() {
        SymbolGlyph($r('sys.symbol.folder'))
          .fontSize(15)
          .fontColor([
            this.store.inspectorOpen && this.store.inspectorTab !== 'terminal'
              ? ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
              : ThemeTokens.textPrimary(this.store.isDark)
          ])
      }
      .width(29)
      .height(29)
      .justifyContent(FlexAlign.Center)
      .borderRadius(99)
      .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
      .onClick(() => {
        MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
          if (this.store.inspectorOpen) {
            this.store.closeInspector();
          } else {
            this.store.openInspector('files');
          }
        });
      })
    }
    .width('100%')
    .padding({
      top: this.showBackButton ? this.insets.statusBarVp + 3 : 5,
      bottom: 5,
      left: 10,
      right: 10
    })
    .backgroundColor(ThemeTokens.screenBg(this.store.isDark))
    .border({ width: { bottom: 0.5 }, color: ThemeTokens.borderSubtle(this.store.isDark) })
  }

  private earlierPrimaryLabel(): string {
    if (this.store.isLoadingRemoteHistory) {
      return I18n.text('正在从主机加载更早对话…', 'Loading earlier history…');
    }
    const turns = this.store.hiddenTurnCount;
    const items = this.store.hiddenMessageCount;
    if (items === 0 && this.store.hasMoreRemoteHistory) {
      return I18n.text('加载更早的历史对话', 'Load earlier history from host');
    }
    if (turns > 5) {
      return I18n.text(`加载更早的 5 轮对话（还有 ${turns} 轮）`, `Load 5 earlier turns (${turns} hidden)`);
    }
    if (turns > 0) {
      return I18n.text(`加载更早的全部 ${turns} 轮对话`, `Load remaining ${turns} earlier turn${turns > 1 ? 's' : ''}`);
    }
    if (items > 25) {
      return I18n.text(`加载更早的 25 条记录（还有 ${items} 条）`, `Load 25 earlier items (${items} hidden)`);
    }
    return I18n.text(`加载更早的全部 ${items} 条记录`, `Load remaining ${items} earlier item${items > 1 ? 's' : ''}`);
  }

  private showLoadAllPill(): boolean {
    // Freeze-proof guard: only offer 1-tap "All" when remaining history is <= 120 items and no remote history pending!
    return !this.store.hasMoreRemoteHistory &&
      this.store.hiddenMessageCount > 0 &&
      this.store.hiddenMessageCount <= 120 &&
      (this.store.hiddenTurnCount > 5 || (this.store.hiddenTurnCount === 0 && this.store.hiddenMessageCount > 25));
  }

  @Builder
  private loadEarlierHeader() {
    Row({ space: 8 }) {
      Row({ space: 5 }) {
        if (this.store.isLoadingRemoteHistory) {
          LoadingProgress()
            .width(12)
            .height(12)
            .color(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
        } else {
          SymbolGlyph($r('sys.symbol.arrow_up'))
            .fontSize(12)
            .fontColor([ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)])
        }
        Text(this.earlierPrimaryLabel())
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .height(32)
      .padding({ left: 12, right: 12 })
      .borderRadius(999)
      .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))
      .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
      .onClick(() => {
        this.handleLoadEarlier(false);
      })

      if (this.showLoadAllPill()) {
        Row() {
          Text(I18n.text('全部', 'All'))
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
        }
        .height(32)
        .padding({ left: 11, right: 11 })
        .borderRadius(999)
        .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
        .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
        .onClick(() => {
          this.handleLoadEarlier(true);
        })
      }
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .padding({ top: 4, bottom: 6 })
  }

  @Builder
  private timelineList() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (this.store.isLoadingThread && this.store.currentMessages.length === 0) {
        Column({ space: 10 }) {
          LoadingProgress()
            .width(26)
            .height(26)
            .color(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
          Text(I18n.text('正在同步会话内容…', 'Loading conversation…'))
            .fontSize(13.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
          if (this.store.threadLoadProgressText.length > 0) {
            Text(this.store.threadLoadProgressText)
              .fontSize(12)
              .fontFamily('monospace')
              .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
          }
          Text(I18n.text('首次加载完成后将自动缓存到本地，后续秒开', 'Cached locally after first load for instant reopen'))
            .fontSize(11.5)
            .fontColor(ThemeTokens.textTertiary(this.store.isDark))
        }
        .width('100%')
        .height('100%')
        .padding({ left: 24, right: 24 })
        .justifyContent(FlexAlign.Center)
      } else if (!this.store.isLoadingThread && this.store.currentMessages.length === 0 && this.store.threadLoadError.length > 0) {
        Column({ space: 12 }) {
          Row() {
            SymbolGlyph($r('sys.symbol.exclamationmark_circle_fill'))
              .fontSize(22)
              .fontColor([ThemeTokens.warningText(this.store.isDark)])
          }
          .width(44)
          .height(44)
          .borderRadius(99)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(ThemeTokens.warningBg(this.store.isDark))

          Text(I18n.text('未能完成会话同步', 'Could not load conversation'))
            .fontSize(15)
            .fontWeight(600)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))

          Text(this.store.threadLoadError)
            .fontSize(12.5)
            .lineHeight(18)
            .textAlign(TextAlign.Center)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            .constraintSize({ maxWidth: 320 })

          Button(I18n.text('重新加载', 'Retry'))
            .height(38)
            .padding({ left: 22, right: 22 })
            .fontSize(13.5)
            .fontWeight(600)
            .fontColor('#FFFFFF')
            .backgroundColor(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
            .borderRadius(999)
            .onClick(() => {
              this.store.retryLoadCurrentThread();
            })
        }
        .width('100%')
        .height('100%')
        .padding({ left: 24, right: 24 })
        .justifyContent(FlexAlign.Center)
      } else {
        List({
          space: 8,
          initialIndex: this.lastListIndex(),
          scroller: this.listScroller
        }) {
          if (this.hasEarlierBanner()) {
            ListItem() {
              Column() {
                this.loadEarlierHeader()
              }
              .width('100%')
              .constraintSize({ maxWidth: this.readingMaxWidthVp() })
            }
            .width('100%')
            .align(Alignment.Center)
          }

          Repeat<ThreadMessageItem>(this.store.currentMessages)
            .each((ri: RepeatItem<ThreadMessageItem>) => {
              this.timelineRow(ri)
            })
            .key((msg: ThreadMessageItem) => msg.id)
            .templateId((msg: ThreadMessageItem) => msg.kind)
            .template('assistant_message', (ri: RepeatItem<ThreadMessageItem>) => {
              this.timelineRow(ri)
            }, { cachedCount: 4 })
            .template('user_message', (ri: RepeatItem<ThreadMessageItem>) => {
              this.timelineRow(ri)
            }, { cachedCount: 4 })
            .template('tool_group', (ri: RepeatItem<ThreadMessageItem>) => {
              this.timelineRow(ri)
            }, { cachedCount: 6 })
            .template('run_duration', (ri: RepeatItem<ThreadMessageItem>) => {
              this.timelineRow(ri)
            }, { cachedCount: 4 })
            .template('compaction', (ri: RepeatItem<ThreadMessageItem>) => {
              this.timelineRow(ri)
            }, { cachedCount: 4 })
            .template('todo_list', (ri: RepeatItem<ThreadMessageItem>) => {
              this.timelineRow(ri)
            }, { cachedCount: 3 })
            .template('subagent', (ri: RepeatItem<ThreadMessageItem>) => {
              this.timelineRow(ri)
            }, { cachedCount: 4 })
            .virtualScroll({ totalCount: this.store.currentMessages.length, reusable: true })
        }
        .width('100%')
        .height('100%')
        .padding({ left: 10, right: 10, top: 8 })
        .contentEndOffset(this.hoverSplitActive() ? 14 : (this.floatingDockHeightVp + 22))
        .cachedCount(4)
        .edgeEffect(EdgeEffect.Spring)
        .scrollBar(BarState.Auto)
        .onAppear(() => {
          if (!this.isDestroyed && this.isActive && this.store.currentMessages.length > 0 && this.pinnedToBottom) {
            this.scheduleBottomSnap(true);
          }
        })
        .onScrollStart(() => {
          if (!this.isDestroyed && !this.isProgrammaticBottomSnap) {
            this.dismissComposerAttachmentMenuIfOpen();
            this.markScrollFreezeActive();
          }
        })
        .onScrollStop(() => {
          if (!this.isDestroyed) {
            this.releaseScrollFreeze();
          }
        })
        .onDidScroll((scrollOffset: number, scrollState: ScrollState) => {
          // Non-blocking async scroll callback (NEVER stalls HarmonyOS C++ 120Hz scroll pipeline!)
          if (!this.isDestroyed && !this.isProgrammaticBottomSnap) {
            if (scrollState === ScrollState.Scroll || scrollState === ScrollState.Fling) {
              this.markScrollFreezeActive();
            }
            if (scrollState === ScrollState.Scroll && scrollOffset < -2) {
              // User dragged upward to read history -> release bottom pin immediately and never interrupt!
              this.clearBottomSnapTimers();
              this.isProgrammaticBottomSnap = false;
              this.pinnedToBottom = false;
            }
          }
        })
        .onScrollIndex((_start: number, end: number) => {
          if (this.isDestroyed) {
            return;
          }
          this.visibleEndIndex = end;
          if (this.isProgrammaticBottomSnap) {
            return;
          }
          const total = this.listTotalCount();
          const awayFromBottom = total > 2 && end < total - 2;
          if (awayFromBottom) {
            this.showScrollToBottom = true;
            this.pinnedToBottom = false;
          } else if (total > 0 && end >= total - 1) {
            this.showScrollToBottom = false;
            this.pinnedToBottom = true;
            this.unreadNewCount = 0;
            this.hasNewStreamBelow = false;
          }
        })
        .onReachEnd(() => {
          if (!this.isDestroyed && !this.isProgrammaticBottomSnap) {
            this.pinnedToBottom = true;
            this.showScrollToBottom = false;
            this.unreadNewCount = 0;
            this.hasNewStreamBelow = false;
          }
        })
      }

      // Incremental new-message guidance pill (centered, prominent accent pill)
      if (this.unreadNewCount > 0 || this.hasNewStreamBelow) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.arrow_down'))
            .fontSize(13.5)
            .fontColor(['#FFFFFF'])
          Text(
            this.unreadNewCount > 0
              ? I18n.text(
                  `${this.unreadNewCount} 条新消息 · 查看最新`,
                  `${this.unreadNewCount} new · Jump to latest`
                )
              : I18n.text('有新回复 · 跳至底部', 'New update · Jump to bottom')
          )
            .fontSize(12.5)
            .fontWeight(600)
            .fontColor('#FFFFFF')
        }
        .height(34)
        .padding({ left: 14, right: 14 })
        .margin({ bottom: this.floatingOverlayBottomVp() })
        .borderRadius(999)
        .backgroundColor(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
        .shadow({ radius: 14, color: '#38000000', offsetX: 0, offsetY: 5 })
        .onClick(() => {
          this.jumpToBottomFromUser();
        })
      } else if (this.showScrollToBottom) {
        // Ergonomic jump-to-bottom floating button (adapts left/right edge to HarmonyOS holding hand;
        // NO full-width Row/Blank overlay that could swallow touches!)
        if (this.jumpButtonOnLeft()) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.chevron_down'))
              .fontSize(16)
              .fontColor([ThemeTokens.textPrimary(this.store.isDark)])
          }
          .width(38)
          .height(38)
          .position({ left: 16, bottom: this.floatingOverlayBottomVp() })
          .backgroundEffect(ThemeTokens.glassPill(this.store.isDark))
          .border({ width: 0.7, color: ThemeTokens.borderColor(this.store.isDark) })
          .shadow({ radius: 10, color: '#26000000', offsetX: 0, offsetY: 4 })
          .transition(
            this.store.settings.reduceMotion
              ? TransitionEffect.IDENTITY
              : TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.86, y: 0.86 }))
                  .animation({ duration: 180, curve: Curve.EaseOut })
          )
          .onClick(() => {
            this.jumpToBottomFromUser();
          })
        } else {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.chevron_down'))
              .fontSize(16)
              .fontColor([ThemeTokens.textPrimary(this.store.isDark)])
          }
          .width(38)
          .height(38)
          .position({ right: 16, bottom: this.floatingOverlayBottomVp() })
          .backgroundEffect(ThemeTokens.glassPill(this.store.isDark))
          .border({ width: 0.7, color: ThemeTokens.borderColor(this.store.isDark) })
          .shadow({ radius: 10, color: '#26000000', offsetX: 0, offsetY: 4 })
          .transition(
            this.store.settings.reduceMotion
              ? TransitionEffect.IDENTITY
              : TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.86, y: 0.86 }))
                  .animation({ duration: 180, curve: Curve.EaseOut })
          )
          .onClick(() => {
            this.jumpToBottomFromUser();
          })
        }
      }
    }
    .width('100%')
    .layoutWeight(1)
    .parallelGesture(
      TapGesture({ count: 1 })
        .onAction(() => {
          this.dismissComposerAttachmentMenuIfOpen();
        })
    )
  }

  @Builder
  private revertConfirmOverlay() {
    if (this.store.revertModalItem !== null) {
      Stack({ alignContent: Alignment.Center }) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(ThemeTokens.modalBackdropColor(this.store.isDark))
          .onClick(() => {
            this.store.closeRevertModal();
          })

        Column({ space: 12 }) {
          Row({ space: 8 }) {
            Row() {
              SymbolGlyph($r('sys.symbol.arrow_counterclockwise'))
                .fontSize(15)
                .fontColor([ThemeTokens.warningText(this.store.isDark)])
            }
            .width(30)
            .height(30)
            .borderRadius(99)
            .justifyContent(FlexAlign.Center)
            .backgroundColor(ThemeTokens.warningBg(this.store.isDark))

            Text(
              this.store.revertModalEditAfter
                ? I18n.text('编辑并回退到此消息前', 'Edit & Revert Before Message')
                : I18n.text('回退到此消息前', 'Revert Before Message')
            )
              .fontSize(15.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(ThemeTokens.textPrimary(this.store.isDark))
              .layoutWeight(1)
          }
          .width('100%')

          Text(
            this.store.revertModalItem.text.replace(/!?\[[^\]]*\]\(t3-context:\/\/[^)]+\)/g, '').trim()
          )
            .fontSize(13)
            .lineHeight(18.5)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
            .maxLines(3)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
            .padding({ left: 10, right: 10, top: 8, bottom: 8 })
            .borderRadius(10)
            .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))

          Text(
            this.store.revertModalEditAfter
              ? I18n.text(
                  '将撤销此条消息及其之后的对话轮次，并将原消息内容载入底部输入框，修改后即可重新发送。',
                  'This removes this message and all subsequent turns, and loads its text into the composer so you can edit and resend.'
                )
              : I18n.text(
                  '将撤销此条消息及其之后的对话轮次，回到发送该消息之前的状态。',
                  'This removes this message and all subsequent turns, restoring the thread to just before it was sent.'
                )
          )
            .fontSize(12.5)
            .lineHeight(18)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            .width('100%')

          if (this.store.revertModalItem.revertHasFiles) {
            Row({ space: 10 }) {
              Column({ space: 2 }) {
                Text(I18n.text('同时还原工作区代码文件改动', 'Also restore workspace files'))
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                Text(I18n.text('关闭则仅回退对话记录，保留已修改的本地代码', 'Turn off to keep local file edits'))
                  .fontSize(11)
                  .fontColor(ThemeTokens.textTertiary(this.store.isDark))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Toggle({ type: ToggleType.Switch, isOn: this.store.revertModalRestoreFiles })
                .selectedColor(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
                .onChange((isOn: boolean) => {
                  this.store.revertModalRestoreFiles = isOn;
                })
            }
            .width('100%')
            .padding({ left: 10, right: 10, top: 8, bottom: 8 })
            .borderRadius(11)
            .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
          }

          Row({ space: 10 }) {
            Button(I18n.text('取消', 'Cancel'))
              .layoutWeight(1)
              .height(40)
              .fontSize(13.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(ThemeTokens.textPrimary(this.store.isDark))
              .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
              .borderRadius(12)
              .enabled(!this.store.isRevertingCheckpoint)
              .onClick(() => {
                this.store.closeRevertModal();
              })

            Button() {
              Row({ space: 6 }) {
                if (this.store.isRevertingCheckpoint) {
                  LoadingProgress()
                    .width(14)
                    .height(14)
                    .color(ThemeTokens.warningSolidFg(this.store.isDark))
                }
                Text(
                  this.store.isRevertingCheckpoint
                    ? I18n.text('正在回退…', 'Reverting…')
                    : (this.store.revertModalEditAfter
                        ? I18n.text('回退并编辑', 'Revert & Edit')
                        : I18n.text('确认回退', 'Revert'))
                )
                  .fontSize(13.5)
                  .fontWeight(600)
                  .fontColor(ThemeTokens.warningSolidFg(this.store.isDark))
              }
            }
            .layoutWeight(1)
            .height(40)
            .backgroundColor(ThemeTokens.warningSolidBg(this.store.isDark))
            .borderRadius(12)
            .enabled(!this.store.isRevertingCheckpoint)
            .onClick(() => {
              this.store.confirmRevertCheckpoint(
                this.store.revertModalItem !== null && this.store.revertModalItem.revertHasFiles
                  ? this.store.revertModalRestoreFiles
                  : false
              );
            })
          }
          .width('100%')
        }
        .width('88%')
        .constraintSize({ maxWidth: 400 })
        .padding(18)
        .borderRadius(20)
        .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
        .border({ width: 0.7, color: ThemeTokens.borderColor(this.store.isDark) })
        .shadow({ radius: 24, color: '#45000000', offsetX: 0, offsetY: 10 })
      }
      .width('100%')
      .height('100%')
    }
  }

  private jumpButtonOnLeft(): boolean {
    return this.store.settings.handAdaptive && this.insets.preferredHandEdge === 'left';
  }

  private hoverSplitActive(): boolean {
    return this.insets.isHoverTabletop && this.insets.keyboardHeightVp === 0;
  }

  private floatingOverlayBottomVp(): number {
    return this.hoverSplitActive() ? 12 : (this.floatingDockHeightVp + 14);
  }

  @Builder
  private timelineRow(ri: RepeatItem<ThreadMessageItem>) {
    ListItem() {
      Column() {
        TimelineItemView({ item: ri.item, store: this.store, insets: this.insets, isActive: this.isActive })
      }
      .width('100%')
      .constraintSize({ maxWidth: this.readingMaxWidthVp() })
    }
    .width('100%')
    .align(Alignment.Center)
  }

  build() {
    Stack() {
      Column() {
        this.threadHeader()
        this.archivedThreadBanner()
        this.subagentParentBanner()

        if (this.hoverSplitActive()) {
          // 90-degree Foldable Hover Tabletop Split: timeline in upper half, solid composer in lower half
          Column() {
            this.timelineList()
          }
          .width('100%')
          .height(Math.max(120, this.insets.hoverTopPaneHeightVp() - 56))

          Row() {
            Text(I18n.text('悬停分屏模式', 'Hover Tabletop'))
              .fontSize(10.5)
              .fontColor(ThemeTokens.textTertiary(this.store.isDark))
          }
          .width('100%')
          .height(this.insets.hoverCreaseGapVp())
          .justifyContent(FlexAlign.Center)
          .backgroundColor(ThemeTokens.drawerBg(this.store.isDark))

          Column() {
            Blank()
            Column() {
              PendingRequestDock({ store: this.store })
              BackgroundTasksDock({ store: this.store, isActive: this.isActive })
              ThreadComposer({ store: this.store, insets: this.insets, isActive: this.isActive, floatingGlass: false })
            }
            .width('100%')
            .constraintSize({ maxWidth: this.readingMaxWidthVp() })
          }
          .width('100%')
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Center)
          .backgroundColor(ThemeTokens.screenBg(this.store.isDark))
        } else {
          // Liquid Glass Floating Stage: timeline scrolls cleanly BEHIND the bottom floating glass composer
          // while dynamic `contentEndOffset` lifts the last message completely clear above the composer!
          Stack({ alignContent: Alignment.Bottom }) {
            this.timelineList()

            Column() {
              PendingRequestDock({ store: this.store })
              BackgroundTasksDock({ store: this.store, isActive: this.isActive })
              ThreadComposer({ store: this.store, insets: this.insets, isActive: this.isActive, floatingGlass: true })
            }
            .width('100%')
            .constraintSize({ maxWidth: this.readingMaxWidthVp() })
            .backgroundColor(Color.Transparent)
            .onAreaChange((_oldArea: Area, newArea: Area) => {
              const h = Math.round(Number(newArea.height));
              if (Number.isFinite(h) && h >= 56 && Math.abs(h - this.floatingDockHeightVp) >= 2) {
                this.floatingDockHeightVp = h;
              }
            })
          }
          .width('100%')
          .layoutWeight(1)
        }
      }
      .width('100%')
      .height('100%')
      .alignItems(HorizontalAlign.Center)
      .backgroundColor(ThemeTokens.screenBg(this.store.isDark))

      this.revertConfirmOverlay()
    }
    .width('100%')
    .height('100%')
  }
}
