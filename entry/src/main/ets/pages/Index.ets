import { BreakpointSystem } from '../common/BreakpointSystem';
import { MotionTokens } from '../common/MotionTokens';
import { ThemeTokens } from '../common/ThemeTokens';
import { ConnectionsSheet } from '../components/ConnectionsSheet';
import { FolderBrowserSheet } from '../components/FolderBrowserSheet';
import { ImageLightbox } from '../components/ImageLightbox';
import { InspectorPanel } from '../components/InspectorPanel';
import { I18n } from '../common/I18n';
import { ModelPickerSheet } from '../components/ModelPickerSheet';
import { NewThreadSheet } from '../components/NewThreadSheet';
import { PrivacyDialog } from '../components/PrivacyDialog';
import { QueueSheet } from '../components/QueueSheet';
import { SubagentsSheet } from '../components/SubagentsSheet';
import { T3AccountSheet } from '../components/T3AccountSheet';
import { WebPreviewSheet } from '../components/WebPreviewSheet';
import { WindowInsets } from '../components/WindowInsets';
import { WorkspaceHeader } from '../components/WorkspaceHeader';
import { PhoneWorkspaceBottomNav, SideWorkspaceRail } from '../components/WorkspaceNavigation';
import { T3AppStore } from '../store/T3AppStore';
import { IssueDetailView, IssuesListView } from './IssuesView';
import { PullRequestDetailView, PullRequestsListView } from './PullRequestsView';
import { DiagnosticsSheet, SettingsView } from './SettingsView';
import { ThreadDetailView } from './ThreadDetailView';
import { ThreadsListView } from './ThreadsListView';
import { UsageView, WorkflowsView } from './WorkflowsUsageView';

/**
 * Root Adaptive Workspace Shell for Molly T3 (HarmonyOS NEXT / 7.0).
 * Seamlessly adapts T3 Code Android's exact workspace layout across all HarmonyOS device classes:
 * - Phone (<600vp): Floating Liquid-Glass Bottom Pill + FAB + Pushed Fullscreen Details
 * - WidePhone (16:10 Pura X): AI Grip-Adaptive Liquid-Glass Side Rail
 * - Foldable (Mate X series): Split Master-Detail + 90-degree Hover Tabletop Split
 * - Tablet / 2-in-1 (>=840vp / >=1060vp): Expandable Sidebar + Master-Detail + Docked Inspector Column
 */
@Entry
@ComponentV2
struct Index {
  private store: T3AppStore = T3AppStore.instance();
  @Local insets: WindowInsets = WindowInsets.connect();
  // Persistent warm ThreadDetailView mount flag: pre-warms idle after cold boot so
  // Exit -> List (<1ms) and List -> Re-Enter (<0.5ms) perform ZERO component construction/teardown!
  @Local threadDetailWarmMounted: boolean = false;
  private detailPrewarmTimer: number = -1;
  private lastUsesSplitView: boolean = false;
  private lastSupportsDockedInspector: boolean = false;

  aboutToAppear(): void {
    this.store.isSplitViewport = this.insets.usesSplitView;
    this.lastUsesSplitView = this.insets.usesSplitView;
    this.lastSupportsDockedInspector = this.insets.supportsDockedInspector;
    this.detailPrewarmTimer = setTimeout(() => {
      this.detailPrewarmTimer = -1;
      this.threadDetailWarmMounted = true;
    }, 320);
  }

  @Monitor('insets.usesSplitView', 'insets.supportsDockedInspector')
  onViewportLayoutChanged(): void {
    const prevSplit = this.lastUsesSplitView;
    const nextSplit = this.insets.usesSplitView;
    const prevDocked = this.lastSupportsDockedInspector;
    const nextDocked = this.insets.supportsDockedInspector;

    this.store.isSplitViewport = nextSplit;
    this.lastUsesSplitView = nextSplit;
    this.lastSupportsDockedInspector = nextDocked;

    // Foldable closed (split -> compact): release TextArea focus BEFORE branch swap to avoid IMF crash,
    // and preserve active detail view on the outer screen instead of kicking user back to the list!
    if (prevSplit && !nextSplit) {
      this.clearFocusSafely();
      const hasActiveDetail =
        (this.store.activeTab === 'threads' && this.store.selectedThreadId.length > 0) ||
        (this.store.activeTab === 'pullRequests' && this.store.selectedPrId.length > 0) ||
        (this.store.activeTab === 'issues' && this.store.selectedIssueId.length > 0);
      if (hasActiveDetail) {
        this.store.mobileDetailOpen = true;
      }
    }

    // Folding from >=1060vp (docked inspector) to <1060vp: auto-dismiss docked inspector instead of
    // ambushing the user with a sudden fullscreen modal sheet.
    if (prevDocked && !nextDocked && this.store.inspectorOpen) {
      this.clearFocusSafely();
      this.store.closeInspector();
    }
  }

  aboutToDisappear(): void {
    if (this.detailPrewarmTimer !== -1) {
      clearTimeout(this.detailPrewarmTimer);
      this.detailPrewarmTimer = -1;
    }
  }

  private clearFocusSafely(): void {
    try {
      this.getUIContext().getFocusController().clearFocus();
    } catch (_e) {}
  }

  onBackPress(): boolean {
    if (this.store.showPrivacyDialog) {
      if (this.store.privacyAccepted) {
        this.store.showPrivacyDialog = false;
      }
      return true;
    }
    if (this.store.webPreviewVisible) {
      this.clearFocusSafely();
      this.store.closeWebPreview();
      return true;
    }
    if (this.store.folderBrowserVisible) {
      if (this.store.folderBrowserPreviewFile.length > 0 || this.store.folderBrowserSubPath.length > 0) {
        this.store.navigateFolderBrowserUp();
      } else {
        this.clearFocusSafely();
        this.store.closeFolderBrowser();
      }
      return true;
    }
    if (this.store.lightboxImageUrl.length > 0) {
      this.store.closeImageLightbox();
      return true;
    }
    if (this.store.revertModalItem !== null) {
      this.store.closeRevertModal();
      return true;
    }
    if (this.store.showSubagentsSheet) {
      this.store.showSubagentsSheet = false;
      return true;
    }
    if (this.store.awaitingApprovalActive) {
      this.store.cancelApprovalWait();
      return true;
    }
    if (this.store.showAccountSheet) {
      if (this.store.handleAccountSheetBack()) {
        return true;
      }
      this.clearFocusSafely();
      this.store.showAccountSheet = false;
      return true;
    }
    if (this.store.showConnectionsSheet) {
      if (this.store.handleConnectionsSheetBack()) {
        return true;
      }
      this.clearFocusSafely();
      this.store.showConnectionsSheet = false;
      return true;
    }
    if (this.store.showNewThreadSheet) {
      this.clearFocusSafely();
      if (this.store.handleNewThreadSheetBack()) {
        return true;
      }
      this.store.closeNewThreadSheet();
      return true;
    }
    if (this.store.showModelPickerSheet) {
      this.clearFocusSafely();
      this.store.showModelPickerSheet = false;
      return true;
    }
    if (this.store.showQueueSheet) {
      this.store.showQueueSheet = false;
      return true;
    }
    if (this.store.showDiagnosticsSheet) {
      this.clearFocusSafely();
      this.store.showDiagnosticsSheet = false;
      return true;
    }
    if (this.store.inspectorOpen && !this.insets.supportsDockedInspector) {
      this.clearFocusSafely();
      this.store.closeInspector();
      return true;
    }
    if (this.store.composerAttachmentMenuOpen) {
      MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
        this.store.composerAttachmentMenuOpen = false;
      });
      return true;
    }
    // P0-3 fix: only consume back press when returnToParentThread() actually navigates to a parent!
    if (this.store.activeTab === 'threads' && this.store.isViewingSubagent() && this.store.returnToParentThread()) {
      return true;
    }
    if (!this.insets.usesSplitView && this.store.mobileDetailOpen) {
      this.dismissMobileDetailSafely();
      return true;
    }
    return false;
  }

  private dismissMobileDetailSafely(): void {
    // Clear IME/TextArea focus BEFORE tearing down detail view to prevent HarmonyOS IMF unmount crashes
    this.clearFocusSafely();
    this.store.closeMobileDetail();
  }

  private isCompactDetailOverlayActive(): boolean {
    return !this.insets.usesSplitView &&
      this.store.mobileDetailOpen &&
      (this.store.activeTab === 'threads' ||
        this.store.activeTab === 'pullRequests' ||
        this.store.activeTab === 'issues');
  }

  private isCompactThreadDetailActive(): boolean {
    return !this.insets.usesSplitView &&
      this.store.mobileDetailOpen &&
      this.store.activeTab === 'threads';
  }

  private isCompactPrOrIssueDetailActive(): boolean {
    return !this.insets.usesSplitView &&
      this.store.mobileDetailOpen &&
      (this.store.activeTab === 'pullRequests' || this.store.activeTab === 'issues');
  }

  private usesMasterDetailForActiveTab(): boolean {
    return this.insets.usesSplitView &&
      (this.store.activeTab === 'threads' ||
        this.store.activeTab === 'pullRequests' ||
        this.store.activeTab === 'issues');
  }

  @Builder
  private activeListContent(isSplit: boolean) {
    if (this.store.activeTab === 'threads') {
      ThreadsListView({ store: this.store, insets: this.insets, isSplitList: isSplit })
    } else if (this.store.activeTab === 'pullRequests') {
      PullRequestsListView({ store: this.store, insets: this.insets, isSplitList: isSplit })
    } else if (this.store.activeTab === 'issues') {
      IssuesListView({ store: this.store, insets: this.insets, isSplitList: isSplit })
    } else if (this.store.activeTab === 'workflows') {
      WorkflowsView({ store: this.store, insets: this.insets })
    } else if (this.store.activeTab === 'usage') {
      UsageView({ store: this.store, insets: this.insets })
    } else {
      SettingsView({ store: this.store, insets: this.insets })
    }
  }

  @Builder
  private activeDetailContent(showBack: boolean) {
    if (this.store.activeTab === 'pullRequests') {
      PullRequestDetailView({
        store: this.store,
        insets: this.insets,
        showBackButton: showBack,
        onBack: () => {
          this.dismissMobileDetailSafely();
        }
      })
    } else if (this.store.activeTab === 'issues') {
      IssueDetailView({
        store: this.store,
        insets: this.insets,
        showBackButton: showBack,
        onBack: () => {
          this.dismissMobileDetailSafely();
        }
      })
    } else {
      ThreadDetailView({
        store: this.store,
        insets: this.insets,
        showBackButton: showBack,
        onBack: () => {
          this.dismissMobileDetailSafely();
        }
      })
    }
  }

  @Builder
  private workspaceStage() {
    if (this.usesMasterDetailForActiveTab()) {
      // Foldable / Tablet Split View: Header + [List Pane | Detail Pane | Optional Docked Inspector]
      Column() {
        WorkspaceHeader({ store: this.store, insets: this.insets })
        Row() {
          Column() {
            this.activeListContent(true)
          }
          .width(BreakpointSystem.listPaneWidth(this.insets.widthVp))
          .height('100%')
          .border({ width: { right: 0.7 }, color: ThemeTokens.borderColor(this.store.isDark) })

          Column() {
            this.activeDetailContent(false)
          }
          .layoutWeight(1)
          .height('100%')

          if (this.store.inspectorOpen && this.insets.supportsDockedInspector) {
            Column() {
              InspectorPanel({ store: this.store, isDocked: true })
            }
            .width(BreakpointSystem.INSPECTOR_WIDTH_TABLET)
            .height('100%')
          }
        }
        .width('100%')
        .layoutWeight(1)
      }
      .layoutWeight(1)
      .height('100%')
    } else {
      // Compact Phone / WidePhone (Pura X 16:10):
      // Keep BOTH List Shell (including Pura X SideWorkspaceRail!) AND Warm ThreadDetailView permanently
      // mounted at constant 100% width inside one Stack.
      // Enter/Exit flips Visibility ONLY -> ZERO SideWorkspaceRail remount, ZERO 68vp width reflow,
      // ZERO Markdown line-rewrap, pure 120fps GPU layer toggle!
      Stack() {
        Row() {
          if (BreakpointSystem.usesSideNav(this.insets.formFactor) && !this.showSplitSideRail() && this.insets.sideNavEdge === 'left') {
            this.sideRail()
          }

          Stack({ alignContent: Alignment.Bottom }) {
            Column() {
              WorkspaceHeader({ store: this.store, insets: this.insets })
              Column() {
                this.activeListContent(false)
              }
              .width('100%')
              .layoutWeight(1)
            }
            .width('100%')
            .height('100%')

            if (!BreakpointSystem.usesSideNav(this.insets.formFactor)) {
              PhoneWorkspaceBottomNav({
                store: this.store,
                insets: this.insets,
                onNewThread: () => {
                  this.store.openNewThreadSheet(false);
                }
              })
            }
          }
          .layoutWeight(1)
          .height('100%')

          if (BreakpointSystem.usesSideNav(this.insets.formFactor) && !this.showSplitSideRail() && this.insets.sideNavEdge !== 'left') {
            this.sideRail()
          }
        }
        .width('100%')
        .height('100%')
        .visibility(this.isCompactDetailOverlayActive() ? Visibility.Hidden : Visibility.Visible)
        .hitTestBehavior(this.isCompactDetailOverlayActive() ? HitTestMode.None : HitTestMode.Default)

        // Persistent Warm ThreadDetailView Layer:
        // Mounted once (idle pre-warmed at 320ms or on first tap) and kept alive across Back/Re-enter.
        // Exit -> List (<1ms) and Re-enter Same Thread (<0.5ms) flip Visibility only — ZERO destroy/remount!
        if (!this.insets.usesSplitView && (this.threadDetailWarmMounted || this.isCompactThreadDetailActive())) {
          Column() {
            ThreadDetailView({
              store: this.store,
              insets: this.insets,
              showBackButton: true,
              isActive: this.isCompactThreadDetailActive(),
              onBack: () => {
                this.dismissMobileDetailSafely();
              }
            })
          }
          .width('100%')
          .height('100%')
          .backgroundColor(ThemeTokens.screenBg(this.store.isDark))
          .visibility(this.isCompactThreadDetailActive() ? Visibility.Visible : Visibility.Hidden)
          .hitTestBehavior(this.isCompactThreadDetailActive() ? HitTestMode.Default : HitTestMode.None)
        }

        if (this.isCompactPrOrIssueDetailActive()) {
          Column() {
            this.activeDetailContent(true)
          }
          .width('100%')
          .height('100%')
          .backgroundColor(ThemeTokens.screenBg(this.store.isDark))
        }
      }
      .layoutWeight(1)
      .height('100%')
    }
  }

  @Builder
  private sideRail() {
    SideWorkspaceRail({
      store: this.store,
      insets: this.insets,
      onNewThread: () => {
        this.store.openNewThreadSheet(false);
      }
    })
  }

  @Builder
  private modalBackdrop(onClose: () => void) {
    Column()
      .width('100%')
      .height('100%')
      .backgroundColor(ThemeTokens.modalBackdropColor(this.store.isDark))
      .onClick(onClose)
  }

  private showSplitSideRail(): boolean {
    // Only mount outer SideWorkspaceRail when in split master-detail mode (Foldable / Tablet / 2in1);
    // on non-split widePhone (Pura X), the rail lives inside the persistent List layer so pushing
    // ThreadDetailView NEVER changes workspaceStage width or triggers a full-screen Markdown reflow!
    return BreakpointSystem.usesSideNav(this.insets.formFactor) && this.insets.usesSplitView;
  }

  build() {
    Stack() {
      // Primary multi-device responsive frame
      Row() {
        if (this.showSplitSideRail() && this.insets.sideNavEdge === 'left') {
          this.sideRail()
        }
        this.workspaceStage()
        if (this.showSplitSideRail() && this.insets.sideNavEdge !== 'left') {
          this.sideRail()
        }
      }
      .width('100%')
      .height('100%')

      // Modal Inspector Sheet (Phone / WidePhone / Foldable < 1060vp)
      if (this.store.inspectorOpen && !this.insets.supportsDockedInspector) {
        Stack({ alignContent: Alignment.Bottom }) {
          this.modalBackdrop(() => {
            this.clearFocusSafely();
            this.store.closeInspector();
          })
          Column() {
            InspectorPanel({ store: this.store, isDocked: false })
          }
          .width('100%')
          .height('84%')
          .constraintSize({ maxWidth: 680 })
          .borderRadius({ topLeft: ThemeTokens.RADIUS_XL, topRight: ThemeTokens.RADIUS_XL })
          .backgroundEffect(ThemeTokens.glassSheet(this.store.isDark))
          .border({ width: { top: 0.8 }, color: ThemeTokens.borderColor(this.store.isDark) })
          .clip(true)
        }
        .width('100%')
        .height('100%')
      }

      // T3 Account & T3 Connect Bottom Sheet (Phone) / Centered Modal (Wide >= 680vp)
      if (this.store.showAccountSheet) {
        Stack({ alignContent: this.insets.widthVp >= 680 ? Alignment.Center : Alignment.Bottom }) {
          this.modalBackdrop(() => {
            this.clearFocusSafely();
            this.store.showAccountSheet = false;
          })
          Column() {
            T3AccountSheet({ store: this.store, insets: this.insets })
          }
          .width(this.insets.widthVp >= 680 ? 'calc(100% - 40vp)' : '100%')
          .constraintSize({ maxWidth: this.insets.widthVp >= 680 ? 520 : '100%' })
          .alignItems(HorizontalAlign.Center)
          .margin(this.insets.widthVp >= 680 ? 20 : 0)
        }
        .width('100%')
        .height('100%')
      }

      // Connections & Pairing Bottom Sheet (Phone) / Centered Modal (Wide >= 680vp)
      if (this.store.showConnectionsSheet) {
        Stack({ alignContent: this.insets.widthVp >= 680 ? Alignment.Center : Alignment.Bottom }) {
          this.modalBackdrop(() => {
            this.clearFocusSafely();
            this.store.showConnectionsSheet = false;
          })
          Column() {
            ConnectionsSheet({ store: this.store, insets: this.insets })
          }
          .width(this.insets.widthVp >= 680 ? 'calc(100% - 40vp)' : '100%')
          .constraintSize({ maxWidth: this.insets.widthVp >= 680 ? 520 : '100%' })
          .alignItems(HorizontalAlign.Center)
          .margin(this.insets.widthVp >= 680 ? 20 : 0)
        }
        .width('100%')
        .height('100%')
      }

      // New Agent Thread & New Project Sheet (Bottom sheet on phone, centered modal on wide screens)
      if (this.store.showNewThreadSheet) {
        Stack({ alignContent: this.insets.widthVp >= 680 ? Alignment.Center : Alignment.Bottom }) {
          this.modalBackdrop(() => {
            this.clearFocusSafely();
            this.store.closeNewThreadSheet();
          })
          Column() {
            NewThreadSheet({ store: this.store, insets: this.insets })
          }
          .width(this.insets.widthVp >= 680 ? 'calc(100% - 40vp)' : '100%')
          .constraintSize({ maxWidth: this.insets.widthVp >= 680 ? 580 : '100%' })
          .alignItems(HorizontalAlign.Center)
          .margin(this.insets.widthVp >= 680 ? 20 : 0)
        }
        .width('100%')
        .height('100%')
      }

      // Model & Policy Modal (Bottom-anchored on phone, centered on wide screens, zero blur lag)
      if (this.store.showModelPickerSheet) {
        Stack({ alignContent: this.insets.usesSplitView ? Alignment.Center : Alignment.Bottom }) {
          this.modalBackdrop(() => {
            this.clearFocusSafely();
            this.store.showModelPickerSheet = false;
          })
          Column() {
            ModelPickerSheet({ store: this.store, insets: this.insets })
          }
          .width('calc(100% - 24vp)')
          .constraintSize({ maxWidth: 520 })
          .alignItems(HorizontalAlign.Center)
          .margin({
            left: 12,
            right: 12,
            top: 12,
            bottom: this.insets.keyboardHeightVp > 0 ? 6 : Math.max(14, this.insets.navBarVp + 8)
          })
        }
        .width('100%')
        .height('100%')
      }

      // Queue Management Modal
      if (this.store.showQueueSheet) {
        Stack({ alignContent: Alignment.Center }) {
          this.modalBackdrop(() => {
            this.store.showQueueSheet = false;
          })
          Column() {
            QueueSheet({ store: this.store })
          }
          .width('calc(100% - 32vp)')
          .constraintSize({ maxWidth: 480 })
          .margin(16)
        }
        .width('100%')
        .height('100%')
      }

      // Diagnostics Bottom Sheet (Phone) / Centered Modal (Wide >= 680vp)
      if (this.store.showDiagnosticsSheet) {
        Stack({ alignContent: this.insets.widthVp >= 680 ? Alignment.Center : Alignment.Bottom }) {
          this.modalBackdrop(() => {
            this.clearFocusSafely();
            this.store.showDiagnosticsSheet = false;
          })
          Column() {
            DiagnosticsSheet({ store: this.store, insets: this.insets })
          }
          .width(this.insets.widthVp >= 680 ? 'calc(100% - 40vp)' : '100%')
          .constraintSize({ maxWidth: this.insets.widthVp >= 680 ? 580 : '100%' })
          .alignItems(HorizontalAlign.Center)
          .margin(this.insets.widthVp >= 680 ? 20 : 0)
        }
        .width('100%')
        .height('100%')
      }

      // Host 1-Tap Device Approval Modal (Waiting for user to tap Allow on desktop)
      if (this.store.awaitingApprovalActive) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor(ThemeTokens.modalBackdropColor(this.store.isDark))
          Column({ space: 14 }) {
            Row({ space: 10 }) {
              LoadingProgress()
                .width(22)
                .height(22)
                .color(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
              Text(I18n.text('等待电脑端批准连接', 'Waiting for Host Approval'))
                .fontSize(17)
                .fontWeight(FontWeight.Bold)
                .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                .layoutWeight(1)
            }
            .width('100%')

            Text(
              I18n.text(
                `请在 ${this.store.awaitingApprovalHost} 的 T3 Code 弹窗中核对下方设备验证码并点击「允许」，无需手动输入配对码，批准后将自动连接：`,
                `Confirm this code in the T3 Code popup on ${this.store.awaitingApprovalHost} and click Allow. Connection completes automatically:`
              )
            )
              .fontSize(13.5)
              .lineHeight(20)
              .fontColor(ThemeTokens.textSecondary(this.store.isDark))
              .width('100%')

            Row() {
              Text(this.store.awaitingApprovalCode)
                .fontSize(26)
                .fontWeight(FontWeight.Bold)
                .fontFamily('monospace')
                .letterSpacing(3)
                .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
            }
            .width('100%')
            .padding({ top: 14, bottom: 14 })
            .justifyContent(FlexAlign.Center)
            .borderRadius(14)
            .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))
            .border({ width: 1, color: ThemeTokens.accentBorderColor(this.store.isDark, this.store.settings.accent) })

            Text(this.store.awaitingApprovalUrl)
              .fontSize(12)
              .fontFamily('monospace')
              .fontColor(ThemeTokens.textTertiary(this.store.isDark))
              .width('100%')
              .textAlign(TextAlign.Center)

            Button(I18n.text('取消等待', 'Cancel'))
              .width('100%')
              .height(42)
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(ThemeTokens.textPrimary(this.store.isDark))
              .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
              .borderRadius(12)
              .onClick(() => {
                this.store.cancelApprovalWait();
              })
          }
          .width('100%')
          .constraintSize({ maxWidth: 420 })
          .padding(20)
          .margin(20)
          .borderRadius(ThemeTokens.RADIUS_XL)
          .backgroundEffect(ThemeTokens.glassSheet(this.store.isDark))
          .border({ width: 0.8, color: ThemeTokens.borderColor(this.store.isDark) })
        }
        .width('100%')
        .height('100%')
      }

      // Subagents History & Quick-Switcher Sheet
      if (this.store.showSubagentsSheet) {
        SubagentsSheet({
          store: this.store,
          insets: this.insets,
          onClose: () => {
            this.store.showSubagentsSheet = false;
          }
        })
      }

      // Native Host Directory & File Browser Sheet
      if (this.store.folderBrowserVisible) {
        FolderBrowserSheet({
          store: this.store,
          insets: this.insets,
          onClose: () => {
            this.store.closeFolderBrowser();
          }
        })
      }

      // Full-Screen In-App ArkWeb Preview (host offline HTML files & local dev servers)
      if (this.store.webPreviewVisible) {
        WebPreviewSheet({
          store: this.store,
          insets: this.insets,
          onClose: () => {
            this.store.closeWebPreview();
          }
        })
      }

      // Full-Screen Zoomable Image Lightbox
      if (this.store.lightboxImageUrl.length > 0) {
        ImageLightbox({
          store: this.store,
          insets: this.insets,
          onClose: () => {
            this.store.closeImageLightbox();
          }
        })
      }

      // Privacy Policy & First-Launch Consent Modal (always above sheets & overlays)
      if (this.store.showPrivacyDialog) {
        PrivacyDialog({
          store: this.store,
          insets: this.insets,
          isFirstLaunch: !this.store.privacyAccepted
        })
      }

      // Floating In-App Cross-Thread Notification Banner (centered full-width wrapper with HitTestMode.None
      // so margins never swallow touches, inner card strictly constrained within 12vp side padding & maxWidth 520vp!)
      if (this.store.inAppNotifyVisible) {
        Row() {
          Row({ space: 10 }) {
            Row() {
              SymbolGlyph(
                this.store.inAppNotifyKind === 'completed'
                  ? $r('sys.symbol.checkmark_circle_fill')
                  : (this.store.inAppNotifyKind === 'error'
                      ? $r('sys.symbol.exclamationmark_circle_fill')
                      : (this.store.inAppNotifyKind === 'approval'
                          ? $r('sys.symbol.exclamationmark_triangle_fill')
                          : $r('sys.symbol.questionmark_circle')))
              )
                .fontSize(16)
                .fontColor([
                  this.store.inAppNotifyKind === 'completed'
                    ? ThemeTokens.successText(this.store.isDark)
                    : (this.store.inAppNotifyKind === 'error'
                        ? ThemeTokens.dangerText(this.store.isDark)
                        : ThemeTokens.warningText(this.store.isDark))
                ])
            }
            .width(32)
            .height(32)
            .borderRadius(99)
            .justifyContent(FlexAlign.Center)
            .backgroundColor(
              this.store.inAppNotifyKind === 'completed'
                ? ThemeTokens.successBg(this.store.isDark)
                : (this.store.inAppNotifyKind === 'error'
                    ? ThemeTokens.dangerBg(this.store.isDark)
                    : ThemeTokens.warningBg(this.store.isDark))
            )
            .flexShrink(0)

            Column({ space: 2 }) {
              Text(this.store.inAppNotifyTitle)
                .fontSize(13)
                .fontWeight(600)
                .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(this.store.inAppNotifyBody)
                .fontSize(12)
                .lineHeight(16.5)
                .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            Text(I18n.text('查看', 'Open'))
              .fontSize(12)
              .fontWeight(600)
              .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .borderRadius(999)
              .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))
              .flexShrink(0)

            Row() {
              SymbolGlyph($r('sys.symbol.xmark'))
                .fontSize(12)
                .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
            }
            .width(26)
            .height(26)
            .borderRadius(99)
            .justifyContent(FlexAlign.Center)
            .flexShrink(0)
            .hitTestBehavior(HitTestMode.Block)
            .onClick(() => {
              this.store.dismissInAppNotification();
            })
          }
          .width('100%')
          .constraintSize({ maxWidth: 520 })
          .alignItems(VerticalAlign.Center)
          .padding({ left: 12, right: 10, top: 10, bottom: 10 })
          .borderRadius(18)
          .backgroundEffect(ThemeTokens.glassPill(this.store.isDark))
          .border({ width: 0.7, color: ThemeTokens.borderColor(this.store.isDark) })
          .shadow({
            radius: 18,
            color: this.store.isDark ? '#54000000' : '#1C000000',
            offsetX: 0,
            offsetY: 6
          })
          .onClick(() => {
            const tid = this.store.inAppNotifyThreadId;
            if (tid.length > 0) {
              this.store.openThreadFromNotification(tid, this.store.inAppNotifyEnvId || this.store.activeEnvironmentId);
            }
          })
        }
        .width('100%')
        .padding({ left: 12, right: 12 })
        .justifyContent(FlexAlign.Center)
        .position({ left: 0, top: this.insets.statusBarVp + 8 })
        .hitTestBehavior(HitTestMode.None)
        .transition(
          this.store.settings.reduceMotion
            ? TransitionEffect.IDENTITY
            : TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -24 }))
                .animation({ duration: 220, curve: Curve.FastOutSlowIn })
        )
      }

      // Floating Feedback Toast (compact top-positioned Row ONLY — NEVER a full-screen Column + Blank;
      // auto-offsets below the notification banner when both are active and clamps width for 360vp narrow phones!)
      if (this.store.toastMessage.length > 0) {
        Row() {
          Row({ space: 8 }) {
            SymbolGlyph(
              this.store.toastIsError
                ? $r('sys.symbol.exclamationmark_circle_fill')
                : $r('sys.symbol.checkmark_circle_fill')
            )
              .fontSize(15)
              .fontColor([
                this.store.toastIsError
                  ? ThemeTokens.dangerText(this.store.isDark)
                  : ThemeTokens.successText(this.store.isDark)
              ])
              .flexShrink(0)
            Text(this.store.toastMessage)
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(ThemeTokens.textPrimary(this.store.isDark))
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: Math.min(360, Math.max(180, this.insets.widthVp - 92)) })
          }
          .padding({ left: 14, right: 14, top: 10, bottom: 10 })
          .borderRadius(ThemeTokens.RADIUS_PILL)
          .backgroundEffect(ThemeTokens.glassPill(this.store.isDark))
          .border({ width: 0.7, color: ThemeTokens.borderColor(this.store.isDark) })
          .shadow({
            radius: 16,
            color: this.store.isDark ? '#4C000000' : '#1A000000',
            offsetX: 0,
            offsetY: 6
          })
        }
        .width('100%')
        .padding({ left: 16, right: 16 })
        .justifyContent(FlexAlign.Center)
        .position({ left: 0, top: this.insets.statusBarVp + (this.store.inAppNotifyVisible ? 88 : 12) })
        .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(ThemeTokens.screenBg(this.store.isDark))
  }
}
