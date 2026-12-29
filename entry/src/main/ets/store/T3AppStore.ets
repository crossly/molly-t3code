import { common, ConfigurationConstant, Want } from '@kit.AbilityKit';
import { webview } from '@kit.ArkWeb';
import { fileIo } from '@kit.CoreFileKit';
import { http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppLifecycleState } from '../common/AppLifecycleState';
import { APP_PROTOCOL_VERSION, APP_VERSION_NAME } from '../common/AppVersion';
import { AppLanguage, I18n, LanguagePreference } from '../common/I18n';
import { AccentPreset } from '../common/ThemeTokens';
import {
  AuthTokenScheme,
  CloudAccountState,
  ComposerAttachment,
  ConnectionMethod,
  DiagnosticEvent,
  DiffFile,
  DiffLine,
  EnvironmentProfile,
  EnvironmentRoute,
  FileEntry,
  GitStatusInfo,
  HostBrowseDirEntry,
  HostBrowseDirResult,
  HostDirEntry,
  InspectorPaneTab,
  InteractionMode,
  IssueItem,
  LaunchThreadOptions,
  ModelOption,
  NewThreadSubView,
  normalizeReasoningEffort,
  PendingApprovalOption,
  PendingBackgroundTask,
  PendingQuestionOption,
  PendingRuntimeRequest,
  PendingUserQuestion,
  PreviewTarget,
  ProjectBranchesResult,
  ProjectBranchRef,
  ProjectClonePhase,
  ProjectCloneState,
  ProjectInfo,
  PrRoutingMode,
  PullRequestItem,
  QueuedMessage,
  ReasoningEffort,
  RelayEnvironmentRecord,
  RelayHostRequestItem,
  ReviewComment,
  RouteKind,
  RouteSource,
  RuntimeMode,
  ServerProviderInfo,
  SubagentThreadRecord,
  TerminalSession,
  ThreadMessageItem,
  ThreadStatus,
  ThreadSummary,
  TodoItem,
  ToolCallDetail,
  ToolRunStatus,
  UsageAccessNotice,
  UsageBreakdownRow,
  UsageDailyPoint,
  UsageLimitItem,
  WorkflowRunItem,
  WorkspaceTabId
} from '../model/T3Models';
import { BackgroundKeepAliveService, KeepAliveActiveMode, KeepAliveStatusUpdate } from '../protocol/BackgroundKeepAliveService';
import { DpopSigner, PersistedDpopKeyPair } from '../protocol/DpopSigner';
import { DiscoveredLanHost, LanDiscovery } from '../protocol/LanDiscovery';
import { NetworkMonitor } from '../protocol/NetworkMonitor';
import { NotificationService, ThreadNotificationKind } from '../protocol/NotificationService';
import { PairingParser } from '../protocol/PairingParser';
import {
  ClerkSignInStepResult,
  DeleteAccountResult,
  EmailOtpPrepareResult,
  OAuthStartResult,
  OAuthStrategy,
  T3_WEB_APP_URL,
  T3CloudClient
} from '../protocol/T3CloudClient';
import { T3RpcClient } from '../protocol/T3RpcClient';
import { PRIVACY_POLICY_VERSION } from '../components/PrivacyDialog';
import { prewarmMarkdownTexts } from '../components/MarkdownView';
import { CachedCollectionDiskEntry, CachedThreadDiskEntry, DiskCacheStore } from './DiskCacheStore';
import { AppearanceMode, AppSettings, SettingsStore } from './SettingsStore';

const DOMAIN = 0x0003;
const TAG = 'T3AppStore';
const DEFAULT_VISIBLE_TURNS = 5;
const MAX_INITIAL_WINDOW_ITEMS = 40;
const LOAD_EARLIER_ITEM_CAP = 35;
const FALLBACK_ITEM_WINDOW = 25;
const PR_ISSUE_CACHE_FRESH_MS = 300000;
const DELTA_FLUSH_INTERVAL_MS = 65;
const PROJECTION_COALESCE_INTERVAL_MS = 60;
const SCROLL_IDLE_SAFETY_MS = 450;

interface PendingTextDelta {
  threadId: string;
  target: string;
  targetId: string;
  mirrorId: string;
  isToolReasoning: boolean;
  text: string;
  done: boolean;
}

interface TailWindowSlice {
  startIdx: number;
  hiddenTurns: number;
  hiddenItems: number;
}

interface CachedAssetUrlEntry {
  url: string;
  expiresAt: number;
}

interface GalleryCandidate {
  kind: 'attachment' | 'markdown' | 'tool_image';
  raw: string;
  attachmentId: string;
  fileName: string;
  mimeType: string;
  caption: string;
  toolItemId: string;
  toolImageIndex: number;
}

export interface LinkedThreadVisual {
  threadId: string;
  faviconUrl: string;
  emoji: string;
}

export type ThreadFilterKind = 'all' | 'working' | 'attention' | 'pinned' | 'archived';

export class ThreadListRowItem {
  kind: 'header' | 'thread' = 'thread';
  key: string = '';
  groupKey: string = '';
  projectId: string = '';
  projectName: string = '';
  headerCount: number = 0;
  workingCount: number = 0;
  attentionCount: number = 0;
  collapsed: boolean = false;
  groupStatus: ThreadStatus = 'idle';
  isFirstInGroup: boolean = false;
  isLastInGroup: boolean = false;
  thread: ThreadSummary | null = null;
}

interface ProjectThreadGroupBucket {
  groupKey: string;
  projectId: string;
  projectName: string;
  threads: ThreadSummary[];
  workingCount: number;
  attentionCount: number;
  maxUpdatedAtMs: number;
}

@ObservedV2
export class T3AppStore {
  private static _instance: T3AppStore | null = null;

  static instance(): T3AppStore {
    if (T3AppStore._instance === null) {
      T3AppStore._instance = new T3AppStore();
    }
    return T3AppStore._instance;
  }

  // Lifecycle & theme
  @Trace ready: boolean = false;
  @Trace isDark: boolean = true;
  @Trace language: AppLanguage = 'en';
  @Trace settings: AppSettings = new AppSettings();

  // Workspace navigation (mirrors Android T3 Code)
  @Trace activeTab: WorkspaceTabId = 'threads';
  @Trace sharedPrIssueTab: 'pullRequests' | 'issues' = 'pullRequests';
  @Trace mobileDetailOpen: boolean = false;
  @Trace sidebarExpanded: boolean = false;
  @Trace inspectorOpen: boolean = false;
  @Trace inspectorTab: InspectorPaneTab = 'diffs';

  // Filters & search
  @Trace searchBarOpen: boolean = false;
  @Trace filtersBarOpen: boolean = false;
  @Trace threadFilter: ThreadFilterKind = 'all';
  @Trace selectedProjectId: string = '';
  @Trace searchQuery: string = '';
  @Trace prSearchQuery: string = '';
  @Trace issueSearchQuery: string = '';
  @Trace prFilterState: 'all' | 'open' | 'draft' | 'merged' | 'closed' = 'all';
  @Trace issueFilterState: 'all' | 'open' | 'in_progress' | 'closed' = 'all';
  @Trace threadListRevision: number = 0;

  // Selections
  @Trace activeEnvironmentId: string = '';
  @Trace selectedThreadId: string = '';
  @Trace selectedPrId: string = '';
  @Trace selectedIssueId: string = '';
  @Trace selectedFilePath: string = '';
  @Trace selectedFileContent: string = '';

  // Entities
  @Trace environments: EnvironmentProfile[] = [];
  @Trace projects: ProjectInfo[] = [];
  @Trace projectClones: ProjectCloneState[] = [];
  @Trace projectCloneRevision: number = 0;
  @Trace threads: ThreadSummary[] = [];
  @Trace archivedThreads: ThreadSummary[] = [];
  @Trace isLoadingArchivedThreads: boolean = false;
  @Trace archivedThreadsLoaded: boolean = false;
  @Trace archivedThreadsError: string = '';
  private archivedFetchSeq: number = 0;
  private archivedProjectNamesById: Map<string, string> = new Map();
  @Trace currentMessages: ThreadMessageItem[] = [];
  @Trace hiddenTurnCount: number = 0;
  @Trace hiddenMessageCount: number = 0;
  @Trace totalMessageCount: number = 0;
  @Trace timelineWindowVersion: number = 0;
  @Trace hasMoreRemoteHistory: boolean = false;
  @Trace isLoadingRemoteHistory: boolean = false;
  @Trace currentQueue: QueuedMessage[] = [];
  @Trace pendingRequests: PendingRuntimeRequest[] = [];
  @Trace backgroundTasks: PendingBackgroundTask[] = [];
  @Trace isStoppingBackgroundTasks: boolean = false;
  @Trace isRespondingRequest: boolean = false;
  @Trace streamRevision: number = 0;
  @Trace files: FileEntry[] = [];
  @Trace diffs: DiffFile[] = [];
  @Trace isLoadingDiffs: boolean = false;
  @Trace diffSourceTitle: string = '';
  @Trace diffError: string = '';
  @Trace gitStatus: GitStatusInfo = new GitStatusInfo();
  @Trace terminalStatus: string = 'idle';
  @Trace terminalError: string = '';
  @Trace terminalCwd: string = '';
  @Trace terminalRevision: number = 0;
  @Trace previewActiveUrl: string = '';
  @Trace isLoadingPreviews: boolean = false;
  @Trace pullRequests: PullRequestItem[] = [];
  @Trace isLoadingPrs: boolean = false;
  @Trace isLoadingPrDetail: boolean = false;
  @Trace prError: string = '';
  @Trace prStatusHint: string = '';
  @Trace issues: IssueItem[] = [];
  @Trace isLoadingIssues: boolean = false;
  @Trace isLoadingIssueDetail: boolean = false;
  @Trace issueError: string = '';
  @Trace issueStatusHint: string = '';
  @Trace workflows: WorkflowRunItem[] = [];
  @Trace models: ModelOption[] = [];
  @Trace usageLimits: UsageLimitItem[] = [];
  @Trace usagePeriodDays: number = 7;
  @Trace usageTab: 'cost' | 'tokens' | 'limits' = 'cost';
  @Trace isLoadingUsage: boolean = false;
  @Trace usageError: string = '';
  @Trace usageReadAt: string = '';
  @Trace usagePricingStatus: string = '';
  @Trace usageTotalCostUsd: number = 0;
  @Trace usageCacheSavingsUsd: number = 0;
  @Trace usageTotalTokens: number = 0;
  @Trace usageInputTokens: number = 0;
  @Trace usageCachedInputTokens: number = 0;
  @Trace usageCacheWriteTokens: number = 0;
  @Trace usageOutputTokens: number = 0;
  @Trace usageReasoningTokens: number = 0;
  @Trace usageTotalSessions: number = 0;
  @Trace usageTotalRecords: number = 0;
  @Trace usageDailySeries: UsageDailyPoint[] = [];
  @Trace usageProviderBreakdown: UsageBreakdownRow[] = [];
  @Trace usageModelBreakdown: UsageBreakdownRow[] = [];
  @Trace usageAccessRequests: UsageAccessNotice[] = [];
  @Trace usageEnabled: boolean = false;
  @Trace usageConfigKnown: boolean = false;
  @Trace usageDisabledProviders: string[] = [];
  @Trace usageLimitsAccessNeeded: boolean = false;
  @Trace usageLimitsUnavailableReason: string = '';
  @Trace terminals: TerminalSession[] = [];
  @Trace previews: PreviewTarget[] = [];
  @Trace diagnostics: DiagnosticEvent[] = [];

  // Composer state (with native image + file attachments)
  @Trace composerText: string = '';
  @Trace composerAttachments: ComposerAttachment[] = [];
  @Trace composerAttachmentMenuOpen: boolean = false;
  @Trace isPairingBusy: boolean = false;
  @Trace pairingError: string = '';
  @Trace pendingDeepLinkPairingUrl: string = '';
  @Trace pendingPairHostPrefill: string = '';
  @Trace pendingPairLabelPrefill: string = '';

  // LAN auto-discovery state
  @Trace discoveredLanHosts: DiscoveredLanHost[] = [];
  @Trace isScanningLan: boolean = false;
  @Trace localDeviceIp: string = '';

  // Sheets & Overlays
  @Trace showAccountSheet: boolean = false;
  @Trace showConnectionsSheet: boolean = false;
  @Trace showNewThreadSheet: boolean = false;
  @Trace newThreadSheetSubView: NewThreadSubView = 'main';
  @Trace newThreadSubViewStack: NewThreadSubView[] = [];
  @Trace showModelPickerSheet: boolean = false;
  @Trace showQueueSheet: boolean = false;
  @Trace showDiagnosticsSheet: boolean = false;
  @Trace showSubagentsSheet: boolean = false;
  @Trace privacyAccepted: boolean = false;
  @Trace showPrivacyDialog: boolean = false;
  private postConsentInitialized: boolean = false;
  private deferredConsentDeepLink: string = '';
  private deferredConsentNotifyThreadId: string = '';
  private deferredConsentNotifyEnvId: string = '';

  // Subagent Navigation & Family Tree State
  @Trace currentThreadSubagents: SubagentThreadRecord[] = [];
  @Trace threadNavStack: string[] = [];
  @Trace activeSubagentParentId: string = '';
  @Trace activeSubagentParentTitle: string = ''
  @Trace isLoadingSubagentFamily: boolean = false;

  // Native Host Directory & File Browser Sheet State
  @Trace folderBrowserVisible: boolean = false;
  @Trace folderBrowserRootPath: string = '';
  @Trace folderBrowserSubPath: string = '';
  @Trace folderBrowserEntries: HostDirEntry[] = [];
  @Trace folderBrowserTruncated: boolean = false;
  @Trace folderBrowserLoading: boolean = false;
  @Trace folderBrowserError: string = '';
  @Trace folderBrowserPreviewFile: string = '';
  @Trace folderBrowserPreviewContent: string = '';
  @Trace folderBrowserPreviewLoading: boolean = false;
  @Trace folderBrowserPreviewTruncated: boolean = false;
  private folderBrowserSeq: number = 0;

  // T3 Account & T3 Connect Cloud State
  @Trace cloudAccount: CloudAccountState = new CloudAccountState();
  @Trace relayEnvironments: RelayEnvironmentRecord[] = [];
  @Trace relayHostRequests: RelayHostRequestItem[] = [];
  @Trace isCloudSyncing: boolean = false;
  @Trace connectingRelayEnvId: string = '';

  // Host 1-Tap Device Approval State (connect_approval_pending auto-poll)
  @Trace awaitingApprovalActive: boolean = false;
  @Trace awaitingApprovalHost: string = '';
  @Trace awaitingApprovalUrl: string = '';
  @Trace awaitingApprovalCode: string = '';
  private approvalPollTimer: number = -1;

  // Full-Screen Image Lightbox Gallery State
  @Trace lightboxImageUrl: string = '';
  @Trace lightboxCaption: string = '';
  @Trace lightboxImages: string[] = [];
  @Trace lightboxCaptions: string[] = [];
  @Trace lightboxIndex: number = 0;

  // Full-screen In-App Web Preview (host offline HTML files, localhost dev servers, LAN web pages)
  @Trace webPreviewVisible: boolean = false;
  @Trace webPreviewTitle: string = '';
  @Trace webPreviewSubtitle: string = '';
  @Trace webPreviewUrl: string = '';
  @Trace webPreviewLoading: boolean = false;
  @Trace webPreviewError: string = '';
  private webPreviewSeq: number = 0;
  @Trace isProbingRoutes: boolean = false;
  @Trace switchingRouteUrl: string = '';
  @Trace isLoadingThread: boolean = false;
  @Trace threadLoadProgressText: string = '';
  @Trace threadLoadError: string = '';
  private threadLoadSeq: number = 0;
  @Trace isSyncingShell: boolean = false;

  // Native HarmonyOS Notification System & In-App Cross-Thread Banner State
  @Trace systemNotificationsGranted: boolean = false;
  @Trace keepAliveMode: KeepAliveActiveMode = 'off';
  @Trace keepAliveDetail: string = '';
  @Trace inAppNotifyVisible: boolean = false;
  @Trace inAppNotifyThreadId: string = '';
  @Trace inAppNotifyEnvId: string = '';
  @Trace inAppNotifyKind: ThreadNotificationKind = 'completed';
  @Trace inAppNotifyTitle: string = '';
  @Trace inAppNotifyBody: string = '';
  @Trace inAppNotifyProject: string = '';
  private inAppNotifyTimer: number = -1;
  private readonly notificationService: NotificationService = new NotificationService();
  private readonly keepAliveService: BackgroundKeepAliveService = new BackgroundKeepAliveService();
  private lastNotifiedStatusByThread: Map<string, ThreadStatus> = new Map();
  private lastNotifySentAtByThread: Map<string, number> = new Map();
  private notifiedRequestIds: Set<string> = new Set();
  private locallyInterruptedAtByThread: Map<string, number> = new Map();
  private liveShellBaselineSynced: boolean = false;
  private pendingNotificationThreadId: string = '';
  private lastBackgroundedAtMs: number = 0;
  private lastResumedFromBgAtMs: number = 0;
  @Trace isRefreshingList: boolean = false;
  @Trace connectionEpoch: number = 0;
  @Trace faviconCacheRevision: number = 0;
  private envEpoch: number = 0;
  private lanPrefetchTimer: number = -1;
  isSplitViewport: boolean = false;
  private shellStreamAcked: boolean = false;
  private shellResumeFallbackTimer: number = -1;
  private threadResumeFallbackTimer: number = -1;
  private threadStreamAcked: boolean = false;
  private lastThreadStreamFrameAtMs: number = 0;
  private activeThreadStaleWatchdog: number = -1;
  private threadStreamExitRetryTimer: number = -1;
  private shellStreamExitRetryTimer: number = -1;
  private threadStreamExitRetries: number = 0;
  private shellStreamExitRetries: number = 0;
  private threadResyncSeq: number = 0;
  private shellResyncSeq: number = 0;
  private lastStaleReconciledSeqByThread: Map<string, number> = new Map();
  private diskCache: DiskCacheStore = new DiskCacheStore();
  private threadDiskSaveTimers: Map<string, number> = new Map();
  private pendingSelectWorkTimer: number = -1;
  private pendingFamilyTimer: number = -1;
  private pendingWorkspaceHydrateTimer: number = -1;
  private deferredUnsubscribeTimer: number = -1;
  private cachedThreadRows: ThreadListRowItem[] = [];
  private assetUrlCache: Map<string, CachedAssetUrlEntry> = new Map();
  private faviconUrlCache: Map<string, string> = new Map();
  private failedFaviconUrls: Set<string> = new Set();
  private inflightFaviconPromises: Map<string, Promise<string>> = new Map();
  private localImageCache: Map<string, string> = new Map();
  // Persistent disk image cache index (filesDir/molly_img_cache): hash16 -> file:// URI (LRU ordered)
  private imageDiskUriByHash: Map<string, string> = new Map();
  private inFlightImageDownloads: Map<string, Promise<string>> = new Map();
  private imageDiskDirPath: string = '';
  private imageDiskIndexLoaded: boolean = false;
  // O(1) indexed entity caches & memoized thread shelves (100x faster hot-path renders)
  private projectsById: Map<string, ProjectInfo> = new Map();
  private threadsById: Map<string, ThreadSummary> = new Map();
  private allThreadsById: Map<string, ThreadSummary> = new Map();
  private subagentsByParentId: Map<string, SubagentThreadRecord[]> = new Map();
  private providersById: Map<string, ServerProviderInfo> = new Map();
  private modelsByProvAndId: Map<string, ModelOption> = new Map();
  private modelsByIdOnly: Map<string, ModelOption> = new Map();
  private lastShellFingerprint: number = 0;
  private cachedFilterKey: string = '';
  private cachedFilteredRef: ThreadSummary[] | null = null;
  private cachedFilteredThreads: ThreadSummary[] = [];
  private collapsedProjectGroups: Set<string> = new Set();
  private cachedPrFilterKey: string = '';
  private cachedPrRef: PullRequestItem[] | null = null;
  private cachedFilteredPrs: PullRequestItem[] = [];
  private cachedIssueFilterKey: string = '';
  private cachedIssueRef: IssueItem[] | null = null;
  private cachedFilteredIssues: IssueItem[] = [];
  private inflightPrFetch: Promise<void> | null = null;
  private inflightPrFilterKey: string = '';
  private inflightIssueFetch: Promise<void> | null = null;
  private inflightIssueFilterKey: string = '';
  private prFetchSeq: number = 0;
  private issueFetchSeq: number = 0;
  private prDetailSeq: number = 0;
  private issueDetailSeq: number = 0;
  private lastPrFetchAt: number = 0;
  private lastPrFilterKey: string = '';
  private lastIssueFetchAt: number = 0;
  private lastIssueFilterKey: string = '';
  private shellCachePersistTimer: number = -1;
  private pendingShellCacheEnvId: string = '';
  private bgStopRefreshTimer: number = -1;
  private prSearchTimer: number = -1;
  private issueSearchTimer: number = -1;
  private reconnectFailCount: number = 0;
  private isRecoveringAuth: boolean = false;
  private lastAuthRecoveryMs: number = 0;
  private lastTokenRenewMs: number = 0;
  private shellResyncInFlight: boolean = false;
  private shellResyncPendingAfterInFlight: boolean = false;
  private lastShellResyncAt: number = 0;
  private threadResyncInFlight: boolean = false;
  private threadResyncPendingAfterInFlight: boolean = false;
  private lastThreadResyncAt: number = 0;
  // Official Protocol v2 real-time sequence cursors & raw projections for <5ms in-place WS delta reduction
  private shellSequence: number = 0;
  private shellEventLogId: string = '';
  private threadStreamThreadId: string = '';
  private rawProjectionByThread: Map<string, Record<string, Object>> = new Map();
  private threadSequenceById: Map<string, number> = new Map();
  private threadEventLogIdById: Map<string, string> = new Map();
  private hasMoreHistoryByThread: Map<string, boolean> = new Map();
  private activeRunIdByThread: Map<string, string> = new Map();
  private threadFallbackTimer: number = -1;
  private userPinnedRelayUrl: string = '';

  // Edit & Revert (checkpoint.rollback) interactive state
  @Trace revertModalItem: ThreadMessageItem | null = null;
  @Trace revertModalEditAfter: boolean = true;
  @Trace revertModalRestoreFiles: boolean = true;
  @Trace isRevertingCheckpoint: boolean = false;
  @Trace editingRevertedHint: string = '';

  private cloudClient: T3CloudClient = new T3CloudClient();
  private dpopSigner: DpopSigner = new DpopSigner();
  private pendingOAuthClientToken: string = '';
  private pendingOAuthSignInId: string = '';
  private completingOAuthInFlight: boolean = false;

  private lastSendThreadId: string = '';
  private lastSendFingerprint: string = '';
  private lastSendAtMs: number = 0;

  // Native HarmonyOS PromptAction toast presenter (registered by Index.ets via UIContext)
  private toastPresenter: ((message: string, isError: boolean) => void) | null = null;
  private pendingEarlyToastMessage: string = '';
  private pendingEarlyToastIsError: boolean = false;

  // Internal caches & transport
  private uiContext: common.UIAbilityContext | null = null;
  private settingsStore: SettingsStore = new SettingsStore();
  private rpcClient: T3RpcClient | null = null;
  private themeListener: ((isDark: boolean) => void) | null = null;
  private handAdaptiveListener: ((enabled: boolean) => void) | null = null;
  private accountSheetBackHandler: (() => boolean) | null = null;
  private connectionsSheetBackHandler: (() => boolean) | null = null;
  private shellStreamId: string = '';
  private threadStreamId: string = '';
  private terminalStreamId: string = '';
  private localServersStreamId: string = '';
  private projectClonesStreamId: string = '';
  private projectCloneOptimisticAt: Map<string, number> = new Map();
  private terminalThreadId: string = '';
  private terminalIdActive: string = 'default';
  private terminalRawBuffer: string = '';
  private diffFetchSeq: number = 0;
  private messagesByThread: Map<string, ThreadMessageItem[]> = new Map();
  private pendingOptimisticByThread: Map<string, ThreadMessageItem[]> = new Map();
  private queuedByThread: Map<string, QueuedMessage[]> = new Map();
  private pendingRequestsByThread: Map<string, PendingRuntimeRequest[]> = new Map();
  private backgroundTasksByThread: Map<string, PendingBackgroundTask[]> = new Map();
  private expandedTimelineKeys: Set<string> = new Set();
  private draftsByThread: Map<string, string> = new Map();
  private fileContents: Map<string, string> = new Map();
  private networkMonitor: NetworkMonitor = new NetworkMonitor();
  private draftFlushTimer: number = -1;
  private threadResyncTimer: number = -1;
  private shellResyncTimer: number = -1;
  private msgCounter: number = 1000;
  // Turn-based tail windowing + scroll-idle freeze + streaming/event coalescing state
  private windowAnchorItemId: string = '';
  private windowShowAll: boolean = false;
  private isTimelineScrolling: boolean = false;
  private scrollIdleSafetyTimer: number = -1;
  private pendingDeltaFrames: Map<string, PendingTextDelta> = new Map();
  private deltaFlushTimer: number = -1;
  private pendingProjectionApplyThreadId: string = '';
  private projectionApplyTimer: number = -1;
  private deferredWindowSyncThreadId: string = '';

  setThemeChangeListener(cb: ((isDark: boolean) => void) | null): void {
    this.themeListener = cb;
  }

  setHandAdaptiveListener(cb: ((enabled: boolean) => void) | null): void {
    this.handAdaptiveListener = cb;
  }

  setToastPresenter(cb: ((message: string, isError: boolean) => void) | null): void {
    this.toastPresenter = cb;
    if (cb !== null && this.pendingEarlyToastMessage.length > 0) {
      const msg = this.pendingEarlyToastMessage;
      const isErr = this.pendingEarlyToastIsError;
      this.pendingEarlyToastMessage = '';
      this.pendingEarlyToastIsError = false;
      cb(msg, isErr);
    }
  }

  setAccountSheetBackHandler(cb: (() => boolean) | null): void {
    this.accountSheetBackHandler = cb;
  }

  handleAccountSheetBack(): boolean {
    return this.accountSheetBackHandler !== null ? this.accountSheetBackHandler() : false;
  }

  setConnectionsSheetBackHandler(cb: (() => boolean) | null): void {
    this.connectionsSheetBackHandler = cb;
  }

  handleConnectionsSheetBack(): boolean {
    return this.connectionsSheetBackHandler !== null ? this.connectionsSheetBackHandler() : false;
  }

  getAbilityContext(): common.UIAbilityContext | null {
    return this.uiContext;
  }

  initFast(ctx: common.UIAbilityContext): void {
    this.uiContext = ctx;
    this.settingsStore.init(ctx);
    this.diskCache.init(ctx);
    this.notificationService.init(ctx);
    this.initPersistentImageCacheIndex(ctx);
    this.dpopSigner.configureStorage(
      (): PersistedDpopKeyPair | null => this.settingsStore.loadDpopKeyPair(),
      (pair: PersistedDpopKeyPair): void => this.settingsStore.saveDpopKeyPair(pair)
    );

    this.settings = this.settingsStore.loadSettings();
    const acceptedVer = this.settingsStore.loadPrivacyAcceptedVersion();
    this.privacyAccepted = acceptedVer === PRIVACY_POLICY_VERSION;
    this.showPrivacyDialog = !this.privacyAccepted;
    this.cloudAccount = this.settingsStore.loadCloudAccount();
    this.draftsByThread = this.settingsStore.loadDrafts();
    I18n.init(this.settings.language);
    this.language = I18n.language();
    if (this.settings.appearance === 'light') {
      this.isDark = false;
    } else if (this.settings.appearance === 'dark') {
      this.isDark = true;
    }

    const savedEnvs = this.settingsStore.loadEnvironments();
    this.environments = savedEnvs;
    this.projects = [];
    this.projectClones = [];
    this.projectCloneOptimisticAt.clear();
    this.threads = [];
    this.archivedThreads = [];
    this.isLoadingArchivedThreads = false;
    this.archivedThreadsLoaded = false;
    this.archivedThreadsError = '';
    this.archivedProjectNamesById.clear();
    this.messagesByThread = new Map();
    this.queuedByThread = new Map();
    this.files = [];
    this.fileContents = new Map();
    this.diffs = [];
    this.gitStatus = new GitStatusInfo();
    this.pullRequests = [];
    this.issues = [];
    this.workflows = [];
    this.models = [];
    this.usageLimits = [];
    this.terminals = [];
    this.previews = [];

    this.addDiagnostic('info', 'boot', 'Molly T3 initialized (Protocol v2 + ES256 DPoP + LAN Discovery)');
  }

  async initDeferred(): Promise<void> {
    this.ready = true;
    if (!this.privacyAccepted) {
      this.showPrivacyDialog = true;
      this.addDiagnostic('info', 'privacy', 'Awaiting user privacy consent before network & sensor initialization');
      return;
    }
    await this.startAfterPrivacyConsent();
  }

  private async startAfterPrivacyConsent(): Promise<void> {
    if (this.postConsentInitialized || !this.privacyAccepted) {
      return;
    }
    this.postConsentInitialized = true;
    if (this.uiContext !== null) {
      this.keepAliveService.init(this.uiContext, (u: KeepAliveStatusUpdate) => {
        this.keepAliveMode = u.mode;
        this.keepAliveDetail = u.detail;
        this.addDiagnostic(u.mode === 'failed' ? 'warn' : 'info', 'keepalive', `${u.mode}: ${u.detail || 'stopped'}`);
      });
    }
    this.refreshSystemNotificationStatus();
    this.localDeviceIp = LanDiscovery.getDeviceIpv4();
    this.syncBackgroundKeepAliveState('foreground');
    // Pre-warm ES256 P-256 DPoP keypair asynchronously
    this.dpopSigner.ensureInitialized().catch((err: Error) => {
      this.addDiagnostic('warn', 'dpop', `DPoP prewarm warning: ${err.message}`);
    });

    const savedActive = this.settingsStore.loadActiveEnvId();
    let initialTarget: EnvironmentProfile | null = null;
    if (savedActive.length > 0) {
      const candidate = this.findEnvironment(savedActive);
      if (candidate !== null && candidate.enabled) {
        initialTarget = candidate;
      }
    }
    if (initialTarget === null) {
      for (let i = 0; i < this.environments.length; i++) {
        if (this.environments[i].enabled) {
          initialTarget = this.environments[i];
          break;
        }
      }
    }
    if (initialTarget !== null) {
      this.switchEnvironment(initialTarget.id);
    } else {
      // No saved host yet — scan LAN automatically so user sees their Mac immediately
      this.scanLanHosts().catch((_e: Error) => {});
    }
    if (this.cloudAccount.isSignedIn) {
      this.refreshCloudRelayState();
    }
    this.startNetworkObserver();
    if (this.handAdaptiveListener !== null && this.settings.handAdaptive) {
      this.handAdaptiveListener(true);
    }
    if (this.deferredConsentDeepLink.length > 0) {
      const pendingUri = this.deferredConsentDeepLink;
      this.deferredConsentDeepLink = '';
      this.handleDeepLink(pendingUri);
    }
    if (this.deferredConsentNotifyThreadId.length > 0) {
      const pendingTid = this.deferredConsentNotifyThreadId;
      const pendingEid = this.deferredConsentNotifyEnvId;
      this.deferredConsentNotifyThreadId = '';
      this.deferredConsentNotifyEnvId = '';
      this.openThreadFromNotification(pendingTid, pendingEid);
    }
  }

  acceptPrivacyPolicy(): void {
    this.privacyAccepted = true;
    this.showPrivacyDialog = false;
    this.settingsStore.savePrivacyAcceptedVersion(PRIVACY_POLICY_VERSION);
    this.addDiagnostic('info', 'privacy', `Privacy policy v${PRIVACY_POLICY_VERSION} accepted`);
    this.startAfterPrivacyConsent().catch((_e: Error) => {});
  }

  declinePrivacyPolicy(): void {
    this.addDiagnostic('info', 'privacy', 'User declined privacy policy; exiting cleanly');
    if (this.uiContext !== null) {
      try {
        this.uiContext.terminateSelf().catch((_e: Error) => {});
      } catch (_e) {}
    }
  }

  withdrawPrivacyConsent(): void {
    this.privacyAccepted = false;
    this.postConsentInitialized = false;
    this.settingsStore.savePrivacyAcceptedVersion('');
    this.networkMonitor.stop();
    this.keepAliveService.stop().catch((_e: Error) => {});
    this.cancelApprovalWait();
    this.lanPrefetchTimer = this.clearTimer(this.lanPrefetchTimer);
    this.shellResyncTimer = this.clearTimer(this.shellResyncTimer);
    this.threadResyncTimer = this.clearTimer(this.threadResyncTimer);
    this.shellResumeFallbackTimer = this.clearTimer(this.shellResumeFallbackTimer);
    this.threadResumeFallbackTimer = this.clearTimer(this.threadResumeFallbackTimer);
    this.activeThreadStaleWatchdog = this.clearIntervalTimer(this.activeThreadStaleWatchdog);
    this.threadStreamExitRetryTimer = this.clearTimer(this.threadStreamExitRetryTimer);
    this.shellStreamExitRetryTimer = this.clearTimer(this.shellStreamExitRetryTimer);
    this.threadFallbackTimer = this.clearTimer(this.threadFallbackTimer);
    this.threadResyncSeq++;
    this.shellResyncSeq++;
    this.threadResyncInFlight = false;
    this.threadResyncPendingAfterInFlight = false;
    this.shellResyncInFlight = false;
    this.shellResyncPendingAfterInFlight = false;
    this.lastStaleReconciledSeqByThread.clear();
    this.clearPendingSelectionTimers();
    this.dismissInAppNotification();
    if (this.rpcClient !== null) {
      this.rpcClient.disconnect();
      this.rpcClient = null;
    }
    const active = this.activeEnvironment();
    if (active !== null) {
      active.status = 'offline';
      active.statusMessage = '';
    }
    this.isSyncingShell = false;
    if (this.handAdaptiveListener !== null) {
      this.handAdaptiveListener(false);
    }
    this.showAccountSheet = false;
    this.showConnectionsSheet = false;
    this.showNewThreadSheet = false;
    this.showModelPickerSheet = false;
    this.showQueueSheet = false;
    this.showDiagnosticsSheet = false;
    this.showSubagentsSheet = false;
    this.folderBrowserVisible = false;
    this.webPreviewVisible = false;
    this.lightboxImageUrl = '';
    this.lightboxImages = [];
    this.inspectorOpen = false;
    this.revertModalItem = null;
    this.composerAttachmentMenuOpen = false;
    this.showPrivacyDialog = true;
    this.addDiagnostic('info', 'privacy', 'Privacy consent withdrawn; network & sensors paused');
  }

  hasActiveBackgroundWork(): boolean {
    for (let i = 0; i < this.threads.length; i++) {
      if (this.threads[i].status === 'working') {
        return true;
      }
    }
    for (let i = 0; i < this.projectClones.length; i++) {
      if (this.projectClones[i].phase === 'running') {
        return true;
      }
    }
    return this.backgroundTasks.length > 0 || this.backgroundTasksByThread.size > 0;
  }

  private syncBackgroundKeepAliveState(trigger: 'toggle' | 'foreground' | 'background' | 'work_change'): void {
    if (!this.privacyAccepted || !this.settings.backgroundKeepAlive) {
      if (this.keepAliveMode !== 'off') {
        this.keepAliveService.stop().catch((_e: Error) => {});
      }
      return;
    }
    const activeWork = this.hasActiveBackgroundWork();
    if (activeWork) {
      if (trigger === 'background') {
        this.keepAliveService.ensureOnBackground().catch((_e: Error) => {});
      } else if (
        this.keepAliveMode !== 'task_keeping' &&
        this.keepAliveMode !== 'data_transfer' &&
        this.keepAliveMode !== 'requesting'
      ) {
        this.keepAliveService.start().catch((_e: Error) => {});
      }
    } else {
      if (this.keepAliveMode !== 'off') {
        this.keepAliveService.stop().catch((_e: Error) => {});
      }
      this.keepAliveDetail = I18n.text(
        '已待命 · 仅在有运行中任务时自动启用保活',
        'Standby · Activates only while tasks are running'
      );
    }
  }

  private startNetworkObserver(): void {
    let initialNetEventIgnored = false;
    this.networkMonitor.start({
      onOffline: () => {
        initialNetEventIgnored = true;
        this.addDiagnostic('warn', 'net', 'Network went offline');
      },
      onOnline: () => {
        this.localDeviceIp = LanDiscovery.getDeviceIpv4();
        // HarmonyOS netAvailable fires immediately on register(); ignore that synthetic cold-start callback
        // so we never tear down the in-flight primary LAN WebSocket handshake!
        if (!initialNetEventIgnored) {
          initialNetEventIgnored = true;
          return;
        }
        this.addDiagnostic('info', 'net', 'Network restored — reconnecting');
        const active = this.activeEnvironment();
        if (active !== null && active.enabled) {
          if (active.status !== 'connected' && active.status !== 'connecting') {
            this.connectToEnvironment(active);
          } else if (active.status === 'connected' && this.rpcClient !== null) {
            // Verify seemingly-connected socket is not a half-open zombie & reconcile any open thread!
            this.rpcClient.verifyAliveOrReconnect();
            this.recoverSelectedThreadSyncOnResume();
          }
        }
      },
      onPathChanged: () => {
        this.localDeviceIp = LanDiscovery.getDeviceIpv4();
        const active = this.activeEnvironment();
        if (active !== null && active.enabled) {
          const onRelay = this.isRelayUrl(active.hostUrl) || active.connectionMethod === 'relay';
          if (active.status !== 'connected' || onRelay) {
            this.addDiagnostic('info', 'net', onRelay ? 'Network path changed while on relay — checking local LAN routes' : 'Network path changed — probing alternate routes');
            this.probeAllRoutesForEnvironment(active.id, true, true);
          } else if (this.rpcClient !== null) {
            // 5G / VPN / Wi-Fi handoff while socket thinks it's connected: actively probe liveness + reconcile open thread
            this.addDiagnostic('info', 'net', 'Network path changed — probing live socket & reconciling open thread');
            this.rpcClient.verifyAliveOrReconnect();
            this.recoverSelectedThreadSyncOnResume();
          }
        }
      }
    });
  }

  private clearTimer(timerId: number): number {
    if (timerId !== -1) {
      clearTimeout(timerId);
    }
    return -1;
  }

  private clearIntervalTimer(timerId: number): number {
    if (timerId !== -1) {
      clearInterval(timerId);
    }
    return -1;
  }

  private clearPendingSelectionTimers(): void {
    this.pendingSelectWorkTimer = this.clearTimer(this.pendingSelectWorkTimer);
    this.pendingFamilyTimer = this.clearTimer(this.pendingFamilyTimer);
    this.pendingWorkspaceHydrateTimer = this.clearTimer(this.pendingWorkspaceHydrateTimer);
    this.deferredUnsubscribeTimer = this.clearTimer(this.deferredUnsubscribeTimer);
  }

  destroy(): void {
    this.networkMonitor.stop();
    this.keepAliveService.destroy();
    this.cancelApprovalWait();
    if (this.draftFlushTimer !== -1) {
      clearTimeout(this.draftFlushTimer);
      this.draftFlushTimer = -1;
      this.settingsStore.saveDrafts(this.draftsByThread);
    }
    this.threadResyncTimer = this.clearTimer(this.threadResyncTimer);
    this.shellResyncTimer = this.clearTimer(this.shellResyncTimer);
    this.threadFallbackTimer = this.clearTimer(this.threadFallbackTimer);
    this.shellResumeFallbackTimer = this.clearTimer(this.shellResumeFallbackTimer);
    this.threadResumeFallbackTimer = this.clearTimer(this.threadResumeFallbackTimer);
    this.activeThreadStaleWatchdog = this.clearIntervalTimer(this.activeThreadStaleWatchdog);
    this.threadStreamExitRetryTimer = this.clearTimer(this.threadStreamExitRetryTimer);
    this.shellStreamExitRetryTimer = this.clearTimer(this.shellStreamExitRetryTimer);
    this.threadResyncSeq++;
    this.shellResyncSeq++;
    this.threadResyncInFlight = false;
    this.threadResyncPendingAfterInFlight = false;
    this.shellResyncInFlight = false;
    this.shellResyncPendingAfterInFlight = false;
    this.lastStaleReconciledSeqByThread.clear();
    this.clearPendingSelectionTimers();
    this.flushPendingThreadDiskSaves();
    this.lanPrefetchTimer = this.clearTimer(this.lanPrefetchTimer);
    this.threadDiskSaveTimers.forEach((timerId: number) => {
      clearTimeout(timerId);
    });
    this.threadDiskSaveTimers.clear();
    if (this.shellCachePersistTimer !== -1) {
      clearTimeout(this.shellCachePersistTimer);
      this.shellCachePersistTimer = -1;
      if (this.pendingShellCacheEnvId.length > 0 && this.pendingShellCacheEnvId === this.activeEnvironmentId) {
        this.persistShellCacheForEnv(this.pendingShellCacheEnvId);
      }
      this.pendingShellCacheEnvId = '';
    }
    this.bgStopRefreshTimer = this.clearTimer(this.bgStopRefreshTimer);
    this.prSearchTimer = this.clearTimer(this.prSearchTimer);
    this.issueSearchTimer = this.clearTimer(this.issueSearchTimer);
    this.inAppNotifyTimer = this.clearTimer(this.inAppNotifyTimer);
    this.toastPresenter = null;
    this.pendingEarlyToastMessage = '';
    this.pendingEarlyToastIsError = false;
    this.lastSendThreadId = '';
    this.lastSendFingerprint = '';
    this.lastSendAtMs = 0;
    this.clearTimelineThrottleTimers();
    if (this.rpcClient !== null) {
      this.rpcClient.disconnect();
      this.rpcClient = null;
    }
  }

  onAppForeground(): void {
    if (!this.privacyAccepted) {
      return;
    }
    this.localDeviceIp = LanDiscovery.getDeviceIpv4();
    if (this.lastBackgroundedAtMs > 0) {
      this.lastResumedFromBgAtMs = Date.now();
    }
    this.refreshSystemNotificationStatus();
    this.syncBackgroundKeepAliveState('foreground');
    const active = this.activeEnvironment();
    if (active !== null && active.enabled) {
      const onRelay = this.isRelayUrl(active.hostUrl) || active.connectionMethod === 'relay';
      this.probeAllRoutesForEnvironment(active.id, active.status !== 'connected', onRelay);
      if (this.rpcClient !== null && active.status === 'connected') {
        // Immediately probe the WS with a 2.2s watchdog to recover from OS background socket freeze,
        // and verify/reconcile any currently visible thread stream!
        this.rpcClient.verifyAliveOrReconnect();
        this.recoverSelectedThreadSyncOnResume();
      } else if (active.status !== 'connected') {
        this.connectToEnvironment(active);
      }
    }
  }

  onAppBackground(): void {
    this.lastBackgroundedAtMs = Date.now();
    this.activeThreadStaleWatchdog = this.clearIntervalTimer(this.activeThreadStaleWatchdog);
    this.addDiagnostic('info', 'lifecycle', 'App moved to background');
    const keepAliveForActiveWork = this.privacyAccepted && this.settings.backgroundKeepAlive && this.hasActiveBackgroundWork();
    if (keepAliveForActiveWork) {
      // Hold HarmonyOS background task strictly while active agent work / Git clone is running!
      this.syncBackgroundKeepAliveState('background');
    } else {
      if (this.keepAliveMode !== 'off') {
        this.keepAliveService.stop().catch((_e: Error) => {});
      }
      this.threadResumeFallbackTimer = this.clearTimer(this.threadResumeFallbackTimer);
      this.shellResumeFallbackTimer = this.clearTimer(this.shellResumeFallbackTimer);
      this.threadStreamExitRetryTimer = this.clearTimer(this.threadStreamExitRetryTimer);
      this.shellStreamExitRetryTimer = this.clearTimer(this.shellStreamExitRetryTimer);
      this.threadResyncTimer = this.clearTimer(this.threadResyncTimer);
      this.shellResyncTimer = this.clearTimer(this.shellResyncTimer);
      if (this.rpcClient !== null) {
        this.rpcClient.pauseForBackground();
      }
    }
    if (this.draftFlushTimer !== -1) {
      clearTimeout(this.draftFlushTimer);
      this.draftFlushTimer = -1;
      this.settingsStore.saveDrafts(this.draftsByThread);
    }
    if (this.shellCachePersistTimer !== -1) {
      clearTimeout(this.shellCachePersistTimer);
      this.shellCachePersistTimer = -1;
      const targetEnv = this.pendingShellCacheEnvId;
      this.pendingShellCacheEnvId = '';
      if (targetEnv.length > 0 && targetEnv === this.activeEnvironmentId) {
        this.persistShellCacheForEnv(targetEnv);
      }
    }
    this.flushPendingThreadDiskSaves();
  }

  private isSubagentThreadId(threadId: string): boolean {
    if (threadId.startsWith('thread:delegated-task:') || threadId.indexOf(':delegate-task:') >= 0) {
      return true;
    }
    const meta = this.allThreadsById.get(threadId) ?? this.threadsById.get(threadId);
    return meta !== undefined && meta.isSubagent;
  }

  private flushPendingThreadDiskSaves(): void {
    const envId = this.activeEnvironmentId;
    if (envId.length === 0) {
      return;
    }
    this.threadDiskSaveTimers.forEach((timerId: number, tid: string) => {
      clearTimeout(timerId);
      const proj = this.rawProjectionByThread.get(tid);
      if (proj !== undefined) {
        const seq = this.threadSequenceById.get(tid) ?? 0;
        const logId = this.threadEventLogIdById.get(tid) ?? '';
        const hasMore = this.hasMoreHistoryByThread.get(tid) === true;
        this.diskCache.saveThreadSnapshot(envId, tid, seq, logId, proj, hasMore, this.isSubagentThreadId(tid)).catch((_e: Error) => {});
      }
    });
    this.threadDiskSaveTimers.clear();
  }

  handleDeepLink(uri: string): void {
    const clean = uri.trim();
    if (clean.length === 0) {
      return;
    }
    if (!this.privacyAccepted) {
      this.deferredConsentDeepLink = clean;
      this.showPrivacyDialog = true;
      return;
    }
    if (
      clean.startsWith('com.t3tools.t3code://') ||
      clean.indexOf('rotating_token_nonce=') >= 0 ||
      clean.indexOf('created_session_id=') >= 0
    ) {
      this.completeCloudOAuthCallback(clean);
      return;
    }
    if (clean.toLowerCase().startsWith('molly-t3://thread/')) {
      const rawId = clean.substring('molly-t3://thread/'.length).split('?')[0];
      try {
        const decoded = decodeURIComponent(rawId).trim();
        if (decoded.length > 0) {
          this.openThreadFromNotification(decoded, '');
          return;
        }
      } catch (_e) {}
    }
    const parsed = PairingParser.parsePairingUrl(clean);
    if (parsed.host.length > 0) {
      this.pendingDeepLinkPairingUrl = clean;
      this.showConnectionsSheet = true;
      this.showToast(I18n.text('已识别配对链接，请确认连接', 'Pairing link detected'));
    }
  }

  openExternalUrl(url: string): void {
    if (this.uiContext === null || url.trim().length === 0) {
      return;
    }
    try {
      const want: Want = {
        action: 'ohos.want.action.viewData',
        entities: ['entity.system.browsable'],
        uri: url.trim()
      };
      this.uiContext.startAbility(want).catch((err: Error) => {
        this.showToast(I18n.text(`无法打开系统浏览器：${err.message}`, `Browser launch failed: ${err.message}`), true);
      });
    } catch (err) {
      this.showToast(String(err), true);
    }
  }

  // --- O(1) Index Maintenance & Computed Getters ---

  private rebuildProjectIndex(): void {
    this.projectsById.clear();
    for (let i = 0; i < this.projects.length; i++) {
      this.projectsById.set(this.projects[i].id, this.projects[i]);
    }
  }

  private rebuildThreadIndex(): void {
    this.threadsById.clear();
    for (let i = 0; i < this.threads.length; i++) {
      this.threadsById.set(this.threads[i].id, this.threads[i]);
    }
    this.cachedFilteredRef = null;
  }

  private rebuildProviderModelIndexes(env: EnvironmentProfile | null): void {
    this.providersById.clear();
    if (env !== null) {
      for (let i = 0; i < env.providers.length; i++) {
        this.providersById.set(env.providers[i].id, env.providers[i]);
      }
    }
    this.modelsByProvAndId.clear();
    this.modelsByIdOnly.clear();
    for (let i = 0; i < this.models.length; i++) {
      const m = this.models[i];
      if (m.providerId.length > 0) {
        this.modelsByProvAndId.set(`${m.providerId}\0${m.id}`, m);
      }
      if (!this.modelsByIdOnly.has(m.id)) {
        this.modelsByIdOnly.set(m.id, m);
      }
    }
  }

  findProjectById(projectId: string): ProjectInfo | null {
    if (projectId.length === 0) {
      return null;
    }
    const hit = this.projectsById.get(projectId);
    if (hit !== undefined) {
      return hit;
    }
    for (let i = 0; i < this.projects.length; i++) {
      if (this.projects[i].id === projectId) {
        this.projectsById.set(projectId, this.projects[i]);
        return this.projects[i];
      }
    }
    return null;
  }

  resolveProviderDisplayName(providerId: string): string {
    if (providerId.length === 0) {
      return '';
    }
    const pHit = this.providersById.get(providerId);
    if (pHit !== undefined) {
      return pHit.label;
    }
    const env = this.activeEnvironment();
    if (env !== null) {
      for (let i = 0; i < env.providers.length; i++) {
        if (env.providers[i].id === providerId) {
          this.providersById.set(providerId, env.providers[i]);
          return env.providers[i].label;
        }
      }
    }
    if (providerId === 'claude' || providerId === 'claudeAgent') return 'Claude';
    if (providerId === 'codex') return 'Codex';
    if (providerId.indexOf('antigravity') >= 0) return 'Antigravity';
    return providerId;
  }

  resolveProviderDriver(providerId: string): string {
    const pHit = this.providersById.get(providerId);
    if (pHit !== undefined) {
      return pHit.driverKind;
    }
    const env = this.activeEnvironment();
    if (env !== null) {
      for (let i = 0; i < env.providers.length; i++) {
        if (env.providers[i].id === providerId) {
          this.providersById.set(providerId, env.providers[i]);
          return env.providers[i].driverKind;
        }
      }
    }
    return providerId;
  }

  resolveModelDisplayName(modelId: string, providerId: string = ''): string {
    if (modelId.length === 0) {
      return '';
    }
    if (providerId.length > 0) {
      const exact = this.modelsByProvAndId.get(`${providerId}\0${modelId}`);
      if (exact !== undefined) {
        return exact.shortName.length > 0 ? exact.shortName : exact.name;
      }
    }
    const fallback = this.modelsByIdOnly.get(modelId);
    if (fallback !== undefined) {
      return fallback.shortName.length > 0 ? fallback.shortName : fallback.name;
    }
    return modelId;
  }

  private parseValidRuntimeMode(raw: string): RuntimeMode | null {
    if (
      raw === 'approval-required' ||
      raw === 'auto-accept-edits' ||
      raw === 'auto' ||
      raw === 'full-access'
    ) {
      return raw;
    }
    return null;
  }

  private parseValidInteractionMode(raw: string): InteractionMode | null {
    if (raw === 'default' || raw === 'plan') {
      return raw;
    }
    return null;
  }

  private buildWireReasoningOptions(
    providerId: string,
    modelId: string,
    effort: ReasoningEffort
  ): Record<string, string>[] {
    if (effort.length === 0) {
      return [];
    }
    const meta = (providerId.length > 0 ? this.modelsByProvAndId.get(`${providerId}\0${modelId}`) : undefined) ??
      this.modelsByIdOnly.get(modelId);
    if (meta !== undefined && !meta.supportsEffort) {
      return [];
    }
    const optId = (meta !== undefined && meta.reasoningOptionId.length > 0) ? meta.reasoningOptionId : 'effort';
    let wireVal: string = effort;
    if (meta !== undefined && meta.effortOptions.length > 0) {
      let idx = meta.effortOptions.indexOf(effort);
      if (idx < 0 && effort === 'xhigh') {
        idx = meta.effortOptions.indexOf('max');
      }
      if (idx < 0 && effort === 'max') {
        idx = meta.effortOptions.indexOf('xhigh');
      }
      if (idx < 0) {
        return [];
      }
      wireVal = (idx < meta.rawEffortValues.length && meta.rawEffortValues[idx].length > 0)
        ? meta.rawEffortValues[idx]
        : meta.effortOptions[idx];
    }
    const entry: Record<string, string> = {};
    entry['id'] = optId;
    entry['value'] = wireVal;
    return [entry];
  }

  private extractEffortFromModelSelection(modelSel: Record<string, Object>): ReasoningEffort | null {
    const rawOpts = modelSel['options'];
    if (Array.isArray(rawOpts)) {
      const list = rawOpts as Object[];
      for (let i = 0; i < list.length; i++) {
        const rawEntry = list[i];
        if (rawEntry === null || rawEntry === undefined || typeof rawEntry !== 'object') {
          continue;
        }
        const eo = rawEntry as Record<string, Object>;
        const id = this.str(eo, 'id').toLowerCase();
        const val = this.str(eo, 'value');
        if (
          val.length > 0 &&
          (id.indexOf('effort') >= 0 || id === 'thought_level' || id === 'variant' || normalizeReasoningEffort(val) !== null)
        ) {
          const parsed = normalizeReasoningEffort(val);
          if (parsed !== null) {
            return parsed;
          }
        }
      }
    } else if (rawOpts !== null && rawOpts !== undefined && typeof rawOpts === 'object') {
      const optMap = rawOpts as Record<string, Object>;
      const keys: string[] = ['effort', 'thought_level', 'reasoningEffort', 'variant'];
      for (let k = 0; k < keys.length; k++) {
        const val = this.str(optMap, keys[k]);
        if (val.length > 0) {
          const parsed = normalizeReasoningEffort(val);
          if (parsed !== null) {
            return parsed;
          }
        }
      }
    }
    return null;
  }

  markProjectFaviconFailed(url: string): void {
    if (url.length > 0 && !this.failedFaviconUrls.has(url)) {
      this.failedFaviconUrls.add(url);
      this.faviconCacheRevision++;
    }
  }

  extractLinkedThreadId(rawUrl: string): string {
    const clean = rawUrl.trim();
    if (clean.length === 0) {
      return '';
    }
    const stripped = clean.split('?')[0].split('#')[0].replace(/\/+$/, '');
    if (
      stripped.startsWith('t3-thread://') ||
      stripped.startsWith('conversation://') ||
      stripped.startsWith('t3code://thread/') ||
      stripped.startsWith('t3://thread/')
    ) {
      const parts = stripped.split('/');
      const last = parts.length > 0 ? parts[parts.length - 1] : '';
      return last.length > 0 ? last : '';
    }
    const webMatch = /^https?:\/\/[^/]+\/(?:[^/]+\/)?threads\/([^/?#]+)$/i.exec(stripped);
    if (webMatch !== null && webMatch[1].length > 0) {
      return webMatch[1];
    }
    return '';
  }

  peekLinkedThreadVisual(rawUrl: string): LinkedThreadVisual | null {
    // Subscribe ArkUI V2 callers to async favicon completions
    const _rev = this.faviconCacheRevision;
    if (_rev < 0) {
      return null;
    }
    const targetTid = this.extractLinkedThreadId(rawUrl);
    if (targetTid.length === 0) {
      return null;
    }
    let th: ThreadSummary | null = this.allThreadsById.get(targetTid) ?? this.threadsById.get(targetTid) ?? null;
    if (th === null) {
      try {
        const decoded = decodeURIComponent(targetTid);
        th = this.allThreadsById.get(decoded) ?? this.threadsById.get(decoded) ?? null;
      } catch (_e) {}
    }
    const proj = th !== null && th.projectId.length > 0 ? this.findProjectById(th.projectId) : null;
    let faviconUrl = '';
    let emoji = '';
    if (proj !== null) {
      if (proj.iconKind === 'emoji' && proj.iconEmoji.length > 0) {
        emoji = proj.iconEmoji;
      }
      if (proj.path.length > 0 && this.rpcClient !== null && this.rpcClient.isConnected()) {
        const base = this.rpcClient.getBaseUrl();
        if (base.length > 0) {
          const cacheKey = `${base}|${proj.path}|${proj.faviconPath}`;
          const cached = this.faviconUrlCache.get(cacheKey);
          if (cached !== undefined) {
            if (cached.length > 0 && !this.failedFaviconUrls.has(cached)) {
              faviconUrl = cached;
            }
          } else {
            this.resolveProjectFaviconUrl(proj.path, proj.faviconPath).catch((_e: Error) => {});
          }
        }
      }
    }
    return {
      threadId: targetTid,
      faviconUrl,
      emoji
    };
  }

  async resolveProjectFaviconUrl(cwd: string, faviconPath: string = ''): Promise<string> {
    if (cwd.length === 0 || this.rpcClient === null || !this.rpcClient.isConnected()) {
      return '';
    }
    const base = this.rpcClient.getBaseUrl();
    if (base.length === 0) {
      return '';
    }
    const cacheKey = `${base}|${cwd}|${faviconPath}`;
    const hit = this.faviconUrlCache.get(cacheKey);
    if (hit !== undefined) {
      return hit;
    }
    const inflight = this.inflightFaviconPromises.get(cacheKey);
    if (inflight !== undefined) {
      return inflight;
    }
    const reqPromise = (async (): Promise<string> => {
      try {
        const resource: Record<string, Object> = {};
        resource['_tag'] = 'project-favicon';
        resource['cwd'] = cwd;
        if (faviconPath.length > 0) {
          resource['path'] = faviconPath;
        }
        const payload: Record<string, Object> = {};
        payload['resource'] = resource;
        const resRaw = await this.rpcClient!.callRpc('assets.createUrl', payload, 6000);
        if (resRaw !== null && typeof resRaw === 'object') {
          const rel = this.str(resRaw as Record<string, Object>, 'relativeUrl');
          if (rel.length > 0) {
            const full = rel.startsWith('http://') || rel.startsWith('https://')
              ? rel
              : `${base}${rel.startsWith('/') ? '' : '/'}${rel}`;
            this.faviconUrlCache.set(cacheKey, full);
            this.faviconCacheRevision++;
            return full;
          }
        }
      } catch (_e) {
        this.faviconUrlCache.set(cacheKey, '');
      } finally {
        this.inflightFaviconPromises.delete(cacheKey);
      }
      return '';
    })();
    this.inflightFaviconPromises.set(cacheKey, reqPromise);
    return reqPromise;
  }

  activeEnvironment(): EnvironmentProfile | null {
    return this.findEnvironment(this.activeEnvironmentId);
  }

  findEnvironment(id: string): EnvironmentProfile | null {
    if (id.length === 0) {
      return null;
    }
    for (let i = 0; i < this.environments.length; i++) {
      if (this.environments[i].id === id) {
        return this.environments[i];
      }
    }
    return null;
  }

  findEnvironmentByRelayId(relayEnvId: string): EnvironmentProfile | null {
    if (relayEnvId.length === 0) {
      return null;
    }
    for (let i = 0; i < this.environments.length; i++) {
      if (this.environments[i].relayEnvironmentId === relayEnvId) {
        return this.environments[i];
      }
    }
    return null;
  }

  activeThread(): ThreadSummary | null {
    if (this.selectedThreadId.length > 0) {
      const hit = this.threadsById.get(this.selectedThreadId);
      if (hit !== undefined) {
        return hit;
      }
      const subHit = this.allThreadsById.get(this.selectedThreadId);
      if (subHit !== undefined) {
        return subHit;
      }
      for (let i = 0; i < this.threads.length; i++) {
        if (this.threads[i].id === this.selectedThreadId) {
          this.threadsById.set(this.selectedThreadId, this.threads[i]);
          return this.threads[i];
        }
      }
    }
    return this.threads.length > 0 ? this.threads[0] : null;
  }

  isViewingSubagent(): boolean {
    if (this.activeSubagentParentId.length > 0 || this.threadNavStack.length > 0) {
      return true;
    }
    const th = this.activeThread();
    return th !== null && th.isSubagent;
  }

  private resolveThreadTitleById(threadId: string): string {
    const th = this.threadsById.get(threadId) ?? this.allThreadsById.get(threadId);
    if (th !== undefined && th.title.length > 0) {
      return th.title;
    }
    return I18n.text('主会话', 'Parent thread');
  }

  private refreshCurrentSubagentListForThread(threadId: string): void {
    const th = this.allThreadsById.get(threadId) ?? this.threadsById.get(threadId);
    // When inside a subagent, show the parent/root thread's sibling subagents so user can switch freely!
    const ownerId = (this.activeSubagentParentId.length > 0)
      ? this.activeSubagentParentId
      : (th !== undefined && th.isSubagent && th.parentThreadId.length > 0 ? th.parentThreadId : threadId);
    const list = this.subagentsByParentId.get(ownerId) ?? [];
    if (list.length > 0 || this.currentThreadSubagents.length > 0) {
      this.currentThreadSubagents = list.slice();
    }
  }

  openSubagentThread(
    childThreadId: string,
    fallbackTitle: string = '',
    fallbackDriver: string = '',
    fallbackModel: string = ''
  ): void {
    const targetId = childThreadId.trim();
    if (targetId.length === 0) {
      this.showToast(I18n.text('该子智能体尚无独立会话记录', 'No linked thread for this subagent'), true);
      return;
    }
    if (targetId === this.selectedThreadId) {
      this.showSubagentsSheet = false;
      return;
    }

    const currentTh = this.activeThread();
    const currentId = this.selectedThreadId;
    // Determine parent thread anchor:
    // If we are on a main thread, push it onto navStack.
    // If we are hopping between sibling subagents of the same parent, keep the parent at top of stack!
    let parentId = this.activeSubagentParentId;
    if (parentId.length === 0 && currentId.length > 0) {
      parentId = currentId;
      const nextStack = this.threadNavStack.slice();
      if (nextStack.length === 0 || nextStack[nextStack.length - 1] !== currentId) {
        nextStack.push(currentId);
      }
      this.threadNavStack = nextStack;
    }
    this.activeSubagentParentId = parentId;
    this.activeSubagentParentTitle = parentId.length > 0
      ? this.resolveThreadTitleById(parentId)
      : I18n.text('主会话', 'Parent thread');

    // Ensure allThreadsById has a rich ThreadSummary for header rendering immediately
    if (!this.threadsById.has(targetId) && !this.allThreadsById.has(targetId)) {
      const stub = new ThreadSummary();
      stub.id = targetId;
      stub.environmentId = this.activeEnvironmentId;
      stub.projectId = currentTh?.projectId ?? '';
      stub.projectName = currentTh?.projectName ?? 'Workspace';
      stub.branch = currentTh?.branch ?? 'main';
      stub.worktreePath = currentTh?.worktreePath ?? '';
      stub.title = fallbackTitle.length > 0 ? fallbackTitle : I18n.text('子智能体', 'Subagent');
      stub.providerDriver = fallbackDriver;
      stub.modelLabel = fallbackModel;
      stub.parentThreadId = parentId;
      stub.isSubagent = true;
      this.allThreadsById.set(targetId, stub);
    } else {
      const existing = this.allThreadsById.get(targetId);
      if (existing !== undefined) {
        if (existing.parentThreadId.length === 0 && parentId.length > 0) {
          existing.parentThreadId = parentId;
        }
        if (fallbackTitle.length > 0 && (existing.title.length === 0 || existing.title === 'Untitled Thread')) {
          existing.title = fallbackTitle;
        }
      }
    }

    this.showSubagentsSheet = false;
    this.activeTab = 'threads';
    this.selectThreadInternal(targetId, true, true);
  }

  returnToParentThread(): boolean {
    let targetParentId = '';
    if (this.threadNavStack.length > 0) {
      const nextStack = this.threadNavStack.slice();
      targetParentId = nextStack.pop() ?? '';
      this.threadNavStack = nextStack;
    } else if (this.activeSubagentParentId.length > 0) {
      targetParentId = this.activeSubagentParentId;
    } else {
      const th = this.activeThread();
      if (th !== null && th.parentThreadId.length > 0) {
        targetParentId = th.parentThreadId;
      }
    }

    if (targetParentId.length === 0) {
      this.activeSubagentParentId = '';
      this.activeSubagentParentTitle = '';
      return false;
    }

    if (this.threadNavStack.length > 0) {
      const nextTop = this.threadNavStack[this.threadNavStack.length - 1];
      this.activeSubagentParentId = nextTop;
      this.activeSubagentParentTitle = this.resolveThreadTitleById(nextTop);
    } else {
      const parentTh = this.allThreadsById.get(targetParentId) ?? this.threadsById.get(targetParentId);
      if (parentTh !== undefined && parentTh.isSubagent && parentTh.parentThreadId.length > 0) {
        this.activeSubagentParentId = parentTh.parentThreadId;
        this.activeSubagentParentTitle = this.resolveThreadTitleById(parentTh.parentThreadId);
      } else {
        this.activeSubagentParentId = '';
        this.activeSubagentParentTitle = '';
      }
    }

    this.selectThreadInternal(targetParentId, true, true);
    return true;
  }

  async refreshThreadFamily(threadId: string): Promise<void> {
    if (this.rpcClient === null || !this.rpcClient.isConnected() || threadId.length === 0) {
      return;
    }
    const epoch = this.connectionEpoch;
    this.isLoadingSubagentFamily = true;
    try {
      const payload: Record<string, Object> = {};
      payload['threadId'] = threadId;
      const res = await this.rpcClient.callRpc('orchestration.getThreadFamily', payload, 10000);
      if (epoch !== this.connectionEpoch || res === null || typeof res !== 'object') {
        return;
      }
      const obj = res as Record<string, Object>;
      const rawThreads = obj['threads'];
      if (!Array.isArray(rawThreads)) {
        return;
      }
      const list = rawThreads as Object[];
      const envId = this.activeEnvironmentId;
      const byParent = new Map<string, SubagentThreadRecord[]>();
      const seenByParent = new Map<string, Set<string>>();

      for (let i = 0; i < list.length; i++) {
        const tObj = list[i] as Record<string, Object>;
        if (tObj === null || typeof tObj !== 'object') {
          continue;
        }
        const tid = this.str(tObj, 'id');
        if (tid.length === 0) {
          continue;
        }
        const lineage = this.obj(tObj, 'lineage');
        const parentId = this.str(lineage, 'parentThreadId');
        const rootId = this.str(lineage, 'rootThreadId');
        const rel = this.str(lineage, 'relationshipToParent');
        const isSub = rel === 'subagent' || parentId.length > 0 || (tObj['delegatedFrom'] !== undefined && tObj['delegatedFrom'] !== null);

        // Upsert ThreadSummary in allThreadsById
        const existingSummary = this.threadsById.get(tid) ?? this.allThreadsById.get(tid) ?? new ThreadSummary();
        existingSummary.id = tid;
        existingSummary.environmentId = envId;
        existingSummary.projectId = this.str(tObj, 'projectId') || existingSummary.projectId;
        existingSummary.projectName = this.resolveProjectName(existingSummary.projectId);
        existingSummary.title = this.str(tObj, 'title') || existingSummary.title || 'Subagent';
        existingSummary.branch = this.str(tObj, 'branch') || existingSummary.branch || 'main';
        existingSummary.worktreePath = this.str(tObj, 'worktreePath') || existingSummary.worktreePath;
        existingSummary.parentThreadId = parentId;
        existingSummary.rootThreadId = rootId;
        existingSummary.isSubagent = isSub;
        const modelSel = this.obj(tObj, 'modelSelection');
        const pInstId = this.str(tObj, 'providerInstanceId') ||
          this.str(modelSel, 'instanceId') ||
          this.str(modelSel, 'providerInstanceId') ||
          this.str(modelSel, 'provider');
        if (pInstId.length > 0) {
          existingSummary.providerId = pInstId;
          existingSummary.providerLabel = this.resolveProviderDisplayName(pInstId);
          existingSummary.providerDriver = this.resolveProviderDriver(pInstId);
        }
        const mSlug = this.str(modelSel, 'model');
        if (mSlug.length > 0) {
          existingSummary.modelId = mSlug;
          existingSummary.modelLabel = this.resolveModelDisplayName(mSlug, existingSummary.providerId);
        }
        const rawSt = (this.str(tObj, 'latestRunStatus') || this.str(tObj, 'status')).toLowerCase();
        if (rawSt === 'running' || rawSt === 'working' || rawSt === 'starting' || rawSt === 'preparing') {
          existingSummary.status = 'working';
        } else if (rawSt === 'error' || rawSt === 'failed') {
          existingSummary.status = 'error';
        } else {
          existingSummary.status = 'settled';
        }
        const latestMsg = this.obj(tObj, 'latestVisibleMessage');
        existingSummary.previewText = this.str(latestMsg, 'text') || this.str(tObj, 'lastError') || existingSummary.previewText;
        const updatedIso = this.str(tObj, 'activeOrderAt') || this.str(tObj, 'updatedAt') || this.str(tObj, 'createdAt');
        const parsedMs = Date.parse(updatedIso);
        existingSummary.updatedAtMs = Number.isFinite(parsedMs) ? parsedMs : 0;
        existingSummary.updatedAt = this.formatRelativeTime(updatedIso);
        this.allThreadsById.set(tid, existingSummary);

        if (isSub) {
          const ownerKey = parentId.length > 0 ? parentId : (rootId.length > 0 ? rootId : threadId);
          if (ownerKey !== tid) {
            const seenSet = seenByParent.get(ownerKey) ?? new Set<string>();
            if (!seenSet.has(tid)) {
              seenSet.add(tid);
              seenByParent.set(ownerKey, seenSet);
              const rec = new SubagentThreadRecord();
              rec.id = tid;
              rec.childThreadId = tid;
              rec.parentThreadId = ownerKey;
              rec.title = existingSummary.title;
              rec.summary = this.compactLabel(existingSummary.previewText, 120);
              rec.driver = existingSummary.providerDriver;
              rec.providerInstanceId = existingSummary.providerId;
              rec.providerLabel = existingSummary.providerLabel;
              rec.modelLabel = existingSummary.modelLabel;
              rec.status = existingSummary.status === 'working' ? 'running'
                : (existingSummary.status === 'error' ? 'failed' : 'completed');
              rec.updatedAt = existingSummary.updatedAt;
              rec.updatedAtMs = existingSummary.updatedAtMs;
              const arr = byParent.get(ownerKey) ?? [];
              arr.push(rec);
              byParent.set(ownerKey, arr);
            }
          }
        }
      }

      // Merge into subagentsByParentId preserving richer titles/prompts from projection.subagents
      byParent.forEach((incoming: SubagentThreadRecord[], ownerKey: string) => {
        const existing = this.subagentsByParentId.get(ownerKey) ?? [];
        const mergedMap = new Map<string, SubagentThreadRecord>();
        for (let i = 0; i < existing.length; i++) {
          const e = existing[i];
          mergedMap.set(e.childThreadId || e.id, e);
        }
        for (let i = 0; i < incoming.length; i++) {
          const inc = incoming[i];
          const prev = mergedMap.get(inc.childThreadId || inc.id);
          if (prev !== undefined) {
            if (inc.title.length > 0 && inc.title !== 'Untitled Thread') {
              prev.title = inc.title;
            }
            if (inc.summary.length > 0) {
              prev.summary = inc.summary;
            }
            if (inc.modelLabel.length > 0) {
              prev.modelLabel = inc.modelLabel;
            }
            if (inc.driver.length > 0) {
              prev.driver = inc.driver;
            }
            prev.status = inc.status;
            prev.updatedAt = inc.updatedAt;
            prev.updatedAtMs = Math.max(prev.updatedAtMs, inc.updatedAtMs);
          } else {
            mergedMap.set(inc.childThreadId || inc.id, inc);
          }
        }
        const merged: SubagentThreadRecord[] = [];
        mergedMap.forEach((v: SubagentThreadRecord) => merged.push(v));
        merged.sort((a: SubagentThreadRecord, b: SubagentThreadRecord) => {
          if ((a.status === 'running') !== (b.status === 'running')) {
            return a.status === 'running' ? -1 : 1;
          }
          return b.updatedAtMs - a.updatedAtMs;
        });
        this.subagentsByParentId.set(ownerKey, merged);
        const ownerTh = this.threadsById.get(ownerKey);
        if (ownerTh !== undefined) {
          ownerTh.subagentCount = merged.length;
        }
      });

      // Refresh active banner & subagent list
      const activeTh = this.activeThread();
      if (activeTh !== null && activeTh.isSubagent && activeTh.parentThreadId.length > 0 && this.activeSubagentParentId.length === 0) {
        this.activeSubagentParentId = activeTh.parentThreadId;
        this.activeSubagentParentTitle = this.resolveThreadTitleById(activeTh.parentThreadId);
      }
      this.refreshCurrentSubagentListForThread(this.selectedThreadId);
    } catch (err) {
      this.addDiagnostic('warn', 'subagent', `getThreadFamily failed: ${String(err)}`);
    } finally {
      if (epoch === this.connectionEpoch) {
        this.isLoadingSubagentFamily = false;
      }
    }
  }

  activePullRequest(): PullRequestItem | null {
    for (let i = 0; i < this.pullRequests.length; i++) {
      if (this.pullRequests[i].id === this.selectedPrId) {
        return this.pullRequests[i];
      }
    }
    return this.pullRequests.length > 0 ? this.pullRequests[0] : null;
  }

  activeIssue(): IssueItem | null {
    for (let i = 0; i < this.issues.length; i++) {
      if (this.issues[i].id === this.selectedIssueId) {
        return this.issues[i];
      }
    }
    return this.issues.length > 0 ? this.issues[0] : null;
  }

  attentionCount(): number {
    let count = 0;
    for (let i = 0; i < this.threads.length; i++) {
      if (!this.threads[i].archived && this.threads[i].status === 'attention') {
        count++;
      }
    }
    return count;
  }

  private invalidateThreadFilterCache(): void {
    this.cachedFilteredRef = null;
    this.threadListRevision++;
  }

  toggleProjectGroupCollapsed(groupKey: string): void {
    if (groupKey.length === 0) {
      return;
    }
    if (this.collapsedProjectGroups.has(groupKey)) {
      this.collapsedProjectGroups.delete(groupKey);
    } else {
      this.collapsedProjectGroups.add(groupKey);
    }
    this.invalidateThreadFilterCache();
  }

  private threadSortPriority(status: ThreadStatus): number {
    if (status === 'attention') {
      return 3;
    }
    if (status === 'working') {
      return 2;
    }
    if (status === 'error') {
      return 1;
    }
    return 0;
  }

  private ensureThreadFilterCache(): void {
    const sourceRef = this.threadFilter === 'archived' ? this.archivedThreads : this.threads;
    const key = `${this.threads.length}|${this.archivedThreads.length}|${this.threadListRevision}|${this.threadFilter}|${this.selectedProjectId}|${this.searchQuery}|${this.collapsedProjectGroups.size}|${this.language}`;
    if (this.cachedFilteredRef === sourceRef && this.cachedFilterKey === key) {
      return;
    }
    const q = this.searchQuery.trim().toLowerCase();
    const forceExpandGroups = q.length > 0 || this.selectedProjectId.length > 0 || this.threadFilter === 'archived';
    const all: ThreadSummary[] = [];
    const groupMap = new Map<string, ProjectThreadGroupBucket>();
    const groupList: ProjectThreadGroupBucket[] = [];

    let candidateThreads: ThreadSummary[] = this.threads;
    if (this.threadFilter === 'archived') {
      const merged: ThreadSummary[] = [];
      const seen = new Set<string>();
      for (let i = 0; i < this.archivedThreads.length; i++) {
        const at = this.archivedThreads[i];
        if (!seen.has(at.id)) {
          seen.add(at.id);
          merged.push(at);
        }
      }
      for (let i = 0; i < this.threads.length; i++) {
        const lt = this.threads[i];
        if (lt.archived && !seen.has(lt.id)) {
          seen.add(lt.id);
          merged.push(lt);
        }
      }
      candidateThreads = merged;
    }

    for (let i = 0; i < candidateThreads.length; i++) {
      const th = candidateThreads[i];
      if (this.threadFilter === 'archived') {
        if (!th.archived) {
          continue;
        }
      } else {
        if (th.archived) {
          continue;
        }
        if (this.threadFilter === 'working' && th.status !== 'working') {
          continue;
        }
        if (this.threadFilter === 'attention' && th.status !== 'attention') {
          continue;
        }
        if (this.threadFilter === 'pinned' && !th.pinned) {
          continue;
        }
      }
      if (this.selectedProjectId.length > 0 && th.projectId !== this.selectedProjectId) {
        continue;
      }
      if (q.length > 0) {
        const hay = `${th.title} ${th.projectName} ${th.branch} ${th.previewText}`.toLowerCase();
        if (hay.indexOf(q) < 0) {
          continue;
        }
      }
      all.push(th);

      const resolvedName = th.projectName.length > 0
        ? th.projectName
        : (this.resolveProjectName(th.projectId) || I18n.text('其他项目', 'Other'));
      const gKey = th.projectId.length > 0
        ? th.projectId
        : (resolvedName.length > 0 ? `name:${resolvedName}` : '__unassigned__');

      let bucket = groupMap.get(gKey);
      if (bucket === undefined) {
        bucket = {
          groupKey: gKey,
          projectId: th.projectId,
          projectName: resolvedName,
          threads: [],
          workingCount: 0,
          attentionCount: 0,
          maxUpdatedAtMs: 0
        };
        groupMap.set(gKey, bucket);
        groupList.push(bucket);
      }
      bucket.threads.push(th);
      if (th.status === 'working') {
        bucket.workingCount++;
      } else if (th.status === 'attention') {
        bucket.attentionCount++;
      }
      if (th.updatedAtMs > bucket.maxUpdatedAtMs) {
        bucket.maxUpdatedAtMs = th.updatedAtMs;
      }
    }

    // Sort project groups: attention first -> working first -> most recently active -> alphabetical
    groupList.sort((a: ProjectThreadGroupBucket, b: ProjectThreadGroupBucket) => {
      const aAtt = a.attentionCount > 0 ? 1 : 0;
      const bAtt = b.attentionCount > 0 ? 1 : 0;
      if (aAtt !== bAtt) {
        return bAtt - aAtt;
      }
      const aWork = a.workingCount > 0 ? 1 : 0;
      const bWork = b.workingCount > 0 ? 1 : 0;
      if (aWork !== bWork) {
        return bWork - aWork;
      }
      if (a.maxUpdatedAtMs !== b.maxUpdatedAtMs) {
        return b.maxUpdatedAtMs - a.maxUpdatedAtMs;
      }
      return a.projectName.localeCompare(b.projectName);
    });

    const rows: ThreadListRowItem[] = [];
    for (let g = 0; g < groupList.length; g++) {
      const bucket = groupList[g];
      // Sort threads inside each project: pinned -> attention/working -> newest
      bucket.threads.sort((a: ThreadSummary, b: ThreadSummary) => {
        if (a.pinned !== b.pinned) {
          return a.pinned ? -1 : 1;
        }
        const pa = this.threadSortPriority(a.status);
        const pb = this.threadSortPriority(b.status);
        if (pa !== pb) {
          return pb - pa;
        }
        return b.updatedAtMs - a.updatedAtMs;
      });

      const collapsed = !forceExpandGroups && this.collapsedProjectGroups.has(bucket.groupKey);
      const hdr = new ThreadListRowItem();
      hdr.kind = 'header';
      hdr.groupKey = bucket.groupKey;
      hdr.projectId = bucket.projectId;
      hdr.projectName = bucket.projectName;
      hdr.headerCount = bucket.threads.length;
      hdr.workingCount = bucket.workingCount;
      hdr.attentionCount = bucket.attentionCount;
      hdr.collapsed = collapsed;
      hdr.groupStatus = bucket.attentionCount > 0
        ? 'attention'
        : (bucket.workingCount > 0 ? 'working' : 'idle');
      hdr.key = `proj_${bucket.groupKey}_${bucket.threads.length}_${bucket.workingCount}_${bucket.attentionCount}_${collapsed ? 1 : 0}`;
      rows.push(hdr);

      if (!collapsed) {
        const lastIdx = bucket.threads.length - 1;
        for (let i = 0; i < bucket.threads.length; i++) {
          const item = new ThreadListRowItem();
          item.kind = 'thread';
          item.groupKey = bucket.groupKey;
          item.key = `th_${bucket.threads[i].id}`;
          item.isFirstInGroup = i === 0;
          item.isLastInGroup = i === lastIdx;
          item.thread = bucket.threads[i];
          rows.push(item);
        }
      }
    }
    this.cachedFilteredRef = sourceRef;
    this.cachedFilterKey = key;
    this.cachedFilteredThreads = all;
    this.cachedThreadRows = rows;
  }

  setThreadFilter(filter: ThreadFilterKind): void {
    this.threadFilter = filter;
    this.invalidateThreadFilterCache();
    if (filter === 'archived') {
      this.refreshArchivedThreads(!this.archivedThreadsLoaded);
    }
  }

  openArchivedThreads(): void {
    this.selectedProjectId = '';
    this.searchQuery = '';
    this.threadFilter = 'archived';
    this.invalidateThreadFilterCache();
    this.selectTab('threads');
    this.refreshArchivedThreads(true);
  }

  async refreshArchivedThreads(force: boolean = false): Promise<void> {
    if (!force && this.isLoadingArchivedThreads) {
      return;
    }
    if (!force && this.archivedThreadsLoaded && this.archivedThreadsError.length === 0) {
      return;
    }
    const env = this.activeEnvironment();
    if (env === null) {
      if (force) {
        this.archivedFetchSeq++;
        this.isLoadingArchivedThreads = false;
      }
      this.archivedThreadsError = I18n.text('请先连接 T3 主机', 'Connect to a T3 host first');
      return;
    }
    if (this.rpcClient === null || !this.rpcClient.isConnected()) {
      if (force) {
        this.archivedFetchSeq++;
        this.isLoadingArchivedThreads = false;
      }
      this.archivedThreadsError = I18n.text('主机尚未连接，请稍后重试', 'Host is not connected yet');
      return;
    }
    const seq = ++this.archivedFetchSeq;
    const epoch = this.connectionEpoch;
    this.isLoadingArchivedThreads = true;
    this.archivedThreadsError = '';
    try {
      const rpcParams: Record<string, Object> = {};
      const res = await this.rpcClient.callRpc('orchestration.getArchivedShellSnapshot', rpcParams, 15000);
      if (seq !== this.archivedFetchSeq || epoch !== this.connectionEpoch) {
        return;
      }
      const resRec: Record<string, Object> =
        (res !== null && res !== undefined && typeof res === 'object') ? (res as Record<string, Object>) : {};
      const rootObj = this.obj(resRec, 'snapshot');
      const snapRoot: Record<string, Object> = Object.keys(rootObj).length > 0 ? rootObj : resRec;

      const rawProjects: Object | undefined = snapRoot['projects'];
      if (Array.isArray(rawProjects)) {
        for (let i = 0; i < rawProjects.length; i++) {
          const pObj = rawProjects[i] as Record<string, Object>;
          const pid = this.str(pObj, 'id');
          const pName = this.str(pObj, 'title') || this.str(pObj, 'name') || this.str(pObj, 'workspaceRoot');
          if (pid.length > 0 && pName.length > 0) {
            this.archivedProjectNamesById.set(pid, pName);
          }
        }
      }

      let rawThreads: Object | undefined = snapRoot['threads'];
      if (!Array.isArray(rawThreads)) {
        rawThreads = snapRoot['archivedThreads'];
      }
      if (!Array.isArray(rawThreads)) {
        rawThreads = snapRoot['items'];
      }

      const parsed: ThreadSummary[] = [];
      if (Array.isArray(rawThreads)) {
        for (let i = 0; i < rawThreads.length; i++) {
          const tObj = rawThreads[i] as Record<string, Object>;
          const deletedAt = tObj['deletedAt'];
          if (deletedAt !== undefined && deletedAt !== null && deletedAt !== '') {
            continue;
          }
          if (!this.isListedThreadRecord(tObj)) {
            continue;
          }
          const tid = this.str(tObj, 'id');
          if (tid.length === 0) {
            continue;
          }
          const existing = this.allThreadsById.get(tid);
          const t = existing !== undefined ? existing : new ThreadSummary();
          t.id = tid;
          t.environmentId = env.id;
          t.projectId = this.str(tObj, 'projectId');
          t.projectName = this.resolveProjectName(t.projectId);
          t.title = this.str(tObj, 'title') || 'Untitled Thread';
          t.branch = this.str(tObj, 'branch') || 'main';
          t.worktreePath = this.str(tObj, 'worktreePath');
          t.archived = true;
          const pinnedAtStr = this.str(tObj, 'pinnedAt');
          t.pinned = tObj['pinned'] === true || pinnedAtStr.length > 0;
          const rawStatus = this.str(tObj, 'latestRunStatus') || this.str(tObj, 'status');
          if (tObj['settledAt'] !== undefined && tObj['settledAt'] !== null && tObj['settledAt'] !== '') {
            t.status = 'settled';
          } else if (rawStatus === 'error' || rawStatus === 'failed') {
            t.status = 'error';
          } else {
            t.status = 'idle';
          }

          const modelSel = this.obj(tObj, 'modelSelection');
          const pInstId = this.str(tObj, 'providerInstanceId') ||
            this.str(modelSel, 'instanceId') ||
            this.str(modelSel, 'providerInstanceId') ||
            this.str(modelSel, 'provider');
          if (pInstId.length > 0) {
            t.providerId = pInstId;
            t.providerLabel = this.resolveProviderDisplayName(pInstId);
            t.providerDriver = this.resolveProviderDriver(pInstId);
          }
          const mSlug = this.str(modelSel, 'model');
          if (mSlug.length > 0) {
            t.modelId = mSlug;
            t.modelLabel = this.resolveModelDisplayName(mSlug, t.providerId);
          }
          const parsedArchEffort = this.extractEffortFromModelSelection(modelSel);
          if (parsedArchEffort !== null) {
            t.effort = parsedArchEffort;
          }
          const parsedArchRm = this.parseValidRuntimeMode(this.str(tObj, 'runtimeMode'));
          if (parsedArchRm !== null) {
            t.runtimeMode = parsedArchRm;
          }
          const parsedArchIm = this.parseValidInteractionMode(this.str(tObj, 'interactionMode'));
          if (parsedArchIm !== null) {
            t.interactionMode = parsedArchIm;
          }
        const linkedPr = this.obj(tObj, 'linkedPullRequest');
          if (typeof linkedPr['number'] === 'number') {
            t.linkedPrNumber = linkedPr['number'] as number;
            t.linkedPrState = this.str(linkedPr, 'state');
          } else {
            t.linkedPrNumber = 0;
            t.linkedPrState = '';
          }
          const latestMsg = this.obj(tObj, 'latestVisibleMessage');
          t.previewText = this.str(latestMsg, 'text') || this.str(tObj, 'lastError') || '';
          const updatedIso = this.str(tObj, 'archivedAt') || this.str(tObj, 'activeOrderAt') || this.str(tObj, 'updatedAt') || this.str(tObj, 'createdAt');
          const parsedMs = Date.parse(updatedIso);
          t.updatedAtMs = Number.isFinite(parsedMs) ? parsedMs : 0;
          t.updatedAt = this.formatRelativeTime(updatedIso);

          this.allThreadsById.set(t.id, t);
          parsed.push(t);
        }
      }

      parsed.sort((a: ThreadSummary, b: ThreadSummary): number => b.updatedAtMs - a.updatedAtMs);
      this.archivedThreads = parsed;
      this.archivedThreadsLoaded = true;
      this.invalidateThreadFilterCache();
      this.addDiagnostic('info', 'sync', `Loaded ${parsed.length} archived thread(s) from host`);
    } catch (err) {
      if (seq !== this.archivedFetchSeq) {
        return;
      }
      const msg = err instanceof Error ? err.message : String(err);
      this.archivedThreadsError = msg;
      this.addDiagnostic('warn', 'sync', `getArchivedShellSnapshot failed: ${msg}`);
    } finally {
      if (seq === this.archivedFetchSeq) {
        this.isLoadingArchivedThreads = false;
      }
    }
  }

  filteredThreads(): ThreadSummary[] {
    this.ensureThreadFilterCache();
    return this.cachedFilteredThreads;
  }

  threadListRows(): ThreadListRowItem[] {
    this.ensureThreadFilterCache();
    return this.cachedThreadRows;
  }

  filteredPullRequests(): PullRequestItem[] {
    const key = `${this.pullRequests.length}|${this.prFilterState}|${this.prSearchQuery}|${this.selectedProjectId}`;
    if (this.cachedPrRef === this.pullRequests && this.cachedPrFilterKey === key) {
      return this.cachedFilteredPrs;
    }
    const q = this.prSearchQuery.trim().toLowerCase();
    const out: PullRequestItem[] = [];
    for (let i = 0; i < this.pullRequests.length; i++) {
      const pr = this.pullRequests[i];
      if (this.prFilterState !== 'all' && pr.state !== this.prFilterState) {
        continue;
      }
      if (this.selectedProjectId.length > 0 && pr.projectId.length > 0 && pr.projectId !== this.selectedProjectId) {
        continue;
      }
      if (q.length > 0) {
        const hay = `${pr.title} #${pr.number} ${pr.repo} ${pr.branch} ${pr.author}`.toLowerCase();
        if (hay.indexOf(q) < 0) {
          continue;
        }
      }
      out.push(pr);
    }
    this.cachedPrRef = this.pullRequests;
    this.cachedPrFilterKey = key;
    this.cachedFilteredPrs = out;
    return out;
  }

  filteredIssues(): IssueItem[] {
    const key = `${this.issues.length}|${this.issueFilterState}|${this.issueSearchQuery}|${this.selectedProjectId}`;
    if (this.cachedIssueRef === this.issues && this.cachedIssueFilterKey === key) {
      return this.cachedFilteredIssues;
    }
    const q = this.issueSearchQuery.trim().toLowerCase();
    const out: IssueItem[] = [];
    for (let i = 0; i < this.issues.length; i++) {
      const iss = this.issues[i];
      if (this.issueFilterState === 'open') {
        if (iss.state !== 'open' && iss.state !== 'in_progress') {
          continue;
        }
      } else if (this.issueFilterState !== 'all' && iss.state !== this.issueFilterState) {
        continue;
      }
      if (this.selectedProjectId.length > 0 && iss.projectId.length > 0 && iss.projectId !== this.selectedProjectId) {
        continue;
      }
      if (q.length > 0) {
        const hay = `${iss.displayKey} ${iss.key} ${iss.title} ${iss.repo} ${iss.author}`.toLowerCase();
        if (hay.indexOf(q) < 0) {
          continue;
        }
      }
      out.push(iss);
    }
    this.cachedIssueRef = this.issues;
    this.cachedIssueFilterKey = key;
    this.cachedFilteredIssues = out;
    return out;
  }

  setPrSearchQuery(val: string): void {
    this.prSearchQuery = val;
    if (this.prSearchTimer !== -1) {
      clearTimeout(this.prSearchTimer);
    }
    this.prSearchTimer = setTimeout(() => {
      this.prSearchTimer = -1;
      if (this.rpcClient !== null && this.rpcClient.isConnected()) {
        this.refreshPullRequests(this.prFilterState, true).catch((_e: Error) => {});
      }
    }, 450);
  }

  setIssueSearchQuery(val: string): void {
    this.issueSearchQuery = val;
    if (this.issueSearchTimer !== -1) {
      clearTimeout(this.issueSearchTimer);
    }
    this.issueSearchTimer = setTimeout(() => {
      this.issueSearchTimer = -1;
      if (this.rpcClient !== null && this.rpcClient.isConnected()) {
        this.refreshIssues(this.issueFilterState, true).catch((_e: Error) => {});
      }
    }, 450);
  }

  // --- Navigation & Selection ---

  isTimelineItemExpanded(threadId: string, itemId: string): boolean {
    if (threadId.length === 0 || itemId.length === 0) {
      return false;
    }
    return this.expandedTimelineKeys.has(`${threadId}::${itemId}`);
  }

  toggleTimelineItemExpanded(item: ThreadMessageItem): void {
    const next = !item.expanded;
    item.expanded = next;
    const tid = this.selectedThreadId;
    if (tid.length > 0 && item.id.length > 0) {
      const key = `${tid}::${item.id}`;
      if (next) {
        if (this.expandedTimelineKeys.size >= 300) {
          const oldest = this.expandedTimelineKeys.values().next().value as string | undefined;
          if (oldest !== undefined) {
            this.expandedTimelineKeys.delete(oldest);
          }
        }
        this.expandedTimelineKeys.add(key);
      } else {
        this.expandedTimelineKeys.delete(key);
      }
    }
  }

  selectTab(tab: WorkspaceTabId): void {
    this.activeTab = tab;
    if (tab === 'pullRequests' || tab === 'issues') {
      this.sharedPrIssueTab = tab;
    }
    this.mobileDetailOpen = false;
    if (!this.isSplitViewport && tab !== 'threads') {
      this.unsubscribeActiveThreadStream();
      this.detachRemoteTerminal();
    }
    const envId = this.activeEnvironmentId;
    const curEnvEpoch = this.envEpoch;
    if (tab === 'pullRequests' && this.pullRequests.length === 0 && envId.length > 0) {
      this.diskCache.loadPullRequestsCache(envId).then((entry: CachedCollectionDiskEntry | null) => {
        if (curEnvEpoch !== this.envEpoch || entry === null || this.pullRequests.length > 0) {
          return;
        }
        this.applyRemotePullRequests(entry.raw, true);
        this.lastPrFetchAt = entry.savedAt > 0 ? entry.savedAt : Date.now();
        this.lastPrFilterKey = this.buildPrFilterKey(entry.filterState, '', '');
      }).catch((_e: Error) => {});
    } else if (tab === 'issues' && this.issues.length === 0 && envId.length > 0) {
      this.diskCache.loadIssuesCache(envId).then((entry: CachedCollectionDiskEntry | null) => {
        if (curEnvEpoch !== this.envEpoch || entry === null || this.issues.length > 0) {
          return;
        }
        this.applyRemoteIssues(entry.raw, true);
        this.lastIssueFetchAt = entry.savedAt > 0 ? entry.savedAt : Date.now();
        this.lastIssueFilterKey = this.buildIssueFilterKey(entry.filterState, '', '');
      }).catch((_e: Error) => {});
    }
    if (this.rpcClient !== null && this.rpcClient.isConnected()) {
      if (tab === 'usage') {
        this.refreshUsageData(this.usagePeriodDays, false).catch((_e: Error) => {});
      } else if (tab === 'pullRequests') {
        this.refreshPullRequests(this.prFilterState, false).catch((_e: Error) => {});
      } else if (tab === 'issues') {
        this.refreshIssues(this.issueFilterState, false).catch((_e: Error) => {});
      }
    }
  }

  private unsubscribeActiveThreadStream(): void {
    this.threadResumeFallbackTimer = this.clearTimer(this.threadResumeFallbackTimer);
    this.activeThreadStaleWatchdog = this.clearIntervalTimer(this.activeThreadStaleWatchdog);
    this.threadStreamExitRetryTimer = this.clearTimer(this.threadStreamExitRetryTimer);
    this.threadStreamAcked = false;
    if (this.threadStreamId.length > 0 && this.rpcClient !== null) {
      this.rpcClient.unsubscribeStream(this.threadStreamId);
    }
    this.threadStreamId = '';
    this.threadStreamThreadId = '';
  }

  private scheduleDraftFlush(): void {
    if (this.draftFlushTimer !== -1) {
      clearTimeout(this.draftFlushTimer);
    }
    this.draftFlushTimer = setTimeout(() => {
      this.draftFlushTimer = -1;
      this.settingsStore.saveDrafts(this.draftsByThread);
    }, 450);
  }

  setComposerDraft(value: string): void {
    this.composerText = value;
    const tid = this.selectedThreadId;
    if (tid.length === 0) {
      return;
    }
    if (value.length > 0) {
      // Refresh Map insertion order so the 80-draft persistence window always retains the newest drafts
      this.draftsByThread.delete(tid);
      this.draftsByThread.set(tid, value);
    } else {
      this.draftsByThread.delete(tid);
    }
    this.scheduleDraftFlush();
  }

  selectThread(threadId: string, openDetailOnMobile: boolean = true): void {
    // Direct top-level selection resets the subagent navigation stack
    this.threadNavStack = [];
    this.activeSubagentParentId = '';
    this.activeSubagentParentTitle = '';
    this.notificationService.cancelForThread(threadId);
    if (this.inAppNotifyVisible && this.inAppNotifyThreadId === threadId) {
      this.dismissInAppNotification();
    }
    this.selectThreadInternal(threadId, openDetailOnMobile, false);
  }

  // --- Native Notification System & Cross-Thread Alert Engine ---

  refreshSystemNotificationStatus(): void {
    this.notificationService.isSystemEnabled().then((enabled: boolean) => {
      this.systemNotificationsGranted = enabled;
    }).catch((_e: Error) => {});
  }

  async requestSystemNotificationPermission(): Promise<boolean> {
    const granted = await this.notificationService.requestPermission();
    this.systemNotificationsGranted = granted;
    if (granted) {
      this.showToast(I18n.text('系统通知权限已开启', 'System notifications enabled'));
    } else {
      this.showToast(
        I18n.text('未授予系统通知权限，请在系统设置中允许通知', 'Notification permission denied — enable in System Settings'),
        true
      );
    }
    return granted;
  }

  setNotificationsEnabled(enabled: boolean): void {
    this.settings.notificationsEnabled = enabled;
    this.saveSettings();
    if (enabled && !this.systemNotificationsGranted) {
      this.requestSystemNotificationPermission().catch((_e: Error) => {});
    }
  }

  setBackgroundKeepAlive(enabled: boolean): void {
    this.settings.backgroundKeepAlive = enabled;
    this.saveSettings();
    if (enabled) {
      if (this.hasActiveBackgroundWork()) {
        this.keepAliveService.start().then((res: KeepAliveStatusUpdate) => {
          if (res.mode === 'task_keeping') {
            this.showToast(I18n.text('已开启后台计算任务保活', 'Background computing keep-alive active'));
          } else if (res.mode === 'data_transfer') {
            this.showToast(I18n.text('已开启后台传输长时保活', 'Background data-transfer keep-alive active'));
          } else if (res.mode === 'transient') {
            this.showToast(I18n.text('当前机型限制长时任务，已启用短时延期保活', 'Using transient background delay on this device'));
          } else {
            this.showToast(
              I18n.text(`后台保活启动受限：${res.detail}`, `Keep-alive restricted: ${res.detail}`),
              true
            );
          }
        }).catch((_e: Error) => {});
      } else {
        this.keepAliveDetail = I18n.text(
          '已待命 · 仅在有运行中任务时自动启用保活',
          'Standby · Activates only while tasks are running'
        );
        this.showToast(
          I18n.text(
            '已开启按需后台保活：仅在有运行中任务时自动生效',
            'On-demand keep-alive enabled — runs only while tasks are active'
          )
        );
      }
    } else {
      this.keepAliveService.stop().then(() => {
        this.showToast(I18n.text('已关闭后台保活', 'Background keep-alive disabled'));
      }).catch((_e: Error) => {});
    }
  }

  async sendTestNotification(): Promise<void> {
    const ok = await this.notificationService.publishTestNotification(
      this.selectedThreadId,
      this.activeEnvironmentId
    );
    this.refreshSystemNotificationStatus();
    if (ok) {
      this.showToast(I18n.text('已发送测试通知，请查看系统通知栏', 'Test notification sent'));
    } else {
      this.showToast(
        I18n.text('发送失败：请先允许系统通知权限', 'Could not send — allow notifications in System Settings'),
        true
      );
    }
  }

  dismissInAppNotification(): void {
    this.inAppNotifyTimer = this.clearTimer(this.inAppNotifyTimer);
    this.inAppNotifyVisible = false;
    this.inAppNotifyThreadId = '';
    this.inAppNotifyEnvId = '';
  }

  openThreadFromNotification(threadId: string, envId: string = ''): void {
    if (threadId.length === 0 || threadId === '__test_notification__') {
      return;
    }
    if (!this.privacyAccepted) {
      this.deferredConsentNotifyThreadId = threadId;
      this.deferredConsentNotifyEnvId = envId;
      this.showPrivacyDialog = true;
      return;
    }
    this.dismissInAppNotification();
    this.notificationService.cancelForThread(threadId);
    // Close any obstructing modal/overlay so the user lands cleanly in the conversation
    this.showAccountSheet = false;
    this.showConnectionsSheet = false;
    this.closeNewThreadSheet();
    this.showModelPickerSheet = false;
    this.showQueueSheet = false;
    this.showDiagnosticsSheet = false;
    this.showSubagentsSheet = false;
    this.folderBrowserVisible = false;
    this.webPreviewVisible = false;
    this.lightboxImageUrl = '';
    this.inspectorOpen = false;
    this.activeTab = 'threads';

    if (envId.length > 0 && envId !== this.activeEnvironmentId) {
      for (let i = 0; i < this.environments.length; i++) {
        if (this.environments[i].id === envId) {
          this.pendingNotificationThreadId = threadId;
          this.switchEnvironment(envId);
          return;
        }
      }
    }

    if (this.threadsById.has(threadId) || this.allThreadsById.has(threadId)) {
      this.pendingNotificationThreadId = '';
      this.selectThread(threadId, true);
    } else {
      // Queue until shell finishes hydrating on cold launch from notification
      this.pendingNotificationThreadId = threadId;
    }
  }

  private isUserViewingThread(threadId: string): boolean {
    if (AppLifecycleState.connect().inBackground) {
      return false;
    }
    // If the user JUST woke/returned from background (< 4s ago) while this thread finished in the background,
    // allow the notification to surface instead of swallowing it during reconnect catch-up!
    if (this.lastResumedFromBgAtMs > 0 && (Date.now() - this.lastResumedFromBgAtMs) < 4000) {
      return false;
    }
    if (this.activeTab !== 'threads' || this.selectedThreadId !== threadId) {
      return false;
    }
    return this.isSplitViewport || this.mobileDetailOpen;
  }

  private evaluateThreadNotificationTransition(
    t: ThreadSummary,
    prevStatus: ThreadStatus | undefined,
    rawPayload: Record<string, Object> | null
  ): void {
    const nextStatus: ThreadStatus = t.status;
    this.lastNotifiedStatusByThread.set(t.id, nextStatus);

    if (!this.liveShellBaselineSynced || t.isSubagent || t.archived) {
      return;
    }
    if (!this.settings.notificationsEnabled) {
      return;
    }
    if (prevStatus === undefined || prevStatus === nextStatus) {
      return;
    }

    let kind: ThreadNotificationKind | null = null;
    if (nextStatus === 'attention') {
      if (!this.settings.notifyNeedsInput) {
        return;
      }
      const isApproval = rawPayload !== null && rawPayload['hasPendingApproval'] === true && rawPayload['hasPendingUserInput'] !== true;
      kind = isApproval ? 'approval' : 'needs_input';
    } else if (prevStatus === 'working' && (nextStatus === 'idle' || nextStatus === 'settled')) {
      if (!this.settings.notifyTaskCompleted) {
        return;
      }
      const interruptedAt = this.locallyInterruptedAtByThread.get(t.id) ?? 0;
      if (interruptedAt > 0 && (Date.now() - interruptedAt) < 6000) {
        this.locallyInterruptedAtByThread.delete(t.id);
        return;
      }
      kind = 'completed';
    } else if (prevStatus === 'working' && nextStatus === 'error') {
      if (!this.settings.notifyTaskCompleted) {
        return;
      }
      kind = 'error';
    }

    if (kind === null) {
      return;
    }
    this.addDiagnostic('info', 'notify', `Transition ${t.id.slice(0, 8)} ${prevStatus}->${nextStatus} (${kind})`);
    this.dispatchThreadNotification(t.id, t.title, t.projectName, kind, t.previewText);
  }

  private dispatchThreadNotification(
    threadId: string,
    threadTitle: string,
    projectName: string,
    kind: ThreadNotificationKind,
    detailSnippet: string,
    envId: string = ''
  ): void {
    if (!this.settings.notificationsEnabled) {
      return;
    }
    if (this.isUserViewingThread(threadId)) {
      this.addDiagnostic('info', 'notify', `Suppressed ${kind} for active thread ${threadId.slice(0, 8)}`);
      return;
    }
    const now = Date.now();
    const dedupeKey = `${threadId}:${kind}`;
    const lastSent = this.lastNotifySentAtByThread.get(dedupeKey) ?? 0;
    if (now - lastSent < 4000) {
      return;
    }
    this.lastNotifySentAtByThread.set(dedupeKey, now);

    const safeTitle = threadTitle.trim().length > 0 ? threadTitle.trim() : I18n.text('未命名会话', 'Untitled Thread');
    const safeProject = projectName.trim();
    const cleanSnippet = detailSnippet
      .replace(/!?\[[^\]]*\]\([^)]+\)/g, '')
      .replace(/[`#*_>]/g, '')
      .replace(/\s+/g, ' ')
      .trim();

    let heading = '';
    let fallbackBody = '';
    if (kind === 'approval') {
      heading = safeProject.length > 0
        ? I18n.text(`需要审批 · ${safeProject}`, `Approval needed · ${safeProject}`)
        : I18n.text('需要你的审批', 'Approval needed');
      fallbackBody = I18n.text('Agent 正在等待你确认操作权限', 'Agent is waiting for your approval');
    } else if (kind === 'needs_input') {
      heading = safeProject.length > 0
        ? I18n.text(`等待回复 · ${safeProject}`, `Input needed · ${safeProject}`)
        : I18n.text('需要你的输入', 'Input needed');
      fallbackBody = I18n.text('Agent 提出了问题，等你确认后继续', 'Agent has a question before continuing');
    } else if (kind === 'error') {
      heading = safeProject.length > 0
        ? I18n.text(`任务异常 · ${safeProject}`, `Task failed · ${safeProject}`)
        : I18n.text('任务运行异常', 'Task failed');
      fallbackBody = I18n.text('执行中断，点击查看详情', 'Run encountered an error — tap to inspect');
    } else {
      heading = safeProject.length > 0
        ? I18n.text(`任务已完成 · ${safeProject}`, `Task completed · ${safeProject}`)
        : I18n.text('任务已完成', 'Task completed');
      fallbackBody = I18n.text('本轮执行已完成，点击查看结果', 'Finished running — tap to review');
    }

    const bodyText = cleanSnippet.length > 0
      ? `${safeTitle} — ${this.compactLabel(cleanSnippet, 96)}`
      : `${safeTitle} · ${fallbackBody}`;

    // Always publish to HarmonyOS system notification shade (so sound/haptics/shade record work
    // whether the app is backgrounded OR the user is on another tab/thread in foreground!).
    const targetEnvId = envId.length > 0 ? envId : this.activeEnvironmentId;
    this.notificationService.publishThreadAlert(
      threadId,
      targetEnvId,
      heading,
      bodyText,
      safeProject
    ).then((ok: boolean) => {
      this.addDiagnostic(ok ? 'info' : 'warn', 'notify', `System publish ${ok ? 'OK' : 'skipped'} for ${threadId.slice(0, 8)} (${kind})`);
    }).catch((_e: Error) => {});

    // Additionally surface the clickable in-app top banner when in foreground
    if (!AppLifecycleState.connect().inBackground) {
      this.inAppNotifyThreadId = threadId;
      this.inAppNotifyEnvId = targetEnvId;
      this.inAppNotifyKind = kind;
      this.inAppNotifyTitle = heading;
      this.inAppNotifyBody = bodyText;
      this.inAppNotifyProject = safeProject;
      this.inAppNotifyVisible = true;
      this.inAppNotifyTimer = this.clearTimer(this.inAppNotifyTimer);
      this.inAppNotifyTimer = setTimeout(() => {
        this.inAppNotifyTimer = -1;
        this.inAppNotifyVisible = false;
        this.inAppNotifyThreadId = '';
        this.inAppNotifyEnvId = '';
      }, 5500);
    }
  }

  closeMobileDetail(): void {
    // Cancel deferred entry work timers so returning mid-load never mutates state during teardown
    this.clearPendingSelectionTimers();
    this.threadFallbackTimer = this.clearTimer(this.threadFallbackTimer);
    // Persist any unsaved draft before leaving detail screen
    if (this.selectedThreadId.length > 0) {
      if (this.composerText.length > 0) {
        this.draftsByThread.set(this.selectedThreadId, this.composerText);
      } else {
        this.draftsByThread.delete(this.selectedThreadId);
      }
      this.scheduleDraftFlush();
    }
    this.revertModalItem = null;
    this.mobileDetailOpen = false;
    // Release any scroll-idle freeze immediately on exit
    this.setTimelineScrolling(false);
    // If the user expanded a large history window (>80 items), compact back to default 5 turns on exit
    if (this.selectedThreadId.length > 0 && this.currentMessages.length > 80) {
      const full = this.messagesByThread.get(this.selectedThreadId);
      if (full !== undefined && full.length > 80) {
        this.windowAnchorItemId = '';
        this.windowShowAll = false;
        this.syncVisibleWindowForSelectedThread(full, true);
      }
    }
    // Defer WS thread unsubscribe by 8s when returning to thread list on phones:
    // Rapid back-and-forth browsing keeps the stream warm with ZERO re-subscribe / 2400-item reconciliation lag!
    if (!this.isSplitViewport) {
      if (this.deferredUnsubscribeTimer !== -1) {
        clearTimeout(this.deferredUnsubscribeTimer);
      }
      const leavingTid = this.selectedThreadId;
      this.deferredUnsubscribeTimer = setTimeout(() => {
        this.deferredUnsubscribeTimer = -1;
        if (!this.mobileDetailOpen && !this.isSplitViewport && this.threadStreamThreadId === leavingTid) {
          this.unsubscribeActiveThreadStream();
        }
      }, 8000);
      if (!this.inspectorOpen) {
        this.detachRemoteTerminal();
      }
    }
  }

  private selectThreadInternal(threadId: string, openDetailOnMobile: boolean, keepParentContext: boolean): void {
    this.clearPendingSelectionTimers();
    // ULTRA-FAST SAME-THREAD RE-ENTRY PATH (<0.5ms):
    // When re-entering the exact same thread already warm in `ThreadDetailView`, skip ALL array clones
    // and `@Trace` churn — just reveal the warm layer and lazily resume the WS delta stream!
    const ramMsgs = this.messagesByThread.get(threadId);
    const hasRamCache = ramMsgs !== undefined && ramMsgs.length > 0;
    const isSameWarmThread =
      !keepParentContext &&
      this.selectedThreadId === threadId &&
      hasRamCache &&
      this.currentMessages.length > 0;
    if (isSameWarmThread) {
      const thSame = this.activeThread();
      if (thSame !== null && thSame.unreadCount !== 0) {
        thSame.unreadCount = 0;
      }
      if (this.isLoadingThread) {
        this.isLoadingThread = false;
      }
      if (openDetailOnMobile && !this.mobileDetailOpen) {
        this.mobileDetailOpen = true;
      }
      const envSame = this.activeEnvironment();
      const epochSame = this.connectionEpoch;
      if (envSame !== null && this.rpcClient !== null && this.rpcClient.isConnected()) {
        if (this.threadStreamId.length === 0 || this.threadStreamThreadId !== threadId) {
          this.pendingSelectWorkTimer = setTimeout(() => {
            this.pendingSelectWorkTimer = -1;
            if (epochSame === this.connectionEpoch && this.selectedThreadId === threadId && (this.mobileDetailOpen || this.isSplitViewport)) {
              this.subscribeRemoteThread(threadId);
            }
          }, 60);
        } else {
          this.ensureActiveThreadStaleWatchdog();
        }
      }
      return;
    }

    if (this.selectedThreadId.length > 0 && this.selectedThreadId !== threadId) {
      if (this.composerText.length > 0) {
        this.draftsByThread.delete(this.selectedThreadId);
        this.draftsByThread.set(this.selectedThreadId, this.composerText);
      } else {
        this.draftsByThread.delete(this.selectedThreadId);
      }
      this.scheduleDraftFlush();
      this.editingRevertedHint = '';
      this.composerAttachmentMenuOpen = false;
      // Release any hung resync lock & pending timer from the previous thread so the newly selected thread can resync immediately
      this.threadResyncTimer = this.clearTimer(this.threadResyncTimer);
      this.threadResyncSeq++;
      this.threadResyncInFlight = false;
      this.threadResyncPendingAfterInFlight = false;
    }
    // Frame 0 (synchronous <1ms): switch selection & render cached tail window with minimal @Trace writes!
    this.clearTimelineThrottleTimers();
    this.isTimelineScrolling = false;
    this.windowAnchorItemId = '';
    this.windowShowAll = false;
    this.threadLoadError = '';
    this.threadLoadProgressText = '';
    this.hasMoreRemoteHistory = this.hasMoreHistoryByThread.get(threadId) === true;
    this.isLoadingRemoteHistory = false;
    this.threadLoadSeq++;
    this.selectedThreadId = threadId;
    const nextDraft = this.draftsByThread.get(threadId) ?? '';
    if (this.composerText !== nextDraft) {
      this.composerText = nextDraft;
    }
    this.syncVisibleWindowForSelectedThread(ramMsgs !== undefined ? ramMsgs : [], true);
    if (hasRamCache && this.isLoadingThread) {
      this.isLoadingThread = false;
    }
    const q = this.queuedByThread.get(threadId);
    if ((q !== undefined && q.length > 0) || this.currentQueue.length > 0) {
      this.currentQueue = q !== undefined ? q.slice() : [];
    }
    const reqs = this.pendingRequestsByThread.get(threadId);
    if ((reqs !== undefined && reqs.length > 0) || this.pendingRequests.length > 0) {
      this.pendingRequests = reqs !== undefined ? reqs.slice() : [];
    }
    const bgTasks = this.backgroundTasksByThread.get(threadId);
    if ((bgTasks !== undefined && bgTasks.length > 0) || this.backgroundTasks.length > 0) {
      this.backgroundTasks = bgTasks !== undefined ? bgTasks.slice() : [];
    }
    if (this.isStoppingBackgroundTasks) {
      this.isStoppingBackgroundTasks = false;
    }
    const th = this.activeThread();
    if (th !== null) {
      if (th.unreadCount !== 0) {
        th.unreadCount = 0;
      }
      if (!keepParentContext && th.isSubagent && th.parentThreadId.length > 0) {
        this.activeSubagentParentId = th.parentThreadId;
        this.activeSubagentParentTitle = this.resolveThreadTitleById(th.parentThreadId);
      }
    }
    this.refreshCurrentSubagentListForThread(threadId);
    if (openDetailOnMobile && !this.mobileDetailOpen) {
      this.mobileDetailOpen = true;
    }

    const env = this.activeEnvironment();
    const envId = this.activeEnvironmentId;
    const epoch = this.connectionEpoch;
    const curEnvEpoch = this.envEpoch;
    const projectIdForHydrate = th !== null ? th.projectId : '';
    const worktreeForHydrate = th !== null ? th.worktreePath : '';

    if (hasRamCache) {
      // RAM cache hit: defer WS incremental subscribe & secondary RPCs off Frame 0 so UI hits 120fps!
      if (env !== null && this.rpcClient !== null && this.rpcClient.isConnected()) {
        this.pendingSelectWorkTimer = setTimeout(() => {
          this.pendingSelectWorkTimer = -1;
          if (curEnvEpoch === this.envEpoch && this.selectedThreadId === threadId && this.rpcClient !== null && this.rpcClient.isConnected()) {
            this.subscribeRemoteThread(threadId);
          }
        }, 90);
        this.pendingFamilyTimer = setTimeout(() => {
          this.pendingFamilyTimer = -1;
          if (curEnvEpoch === this.envEpoch && this.selectedThreadId === threadId && this.rpcClient !== null && this.rpcClient.isConnected()) {
            this.refreshThreadFamily(threadId).catch((_e: Error) => {});
          }
        }, 120);
        if (projectIdForHydrate.length > 0) {
          this.pendingWorkspaceHydrateTimer = setTimeout(() => {
            this.pendingWorkspaceHydrateTimer = -1;
            if (curEnvEpoch === this.envEpoch && this.selectedThreadId === threadId && this.rpcClient !== null && this.rpcClient.isConnected()) {
              this.hydrateProjectWorkspace(projectIdForHydrate, worktreeForHydrate);
            }
          }, 240);
        }
      }
      return;
    }

    // Cold thread (not in RAM yet): check persistent DiskCache (~3ms) FIRST — gated on `envEpoch`
    // (NOT `connectionEpoch`) so a fast LAN `onConnected` event NEVER cancels our disk cache hydration!
    this.diskCache.loadThreadSnapshot(envId, threadId).then((diskEntry: CachedThreadDiskEntry | null) => {
      if (curEnvEpoch !== this.envEpoch || this.selectedThreadId !== threadId) {
        return;
      }
      const alreadyHydratedLive = (this.messagesByThread.get(threadId)?.length ?? 0) > 0;
      if (diskEntry !== null && !alreadyHydratedLive) {
        this.hydrateThreadFromDiskEntry(diskEntry);
        this.addDiagnostic('info', 'cache', `Disk-cache hit for ${threadId} (seq=${diskEntry.snapshotSequence})`);
      } else if (!alreadyHydratedLive) {
        this.isLoadingThread = true;
      }
      if (env !== null && this.rpcClient !== null && this.rpcClient.isConnected()) {
        this.subscribeRemoteThread(threadId);
        this.pendingFamilyTimer = setTimeout(() => {
          this.pendingFamilyTimer = -1;
          if (curEnvEpoch === this.envEpoch && this.selectedThreadId === threadId && this.rpcClient !== null && this.rpcClient.isConnected()) {
            this.refreshThreadFamily(threadId).catch((_e: Error) => {});
          }
        }, 110);
        if (projectIdForHydrate.length > 0) {
          this.pendingWorkspaceHydrateTimer = setTimeout(() => {
            this.pendingWorkspaceHydrateTimer = -1;
            if (curEnvEpoch === this.envEpoch && this.selectedThreadId === threadId && this.rpcClient !== null && this.rpcClient.isConnected()) {
              this.hydrateProjectWorkspace(projectIdForHydrate, worktreeForHydrate);
            }
          }, 220);
        }
      }
    }).catch((_e: Error) => {
      if (curEnvEpoch !== this.envEpoch || this.selectedThreadId !== threadId) {
        return;
      }
      this.isLoadingThread = true;
      if (env !== null && this.rpcClient !== null && this.rpcClient.isConnected()) {
        this.subscribeRemoteThread(threadId);
      }
    });
  }

  private hydrateThreadFromDiskEntry(entry: CachedThreadDiskEntry): void {
    const snap: Record<string, Object> = {};
    snap['projection'] = entry.projection;
    snap['snapshotSequence'] = entry.snapshotSequence;
    snap['eventLogId'] = entry.eventLogId;
    snap['hasMoreHistory'] = entry.hasMoreHistory;
    this.applyThreadSnapshot(entry.threadId, snap, false, true);
  }

  private schedulePersistThreadCache(threadId: string, delayMs: number = 1200): void {
    const envId = this.activeEnvironmentId;
    if (envId.length === 0 || threadId.length === 0) {
      return;
    }
    const existingTimer = this.threadDiskSaveTimers.get(threadId);
    if (existingTimer !== undefined) {
      clearTimeout(existingTimer);
    }
    const curEnvEpoch = this.envEpoch;
    // Defer off interactive transition / scroll windows (1.2s idle) so returning to list stays 120fps!
    const timer = setTimeout(() => {
      this.threadDiskSaveTimers.delete(threadId);
      if (curEnvEpoch !== this.envEpoch || envId !== this.activeEnvironmentId) {
        return;
      }
      if (this.isTimelineScrolling) {
        this.schedulePersistThreadCache(threadId, 800);
        return;
      }
      const proj = this.rawProjectionByThread.get(threadId);
      if (proj === undefined) {
        return;
      }
      const seq = this.threadSequenceById.get(threadId) ?? 0;
      const logId = this.threadEventLogIdById.get(threadId) ?? '';
      const hasMore = this.hasMoreHistoryByThread.get(threadId) === true;
      this.diskCache.saveThreadSnapshot(envId, threadId, seq, logId, proj, hasMore, this.isSubagentThreadId(threadId)).catch((_e: Error) => {});
    }, delayMs);
    this.threadDiskSaveTimers.set(threadId, timer);
  }

  private prewarmDiskCachesForEnv(envId: string): void {
    if (envId.length === 0) {
      return;
    }
    // CRITICAL FIX: gate disk cache prewarm on `envEpoch` (NOT `connectionEpoch`)!
    // Previously `onConnected` incremented `connectionEpoch++` in <10ms on LAN and aborted EVERY disk prewarm!
    const curEnvEpoch = this.envEpoch;
    // 1. Pre-warm top 6 recently opened TOP-LEVEL threads (never waste boot slots on subagent threads!)
    this.diskCache.loadRecentThreadIds(envId).then((recentIds: string[]) => {
      if (curEnvEpoch !== this.envEpoch || recentIds.length === 0) {
        return;
      }
      const top: string[] = [];
      for (let i = 0; i < recentIds.length && top.length < 6; i++) {
        const candidateId = recentIds[i];
        if (!this.isSubagentThreadId(candidateId)) {
          top.push(candidateId);
        }
      }
      for (let i = 0; i < top.length; i++) {
        const tid = top[i];
        this.diskCache.loadThreadSnapshot(envId, tid).then((entry: CachedThreadDiskEntry | null) => {
          if (curEnvEpoch !== this.envEpoch || entry === null) {
            return;
          }
          if (!this.messagesByThread.has(tid) && !this.rawProjectionByThread.has(tid)) {
            this.hydrateThreadFromDiskEntry(entry);
            // Off-frame pre-warm Markdown AST & inline spans of the bottom 5 messages so opening is 0ms!
            if (i < 4) {
              const preMsgs = this.messagesByThread.get(tid);
              if (preMsgs !== undefined && preMsgs.length > 0) {
                const tailTexts: string[] = [];
                const startIdx = Math.max(0, preMsgs.length - 5);
                for (let m = startIdx; m < preMsgs.length; m++) {
                  if (preMsgs[m].kind === 'assistant_message' && preMsgs[m].text.length > 0) {
                    tailTexts.push(preMsgs[m].text);
                  }
                }
                if (tailTexts.length > 0) {
                  setTimeout(() => {
                    prewarmMarkdownTexts(tailTexts);
                  }, 40 + i * 35);
                }
              }
            }
          }
        }).catch((_e: Error) => {});
      }
    }).catch((_e: Error) => {});

    // 2. Pre-warm cached PRs & Issues from disk so cold-start tab switches show items in 0ms without re-fetching!
    this.diskCache.loadPullRequestsCache(envId).then((entry: CachedCollectionDiskEntry | null) => {
      if (curEnvEpoch !== this.envEpoch || entry === null || this.pullRequests.length > 0) {
        return;
      }
      this.applyRemotePullRequests(entry.raw, true);
      this.lastPrFetchAt = entry.savedAt > 0 ? entry.savedAt : Date.now();
      this.lastPrFilterKey = this.buildPrFilterKey(entry.filterState, '', '');
    }).catch((_e: Error) => {});

    this.diskCache.loadIssuesCache(envId).then((entry: CachedCollectionDiskEntry | null) => {
      if (curEnvEpoch !== this.envEpoch || entry === null || this.issues.length > 0) {
        return;
      }
      this.applyRemoteIssues(entry.raw, true);
      this.lastIssueFetchAt = entry.savedAt > 0 ? entry.savedAt : Date.now();
      this.lastIssueFilterKey = this.buildIssueFilterKey(entry.filterState, '', '');
    }).catch((_e: Error) => {});
  }

  /**
   * When on fast local LAN, quietly pre-caches the top 3 newest active threads onto disk while idle
   * so even threads you just started on Mac are already cached offline before you leave onto 5G + Relay!
   */
  private isTrueFastLocalLan(hostUrl: string, latencyMs: number): boolean {
    const lower = hostUrl.toLowerCase();
    if (this.isRelayUrl(lower) || lower.indexOf('.ts.net') >= 0) {
      return false;
    }
    const hostMatch = /^https?:\/\/([^:/?#]+)/i.exec(lower);
    const host = hostMatch !== null ? hostMatch[1] : '';
    if (host.length === 0) {
      return false;
    }
    // Tailscale CGNAT (100.64.0.0/10) is remote VPN, NOT local LAN
    const tsMatch = /^100\.(\d+)\.\d+\.\d+$/.exec(host);
    if (tsMatch !== null) {
      const oct2 = Number(tsMatch[1]);
      if (oct2 >= 64 && oct2 <= 127) {
        return false;
      }
    }
    if (host === '127.0.0.1' || host === 'localhost' || host === '10.0.2.2') {
      return true;
    }
    const myIp = this.localDeviceIp;
    if (myIp.length > 0 && myIp.lastIndexOf('.') > 0 && host.lastIndexOf('.') > 0) {
      if (myIp.substring(0, myIp.lastIndexOf('.')) === host.substring(0, host.lastIndexOf('.'))) {
        return true;
      }
    }
    // Tailscale subnet router exposing home 192.168.x.x over cellular/remote Wi-Fi will have higher RTT
    return latencyMs > 0 && latencyMs < 20;
  }

  private scheduleLanBackgroundPrefetch(): void {
    if (this.lanPrefetchTimer !== -1) {
      clearTimeout(this.lanPrefetchTimer);
      this.lanPrefetchTimer = -1;
    }
    const env = this.activeEnvironment();
    if (env === null || this.rpcClient === null || !this.rpcClient.isConnected()) {
      return;
    }
    // Only prefetch on genuine same-LAN low-latency Wi-Fi — NEVER waste Tailscale/VPN/Relay bandwidth!
    if (env.connectionMethod === 'relay' || !this.isTrueFastLocalLan(env.hostUrl, env.lastLatencyMs)) {
      return;
    }
    const curEnvEpoch = this.envEpoch;
    const envId = env.id;
    this.lanPrefetchTimer = setTimeout(() => {
      this.lanPrefetchTimer = -1;
      // Never block UI while user is scrolling, on non-Threads tabs (Usage/PRs/Issues/Settings), or loading a thread
      if (curEnvEpoch !== this.envEpoch ||
        this.rpcClient === null ||
        !this.rpcClient.isConnected() ||
        this.isLoadingThread ||
        this.isTimelineScrolling ||
        this.activeTab !== 'threads' ||
        this.selectedThreadId.length > 0) {
        return;
      }
      const candidates: string[] = [];
      for (let i = 0; i < this.threads.length && candidates.length < 2; i++) {
        const t = this.threads[i];
        if (!t.archived && !t.isSubagent && !this.messagesByThread.has(t.id)) {
          candidates.push(t.id);
        }
      }
      if (candidates.length === 0) {
        return;
      }
      (async (): Promise<void> => {
        for (let i = 0; i < candidates.length; i++) {
          if (curEnvEpoch !== this.envEpoch ||
            this.rpcClient === null ||
            !this.rpcClient.isConnected() ||
            this.isLoadingThread ||
            this.isTimelineScrolling ||
            this.activeTab !== 'threads' ||
            this.selectedThreadId.length > 0) {
            return;
          }
          const tid = candidates[i];
          if (this.messagesByThread.has(tid)) {
            continue;
          }
          const onDisk = await this.diskCache.loadThreadSnapshot(envId, tid);
          if (onDisk !== null) {
            const rawMsgs = onDisk.projection['messages'];
            const rawActs = onDisk.projection['activities'];
            const estCount = (Array.isArray(rawMsgs) ? (rawMsgs as Object[]).length : 0) +
              (Array.isArray(rawActs) ? (rawActs as Object[]).length : 0);
            // Skip speculative hydration of mega-threads (> 600 items) in background so UI never stalls
            if (curEnvEpoch === this.envEpoch &&
              !this.messagesByThread.has(tid) &&
              !this.isTimelineScrolling &&
              this.activeTab === 'threads' &&
              estCount <= 600) {
              this.hydrateThreadFromDiskEntry(onDisk);
            }
            continue;
          }
          const snap = await this.rpcClient.fetchThreadBoundedSnapshotHttp(tid).catch((): null => null);
          if (curEnvEpoch === this.envEpoch &&
            snap !== null &&
            !this.messagesByThread.has(tid) &&
            !this.isTimelineScrolling &&
            this.activeTab === 'threads') {
            this.applyThreadSnapshot(tid, snap, false, false);
          }
        }
      })();
    }, 1200);
  }

  async manualRefreshThreads(): Promise<void> {
    if (this.isRefreshingList) {
      return;
    }
    const env = this.activeEnvironment();
    if (env === null) {
      return;
    }
    this.isRefreshingList = true;
    const epoch = this.connectionEpoch;
    const startedAt = Date.now();
    try {
      if (this.rpcClient !== null && this.rpcClient.isConnected()) {
        if (this.threadFilter === 'archived') {
          await this.refreshArchivedThreads(true);
        }
        const snap = await this.rpcClient.fetchShellSnapshotHttp();
        if (epoch === this.connectionEpoch && snap !== null) {
          this.applyShellSnapshot(snap, true);
        }
        this.probeAllRoutesForEnvironment(env.id, false, false).catch((_e: Error) => {});
      } else {
        this.connectToEnvironment(env);
      }
    } catch (err) {
      this.addDiagnostic('warn', 'sync', `Pull-to-refresh failed: ${String(err)}`);
    } finally {
      const elapsed = Date.now() - startedAt;
      const minWait = Math.max(0, 260 - elapsed);
      setTimeout(() => {
        if (epoch === this.connectionEpoch) {
          this.isRefreshingList = false;
        }
      }, minWait);
    }
  }

  selectPullRequest(prId: string, openDetailOnMobile: boolean = true): void {
    this.selectedPrId = prId;
    if (openDetailOnMobile) {
      this.mobileDetailOpen = true;
    }
    const pr = this.activePullRequest();
    if (pr !== null && pr.id === prId) {
      this.loadPullRequestDetail(pr).catch((_e: Error) => {});
    }
  }

  selectIssue(issueId: string, openDetailOnMobile: boolean = true): void {
    this.selectedIssueId = issueId;
    if (openDetailOnMobile) {
      this.mobileDetailOpen = true;
    }
    const iss = this.activeIssue();
    if (iss !== null && iss.id === issueId) {
      this.loadIssueDetail(iss).catch((_e: Error) => {});
    }
  }

  openInspector(tab: InspectorPaneTab): void {
    this.inspectorOpen = true;
    this.setInspectorTab(tab);
  }

  setInspectorTab(tab: InspectorPaneTab): void {
    this.inspectorTab = tab;
    if (this.rpcClient === null || !this.rpcClient.isConnected()) {
      return;
    }
    if (tab === 'diffs') {
      this.refreshWorkspaceDiff().catch((_e: Error) => {});
    } else if (tab === 'files') {
      const th = this.activeThread();
      if (th !== null && th.projectId.length > 0 && this.files.length === 0) {
        this.hydrateProjectWorkspace(th.projectId, th.worktreePath);
      }
    } else if (tab === 'terminal') {
      this.attachRemoteTerminal(false);
    } else if (tab === 'preview') {
      this.refreshPreviewTargets().catch((_e: Error) => {});
    }
  }

  closeInspector(): void {
    this.inspectorOpen = false;
  }

  resolvePreviewUrlForDevice(rawUrl: string): string {
    const clean = rawUrl.trim();
    if (clean.length === 0) {
      return '';
    }
    const withScheme = /^https?:\/\//i.test(clean) ? clean : `http://${clean}`;
    return this.rewriteLocalhostToActiveHost(withScheme);
  }

  openUrlInWebPreviewSheet(rawUrl: string, title: string = ''): void {
    const targetUrl = this.resolvePreviewUrlForDevice(rawUrl);
    if (targetUrl.length === 0) {
      return;
    }
    this.webPreviewSeq++;
    this.webPreviewVisible = true;
    this.webPreviewLoading = false;
    this.webPreviewError = '';
    this.webPreviewTitle = title.length > 0 ? title : targetUrl;
    this.webPreviewSubtitle = targetUrl;
    this.webPreviewUrl = targetUrl;
  }

  private resolveActiveCwd(): string {
    const th = this.activeThread();
    if (th !== null) {
      if (th.worktreePath.length > 0) {
        return th.worktreePath;
      }
      const p = this.resolveProjectPath(th.projectId);
      if (p.length > 0) {
        return p;
      }
    }
    return this.projects.length > 0 ? this.projects[0].path : '';
  }

  async refreshWorkspaceDiff(): Promise<void> {
    if (this.rpcClient === null || !this.rpcClient.isConnected()) {
      this.diffError = I18n.text('主机未连接', 'Host offline');
      return;
    }
    const cwd = this.resolveActiveCwd();
    if (cwd.length === 0) {
      this.diffs = [];
      this.diffSourceTitle = '';
      this.diffError = '';
      return;
    }
    const seq = ++this.diffFetchSeq;
    const epoch = this.connectionEpoch;
    this.isLoadingDiffs = true;
    this.diffError = '';
    try {
      const payload: Record<string, Object> = {};
      payload['cwd'] = cwd;
      let res = await this.rpcClient.callRpc('review.getDiffPreview', payload, 15000);
      if (seq !== this.diffFetchSeq || epoch !== this.connectionEpoch) {
        return;
      }
      if (res !== null && typeof res === 'object') {
        const obj = res as Record<string, Object>;
        const rawSources = obj['sources'];
        if (Array.isArray(rawSources) && (rawSources as Object[]).length > 0) {
          const sList = rawSources as Object[];
          // Prefer working-tree source if it has changes, otherwise first non-empty source
          let chosen: Record<string, Object> = sList[0] as Record<string, Object>;
          for (let i = 0; i < sList.length; i++) {
            const src = sList[i] as Record<string, Object>;
            const diffTxt = this.str(src, 'diff');
            const fArr = src['files'];
            if (diffTxt.length > 0 || (Array.isArray(fArr) && (fArr as Object[]).length > 0)) {
              chosen = src;
              if (this.str(src, 'kind') === 'working-tree') {
                break;
              }
            }
          }
          this.diffSourceTitle = this.str(chosen, 'title') || this.str(chosen, 'kind') || 'Working Tree';
          const parsed = this.parseUnifiedDiff(this.str(chosen, 'diff'), chosen['files']);
          this.diffs = parsed;
          let totalAdd = 0;
          let totalDel = 0;
          for (let i = 0; i < parsed.length; i++) {
            totalAdd += parsed[i].additions;
            totalDel += parsed[i].deletions;
          }
          const th = this.activeThread();
          if (th !== null) {
            th.diffAdded = totalAdd;
            th.diffRemoved = totalDel;
          }
          this.addDiagnostic('info', 'diff', `Loaded ${parsed.length} diff file(s) (+${totalAdd} -${totalDel}) from ${this.diffSourceTitle}`);
          return;
        }
      }
      this.diffs = [];
      this.diffSourceTitle = '';
    } catch (err) {
      if (seq !== this.diffFetchSeq || epoch !== this.connectionEpoch) {
        return;
      }
      const msg = err instanceof Error ? err.message : String(err);
      this.diffError = msg;
      this.addDiagnostic('warn', 'diff', `review.getDiffPreview failed: ${msg}`);
    } finally {
      if (seq === this.diffFetchSeq) {
        this.isLoadingDiffs = false;
      }
    }
  }

  private parseUnifiedDiff(diffText: string, rawFileStats: Object | undefined): DiffFile[] {
    const files: DiffFile[] = [];
    const byPath = new Map<string, DiffFile>();

    if (diffText.trim().length > 0) {
      const lines = diffText.split('\n');
      let current: DiffFile | null = null;
      let oldLine = 0;
      let newLine = 0;
      const MAX_LINES_PER_FILE = 220;

      for (let i = 0; i < lines.length; i++) {
        const line = lines[i];
        if (line.startsWith('diff --git ')) {
          // Format: diff --git a/path b/path
          const bIdx = line.indexOf(' b/');
          const fPath = bIdx > 0 ? line.substring(bIdx + 3).trim() : line.substring(11).trim();
          current = new DiffFile();
          current.path = fPath;
          current.status = 'modified';
          files.push(current);
          byPath.set(fPath, current);
          continue;
        }
        if (current === null) {
          continue;
        }
        if (line.startsWith('new file mode')) {
          current.status = 'added';
          continue;
        }
        if (line.startsWith('deleted file mode')) {
          current.status = 'deleted';
          continue;
        }
        if (line.startsWith('rename from ')) {
          current.status = 'renamed';
          current.oldPath = line.substring(12).trim();
          continue;
        }
        if (line.startsWith('--- ') || line.startsWith('+++ ') || line.startsWith('index ') || line.startsWith('rename to ')) {
          continue;
        }
        if (line.startsWith('@@ ')) {
          const hm = /@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@/.exec(line);
          if (hm !== null) {
            oldLine = Number(hm[1]);
            newLine = Number(hm[2]);
          }
          if (current.lines.length < MAX_LINES_PER_FILE) {
            const dl = new DiffLine();
            dl.lineType = 'hunk';
            dl.text = line;
            current.lines.push(dl);
          }
          continue;
        }
        if (line.startsWith('+')) {
          current.additions++;
          if (current.lines.length < MAX_LINES_PER_FILE) {
            const dl = new DiffLine();
            dl.lineType = 'add';
            dl.newLine = newLine++;
            dl.text = line.substring(1);
            current.lines.push(dl);
          } else {
            newLine++;
          }
        } else if (line.startsWith('-')) {
          current.deletions++;
          if (current.lines.length < MAX_LINES_PER_FILE) {
            const dl = new DiffLine();
            dl.lineType = 'del';
            dl.oldLine = oldLine++;
            dl.text = line.substring(1);
            current.lines.push(dl);
          } else {
            oldLine++;
          }
        } else if (line.startsWith(' ') || line.length === 0) {
          if (current.lines.length < MAX_LINES_PER_FILE) {
            const dl = new DiffLine();
            dl.lineType = 'context';
            dl.oldLine = oldLine++;
            dl.newLine = newLine++;
            dl.text = line.startsWith(' ') ? line.substring(1) : '';
            current.lines.push(dl);
          } else {
            oldLine++;
            newLine++;
          }
        }
      }
    }

    // Merge file stats (e.g. untracked/deferred files without inline hunks)
    if (Array.isArray(rawFileStats)) {
      const fList = rawFileStats as Object[];
      for (let i = 0; i < fList.length; i++) {
        const fo = fList[i] as Record<string, Object>;
        const p = this.str(fo, 'path') || this.str(fo, 'newPath');
        if (p.length === 0) continue;
        const existing = byPath.get(p);
        if (existing !== undefined) {
          if (typeof fo['additions'] === 'number' && existing.additions === 0) {
            existing.additions = fo['additions'] as number;
          }
          if (typeof fo['deletions'] === 'number' && existing.deletions === 0) {
            existing.deletions = fo['deletions'] as number;
          }
        } else {
          const df = new DiffFile();
          df.path = p;
          df.oldPath = this.str(fo, 'oldPath');
          const ct = this.str(fo, 'changeType').toLowerCase();
          df.status = ct === 'new' || ct === 'added' ? 'added'
            : (ct === 'deleted' ? 'deleted' : (ct.indexOf('rename') >= 0 ? 'renamed' : 'modified'));
          df.additions = typeof fo['additions'] === 'number' ? (fo['additions'] as number) : 0;
          df.deletions = typeof fo['deletions'] === 'number' ? (fo['deletions'] as number) : 0;
          files.push(df);
          byPath.set(p, df);
        }
      }
    }
    return files;
  }

  private stripAnsiCodes(raw: string): string {
    // Strip OSC sequences (\x1b]...(\x07|\x1b\\)), CSI sequences (\x1b[...letter), and single-char ESC codes
    return raw
      .replace(/\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)/g, '')
      .replace(/\x1b\[[0-9;?]*[ -/]*[@-~]/g, '')
      .replace(/\x1b[@-Z\\-_]/g, '')
      .replace(/\r\n/g, '\n')
      .replace(/\r/g, '\n');
  }

  private syncTerminalLinesFromBuffer(): void {
    const clean = this.stripAnsiCodes(this.terminalRawBuffer);
    const all = clean.split('\n');
    const tail = all.length > 350 ? all.slice(all.length - 350) : all;
    if (this.terminals.length === 0) {
      const t = new TerminalSession();
      t.id = this.terminalIdActive;
      t.title = 'Terminal';
      t.cwd = this.terminalCwd;
      t.running = this.terminalStatus === 'running';
      t.lines = tail;
      this.terminals = [t];
    } else {
      this.terminals[0].cwd = this.terminalCwd;
      this.terminals[0].running = this.terminalStatus === 'running';
      this.terminals[0].lines = tail;
    }
    this.terminalRevision++;
  }

  attachRemoteTerminal(forceRestart: boolean = false): void {
    if (this.rpcClient === null || !this.rpcClient.isConnected()) {
      this.terminalStatus = 'error';
      this.terminalError = I18n.text('主机未连接，无法附加终端', 'Host offline — cannot attach terminal');
      return;
    }
    const tid = this.selectedThreadId;
    const cwd = this.resolveActiveCwd();
    if (tid.length === 0 || cwd.length === 0) {
      this.terminalError = I18n.text('请先打开一个包含工作区目录的会话', 'Select a thread with a workspace folder first');
      return;
    }
    if (
      !forceRestart &&
      this.terminalStreamId.length > 0 &&
      this.terminalThreadId === tid &&
      (this.terminalStatus === 'running' || this.terminalStatus === 'connecting')
    ) {
      return;
    }
    this.detachRemoteTerminal();
    this.terminalThreadId = tid;
    this.terminalCwd = cwd;
    this.terminalStatus = 'connecting';
    this.terminalError = '';
    this.terminalRawBuffer = '';

    const payload: Record<string, Object> = {};
    payload['threadId'] = tid;
    payload['terminalId'] = this.terminalIdActive;
    payload['cwd'] = cwd;
    payload['cols'] = 88;
    payload['rows'] = 28;
    payload['restartIfNotRunning'] = true;
    payload['maxHistoryBytes'] = 32768;
    this.terminalStreamId = this.rpcClient.subscribeStream('terminal.attach', payload);
    this.addDiagnostic('info', 'terminal', `Attaching PTY terminal (${this.terminalIdActive}) at ${cwd}`);
  }

  detachRemoteTerminal(): void {
    if (this.terminalStreamId.length > 0 && this.rpcClient !== null) {
      this.rpcClient.unsubscribeStream(this.terminalStreamId);
    }
    this.terminalStreamId = '';
  }

  sendTerminalRawInput(data: string): void {
    if (this.rpcClient === null || !this.rpcClient.isConnected() || data.length === 0) {
      return;
    }
    if (this.terminalStreamId.length === 0 || this.terminalThreadId !== this.selectedThreadId) {
      this.attachRemoteTerminal(false);
    }
    const tid = this.selectedThreadId;
    if (tid.length === 0) {
      return;
    }
    const payload: Record<string, Object> = {};
    payload['threadId'] = tid;
    payload['terminalId'] = this.terminalIdActive;
    payload['data'] = data;
    this.rpcClient.callRpc('terminal.write', payload, 8000).catch((err: Error) => {
      this.terminalError = err.message;
      this.showToast(err.message, true);
    });
  }

  clearRemoteTerminal(): void {
    this.terminalRawBuffer = '';
    this.syncTerminalLinesFromBuffer();
    if (this.rpcClient !== null && this.rpcClient.isConnected() && this.selectedThreadId.length > 0) {
      const payload: Record<string, Object> = {};
      payload['threadId'] = this.selectedThreadId;
      payload['terminalId'] = this.terminalIdActive;
      this.rpcClient.callRpc('terminal.clear', payload, 6000).catch((_e: Error) => {});
    }
  }

  private handleTerminalStreamValues(values: Object[]): void {
    for (let i = 0; i < values.length; i++) {
      const ev = values[i] as Record<string, Object>;
      if (ev === null || typeof ev !== 'object') {
        continue;
      }
      const evType = this.str(ev, 'type');
      if (evType === 'snapshot') {
        const snap = this.obj(ev, 'snapshot');
        this.terminalStatus = this.str(snap, 'status') || 'running';
        const cwd = this.str(snap, 'cwd');
        if (cwd.length > 0) {
          this.terminalCwd = cwd;
        }
        this.terminalError = '';
        this.terminalRawBuffer = this.str(snap, 'history');
        if (this.terminalRawBuffer.length > 40000) {
          this.terminalRawBuffer = this.terminalRawBuffer.substring(this.terminalRawBuffer.length - 40000);
        }
        this.syncTerminalLinesFromBuffer();
      } else if (evType === 'output') {
        const chunk = this.str(ev, 'data');
        if (chunk.length > 0) {
          this.terminalStatus = 'running';
          this.terminalRawBuffer += chunk;
          if (this.terminalRawBuffer.length > 40000) {
            this.terminalRawBuffer = this.terminalRawBuffer.substring(this.terminalRawBuffer.length - 40000);
          }
          this.syncTerminalLinesFromBuffer();
        }
      } else if (evType === 'cleared') {
        this.terminalRawBuffer = '';
        this.syncTerminalLinesFromBuffer();
      } else if (evType === 'exited' || evType === 'closed') {
        this.terminalStatus = 'exited';
        const code = typeof ev['exitCode'] === 'number' ? (ev['exitCode'] as number) : 0;
        this.terminalRawBuffer += `\n[process ${evType}, exit code ${code}]\n`;
        this.syncTerminalLinesFromBuffer();
      } else if (evType === 'error') {
        this.terminalStatus = 'error';
        this.terminalError = this.str(ev, 'message') || 'Terminal error';
      }
    }
  }

  async refreshPreviewTargets(): Promise<void> {
    if (this.rpcClient === null || !this.rpcClient.isConnected()) {
      return;
    }
    this.isLoadingPreviews = true;
    const epoch = this.connectionEpoch;

    // Ensure local server auto-discovery stream is active
    if (this.localServersStreamId.length === 0) {
      const empty: Record<string, Object> = {};
      this.localServersStreamId = this.rpcClient.subscribeStream('subscribeDiscoveredLocalServers', empty);
    }

    try {
      const tid = this.selectedThreadId;
      if (tid.length > 0) {
        const payload: Record<string, Object> = {};
        payload['threadId'] = tid;
        const res = await this.rpcClient.callRpc('preview.list', payload, 10000);
        if (epoch !== this.connectionEpoch) {
          return;
        }
        if (res !== null && typeof res === 'object') {
          const obj = res as Record<string, Object>;
          const sessions = obj['sessions'];
          if (Array.isArray(sessions)) {
            this.mergePreviewTargetsFromSessions(sessions as Object[]);
          }
        }
      }
    } catch (err) {
      this.addDiagnostic('warn', 'preview', `preview.list: ${String(err)}`);
    } finally {
      if (epoch === this.connectionEpoch) {
        this.isLoadingPreviews = false;
      }
    }
  }

  private mergePreviewTargetsFromSessions(sessions: Object[]): void {
    const byUrl = new Map<string, PreviewTarget>();
    for (let i = 0; i < this.previews.length; i++) {
      byUrl.set(this.previews[i].url, this.previews[i]);
    }
    for (let i = 0; i < sessions.length; i++) {
      const so = sessions[i] as Record<string, Object>;
      const nav = this.obj(so, 'navStatus');
      const rawUrl = this.str(nav, 'url') || this.str(so, 'url');
      if (rawUrl.length === 0) continue;
      const lanUrl = this.resolvePreviewUrlForDevice(rawUrl);
      const pt = new PreviewTarget();
      pt.id = this.str(so, 'tabId') || `prev_${i}`;
      pt.title = this.str(nav, 'title') || rawUrl;
      pt.url = lanUrl;
      pt.kind = 'browser';
      byUrl.set(lanUrl, pt);
    }
    const merged: PreviewTarget[] = [];
    byUrl.forEach((v: PreviewTarget) => merged.push(v));
    this.previews = merged;
    if (this.previewActiveUrl.length === 0 && merged.length > 0) {
      this.previewActiveUrl = merged[0].url;
    }
  }

  private handleLocalServersStreamValues(values: Object[]): void {
    for (let i = 0; i < values.length; i++) {
      const v = values[i] as Record<string, Object>;
      if (v === null || typeof v !== 'object') continue;
      const rawServers = v['servers'] ?? v['discoveredServers'] ?? (Array.isArray(v) ? v : undefined);
      if (!Array.isArray(rawServers)) continue;
      const list = rawServers as Object[];
      const byUrl = new Map<string, PreviewTarget>();
      // Keep existing browser preview tabs
      for (let k = 0; k < this.previews.length; k++) {
        if (this.previews[k].kind === 'browser') {
          byUrl.set(this.previews[k].url, this.previews[k]);
        }
      }
      for (let k = 0; k < list.length; k++) {
        const so = list[k] as Record<string, Object>;
        const rawUrl = this.str(so, 'url');
        const port = typeof so['port'] === 'number' ? (so['port'] as number) : 0;
        const proc = this.str(so, 'processName') || 'server';
        if (rawUrl.length === 0 && port <= 0) continue;
        const lanUrl = this.resolvePreviewUrlForDevice(rawUrl.length > 0 ? rawUrl : `http://localhost:${port}`);
        const pt = new PreviewTarget();
        pt.id = `srv_${port}_${k}`;
        pt.title = port > 0 ? `:${port} ${proc}` : proc;
        pt.url = lanUrl;
        pt.kind = 'local';
        byUrl.set(lanUrl, pt);
      }
      const next: PreviewTarget[] = [];
      byUrl.forEach((item: PreviewTarget) => next.push(item));
      this.previews = next;
      if (this.previewActiveUrl.length === 0 && next.length > 0) {
        this.previewActiveUrl = next[0].url;
      }
      this.addDiagnostic('info', 'preview', `Discovered ${list.length} local dev server(s) on host`);
    }
  }

  selectFile(path: string): void {
    this.selectedFilePath = path;
    const env = this.activeEnvironment();
    const th = this.activeThread();
    const envId = env !== null ? env.id : '';
    const projId = th !== null ? th.projectId : '';
    const wt = th !== null ? th.worktreePath : '';
    const cacheKey = `${envId}|${projId}|${wt}|${path}`;
    const cached = this.fileContents.get(cacheKey);
    if (cached !== undefined) {
      // LRU promote
      this.fileContents.delete(cacheKey);
      this.fileContents.set(cacheKey, cached);
      this.selectedFileContent = cached;
      return;
    }
    this.selectedFileContent = `// ${path}\n// Loading file content from workspace...`;
    if (env !== null && this.rpcClient !== null && this.rpcClient.isConnected() && th !== null) {
      const cwd = th.worktreePath.length > 0 ? th.worktreePath : this.resolveProjectPath(th.projectId);
      if (cwd.length === 0) {
        return;
      }
      const epoch = this.connectionEpoch;
      const payload: Record<string, Object> = {};
      payload['cwd'] = cwd;
      payload['relativePath'] = path;
      this.rpcClient.callRpc('projects.readFile', payload).then((res: Object | null) => {
        if (epoch !== this.connectionEpoch) {
          return;
        }
        if (res !== null && typeof res === 'object') {
          const obj = res as Record<string, Object>;
          const content = typeof obj['contents'] === 'string'
            ? (obj['contents'] as string)
            : (typeof obj['content'] === 'string' ? (obj['content'] as string) : '');
          if (content.length > 0 || obj['exists'] !== false) {
            if (this.fileContents.size >= 40) {
              const firstKey = this.fileContents.keys().next().value as string | undefined;
              if (firstKey !== undefined) {
                this.fileContents.delete(firstKey);
              }
            }
            this.fileContents.set(cacheKey, content);
            if (this.selectedFilePath === path) {
              this.selectedFileContent = content;
            }
          }
        }
      }).catch((err: Error) => {
        this.addDiagnostic('warn', 'files', `readFile failed: ${err.message}`);
      });
    }
  }

  // --- Composer Attachments ---

  addComposerAttachment(att: ComposerAttachment): void {
    const next = this.composerAttachments.slice();
    next.push(att);
    this.composerAttachments = next;
  }

  removeComposerAttachment(id: string): void {
    const next: ComposerAttachment[] = [];
    for (let i = 0; i < this.composerAttachments.length; i++) {
      if (this.composerAttachments[i].id !== id) {
        next.push(this.composerAttachments[i]);
      }
    }
    this.composerAttachments = next;
  }

  // --- LAN Discovery ---

  async scanLanHosts(silent: boolean = false): Promise<DiscoveredLanHost[]> {
    if (!this.privacyAccepted) {
      return [];
    }
    if (this.isScanningLan) {
      return this.discoveredLanHosts;
    }
    this.isScanningLan = true;
    this.localDeviceIp = LanDiscovery.getDeviceIpv4();
    try {
      const knownUrls: string[] = [];
      for (let i = 0; i < this.environments.length; i++) {
        const env = this.environments[i];
        if (env.hostUrl.length > 0) {
          knownUrls.push(env.hostUrl);
        }
        for (let r = 0; r < env.routes.length; r++) {
          knownUrls.push(env.routes[r].url);
        }
      }
      for (let i = 0; i < this.relayEnvironments.length; i++) {
        const rec = this.relayEnvironments[i];
        if (rec.httpBaseUrl.length > 0 && rec.providerKind === 'manual') {
          knownUrls.push(rec.httpBaseUrl);
        }
        if (rec.discoveredLanUrl.length > 0) {
          knownUrls.push(rec.discoveredLanUrl);
        }
      }

      const found = await LanDiscovery.scanLan(
        knownUrls,
        3773,
        (hit: DiscoveredLanHost) => {
          if (this.privacyAccepted) {
            this.applyDiscoveredLanHost(hit);
          }
        },
        () => !this.privacyAccepted
      );
      if (!this.privacyAccepted) {
        return [];
      }
      this.discoveredLanHosts = found;
      if (!silent) {
        if (found.length > 0) {
          this.showToast(I18n.text(`局域网发现 ${found.length} 台 T3 主机`, `Found ${found.length} T3 host(s) on LAN`));
        } else {
          this.showToast(I18n.text('未在当前局域网发现 3773 端口 T3 主机，可手动输入地址', 'No T3 hosts found on LAN :3773 — enter address manually'));
        }
      }
      return found;
    } finally {
      this.isScanningLan = false;
    }
  }

  private applyDiscoveredLanHost(hit: DiscoveredLanHost): void {
    // 1. Bind discovered LAN URL onto matching T3 Connect relay record
    for (let i = 0; i < this.relayEnvironments.length; i++) {
      const rec = this.relayEnvironments[i];
      if (
        (hit.environmentId.length > 0 && rec.environmentId === hit.environmentId) ||
        (hit.label.length > 0 && rec.label === hit.label)
      ) {
        rec.discoveredLanUrl = hit.httpBaseUrl;
        if (hit.serverVersion.length > 0) {
          rec.serverVersion = hit.serverVersion;
        }
        if (hit.osName.length > 0) {
          rec.osName = hit.osName;
        }
      }
    }
    // 2. Auto-learn route onto matching saved EnvironmentProfile
    for (let i = 0; i < this.environments.length; i++) {
      const env = this.environments[i];
      if (
        ((hit.environmentId.length > 0 && env.relayEnvironmentId === hit.environmentId) ||
          env.hostUrl === hit.httpBaseUrl ||
          env.label === hit.label)
      ) {
        this.upsertRoute(env, hit.httpBaseUrl, 'lan', 'auto', false, hit.latencyMs);
      }
    }
  }

  private lightboxGallerySeq: number = 0;

  openImageLightbox(
    url: string,
    caption: string = '',
    galleryUrls: string[] = [],
    galleryCaptions: string[] = []
  ): void {
    this.lightboxGallerySeq++;
    if (galleryUrls.length > 0) {
      this.lightboxImages = galleryUrls.slice();
      this.lightboxCaptions = galleryCaptions.slice();
      const idx = galleryUrls.indexOf(url);
      this.lightboxIndex = idx >= 0 ? idx : 0;
      this.lightboxImageUrl = this.lightboxImages[this.lightboxIndex];
      this.lightboxCaption = this.lightboxCaptions[this.lightboxIndex] ?? caption;
    } else {
      this.lightboxImages = [url];
      this.lightboxCaptions = [caption];
      this.lightboxIndex = 0;
      this.lightboxImageUrl = url;
      this.lightboxCaption = caption;
    }
  }

  private collectThreadGalleryCandidates(threadId: string): GalleryCandidate[] {
    const candidates: GalleryCandidate[] = [];
    const seen = new Set<string>();
    const pushUnique = (c: GalleryCandidate, dedupeKey: string): void => {
      if (dedupeKey.length === 0 || seen.has(dedupeKey)) {
        return;
      }
      seen.add(dedupeKey);
      candidates.push(c);
    };

    const mdImgRe = /!\[([^\]]*)\]\(([^)\s]+)(?:\s+"[^"]*")?\)/g;
    const msgs = this.messagesByThread.get(threadId) ?? this.currentMessages;
    for (let i = 0; i < msgs.length; i++) {
      const m = msgs[i];
      for (let a = 0; a < m.attachments.length; a++) {
        const att = m.attachments[a];
        if (att.kind === 'image' || att.kind === 'tool_image') {
          const isToolImg = att.kind === 'tool_image';
          const rawUrl = att.dataUrl.length > 0 ? att.dataUrl : att.uri;
          const k = isToolImg
            ? `timg:${att.toolItemId}:${att.toolImageIndex}`
            : (att.id.length > 0 ? `att:${att.id}` : `uri:${rawUrl}`);
          pushUnique({
            kind: isToolImg ? 'tool_image' : 'attachment',
            raw: rawUrl,
            attachmentId: isToolImg ? '' : att.id,
            fileName: att.name,
            mimeType: att.mimeType,
            caption: att.name,
            toolItemId: att.toolItemId,
            toolImageIndex: att.toolImageIndex
          }, k);
        }
      }
      if ((m.kind === 'assistant_message' || m.kind === 'proposed_plan') && m.text.indexOf('![') >= 0) {
        const proseOnly = m.text
          .replace(/```[\s\S]*?```/g, '')
          .replace(/`[^`\n]+`/g, '');
        mdImgRe.lastIndex = 0;
        let match = mdImgRe.exec(proseOnly);
        while (match !== null) {
          const alt = (match[1] ?? '').trim();
          const src = (match[2] ?? '').trim();
          if (src.length > 0 && !src.startsWith('t3-context://')) {
            pushUnique({
              kind: 'markdown',
              raw: src,
              attachmentId: '',
              fileName: alt,
              mimeType: '',
              caption: alt,
              toolItemId: '',
              toolImageIndex: 0
            }, `md:${src}`);
          }
          match = mdImgRe.exec(proseOnly);
        }
      }
    }
    return candidates;
  }

  private peekCandidateReadyUrl(c: GalleryCandidate, threadId: string): string {
    const raw = c.raw.trim();
    if (raw.startsWith('data:image/') || this.isDeviceLocalFileUri(raw)) {
      return raw;
    }
    const localHit = this.peekCachedImageUriSync(
      c.kind,
      raw,
      c.attachmentId,
      threadId,
      c.toolItemId,
      c.toolImageIndex
    );
    if (localHit.length > 0) {
      return localHit;
    }
    if (raw.startsWith('http://') || raw.startsWith('https://')) {
      return raw;
    }
    return '';
  }

  /**
   * Opens the Lightbox immediately with ALL synchronously available images in the active thread
   * (zero delay so left/right swipe works on Frame 0), then hydrates any remaining uncached images
   * in the background without disrupting the user's current swiped position.
   */
  openThreadImageGallery(
    clickedUrl: string,
    clickedCaption: string = '',
    fallbackUrls: string[] = [],
    fallbackCaptions: string[] = []
  ): void {
    const threadId = this.selectedThreadId;
    const candidates = this.collectThreadGalleryCandidates(threadId);

    // Frame-0 synchronous build of all cached / direct URLs across the thread
    const immediateUrls: string[] = [];
    const immediateCaptions: string[] = [];
    const urlSeen = new Set<string>();
    let hasUnresolved = false;

    for (let i = 0; i < candidates.length; i++) {
      const ready = this.peekCandidateReadyUrl(candidates[i], threadId);
      if (ready.length > 0) {
        if (!urlSeen.has(ready)) {
          urlSeen.add(ready);
          immediateUrls.push(ready);
          immediateCaptions.push(candidates[i].caption || candidates[i].fileName);
        }
      } else {
        hasUnresolved = true;
      }
    }
    for (let i = 0; i < fallbackUrls.length; i++) {
      const u = fallbackUrls[i];
      if (u.length > 0 && !urlSeen.has(u)) {
        urlSeen.add(u);
        immediateUrls.push(u);
        immediateCaptions.push(fallbackCaptions[i] ?? '');
      }
    }
    if (clickedUrl.length > 0 && !urlSeen.has(clickedUrl)) {
      urlSeen.add(clickedUrl);
      immediateUrls.push(clickedUrl);
      immediateCaptions.push(clickedCaption);
    }

    this.openImageLightbox(clickedUrl, clickedCaption, immediateUrls, immediateCaptions);
    const seq = this.lightboxGallerySeq;
    if (hasUnresolved && candidates.length > 1) {
      this.hydrateThreadGalleryAsync(seq, threadId, candidates, clickedUrl, clickedCaption);
    }
  }

  private async hydrateThreadGalleryAsync(
    seq: number,
    threadId: string,
    candidates: GalleryCandidate[],
    clickedUrl: string,
    clickedCaption: string
  ): Promise<void> {
    if (candidates.length <= 1) {
      return;
    }

    const resolvedList = await Promise.all(
      candidates.map(async (c: GalleryCandidate): Promise<string> => {
        const ready = this.peekCandidateReadyUrl(c, threadId);
        if (ready.length > 0) {
          return ready;
        }
        const raw = c.raw.trim();
        try {
          return await this.resolveAssetImageUrl(
            c.kind,
            raw,
            c.attachmentId,
            c.fileName,
            c.mimeType,
            threadId,
            false,
            c.toolItemId,
            c.toolImageIndex
          );
        } catch (_e) {
          return raw.startsWith('http://') || raw.startsWith('https://') ? raw : '';
        }
      })
    );

    if (seq !== this.lightboxGallerySeq || this.lightboxImageUrl.length === 0) {
      return;
    }

    const finalUrls: string[] = [];
    const finalCaptions: string[] = [];
    const urlSeen = new Set<string>();
    for (let i = 0; i < resolvedList.length; i++) {
      const u = resolvedList[i];
      if (u.length > 0 && !urlSeen.has(u)) {
        urlSeen.add(u);
        finalUrls.push(u);
        finalCaptions.push(candidates[i].caption || candidates[i].fileName);
      }
    }

    if (finalUrls.length <= 1) {
      return;
    }

    // Preserve whichever image the user is currently viewing (even if they already swiped!)
    const activeUrl = this.lightboxImageUrl.length > 0 ? this.lightboxImageUrl : clickedUrl;
    const activeCaption = this.lightboxCaption.length > 0 ? this.lightboxCaption : clickedCaption;
    let matchedIdx = finalUrls.indexOf(activeUrl);
    if (matchedIdx < 0 && activeCaption.length > 0) {
      for (let i = 0; i < finalCaptions.length; i++) {
        if (finalCaptions[i] === activeCaption) {
          matchedIdx = i;
          break;
        }
      }
    }
    if (matchedIdx < 0) {
      finalUrls.push(activeUrl);
      finalCaptions.push(activeCaption);
      matchedIdx = finalUrls.length - 1;
    }

    // Skip redundant array replacement if the exact same gallery is already mounted
    if (
      finalUrls.length === this.lightboxImages.length &&
      matchedIdx === this.lightboxIndex
    ) {
      let identical = true;
      for (let i = 0; i < finalUrls.length; i++) {
        if (finalUrls[i] !== this.lightboxImages[i]) {
          identical = false;
          break;
        }
      }
      if (identical) {
        return;
      }
    }

    this.lightboxImages = finalUrls;
    this.lightboxCaptions = finalCaptions;
    this.lightboxIndex = matchedIdx;
    this.lightboxImageUrl = finalUrls[matchedIdx];
    this.lightboxCaption = finalCaptions[matchedIdx] ?? activeCaption;
  }

  setLightboxIndex(index: number): void {
    if (this.lightboxImages.length === 0) {
      return;
    }
    const clamped = Math.max(0, Math.min(this.lightboxImages.length - 1, index));
    this.lightboxIndex = clamped;
    this.lightboxImageUrl = this.lightboxImages[clamped];
    this.lightboxCaption = this.lightboxCaptions[clamped] ?? '';
  }

  closeImageLightbox(): void {
    this.lightboxImageUrl = '';
    this.lightboxCaption = '';
    this.lightboxImages = [];
    this.lightboxCaptions = [];
    this.lightboxIndex = 0;
  }

  closeWebPreview(): void {
    this.webPreviewSeq++;
    this.webPreviewVisible = false;
    this.webPreviewLoading = false;
    this.webPreviewUrl = '';
    this.webPreviewTitle = '';
    this.webPreviewSubtitle = '';
    this.webPreviewError = '';
  }

  closeFolderBrowser(): void {
    this.folderBrowserSeq++;
    this.folderBrowserVisible = false;
    this.folderBrowserLoading = false;
    this.folderBrowserError = '';
    this.folderBrowserPreviewFile = '';
    this.folderBrowserPreviewContent = '';
    this.folderBrowserPreviewLoading = false;
  }

  closeHostFilePreview(): void {
    this.folderBrowserPreviewFile = '';
    this.folderBrowserPreviewContent = '';
    this.folderBrowserPreviewLoading = false;
    this.folderBrowserPreviewTruncated = false;
  }

  /**
   * Native interactive Host Directory & File Browser powered by official `projects.listEntries` & `projects.readFile`.
   * Works for ANY host directory (inside or outside the active project!).
   */
  async openHostFolderBrowser(hostDirPath: string, subPath: string = ''): Promise<void> {
    const rawRoot = hostDirPath.trim();
    const cleanRoot = /^[A-Za-z]:[\\/]?$/.test(rawRoot)
      ? `${rawRoot.substring(0, 2)}\\`
      : (rawRoot.replace(/[\\/]+$/, '') || '/');
    const cleanSub = subPath.trim().replace(/^[\\/]+|[\\/]+$/g, '');
    const seq = ++this.folderBrowserSeq;

    this.folderBrowserVisible = true;
    this.folderBrowserRootPath = cleanRoot;
    this.folderBrowserSubPath = cleanSub;
    this.folderBrowserLoading = true;
    this.folderBrowserError = '';
    this.folderBrowserEntries = [];
    this.folderBrowserTruncated = false;
    this.folderBrowserPreviewFile = '';
    this.folderBrowserPreviewContent = '';
    this.folderBrowserPreviewLoading = false;

    if (this.rpcClient === null || !this.rpcClient.isConnected()) {
      this.folderBrowserLoading = false;
      this.folderBrowserError = I18n.text('主机未连接，无法列出目录内容', 'Host offline — cannot list directory');
      return;
    }

    try {
      const payload: Record<string, Object> = {};
      payload['cwd'] = cleanRoot;
      if (cleanSub.length > 0) {
        payload['directoryPath'] = cleanSub;
      }
      const res = await this.rpcClient.callRpc('projects.listEntries', payload, 12000);
      if (seq !== this.folderBrowserSeq) {
        return;
      }
      if (res !== null && typeof res === 'object') {
        const obj = res as Record<string, Object>;
        this.folderBrowserTruncated = obj['truncated'] === true;
        const rawEntries = obj['entries'];
        const parsed: HostDirEntry[] = [];
        if (Array.isArray(rawEntries)) {
          const list = rawEntries as Object[];
          for (let i = 0; i < list.length; i++) {
            const ro = list[i] as Record<string, Object>;
            const relPath = this.str(ro, 'path');
            if (relPath.length === 0) {
              continue;
            }
            const kind = this.str(ro, 'kind').toLowerCase();
            const entry = new HostDirEntry();
            entry.path = relPath;
            const sIdx = relPath.lastIndexOf('/');
            entry.name = sIdx >= 0 ? relPath.substring(sIdx + 1) : relPath;
            entry.isDir = kind === 'directory' || kind === 'dir';
            entry.ignored = ro['ignored'] === true;
            parsed.push(entry);
          }
        }
        // Sort directories first, then alphabetical by name
        parsed.sort((a: HostDirEntry, b: HostDirEntry): number => {
          if (a.isDir !== b.isDir) {
            return a.isDir ? -1 : 1;
          }
          return a.name.localeCompare(b.name);
        });
        this.folderBrowserEntries = parsed;
      }
    } catch (err) {
      if (seq !== this.folderBrowserSeq) {
        return;
      }
      const msg = err instanceof Error ? err.message : String(err);
      this.folderBrowserError = msg;
      this.addDiagnostic('warn', 'files', `listEntries failed for ${cleanRoot}: ${msg}`);
    } finally {
      if (seq === this.folderBrowserSeq) {
        this.folderBrowserLoading = false;
      }
    }
  }

  navigateFolderBrowserUp(): void {
    if (this.folderBrowserPreviewFile.length > 0) {
      this.closeHostFilePreview();
      return;
    }
    if (this.folderBrowserSubPath.length > 0) {
      const slash = Math.max(this.folderBrowserSubPath.lastIndexOf('/'), this.folderBrowserSubPath.lastIndexOf('\\'));
      const nextSub = slash >= 0 ? this.folderBrowserSubPath.substring(0, slash) : '';
      this.openHostFolderBrowser(this.folderBrowserRootPath, nextSub).catch((_e: Error) => {});
      return;
    }
    // Navigate to parent directory of rootPath on the host (POSIX & Windows drive-root safe)
    const root = this.folderBrowserRootPath;
    if (root === '/' || /^[A-Za-z]:[\\/]?$/.test(root)) {
      return;
    }
    const trimmed = root.replace(/[\\/]+$/, '');
    const slash = Math.max(trimmed.lastIndexOf('/'), trimmed.lastIndexOf('\\'));
    if (slash > 0) {
      let parentDir = trimmed.substring(0, slash);
      if (/^[A-Za-z]:$/.test(parentDir)) {
        parentDir = `${parentDir}\\`;
      }
      this.openHostFolderBrowser(parentDir, '').catch((_e: Error) => {});
    } else if (slash === 0 && trimmed.length > 1) {
      this.openHostFolderBrowser('/', '').catch((_e: Error) => {});
    }
  }

  async openHostFileInBrowser(relativePath: string, customRootPath: string = ''): Promise<void> {
    const rawCwd = customRootPath.length > 0 ? customRootPath.trim() : this.folderBrowserRootPath;
    const isWinRoot = /^[A-Za-z]:[\\/]?$/.test(rawCwd);
    const cwd = isWinRoot ? `${rawCwd.substring(0, 2)}\\` : (rawCwd === '/' ? '/' : rawCwd.replace(/[\\/]+$/, ''));
    const cleanRel = relativePath.trim().replace(/^[\\/]+/, '');
    if (cwd.length === 0 || cleanRel.length === 0) {
      return;
    }
    const sep = cwd.indexOf('\\') >= 0 ? '\\' : this.hostPathSeparator();
    const normalizedRel = sep === '\\' ? cleanRel.replace(/\//g, '\\') : cleanRel;
    const fullHostPath = (cwd.endsWith('/') || cwd.endsWith('\\'))
      ? `${cwd}${normalizedRel}`
      : `${cwd}${sep}${normalizedRel}`;
    const sIdx = Math.max(cleanRel.lastIndexOf('/'), cleanRel.lastIndexOf('\\'));
    const baseName = sIdx >= 0 ? cleanRel.substring(sIdx + 1) : cleanRel;

    // HTML / SVG -> open in native ArkWeb preview!
    if (/\.(html?|shtml|svg)$/i.test(baseName)) {
      await this.openHostHtmlInWebPreview(fullHostPath, baseName, this.selectedThreadId);
      return;
    }
    // Image -> open in full-screen swipeable Lightbox!
    if (/\.(png|jpe?g|webp|gif|bmp|avif|heic)$/i.test(baseName)) {
      const imgUrl = await this.resolveAssetImageUrl('markdown', fullHostPath, '', baseName, '', this.selectedThreadId, false);
      if (imgUrl.length > 0) {
        this.openThreadImageGallery(imgUrl, baseName);
      } else {
        this.showToast(I18n.text('无法加载图片文件', 'Could not load image'), true);
      }
      return;
    }

    const seq = ++this.folderBrowserSeq;
    this.folderBrowserVisible = true;
    this.folderBrowserRootPath = cwd;
    this.folderBrowserPreviewFile = cleanRel;
    this.folderBrowserPreviewContent = '';
    this.folderBrowserPreviewTruncated = false;
    this.folderBrowserPreviewLoading = true;
    this.folderBrowserError = '';

    if (this.rpcClient === null || !this.rpcClient.isConnected()) {
      this.folderBrowserPreviewLoading = false;
      this.folderBrowserError = I18n.text('主机未连接，无法读取文件', 'Host offline — cannot read file');
      return;
    }

    try {
      const payload: Record<string, Object> = {};
      payload['cwd'] = cwd;
      payload['relativePath'] = cleanRel;
      const res = await this.rpcClient.callRpc('projects.readFile', payload, 12000);
      if (seq !== this.folderBrowserSeq) {
        return;
      }
      if (res !== null && typeof res === 'object') {
        const obj = res as Record<string, Object>;
        this.folderBrowserPreviewContent = typeof obj['contents'] === 'string'
          ? (obj['contents'] as string)
          : (typeof obj['content'] === 'string' ? (obj['content'] as string) : '');
        this.folderBrowserPreviewTruncated = obj['truncated'] === true;
      }
    } catch (err) {
      if (seq !== this.folderBrowserSeq) {
        return;
      }
      const msg = err instanceof Error ? err.message : String(err);
      this.folderBrowserError = msg;
    } finally {
      if (seq === this.folderBrowserSeq) {
        this.folderBrowserPreviewLoading = false;
      }
    }
  }

  private rewriteLocalhostToActiveHost(url: string): string {
    const m = /^(https?:\/\/)(localhost|127\.0\.0\.1|0\.0\.0\.0)(:\d+)?(\/.*)?$/i.exec(url.trim());
    if (m === null) {
      return url.trim();
    }
    const env = this.activeEnvironment();
    const base = env !== null ? env.hostUrl : '';
    const hostMatch = /^https?:\/\/([^/:]+)/i.exec(base);
    if (hostMatch === null || hostMatch[1].length === 0) {
      return url.trim();
    }
    return `${m[1]}${hostMatch[1]}${m[3] ?? ''}${m[4] ?? ''}`;
  }

  private async mintHostWorkspaceAssetUrl(hostPath: string, threadId: string): Promise<string> {
    if (this.rpcClient === null || !this.rpcClient.isConnected()) {
      return '';
    }
    const tid = threadId.length > 0 ? threadId : this.selectedThreadId;
    const base = this.rpcClient.getBaseUrl();
    const tryCreate = async (tag: string, hostOnly: boolean): Promise<string> => {
      const resource: Record<string, Object> = {};
      resource['_tag'] = tag;
      resource['threadId'] = tid;
      resource['path'] = hostPath;
      if (hostOnly) {
        resource['hostOnly'] = true;
      }
      const payload: Record<string, Object> = {};
      payload['resource'] = resource;
      const res = await this.rpcClient!.callRpc('assets.createUrl', payload, 12000);
      if (res !== null && typeof res === 'object') {
        const obj = res as Record<string, Object>;
        const rel = this.str(obj, 'relativeUrl') || this.str(obj, 'url');
        if (rel.length > 0) {
          if (rel.startsWith('http://') || rel.startsWith('https://')) {
            return rel;
          }
          return rel.startsWith('/') ? `${base}${rel}` : `${base}/${rel}`;
        }
      }
      return '';
    };

    try {
      const u1 = await tryCreate('workspace-file', false);
      if (u1.length > 0) {
        return u1;
      }
    } catch (_e) {}
    try {
      const u2 = await tryCreate('media-file', false);
      if (u2.length > 0) {
        return u2;
      }
    } catch (_e) {}
    try {
      const u3 = await tryCreate('media-file', true);
      if (u3.length > 0) {
        return u3;
      }
    } catch (_e) {}
    return '';
  }

  private async openHostHtmlInWebPreview(hostPath: string, title: string, threadId: string): Promise<void> {
    const seq = ++this.webPreviewSeq;
    const slash = hostPath.lastIndexOf('/');
    const baseName = slash >= 0 ? hostPath.substring(slash + 1) : hostPath;
    this.webPreviewVisible = true;
    this.webPreviewLoading = true;
    this.webPreviewError = '';
    this.webPreviewUrl = '';
    this.webPreviewTitle = title.length > 0 ? title : baseName;
    this.webPreviewSubtitle = baseName;

    if (this.rpcClient === null || !this.rpcClient.isConnected()) {
      this.webPreviewLoading = false;
      this.webPreviewError = I18n.text('主机未连接，无法拉取网页文件', 'Host offline — cannot load HTML file');
      return;
    }

    try {
      const signedUrl = await this.mintHostWorkspaceAssetUrl(hostPath, threadId);
      if (seq !== this.webPreviewSeq) {
        return;
      }
      if (signedUrl.length === 0) {
        this.webPreviewLoading = false;
        this.webPreviewError = I18n.text(`无法从主机获取该文件：${hostPath}`, `Could not mint asset URL for ${hostPath}`);
        return;
      }

      // Download HTML bytes to local app cache asynchronously so ArkWeb runs inline JS/CSS cleanly without blocking UI!
      const bytes = await this.rpcClient.downloadBinaryFromUrl(signedUrl);
      if (seq !== this.webPreviewSeq) {
        return;
      }
      if (bytes !== null && bytes.byteLength > 0 && this.uiContext !== null) {
        const dir = `${this.uiContext.cacheDir}/web_preview`;
        await this.ensureCacheDirAsync(dir, 15);
        let hash = 0;
        for (let i = 0; i < hostPath.length; i++) {
          hash = ((hash << 5) - hash + hostPath.charCodeAt(i)) | 0;
        }
        const safeExt = /\.svg$/i.test(baseName) ? 'svg' : 'html';
        const localFile = `${dir}/page_${Math.abs(hash)}.${safeExt}`;
        const f = await fileIo.open(localFile, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
        try {
          await fileIo.write(f.fd, bytes);
        } finally {
          await fileIo.close(f);
        }
        this.webPreviewUrl = `file://${localFile}`;
        this.webPreviewLoading = false;
        this.addDiagnostic('info', 'web', `Opened host HTML preview (${bytes.byteLength} bytes): ${baseName}`);
        return;
      }

      // Fallback: try opening signed URL directly
      this.webPreviewUrl = signedUrl;
      this.webPreviewLoading = false;
    } catch (err) {
      if (seq !== this.webPreviewSeq) {
        return;
      }
      this.webPreviewLoading = false;
      this.webPreviewError = err instanceof Error ? err.message : String(err);
    }
  }

  /**
   * Unified Smart Link Router for Markdown links in conversations:
   * - `t3-thread://...` -> jumps directly to target thread
   * - `http://localhost:...` / `127.0.0.1` -> rewrites to connected Mac LAN IP & opens in-app ArkWeb preview
   * - Host `.html` / `.htm` / `.svg` (via `file://`, bare `/Users/...`, or relative path) -> downloads & renders natively in-app ArkWeb!
   * - Host images -> opens full-screen swipeable ImageLightbox
   * - Host source/text files -> opens in Inspector Files pane
   * - External `http(s)://` -> opens cleanly in system browser (or in-app preview for LAN URLs)
   */
  async openMarkdownLink(rawUrl: string, label: string = '', threadId: string = ''): Promise<void> {
    const clean = rawUrl.trim();
    if (clean.length === 0) {
      return;
    }

    // 1. T3 internal thread links: t3-thread://v2/<envId>/<threadId>, conversation://<id>, /threads/<id>
    const linkedTid = this.extractLinkedThreadId(clean);
    if (linkedTid.length > 0) {
      this.openSubagentThread(linkedTid, label);
      return;
    }

    // 2. HTTP / HTTPS links
    if (/^https?:\/\//i.test(clean)) {
      const isLoopback = /^https?:\/\/(localhost|127\.0\.0\.1|0\.0\.0\.0)(:\d+)?(\/|$)/i.test(clean);
      const targetUrl = isLoopback ? this.rewriteLocalhostToActiveHost(clean) : clean;
      const isLan = isLoopback || /^https?:\/\/(192\.168\.|10\.|172\.(1[6-9]|2\d|3[01])\.|[^/]+\.local)/i.test(targetUrl);
      if (isLan && !/\.hap(\?|$)/i.test(targetUrl)) {
        this.webPreviewSeq++;
        this.webPreviewVisible = true;
        this.webPreviewLoading = false;
        this.webPreviewError = '';
        this.webPreviewTitle = label.length > 0 ? label : targetUrl;
        this.webPreviewSubtitle = targetUrl;
        this.webPreviewUrl = targetUrl;
      } else {
        this.openExternalUrl(targetUrl);
      }
      return;
    }

    // 3. Host file paths (`file:///...`, bare `/abs/path`, `C:\...`, UNC `\\server\share`, or relative workspace path)
    let hostPath = clean;
    if (hostPath.startsWith('file://')) {
      hostPath = hostPath.substring(7);
      try {
        hostPath = decodeURIComponent(hostPath);
      } catch (_e) {}
      // Strip leading slash from RFC 8089 Windows file URIs like `file:///C:/Users/foo.ts` -> `C:/Users/foo.ts`
      if (/^\/[A-Za-z]:[\\/]/.test(hostPath)) {
        hostPath = hostPath.substring(1);
      }
    }
    const hashIdx = hostPath.indexOf('#');
    if (hashIdx >= 0) {
      hostPath = hostPath.substring(0, hashIdx);
    }
    // Strip trailing `:line` or `:line:col` suffix (e.g. `/abs/path/http.ts:42` or `C:\proj\a.ts:10:2`)
    hostPath = hostPath.replace(/:\d+(?::\d+)?$/, '');

    const tid = threadId.length > 0 ? threadId : this.selectedThreadId;
    let th: ThreadSummary | null = this.activeThread();
    if (tid.length > 0) {
      for (let i = 0; i < this.threads.length; i++) {
        if (this.threads[i].id === tid) {
          th = this.threads[i];
          break;
        }
      }
    }
    const proj = th !== null ? this.findProjectById(th.projectId) : null;
    const root = th !== null && th.worktreePath.length > 0 ? th.worktreePath : (proj?.path ?? '');

    const isAbsPath = hostPath.startsWith('/') || /^[A-Za-z]:[\\/]/.test(hostPath) || hostPath.startsWith('\\\\');
    if (!isAbsPath && root.length > 0) {
      const sep = root.indexOf('\\') >= 0 ? '\\' : this.hostPathSeparator();
      const cleanRoot = (root === '/' || /^[A-Za-z]:[\\/]$/.test(root)) ? root : root.replace(/[\\/]+$/, '');
      const cleanRel = hostPath.replace(/^\.[\\/]/, '');
      const normRel = sep === '\\' ? cleanRel.replace(/\//g, '\\') : cleanRel;
      hostPath = (cleanRoot.endsWith('/') || cleanRoot.endsWith('\\'))
        ? `${cleanRoot}${normRel}`
        : `${cleanRoot}${sep}${normRel}`;
    }

    // 3a. Interactive HTML / SVG webpages -> open directly in full-screen native ArkWeb preview!
    if (/\.(html?|shtml|svg)$/i.test(hostPath)) {
      await this.openHostHtmlInWebPreview(hostPath, label, tid);
      return;
    }

    // 3b. Image files -> open full-screen Gallery Lightbox!
    if (/\.(png|jpe?g|webp|gif|bmp|avif|heic)$/i.test(hostPath)) {
      const imgUrl = await this.resolveAssetImageUrl('markdown', hostPath, '', label, '', tid, false);
      if (imgUrl.length > 0) {
        this.openThreadImageGallery(imgUrl, label || hostPath);
      } else {
        this.showToast(I18n.text('无法加载图片文件', 'Could not load image'), true);
      }
      return;
    }

    // 3c. Host Directories vs Files:
    // Detect directories (trailing `/` or `\`, or basename without file extension like `rhythm-monsters`, `src`, `entry`)
    const hadTrailingSlash = hostPath.endsWith('/') || hostPath.endsWith('\\');
    const trimmedPath = /^[A-Za-z]:[\\/]?$/.test(hostPath)
      ? `${hostPath.substring(0, 2)}\\`
      : (hostPath.replace(/[\\/]+$/, '') || '/');
    const lastSlash = Math.max(trimmedPath.lastIndexOf('/'), trimmedPath.lastIndexOf('\\'));
    const baseName = lastSlash >= 0 ? trimmedPath.substring(lastSlash + 1) : trimmedPath;
    const dotIdx = baseName.lastIndexOf('.');
    const looksLikeFile = !hadTrailingSlash && dotIdx > 0 && dotIdx < baseName.length - 1 && baseName.length - dotIdx <= 10;

    if (!looksLikeFile) {
      // Open native Host Folder Browser directly at this directory!
      await this.openHostFolderBrowser(trimmedPath, '');
      return;
    }

    // Looks like a file -> open directly in native File Reader (works inside OR outside project root!)
    let parentDir = lastSlash > 0 ? trimmedPath.substring(0, lastSlash) : '/';
    if (/^[A-Za-z]:$/.test(parentDir)) {
      parentDir = `${parentDir}\\`;
    }
    await this.openHostFileInBrowser(baseName, parentDir);
    // Also pre-populate its parent folder entries in background so tapping "↑ 目录" is instant
    if (this.folderBrowserEntries.length === 0 && this.rpcClient !== null && this.rpcClient.isConnected()) {
      const listPayload: Record<string, Object> = {};
      listPayload['cwd'] = parentDir;
      this.rpcClient.callRpc('projects.listEntries', listPayload, 8000).then((res: Object | null) => {
        if (res !== null && typeof res === 'object' && this.folderBrowserRootPath === parentDir) {
          const obj = res as Record<string, Object>;
          const rawEntries = obj['entries'];
          if (Array.isArray(rawEntries)) {
            const parsed: HostDirEntry[] = [];
            for (let i = 0; i < (rawEntries as Object[]).length; i++) {
              const ro = (rawEntries as Object[])[i] as Record<string, Object>;
              const rp = this.str(ro, 'path');
              if (rp.length === 0) continue;
              const entry = new HostDirEntry();
              entry.path = rp;
              const si = rp.lastIndexOf('/');
              entry.name = si >= 0 ? rp.substring(si + 1) : rp;
              const k = this.str(ro, 'kind').toLowerCase();
              entry.isDir = k === 'directory' || k === 'dir';
              entry.ignored = ro['ignored'] === true;
              parsed.push(entry);
            }
            parsed.sort((a: HostDirEntry, b: HostDirEntry) => a.isDir !== b.isDir ? (a.isDir ? -1 : 1) : a.name.localeCompare(b.name));
            this.folderBrowserEntries = parsed;
          }
        }
      }).catch((_e: Error) => {});
    }
  }

  cancelApprovalWait(): void {
    if (this.approvalPollTimer !== -1) {
      clearInterval(this.approvalPollTimer);
      this.approvalPollTimer = -1;
    }
    this.awaitingApprovalActive = false;
    this.awaitingApprovalHost = '';
    this.awaitingApprovalUrl = '';
    this.awaitingApprovalCode = '';
  }

  isDeviceLocalFileUri(uri: string): boolean {
    const trimmed = uri.trim();
    return (
      trimmed.startsWith('file://media/') ||
      trimmed.startsWith('file://docs/') ||
      trimmed.startsWith('file:///data/storage/') ||
      trimmed.startsWith('file://com.') ||
      trimmed.startsWith('file://dev.')
    );
  }

  private initPersistentImageCacheIndex(ctx: common.UIAbilityContext): void {
    this.imageDiskDirPath = `${ctx.filesDir}/molly_img_cache`;
    this.imageDiskUriByHash.clear();
    this.imageDiskIndexLoaded = true;
    try {
      const exists = fileIo.accessSync(this.imageDiskDirPath);
      if (!exists) {
        return;
      }
      const files = fileIo.listFileSync(this.imageDiskDirPath);
      for (let i = 0; i < files.length; i++) {
        const fname = files[i];
        if (fname.endsWith('.tmp')) {
          fileIo.unlink(`${this.imageDiskDirPath}/${fname}`).catch((_e: Error) => {});
          continue;
        }
        const dot = fname.lastIndexOf('.');
        const hashKey = dot > 0 ? fname.substring(0, dot) : fname;
        if (hashKey.length >= 8) {
          this.imageDiskUriByHash.set(hashKey, `file://${this.imageDiskDirPath}/${fname}`);
        }
      }
    } catch (_e) {}
  }

  private hashImageKeyHex16(key: string): string {
    let h1 = 2166136261 >>> 0;
    let h2 = 33554467 >>> 0;
    for (let i = 0; i < key.length; i++) {
      const c = key.charCodeAt(i);
      h1 ^= c;
      h1 = Math.imul(h1, 16777619) >>> 0;
      h2 ^= (c + i * 31) & 0xffff;
      h2 = Math.imul(h2, 2246822519) >>> 0;
    }
    const p1 = h1.toString(16).padStart(8, '0');
    const p2 = h2.toString(16).padStart(8, '0');
    return `${p1}${p2}`;
  }

  private normalizeHostImagePath(raw: string): string {
    let p = raw.trim();
    if (p.startsWith('file:///')) {
      const stripped = p.substring(8);
      p = /^[A-Za-z]:[\\/]/.test(stripped) ? stripped : `/${stripped}`;
    } else if (p.startsWith('file://')) {
      p = p.substring(7);
    }
    try {
      if (p.indexOf('%') >= 0) {
        p = decodeURIComponent(p);
      }
    } catch (_e) {}
    return p;
  }

  private computeStableImageCacheHash(
    kind: 'attachment' | 'markdown' | 'tool_image',
    urlOrPath: string,
    attachmentId: string,
    threadId: string,
    toolItemId: string = '',
    toolImageIndex: number = 0
  ): string {
    const raw = urlOrPath.trim();
    const envId = this.activeEnvironmentId || 'default';
    const activeTid = threadId.length > 0 ? threadId : this.selectedThreadId;

    if (kind === 'tool_image' && activeTid.length > 0 && toolItemId.length > 0) {
      return this.hashImageKeyHex16(`timg|${envId}|${activeTid}|${toolItemId}|${Math.max(0, toolImageIndex)}`);
    }
    if (kind === 'attachment' && attachmentId.length > 0) {
      return this.hashImageKeyHex16(`att|${envId}|${attachmentId}`);
    }
    if (raw.startsWith('http://') || raw.startsWith('https://')) {
      // Strip volatile query signature params if pointing at a T3 server asset endpoint
      const qIdx = raw.indexOf('?');
      const stableUrl = (qIdx > 0 && raw.indexOf('/api/assets/') >= 0) ? raw.substring(0, qIdx) : raw;
      return this.hashImageKeyHex16(`url|${stableUrl}`);
    }
    if (raw.startsWith('//')) {
      return this.hashImageKeyHex16(`url|https:${raw}`);
    }
    if (raw.startsWith('/api/')) {
      const qIdx = raw.indexOf('?');
      const stableApi = qIdx > 0 ? raw.substring(0, qIdx) : raw;
      return this.hashImageKeyHex16(`api|${envId}|${stableApi}`);
    }
    const norm = this.normalizeHostImagePath(raw);
    if (norm.length === 0) {
      return '';
    }
    return this.hashImageKeyHex16(`md|${envId}|${activeTid}|${norm}`);
  }

  /**
   * Synchronous O(1) lookup against the persistent disk image cache (`filesDir/molly_img_cache`).
   * Allows `RemoteImageCard` to render cached images on Frame 0 with ZERO loading spinner,
   * even across cold starts, LAN <-> Relay route switches, and 100% offline mode!
   */
  peekCachedImageUriSync(
    kind: 'attachment' | 'markdown' | 'tool_image',
    urlOrPath: string,
    attachmentId: string,
    threadId: string,
    toolItemId: string = '',
    toolImageIndex: number = 0
  ): string {
    const raw = urlOrPath.trim();
    if (raw.startsWith('data:image/') || this.isDeviceLocalFileUri(raw)) {
      return raw;
    }
    if (!this.imageDiskIndexLoaded && this.uiContext !== null) {
      this.initPersistentImageCacheIndex(this.uiContext);
    }
    const hash = this.computeStableImageCacheHash(kind, raw, attachmentId, threadId, toolItemId, toolImageIndex);
    if (hash.length === 0) {
      return '';
    }
    const hit = this.imageDiskUriByHash.get(hash);
    if (hit !== undefined && hit.length > 0) {
      // LRU promote
      this.imageDiskUriByHash.delete(hash);
      this.imageDiskUriByHash.set(hash, hit);
      return hit;
    }
    return '';
  }

  evictCachedImageByUri(localUri: string): void {
    if (localUri.length === 0) {
      return;
    }
    let matchedHash = '';
    this.imageDiskUriByHash.forEach((uri: string, h: string) => {
      if (uri === localUri) {
        matchedHash = h;
      }
    });
    if (matchedHash.length > 0) {
      this.imageDiskUriByHash.delete(matchedHash);
    }
    if (localUri.startsWith('file://')) {
      const path = localUri.substring(7);
      if (this.imageDiskDirPath.length > 0 && path.startsWith(this.imageDiskDirPath)) {
        fileIo.unlink(path).catch((_e: Error) => {});
      }
    }
  }

  private detectImageExtension(fileNameHint: string, mimeType: string, bytes: ArrayBuffer): string {
    // Check magic bytes first so extension always matches actual payload format
    if (bytes.byteLength >= 12) {
      const u8 = new Uint8Array(bytes, 0, 12);
      if (u8[0] === 0x89 && u8[1] === 0x50 && u8[2] === 0x4E && u8[3] === 0x47) return 'png';
      if (u8[0] === 0xFF && u8[1] === 0xD8 && u8[2] === 0xFF) return 'jpg';
      if (u8[0] === 0x47 && u8[1] === 0x49 && u8[2] === 0x46) return 'gif';
      if (u8[0] === 0x52 && u8[1] === 0x49 && u8[2] === 0x46 && u8[3] === 0x46 &&
        u8[8] === 0x57 && u8[9] === 0x45 && u8[10] === 0x42 && u8[11] === 0x50) return 'webp';
      if (u8[0] === 0x42 && u8[1] === 0x4D) return 'bmp';
    }
    const m = mimeType.toLowerCase();
    if (m.indexOf('png') >= 0) return 'png';
    if (m.indexOf('jpeg') >= 0 || m.indexOf('jpg') >= 0) return 'jpg';
    if (m.indexOf('webp') >= 0) return 'webp';
    if (m.indexOf('gif') >= 0) return 'gif';
    const extMatch = /\.(png|jpe?g|webp|gif|bmp)(?:[?#]|$)/i.exec(fileNameHint);
    if (extMatch !== null) {
      const e = extMatch[1].toLowerCase();
      return e === 'jpeg' ? 'jpg' : e;
    }
    return 'png';
  }

  private async downloadExternalBytes(fullUrl: string): Promise<ArrayBuffer | null> {
    if (this.rpcClient !== null) {
      return await this.rpcClient.downloadBinaryFromUrl(fullUrl);
    }
    const client = http.createHttp();
    try {
      const res = await client.request(fullUrl, {
        method: http.RequestMethod.GET,
        header: { 'Accept': 'image/*,*/*;q=0.8' },
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        connectTimeout: 10000,
        readTimeout: 20000
      });
      if (res.responseCode >= 200 && res.responseCode < 300 && res.result instanceof ArrayBuffer) {
        return res.result as ArrayBuffer;
      }
      return null;
    } catch (_e) {
      return null;
    } finally {
      client.destroy();
    }
  }

  private async persistRemoteImageToDisk(
    stableHash: string,
    remoteUrl: string,
    fileNameHint: string,
    mimeType: string
  ): Promise<string> {
    if (stableHash.length === 0 || this.uiContext === null || !/^https?:\/\//i.test(remoteUrl)) {
      return '';
    }
    const existing = this.imageDiskUriByHash.get(stableHash);
    if (existing !== undefined && existing.length > 0) {
      return existing;
    }
    const inflight = this.inFlightImageDownloads.get(stableHash);
    if (inflight !== undefined) {
      return await inflight;
    }
    const task = (async (): Promise<string> => {
      try {
        const bytes = await this.downloadExternalBytes(remoteUrl);
        if (bytes === null || bytes.byteLength === 0) {
          return '';
        }
        const dir = this.imageDiskDirPath.length > 0
          ? this.imageDiskDirPath
          : `${this.uiContext!.filesDir}/molly_img_cache`;
        this.imageDiskDirPath = dir;
        await this.ensureCacheDirAsync(dir, 320);

        const ext = this.detectImageExtension(fileNameHint || remoteUrl, mimeType, bytes);
        const finalPath = `${dir}/${stableHash}.${ext}`;
        const tmpPath = `${finalPath}.tmp`;
        const f = await fileIo.open(tmpPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
        try {
          await fileIo.write(f.fd, bytes);
        } finally {
          await fileIo.close(f);
        }
        await fileIo.rename(tmpPath, finalPath);
        const uri = `file://${finalPath}`;

        // Bounded persistent LRU (max 300 images)
        this.imageDiskUriByHash.delete(stableHash);
        this.imageDiskUriByHash.set(stableHash, uri);
        while (this.imageDiskUriByHash.size > 300) {
          const oldestHash = this.imageDiskUriByHash.keys().next().value as string | undefined;
          if (oldestHash === undefined) {
            break;
          }
          const oldestUri = this.imageDiskUriByHash.get(oldestHash) ?? '';
          this.imageDiskUriByHash.delete(oldestHash);
          if (oldestUri.startsWith('file://')) {
            fileIo.unlink(oldestUri.substring(7)).catch((_e: Error) => {});
          }
        }
        return uri;
      } catch (err) {
        this.addDiagnostic('warn', 'assets', `Persistent image cache write failed: ${String(err)}`);
        return '';
      } finally {
        this.inFlightImageDownloads.delete(stableHash);
      }
    })();
    this.inFlightImageDownloads.set(stableHash, task);
    return await task;
  }

  /**
   * Resolve a T3 Server attachment, tool output image, or host markdown image path
   * into a persistent local `file://` URI (single-download write-through to `filesDir/molly_img_cache`),
   * falling back cleanly to the signed HTTP URL if disk persistence is unavailable.
   */
  async resolveAssetImageUrl(
    kind: 'attachment' | 'markdown' | 'tool_image',
    urlOrPath: string,
    attachmentId: string,
    fileName: string,
    mimeType: string,
    threadId: string,
    forceRefresh: boolean = false,
    toolItemId: string = '',
    toolImageIndex: number = 0
  ): Promise<string> {
    const raw = urlOrPath.trim();
    if (raw.startsWith('data:image/') || this.isDeviceLocalFileUri(raw)) {
      return raw;
    }

    const stableHash = this.computeStableImageCacheHash(kind, raw, attachmentId, threadId, toolItemId, toolImageIndex);

    // 1) Persistent disk cache check FIRST — works across cold starts, route switches, AND 100% offline!
    if (!forceRefresh && stableHash.length > 0) {
      const diskHit = this.peekCachedImageUriSync(kind, raw, attachmentId, threadId, toolItemId, toolImageIndex);
      if (diskHit.length > 0) {
        return diskHit;
      }
    } else if (forceRefresh && stableHash.length > 0) {
      const stale = this.imageDiskUriByHash.get(stableHash);
      if (stale !== undefined) {
        this.evictCachedImageByUri(stale);
      }
    }

    // 2) Direct external HTTP(S) URLs: persist once to disk, fall back to raw URL if blocked
    if (raw.startsWith('http://') || raw.startsWith('https://') || raw.startsWith('//')) {
      const targetUrl = raw.startsWith('//') ? `https:${raw}` : raw;
      const saved = await this.persistRemoteImageToDisk(stableHash, targetUrl, fileName || targetUrl, mimeType);
      return saved.length > 0 ? saved : targetUrl;
    }

    if (this.rpcClient === null || !this.rpcClient.isConnected()) {
      return '';
    }
    const base = this.rpcClient.getBaseUrl();
    if (base.length === 0) {
      return '';
    }
    // Relative server API URL already minted (e.g. /api/assets/... or /api/attachments/...)
    if (raw.startsWith('/api/')) {
      const fullApi = `${base}${raw}`;
      const saved = await this.persistRemoteImageToDisk(stableHash, fullApi, fileName || raw, mimeType);
      return saved.length > 0 ? saved : fullApi;
    }

    const normalizedPath = this.normalizeHostImagePath(raw);
    const activeTid = threadId.length > 0 ? threadId : this.selectedThreadId;
    const activeTh = this.activeThread();
    const activeCwd = activeTh !== null
      ? (activeTh.worktreePath.length > 0 ? activeTh.worktreePath : this.resolveProjectPath(activeTh.projectId))
      : '';

    const resource: Record<string, Object> = {};
    if (kind === 'tool_image' && activeTid.length > 0 && toolItemId.length > 0) {
      resource['_tag'] = 'tool-output-image';
      resource['threadId'] = activeTid;
      resource['itemId'] = toolItemId;
      resource['index'] = Math.max(0, toolImageIndex);
    } else if (kind === 'attachment' && attachmentId.length > 0) {
      resource['_tag'] = 'attachment';
      resource['attachmentId'] = attachmentId;
      resource['disposition'] = 'inline';
      if (fileName.length > 0) {
        resource['fileName'] = fileName;
      }
      if (mimeType.length > 0) {
        resource['mimeType'] = mimeType;
      }
    } else if (normalizedPath.length > 0) {
      const isAbsoluteHostPath =
        normalizedPath.startsWith('/') ||
        normalizedPath.startsWith('~/') ||
        /^[A-Za-z]:[\\/]/.test(normalizedPath);
      let finalPath = normalizedPath;
      let isRelative = false;
      if (!isAbsoluteHostPath && activeCwd.length > 0) {
        const cleanRoot = activeCwd.endsWith('/') ? activeCwd.substring(0, activeCwd.length - 1) : activeCwd;
        const cleanRel = normalizedPath.replace(/^\.\//, '');
        finalPath = `${cleanRoot}/${cleanRel}`;
        isRelative = true;
      }
      if (activeTid.length > 0) {
        resource['_tag'] = 'media-file';
        resource['threadId'] = activeTid;
        resource['path'] = finalPath;
        if (isRelative) {
          resource['hostOnly'] = true;
        }
      } else if (activeCwd.length > 0) {
        resource['_tag'] = 'draft-workspace-file';
        resource['cwd'] = activeCwd;
        resource['path'] = finalPath;
      } else {
        return '';
      }
    } else {
      return '';
    }

    const cacheKey = `${base}|${JSON.stringify(resource)}`;
    let signedUrl = '';
    if (!forceRefresh) {
      const hit = this.assetUrlCache.get(cacheKey);
      if (hit !== undefined && hit.expiresAt > Date.now() + 60000) {
        signedUrl = hit.url;
      }
    } else {
      this.assetUrlCache.delete(cacheKey);
    }

    if (signedUrl.length === 0) {
      try {
        const payload: Record<string, Object> = {};
        payload['resource'] = resource;
        const resRaw = await this.rpcClient.callRpc('assets.createUrl', payload, 10000);
        if (resRaw !== null && typeof resRaw === 'object') {
          const resObj = resRaw as Record<string, Object>;
          const rel = this.str(resObj, 'relativeUrl');
          if (rel.length > 0) {
            signedUrl = rel.startsWith('http://') || rel.startsWith('https://')
              ? rel
              : `${base}${rel.startsWith('/') ? '' : '/'}${rel}`;
            const expRaw = resObj['expiresAt'];
            const expiresAt = typeof expRaw === 'number' && Number.isFinite(expRaw as number) && (expRaw as number) > Date.now()
              ? (expRaw as number)
              : Date.now() + 15 * 60000;
            if (this.assetUrlCache.size >= 240) {
              const firstKey = this.assetUrlCache.keys().next().value as string | undefined;
              if (firstKey !== undefined) {
                this.assetUrlCache.delete(firstKey);
              }
            }
            this.assetUrlCache.set(cacheKey, { url: signedUrl, expiresAt });
          }
        }
      } catch (err) {
        this.addDiagnostic('warn', 'assets', `assets.createUrl failed (${String(resource['_tag'])}): ${String(err)}`);
      }
    }

    if (signedUrl.length === 0) {
      return '';
    }

    // 3) Single-download write-through to persistent filesDir/molly_img_cache -> return file:// URI
    const persistedUri = await this.persistRemoteImageToDisk(stableHash, signedUrl, fileName || normalizedPath, mimeType);
    return persistedUri.length > 0 ? persistedUri : signedUrl;
  }

  private async ensureCacheDirAsync(dir: string, maxFiles: number): Promise<void> {
    try {
      const exists = await fileIo.access(dir);
      if (!exists) {
        await fileIo.mkdir(dir);
        return;
      }
    } catch (_e) {
      try {
        await fileIo.mkdir(dir);
      } catch (_e2) {}
      return;
    }
    try {
      const entries = await fileIo.listFile(dir);
      if (entries.length > maxFiles) {
        const toRemove = entries.length - maxFiles;
        for (let i = 0; i < toRemove; i++) {
          fileIo.unlink(`${dir}/${entries[i]}`).catch((_e3: Error) => {});
        }
      }
    } catch (_e) {}
  }

  /**
   * Bulletproof HarmonyOS fallback: downloads remote image bytes via `@kit.NetworkKit`
   * into app `cacheDir/img_cache/` asynchronously and returns a local `file://` URI for ArkUI `<Image>`.
   */
  async downloadImageToLocalCache(remoteUrl: string, fileNameHint: string = ''): Promise<string> {
    if (this.rpcClient === null || this.uiContext === null || !/^https?:\/\//i.test(remoteUrl)) {
      return '';
    }
    const cached = this.localImageCache.get(remoteUrl);
    if (cached !== undefined) {
      try {
        const localPath = cached.startsWith('file://') ? cached.substring(7) : cached;
        if (await fileIo.access(localPath)) {
          // LRU promote
          this.localImageCache.delete(remoteUrl);
          this.localImageCache.set(remoteUrl, cached);
          return cached;
        }
      } catch (_e) {}
      this.localImageCache.delete(remoteUrl);
    }

    const bytes = await this.rpcClient.downloadBinaryFromUrl(remoteUrl);
    if (bytes === null || bytes.byteLength === 0) {
      return '';
    }

    try {
      const dir = `${this.uiContext.cacheDir}/img_cache`;
      await this.ensureCacheDirAsync(dir, 120);
      let hash = 0;
      for (let i = 0; i < remoteUrl.length; i++) {
        hash = ((hash << 5) - hash + remoteUrl.charCodeAt(i)) | 0;
      }
      const extMatch = /\.(png|jpe?g|webp|gif|bmp)$/i.exec(fileNameHint || remoteUrl);
      const ext = extMatch !== null ? extMatch[1].toLowerCase() : 'img';
      const filePath = `${dir}/img_${Math.abs(hash)}_${bytes.byteLength}.${ext}`;
      const f = await fileIo.open(filePath, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
      try {
        await fileIo.write(f.fd, bytes);
      } finally {
        await fileIo.close(f);
      }
      const uri = `file://${filePath}`;
      if (this.localImageCache.size >= 150) {
        const oldest = this.localImageCache.keys().next().value as string | undefined;
        if (oldest !== undefined) {
          this.localImageCache.delete(oldest);
        }
      }
      this.localImageCache.set(remoteUrl, uri);
      return uri;
    } catch (err) {
      this.addDiagnostic('warn', 'assets', `Local image cache write failed: ${String(err)}`);
      return '';
    }
  }

  private async startHostApprovalPolling(
    host: string,
    credential: string,
    label: string,
    method: ConnectionMethod,
    relayEnvironmentId: string,
    extraRoutes: EnvironmentRoute[]
  ): Promise<void> {
    this.cancelApprovalWait();
    const thumbprint = await this.dpopSigner.getThumbprint();
    this.awaitingApprovalCode = DpopSigner.connectDeviceVerificationCode(thumbprint);
    this.awaitingApprovalHost = label || host;
    this.awaitingApprovalUrl = host;
    this.awaitingApprovalActive = true;
    this.showAccountSheet = false;
    this.showConnectionsSheet = false;

    let currentCred = credential;
    let attempts = 0;

    this.approvalPollTimer = setInterval(() => {
      if (!this.awaitingApprovalActive) {
        this.cancelApprovalWait();
        return;
      }
      attempts++;
      if (attempts > 90) {
        this.cancelApprovalWait();
        this.showToast(I18n.text('等待电脑端批准超时，请重试', 'Host approval timed out'), true);
        return;
      }
      const client = this.ensureRpcClient();
      client.exchangePairingToken(host, currentCred, true).then(async (res) => {
        if (!this.awaitingApprovalActive) {
          return;
        }
        if (res.approvalPending === true) {
          // Refresh relay bootstrap credential every 12 polls (~30s) in case the short-lived credential expired
          if (attempts % 12 === 0 && relayEnvironmentId.length > 0 && this.cloudAccount.isSignedIn) {
            const jwt = await this.ensureFreshRelayJwt();
            if (jwt.length > 0) {
              const refreshed = await this.cloudClient.connectRelayEnvironment(
                this.cloudAccount.relayUrl,
                jwt,
                relayEnvironmentId,
                this.dpopSigner
              );
              if (refreshed.ok && refreshed.credential.length > 0) {
                currentCred = refreshed.credential;
              }
            }
          }
          return;
        }
        if (res.accessToken.length > 0) {
          this.cancelApprovalWait();
          await this.finalizeEnvironmentConnection(
            host,
            res.accessToken,
            res.tokenType,
            label,
            method,
            relayEnvironmentId,
            extraRoutes
          );
        }
      }).catch((_e: Error) => {
        // Keep polling while awaiting host click on Allow
      });
    }, 2500);
  }

  private async finalizeEnvironmentConnection(
    host: string,
    accessToken: string,
    tokenType: AuthTokenScheme,
    customLabel: string,
    method: ConnectionMethod,
    relayEnvironmentId: string,
    extraRoutes: EnvironmentRoute[]
  ): Promise<void> {
    const desc = await LanDiscovery.probeHost(host, 1400);
    const resolvedRelayId = relayEnvironmentId.length > 0
      ? relayEnvironmentId
      : (desc !== null ? desc.environmentId : '');
    const resolvedLabel = customLabel.trim().length > 0
      ? customLabel.trim()
      : (desc !== null && desc.label.length > 0 ? desc.label : host.replace(/^https?:\/\//i, ''));

    let env = this.findEnvironmentByRelayId(resolvedRelayId);
    if (env === null) {
      for (let i = 0; i < this.environments.length; i++) {
        if (this.environments[i].hostUrl === host) {
          env = this.environments[i];
          break;
        }
      }
    }

    const isNew = env === null;
    if (env === null) {
      env = new EnvironmentProfile();
      env.id = `env-${Date.now()}`;
    }
    env.relayEnvironmentId = resolvedRelayId;
    env.label = resolvedLabel;
    env.hostUrl = host;
    env.accessToken = accessToken;
    env.tokenType = tokenType;
    env.connectionMethod = method;
    env.enabled = true;
    env.status = 'connecting';
    if (desc !== null) {
      env.serverVersion = desc.serverVersion;
      env.osName = desc.osName;
      env.machineKind = desc.machineKind;
    }

    const routeKind: RouteKind = method === 'relay' ? 'relay'
      : method === 'tailscale' ? 'tailscale' : 'lan';
    const routeSrc: RouteSource = method === 'relay' ? 'relay' : 'paired';
    this.upsertRoute(env, host, routeKind, routeSrc, true, desc !== null ? desc.latencyMs : 0);
    for (let i = 0; i < extraRoutes.length; i++) {
      this.upsertRoute(
        env,
        extraRoutes[i].url,
        extraRoutes[i].kind,
        extraRoutes[i].source,
        false,
        extraRoutes[i].latencyMs
      );
    }

    if (isNew) {
      const updated = this.environments.slice();
      updated.push(env);
      this.environments = updated;
    }
    this.activeEnvironmentId = env.id;
    this.settingsStore.saveEnvironments(this.environments, this.activeEnvironmentId);
    await this.connectToEnvironment(env);
    this.showConnectionsSheet = false;
    this.showAccountSheet = false;
    this.showToast(I18n.text(`已自动连接 ${env.label}`, `Connected to ${env.label}`));
  }

  // --- Pairing, Multi-Route & Connection Management ---

  async pairAndAddEnvironment(
    hostOrUrl: string,
    pairingCode: string,
    customLabel: string,
    method: ConnectionMethod,
    relayEnvironmentId: string = '',
    useDpop: boolean = false,
    extraRoutes: EnvironmentRoute[] = []
  ): Promise<boolean> {
    if (!this.privacyAccepted) {
      return false;
    }
    this.isPairingBusy = true;
    this.pairingError = '';
    try {
      const parsed = PairingParser.parsePairingUrl(hostOrUrl);
      const host = parsed.host.length > 0 ? parsed.host : PairingParser.normalizeHostUrl(hostOrUrl);
      const code = pairingCode.trim().length > 0 ? pairingCode.trim() : parsed.code;
      if (host.length === 0) {
        this.pairingError = I18n.text('请输入有效的服务器地址或配对链接', 'Enter a valid server URL or pairing link');
        return false;
      }

      const client = this.ensureRpcClient();
      let accessToken = code;
      let tokenType: AuthTokenScheme = useDpop ? 'DPoP' : 'Bearer';
      if (code.length > 0) {
        const exchanged = await client.exchangePairingToken(host, code, useDpop);
        if (exchanged.approvalPending === true) {
          await this.startHostApprovalPolling(
            host,
            code,
            customLabel || host.replace(/^https?:\/\//i, ''),
            method,
            relayEnvironmentId,
            extraRoutes
          );
          return true;
        }
        accessToken = exchanged.accessToken;
        tokenType = exchanged.tokenType;
      } else {
        const ok = await client.verifySession(host, '', 'Bearer');
        if (!ok) {
          const desc = await LanDiscovery.probeHost(host, 1800);
          if (desc !== null) {
            this.pairingError = I18n.text(
              `已连通 ${desc.label}，请登录 T3 账号自动触发电脑端「允许」弹窗，或粘贴一次性配对码`,
              `Reached ${desc.label} — sign in to T3 Account for 1-tap host approval, or paste a pairing code`
            );
          } else {
            this.pairingError = I18n.text(
              `无法连接 ${host}，请检查局域网地址与端口`,
              `Cannot reach ${host}. Check LAN IP and port.`
            );
          }
          return false;
        }
      }

      await this.finalizeEnvironmentConnection(
        host,
        accessToken,
        tokenType,
        customLabel,
        method,
        relayEnvironmentId,
        extraRoutes
      );
      return true;
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      this.pairingError = msg;
      this.addDiagnostic('error', 'pairing', `Pair failed: ${msg}`);
      return false;
    } finally {
      this.isPairingBusy = false;
    }
  }

  private upsertRoute(
    env: EnvironmentProfile,
    rawUrl: string,
    kind: RouteKind,
    source: RouteSource,
    markInUse: boolean,
    latencyMs: number = 0
  ): void {
    const norm = PairingParser.normalizeHostUrl(rawUrl);
    if (norm.length === 0) {
      return;
    }
    const list = env.routes.slice();
    let existingIdx = -1;
    for (let i = 0; i < list.length; i++) {
      if (markInUse) {
        list[i].inUse = false;
      }
      if (PairingParser.normalizeHostUrl(list[i].url) === norm) {
        existingIdx = i;
      }
    }
    if (existingIdx >= 0) {
      list[existingIdx].url = norm;
      if (markInUse) {
        list[existingIdx].inUse = true;
      }
      if (latencyMs > 0) {
        list[existingIdx].latencyMs = latencyMs;
        list[existingIdx].probeState = 'reachable';
        list[existingIdx].lastProbedAt = Date.now();
      }
    } else {
      const r = new EnvironmentRoute();
      r.url = norm;
      r.kind = kind;
      r.source = source;
      r.inUse = markInUse;
      r.latencyMs = latencyMs;
      r.probeState = latencyMs > 0 ? 'reachable' : 'unknown';
      r.lastProbedAt = latencyMs > 0 ? Date.now() : 0;
      list.push(r);
    }
    env.routes = list;
  }

  private isRelayUrl(url: string): boolean {
    const lower = url.toLowerCase();
    return (
      lower.indexOf('.t3.codes') >= 0 ||
      lower.indexOf('t3connect') >= 0 ||
      lower.indexOf('relay.') >= 0 ||
      lower.indexOf('connect.t3') >= 0
    );
  }

  /**
   * Strict route preference order:
   * 3 = Local LAN (192.168.x.x / 10.x.x.x / 172.16-31.x.x / .local) — ALWAYS PREFERRED FIRST!
   * 2 = Tailscale / Mesh direct
   * 1 = Custom / SSH direct
   * 0 = T3 Connect Relay — STRICT FALLBACK ONLY!
   */
  private routePriority(kind: RouteKind, url: string): number {
    if (kind === 'relay' || this.isRelayUrl(url)) {
      return 0;
    }
    if (kind === 'lan') {
      return 3;
    }
    if (kind === 'tailscale') {
      return 2;
    }
    return 1;
  }

  /**
   * Probe ALL routes of an environment in parallel (`GET /.well-known/t3/environment`),
   * update each route's `probeState` (`reachable` / `unreachable`) and `latencyMs`,
   * auto-failover if current route is dead, AND auto-promote from T3 Connect relay back to Local LAN whenever local is reachable!
   */
  async probeAllRoutesForEnvironment(
    envId: string,
    autoSwitchIfCurrentDead: boolean = false,
    promoteToLocalIfOnRelay: boolean = true
  ): Promise<void> {
    const env = this.findEnvironment(envId);
    if (env === null || env.routes.length === 0) {
      return;
    }
    this.isProbingRoutes = true;
    try {
      const routesCopy = env.routes.slice();
      for (let i = 0; i < routesCopy.length; i++) {
        routesCopy[i].probeState = 'probing';
      }
      env.routes = routesCopy.slice();

      const probeResults = await Promise.all(
        routesCopy.map((r: EnvironmentRoute) => LanDiscovery.probeHost(r.url, 1400))
      );

      let bestReachable: EnvironmentRoute | null = null;
      let activeRoute: EnvironmentRoute | null = null;
      let activeRouteReachable = false;
      const now = Date.now();
      const activeNorm = PairingParser.normalizeHostUrl(env.hostUrl);

      for (let i = 0; i < routesCopy.length; i++) {
        const r = routesCopy[i];
        const hit = probeResults[i];
        r.lastProbedAt = now;
        const isCurrent = r.inUse || PairingParser.normalizeHostUrl(r.url) === activeNorm;
        if (isCurrent) {
          activeRoute = r;
        }
        if (hit !== null) {
          r.probeState = 'reachable';
          r.latencyMs = hit.latencyMs;
          if (isCurrent) {
            activeRouteReachable = true;
          }
          if (bestReachable === null) {
            bestReachable = r;
          } else {
            const rPrio = this.routePriority(r.kind, r.url);
            const bestPrio = this.routePriority(bestReachable.kind, bestReachable.url);
            if (rPrio > bestPrio || (rPrio === bestPrio && r.latencyMs < bestReachable.latencyMs)) {
              bestReachable = r;
            }
          }
        } else {
          r.probeState = 'unreachable';
          r.latencyMs = 0;
        }
      }

      // Sort routes cleanly: Reachable local LAN first -> Tailscale -> Relay (with active marked clearly) -> Unreachable
      routesCopy.sort((a: EnvironmentRoute, b: EnvironmentRoute): number => {
        const aOk = a.probeState === 'reachable' ? 1 : 0;
        const bOk = b.probeState === 'reachable' ? 1 : 0;
        if (aOk !== bOk) {
          return bOk - aOk;
        }
        const aPrio = this.routePriority(a.kind, a.url);
        const bPrio = this.routePriority(b.kind, b.url);
        if (aPrio !== bPrio) {
          return bPrio - aPrio;
        }
        if (a.inUse !== b.inUse) {
          return a.inUse ? -1 : 1;
        }
        if (aOk === 1 && bOk === 1) {
          return a.latencyMs - b.latencyMs;
        }
        return 0;
      });

      env.routes = routesCopy.slice();
      this.addDiagnostic(
        'info',
        'route',
        `Probed ${routesCopy.length} route(s) for ${env.label}: best=${bestReachable !== null ? `${bestReachable.url} (${bestReachable.latencyMs}ms)` : 'none'}`
      );

      if (bestReachable !== null && env.enabled) {
        const bestNorm = PairingParser.normalizeHostUrl(bestReachable.url);
        const currentPrio = activeRoute !== null
          ? this.routePriority(activeRoute.kind, activeRoute.url)
          : this.routePriority(env.connectionMethod === 'relay' ? 'relay' : 'lan', env.hostUrl);
        const bestPrio = this.routePriority(bestReachable.kind, bestReachable.url);
        const pinnedRelay = this.userPinnedRelayUrl.length > 0 && this.userPinnedRelayUrl === activeNorm;

        if (autoSwitchIfCurrentDead && !activeRouteReachable && bestNorm !== activeNorm) {
          this.addDiagnostic('info', 'route', `Auto-failing over to reachable route ${bestReachable.url}`);
          await this.switchEnvironmentRoute(env.id, bestReachable.url, true, false);
        } else if (
          promoteToLocalIfOnRelay &&
          !pinnedRelay &&
          currentPrio === 0 &&
          bestPrio > 0 &&
          bestNorm !== activeNorm
        ) {
          // Strict Local-First Policy: automatically upgrade from T3 Connect relay back to reachable Local LAN!
          this.addDiagnostic('info', 'route', `Local route ${bestReachable.url} (${bestReachable.latencyMs}ms) reachable — upgrading from T3 Connect`);
          await this.switchEnvironmentRoute(env.id, bestReachable.url, true, false);
          this.showToast(
            I18n.text(
              `已自动切回本地直连 (${bestReachable.latencyMs}ms)`,
              `Upgraded to local LAN (${bestReachable.latencyMs}ms)`
            )
          );
        }
      }
    } finally {
      this.isProbingRoutes = false;
    }
  }

  async addEnvironmentRoute(envId: string, rawUrl: string, kind: RouteKind = 'lan'): Promise<boolean> {
    const env = this.findEnvironment(envId);
    if (env === null) {
      return false;
    }
    const norm = PairingParser.normalizeHostUrl(rawUrl);
    if (norm.length === 0) {
      this.showToast(I18n.text('请输入有效的路由地址', 'Enter a valid route URL'), true);
      return false;
    }
    const probe = await LanDiscovery.probeHost(norm, 1500);
    this.upsertRoute(env, norm, kind, 'manual', false, probe !== null ? probe.latencyMs : 0);
    // Mark probeState explicitly if unreachable
    const updated = env.routes.slice();
    for (let i = 0; i < updated.length; i++) {
      if (PairingParser.normalizeHostUrl(updated[i].url) === norm) {
        updated[i].probeState = probe !== null ? 'reachable' : 'unreachable';
        updated[i].lastProbedAt = Date.now();
      }
    }
    env.routes = updated;
    this.settingsStore.saveEnvironments(this.environments, this.activeEnvironmentId);
    this.showToast(
      probe !== null
        ? I18n.text(`已添加可达路由 ${norm} (${probe.latencyMs}ms)`, `Added reachable route ${norm} (${probe.latencyMs}ms)`)
        : I18n.text(`已添加路由 ${norm}（当前不可达）`, `Added route ${norm} (currently unreachable)`)
    );
    return true;
  }

  async switchEnvironmentRoute(
    envId: string,
    routeUrl: string,
    silent: boolean = false,
    userInitiated: boolean = true
  ): Promise<void> {
    const env = this.findEnvironment(envId);
    if (env === null) {
      return;
    }
    const norm = PairingParser.normalizeHostUrl(routeUrl);
    if (norm.length === 0) {
      return;
    }
    // Only pin a relay route if the user explicitly clicked it; switching to local clears any relay pin
    if (userInitiated && this.isRelayUrl(norm)) {
      this.userPinnedRelayUrl = norm;
    } else if (!this.isRelayUrl(norm)) {
      this.userPinnedRelayUrl = '';
    }
    this.switchingRouteUrl = norm;
    try {
      // Quick probe before switching so we show immediate feedback if dead
      const probe = await LanDiscovery.probeHost(norm, 1600);
      const nextRoutes = env.routes.slice();
      for (let i = 0; i < nextRoutes.length; i++) {
        const r = nextRoutes[i];
        const match = PairingParser.normalizeHostUrl(r.url) === norm;
        r.inUse = match;
        if (match) {
          r.probeState = probe !== null ? 'reachable' : 'unreachable';
          r.latencyMs = probe !== null ? probe.latencyMs : 0;
          r.lastProbedAt = Date.now();
          env.connectionMethod = r.kind === 'relay' ? 'relay'
            : r.kind === 'tailscale' ? 'tailscale' : 'lan';
        }
      }
      env.hostUrl = norm;
      env.enabled = true;
      env.routes = nextRoutes; // Reassign array to guarantee ArkUI V2 ForEach re-render!
      this.activeEnvironmentId = env.id;
      this.settingsStore.saveEnvironments(this.environments, this.activeEnvironmentId);

      // IMPORTANT: pass forceRouteUrl=norm so connectToEnvironment does NOT override user's chosen route!
      await this.connectToEnvironment(env, norm);
      if (!silent) {
        if (probe !== null) {
          this.showToast(I18n.text(`已切换至 ${norm} (${probe.latencyMs}ms)`, `Switched to ${norm} (${probe.latencyMs}ms)`));
        } else {
          this.showToast(I18n.text(`已切换路由 ${norm}（正在尝试连接…）`, `Switched to ${norm} (connecting…)`));
        }
      }
    } finally {
      this.switchingRouteUrl = '';
    }
  }

  removeEnvironmentRoute(envId: string, routeUrl: string): void {
    const env = this.findEnvironment(envId);
    if (env === null || env.routes.length <= 1) {
      return;
    }
    const norm = PairingParser.normalizeHostUrl(routeUrl);
    const next: EnvironmentRoute[] = [];
    for (let i = 0; i < env.routes.length; i++) {
      if (PairingParser.normalizeHostUrl(env.routes[i].url) !== norm) {
        next.push(env.routes[i]);
      }
    }
    env.routes = next;
    this.settingsStore.saveEnvironments(this.environments, this.activeEnvironmentId);
  }

  toggleEnvironmentEnabled(envId: string, enabled: boolean): void {
    const env = this.findEnvironment(envId);
    if (env === null) {
      return;
    }
    env.enabled = enabled;
    if (!enabled) {
      if (this.activeEnvironmentId === env.id && this.rpcClient !== null) {
        this.rpcClient.disconnect();
      }
      env.status = 'offline';
      env.statusMessage = I18n.text('已关闭', 'Off');
    } else {
      this.switchEnvironment(env.id);
    }
    this.settingsStore.saveEnvironments(this.environments, this.activeEnvironmentId);
  }

  setEnvironmentPrRouting(envId: string, mode: PrRoutingMode): void {
    const env = this.findEnvironment(envId);
    if (env === null) {
      return;
    }
    env.prRouting = mode;
    this.settingsStore.saveEnvironments(this.environments, this.activeEnvironmentId);
  }

  private resetWorkspaceRuntimeState(): void {
    this.envEpoch++;
    this.connectionEpoch++;
    this.archivedFetchSeq++;
    this.dismissInAppNotification();
    this.composerAttachmentMenuOpen = false;
    this.collapsedProjectGroups.clear();
    if (this.lanPrefetchTimer !== -1) {
      clearTimeout(this.lanPrefetchTimer);
      this.lanPrefetchTimer = -1;
    }
    this.shellStreamId = '';
    this.threadStreamId = '';
    this.terminalStreamId = '';
    this.localServersStreamId = '';
    this.projectClonesStreamId = '';
    this.projectCloneOptimisticAt.clear();
    this.terminalThreadId = '';
    this.terminalRawBuffer = '';
    this.terminalStatus = 'idle';
    this.terminalError = '';
    this.terminalCwd = '';
    this.terminals = [];
    this.previews = [];
    this.previewActiveUrl = '';
    this.diffSourceTitle = '';
    this.diffError = '';
    this.isLoadingDiffs = false;
    this.projects = [];
    this.projectClones = [];
    this.projectCloneRevision++;
    this.threads = [];
    this.archivedThreads = [];
    this.isLoadingArchivedThreads = false;
    this.archivedThreadsLoaded = false;
    this.archivedThreadsError = '';
    this.archivedProjectNamesById.clear();
    this.projectsById.clear();
    this.threadsById.clear();
    this.allThreadsById.clear();
    this.subagentsByParentId.clear();
    this.currentThreadSubagents = [];
    this.threadNavStack = [];
    this.activeSubagentParentId = '';
    this.activeSubagentParentTitle = '';
    this.showSubagentsSheet = false;
    this.closeFolderBrowser();
    this.providersById.clear();
    this.modelsByProvAndId.clear();
    this.modelsByIdOnly.clear();
    this.models = [];
    this.selectedThreadId = '';
    this.selectedPrId = '';
    this.selectedIssueId = '';
    this.selectedProjectId = '';
    this.selectedFilePath = '';
    this.selectedFileContent = '';
    this.currentMessages = [];
    this.hiddenTurnCount = 0;
    this.hiddenMessageCount = 0;
    this.totalMessageCount = 0;
    this.hasMoreRemoteHistory = false;
    this.isLoadingRemoteHistory = false;
    this.windowAnchorItemId = '';
    this.windowShowAll = false;
    this.clearTimelineThrottleTimers();
    this.isTimelineScrolling = false;
    this.currentQueue = [];
    this.pendingRequests = [];
    this.backgroundTasks = [];
    this.isStoppingBackgroundTasks = false;
    this.messagesByThread.clear();
    this.pendingOptimisticByThread.clear();
    this.rawProjectionByThread.clear();
    this.threadSequenceById.clear();
    this.threadEventLogIdById.clear();
    this.hasMoreHistoryByThread.clear();
    this.activeRunIdByThread.clear();
    this.revertModalItem = null;
    this.isRevertingCheckpoint = false;
    this.editingRevertedHint = '';
    this.shellSequence = 0;
    this.shellEventLogId = '';
    this.threadStreamThreadId = '';
    this.threadResyncSeq++;
    this.shellResyncSeq++;
    this.threadResyncInFlight = false;
    this.shellResyncInFlight = false;
    this.threadResyncPendingAfterInFlight = false;
    this.shellResyncPendingAfterInFlight = false;
    this.threadFallbackTimer = this.clearTimer(this.threadFallbackTimer);
    this.shellResumeFallbackTimer = this.clearTimer(this.shellResumeFallbackTimer);
    this.threadResumeFallbackTimer = this.clearTimer(this.threadResumeFallbackTimer);
    this.activeThreadStaleWatchdog = this.clearIntervalTimer(this.activeThreadStaleWatchdog);
    this.threadStreamExitRetryTimer = this.clearTimer(this.threadStreamExitRetryTimer);
    this.shellStreamExitRetryTimer = this.clearTimer(this.shellStreamExitRetryTimer);
    this.threadStreamAcked = false;
    this.threadStreamExitRetries = 0;
    this.shellStreamExitRetries = 0;
    this.lastStaleReconciledSeqByThread.clear();
    this.clearPendingSelectionTimers();
    this.flushPendingThreadDiskSaves();
    this.lanPrefetchTimer = this.clearTimer(this.lanPrefetchTimer);
    this.threadDiskSaveTimers.forEach((timerId: number) => {
      clearTimeout(timerId);
    });
    this.threadDiskSaveTimers.clear();
    this.queuedByThread.clear();
    this.pendingRequestsByThread.clear();
    this.backgroundTasksByThread.clear();
    this.syncBackgroundKeepAliveState('work_change');
    this.lastNotifiedStatusByThread.clear();
    this.lastNotifySentAtByThread.clear();
    this.notifiedRequestIds.clear();
    this.locallyInterruptedAtByThread.clear();
    this.liveShellBaselineSynced = false;
    this.expandedTimelineKeys.clear();
    this.fileContents.clear();
    this.assetUrlCache.clear();
    this.faviconUrlCache.clear();
    this.inflightFaviconPromises.clear();
    this.pullRequests = [];
    this.issues = [];
    this.workflows = [];
    this.diffs = [];
    this.files = [];
    this.usageLimits = [];
    this.prError = '';
    this.prStatusHint = '';
    this.issueError = '';
    this.issueStatusHint = '';
    this.isLoadingPrs = false;
    this.isLoadingPrDetail = false;
    this.isLoadingIssues = false;
    this.isLoadingIssueDetail = false;
    this.isLoadingThread = false;
    this.threadLoadProgressText = '';
    this.threadLoadError = '';
    this.threadLoadSeq++;
    this.inflightPrFetch = null;
    this.inflightPrFilterKey = '';
    this.inflightIssueFetch = null;
    this.inflightIssueFilterKey = '';
    this.prFetchSeq++;
    this.issueFetchSeq++;
    this.prDetailSeq++;
    this.issueDetailSeq++;
    this.lastPrFetchAt = 0;
    this.lastPrFilterKey = '';
    this.lastIssueFetchAt = 0;
    this.lastIssueFilterKey = '';
    this.lastShellFingerprint = 0;
    this.cachedPrRef = null;
    this.cachedIssueRef = null;
    this.invalidateThreadFilterCache();
    this.resetUsageSummaryState();
  }

  switchEnvironment(envId: string): void {
    const target = this.findEnvironment(envId);
    this.resetWorkspaceRuntimeState();
    if (target === null) {
      this.activeEnvironmentId = '';
      if (this.rpcClient !== null) {
        this.rpcClient.disconnect();
      }
      this.isSyncingShell = false;
      this.settingsStore.saveEnvironments(this.environments, '');
      return;
    }
    target.enabled = true;
    this.activeEnvironmentId = target.id;
    this.settingsStore.saveEnvironments(this.environments, this.activeEnvironmentId);
    // Instant cold-start UX: restore cached projects & threads for this host in <10ms!
    const restored = this.restoreShellCacheForEnv(target.id);
    if (!restored) {
      this.isSyncingShell = true;
    }
    // Non-blocking async disk cache prewarm: top 3 recent threads + PRs + Issues into RAM (<10ms)
    this.prewarmDiskCachesForEnv(target.id);
    this.connectToEnvironment(target);
  }

  private restoreShellCacheForEnv(envId: string): boolean {
    const raw = this.settingsStore.loadShellCache(envId);
    if (raw.length === 0) {
      return false;
    }
    try {
      const parsed = JSON.parse(raw) as Record<string, Object>;
      const rawProjects = parsed['projects'];
      if (Array.isArray(rawProjects)) {
        const list = rawProjects as Object[];
        const pOut: ProjectInfo[] = [];
        for (let i = 0; i < list.length; i++) {
          const po = list[i] as Record<string, Object>;
          const p = new ProjectInfo();
          p.id = this.str(po, 'id');
          p.environmentId = envId;
          p.name = this.str(po, 'name');
          p.path = this.str(po, 'path');
          p.defaultBranch = this.str(po, 'defaultBranch') || 'main';
          p.currentBranch = p.defaultBranch;
          p.iconKind = this.str(po, 'iconKind');
          p.iconEmoji = this.str(po, 'iconEmoji');
          p.iconText = this.str(po, 'iconText');
          p.iconColor = this.str(po, 'iconColor');
          p.faviconPath = this.str(po, 'faviconPath');
          if (p.id.length > 0) {
            pOut.push(p);
          }
        }
        if (pOut.length > 0) {
          this.projects = pOut;
          this.rebuildProjectIndex();
        }
      }
      const rawThreads = parsed['threads'];
      if (Array.isArray(rawThreads)) {
        const list = rawThreads as Object[];
        const tOut: ThreadSummary[] = [];
        for (let i = 0; i < list.length; i++) {
          const to = list[i] as Record<string, Object>;
          const t = new ThreadSummary();
          t.id = this.str(to, 'id');
          t.environmentId = envId;
          t.projectId = this.str(to, 'projectId');
          t.projectName = this.str(to, 'projectName');
          t.title = this.str(to, 'title');
          t.branch = this.str(to, 'branch') || 'main';
          t.worktreePath = this.str(to, 'worktreePath');
          t.archived = to['archived'] === true;
          t.pinned = to['pinned'] === true;
          const st = this.str(to, 'status');
          t.status = st === 'working' || st === 'attention' || st === 'settled' || st === 'error' ? st : 'idle';
          t.providerId = this.str(to, 'providerId') || 'claude';
          t.providerLabel = this.str(to, 'providerLabel');
          t.providerDriver = this.str(to, 'providerDriver');
          t.modelId = this.str(to, 'modelId') || 'claude-sonnet-4-6';
          t.modelLabel = this.str(to, 'modelLabel');
          t.previewText = this.str(to, 'previewText');
          t.updatedAtMs = typeof to['updatedAtMs'] === 'number' ? (to['updatedAtMs'] as number) : 0;
          t.updatedAt = t.updatedAtMs > 0
            ? this.formatRelativeTime(new Date(t.updatedAtMs).toISOString())
            : this.str(to, 'updatedAt');
          t.diffAdded = typeof to['diffAdded'] === 'number' ? (to['diffAdded'] as number) : 0;
          t.diffRemoved = typeof to['diffRemoved'] === 'number' ? (to['diffRemoved'] as number) : 0;
          t.linkedPrNumber = typeof to['linkedPrNumber'] === 'number' ? (to['linkedPrNumber'] as number) : 0;
          const prSt = this.str(to, 'linkedPrState');
          t.linkedPrState = prSt === 'open' || prSt === 'merged' || prSt === 'closed' || prSt === 'draft' ? prSt : 'none';
          t.linkedIssueKey = this.str(to, 'linkedIssueKey');
          t.backgroundTaskCount = typeof to['backgroundTaskCount'] === 'number' ? (to['backgroundTaskCount'] as number) : 0;
          t.subagentCount = typeof to['subagentCount'] === 'number' ? (to['subagentCount'] as number) : 0;
          t.queuedCount = typeof to['queuedCount'] === 'number' ? (to['queuedCount'] as number) : 0;
          const eff = this.str(to, 'effort');
          const normEff = normalizeReasoningEffort(eff);
          if (normEff !== null) {
            t.effort = normEff;
          }
          const im = this.parseValidInteractionMode(this.str(to, 'interactionMode'));
          if (im !== null) {
            t.interactionMode = im;
          }
          const rm = this.parseValidRuntimeMode(this.str(to, 'runtimeMode'));
          if (rm !== null) {
            t.runtimeMode = rm;
          }
          if (t.id.length > 0) {
            tOut.push(t);
          }
        }
        if (tOut.length > 0) {
          this.threads = tOut;
          this.rebuildThreadIndex();
          const savedSeq = typeof parsed['shellSequence'] === 'number' ? (parsed['shellSequence'] as number) : 0;
          const savedLogId = this.str(parsed, 'shellEventLogId');
          if (savedSeq > 0) {
            this.shellSequence = savedSeq;
            this.shellEventLogId = savedLogId;
          }
          this.addDiagnostic(
            'info',
            'cache',
            `Instant-restored ${tOut.length} cached thread(s) for ${envId} (seq=${this.shellSequence})`
          );
          return true;
        }
      }
    } catch (_e) {}
    return false;
  }

  private schedulePersistShellCache(envId: string): void {
    if (envId.length === 0) {
      return;
    }
    this.pendingShellCacheEnvId = envId;
    if (this.shellCachePersistTimer !== -1) {
      clearTimeout(this.shellCachePersistTimer);
    }
    this.shellCachePersistTimer = setTimeout(() => {
      this.shellCachePersistTimer = -1;
      const targetEnvId = this.pendingShellCacheEnvId;
      this.pendingShellCacheEnvId = '';
      if (targetEnvId.length > 0 && targetEnvId === this.activeEnvironmentId) {
        this.persistShellCacheForEnv(targetEnvId);
      }
    }, 1200);
  }

  private persistShellCacheForEnv(envId: string): void {
    if (envId.length === 0 || this.threads.length === 0) {
      return;
    }
    try {
      const pList: Record<string, Object>[] = [];
      for (let i = 0; i < this.projects.length; i++) {
        const p = this.projects[i];
        const po: Record<string, Object> = {};
        po['id'] = p.id;
        po['name'] = p.name;
        po['path'] = p.path;
        po['defaultBranch'] = p.defaultBranch;
        po['iconKind'] = p.iconKind;
        po['iconEmoji'] = p.iconEmoji;
        po['iconText'] = p.iconText;
        po['iconColor'] = p.iconColor;
        po['faviconPath'] = p.faviconPath;
        pList.push(po);
      }
      const tList: Record<string, Object>[] = [];
      const cap = Math.min(this.threads.length, 80);
      for (let i = 0; i < cap; i++) {
        const t = this.threads[i];
        const to: Record<string, Object> = {};
        to['id'] = t.id;
        to['projectId'] = t.projectId;
        to['projectName'] = t.projectName;
        to['title'] = t.title;
        to['branch'] = t.branch;
        to['worktreePath'] = t.worktreePath;
        to['archived'] = t.archived;
        to['pinned'] = t.pinned;
        to['status'] = t.status;
        to['providerId'] = t.providerId;
        to['providerLabel'] = t.providerLabel;
        to['providerDriver'] = t.providerDriver;
        to['modelId'] = t.modelId;
        to['modelLabel'] = t.modelLabel;
        to['previewText'] = t.previewText;
        to['updatedAt'] = t.updatedAt;
        to['updatedAtMs'] = t.updatedAtMs;
        to['diffAdded'] = t.diffAdded;
        to['diffRemoved'] = t.diffRemoved;
        to['linkedPrNumber'] = t.linkedPrNumber;
        to['linkedPrState'] = t.linkedPrState;
        to['linkedIssueKey'] = t.linkedIssueKey;
        to['backgroundTaskCount'] = t.backgroundTaskCount;
        to['subagentCount'] = t.subagentCount;
        to['queuedCount'] = t.queuedCount;
        to['effort'] = t.effort;
        to['interactionMode'] = t.interactionMode;
        to['runtimeMode'] = t.runtimeMode;
        tList.push(to);
      }
      const cacheObj: Record<string, Object> = {};
      cacheObj['projects'] = pList;
      cacheObj['threads'] = tList;
      // Persist `shellSequence` whenever the full thread list fits (Protocol v2 shell snapshots do not require eventLogId)
      if (this.threads.length <= cap && this.shellSequence > 0) {
        cacheObj['shellSequence'] = this.shellSequence;
        if (this.shellEventLogId.length > 0) {
          cacheObj['shellEventLogId'] = this.shellEventLogId;
        }
      }
      this.settingsStore.saveShellCache(envId, JSON.stringify(cacheObj));
    } catch (_e) {}
  }

  removeEnvironment(envId: string): void {
    this.diskCache.clearEnvironment(envId).catch((_e: Error) => {});
    this.settingsStore.deleteShellCache(envId);
    const next: EnvironmentProfile[] = [];
    for (let i = 0; i < this.environments.length; i++) {
      if (this.environments[i].id !== envId) {
        next.push(this.environments[i]);
      }
    }
    this.environments = next;
    if (this.activeEnvironmentId === envId) {
      if (next.length > 0) {
        this.switchEnvironment(next[0].id);
      } else {
        this.switchEnvironment('');
      }
    } else {
      this.settingsStore.saveEnvironments(this.environments, this.activeEnvironmentId);
    }
  }

  private ensureRpcClient(): T3RpcClient {
    if (this.rpcClient === null) {
      this.rpcClient = new T3RpcClient(
        {
          onConnected: (latencyMs: number) => {
            this.reconnectFailCount = 0;
            this.assetUrlCache.clear();
            this.faviconUrlCache.clear();
            this.connectionEpoch++;
            const env = this.activeEnvironment();
            if (env !== null) {
              env.status = 'connected';
              env.lastLatencyMs = latencyMs;
              env.statusMessage = 'Connected';
              // Mark active route reachable with live latency
              const routes = env.routes.slice();
              const activeNorm = PairingParser.normalizeHostUrl(env.hostUrl);
              for (let i = 0; i < routes.length; i++) {
                if (PairingParser.normalizeHostUrl(routes[i].url) === activeNorm) {
                  routes[i].inUse = true;
                  routes[i].probeState = 'reachable';
                  routes[i].latencyMs = latencyMs;
                  routes[i].lastProbedAt = Date.now();
                } else {
                  routes[i].inUse = false;
                }
              }
              env.routes = routes;
              this.hydrateRemoteWorkspace();
              this.proactivelyRenewToken(env);
            }
          },
          onDisconnected: (reason: string) => {
            this.shellStreamId = '';
            this.threadStreamId = '';
            this.terminalStreamId = '';
            this.localServersStreamId = '';
            this.projectClonesStreamId = '';
            this.threadStreamAcked = false;
            this.threadResyncTimer = this.clearTimer(this.threadResyncTimer);
            this.shellResyncTimer = this.clearTimer(this.shellResyncTimer);
            this.threadResyncSeq++;
            this.shellResyncSeq++;
            this.threadResyncInFlight = false;
            this.threadResyncPendingAfterInFlight = false;
            this.shellResyncInFlight = false;
            this.shellResyncPendingAfterInFlight = false;
            this.threadResumeFallbackTimer = this.clearTimer(this.threadResumeFallbackTimer);
            this.activeThreadStaleWatchdog = this.clearIntervalTimer(this.activeThreadStaleWatchdog);
            this.threadStreamExitRetryTimer = this.clearTimer(this.threadStreamExitRetryTimer);
            this.shellStreamExitRetryTimer = this.clearTimer(this.shellStreamExitRetryTimer);
            const env = this.activeEnvironment();
            if (env !== null && env.enabled) {
              env.status = 'reconnecting';
              env.statusMessage = reason;
              this.reconnectFailCount++;
              // Failover fast on first non-auth drop if alternate routes exist
              if (this.reconnectFailCount === 1 && reason !== 'auth_rejected' && env.routes.length > 1) {
                this.probeAllRoutesForEnvironment(env.id, true);
              }
            }
          },
          onStreamChunk: (requestId: string, values: Object[]) => {
            this.handleRemoteStreamValues(requestId, values);
          },
          onStreamExit: (requestId: string, reason: string) => {
            this.handleRemoteStreamExit(requestId, reason);
          },
          onDiagnostic: (level: 'info' | 'warn' | 'error', category: string, message: string) => {
            this.addDiagnostic(level, category, message);
          },
          onAuthRejected: () => {
            this.recoverExpiredAuthAsync().catch((_e: Error) => {});
          }
        },
        this.dpopSigner
      );
    }
    return this.rpcClient;
  }

  private proactivelyRenewToken(env: EnvironmentProfile): void {
    const now = Date.now();
    if (now - this.lastTokenRenewMs < 20 * 60 * 1000 || this.rpcClient === null || env.accessToken.length === 0) {
      return;
    }
    this.lastTokenRenewMs = now;
    this.rpcClient.renewAccessToken(env.hostUrl, env.accessToken, env.tokenType).then((renewed) => {
      if (renewed !== null && renewed.accessToken.length > 0) {
        env.accessToken = renewed.accessToken;
        env.tokenType = renewed.tokenType;
        this.settingsStore.saveEnvironments(this.environments, this.activeEnvironmentId);
        this.addDiagnostic('info', 'auth', `Proactively renewed ${renewed.tokenType} session token`);
      }
    }).catch((_e: Error) => {});
  }

  private async recoverExpiredAuthAsync(): Promise<void> {
    const now = Date.now();
    if (this.isRecoveringAuth || now - this.lastAuthRecoveryMs < 15000) {
      return;
    }
    const env = this.activeEnvironment();
    if (env === null || this.rpcClient === null) {
      return;
    }
    this.isRecoveringAuth = true;
    this.lastAuthRecoveryMs = now;
    try {
      this.addDiagnostic('info', 'auth', `Attempting seamless credential recovery for ${env.label}`);
      // Step 1: Try RFC 8693 self-renewal on the host directly
      const renewed = await this.rpcClient.renewAccessToken(env.hostUrl, env.accessToken, env.tokenType);
      if (renewed !== null && renewed.accessToken.length > 0) {
        env.accessToken = renewed.accessToken;
        env.tokenType = renewed.tokenType;
        this.settingsStore.saveEnvironments(this.environments, this.activeEnvironmentId);
        this.addDiagnostic('info', 'auth', `Recovered session via /oauth/token renewal`);
        await this.rpcClient.connect(env.hostUrl, env.accessToken, env.tokenType);
        return;
      }

      // Step 2: If signed into T3 Account, mint a fresh DPoP bootstrap credential via T3 Connect Cloud and exchange over LAN!
      if (this.cloudAccount.isSignedIn) {
        const jwt = await this.ensureFreshRelayJwt();
        let relayEnvId = env.relayEnvironmentId;
        if (relayEnvId.length === 0 && this.relayEnvironments.length > 0) {
          for (let i = 0; i < this.relayEnvironments.length; i++) {
            if (this.relayEnvironments[i].label === env.label) {
              relayEnvId = this.relayEnvironments[i].environmentId;
              env.relayEnvironmentId = relayEnvId;
              break;
            }
          }
        }
        if (jwt.length > 0 && relayEnvId.length > 0) {
          const relayRes = await this.cloudClient.connectRelayEnvironment(
            this.cloudAccount.relayUrl,
            jwt,
            relayEnvId,
            this.dpopSigner
          );
          if (relayRes.ok && relayRes.credential.length > 0) {
            const exchanged = await this.rpcClient.exchangePairingToken(env.hostUrl, relayRes.credential, true);
            if (!exchanged.approvalPending && exchanged.accessToken.length > 0) {
              env.accessToken = exchanged.accessToken;
              env.tokenType = exchanged.tokenType;
              this.settingsStore.saveEnvironments(this.environments, this.activeEnvironmentId);
              this.addDiagnostic('info', 'auth', `Recovered session via T3 Connect Cloud bootstrap!`);
              await this.rpcClient.connect(env.hostUrl, env.accessToken, env.tokenType);
              return;
            }
          }
        }
      }

      // P1-3 fix: stop reconnect storm cleanly and surface 'auth_error' in WorkspaceHeader
      if (this.rpcClient !== null) {
        this.rpcClient.disconnect();
      }
      env.status = 'auth_error';
      env.statusMessage = I18n.text('凭证已过期，请点击重新配对', 'Session expired — please re-pair');
      this.showToast(I18n.text('主机登录凭证已过期，请在主机管理中重新直连或扫码', 'Host session expired — tap Direct Connect to re-pair'), true);
    } catch (err) {
      this.addDiagnostic('warn', 'auth', `Credential recovery failed: ${String(err)}`);
    } finally {
      this.isRecoveringAuth = false;
    }
  }

  private async connectToEnvironment(env: EnvironmentProfile, forceRouteUrl: string = ''): Promise<void> {
    if (!this.privacyAccepted) {
      return;
    }
    env.status = 'connecting';
    env.statusMessage = I18n.text('正在连接…', 'Connecting…');
    const client = this.ensureRpcClient();
    await this.dpopSigner.ensureInitialized().catch((_e: Error) => {});

    let targetUrl = forceRouteUrl.length > 0 ? PairingParser.normalizeHostUrl(forceRouteUrl) : PairingParser.normalizeHostUrl(env.hostUrl);

    // Strict Local-First Policy: unless user explicitly forced a specific route,
    // if current hostUrl is a T3 Connect relay (or empty) and local LAN/Tailscale routes exist,
    // fast-probe local routes FIRST (900ms) and only fall back to T3 Connect when local is unreachable!
    if (forceRouteUrl.length === 0 && env.routes.length > 0) {
      const localCandidates: EnvironmentRoute[] = [];
      for (let i = 0; i < env.routes.length; i++) {
        const r = env.routes[i];
        if (this.routePriority(r.kind, r.url) > 0) {
          localCandidates.push(r);
        }
      }
      const currentIsRelayOrEmpty = targetUrl.length === 0 || this.isRelayUrl(targetUrl) || env.connectionMethod === 'relay';
      const pinnedRelay = this.userPinnedRelayUrl.length > 0 && this.userPinnedRelayUrl === targetUrl;
      if (currentIsRelayOrEmpty && !pinnedRelay && localCandidates.length > 0) {
        const localProbes = await Promise.all(
          localCandidates.map((r: EnvironmentRoute) => LanDiscovery.probeHost(r.url, 900))
        );
        let bestLocal: EnvironmentRoute | null = null;
        let bestLocalLatency = 999999;
        for (let i = 0; i < localCandidates.length; i++) {
          const hit = localProbes[i];
          const cand = localCandidates[i];
          cand.lastProbedAt = Date.now();
          if (hit !== null) {
            cand.probeState = 'reachable';
            cand.latencyMs = hit.latencyMs;
            const cPrio = this.routePriority(cand.kind, cand.url);
            const bPrio = bestLocal !== null ? this.routePriority(bestLocal.kind, bestLocal.url) : -1;
            if (bestLocal === null || cPrio > bPrio || (cPrio === bPrio && hit.latencyMs < bestLocalLatency)) {
              bestLocal = cand;
              bestLocalLatency = hit.latencyMs;
            }
          } else {
            cand.probeState = 'unreachable';
            cand.latencyMs = 0;
          }
        }
        if (bestLocal !== null) {
          targetUrl = PairingParser.normalizeHostUrl(bestLocal.url);
          env.hostUrl = targetUrl;
          env.connectionMethod = bestLocal.kind === 'tailscale' ? 'tailscale' : 'lan';
          const updatedRoutes = env.routes.slice();
          for (let i = 0; i < updatedRoutes.length; i++) {
            updatedRoutes[i].inUse = PairingParser.normalizeHostUrl(updatedRoutes[i].url) === targetUrl;
          }
          env.routes = updatedRoutes;
          this.settingsStore.saveEnvironments(this.environments, this.activeEnvironmentId);
          this.addDiagnostic('info', 'route', `Local-first selected ${targetUrl} (${bestLocalLatency}ms) over T3 Connect relay`);
        }
      }
    }

    if (targetUrl.length === 0 && env.routes.length > 0) {
      targetUrl = env.routes[0].url;
      env.hostUrl = targetUrl;
    }

    // Direct 0-overhead connect: open WebSocket immediately; on failure auto-failover to alternate routes (including T3 Connect fallback)
    if (targetUrl.length === 0) {
      env.status = 'offline';
      env.statusMessage = I18n.text('未配置主机地址', 'No host URL configured');
      this.isSyncingShell = false;
      return;
    }

    try {
      await client.connect(targetUrl, env.accessToken, env.tokenType);
    } catch (err) {
      env.status = 'offline';
      env.statusMessage = err instanceof Error ? err.message : String(err);
      this.isSyncingShell = false;
      if (forceRouteUrl.length === 0 && env.routes.length > 1) {
        this.probeAllRoutesForEnvironment(env.id, true, true);
      }
    }
  }

  async refreshEnvironmentProviders(envId: string): Promise<void> {
    const env = this.findEnvironment(envId);
    if (env === null || this.rpcClient === null || !this.rpcClient.isConnected()) {
      this.showToast(I18n.text('主机未连接，无法刷新 Providers', 'Connect to host first to refresh providers'));
      return;
    }
    await this.syncServerConfig(env);
    this.showToast(I18n.text('已刷新 Providers 与路由列表', 'Refreshed providers & routes'));
  }

  private async syncServerConfig(env: EnvironmentProfile): Promise<void> {
    if (this.rpcClient === null || !this.rpcClient.isConnected()) {
      return;
    }
    try {
      const emptyPayload: Record<string, Object> = {};
      const cfgRaw = await this.rpcClient.callRpc('server.getConfig', emptyPayload, 10000);
      if (cfgRaw === null || typeof cfgRaw !== 'object') {
        return;
      }
      const cfg = cfgRaw as Record<string, Object>;
      const envDesc = this.obj(cfg, 'environment');
      const ver = this.str(envDesc, 'serverVersion');
      if (ver.length > 0) {
        env.serverVersion = ver;
      }
      const envId = this.str(envDesc, 'environmentId');
      if (envId.length > 0 && env.relayEnvironmentId.length === 0) {
        env.relayEnvironmentId = envId;
      }
      const label = this.str(envDesc, 'label');
      if (label.length > 0 && /^(?:192\.|10\.|172\.|127\.|localhost(?::|$))/.test(env.label)) {
        env.label = label;
      }
      const plat = this.obj(envDesc, 'platform');
      let envMetaChanged = false;
      const nextOs = this.str(plat, 'os');
      if (nextOs.length > 0) {
        if (env.osName !== nextOs) {
          envMetaChanged = true;
        }
        env.osName = nextOs;
      }
      if (this.str(plat, 'machine').length > 0) {
        env.machineKind = this.str(plat, 'machine');
      }
      const homeDir = this.str(cfg, 'homeDirectory');
      if (homeDir.length > 0) {
        if (env.homeDirectory !== homeDir) {
          envMetaChanged = true;
        }
        env.homeDirectory = homeDir;
      }
      const hostCwd = this.str(cfg, 'cwd');
      if (hostCwd.length > 0) {
        env.hostCwd = hostCwd;
      }
      if (envMetaChanged) {
        this.settingsStore.saveEnvironments(this.environments, this.activeEnvironmentId);
      }

      // Auto-discover direct LAN / Tailscale routes from ServerConfig.directEndpoints
      let discoveredLocalRoute = false;
      const directEps = cfg['directEndpoints'];
      if (Array.isArray(directEps)) {
        const arr = directEps as Object[];
        for (let i = 0; i < arr.length; i++) {
          const ep = arr[i] as Record<string, Object>;
          const epUrl = this.str(ep, 'httpBaseUrl');
          const epKindRaw = this.str(ep, 'kind');
          const rKind: RouteKind = epKindRaw === 'tailnet' ? 'tailscale' : 'lan';
          if (epUrl.length > 0) {
            this.upsertRoute(env, epUrl, rKind, 'auto', false);
            discoveredLocalRoute = true;
          }
        }
      }
      // If currently riding T3 Connect relay and host advertised local LAN/Tailscale endpoints,
      // immediately probe & auto-upgrade to local LAN in background!
      if (discoveredLocalRoute && (this.isRelayUrl(env.hostUrl) || env.connectionMethod === 'relay')) {
        this.probeAllRoutesForEnvironment(env.id, false, true).catch((_e: Error) => {});
      }

      // Hydrate ENABLED & READY Providers, Model catalog & Provider Usage Limits (strictly matching T3 Code desktop)!
      const rawProviders = cfg['providers'];
      const capabilityProfiles = this.obj(cfg, 'modelCapabilityProfiles');
      const settingsObj = this.obj(cfg, 'settings');
      const providerInstancesCfg = this.obj(settingsObj, 'providerInstances');
      const hasProviderInstanceCfg = Object.keys(providerInstancesCfg).length > 0;
      const parsedProviders: ServerProviderInfo[] = [];
      const parsedModels: ModelOption[] = [];
      const parsedProviderLimits: UsageLimitItem[] = [];
      const disabledUsageProviders: string[] = [];
      let allowedUsageCount = 0;
      let trackedUsageConfigCount = 0;
      let anyNeedsLimitsAccess = false;
      let limitsUnavailableMsg = '';
      if (Array.isArray(rawProviders)) {
        const list = rawProviders as Object[];
        for (let i = 0; i < list.length; i++) {
          const p = list[i] as Record<string, Object>;
          const instanceId = this.str(p, 'instanceId') || this.str(p, 'id') || `prov-${i}`;
          const driver = this.str(p, 'driver') || this.str(p, 'driverKind') || this.str(p, 'provider') || instanceId;
          const displayName = this.str(p, 'displayName') || this.str(p, 'label') || this.str(p, 'name') || driver;
          const rawState = (this.str(p, 'status') || this.str(p, 'state') || 'ready').toLowerCase();
          const availability = this.str(p, 'availability').toLowerCase();
          const enabled = p['enabled'] !== false && rawState !== 'disabled' && availability !== 'unavailable';
          const installed = p['installed'] !== false;
          const authObj = this.obj(p, 'auth');
          const authStatus = this.str(authObj, 'status').toLowerCase();
          const authLabel = this.str(authObj, 'label') || this.str(authObj, 'email') || this.str(authObj, 'type');

          // Hide disabled, unavailable, or uninstalled providers from the active picker & providers list
          if (!enabled || !installed) {
            continue;
          }

          const verAdvisory = this.obj(p, 'versionAdvisory');
          const info = new ServerProviderInfo();
          info.id = instanceId;
          info.driverKind = driver;
          info.label = displayName;
          info.version = this.str(p, 'installedVersion') || this.str(p, 'version') || this.str(p, 'cliVersion');
          info.latestVersion = this.str(verAdvisory, 'latestVersion') || this.str(p, 'latestVersion') || info.version;
          info.state = rawState;
          info.enabled = enabled;
          info.installed = installed;
          info.authStatus = authStatus || 'unknown';
          info.authLabel = authLabel;
          info.statusText = this.str(p, 'message') || this.str(p, 'statusMessage') ||
            (authStatus === 'authenticated' && authLabel.length > 0
              ? `${I18n.text('已认证', 'Authenticated')} · ${authLabel}`
              : (rawState === 'ready' ? I18n.text('已就绪', 'Provider ready.') : rawState));
          parsedProviders.push(info);

          const instCfg = this.obj(providerInstancesCfg, instanceId);
          const usageAccess = this.str(instCfg, 'usageAccess').toLowerCase();
          const uLimits = this.obj(p, 'usageLimits');
          const needsUsageAccess = uLimits['needsUsageAccess'] === true;
          const unavailObj = this.obj(uLimits, 'unavailable');
          const unavailReason = this.str(unavailObj, 'reason');
          const unavailMessage = this.str(unavailObj, 'message');
          if (unavailReason.length > 0 && limitsUnavailableMsg.length === 0) {
            limitsUnavailableMsg = unavailMessage.length > 0 ? unavailMessage : unavailReason;
          }
          if (usageAccess === 'allowed') {
            allowedUsageCount++;
            trackedUsageConfigCount++;
          } else if (usageAccess === 'denied' || needsUsageAccess) {
            trackedUsageConfigCount++;
            anyNeedsLimitsAccess = true;
            if (disabledUsageProviders.indexOf(displayName) < 0) {
              disabledUsageProviders.push(displayName);
            }
          } else if (hasProviderInstanceCfg) {
            trackedUsageConfigCount++;
            if (disabledUsageProviders.indexOf(displayName) < 0) {
              disabledUsageProviders.push(displayName);
            }
          }

          const uWindows = uLimits['windows'];
          if (!needsUsageAccess && usageAccess !== 'denied' && unavailReason.length === 0 && Array.isArray(uWindows)) {
            const wList = uWindows as Object[];
            for (let w = 0; w < wList.length; w++) {
              const wo = wList[w] as Record<string, Object>;
              const remainingRaw = wo['remainingPercent'] ?? wo['remaining'];
              const usedRaw = wo['usedPercent'];
              let usedPct = -1;
              if (typeof usedRaw === 'number' && Number.isFinite(usedRaw)) {
                usedPct = Math.max(0, Math.min(100, Math.round(usedRaw as number)));
              } else if (typeof remainingRaw === 'number' && Number.isFinite(remainingRaw)) {
                usedPct = Math.max(0, Math.min(100, Math.round(100 - (remainingRaw as number))));
              }
              if (usedPct < 0) {
                continue;
              }
              const lim = new UsageLimitItem();
              lim.id = `${info.id}_${this.str(wo, 'id') || w}`;
              lim.providerId = info.id;
              lim.providerLabel = info.label;
              lim.driverKind = info.driverKind;
              lim.windowKind = this.str(wo, 'kind') || 'other';
              lim.windowLabel = this.str(wo, 'label') || this.str(wo, 'name') || 'Quota';
              lim.usedPercent = usedPct;
              lim.resetText = this.formatRelativeReset(this.str(wo, 'resetsAt'));
              lim.status = usedPct >= 95 ? 'limited' : (usedPct >= 75 ? 'warning' : 'healthy');
              parsedProviderLimits.push(lim);
            }
          }

          const pModels = p['models'];
          if (Array.isArray(pModels)) {
            const mList = pModels as Object[];
            for (let m = 0; m < mList.length; m++) {
              const mo = mList[m] as Record<string, Object>;
              const slug = this.str(mo, 'slug') || this.str(mo, 'id');
              if (slug.length === 0) {
                continue;
              }
              const opt = new ModelOption();
              opt.id = slug;
              opt.name = this.str(mo, 'name') || slug;
              opt.shortName = this.str(mo, 'shortName') || opt.name;
              opt.providerId = info.id;
              opt.providerLabel = info.label;
              opt.driverKind = info.driverKind;
              opt.isLegacy = mo['isLegacy'] === true;
              opt.isDefault = mo['isDefault'] === true;
              opt.badge = this.str(mo, 'badge');

              // Extract real per-model reasoning effort levels & wire descriptor metadata from capabilities / optionProfiles
              const effList: string[] = [];
              const rawEffList: string[] = [];
              let defaultEff: string = '';
              const caps = this.obj(mo, 'capabilities');
              const profId = this.str(caps, 'optionProfileId');
              const rawDescs = Array.isArray(caps['optionDescriptors']) && (caps['optionDescriptors'] as Object[]).length > 0
                ? (caps['optionDescriptors'] as Object[])
                : (profId.length > 0 && Array.isArray(capabilityProfiles[profId]) ? (capabilityProfiles[profId] as Object[]) : []);
              for (let d = 0; d < rawDescs.length; d++) {
                const desc = rawDescs[d] as Record<string, Object>;
                const rawDescId = this.str(desc, 'id').trim();
                const dId = rawDescId.toLowerCase();
                const dRole = this.str(desc, 'role').toLowerCase();
                if (this.str(desc, 'type') === 'select' && (dRole === 'reasoning' || dId.indexOf('effort') >= 0 || dId === 'thought_level')) {
                  if (rawDescId.length > 0) {
                    opt.reasoningOptionId = rawDescId;
                  }
                  const curVal = this.str(desc, 'currentValue').trim();
                  const dOpts = desc['options'];
                  if (Array.isArray(dOpts)) {
                    for (let o = 0; o < (dOpts as Object[]).length; o++) {
                      const oo = (dOpts as Object[])[o] as Record<string, Object>;
                      const rawVal = (this.str(oo, 'id') || this.str(oo, 'value')).trim();
                      if (rawVal.length > 0) {
                        const norm = normalizeReasoningEffort(rawVal);
                        const ov: string = norm !== null ? norm : rawVal.toLowerCase();
                        if (effList.indexOf(ov) < 0) {
                          effList.push(ov);
                          rawEffList.push(rawVal);
                        }
                        if (oo['isDefault'] === true || (curVal.length > 0 && rawVal === curVal)) {
                          defaultEff = ov;
                        }
                      }
                    }
                  }
                  if (defaultEff.length === 0 && curVal.length > 0) {
                    const curNorm = normalizeReasoningEffort(curVal);
                    defaultEff = curNorm !== null ? curNorm : curVal.toLowerCase();
                  }
                  break;
                }
              }
              if (effList.length === 0) {
                const rawLvls = caps['reasoningEffortLevels'] ?? mo['effortLevels'];
                if (Array.isArray(rawLvls)) {
                  for (let lv = 0; lv < (rawLvls as Object[]).length; lv++) {
                    const entry = (rawLvls as Object[])[lv];
                    const rawStr = (typeof entry === 'string'
                      ? entry
                      : (this.str(entry as Record<string, Object>, 'value') || this.str(entry as Record<string, Object>, 'id'))).trim();
                    if (rawStr.length > 0) {
                      const norm = normalizeReasoningEffort(rawStr);
                      const v: string = norm !== null ? norm : rawStr.toLowerCase();
                      if (effList.indexOf(v) < 0) {
                        effList.push(v);
                        rawEffList.push(rawStr);
                      }
                      if (typeof entry === 'object' && entry !== null && (entry as Record<string, Object>)['isDefault'] === true) {
                        defaultEff = v;
                      }
                    }
                  }
                }
              }
              opt.effortOptions = effList;
              opt.rawEffortValues = rawEffList;
              opt.defaultEffort = defaultEff;
              if (effList.length > 0) {
                opt.supportsEffort = true;
              } else if (rawDescs.length > 0) {
                opt.supportsEffort = false;
              } else {
                opt.supportsEffort = caps['reasoning'] !== false;
              }
              parsedModels.push(opt);
            }
          }
        }
      }
      if (parsedProviders.length > 0) {
        env.providers = parsedProviders;
      }
      if (parsedModels.length > 0) {
        this.models = parsedModels;
      }
      this.rebuildProviderModelIndexes(env);
      // Always overwrite limits (never retain stale quotas when usage is disabled or cleared on host)
      this.usageLimits = parsedProviderLimits;
      this.usageDisabledProviders = disabledUsageProviders;
      this.usageLimitsUnavailableReason = limitsUnavailableMsg;
      this.usageLimitsAccessNeeded = parsedProviderLimits.length === 0 &&
        (anyNeedsLimitsAccess || (trackedUsageConfigCount > 0 && allowedUsageCount === 0));
      if (trackedUsageConfigCount > 0) {
        this.usageConfigKnown = true;
        this.usageEnabled = allowedUsageCount > 0;
        if (!this.usageEnabled) {
          this.clearUsageMetricsOnly();
        }
      }
      // Enrich already-loaded threads & archivedThreads with freshly synced provider displayName & model shortName
      if ((this.threads.length > 0 || this.archivedThreads.length > 0) && (parsedProviders.length > 0 || parsedModels.length > 0)) {
        for (let tIdx = 0; tIdx < this.threads.length; tIdx++) {
          const th = this.threads[tIdx];
          if (th.providerId.length > 0) {
            th.providerLabel = this.resolveProviderDisplayName(th.providerId);
            th.providerDriver = this.resolveProviderDriver(th.providerId);
          }
          if (th.modelId.length > 0) {
            th.modelLabel = this.resolveModelDisplayName(th.modelId, th.providerId);
          }
        }
        for (let tIdx = 0; tIdx < this.archivedThreads.length; tIdx++) {
          const th = this.archivedThreads[tIdx];
          if (th.providerId.length > 0) {
            th.providerLabel = this.resolveProviderDisplayName(th.providerId);
            th.providerDriver = this.resolveProviderDriver(th.providerId);
          }
          if (th.modelId.length > 0) {
            th.modelLabel = this.resolveModelDisplayName(th.modelId, th.providerId);
          }
        }
      }
      this.settingsStore.saveEnvironments(this.environments, this.activeEnvironmentId);
      this.addDiagnostic(
        'info',
        'config',
        `Synced server v${env.serverVersion || '?'} · ${env.routes.length} routes · ${parsedProviders.length} providers`
      );
    } catch (err) {
      this.addDiagnostic('warn', 'config', `server.getConfig: ${String(err)}`);
    }
  }

  private async hydrateRemoteWorkspace(): Promise<void> {
    if (this.rpcClient === null) {
      return;
    }
    const env = this.activeEnvironment();
    const epoch = this.connectionEpoch;
    const emptyPayload: Record<string, Object> = {};

    // Fire shell snapshot FIRST and in parallel with server.getConfig so threads appear ASAP!
    const canResumeShell = this.threads.length > 0 && this.shellSequence > 0;
    if (this.threads.length === 0) {
      this.isSyncingShell = true;
    }
    let shellPromise: Promise<void> = Promise.resolve();
    if (!canResumeShell) {
      shellPromise = this.rpcClient.fetchShellSnapshotHttp().then((shell: Record<string, Object> | null) => {
        if (epoch !== this.connectionEpoch) {
          return;
        }
        if (shell !== null) {
          this.applyShellSnapshot(shell, true);
        }
      }).catch((err: Error) => {
        this.addDiagnostic('warn', 'sync', `Shell hydration fallback: ${err.message}`);
      }).finally(() => {
        if (epoch === this.connectionEpoch) {
          this.isSyncingShell = false;
        }
      });
    }

    if (env !== null) {
      this.syncServerConfig(env).catch((_e: Error) => {});
    }

    // Subscribe to live shell stream with afterSequence cursor when resuming so only missed deltas replay!
    this.shellStreamAcked = false;
    this.shellStreamExitRetryTimer = this.clearTimer(this.shellStreamExitRetryTimer);
    if (this.shellResumeFallbackTimer !== -1) {
      clearTimeout(this.shellResumeFallbackTimer);
      this.shellResumeFallbackTimer = -1;
    }
    const shellSubPayload: Record<string, Object> = {};
    if (canResumeShell) {
      shellSubPayload['afterSequence'] = this.shellSequence;
      if (this.shellEventLogId.length > 0) {
        shellSubPayload['eventLogId'] = this.shellEventLogId;
      }
      shellSubPayload['httpSnapshotFallback'] = true;
      // Compatibility safety net: if an older server doesn't emit a WS cursor/synchronized frame within 2.2s,
      // perform one silent HTTP shell snapshot refresh without flashing any loading screen.
      this.shellResumeFallbackTimer = setTimeout(() => {
        this.shellResumeFallbackTimer = -1;
        if (epoch !== this.connectionEpoch || this.shellStreamAcked || this.rpcClient === null || !this.rpcClient.isConnected()) {
          return;
        }
        this.rpcClient.fetchShellSnapshotHttp().then((shell: Record<string, Object> | null) => {
          if (epoch === this.connectionEpoch && shell !== null) {
            this.applyShellSnapshot(shell, true);
          }
        }).catch((_e: Error) => {});
      }, 2200);
    }
    this.shellStreamId = this.rpcClient.subscribeStream('orchestration.subscribeShell', shellSubPayload);
    this.ensureProjectClonesStream();

    // Critical reconnect fix: re-subscribe currently open thread stream immediately so live tokens & approvals resume!
    if (this.selectedThreadId.length > 0) {
      this.subscribeRemoteThread(this.selectedThreadId);
    }

    // True lazy hydration: only fetch secondary heavy RPCs if the user is actually on that tab right now!
    if (this.activeTab === 'pullRequests') {
      this.refreshPullRequests(this.prFilterState, false).catch((_e: Error) => {});
    } else if (this.activeTab === 'issues') {
      this.refreshIssues(this.issueFilterState, false).catch((_e: Error) => {});
    } else if (this.activeTab === 'usage') {
      this.refreshUsageData(this.usagePeriodDays, false).catch((_e: Error) => {});
    }

    await shellPromise;
    if (epoch === this.connectionEpoch && (this.threadFilter === 'archived' || this.archivedThreadsLoaded)) {
      this.refreshArchivedThreads(true).catch((_e: Error) => {});
    }
    this.scheduleLanBackgroundPrefetch();
  }

  private clearUsageMetricsOnly(): void {
    this.usageReadAt = '';
    this.usagePricingStatus = '';
    this.usageTotalCostUsd = 0;
    this.usageCacheSavingsUsd = 0;
    this.usageTotalTokens = 0;
    this.usageInputTokens = 0;
    this.usageCachedInputTokens = 0;
    this.usageCacheWriteTokens = 0;
    this.usageOutputTokens = 0;
    this.usageReasoningTokens = 0;
    this.usageTotalSessions = 0;
    this.usageTotalRecords = 0;
    this.usageDailySeries = [];
    this.usageProviderBreakdown = [];
    this.usageModelBreakdown = [];
    if (this.usageLimits.length > 0) {
      const resetLimits = this.usageLimits.slice();
      for (let i = 0; i < resetLimits.length; i++) {
        resetLimits[i].costUsd = 0;
        resetLimits[i].tokensMillions = 0;
      }
      this.usageLimits = resetLimits;
    }
  }

  private resetUsageSummaryState(): void {
    this.isLoadingUsage = false;
    this.usageError = '';
    this.usageAccessRequests = [];
    this.usageEnabled = false;
    this.usageConfigKnown = false;
    this.usageDisabledProviders = [];
    this.usageLimitsAccessNeeded = false;
    this.usageLimitsUnavailableReason = '';
    this.clearUsageMetricsOnly();
  }

  private formatUsageDay(d: Date): string {
    const y = d.getFullYear();
    const m = String(d.getMonth() + 1).padStart(2, '0');
    const day = String(d.getDate()).padStart(2, '0');
    return `${y}-${m}-${day}`;
  }

  private localTimeZoneName(): string {
    try {
      const tz = Intl.DateTimeFormat().resolvedOptions().timeZone;
      if (typeof tz === 'string' && tz.trim().length > 0) {
        return tz.trim();
      }
    } catch (_e) {}
    return 'Asia/Shanghai';
  }

  async refreshUsageData(days: number = this.usagePeriodDays, forceRefresh: boolean = false): Promise<void> {
    const clampedDays = days === 1 || days === 7 || days === 30 || days === 90 ? days : 7;
    this.usagePeriodDays = clampedDays;
    if (this.rpcClient === null || !this.rpcClient.isConnected()) {
      this.isLoadingUsage = false;
      return;
    }
    this.isLoadingUsage = true;
    this.usageError = '';
    try {
      const now = new Date();
      const sinceDate = new Date(now.getTime() - Math.max(0, clampedDays - 1) * 86400000);
      const payload: Record<string, Object> = {};
      payload['sinceDay'] = this.formatUsageDay(sinceDate);
      payload['untilDay'] = this.formatUsageDay(now);
      payload['timeZone'] = this.localTimeZoneName();
      payload['resolution'] = clampedDays === 1 ? 'hour' : 'day';
      if (forceRefresh) {
        payload['awaitRefresh'] = true;
      }

      if (forceRefresh) {
        // Also refresh live provider usage limits & pricing rates in parallel
        const emptyObj: Record<string, Object> = {};
        this.rpcClient.callRpc('server.refreshUsageRates', emptyObj, 12000).catch((_e: Error) => {});
        const env = this.activeEnvironment();
        if (env !== null) {
          this.syncServerConfig(env).catch((_e: Error) => {});
        }
      }

      const res = await this.rpcClient.callRpc('server.getUsageSummary', payload, 20000);
      if (res !== null && typeof res === 'object') {
        this.applyRemoteUsageSummary(res as Record<string, Object>);
      } else {
        this.clearUsageMetricsOnly();
      }
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      this.clearUsageMetricsOnly();
      this.usageError = msg;
      this.addDiagnostic('warn', 'usage', `server.getUsageSummary failed: ${msg}`);
    } finally {
      this.isLoadingUsage = false;
    }
  }

  private formatRelativeReset(iso: string): string {
    if (iso.length === 0) {
      return '';
    }
    const ms = Date.parse(iso);
    if (!Number.isFinite(ms)) {
      return iso;
    }
    const diffMin = Math.max(0, Math.round((ms - Date.now()) / 60000));
    if (diffMin < 60) {
      return I18n.text(`${diffMin} 分钟后重置`, `Resets in ${diffMin}m`);
    }
    const hrs = Math.floor(diffMin / 60);
    const remMin = diffMin % 60;
    if (hrs < 24) {
      return I18n.text(`${hrs}h ${remMin}m 后重置`, `Resets in ${hrs}h ${remMin}m`);
    }
    const days = Math.floor(hrs / 24);
    return I18n.text(`${days} 天后重置`, `Resets in ${days}d`);
  }

  private applyRemoteUsageSummary(raw: Record<string, Object>): void {
    // Parse accessRequests (providers that need Usage Access granted in Desktop Settings)
    const rawAccess = raw['accessRequests'];
    const notices: UsageAccessNotice[] = [];
    if (Array.isArray(rawAccess)) {
      const arr = rawAccess as Object[];
      for (let i = 0; i < arr.length; i++) {
        const a = arr[i] as Record<string, Object>;
        const n = new UsageAccessNotice();
        n.instanceId = this.str(a, 'instanceId');
        n.provider = this.str(a, 'provider') || this.str(a, 'driver');
        n.driver = this.str(a, 'driver');
        const paths = a['paths'];
        if (Array.isArray(paths)) {
          n.pathsText = (paths as Object[]).map((p: Object) => String(p)).join(', ');
        }
        notices.push(n);
      }
    }
    this.usageAccessRequests = notices;

    const rawBuckets = raw['buckets'];
    if (!Array.isArray(rawBuckets) || (rawBuckets as Object[]).length === 0) {
      this.clearUsageMetricsOnly();
      this.usageConfigKnown = true;
      if (notices.length > 0 && !this.usageEnabled) {
        this.usageEnabled = false;
      }
      if (this.usageEnabled) {
        const readAtRaw = this.str(raw, 'readAt');
        if (readAtRaw.length > 0) {
          this.usageReadAt = this.formatRelativeTime(readAtRaw);
        }
        const pricingObj = this.obj(raw, 'pricing');
        this.usagePricingStatus = this.str(pricingObj, 'status');
      }
      return;
    }

    // Server returned real usage buckets -> usage reporting is active on at least one provider
    this.usageConfigKnown = true;
    this.usageEnabled = true;

    const readAtRaw = this.str(raw, 'readAt');
    if (readAtRaw.length > 0) {
      this.usageReadAt = this.formatRelativeTime(readAtRaw);
    }
    const pricingObj = this.obj(raw, 'pricing');
    this.usagePricingStatus = this.str(pricingObj, 'status');

    // Total distinct sessions from sources (avoids bucket double-counting)
    let distinctSessions = 0;
    const rawSources = raw['sources'];
    if (Array.isArray(rawSources)) {
      const sArr = rawSources as Object[];
      for (let i = 0; i < sArr.length; i++) {
        const s = sArr[i] as Record<string, Object>;
        const ds = s['distinctSessions'];
        if (typeof ds === 'number' && Number.isFinite(ds)) {
          distinctSessions += ds;
        }
      }
    }

    let totalCost = 0;
    let totalCacheSavings = 0;
    let totalIn = 0;
    let totalCached = 0;
    let totalCacheWrite = 0;
    let totalOut = 0;
    let totalReasoning = 0;
    let totalRecords = 0;
    let bucketSessions = 0;

    const seriesMap = new Map<string, UsageDailyPoint>();
    const provMap = new Map<string, UsageBreakdownRow>();
    const modelMap = new Map<string, UsageBreakdownRow>();

    const list = rawBuckets as Object[];
    for (let i = 0; i < list.length; i++) {
      const row = list[i] as Record<string, Object>;
      const day = this.str(row, 'day');
      const hourStart = this.str(row, 'hourStart');
      const prov = this.str(row, 'provider') || 'unknown';
      const model = this.str(row, 'model') || 'unknown';
      const cost = typeof row['costUsd'] === 'number' && Number.isFinite(row['costUsd'] as number)
        ? (row['costUsd'] as number) : 0;
      const savings = typeof row['cacheSavingsUsd'] === 'number' && Number.isFinite(row['cacheSavingsUsd'] as number)
        ? (row['cacheSavingsUsd'] as number) : 0;
      const records = typeof row['records'] === 'number' && Number.isFinite(row['records'] as number)
        ? (row['records'] as number) : 0;
      const sessions = typeof row['sessions'] === 'number' && Number.isFinite(row['sessions'] as number)
        ? (row['sessions'] as number) : 0;

      const totals = this.obj(row, 'totals');
      const tIn = typeof totals['uncachedInputTokens'] === 'number' ? (totals['uncachedInputTokens'] as number) : 0;
      const tCacheR = typeof totals['cachedInputTokens'] === 'number' ? (totals['cachedInputTokens'] as number) : 0;
      const tCacheW = typeof totals['cacheCreationTokens'] === 'number' ? (totals['cacheCreationTokens'] as number) : 0;
      const tOut = typeof totals['outputTokens'] === 'number' ? (totals['outputTokens'] as number) : 0;
      const tReason = typeof totals['reasoningTokens'] === 'number' ? (totals['reasoningTokens'] as number) : 0;
      // Per official contract: reasoning is already included in outputTokens
      const tokens = tIn + tCacheR + tCacheW + tOut;

      totalCost += cost;
      totalCacheSavings += savings;
      totalIn += tIn;
      totalCached += tCacheR;
      totalCacheWrite += tCacheW;
      totalOut += tOut;
      totalReasoning += tReason;
      totalRecords += records;
      bucketSessions += sessions;

      // Time-series point (hourly for 24h, daily otherwise)
      const ptKey = hourStart.length > 0 ? hourStart : day;
      if (ptKey.length > 0) {
        let pt = seriesMap.get(ptKey);
        if (pt === undefined) {
          pt = new UsageDailyPoint();
          pt.key = ptKey;
          if (hourStart.length >= 13) {
            const hh = hourStart.substring(11, 13);
            pt.label = `${day} ${hh}:00`;
            pt.shortLabel = `${hh}h`;
          } else {
            pt.label = day;
            pt.shortLabel = day.length >= 10 ? day.substring(5) : day;
          }
          seriesMap.set(ptKey, pt);
        }
        pt.costUsd += cost;
        pt.totalTokens += tokens;
        pt.records += records;
      }

      // Provider breakdown
      let pRow = provMap.get(prov);
      if (pRow === undefined) {
        pRow = new UsageBreakdownRow();
        pRow.id = `prov_${prov}`;
        pRow.provider = prov;
        pRow.label = prov.charAt(0).toUpperCase() + prov.substring(1);
        provMap.set(prov, pRow);
      }
      pRow.costUsd += cost;
      pRow.cacheSavingsUsd += savings;
      pRow.totalTokens += tokens;
      pRow.inputTokens += tIn;
      pRow.cachedInputTokens += tCacheR;
      pRow.cacheWriteTokens += tCacheW;
      pRow.outputTokens += tOut;
      pRow.reasoningTokens += tReason;
      pRow.records += records;

      // Model breakdown
      const mKey = `${prov}::${model}`;
      let mRow = modelMap.get(mKey);
      if (mRow === undefined) {
        mRow = new UsageBreakdownRow();
        mRow.id = `mod_${mKey}`;
        mRow.provider = prov;
        mRow.label = this.resolveModelDisplayName(model, prov);
        mRow.subLabel = prov.charAt(0).toUpperCase() + prov.substring(1);
        modelMap.set(mKey, mRow);
      }
      mRow.costUsd += cost;
      mRow.cacheSavingsUsd += savings;
      mRow.totalTokens += tokens;
      mRow.inputTokens += tIn;
      mRow.cachedInputTokens += tCacheR;
      mRow.cacheWriteTokens += tCacheW;
      mRow.outputTokens += tOut;
      mRow.reasoningTokens += tReason;
      mRow.records += records;
    }

    const totalTokens = totalIn + totalCached + totalCacheWrite + totalOut;
    this.usageTotalCostUsd = totalCost;
    this.usageCacheSavingsUsd = totalCacheSavings;
    this.usageTotalTokens = totalTokens;
    this.usageInputTokens = totalIn;
    this.usageCachedInputTokens = totalCached;
    this.usageCacheWriteTokens = totalCacheWrite;
    this.usageOutputTokens = totalOut;
    this.usageReasoningTokens = totalReasoning;
    this.usageTotalRecords = totalRecords;
    this.usageTotalSessions = distinctSessions > 0 ? distinctSessions : bucketSessions;

    const sortedSeries: UsageDailyPoint[] = [];
    seriesMap.forEach((pt: UsageDailyPoint) => sortedSeries.push(pt));
    sortedSeries.sort((a: UsageDailyPoint, b: UsageDailyPoint) => a.key.localeCompare(b.key));
    this.usageDailySeries = sortedSeries;

    const sortedProvs: UsageBreakdownRow[] = [];
    provMap.forEach((r: UsageBreakdownRow) => {
      r.sharePercent = totalCost > 0
        ? Math.round((r.costUsd / totalCost) * 100)
        : (totalTokens > 0 ? Math.round((r.totalTokens / totalTokens) * 100) : 0);
      sortedProvs.push(r);
    });
    sortedProvs.sort((a: UsageBreakdownRow, b: UsageBreakdownRow) =>
      b.costUsd !== a.costUsd ? b.costUsd - a.costUsd : b.totalTokens - a.totalTokens
    );
    this.usageProviderBreakdown = sortedProvs;

    const sortedModels: UsageBreakdownRow[] = [];
    modelMap.forEach((r: UsageBreakdownRow) => {
      r.sharePercent = totalCost > 0
        ? Math.round((r.costUsd / totalCost) * 100)
        : (totalTokens > 0 ? Math.round((r.totalTokens / totalTokens) * 100) : 0);
      sortedModels.push(r);
    });
    sortedModels.sort((a: UsageBreakdownRow, b: UsageBreakdownRow) =>
      b.costUsd !== a.costUsd ? b.costUsd - a.costUsd : b.totalTokens - a.totalTokens
    );
    this.usageModelBreakdown = sortedModels;

    // Enrich existing live rate-limit windows with real cost/tokens for matching providers (resetting unmatched to 0)
    const limitsCopy = this.usageLimits.slice();
    for (let i = 0; i < limitsCopy.length; i++) {
      const lim = limitsCopy[i];
      lim.costUsd = 0;
      lim.tokensMillions = 0;
      const driverKey = (lim.driverKind || lim.providerLabel).toLowerCase();
      provMap.forEach((pr: UsageBreakdownRow, pKey: string) => {
        if (driverKey.indexOf(pKey.toLowerCase()) >= 0 || pKey.toLowerCase().indexOf(driverKey) >= 0) {
          lim.costUsd = Number(pr.costUsd.toFixed(2));
          lim.tokensMillions = Number((pr.totalTokens / 1000000).toFixed(2));
        }
      });
    }
    this.usageLimits = limitsCopy;

    this.addDiagnostic(
      'info',
      'usage',
      `Hydrated usage (${this.usagePeriodDays}d): $${totalCost.toFixed(2)} · ${(totalTokens / 1000000).toFixed(2)}M tokens · ${sortedModels.length} model(s)`
    );
  }

  private buildPrFilterKey(filterState: string, projId: string, q: string): string {
    const rpcState = filterState === 'merged'
      ? 'merged'
      : filterState === 'closed'
        ? 'closed'
        : (filterState === 'open' || filterState === 'draft' ? 'open' : 'all');
    const draftFlag = filterState === 'draft' ? 'draft' : (filterState === 'open' ? 'hide' : '');
    return `${rpcState}|${draftFlag}|${projId}|${q}`;
  }

  private buildIssueFilterKey(filterState: string, projId: string, q: string): string {
    const rpcState = filterState === 'closed'
      ? 'closed'
      : (filterState === 'open' || filterState === 'in_progress' ? 'open' : 'all');
    return `${rpcState}|${projId}|${q}`;
  }

  async refreshPullRequests(
    filterState: 'all' | 'open' | 'draft' | 'merged' | 'closed' = this.prFilterState,
    forceRefresh: boolean = false
  ): Promise<void> {
    if (this.rpcClient === null || !this.rpcClient.isConnected()) {
      this.isLoadingPrs = false;
      return;
    }
    const rpcState = filterState === 'merged'
      ? 'merged'
      : filterState === 'closed'
        ? 'closed'
        : (filterState === 'open' || filterState === 'draft' ? 'open' : 'all');
    const q = this.prSearchQuery.trim();
    const projId = this.selectedProjectId;
    const filterKey = this.buildPrFilterKey(filterState, projId, q);
    const allCoveredKey = `all||${projId}|${q}`;
    const globalAllCoveredKey = `all|||${q}`;
    const now = Date.now();
    if (
      !forceRefresh &&
      this.pullRequests.length > 0 &&
      (this.lastPrFilterKey === filterKey || this.lastPrFilterKey === allCoveredKey || (q.length === 0 && this.lastPrFilterKey === globalAllCoveredKey)) &&
      now - this.lastPrFetchAt < PR_ISSUE_CACHE_FRESH_MS
    ) {
      return;
    }
    if (this.inflightPrFetch !== null && !forceRefresh && this.inflightPrFilterKey === filterKey) {
      return this.inflightPrFetch;
    }
    const seq = ++this.prFetchSeq;
    const envId = this.activeEnvironmentId;
    const isSilentBackground = !forceRefresh && this.pullRequests.length > 0;
    this.inflightPrFilterKey = filterKey;
    if (!isSilentBackground) {
      this.isLoadingPrs = true;
    }
    this.prError = '';
    const payload: Record<string, Object> = {};
    payload['state'] = rpcState;
    payload['limit'] = 60;
    if (filterState === 'draft') {
      const filters: Record<string, Object> = {};
      filters['draft'] = 'only';
      payload['filters'] = filters;
    } else if (filterState === 'open') {
      const filters: Record<string, Object> = {};
      filters['draft'] = 'hide';
      payload['filters'] = filters;
    }
    if (projId.length > 0) {
      payload['projectId'] = projId;
    }
    if (q.length > 0) {
      payload['query'] = q;
    }
    const task = (async (): Promise<void> => {
      try {
        const res = await this.rpcClient!.callRpc('pullRequests.list', payload, 15000);
        if (seq !== this.prFetchSeq || envId !== this.activeEnvironmentId) {
          return;
        }
        if (res !== null && typeof res === 'object') {
          this.applyRemotePullRequests(res as Record<string, Object>);
          this.lastPrFetchAt = Date.now();
          this.lastPrFilterKey = filterKey;
        }
      } catch (err) {
        if (seq !== this.prFetchSeq || envId !== this.activeEnvironmentId) {
          return;
        }
        const msg = err instanceof Error ? err.message : String(err);
        this.prError = msg;
        this.addDiagnostic('warn', 'pr', `pullRequests.list failed: ${msg}`);
      } finally {
        if (seq === this.prFetchSeq) {
          this.isLoadingPrs = false;
          this.inflightPrFetch = null;
          this.inflightPrFilterKey = '';
        }
      }
    })();
    this.inflightPrFetch = task;
    return task;
  }

  async refreshIssues(
    filterState: 'all' | 'open' | 'in_progress' | 'closed' = this.issueFilterState,
    forceRefresh: boolean = false
  ): Promise<void> {
    if (this.rpcClient === null || !this.rpcClient.isConnected()) {
      this.isLoadingIssues = false;
      return;
    }
    const rpcState = filterState === 'closed' ? 'closed' : (filterState === 'open' || filterState === 'in_progress' ? 'open' : 'all');
    const q = this.issueSearchQuery.trim();
    const projId = this.selectedProjectId;
    const filterKey = this.buildIssueFilterKey(filterState, projId, q);
    const allCoveredKey = `all|${projId}|${q}`;
    const globalAllCoveredKey = `all||${q}`;
    const now = Date.now();
    if (
      !forceRefresh &&
      this.issues.length > 0 &&
      (this.lastIssueFilterKey === filterKey || this.lastIssueFilterKey === allCoveredKey || (q.length === 0 && this.lastIssueFilterKey === globalAllCoveredKey)) &&
      now - this.lastIssueFetchAt < PR_ISSUE_CACHE_FRESH_MS
    ) {
      return;
    }
    if (this.inflightIssueFetch !== null && !forceRefresh && this.inflightIssueFilterKey === filterKey) {
      return this.inflightIssueFetch;
    }
    const seq = ++this.issueFetchSeq;
    const envId = this.activeEnvironmentId;
    const isSilentBackground = !forceRefresh && this.issues.length > 0;
    this.inflightIssueFilterKey = filterKey;
    if (!isSilentBackground) {
      this.isLoadingIssues = true;
    }
    this.issueError = '';
    const payload: Record<string, Object> = {};
    payload['state'] = rpcState;
    payload['limit'] = 60;
    if (projId.length > 0) {
      payload['projectId'] = projId;
    }
    if (q.length > 0) {
      payload['query'] = q;
    }
    if (forceRefresh) {
      payload['refresh'] = true;
    }
    const task = (async (): Promise<void> => {
      try {
        const res = await this.rpcClient!.callRpc('issues.list', payload, 15000);
        if (seq !== this.issueFetchSeq || envId !== this.activeEnvironmentId) {
          return;
        }
        if (res !== null && typeof res === 'object') {
          this.applyRemoteIssues(res as Record<string, Object>);
          this.lastIssueFetchAt = Date.now();
          this.lastIssueFilterKey = filterKey;
        }
      } catch (err) {
        if (seq !== this.issueFetchSeq || envId !== this.activeEnvironmentId) {
          return;
        }
        const msg = err instanceof Error ? err.message : String(err);
        this.issueError = msg;
        this.addDiagnostic('warn', 'issues', `issues.list failed: ${msg}`);
      } finally {
        if (seq === this.issueFetchSeq) {
          this.isLoadingIssues = false;
          this.inflightIssueFetch = null;
          this.inflightIssueFilterKey = '';
        }
      }
    })();
    this.inflightIssueFetch = task;
    return task;
  }

  async loadPullRequestDetail(pr: PullRequestItem): Promise<void> {
    if (this.rpcClient === null || !this.rpcClient.isConnected() || pr.projectId.length === 0 || pr.repo.length === 0 || pr.number <= 0) {
      return;
    }
    const seq = ++this.prDetailSeq;
    const envId = this.activeEnvironmentId;
    this.isLoadingPrDetail = true;
    try {
      const payload: Record<string, Object> = {};
      payload['projectId'] = pr.projectId;
      if (pr.host.length > 0) {
        payload['host'] = pr.host;
      }
      payload['repository'] = pr.repo;
      payload['number'] = pr.number;
      const res = await this.rpcClient.callRpc('pullRequests.detail', payload, 12000);
      if (seq !== this.prDetailSeq || envId !== this.activeEnvironmentId) {
        return;
      }
      if (res !== null && typeof res === 'object') {
        const obj = res as Record<string, Object>;
        const detail = this.obj(obj, 'pullRequest');
        const src = Object.keys(detail).length > 0 ? detail : obj;
        const body = this.str(src, 'body');
        if (body.length > 0) {
          pr.body = body;
        }
        if (typeof src['additions'] === 'number') {
          pr.additions = src['additions'] as number;
        }
        if (typeof src['deletions'] === 'number') {
          pr.deletions = src['deletions'] as number;
        }
        if (typeof src['changedFiles'] === 'number') {
          pr.changedFilesCount = src['changedFiles'] as number;
        } else if (typeof src['changedFilesCount'] === 'number') {
          pr.changedFilesCount = src['changedFilesCount'] as number;
        }
        const mergeability = this.str(src, 'mergeability');
        if (mergeability.length > 0) {
          pr.mergeability = mergeability;
        }
        const revDec = this.str(src, 'reviewDecision');
        if (revDec.length > 0) {
          pr.reviewDecision = revDec;
        }
        const parsedComments: ReviewComment[] = [];
        const rawComments = src['comments'] ?? obj['comments'];
        if (Array.isArray(rawComments)) {
          const cList = rawComments as Object[];
          for (let i = 0; i < cList.length; i++) {
            const co = cList[i] as Record<string, Object>;
            const c = new ReviewComment();
            c.id = this.str(co, 'id') || `prc-${i}`;
            const authorObj = this.obj(co, 'author');
            c.author = this.str(authorObj, 'login') || this.str(authorObj, 'name') || this.str(co, 'author') || 'User';
            c.body = this.str(co, 'body');
            c.createdAt = this.formatRelativeTime(this.str(co, 'createdAt') || this.str(co, 'updatedAt'));
            if (c.body.length > 0) {
              parsedComments.push(c);
            }
          }
        }
        // Merge formal PR reviews (Approve / Request Changes / Commented)
        const rawReviews = src['reviews'] ?? obj['reviews'];
        if (Array.isArray(rawReviews)) {
          const rList = rawReviews as Object[];
          for (let i = 0; i < rList.length; i++) {
            const ro = rList[i] as Record<string, Object>;
            const rState = this.str(ro, 'state');
            const rBody = this.str(ro, 'body');
            if (rBody.length === 0 && rState.length === 0) {
              continue;
            }
            const c = new ReviewComment();
            c.id = this.str(ro, 'id') || `prr-${i}`;
            const authorObj = this.obj(ro, 'author');
            const who = this.str(authorObj, 'login') || this.str(authorObj, 'name') || this.str(ro, 'author') || 'Reviewer';
            c.author = rState.length > 0 ? `${who} · ${rState}` : who;
            c.body = rBody.length > 0 ? rBody : `[${rState}]`;
            c.createdAt = this.formatRelativeTime(this.str(ro, 'submittedAt') || this.str(ro, 'createdAt'));
            parsedComments.push(c);
          }
        }
        if (parsedComments.length > 0 || Array.isArray(rawComments) || Array.isArray(rawReviews)) {
          pr.comments = parsedComments;
          pr.commentsCount = parsedComments.length;
        }
      }
    } catch (err) {
      this.addDiagnostic('warn', 'pr', `pullRequests.detail failed: ${String(err)}`);
    } finally {
      if (seq === this.prDetailSeq) {
        this.isLoadingPrDetail = false;
      }
    }
  }

  async loadIssueDetail(iss: IssueItem): Promise<void> {
    if (this.rpcClient === null || !this.rpcClient.isConnected() || iss.projectId.length === 0 || iss.scope.length === 0 || iss.key.length === 0) {
      return;
    }
    const seq = ++this.issueDetailSeq;
    const envId = this.activeEnvironmentId;
    this.isLoadingIssueDetail = true;
    try {
      const payload: Record<string, Object> = {};
      payload['projectId'] = iss.projectId;
      payload['tracker'] = iss.tracker;
      if (iss.host.length > 0) {
        payload['host'] = iss.host;
      }
      payload['scope'] = iss.scope;
      payload['key'] = iss.key;
      const res = await this.rpcClient.callRpc('issues.detail', payload, 12000);
      if (seq !== this.issueDetailSeq || envId !== this.activeEnvironmentId) {
        return;
      }
      if (res !== null && typeof res === 'object') {
        const obj = res as Record<string, Object>;
        const detail = this.obj(obj, 'issue');
        const src = Object.keys(detail).length > 0 ? detail : obj;
        const body = this.str(src, 'body') || this.str(src, 'description');
        if (body.length > 0) {
          iss.body = body;
        }
        const rawComments = src['comments'] ?? obj['comments'];
        if (Array.isArray(rawComments)) {
          const parsedComments: ReviewComment[] = [];
          const cList = rawComments as Object[];
          for (let i = 0; i < cList.length; i++) {
            const co = cList[i] as Record<string, Object>;
            const c = new ReviewComment();
            c.id = this.str(co, 'id') || `issc-${i}`;
            const authorObj = this.obj(co, 'author');
            c.author = this.str(authorObj, 'login') || this.str(authorObj, 'name') || this.str(co, 'author') || 'User';
            c.body = this.str(co, 'body');
            c.createdAt = this.formatRelativeTime(this.str(co, 'createdAt'));
            if (c.body.length > 0) {
              parsedComments.push(c);
            }
          }
          iss.comments = parsedComments;
          iss.commentsCount = parsedComments.length;
        }
      }
    } catch (err) {
      this.addDiagnostic('warn', 'issues', `issues.detail failed: ${String(err)}`);
    } finally {
      if (seq === this.issueDetailSeq) {
        this.isLoadingIssueDetail = false;
      }
    }
  }

  private applyRemotePullRequests(raw: Record<string, Object>, fromDiskCache: boolean = false): void {
    const rawItems = raw['entries'] ?? raw['pullRequests'] ?? raw['items'] ?? raw['prs'];
    const rawProviders = raw['providers'];
    const rawErrors = raw['errors'];

    // Surface provider status / errors cleanly when 0 PRs exist
    const hints: string[] = [];
    if (Array.isArray(rawProviders)) {
      const pList = rawProviders as Object[];
      for (let i = 0; i < pList.length; i++) {
        const po = pList[i] as Record<string, Object>;
        const host = this.str(po, 'host');
        const configured = po['configured'] === true;
        const detail = this.str(po, 'detail');
        if (!configured) {
          hints.push(detail.length > 0 ? `${host}: ${detail}` : I18n.text(`${host} 未登录 GitHub/Git 凭证`, `${host} not signed in`));
        }
      }
    }
    if (Array.isArray(rawErrors)) {
      const eList = rawErrors as Object[];
      for (let i = 0; i < Math.min(3, eList.length); i++) {
        const eo = eList[i] as Record<string, Object>;
        const msg = this.str(eo, 'message');
        if (msg.length > 0) {
          hints.push(`${this.str(eo, 'projectTitle')}: ${msg}`);
        }
      }
    }
    this.prStatusHint = hints.join(' · ');

    if (!Array.isArray(rawItems)) {
      return;
    }
    const prevById = new Map<string, PullRequestItem>();
    for (let i = 0; i < this.pullRequests.length; i++) {
      prevById.set(this.pullRequests[i].id, this.pullRequests[i]);
    }
    const list = rawItems as Object[];
    const parsed: PullRequestItem[] = [];
    for (let i = 0; i < list.length; i++) {
      const r = list[i] as Record<string, Object>;
      const host = this.str(r, 'host');
      const numberVal = typeof r['number'] === 'number' ? (r['number'] as number) : (i + 1);
      const repo = this.str(r, 'repository') || this.str(r, 'repo') || this.str(r, 'projectTitle');
      const id = this.str(r, 'id') || `${host}_${repo}_${numberVal}`;
      // In-place @ObservedV2 reuse: mutate existing item instead of recreating row objects!
      const prev = prevById.get(id);
      const pr = prev !== undefined ? prev : new PullRequestItem();
      pr.projectId = this.str(r, 'projectId');
      pr.host = host;
      pr.provider = this.str(r, 'provider') || 'github';
      pr.number = numberVal;
      pr.repo = repo;
      pr.id = id;
      pr.title = this.str(r, 'title') || `PR #${pr.number}`;
      const authorObj = this.obj(r, 'author');
      pr.author = this.str(authorObj, 'login') || this.str(authorObj, 'name') || this.str(r, 'author');
      pr.isDraft = r['isDraft'] === true;
      const rawSt = this.str(r, 'state').toLowerCase();
      // Merged / Closed always take precedence over isDraft (GitHub keeps isDraft=true on closed drafts)
      pr.state = rawSt === 'merged'
        ? 'merged'
        : rawSt === 'closed'
          ? 'closed'
          : (pr.isDraft ? 'draft' : 'open');
      pr.mergeability = this.str(r, 'mergeability') || 'unknown';
      pr.branch = this.str(r, 'headBranch') || this.str(r, 'headRefName') || this.str(r, 'branch');
      pr.baseBranch = this.str(r, 'baseBranch') || this.str(r, 'baseRefName') || 'main';
      const checks = (this.str(r, 'checksState') || this.str(r, 'checksStatus')).toLowerCase();
      if (checks === 'passing' || checks === 'success') {
        pr.checksStatus = 'passing';
      } else if (
        checks === 'failing' || checks === 'failure' || checks === 'error' ||
        checks === 'cancelled' || checks === 'timed_out' || checks === 'action_required'
      ) {
        pr.checksStatus = 'failing';
      } else if (
        checks === 'pending' || checks === 'running' || checks === 'in_progress' ||
        checks === 'queued' || checks === 'waiting'
      ) {
        pr.checksStatus = 'pending';
      } else {
        pr.checksStatus = 'none';
      }
      pr.reviewDecision = this.str(r, 'reviewDecision');
      pr.additions = typeof r['additions'] === 'number' ? (r['additions'] as number) : pr.additions;
      pr.deletions = typeof r['deletions'] === 'number' ? (r['deletions'] as number) : pr.deletions;
      pr.changedFilesCount = typeof r['changedFiles'] === 'number' ? (r['changedFiles'] as number) : pr.changedFilesCount;
      pr.updatedAt = this.formatRelativeTime(this.str(r, 'updatedAt'));
      const incomingBody = this.str(r, 'body');
      if (incomingBody.length > 0) {
        pr.body = incomingBody;
      }
      pr.url = this.str(r, 'url');
      const incomingThreadId = this.str(r, 'threadId');
      if (incomingThreadId.length > 0) {
        pr.linkedThreadId = incomingThreadId;
      }
      const rawLabels = r['labels'];
      if (Array.isArray(rawLabels)) {
        const lbls: string[] = [];
        for (let l = 0; l < (rawLabels as Object[]).length; l++) {
          const lo = (rawLabels as Object[])[l];
          const name = typeof lo === 'string' ? lo : this.str(lo as Record<string, Object>, 'name');
          if (name.length > 0) {
            lbls.push(name);
          }
        }
        pr.labels = lbls;
      }
      parsed.push(pr);
    }
    this.pullRequests = parsed;
    this.cachedPrRef = null;
    let selected: PullRequestItem | null = null;
    for (let i = 0; i < parsed.length; i++) {
      if (parsed[i].id === this.selectedPrId) {
        selected = parsed[i];
        break;
      }
    }
    if (selected === null) {
      if (parsed.length > 0) {
        this.selectedPrId = parsed[0].id;
        selected = parsed[0];
      } else {
        this.selectedPrId = '';
      }
    }
    // Only auto-fetch PR detail when detail pane is actually visible (never waste an extra RPC on mobile list view!)
    if (!fromDiskCache && selected !== null && this.activeTab === 'pullRequests' && (this.mobileDetailOpen || this.isSplitViewport)) {
      this.loadPullRequestDetail(selected).catch((_e: Error) => {});
    }
    if (!fromDiskCache && this.prSearchQuery.trim().length === 0 && this.activeEnvironmentId.length > 0 && (this.selectedProjectId.length === 0 || parsed.length > 0)) {
      this.diskCache.savePullRequestsCache(this.activeEnvironmentId, this.prFilterState, raw).catch((_e: Error) => {});
    }
    this.addDiagnostic('info', 'pr', `Hydrated ${parsed.length} ${fromDiskCache ? 'cached' : 'live'} pull request(s)`);
  }

  private applyRemoteIssues(raw: Record<string, Object>, fromDiskCache: boolean = false): void {
    const rawItems = raw['entries'] ?? raw['issues'] ?? raw['items'];
    const rawTrackers = raw['trackers'];
    const rawErrors = raw['errors'];

    const hints: string[] = [];
    if (Array.isArray(rawTrackers)) {
      const tList = rawTrackers as Object[];
      for (let i = 0; i < tList.length; i++) {
        const to = tList[i] as Record<string, Object>;
        const host = this.str(to, 'host') || this.str(to, 'tracker') || this.str(to, 'kind');
        const configured = to['configured'] === true;
        const detail = this.str(to, 'detail');
        if (!configured && host.length > 0) {
          hints.push(detail.length > 0 ? `${host}: ${detail}` : I18n.text(`${host} 未配置追踪器`, `${host} not configured`));
        }
      }
    }
    if (Array.isArray(rawErrors)) {
      const eList = rawErrors as Object[];
      for (let i = 0; i < Math.min(3, eList.length); i++) {
        const eo = eList[i] as Record<string, Object>;
        const msg = this.str(eo, 'message');
        if (msg.length > 0) {
          hints.push(`${this.str(eo, 'projectTitle')}: ${msg}`);
        }
      }
    }
    this.issueStatusHint = hints.join(' · ');

    if (!Array.isArray(rawItems)) {
      return;
    }
    const prevById = new Map<string, IssueItem>();
    for (let i = 0; i < this.issues.length; i++) {
      prevById.set(this.issues[i].id, this.issues[i]);
    }
    const list = rawItems as Object[];
    const parsed: IssueItem[] = [];
    for (let i = 0; i < list.length; i++) {
      const r = list[i] as Record<string, Object>;
      const scope = this.str(r, 'scope');
      const tr = this.str(r, 'tracker').toLowerCase();
      const tracker: 'github' | 'linear' | 'jira' = tr === 'linear' ? 'linear' : (tr === 'jira' ? 'jira' : 'github');
      const key = this.str(r, 'key') || this.str(r, 'identifier') || `${typeof r['number'] === 'number' ? (r['number'] as number) : i}`;
      const id = this.str(r, 'id') || `${tracker}_${scope}_${key}`;
      // In-place @ObservedV2 reuse: mutate existing IssueItem instead of recreating list objects!
      const prev = prevById.get(id);
      const iss = prev !== undefined ? prev : new IssueItem();
      iss.projectId = this.str(r, 'projectId');
      iss.host = this.str(r, 'host');
      iss.scope = scope;
      iss.tracker = tracker;
      iss.key = key;
      iss.displayKey = this.str(r, 'displayKey') || (iss.key.startsWith('#') || iss.key.indexOf('-') > 0 ? iss.key : `#${iss.key}`);
      iss.id = id;
      iss.title = this.str(r, 'title') || 'Untitled Issue';
      iss.repo = iss.scope || this.str(r, 'repo') || this.str(r, 'projectTitle') || this.str(r, 'projectName');
      const incomingThreadId = this.str(r, 'threadId');
      if (incomingThreadId.length > 0) {
        iss.linkedThreadId = incomingThreadId;
      }
      const st = this.str(r, 'state').toLowerCase();
      iss.state = st === 'closed' || st === 'done' || st === 'completed' || st === 'cancelled' ? 'closed'
        : (st === 'in_progress' || st === 'started' ? 'in_progress' : 'open');
      const authorObj = this.obj(r, 'author');
      iss.author = this.str(authorObj, 'login') || this.str(authorObj, 'name') || this.str(r, 'author');
      const incomingCommentsCount = typeof r['commentCount'] === 'number' ? (r['commentCount'] as number) : 0;
      iss.commentsCount = Math.max(incomingCommentsCount, iss.comments.length);
      iss.updatedAt = this.formatRelativeTime(this.str(r, 'updatedAt'));
      const incomingBody = this.str(r, 'body') || this.str(r, 'description');
      if (incomingBody.length > 0) {
        iss.body = incomingBody;
      }
      iss.url = this.str(r, 'url');
      const rawLabels = r['labels'];
      if (Array.isArray(rawLabels)) {
        const lbls: string[] = [];
        for (let l = 0; l < (rawLabels as Object[]).length; l++) {
          const lo = (rawLabels as Object[])[l];
          const name = typeof lo === 'string' ? lo : this.str(lo as Record<string, Object>, 'name');
          if (name.length > 0) {
            lbls.push(name);
          }
        }
        iss.labels = lbls;
      }
      // If open issue has an active linked thread, surface as in_progress
      if (iss.state === 'open' && iss.linkedThreadId.length > 0) {
        iss.state = 'in_progress';
      }
      parsed.push(iss);
    }
    this.issues = parsed;
    this.cachedIssueRef = null;
    let selected: IssueItem | null = null;
    for (let i = 0; i < parsed.length; i++) {
      if (parsed[i].id === this.selectedIssueId) {
        selected = parsed[i];
        break;
      }
    }
    if (selected === null) {
      if (parsed.length > 0) {
        this.selectedIssueId = parsed[0].id;
        selected = parsed[0];
      } else {
        this.selectedIssueId = '';
      }
    }
    if (!fromDiskCache && selected !== null && this.activeTab === 'issues' && (this.mobileDetailOpen || this.isSplitViewport)) {
      this.loadIssueDetail(selected).catch((_e: Error) => {});
    }
    if (!fromDiskCache && this.issueSearchQuery.trim().length === 0 && this.activeEnvironmentId.length > 0 && (this.selectedProjectId.length === 0 || parsed.length > 0)) {
      this.diskCache.saveIssuesCache(this.activeEnvironmentId, this.issueFilterState, raw).catch((_e: Error) => {});
    }
    this.addDiagnostic('info', 'issues', `Hydrated ${parsed.length} ${fromDiskCache ? 'cached' : 'live'} issue(s)`);
  }

  private hydrateProjectWorkspace(projectId: string, worktreePath: string): void {
    if (this.rpcClient === null || !this.rpcClient.isConnected()) {
      return;
    }
    const cwd = worktreePath.length > 0 ? worktreePath : this.resolveProjectPath(projectId);
    if (cwd.length > 0) {
      const gitPayload: Record<string, Object> = {};
      gitPayload['cwd'] = cwd;
      this.rpcClient.callRpc('git.status', gitPayload, 8000).then((res: Object | null) => {
        if (res !== null && typeof res === 'object') {
          const obj = res as Record<string, Object>;
          const nextGit = new GitStatusInfo();
          nextGit.branch = this.str(obj, 'branch') || 'main';
          nextGit.upstream = this.str(obj, 'upstream') || `origin/${nextGit.branch}`;
          nextGit.ahead = typeof obj['ahead'] === 'number' ? (obj['ahead'] as number) : 0;
          nextGit.behind = typeof obj['behind'] === 'number' ? (obj['behind'] as number) : 0;
          const staged = obj['stagedFiles'] ?? obj['staged'];
          if (Array.isArray(staged)) {
            nextGit.stagedFiles = (staged as Object[]).map((x: Object) => typeof x === 'string' ? x : this.str(x as Record<string, Object>, 'path'));
          }
          const unstaged = obj['unstagedFiles'] ?? obj['modified'] ?? obj['unstaged'];
          if (Array.isArray(unstaged)) {
            nextGit.unstagedFiles = (unstaged as Object[]).map((x: Object) => typeof x === 'string' ? x : this.str(x as Record<string, Object>, 'path'));
          }
          const untracked = obj['untrackedFiles'] ?? obj['untracked'];
          if (Array.isArray(untracked)) {
            nextGit.untrackedFiles = (untracked as Object[]).map((x: Object) => typeof x === 'string' ? x : this.str(x as Record<string, Object>, 'path'));
          }
          this.gitStatus = nextGit;
        }
      }).catch((_e: Error) => {});
    }

    if (cwd.length > 0) {
      const filesPayload: Record<string, Object> = {};
      filesPayload['cwd'] = cwd;
      this.rpcClient.callRpc('projects.listEntries', filesPayload, 8000).then((res: Object | null) => {
        if (res !== null && typeof res === 'object') {
          const obj = res as Record<string, Object>;
          const rawEntries = obj['entries'] ?? obj['files'];
          if (Array.isArray(rawEntries)) {
            const list = rawEntries as Object[];
            const parsed: FileEntry[] = [];
            const limit = Math.min(list.length, 200);
            for (let i = 0; i < limit; i++) {
              const raw = list[i];
              const fe = new FileEntry();
              if (typeof raw === 'string') {
                fe.path = raw;
                const slash = raw.lastIndexOf('/');
                fe.name = slash >= 0 ? raw.substring(slash + 1) : raw;
                fe.depth = raw.split('/').length - 1;
              } else if (raw !== null && typeof raw === 'object') {
                const ro = raw as Record<string, Object>;
                fe.path = this.str(ro, 'path') || this.str(ro, 'relativePath');
                const slash = fe.path.lastIndexOf('/');
                fe.name = this.str(ro, 'name') || (slash >= 0 ? fe.path.substring(slash + 1) : fe.path);
                const k = this.str(ro, 'kind').toLowerCase();
                fe.isDir = ro['isDir'] === true || k === 'directory' || this.str(ro, 'type') === 'directory';
                fe.size = typeof ro['size'] === 'number' ? (ro['size'] as number) : 0;
                fe.depth = fe.path.split('/').length - 1;
              }
              if (fe.path.length > 0) {
                parsed.push(fe);
              }
            }
            if (parsed.length > 0) {
              this.files = parsed;
            }
          }
        }
      }).catch((_e: Error) => {});
    }
  }

  private resolveProjectPath(projectId: string): string {
    const p = this.findProjectById(projectId);
    return p !== null ? p.path : '';
  }

  private formatBytesShort(bytes: number): string {
    if (bytes >= 1024 * 1024) {
      return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
    }
    if (bytes >= 1024) {
      return `${Math.round(bytes / 1024)} KB`;
    }
    return `${bytes} B`;
  }

  retryLoadCurrentThread(): void {
    const tid = this.selectedThreadId;
    if (tid.length === 0) {
      return;
    }
    this.threadLoadError = '';
    this.threadLoadProgressText = '';
    if (this.rpcClient === null || !this.rpcClient.isConnected()) {
      this.isLoadingThread = true;
      const env = this.activeEnvironment();
      if (env !== null) {
        this.connectToEnvironment(env);
      } else {
        this.isLoadingThread = false;
        this.threadLoadError = I18n.text('主机尚未连接，请先检查网络连接', 'Host is not connected');
      }
      return;
    }
    this.subscribeRemoteThread(tid);
  }

  private hasStaleActiveTimeline(threadId: string): boolean {
    if (this.pendingDeltaFrames.size > 0) {
      let hasForThread = false;
      this.pendingDeltaFrames.forEach((entry: PendingTextDelta) => {
        if (entry.threadId === threadId && !entry.done) {
          hasForThread = true;
        }
      });
      if (hasForThread) {
        return true;
      }
    }
    const list = this.messagesByThread.get(threadId);
    if (list === undefined || list.length === 0) {
      return false;
    }
    const startIdx = Math.max(0, list.length - 12);
    for (let i = list.length - 1; i >= startIdx; i--) {
      const m = list[i];
      if (m.isStreaming || (m.kind === 'run_duration' && m.runIsActive)) {
        return true;
      }
    }
    return false;
  }

  private isThreadRunActiveStatus(status: ThreadStatus): boolean {
    return status === 'working' || status === 'attention';
  }

  private ensureActiveThreadStaleWatchdog(): void {
    if (this.activeThreadStaleWatchdog !== -1) {
      return;
    }
    this.activeThreadStaleWatchdog = setInterval(() => {
      const tid = this.selectedThreadId;
      if (
        tid.length === 0 ||
        (!this.mobileDetailOpen && !this.isSplitViewport) ||
        this.rpcClient === null ||
        !this.rpcClient.isConnected()
      ) {
        this.activeThreadStaleWatchdog = this.clearIntervalTimer(this.activeThreadStaleWatchdog);
        return;
      }
      if (this.isLoadingThread || this.pendingSelectWorkTimer !== -1 || this.threadStreamExitRetryTimer !== -1) {
        return;
      }
      const th = this.threadsById.get(tid) ?? this.allThreadsById.get(tid);
      const timelineActive = this.hasStaleActiveTimeline(tid);
      const threadActive = th !== undefined && this.isThreadRunActiveStatus(th.status);
      if (!timelineActive && !threadActive) {
        return;
      }
      const streamMissing = this.threadStreamId.length === 0 || this.threadStreamThreadId !== tid;
      const silentMs = Date.now() - this.lastThreadStreamFrameAtMs;
      if (streamMissing) {
        this.addDiagnostic('warn', 'sync', `Watchdog detected missing thread stream for ${tid} — re-subscribing & resyncing`);
        this.openThreadWsSubscription(tid, true);
        this.scheduleThreadResync(tid, true);
        return;
      }
      // If shell already knows thread finished (neither working nor attention/approval) while timeline still shows
      // active streaming/timer, reconcile once per sequence (never loop every 4s on identical server state)!
      if (!threadActive && timelineActive && silentMs > 2500) {
        const curSeq = this.threadSequenceById.get(tid) ?? 0;
        const alreadyReconciledSeq = this.lastStaleReconciledSeqByThread.get(tid) ?? -1;
        if (curSeq === 0 || curSeq !== alreadyReconciledSeq) {
          this.lastStaleReconciledSeqByThread.set(tid, curSeq);
          this.lastThreadStreamFrameAtMs = Date.now();
          this.addDiagnostic('warn', 'sync', `Watchdog detected stale streaming timeline on idle thread ${tid} — forcing HTTP resync`);
          this.scheduleThreadResync(tid, true);
        }
        return;
      }
      // Self-healing safety net: if a working thread gets zero stream frames for 15s while connected, pull authoritative snapshot
      if (th !== undefined && th.status === 'working' && silentMs >= 15000) {
        this.lastThreadStreamFrameAtMs = Date.now();
        this.addDiagnostic('info', 'sync', `Active thread silent for ${Math.round(silentMs / 1000)}s — running silent snapshot reconciliation`);
        this.scheduleThreadResync(tid, true);
      }
    }, 4000);
  }

  private reconcileSelectedThreadIfStale(
    threadId: string,
    threadStatus: ThreadStatus,
    updatedAtAdvanced: boolean = false
  ): void {
    if (
      threadId.length === 0 ||
      this.selectedThreadId !== threadId ||
      (!this.mobileDetailOpen && !this.isSplitViewport) ||
      this.rpcClient === null ||
      !this.rpcClient.isConnected() ||
      this.isLoadingThread ||
      this.pendingSelectWorkTimer !== -1 ||
      this.threadStreamExitRetryTimer !== -1
    ) {
      return;
    }
    const streamMissing = this.threadStreamId.length === 0 || this.threadStreamThreadId !== threadId;
    if (streamMissing) {
      this.openThreadWsSubscription(threadId, true);
      this.scheduleThreadResync(threadId, true);
      return;
    }
    const staleActive = this.hasStaleActiveTimeline(threadId);
    if (!this.isThreadRunActiveStatus(threadStatus) && staleActive) {
      const curSeq = this.threadSequenceById.get(threadId) ?? 0;
      const alreadyReconciledSeq = this.lastStaleReconciledSeqByThread.get(threadId) ?? -1;
      if (curSeq === 0 || curSeq !== alreadyReconciledSeq) {
        this.lastStaleReconciledSeqByThread.set(threadId, curSeq);
        this.lastThreadStreamFrameAtMs = Date.now();
        this.addDiagnostic('info', 'sync', `Shell marked open thread ${threadId} ${threadStatus} while timeline still active — forcing resync`);
        this.scheduleThreadResync(threadId, true);
      }
      return;
    }
    if (updatedAtAdvanced && Date.now() - this.lastThreadStreamFrameAtMs > 2500) {
      this.scheduleThreadResync(threadId, true);
    }
  }

  private recoverSelectedThreadSyncOnResume(): void {
    const tid = this.selectedThreadId;
    if (
      tid.length === 0 ||
      (!this.mobileDetailOpen && !this.isSplitViewport) ||
      this.rpcClient === null ||
      !this.rpcClient.isConnected() ||
      this.isLoadingThread ||
      this.pendingSelectWorkTimer !== -1 ||
      this.threadStreamExitRetryTimer !== -1
    ) {
      return;
    }
    const streamMissing = this.threadStreamId.length === 0 || this.threadStreamThreadId !== tid;
    if (streamMissing) {
      this.openThreadWsSubscription(tid, true);
      this.scheduleThreadResync(tid, true);
      return;
    }
    this.ensureActiveThreadStaleWatchdog();
    const th = this.threadsById.get(tid) ?? this.allThreadsById.get(tid);
    const isActiveStatus = th !== undefined && this.isThreadRunActiveStatus(th.status);
    if (isActiveStatus || this.hasStaleActiveTimeline(tid) || Date.now() - this.lastThreadStreamFrameAtMs > 6000) {
      this.scheduleThreadResync(tid, true);
    }
  }

  private handleRemoteStreamExit(requestId: string, reason: string): void {
    const epoch = this.connectionEpoch;
    if (requestId === this.threadStreamId) {
      const tid = this.threadStreamThreadId.length > 0 ? this.threadStreamThreadId : this.selectedThreadId;
      this.threadStreamId = '';
      this.threadStreamAcked = false;
      this.threadResumeFallbackTimer = this.clearTimer(this.threadResumeFallbackTimer);
      this.addDiagnostic('warn', 'sync', `Thread stream exited (${reason}) for ${tid} — recovering`);
      if (
        tid.length > 0 &&
        this.selectedThreadId === tid &&
        (this.mobileDetailOpen || this.isSplitViewport) &&
        this.rpcClient !== null &&
        this.rpcClient.isConnected() &&
        this.threadStreamExitRetryTimer === -1
      ) {
        const delayMs = Math.min(3000, 400 * Math.pow(2, Math.min(3, this.threadStreamExitRetries)));
        this.threadStreamExitRetries++;
        this.threadStreamExitRetryTimer = setTimeout(() => {
          this.threadStreamExitRetryTimer = -1;
          if (
            epoch !== this.connectionEpoch ||
            this.selectedThreadId !== tid ||
            this.rpcClient === null ||
            !this.rpcClient.isConnected()
          ) {
            return;
          }
          this.openThreadWsSubscription(tid, true);
          this.scheduleThreadResync(tid, true);
        }, delayMs);
      }
      return;
    }
    if (requestId === this.shellStreamId) {
      this.shellStreamId = '';
      this.shellStreamAcked = false;
      this.shellResumeFallbackTimer = this.clearTimer(this.shellResumeFallbackTimer);
      this.addDiagnostic('warn', 'sync', `Shell stream exited (${reason}) — recovering`);
      if (
        this.rpcClient !== null &&
        this.rpcClient.isConnected() &&
        this.shellStreamExitRetryTimer === -1
      ) {
        const delayMs = Math.min(4000, 500 * Math.pow(2, Math.min(3, this.shellStreamExitRetries)));
        this.shellStreamExitRetries++;
        this.shellStreamExitRetryTimer = setTimeout(() => {
          this.shellStreamExitRetryTimer = -1;
          if (epoch !== this.connectionEpoch || this.rpcClient === null || !this.rpcClient.isConnected()) {
            return;
          }
          const shellSubPayload: Record<string, Object> = {};
          if (this.shellSequence > 0) {
            shellSubPayload['afterSequence'] = this.shellSequence;
            if (this.shellEventLogId.length > 0) {
              shellSubPayload['eventLogId'] = this.shellEventLogId;
            }
            shellSubPayload['httpSnapshotFallback'] = true;
          }
          this.shellStreamId = this.rpcClient.subscribeStream('orchestration.subscribeShell', shellSubPayload);
          this.scheduleShellResync(true);
        }, delayMs);
      }
      return;
    }
    if (requestId === this.terminalStreamId) {
      this.terminalStreamId = '';
    } else if (requestId === this.localServersStreamId) {
      this.localServersStreamId = '';
    } else if (requestId === this.projectClonesStreamId) {
      this.projectClonesStreamId = '';
    }
  }

  private openThreadWsSubscription(threadId: string, useAfterSequence: boolean): void {
    if (this.rpcClient === null || !this.rpcClient.isConnected() || threadId.length === 0) {
      return;
    }
    if (this.threadStreamId.length > 0) {
      this.rpcClient.unsubscribeStream(this.threadStreamId);
      this.threadStreamId = '';
    }
    this.threadResumeFallbackTimer = this.clearTimer(this.threadResumeFallbackTimer);
    this.threadStreamExitRetryTimer = this.clearTimer(this.threadStreamExitRetryTimer);
    this.threadStreamAcked = false;
    this.lastThreadStreamFrameAtMs = Date.now();

    const cachedSeq = this.threadSequenceById.get(threadId) ?? 0;
    const cachedLogId = this.threadEventLogIdById.get(threadId) ?? '';
    const subPayload: Record<string, Object> = {};
    subPayload['threadId'] = threadId;
    subPayload['acceptTextDeltas'] = true;
    subPayload['requestCompletionMarker'] = true;
    // Keep any server fallback snapshot bounded (~200KB) unless user explicitly expanded full history!
    const keepBounded = this.hasMoreHistoryByThread.get(threadId) !== false || (!this.windowShowAll && this.windowAnchorItemId.length === 0);
    if (keepBounded) {
      subPayload['acceptBoundedSnapshot'] = true;
      subPayload['acceptPrunedOffWindowMessages'] = true;
    }
    // Protocol v2 uses `afterSequence` alone (no `eventLogId` exists in `OrchestrationV2ThreadDetailSnapshot`)!
    if (useAfterSequence && cachedSeq > 0) {
      subPayload['afterSequence'] = cachedSeq;
      if (cachedLogId.length > 0) {
        subPayload['eventLogId'] = cachedLogId;
      }
    }
    this.threadStreamThreadId = threadId;
    this.threadStreamId = this.rpcClient.subscribeStream('orchestration.subscribeThread', subPayload);
    this.ensureActiveThreadStaleWatchdog();

    // Resume safety net (mirrors shellResumeFallbackTimer): if subscribeThread yields zero frames
    // within 2.2s after attach/reconnect, force an authoritative HTTP snapshot sync so live state never stalls!
    const epoch = this.connectionEpoch;
    this.threadResumeFallbackTimer = setTimeout(() => {
      this.threadResumeFallbackTimer = -1;
      if (
        epoch !== this.connectionEpoch ||
        this.threadStreamAcked ||
        this.selectedThreadId !== threadId ||
        this.rpcClient === null ||
        !this.rpcClient.isConnected()
      ) {
        return;
      }
      this.addDiagnostic('warn', 'sync', `Thread stream resume unacked after 2.2s for ${threadId} — forcing HTTP resync`);
      this.scheduleThreadResync(threadId, true);
    }, 2200);
  }

  private subscribeRemoteThread(threadId: string): void {
    if (this.rpcClient === null || !this.rpcClient.isConnected() || threadId.length === 0) {
      return;
    }
    if (this.threadFallbackTimer !== -1) {
      clearTimeout(this.threadFallbackTimer);
      this.threadFallbackTimer = -1;
    }
    const curEnvEpoch = this.envEpoch;
    const loadSeq = ++this.threadLoadSeq;
    const hasCachedProjection =
      this.rawProjectionByThread.has(threadId) &&
      ((this.messagesByThread.get(threadId)?.length ?? 0) > 0 ||
        ((this.threadSequenceById.get(threadId) ?? 0) > 0 && this.hasMoreHistoryByThread.get(threadId) === false));

    // 1) Warm/cached thread (RAM or local disk cache): subscribe directly to WS incremental deltas via `afterSequence`!
    if (hasCachedProjection) {
      this.threadLoadError = '';
      this.threadLoadProgressText = '';
      this.openThreadWsSubscription(threadId, true);
      return;
    }

    // 2) Cold/uncached thread: fetch Protocol v2 BOUNDED window FIRST (~200KB instead of 10-15MB full history,
    //    sub-100ms parse & <5ms disk cache!), then attach WS incremental stream with `afterSequence` -> ZERO duplicate snapshot!
    if (this.threadStreamId.length > 0) {
      this.rpcClient.unsubscribeStream(this.threadStreamId);
      this.threadStreamId = '';
    }
    this.threadStreamThreadId = threadId;
    this.isLoadingThread = true;
    this.threadLoadError = '';
    this.threadLoadProgressText = '';

    this.rpcClient
      .fetchThreadBoundedSnapshotHttp(threadId, (receivedBytes: number, totalBytes: number) => {
        if (curEnvEpoch !== this.envEpoch || this.selectedThreadId !== threadId || loadSeq !== this.threadLoadSeq) {
          return;
        }
        if (totalBytes > 0 && totalBytes >= receivedBytes) {
          this.threadLoadProgressText = I18n.text(
            `已接收 ${this.formatBytesShort(receivedBytes)} / ${this.formatBytesShort(totalBytes)}`,
            `Received ${this.formatBytesShort(receivedBytes)} / ${this.formatBytesShort(totalBytes)}`
          );
        } else if (receivedBytes >= 16384) {
          this.threadLoadProgressText = I18n.text(
            `已接收 ${this.formatBytesShort(receivedBytes)}`,
            `Received ${this.formatBytesShort(receivedBytes)}`
          );
        }
      })
      .then((snap: Record<string, Object> | null) => {
        if (curEnvEpoch !== this.envEpoch || this.selectedThreadId !== threadId || loadSeq !== this.threadLoadSeq) {
          return;
        }
        if (snap !== null) {
          this.applyThreadSnapshot(threadId, snap);
          this.isLoadingThread = false;
          this.threadLoadProgressText = '';
          this.threadLoadError = '';
          // Attach incremental WS delta stream starting from the snapshot's exact sequence!
          this.openThreadWsSubscription(threadId, true);
          return;
        }
        throw new Error('Empty snapshot payload');
      })
      .catch((err: Error) => {
        if (curEnvEpoch !== this.envEpoch || this.selectedThreadId !== threadId || loadSeq !== this.threadLoadSeq) {
          return;
        }
        const reason = err.message || String(err);
        this.addDiagnostic('warn', 'thread', `Streamed HTTP thread load failed (${reason}), falling back to WS snapshot`);
        this.threadLoadProgressText = I18n.text('正在切换通道重试…', 'Switching channel to retry…');
        // Fallback: try full WS snapshot once with a 20s watchdog before showing explicit Retry UI
        this.openThreadWsSubscription(threadId, false);
        this.threadFallbackTimer = setTimeout(() => {
          this.threadFallbackTimer = -1;
          if (curEnvEpoch !== this.envEpoch || this.selectedThreadId !== threadId || loadSeq !== this.threadLoadSeq) {
            return;
          }
          if (this.isLoadingThread && this.currentMessages.length === 0) {
            this.isLoadingThread = false;
            this.threadLoadProgressText = '';
            this.threadLoadError = I18n.text(
              `加载超时或中断（${reason}），大体积会话通过 Tailscale/远程链路初次拉取较慢，请点击重试`,
              `Load timed out or interrupted (${reason}). Large threads take longer over Tailscale/remote links — tap Retry.`
            );
          }
        }, 20000);
      });
  }

  private isListedThreadRecord(tObj: Record<string, Object>): boolean {
    const deletedAt = tObj['deletedAt'];
    if (deletedAt !== undefined && deletedAt !== null && deletedAt !== '') {
      return false;
    }
    // Official T3 Code `isListedThreadLineage`: hide subagents, side chats, workflow steps, and delegated child runs!
    const lineage = this.obj(tObj, 'lineage');
    const rel = this.str(lineage, 'relationshipToParent');
    if (rel === 'subagent') {
      return false;
    }
    if (lineage['sideChat'] === true || lineage['workflowStep'] === true) {
      return false;
    }
    if (tObj['delegatedFrom'] !== undefined && tObj['delegatedFrom'] !== null) {
      return false;
    }
    if (tObj['workflowRun'] !== undefined && tObj['workflowRun'] !== null) {
      return false;
    }
    const parentId = this.str(lineage, 'parentThreadId');
    if (parentId.length > 0 && this.str(tObj, 'createdBy') === 'agent') {
      return false;
    }
    return true;
  }

  private formatRelativeTime(iso: string): string {
    if (iso.length === 0) {
      return '';
    }
    const ms = Date.parse(iso);
    if (!Number.isFinite(ms)) {
      return this.formatIsoShort(iso);
    }
    const diffSec = Math.max(0, Math.floor((Date.now() - ms) / 1000));
    if (diffSec < 60) {
      return 'now';
    }
    const diffMin = Math.floor(diffSec / 60);
    if (diffMin < 60) {
      return `${diffMin}m`;
    }
    const diffHr = Math.floor(diffMin / 60);
    if (diffHr < 24) {
      return `${diffHr}h`;
    }
    const diffDay = Math.floor(diffHr / 24);
    if (diffDay < 30) {
      return `${diffDay}d`;
    }
    return this.formatIsoShort(iso);
  }

  private applyShellSnapshot(shell: Record<string, Object>, isAuthoritativeHttp: boolean = false): void {
    const snapRoot = shell['snapshot'] !== undefined && typeof shell['snapshot'] === 'object'
      ? (shell['snapshot'] as Record<string, Object>)
      : shell;
    const incomingSeq = typeof snapRoot['snapshotSequence'] === 'number'
      ? (snapRoot['snapshotSequence'] as number)
      : (typeof shell['snapshotSequence'] === 'number' ? (shell['snapshotSequence'] as number) : 0);
    const incomingLogId = this.str(snapRoot, 'eventLogId') || this.str(shell, 'eventLogId');
    if (
      incomingSeq > 0 &&
      this.shellSequence > 0 &&
      incomingLogId.length > 0 &&
      incomingLogId === this.shellEventLogId &&
      incomingSeq < this.shellSequence
    ) {
      return;
    }
    const rawThreadsCheck = snapRoot['threads'];
    // Guard against partial WS bootstrap chunks (e.g. { projects: [1], threads: [] }) wiping a populated list!
    if (
      !isAuthoritativeHttp &&
      (!Array.isArray(rawThreadsCheck) || (rawThreadsCheck as Object[]).length === 0) &&
      this.threads.length > 0
    ) {
      return;
    }
    if (incomingSeq > 0) {
      this.shellSequence = incomingSeq;
    }
    if (incomingLogId.length > 0) {
      this.shellEventLogId = incomingLogId;
    }
    const rawProjects = snapRoot['projects'];
    const env = this.activeEnvironment();
    const envId = env !== null ? env.id : '';
    if (Array.isArray(rawProjects)) {
      const parsedProjects: ProjectInfo[] = [];
      for (let i = 0; i < rawProjects.length; i++) {
        const pObj = rawProjects[i] as Record<string, Object>;
        const pArchived = pObj['archivedAt'];
        if (pArchived !== undefined && pArchived !== null && pArchived !== '') {
          continue;
        }
        const p = new ProjectInfo();
        p.id = this.str(pObj, 'id') || `p-${i}`;
        p.environmentId = envId;
        p.name = this.str(pObj, 'title') || this.str(pObj, 'name') || this.str(pObj, 'workspaceRoot');
        p.path = this.str(pObj, 'workspaceRoot') || this.str(pObj, 'path');
        p.defaultBranch = this.str(pObj, 'defaultBranch') || 'main';
        p.currentBranch = p.defaultBranch;
        p.faviconPath = this.str(pObj, 'faviconPath') || this.str(pObj, 'favicon');
        const pIcon = this.obj(pObj, 'projectIcon');
        p.iconKind = this.str(pIcon, 'kind');
        p.iconEmoji = this.str(pIcon, 'emoji');
        p.iconText = this.str(pIcon, 'text') || this.str(pIcon, 'monogram');
        p.iconColor = this.str(pIcon, 'color');
        parsedProjects.push(p);
      }
      this.projects = parsedProjects;
      // Rebuild O(1) project index IMMEDIATELY before thread parsing (eliminates O(P*T) scan!)
      this.rebuildProjectIndex();
    }

    const rawThreads = snapRoot['threads'];
    if (Array.isArray(rawThreads)) {
      const parsedThreads: ThreadSummary[] = [];
      const shellSubagentsByParent = new Map<string, SubagentThreadRecord[]>();
      let skippedSubagents = 0;
      for (let i = 0; i < rawThreads.length; i++) {
        const tObj = rawThreads[i] as Record<string, Object>;
        const deletedAt = tObj['deletedAt'];
        if (deletedAt !== undefined && deletedAt !== null && deletedAt !== '') {
          continue;
        }
        const isListed = this.isListedThreadRecord(tObj);
        const lineage = this.obj(tObj, 'lineage');
        const parentId = this.str(lineage, 'parentThreadId');
        const rootId = this.str(lineage, 'rootThreadId');

        const rawId = this.str(tObj, 'id') || `t-${i}`;
        const existingThread = this.allThreadsById.get(rawId) ?? this.threadsById.get(rawId);
        const t = existingThread !== undefined ? existingThread : new ThreadSummary();
        t.id = rawId;
        t.environmentId = envId;
        t.projectId = this.str(tObj, 'projectId');
        t.projectName = this.resolveProjectName(t.projectId);
        t.title = this.str(tObj, 'title') || 'Untitled Thread';
        t.branch = this.str(tObj, 'branch') || 'main';
        t.worktreePath = this.str(tObj, 'worktreePath');
        t.parentThreadId = parentId;
        t.rootThreadId = rootId;
        t.isSubagent = !isListed;

        const archivedAtStr = this.str(tObj, 'archivedAt');
        t.archived = tObj['archived'] === true || archivedAtStr.length > 0;
        const pinnedAtStr = this.str(tObj, 'pinnedAt');
        t.pinned = tObj['pinned'] === true || pinnedAtStr.length > 0;

        const rawBgTasks = Array.isArray(tObj['pendingBackgroundTasks'])
          ? (tObj['pendingBackgroundTasks'] as Object[])
          : [];
        const shellBgTasks = this.parsePendingBackgroundTasks(rawBgTasks, []);
        t.backgroundTaskCount = shellBgTasks.length;
        if (shellBgTasks.length > 0) {
          const existingBg = this.backgroundTasksByThread.get(t.id);
          if (existingBg === undefined || existingBg.length !== shellBgTasks.length) {
            this.backgroundTasksByThread.set(t.id, shellBgTasks);
            if (this.selectedThreadId === t.id) {
              this.backgroundTasks = shellBgTasks.slice();
            }
          }
        } else if (this.backgroundTasksByThread.has(t.id)) {
          this.backgroundTasksByThread.delete(t.id);
          if (this.selectedThreadId === t.id) {
            this.backgroundTasks = [];
          }
        }

        const rawStatus = this.str(tObj, 'latestRunStatus') || this.str(tObj, 'status');
        const hasPendingReq =
          (tObj['pendingRuntimeRequest'] !== undefined && tObj['pendingRuntimeRequest'] !== null) ||
          tObj['hasPendingApproval'] === true ||
          tObj['hasPendingUserInput'] === true;
        if (hasPendingReq) {
          t.status = 'attention';
        } else if (
          rawStatus === 'running' ||
          rawStatus === 'working' ||
          rawStatus === 'starting' ||
          rawStatus === 'preparing' ||
          shellBgTasks.length > 0
        ) {
          t.status = 'working';
        } else if (tObj['settledAt'] !== undefined && tObj['settledAt'] !== null && tObj['settledAt'] !== '') {
          t.status = 'settled';
        } else if (rawStatus === 'error' || rawStatus === 'failed') {
          t.status = 'error';
        } else {
          t.status = 'idle';
        }

        const modelSel = this.obj(tObj, 'modelSelection');
        const pInstId = this.str(tObj, 'providerInstanceId') ||
          this.str(modelSel, 'instanceId') ||
          this.str(modelSel, 'providerInstanceId') ||
          this.str(modelSel, 'provider');
        if (pInstId.length > 0) {
          t.providerId = pInstId;
          t.providerLabel = this.resolveProviderDisplayName(pInstId);
          t.providerDriver = this.resolveProviderDriver(pInstId);
        }
        const mSlug = this.str(modelSel, 'model');
        if (mSlug.length > 0) {
          t.modelId = mSlug;
          t.modelLabel = this.resolveModelDisplayName(mSlug, t.providerId);
        }
        const parsedEffort = this.extractEffortFromModelSelection(modelSel);
        if (parsedEffort !== null) {
          t.effort = parsedEffort;
        }
        const parsedRm = this.parseValidRuntimeMode(this.str(tObj, 'runtimeMode'));
        if (parsedRm !== null) {
          t.runtimeMode = parsedRm;
        }
        const parsedIm = this.parseValidInteractionMode(this.str(tObj, 'interactionMode'));
        if (parsedIm !== null) {
          t.interactionMode = parsedIm;
        }
        const linkedPr = this.obj(tObj, 'linkedPullRequest');
        if (typeof linkedPr['number'] === 'number') {
          t.linkedPrNumber = linkedPr['number'] as number;
          t.linkedPrState = this.str(linkedPr, 'state');
        } else {
          t.linkedPrNumber = 0;
          t.linkedPrState = '';
        }

        const latestMsg = this.obj(tObj, 'latestVisibleMessage');
        t.previewText = this.str(latestMsg, 'text') || this.str(tObj, 'lastError') || '';
        const updatedIso = this.str(tObj, 'activeOrderAt') || this.str(tObj, 'updatedAt') || this.str(tObj, 'createdAt');
        const parsedMs = Date.parse(updatedIso);
        t.updatedAtMs = Number.isFinite(parsedMs) ? parsedMs : 0;
        t.updatedAt = this.formatRelativeTime(updatedIso);

        this.allThreadsById.set(t.id, t);
        if (!isListed) {
          skippedSubagents++;
          const ownerKey = parentId.length > 0 ? parentId : rootId;
          if (ownerKey.length > 0 && ownerKey !== t.id) {
            const rec = new SubagentThreadRecord();
            rec.id = t.id;
            rec.childThreadId = t.id;
            rec.parentThreadId = ownerKey;
            rec.title = t.title;
            rec.summary = this.compactLabel(t.previewText, 120);
            rec.driver = t.providerDriver;
            rec.providerInstanceId = t.providerId;
            rec.providerLabel = t.providerLabel;
            rec.modelLabel = t.modelLabel;
            rec.status = t.status === 'working' ? 'running' : (t.status === 'error' ? 'failed' : 'completed');
            rec.updatedAt = t.updatedAt;
            rec.updatedAtMs = t.updatedAtMs;
            const bucket = shellSubagentsByParent.get(ownerKey) ?? [];
            bucket.push(rec);
            shellSubagentsByParent.set(ownerKey, bucket);
          }
          continue;
        }
        parsedThreads.push(t);
      }

      // Merge shell-discovered subagents into subagentsByParentId & set subagentCount on parent rows
      shellSubagentsByParent.forEach((subs: SubagentThreadRecord[], ownerKey: string) => {
        const existing = this.subagentsByParentId.get(ownerKey) ?? [];
        const byId = new Map<string, SubagentThreadRecord>();
        for (let k = 0; k < existing.length; k++) {
          byId.set(existing[k].childThreadId || existing[k].id, existing[k]);
        }
        for (let k = 0; k < subs.length; k++) {
          const inc = subs[k];
          const prev = byId.get(inc.childThreadId || inc.id);
          if (prev !== undefined) {
            if (inc.title.length > 0 && inc.title !== 'Untitled Thread') prev.title = inc.title;
            if (inc.summary.length > 0) prev.summary = inc.summary;
            if (inc.modelLabel.length > 0) prev.modelLabel = inc.modelLabel;
            prev.status = inc.status;
            prev.updatedAt = inc.updatedAt;
            prev.updatedAtMs = Math.max(prev.updatedAtMs, inc.updatedAtMs);
          } else {
            byId.set(inc.childThreadId || inc.id, inc);
          }
        }
        const merged: SubagentThreadRecord[] = [];
        byId.forEach((v: SubagentThreadRecord) => merged.push(v));
        merged.sort((a: SubagentThreadRecord, b: SubagentThreadRecord) => {
          if ((a.status === 'running') !== (b.status === 'running')) {
            return a.status === 'running' ? -1 : 1;
          }
          return b.updatedAtMs - a.updatedAtMs;
        });
        this.subagentsByParentId.set(ownerKey, merged);
      });
      for (let i = 0; i < parsedThreads.length; i++) {
        const subs = this.subagentsByParentId.get(parsedThreads[i].id);
        parsedThreads[i].subagentCount = subs !== undefined ? subs.length : 0;
      }
      if (this.selectedThreadId.length > 0) {
        this.refreshCurrentSubagentListForThread(this.selectedThreadId);
      }

      // Sort: pinned first, then newest activity descending
      parsedThreads.sort((a: ThreadSummary, b: ThreadSummary): number => {
        if (a.pinned !== b.pinned) {
          return a.pinned ? -1 : 1;
        }
        return b.updatedAtMs - a.updatedAtMs;
      });

      // Zero-allocation FNV-1a numeric structural fingerprint across ALL projects and ALL threads
      let fp = 2166136261 >>> 0;
      const mixStr = (s: string): void => {
        for (let k = 0; k < s.length; k++) {
          fp ^= s.charCodeAt(k);
          fp = Math.imul(fp, 16777619) >>> 0;
        }
        fp ^= 0xff;
        fp = Math.imul(fp, 16777619) >>> 0;
      };
      const mixNum = (n: number): void => {
        fp ^= (n | 0);
        fp = Math.imul(fp, 16777619) >>> 0;
      };
      mixStr(envId);
      mixNum(this.projects.length);
      for (let i = 0; i < this.projects.length; i++) {
        const pr = this.projects[i];
        mixStr(pr.id);
        mixStr(pr.name);
        mixStr(pr.iconKind);
        mixStr(pr.iconEmoji);
        mixStr(pr.faviconPath);
      }
      mixNum(parsedThreads.length);
      for (let i = 0; i < parsedThreads.length; i++) {
        const pt = parsedThreads[i];
        mixStr(pt.id);
        mixStr(pt.title);
        mixStr(pt.branch);
        mixStr(pt.status);
        mixNum(pt.backgroundTaskCount);
        mixNum(pt.updatedAtMs);
        mixNum((pt.pinned ? 2 : 0) | (pt.archived ? 1 : 0));
        mixStr(pt.modelLabel);
        mixStr(pt.providerLabel);
        mixStr(pt.runtimeMode);
        mixStr(pt.interactionMode);
        mixStr(pt.effort);
        mixNum(pt.linkedPrNumber);
        mixStr(pt.linkedPrState);
        mixStr(pt.previewText);
      }
      if (fp === this.lastShellFingerprint && this.threads.length === parsedThreads.length) {
        this.isSyncingShell = false;
        if (!this.liveShellBaselineSynced) {
          for (let i = 0; i < parsedThreads.length; i++) {
            this.lastNotifiedStatusByThread.set(parsedThreads[i].id, parsedThreads[i].status);
          }
          if (isAuthoritativeHttp || parsedThreads.length > 0) {
            this.liveShellBaselineSynced = true;
          }
        }
        if (this.selectedThreadId.length > 0) {
          const sel = this.threadsById.get(this.selectedThreadId) ?? this.allThreadsById.get(this.selectedThreadId);
          if (sel !== undefined) {
            this.reconcileSelectedThreadIfStale(sel.id, sel.status, false);
          }
        }
        if (incomingSeq > 0) {
          this.schedulePersistShellCache(envId);
        }
        return;
      }
      this.lastShellFingerprint = fp;

      this.threads = parsedThreads;
      this.rebuildThreadIndex();
      this.invalidateThreadFilterCache();
      this.isSyncingShell = false;
      this.syncBackgroundKeepAliveState('work_change');

      // Sync notification baseline on first live host snapshot; evaluate transitions on subsequent snapshots
      if (!this.liveShellBaselineSynced) {
        for (let i = 0; i < parsedThreads.length; i++) {
          this.lastNotifiedStatusByThread.set(parsedThreads[i].id, parsedThreads[i].status);
        }
        if (isAuthoritativeHttp || parsedThreads.length > 0) {
          this.liveShellBaselineSynced = true;
        }
      } else {
        for (let i = 0; i < parsedThreads.length; i++) {
          const pt = parsedThreads[i];
          const prevSt = this.lastNotifiedStatusByThread.get(pt.id);
          this.evaluateThreadNotificationTransition(pt, prevSt, null);
        }
      }

      if (this.pendingNotificationThreadId.length > 0) {
        const targetTid = this.pendingNotificationThreadId;
        if (this.threadsById.has(targetTid) || this.allThreadsById.has(targetTid)) {
          this.pendingNotificationThreadId = '';
          this.selectThread(targetTid, true);
        }
      }

      if (this.selectedThreadId.length > 0) {
        const sel = this.threadsById.get(this.selectedThreadId) ?? this.allThreadsById.get(this.selectedThreadId);
        if (sel !== undefined) {
          this.reconcileSelectedThreadIfStale(sel.id, sel.status, false);
        }
      }

      this.schedulePersistShellCache(envId);
      this.addDiagnostic(
        'info',
        'sync',
        `Hydrated ${this.projects.length} projects & ${parsedThreads.length} threads (filtered ${skippedSubagents} subagents/internal)`
      );
      if (!isAuthoritativeHttp && this.threadFilter === 'archived' && !this.archivedThreadsLoaded && !this.isLoadingArchivedThreads) {
        this.refreshArchivedThreads(true).catch((_e: Error) => {});
      }

      // Keep current selection if still visible OR if currently viewing a subagent thread!
      const visible = this.filteredThreads();
      let stillPresent = this.isViewingSubagent();
      if (!stillPresent) {
        for (let i = 0; i < visible.length; i++) {
          if (visible[i].id === this.selectedThreadId) {
            stillPresent = true;
            break;
          }
        }
      }
      if (!stillPresent && visible.length > 0) {
        this.selectThread(visible[0].id, false);
      }
    }
  }

  private extractAttachmentsFromRaw(rawList: Object | undefined): ComposerAttachment[] {
    const out: ComposerAttachment[] = [];
    if (!Array.isArray(rawList)) {
      return out;
    }
    const list = rawList as Object[];
    for (let i = 0; i < list.length; i++) {
      const a = list[i] as Record<string, Object>;
      const id = this.str(a, 'id') || this.str(a, 'attachmentId') || `att_${i}`;
      const name = this.str(a, 'name') || this.str(a, 'filename') || this.str(a, 'path') || 'Attachment';
      const mimeType = this.str(a, 'mimeType') || this.str(a, 'contentType');
      const rawType = this.str(a, 'type').toLowerCase();
      const dataUrl = this.str(a, 'dataUrl') || this.str(a, 'url') || this.str(a, 'previewUrl');
      const isImage =
        rawType === 'image' ||
        mimeType.toLowerCase().startsWith('image/') ||
        dataUrl.startsWith('data:image/') ||
        /\.(png|jpe?g|webp|gif|bmp|avif|heic|svg)$/i.test(name);
      const att = new ComposerAttachment();
      att.id = id;
      att.kind = isImage ? 'image' : 'file';
      att.name = name;
      att.mimeType = mimeType || (isImage ? 'image/png' : 'application/octet-stream');
      att.sizeBytes = typeof a['sizeBytes'] === 'number' ? (a['sizeBytes'] as number) : 0;
      att.dataUrl = dataUrl;
      att.uri = dataUrl;
      out.push(att);
    }
    return out;
  }

  private normalizeToolStatus(raw: string): ToolRunStatus {
    const s = raw.toLowerCase();
    if (s === 'running' || s === 'in_progress' || s === 'pending' || s === 'started') {
      return 'running';
    }
    if (s === 'failed' || s === 'error' || s === 'declined' || s === 'cancelled') {
      return 'failed';
    }
    return 'completed';
  }

  private compactLabel(text: string, maxLen: number): string {
    // Strip raw Markdown formatting so thread previews & subagent summaries read cleanly as plain prose
    const cleaned = text
      .replace(/```[\s\S]*?```/g, I18n.text(' [代码] ', ' [code] '))
      .replace(/!\[([^\]]*)\]\([^)]+\)/g, (_m: string, alt: string) => alt.length > 0 ? `[${alt}]` : I18n.text('[图片]', '[image]'))
      .replace(/\[([^\]]+)\]\([^)]+\)/g, '$1')
      .replace(/`([^`]+)`/g, '$1')
      .replace(/(^|\n)\s{0,3}#{1,6}\s+/g, ' ')
      .replace(/(^|\n)\s*>\s*(?:\[!(?:NOTE|TIP|IMPORTANT|WARNING|CAUTION)\]\s*)?/gi, ' ')
      .replace(/\*\*([^*]+)\*\*/g, '$1')
      .replace(/__([^_]+)__/g, '$1')
      .replace(/~~([^~]+)~~/g, '$1')
      .replace(/(^|\s)\*([^*\n]+)\*(?=\s|[.,!?;:，。！？；：]|$)/g, '$1$2')
      .replace(/<br\s*\/?>/gi, ' ');
    const oneLine = cleaned.replace(/\s+/g, ' ').trim();
    if (oneLine.length <= maxLen) {
      return oneLine;
    }
    return `${oneLine.substring(0, maxLen - 1)}…`;
  }

  private applyThreadSnapshot(
    threadId: string,
    snap: Record<string, Object>,
    isFromLocalReduction: boolean = false,
    fromDiskCache: boolean = false,
    forceApply: boolean = false
  ): void {
    const projection = this.obj(snap, 'projection');
    const hadPriorProjection = this.rawProjectionByThread.has(threadId);
    const incomingSeq = typeof snap['snapshotSequence'] === 'number' ? (snap['snapshotSequence'] as number) : 0;
    const incomingLogId = this.str(snap, 'eventLogId');
    const incomingHasMore = snap['hasMoreHistory'] === true;
    const prevSeq = this.threadSequenceById.get(threadId) ?? 0;
    const prevLogId = this.threadEventLogIdById.get(threadId) ?? '';
    const prevHasMore = this.hasMoreHistoryByThread.get(threadId) === true;
    if (
      !isFromLocalReduction &&
      incomingSeq > 0 &&
      prevSeq > 0 &&
      (incomingLogId.length === 0 || prevLogId.length === 0 || incomingLogId === prevLogId) &&
      incomingSeq < prevSeq
    ) {
      // NEVER let a slow older HTTP snapshot rewind a live WS stream (even on forceApply)!
      return;
    }
    // Duplicate-sequence guard: if we already hydrated this exact sequence (and aren't upgrading bounded -> full,
    // and NOT forced by an explicit recovery resync / stale active timeline), skip redundant re-parse!
    if (
      !isFromLocalReduction &&
      !fromDiskCache &&
      !forceApply &&
      incomingSeq > 0 &&
      prevSeq > 0 &&
      incomingSeq === prevSeq &&
      (this.messagesByThread.get(threadId)?.length ?? 0) > 0 &&
      !(prevHasMore && !incomingHasMore) &&
      !this.hasStaleActiveTimeline(threadId)
    ) {
      if (this.selectedThreadId === threadId) {
        this.isLoadingThread = false;
        this.threadLoadProgressText = '';
        this.threadLoadError = '';
      }
      return;
    }
    if (!isFromLocalReduction && incomingSeq > prevSeq) {
      this.lastStaleReconciledSeqByThread.delete(threadId);
    }
    if (!isFromLocalReduction) {
      if (incomingSeq > 0) {
        this.threadSequenceById.set(threadId, incomingSeq);
      }
      if (incomingLogId.length > 0) {
        this.threadEventLogIdById.set(threadId, incomingLogId);
      }
      this.hasMoreHistoryByThread.set(threadId, incomingHasMore);
      if (this.selectedThreadId === threadId) {
        this.hasMoreRemoteHistory = incomingHasMore;
      }
      // Cache raw projection (bounded LRU 6) to keep ArkTS heap lean & prevent GC stutter on mega-threads!
      if (this.rawProjectionByThread.has(threadId)) {
        this.rawProjectionByThread.delete(threadId);
      } else if (this.rawProjectionByThread.size >= 6) {
        const oldestKey = this.rawProjectionByThread.keys().next().value as string | undefined;
        if (oldestKey !== undefined && oldestKey !== this.selectedThreadId) {
          this.rawProjectionByThread.delete(oldestKey);
          this.threadSequenceById.delete(oldestKey);
          this.threadEventLogIdById.delete(oldestKey);
          this.hasMoreHistoryByThread.delete(oldestKey);
        }
      }
      this.rawProjectionByThread.set(threadId, projection);
    }
    if (this.selectedThreadId === threadId) {
      this.isLoadingThread = false;
      this.threadLoadProgressText = '';
      this.threadLoadError = '';
      if (this.threadFallbackTimer !== -1) {
        clearTimeout(this.threadFallbackTimer);
        this.threadFallbackTimer = -1;
      }
    }
    const messagesById = new Map<string, Record<string, Object>>();
    const rawMessages = projection['messages'];
    if (Array.isArray(rawMessages)) {
      const mList = rawMessages as Object[];
      for (let i = 0; i < mList.length; i++) {
        const mr = mList[i] as Record<string, Object>;
        const mid = this.str(mr, 'id');
        if (mid.length > 0) {
          messagesById.set(mid, mr);
        }
      }
    }

    const plansById = new Map<string, Record<string, Object>>();
    const rawPlans = projection['plans'];
    if (Array.isArray(rawPlans)) {
      const pList = rawPlans as Object[];
      for (let i = 0; i < pList.length; i++) {
        const pr = pList[i] as Record<string, Object>;
        const pid = this.str(pr, 'id');
        if (pid.length > 0) {
          plansById.set(pid, pr);
        }
      }
    }

    // Index `projection.runs` & `projection.checkpoints` so:
    // 1) `run.interrupt` has the exact active `runId`
    // 2) Every `user_message` knows the exact prior checkpoint (`revertCheckpointId` + `revertScopeId`) for Edit & Revert!
    const runsById = new Map<string, Record<string, Object>>();
    const runsByUserMsgId = new Map<string, Record<string, Object>>();
    let activeRunId = '';
    const rawRuns = projection['runs'];
    if (Array.isArray(rawRuns)) {
      const rList = rawRuns as Object[];
      for (let i = 0; i < rList.length; i++) {
        const rr = rList[i] as Record<string, Object>;
        const rid = this.str(rr, 'id');
        const umid = this.str(rr, 'userMessageId');
        if (rid.length > 0) {
          runsById.set(rid, rr);
          const rst = this.str(rr, 'status').toLowerCase();
          if (rst === 'running' || rst === 'starting' || rst === 'preparing') {
            activeRunId = rid;
          }
        }
        if (umid.length > 0) {
          runsByUserMsgId.set(umid, rr);
        }
      }
    }
    const prevActiveRunId = this.activeRunIdByThread.get(threadId) ?? '';
    if (activeRunId.length > 0) {
      this.activeRunIdByThread.set(threadId, activeRunId);
    } else {
      this.activeRunIdByThread.delete(threadId);
    }
    // Keep ThreadSummary status & notification engine in sync with live thread detail runs
    const detailSummary = this.threadsById.get(threadId) ?? this.allThreadsById.get(threadId);
    if (detailSummary !== undefined && !detailSummary.isSubagent) {
      const prevSumStatus: ThreadStatus = detailSummary.status;
      if (activeRunId.length > 0 && prevSumStatus !== 'working' && prevSumStatus !== 'attention') {
        detailSummary.status = 'working';
        this.lastNotifiedStatusByThread.set(threadId, 'working');
      } else if (prevActiveRunId.length > 0 && activeRunId.length === 0 && prevSumStatus === 'working') {
        const finishedRun = runsById.get(prevActiveRunId);
        const fStatus = finishedRun !== undefined ? this.str(finishedRun, 'status').toLowerCase() : '';
        detailSummary.status = (fStatus === 'failed' || fStatus === 'error') ? 'error' : 'idle';
        this.evaluateThreadNotificationTransition(detailSummary, prevSumStatus, null);
      }
    }

    const checkpointsById = new Map<string, Record<string, Object>>();
    const checkpointsByRunId = new Map<string, Record<string, Object>>();
    const readyCheckpoints: Record<string, Object>[] = [];
    const rawCheckpoints = projection['checkpoints'];
    if (Array.isArray(rawCheckpoints)) {
      const cpList = rawCheckpoints as Object[];
      for (let i = 0; i < cpList.length; i++) {
        const cp = cpList[i] as Record<string, Object>;
        const cpid = this.str(cp, 'id');
        const cprun = this.str(cp, 'runId');
        const cpStatus = this.str(cp, 'status').toLowerCase();
        if (cpid.length > 0) {
          checkpointsById.set(cpid, cp);
        }
        if (cprun.length > 0) {
          checkpointsByRunId.set(cprun, cp);
        }
        if (cpid.length > 0 && (cpStatus === '' || cpStatus === 'ready')) {
          readyCheckpoints.push(cp);
        }
      }
      readyCheckpoints.sort((a: Record<string, Object>, b: Record<string, Object>): number => {
        const ao = typeof a['ordinalWithinScope'] === 'number' ? (a['ordinalWithinScope'] as number) : 0;
        const bo = typeof b['ordinalWithinScope'] === 'number' ? (b['ordinalWithinScope'] as number) : 0;
        return ao - bo;
      });
    }

    const resolveBeforeCheckpointForRun = (runObj: Record<string, Object> | undefined): Record<string, Object> | null => {
      if (readyCheckpoints.length === 0) {
        return null;
      }
      if (runObj !== undefined) {
        const rid = this.str(runObj, 'id');
        const cpIdFromRun = this.str(runObj, 'checkpointId');
        const runCp = (cpIdFromRun.length > 0 ? checkpointsById.get(cpIdFromRun) : undefined) ??
          (rid.length > 0 ? checkpointsByRunId.get(rid) : undefined);
        if (runCp !== undefined) {
          const parentId = this.str(runCp, 'parentCheckpointId');
          if (parentId.length > 0) {
            const parentCp = checkpointsById.get(parentId);
            if (parentCp !== undefined && (this.str(parentCp, 'status').toLowerCase() === '' || this.str(parentCp, 'status').toLowerCase() === 'ready')) {
              return parentCp;
            }
          }
          const runScope = this.str(runCp, 'scopeId');
          const runOrd = typeof runCp['ordinalWithinScope'] === 'number' ? (runCp['ordinalWithinScope'] as number) : 0;
          let bestPrev: Record<string, Object> | null = null;
          for (let c = 0; c < readyCheckpoints.length; c++) {
            const cand = readyCheckpoints[c];
            if (runScope.length > 0 && this.str(cand, 'scopeId') !== runScope) continue;
            const cOrd = typeof cand['ordinalWithinScope'] === 'number' ? (cand['ordinalWithinScope'] as number) : 0;
            if (cOrd < runOrd) {
              bestPrev = cand;
            }
          }
          if (bestPrev !== null) {
            return bestPrev;
          }
        }
        // If run hasn't captured its own post-run checkpoint yet (e.g. still running or interrupted),
        // pick the latest ready checkpoint captured at or before run.requestedAt (or excluding this runId)!
        const reqMs = Date.parse(this.str(runObj, 'requestedAt'));
        let bestBefore: Record<string, Object> | null = null;
        for (let c = 0; c < readyCheckpoints.length; c++) {
          const cand = readyCheckpoints[c];
          if (rid.length > 0 && this.str(cand, 'runId') === rid) continue;
          const capMs = Date.parse(this.str(cand, 'capturedAt'));
          if (!Number.isFinite(reqMs) || !Number.isFinite(capMs) || capMs <= reqMs + 2000) {
            bestBefore = cand;
          }
        }
        if (bestBefore !== null) {
          return bestBefore;
        }
      }
      return null;
    };

    // Index `projection.subagents` so timeline subagent cards & SubagentsSheet have rich titles, models, statuses & childThreadIds!
    const subagentsByNodeId = new Map<string, Record<string, Object>>();
    const subagentsByChildId = new Map<string, Record<string, Object>>();
    const rawSubagents = projection['subagents'];
    if (Array.isArray(rawSubagents) && (rawSubagents as Object[]).length > 0) {
      const sList = rawSubagents as Object[];
      const existingSubs = this.subagentsByParentId.get(threadId) ?? [];
      const mergedMap = new Map<string, SubagentThreadRecord>();
      for (let i = 0; i < existingSubs.length; i++) {
        mergedMap.set(existingSubs[i].childThreadId || existingSubs[i].id, existingSubs[i]);
      }
      for (let i = 0; i < sList.length; i++) {
        const so = sList[i] as Record<string, Object>;
        const sid = this.str(so, 'id');
        const cid = this.str(so, 'childThreadId');
        if (sid.length > 0) subagentsByNodeId.set(sid, so);
        if (cid.length > 0) subagentsByChildId.set(cid, so);

        const key = cid.length > 0 ? cid : sid;
        if (key.length === 0) continue;
        const rec = mergedMap.get(key) ?? new SubagentThreadRecord();
        rec.id = sid || key;
        rec.childThreadId = cid;
        rec.parentThreadId = threadId;
        const childSummary = cid.length > 0 ? this.allThreadsById.get(cid) : undefined;
        const titleStr = this.str(so, 'title') || (childSummary?.title ?? '') || this.str(so, 'role') || I18n.text('子智能体任务', 'Subagent');
        if (titleStr.length > 0) rec.title = titleStr;
        rec.prompt = this.str(so, 'prompt') || rec.prompt;
        rec.role = this.str(so, 'role') || rec.role;
        rec.driver = this.str(so, 'driver') || (childSummary?.providerDriver ?? '') || rec.driver;
        rec.providerInstanceId = this.str(so, 'providerInstanceId') || rec.providerInstanceId;
        rec.providerLabel = rec.providerInstanceId.length > 0
          ? this.resolveProviderDisplayName(rec.providerInstanceId)
          : (childSummary?.providerLabel ?? rec.providerLabel);
        const modelRaw = this.str(so, 'model');
        rec.modelLabel = modelRaw.length > 0
          ? this.resolveModelDisplayName(modelRaw, rec.providerInstanceId)
          : (childSummary?.modelLabel ?? rec.modelLabel);
        const sumRaw = this.str(so, 'result') || this.str(so, 'summary') || this.str(so, 'progress') || (childSummary?.previewText ?? '') || rec.prompt;
        if (sumRaw.length > 0) rec.summary = this.compactLabel(sumRaw, 120);
        const rawSt = this.str(so, 'status').toLowerCase();
        if (rawSt === 'running' || rawSt === 'in_progress' || rawSt === 'started' || rawSt === 'starting') {
          rec.status = 'running';
        } else if (rawSt === 'failed' || rawSt === 'error' || rawSt === 'cancelled') {
          rec.status = 'failed';
        } else if (rawSt === 'queued' || rawSt === 'pending') {
          rec.status = 'queued';
        } else {
          rec.status = 'completed';
        }
        const tsIso = this.str(so, 'completedAt') || this.str(so, 'updatedAt') || this.str(so, 'startedAt') || this.str(so, 'createdAt');
        const tsMs = Date.parse(tsIso);
        if (Number.isFinite(tsMs)) {
          rec.updatedAtMs = tsMs;
          rec.updatedAt = this.formatIsoShort(tsIso);
        }
        mergedMap.set(key, rec);
      }
      const mergedList: SubagentThreadRecord[] = [];
      mergedMap.forEach((v: SubagentThreadRecord) => mergedList.push(v));
      mergedList.sort((a: SubagentThreadRecord, b: SubagentThreadRecord) => {
        if ((a.status === 'running') !== (b.status === 'running')) {
          return a.status === 'running' ? -1 : 1;
        }
        return b.updatedAtMs - a.updatedAtMs;
      });
      this.subagentsByParentId.set(threadId, mergedList);
      const ownerTh = this.threadsById.get(threadId);
      if (ownerTh !== undefined) {
        ownerTh.subagentCount = mergedList.length;
      }
      if (this.selectedThreadId === threadId) {
        this.refreshCurrentSubagentListForThread(threadId);
      }
    }

    const visibleRows = Array.isArray(projection['visibleTurnItems']) && (projection['visibleTurnItems'] as Object[]).length > 0
      ? (projection['visibleTurnItems'] as Object[])
      : (Array.isArray(projection['turnItems']) ? (projection['turnItems'] as Object[]) : []);

    const parsed: ThreadMessageItem[] = [];
    const itemTimeMsById = new Map<string, number>();
    let pendingTools: ToolCallDetail[] = [];
    let pendingToolsRunId = '';
    let pendingToolsLastMs = 0;
    const parseIsoMs = (rawIso: string): number => {
      if (rawIso.length === 0) {
        return 0;
      }
      const n = Date.parse(rawIso);
      return Number.isFinite(n) && n > 0 ? n : 0;
    };

    const flushTools = (): void => {
      if (pendingTools.length === 0) {
        return;
      }
      const group = new ThreadMessageItem();
      // Stable ID anchored on first tool call so appending new tool calls NEVER resets expanded state!
      group.id = `tg_${pendingTools[0].id}`;
      group.kind = 'tool_group';
      group.role = 'assistant';
      group.runId = pendingToolsRunId;
      if (pendingToolsLastMs > 0) {
        itemTimeMsById.set(group.id, pendingToolsLastMs);
      }
      let running = false;
      let failed = false;
      let reads = 0;
      let edits = 0;
      let cmds = 0;
      let searches = 0;
      let thoughts = 0;
      for (let k = 0; k < pendingTools.length; k++) {
        const tc = pendingTools[k];
        if (tc.status === 'running') {
          running = true;
        }
        if (tc.status === 'failed') {
          failed = true;
        }
        if (tc.category === 'read') {
          reads++;
        } else if (tc.category === 'edit') {
          edits++;
        } else if (tc.category === 'command') {
          cmds++;
        } else if (tc.category === 'search') {
          searches++;
        } else if (tc.category === 'thinking') {
          thoughts++;
        }
      }
      const toolCount = pendingTools.length - thoughts;
      if (pendingTools.length === 1) {
        group.title = pendingTools[0].title;
        group.subtitle = pendingTools[0].subtitle;
      } else if (toolCount === 0) {
        group.title = running ? I18n.text('思考中…', 'Thinking…') : I18n.text(`思考过程 (${thoughts})`, `Thought (${thoughts})`);
        group.subtitle = pendingTools[pendingTools.length - 1].subtitle;
      } else {
        const summaryParts: string[] = [];
        if (reads > 0) {
          summaryParts.push(`${reads} read`);
        }
        if (edits > 0) {
          summaryParts.push(`${edits} edit`);
        }
        if (cmds > 0) {
          summaryParts.push(`${cmds} cmd`);
        }
        if (searches > 0) {
          summaryParts.push(`${searches} search`);
        }
        group.title = I18n.text(`执行了 ${toolCount} 项工具操作`, `${toolCount} tool actions`);
        group.subtitle = summaryParts.join(' · ');
      }
      group.toolStatus = running ? 'running' : (failed ? 'failed' : 'completed');
      group.toolCalls = pendingTools;
      parsed.push(group);
      pendingTools = [];
      pendingToolsRunId = '';
      pendingToolsLastMs = 0;
    };

    const compactionItemByRunId = new Map<string, ThreadMessageItem>();
    const autoCompactRunIds = new Set<string>();
    const resolveIdleCompactionMode = (
      itemObj: Record<string, Object>,
      msgObj: Record<string, Object> | undefined,
      rawText: string
    ): string => {
      const explicit = this.str(itemObj, 'idleCompaction') || (msgObj !== undefined ? this.str(msgObj, 'idleCompaction') : '');
      if (explicit.length > 0) {
        return explicit;
      }
      const trimmedCmd = rawText.trim().toLowerCase();
      const isCompactCmd = trimmedCmd === '/compact' || trimmedCmd.startsWith('/compact ');
      if (isCompactCmd) {
        const createdBy = this.str(itemObj, 'createdBy') || (msgObj !== undefined ? this.str(msgObj, 'createdBy') : '');
        const creationSource = this.str(itemObj, 'creationSource') || (msgObj !== undefined ? this.str(msgObj, 'creationSource') : '');
        if (createdBy === 'agent' && creationSource === 'server') {
          return 'beforeCacheExpires';
        }
      }
      return '';
    };
    const resolveCompactionLifecycle = (
      rawItemStatus: string,
      cRunId: string
    ): [ToolRunStatus, boolean] => {
      const st = rawItemStatus.toLowerCase();
      const runObj = cRunId.length > 0 ? runsById.get(cRunId) : undefined;
      const runSt = runObj !== undefined ? this.str(runObj, 'status').toLowerCase() : '';
      const runIsActive = runSt === 'running' || runSt === 'starting' || runSt === 'preparing' || runSt === 'queued' ||
        (cRunId.length > 0 && cRunId === activeRunId);

      // Converge terminal run states first so stale 'running' compaction items never spin forever
      if (runSt === 'failed' || runSt === 'error') {
        return ['failed', false];
      }
      if (runSt === 'cancelled' || runSt === 'interrupted' || runSt === 'stopped') {
        return ['completed', true];
      }
      if (st === 'failed' || st === 'error') {
        return ['failed', false];
      }
      if (st === 'cancelled' || st === 'interrupted' || st === 'stopped') {
        return ['completed', true];
      }
      if (runSt === 'completed' || runSt === 'idle' || runSt === 'settled') {
        return ['completed', false];
      }
      if (st === 'running' || st === 'in_progress' || st === 'starting' || st === 'pending' || runIsActive) {
        return ['running', false];
      }
      return ['completed', false];
    };
    const readNonNegInt = (obj: Record<string, Object>, keys: string[]): number => {
      for (let k = 0; k < keys.length; k++) {
        const v = obj[keys[k]];
        if (typeof v === 'number' && Number.isFinite(v as number) && (v as number) >= 0) {
          return Math.round(v as number);
        }
      }
      return -1;
    };

    for (let i = 0; i < visibleRows.length; i++) {
      const outer = visibleRows[i] as Record<string, Object>;
      const item = outer['item'] !== undefined && outer['item'] !== null
        ? (outer['item'] as Record<string, Object>)
        : outer;
      const itemType = this.str(item, 'type').toLowerCase();
      const itemId = this.str(item, 'id') || this.str(outer, 'sourceItemId') || `ti_${i}`;

      if (itemType === 'user_message' || itemType === 'assistant_message' || itemType === 'system_message') {
        const mid = this.str(item, 'messageId');
        const msgObj = mid.length > 0 ? messagesById.get(mid) : undefined;
        const role = (msgObj !== undefined ? this.str(msgObj, 'role') : '') ||
          (itemType === 'user_message' ? 'user' : (itemType === 'assistant_message' ? 'assistant' : 'system'));
        const text = (msgObj !== undefined ? this.str(msgObj, 'text') : '') || this.str(item, 'text');
        const msgAtts = msgObj !== undefined ? this.extractAttachmentsFromRaw(msgObj['attachments']) : [];
        const itemAtts = this.extractAttachmentsFromRaw(item['attachments']);
        const atts = msgAtts.length > 0 ? msgAtts : itemAtts;
        const isStreaming = msgObj !== undefined && msgObj['streaming'] === true;
        if (text.length === 0 && atts.length === 0 && !isStreaming) {
          continue;
        }
        if (role === 'user' && (text.trim() === 'Background task completed.' || text.trim().startsWith('<SYSTEM_MESSAGE>'))) {
          continue;
        }
        if (role === 'user') {
          const idleCompactMode = resolveIdleCompactionMode(item, msgObj, text);
          if (idleCompactMode.length > 0) {
            flushTools();
            let cRunId = this.str(item, 'runId');
            if (cRunId.length === 0 && mid.length > 0) {
              const rByMsg = runsByUserMsgId.get(mid);
              if (rByMsg !== undefined) {
                cRunId = this.str(rByMsg, 'id');
              }
            }
            if (cRunId.length > 0) {
              autoCompactRunIds.add(cRunId);
              // Bidirectional merge: if the compaction turnItem arrived BEFORE this user_message, enrich it in place!
              const existingCompact = compactionItemByRunId.get(cRunId);
              if (existingCompact !== undefined) {
                existingCompact.compactionTrigger = idleCompactMode;
                continue;
              }
            }
            const resolvedState = resolveCompactionLifecycle('', cRunId);
            const cItem = new ThreadMessageItem();
            cItem.id = itemId;
            cItem.kind = 'compaction';
            cItem.role = 'system';
            cItem.runId = cRunId;
            cItem.compactionTrigger = idleCompactMode;
            cItem.toolStatus = resolvedState[0];
            cItem.compactionStopped = resolvedState[1];
            cItem.timestamp = this.formatIsoShort(
              (msgObj !== undefined ? this.str(msgObj, 'createdAt') : '') || this.str(item, 'createdAt')
            );
            const cMs = parseIsoMs(
              (msgObj !== undefined ? (this.str(msgObj, 'updatedAt') || this.str(msgObj, 'createdAt')) : '') ||
                this.str(item, 'updatedAt') || this.str(item, 'createdAt')
            );
            if (cMs > 0) {
              itemTimeMsById.set(cItem.id, cMs);
            }
            if (cRunId.length > 0) {
              compactionItemByRunId.set(cRunId, cItem);
            }
            parsed.push(cItem);
            continue;
          }
        }
        flushTools();
        const mItem = new ThreadMessageItem();
        mItem.id = itemId;
        mItem.messageId = mid;
        mItem.runId = this.str(item, 'runId');
        mItem.role = role;
        mItem.kind = role === 'user' ? 'user_message' : (role === 'system' ? 'system_notice' : 'assistant_message');
        mItem.text = text;
        mItem.attachments = atts;
        mItem.isStreaming = isStreaming;
        const msgTimeIso = (msgObj !== undefined ? (this.str(msgObj, 'updatedAt') || this.str(msgObj, 'createdAt')) : '') ||
          this.str(item, 'updatedAt') || this.str(item, 'createdAt');
        mItem.timestamp = this.formatIsoShort(
          (msgObj !== undefined ? this.str(msgObj, 'createdAt') : '') || this.str(item, 'updatedAt')
        );
        const msgTimeMs = parseIsoMs(msgTimeIso);
        if (msgTimeMs > 0) {
          itemTimeMsById.set(mItem.id, msgTimeMs);
        }
        if (mItem.kind === 'user_message') {
          const runObj = (mid.length > 0 ? runsByUserMsgId.get(mid) : undefined) ??
            (mItem.runId.length > 0 ? runsById.get(mItem.runId) : undefined);
          if (runObj !== undefined && mItem.runId.length === 0) {
            mItem.runId = this.str(runObj, 'id');
          }
          const beforeCp = resolveBeforeCheckpointForRun(runObj);
          if (beforeCp !== null) {
            mItem.revertCheckpointId = this.str(beforeCp, 'id');
            mItem.revertScopeId = this.str(beforeCp, 'scopeId');
            mItem.revertHasFiles = beforeCp['conversationOnly'] !== true;
          }
        }
        parsed.push(mItem);
        continue;
      }

      if (itemType === 'reasoning' || itemType === 'thinking' || itemType === 'thought') {
        const thoughtText = this.str(item, 'text') || this.str(item, 'summary') || this.str(item, 'reasoning');
        if (thoughtText.length === 0) {
          continue;
        }
        const tc = new ToolCallDetail();
        tc.id = itemId;
        tc.category = 'thinking';
        tc.title = I18n.text('思考过程', 'Thought');
        tc.subtitle = this.compactLabel(thoughtText, 72);
        tc.status = this.normalizeToolStatus(this.str(item, 'status'));
        tc.output = thoughtText.length > 3000 ? `${thoughtText.substring(0, 3000)}…` : thoughtText;
        const thRun = this.str(item, 'runId');
        if (thRun.length > 0 && pendingToolsRunId.length === 0) {
          pendingToolsRunId = thRun;
        }
        const thMs = parseIsoMs(this.str(item, 'updatedAt') || this.str(item, 'completedAt') || this.str(item, 'createdAt'));
        if (thMs > pendingToolsLastMs) {
          pendingToolsLastMs = thMs;
        }
        pendingTools.push(tc);
        continue;
      }

      // First-class interactive Subagent Card in the timeline (mirrors T3 Code Desktop!)
      if (itemType === 'subagent') {
        flushTools();
        const subNodeId = this.str(item, 'subagentId') || itemId;
        const childTid = this.str(item, 'childThreadId');
        const subMeta = subagentsByNodeId.get(subNodeId) ?? (childTid.length > 0 ? subagentsByChildId.get(childTid) : undefined);
        const childSummary = childTid.length > 0 ? this.allThreadsById.get(childTid) : undefined;
        const resolvedChildId = childTid || (subMeta !== undefined ? this.str(subMeta, 'childThreadId') : '');
        const driver = this.str(item, 'driver') || (subMeta !== undefined ? this.str(subMeta, 'driver') : '') || (childSummary?.providerDriver ?? '');
        const pInst = this.str(item, 'providerInstanceId') || (subMeta !== undefined ? this.str(subMeta, 'providerInstanceId') : '');
        const modelRaw = (subMeta !== undefined ? this.str(subMeta, 'model') : '') || this.str(item, 'model');
        const modelLabel = modelRaw.length > 0
          ? this.resolveModelDisplayName(modelRaw, pInst)
          : (childSummary?.modelLabel ?? '');
        const title = (subMeta !== undefined ? this.str(subMeta, 'title') : '') ||
          this.str(item, 'title') ||
          (childSummary?.title ?? '') ||
          (subMeta !== undefined ? this.str(subMeta, 'role') : '') ||
          I18n.text('子智能体任务', 'Subagent');
        const summary = this.compactLabel(
          this.str(item, 'result') ||
            this.str(item, 'progress') ||
            (subMeta !== undefined ? (this.str(subMeta, 'result') || this.str(subMeta, 'summary')) : '') ||
            (childSummary?.previewText ?? '') ||
            this.str(item, 'prompt') ||
            (subMeta !== undefined ? this.str(subMeta, 'prompt') : ''),
          120
        );
        const sItem = new ThreadMessageItem();
        sItem.id = itemId;
        sItem.kind = 'subagent';
        sItem.role = 'assistant';
        sItem.runId = this.str(item, 'runId');
        const subTimeIso = this.str(item, 'completedAt') ||
          this.str(item, 'updatedAt') ||
          (subMeta !== undefined ? (this.str(subMeta, 'completedAt') || this.str(subMeta, 'updatedAt')) : '') ||
          this.str(item, 'createdAt');
        const subMs = parseIsoMs(subTimeIso);
        if (subMs > 0) {
          itemTimeMsById.set(sItem.id, subMs);
        }
        sItem.title = title;
        sItem.subagentChildThreadId = resolvedChildId;
        sItem.subagentDriver = driver;
        sItem.subagentModel = modelLabel;
        sItem.subagentSummary = summary;
        sItem.subagentRole = (subMeta !== undefined ? this.str(subMeta, 'role') : '') || this.str(item, 'role');
        sItem.toolStatus = this.normalizeToolStatus(
          this.str(item, 'status') || (subMeta !== undefined ? this.str(subMeta, 'status') : '')
        );
        sItem.timestamp = this.formatIsoShort(
          this.str(item, 'completedAt') ||
            this.str(item, 'updatedAt') ||
            (subMeta !== undefined ? (this.str(subMeta, 'completedAt') || this.str(subMeta, 'updatedAt')) : '') ||
            this.str(item, 'createdAt')
        );
        parsed.push(sItem);
        continue;
      }

      if (
        itemType.indexOf('tool') >= 0 ||
        itemType === 'command_execution' ||
        itemType === 'file_change' ||
        itemType === 'mcp_tool_call' ||
        itemType === 'web_search'
      ) {
        const args = this.obj(item, 'args');
        const cmd = this.str(item, 'command') || this.str(args, 'command') || this.str(args, 'CommandLine');
        const fp = this.str(item, 'filePath') || this.str(item, 'path') || this.str(args, 'path') || this.str(args, 'Path');
        const rawName = this.str(item, 'title') || this.str(item, 'toolName') || this.str(item, 'name') || itemType;
        const tc = new ToolCallDetail();
        tc.id = itemId;
        tc.category = itemType === 'command_execution' || cmd.length > 0 ? 'command'
          : (itemType === 'file_change' ? 'edit' : (itemType === 'web_search' ? 'search' : 'read'));
        tc.title = this.compactLabel(rawName, 64);
        tc.subtitle = fp.length > 0 ? fp : this.compactLabel(cmd || this.str(item, 'detail'), 80);
        tc.status = this.normalizeToolStatus(this.str(item, 'status'));
        tc.command = cmd;
        tc.filePath = fp;
        const rawOut = this.str(item, 'output') || this.str(item, 'result') || this.str(item, 'diffStr') || this.str(item, 'detail');
        tc.output = rawOut.length > 3000 ? `${rawOut.substring(0, 3000)}…` : rawOut;
        const tRun = this.str(item, 'runId');
        if (tRun.length > 0 && pendingToolsRunId.length === 0) {
          pendingToolsRunId = tRun;
        }
        const tMs = parseIsoMs(this.str(item, 'completedAt') || this.str(item, 'updatedAt') || this.str(item, 'createdAt'));
        if (tMs > pendingToolsLastMs) {
          pendingToolsLastMs = tMs;
        }
        pendingTools.push(tc);

        // Surface tool-output images (screenshots, generated images) directly in the timeline!
        const rawToolImgs = item['outputImages'] ?? item['images'] ?? item['media'];
        const toolImgCount = typeof item['outputImageCount'] === 'number'
          ? (item['outputImageCount'] as number)
          : (Array.isArray(rawToolImgs) ? (rawToolImgs as Object[]).length : 0);
        if (toolImgCount > 0) {
          flushTools();
          const imgAtts: ComposerAttachment[] = [];
          const count = Math.min(toolImgCount, 12);
          for (let imgIdx = 0; imgIdx < count; imgIdx++) {
            const ta = new ComposerAttachment();
            ta.id = `timg_${itemId}_${imgIdx}`;
            ta.kind = 'tool_image';
            ta.toolItemId = itemId;
            ta.toolImageIndex = imgIdx;
            ta.name = `${tc.title} #${imgIdx + 1}`;
            ta.mimeType = 'image/png';
            if (Array.isArray(rawToolImgs)) {
              const rawEntry = (rawToolImgs as Object[])[imgIdx];
              if (rawEntry !== null && typeof rawEntry === 'object') {
                const re = rawEntry as Record<string, Object>;
                const maybeUrl = this.str(re, 'dataUrl') || this.str(re, 'url') || this.str(re, 'path');
                if (maybeUrl.length > 0) {
                  ta.uri = maybeUrl;
                }
                const maybeName = this.str(re, 'name') || this.str(re, 'alt');
                if (maybeName.length > 0) {
                  ta.name = maybeName;
                }
              }
            }
            imgAtts.push(ta);
          }
          const imgMsg = new ThreadMessageItem();
          imgMsg.id = `tool_imgs_${itemId}`;
          imgMsg.kind = 'assistant_message';
          imgMsg.role = 'assistant';
          imgMsg.attachments = imgAtts;
          imgMsg.timestamp = this.formatIsoShort(this.str(item, 'updatedAt'));
          parsed.push(imgMsg);
        }
        continue;
      }

      if (itemType === 'todo_list' || itemType === 'task_list' || itemType === 'checklist') {
        const rawSteps = item['steps'] ?? item['items'] ?? item['todos'] ?? item['tasks'] ?? item['entries'];
        if (Array.isArray(rawSteps) && (rawSteps as Object[]).length > 0) {
          flushTools();
          const stepArr = rawSteps as Object[];
          const parsedTodos: TodoItem[] = [];
          let anyStepRunning = false;
          let anyStepFailed = false;
          for (let s = 0; s < stepArr.length; s++) {
            const rawStep = stepArr[s];
            if (rawStep === null || rawStep === undefined || typeof rawStep !== 'object') {
              continue;
            }
            const sr = rawStep as Record<string, Object>;
            const label = this.str(sr, 'text') || this.str(sr, 'title') || this.str(sr, 'label') || this.str(sr, 'content') || this.str(sr, 'step');
            if (label.length === 0) {
              continue;
            }
            const st = this.str(sr, 'status').toLowerCase();
            const td = new TodoItem();
            td.id = this.str(sr, 'id') || `step_${s}`;
            td.label = label;
            td.done = st === 'completed' || st === 'done' || sr['done'] === true || sr['completed'] === true;
            td.active = st === 'running' || st === 'in_progress' || st === 'active' || st === 'working';
            td.failed = st === 'failed' || st === 'error';
            td.skipped = st === 'skipped' || st === 'cancelled';
            if (td.active) {
              anyStepRunning = true;
            }
            if (td.failed) {
              anyStepFailed = true;
            }
            parsedTodos.push(td);
          }
          if (parsedTodos.length > 0) {
            const todoMsg = new ThreadMessageItem();
            todoMsg.id = itemId;
            todoMsg.kind = 'todo_list';
            todoMsg.role = 'assistant';
            todoMsg.runId = this.str(item, 'runId');
            todoMsg.title = this.str(item, 'title');
            todoMsg.todoItems = parsedTodos;
            const rawStatus = this.str(item, 'status').toLowerCase();
            todoMsg.toolStatus = (rawStatus === 'running' || rawStatus === 'in_progress' || anyStepRunning)
              ? 'running'
              : (rawStatus === 'failed' || anyStepFailed ? 'failed' : 'completed');
            const todoTimeIso = this.str(item, 'updatedAt') || this.str(item, 'completedAt') || this.str(item, 'startedAt') || this.str(item, 'createdAt');
            todoMsg.timestamp = this.formatIsoShort(todoTimeIso);
            const todoMs = parseIsoMs(todoTimeIso);
            if (todoMs > 0) {
              itemTimeMsById.set(todoMsg.id, todoMs);
            }
            parsed.push(todoMsg);
          }
        }
        continue;
      }

      if (itemType === 'compaction' || itemType === 'context_compaction' || itemType === 'contextcompaction') {
        flushTools();
        const cRunId = this.str(item, 'runId');
        const resolvedState = resolveCompactionLifecycle(this.str(item, 'status'), cRunId);
        const normStatus: ToolRunStatus = resolvedState[0];
        const isStopped: boolean = resolvedState[1];
        const beforeTokens = readNonNegInt(item, ['beforeTokenCount', 'preTokens', 'tokensBefore', 'beforeTokens']);
        const afterTokens = readNonNegInt(item, ['afterTokenCount', 'postTokens', 'tokensAfter', 'afterTokens', 'estimatedTokensAfter']);
        const summaryText = this.str(item, 'summary') || this.str(item, 'text');
        const explicitTrigger = this.str(item, 'idleCompaction');
        const cTimeIso = this.str(item, 'completedAt') || this.str(item, 'updatedAt') || this.str(item, 'createdAt');
        const cMs = parseIsoMs(cTimeIso);

        // Merge into existing compaction placeholder for the same run (or immediate prior auto-compact placeholder)
        let targetItem: ThreadMessageItem | undefined = cRunId.length > 0 ? compactionItemByRunId.get(cRunId) : undefined;
        let mergedViaPrevTail = false;
        if (targetItem === undefined && parsed.length > 0) {
          const prevTail = parsed[parsed.length - 1];
          if (
            prevTail.kind === 'compaction' &&
            prevTail.compactionTrigger.length > 0 &&
            prevTail.compactionBeforeTokens < 0 &&
            prevTail.compactionAfterTokens < 0 &&
            (cRunId.length === 0 || prevTail.runId.length === 0 || prevTail.runId === cRunId)
          ) {
            targetItem = prevTail;
            mergedViaPrevTail = true;
          }
        }
        if (targetItem !== undefined) {
          targetItem.toolStatus = normStatus;
          targetItem.compactionStopped = isStopped;
          targetItem.compactionItemId = itemId;
          if (explicitTrigger.length > 0 && targetItem.compactionTrigger.length === 0) {
            targetItem.compactionTrigger = explicitTrigger;
          }
          if (mergedViaPrevTail && cRunId.length > 0) {
            targetItem.runId = cRunId;
            compactionItemByRunId.set(cRunId, targetItem);
            if (targetItem.compactionTrigger.length > 0) {
              autoCompactRunIds.add(cRunId);
            }
          }
          // Preserve initial beforeTokens when a run performs multiple compactions; always advance afterTokens
          if (beforeTokens >= 0 && targetItem.compactionBeforeTokens < 0) {
            targetItem.compactionBeforeTokens = beforeTokens;
          }
          if (afterTokens >= 0) {
            targetItem.compactionAfterTokens = afterTokens;
          }
          if (summaryText.length > 0) {
            targetItem.text = summaryText;
          }
          if (cTimeIso.length > 0) {
            targetItem.timestamp = this.formatIsoShort(cTimeIso);
          }
          if (cMs > 0) {
            itemTimeMsById.set(targetItem.id, cMs);
          }
          continue;
        }

        const cItem = new ThreadMessageItem();
        cItem.id = itemId;
        cItem.compactionItemId = itemId;
        cItem.kind = 'compaction';
        cItem.role = 'system';
        cItem.runId = cRunId;
        cItem.compactionTrigger = explicitTrigger;
        cItem.compactionBeforeTokens = beforeTokens;
        cItem.compactionAfterTokens = afterTokens;
        cItem.compactionStopped = isStopped;
        cItem.toolStatus = normStatus;
        cItem.text = summaryText;
        cItem.timestamp = this.formatIsoShort(cTimeIso);
        if (cMs > 0) {
          itemTimeMsById.set(cItem.id, cMs);
        }
        if (cRunId.length > 0) {
          compactionItemByRunId.set(cRunId, cItem);
          if (explicitTrigger.length > 0) {
            autoCompactRunIds.add(cRunId);
          }
        }
        parsed.push(cItem);
        continue;
      }

      if (itemType.indexOf('plan') >= 0) {
        flushTools();
        const planId = this.str(item, 'planId');
        const planObj = planId.length > 0 ? plansById.get(planId) : undefined;
        const planText = (planObj !== undefined ? this.str(planObj, 'markdown') : '') ||
          this.str(item, 'markdown') ||
          this.str(item, 'text');
        if (planText.length > 0) {
          const pItem = new ThreadMessageItem();
          pItem.id = itemId;
          pItem.kind = 'proposed_plan';
          pItem.role = 'assistant';
          pItem.planId = planId;
          pItem.text = planText;
          parsed.push(pItem);
        }
        continue;
      }
    }

    flushTools();

    // Fallback to raw messages only if visibleTurnItems & turnItems were empty
    if (visibleRows.length === 0 && Array.isArray(rawMessages)) {
      const list = rawMessages as Object[];
      for (let i = 0; i < list.length; i++) {
        const mObj = list[i] as Record<string, Object>;
        const role = this.str(mObj, 'role') || 'assistant';
        const text = this.str(mObj, 'text') || this.str(mObj, 'content');
        const atts = this.extractAttachmentsFromRaw(mObj['attachments']);
        if (text.length === 0 && atts.length === 0) {
          continue;
        }
        if (role === 'user' && (text.trim() === 'Background task completed.' || text.trim().startsWith('<SYSTEM_MESSAGE>'))) {
          continue;
        }
        if (role === 'user') {
          const idleCompactMode = resolveIdleCompactionMode(mObj, undefined, text);
          if (idleCompactMode.length > 0) {
            const cItem = new ThreadMessageItem();
            cItem.id = this.str(mObj, 'id') || `rm-compact-${i}`;
            cItem.kind = 'compaction';
            cItem.role = 'system';
            cItem.compactionTrigger = idleCompactMode;
            cItem.toolStatus = 'completed';
            cItem.timestamp = this.formatIsoShort(this.str(mObj, 'createdAt'));
            parsed.push(cItem);
            continue;
          }
        }
        const item = new ThreadMessageItem();
        item.id = this.str(mObj, 'id') || `rm-${i}`;
        item.role = role;
        item.kind = role === 'user' ? 'user_message' : (role === 'system' ? 'system_notice' : 'assistant_message');
        item.text = text;
        item.attachments = atts;
        item.timestamp = this.formatIsoShort(this.str(mObj, 'createdAt'));
        const rmMs = parseIsoMs(this.str(mObj, 'updatedAt') || this.str(mObj, 'createdAt'));
        if (rmMs > 0) {
          itemTimeMsById.set(item.id, rmMs);
        }
        parsed.push(item);
      }
    }

    // Inject per-turn status & work duration footers at the BOTTOM of each turn:
    // - Active turn: unified live status + ticking elapsed timer right beneath the latest progress
    // - Completed turn: calm hairline summary footer closing the turn ("Worked for Xm Ys" / "工作了 X 分 Y 秒")
    const withRunFooters: ThreadMessageItem[] = [];
    const usedFooterIds = new Set<string>();
    const detectActiveRunPhase = (turnItemsInGroup: ThreadMessageItem[]): string => {
      for (let k = turnItemsInGroup.length - 1; k >= 0; k--) {
        const it = turnItemsInGroup[k];
        if (it.kind === 'assistant_message' && it.isStreaming) {
          return 'generating';
        }
        if (it.kind === 'tool_group' && it.toolStatus === 'running') {
          for (let j = it.toolCalls.length - 1; j >= 0; j--) {
            const tc = it.toolCalls[j];
            if (tc.status === 'running') {
              if (tc.category === 'thinking' || tc.category === 'command' || tc.category === 'edit' || tc.category === 'search') {
                return tc.category;
              }
              return 'tool';
            }
          }
          return 'tool';
        }
        if (it.kind === 'subagent' && it.toolStatus === 'running') {
          return 'subagent';
        }
      }
      if (turnItemsInGroup.length === 0) {
        return 'thinking';
      }
      return 'working';
    };

    const buildRunDurationItem = (
      runId: string,
      anchorKey: string,
      userMsgTimeMs: number,
      turnItemsInGroup: ThreadMessageItem[]
    ): ThreadMessageItem | null => {
      if (runId.length > 0 && autoCompactRunIds.has(runId)) {
        return null;
      }
      const runObj = runId.length > 0 ? runsById.get(runId) : undefined;
      let startMs = 0;
      let durationMs = 0;
      let isActive = false;
      let runIsTerminal = false;

      if (runObj !== undefined) {
        const st = this.str(runObj, 'status').toLowerCase();
        isActive = st === 'running' || st === 'starting' || st === 'preparing' || st === 'queued' || (runId.length > 0 && runId === activeRunId);
        runIsTerminal =
          !isActive &&
          (st === 'completed' ||
            st === 'idle' ||
            st === 'settled' ||
            st === 'failed' ||
            st === 'error' ||
            st === 'interrupted' ||
            st === 'cancelled' ||
            st === 'canceled');
        startMs =
          parseIsoMs(this.str(runObj, 'startedAt')) ||
          parseIsoMs(this.str(runObj, 'requestedAt')) ||
          parseIsoMs(this.str(runObj, 'createdAt')) ||
          userMsgTimeMs;
        const rawDur = runObj['durationMs'];
        if (!isActive && typeof rawDur === 'number' && Number.isFinite(rawDur as number) && (rawDur as number) > 0) {
          durationMs = Math.round(rawDur as number);
        } else {
          const endMs =
            parseIsoMs(this.str(runObj, 'completedAt')) ||
            parseIsoMs(this.str(runObj, 'finishedAt')) ||
            parseIsoMs(this.str(runObj, 'endedAt')) ||
            parseIsoMs(this.str(runObj, 'settledAt')) ||
            parseIsoMs(this.str(runObj, 'failedAt')) ||
            parseIsoMs(this.str(runObj, 'interruptedAt')) ||
            parseIsoMs(this.str(runObj, 'updatedAt'));
          if (endMs > startMs && startMs > 0) {
            durationMs = endMs - startMs;
          }
        }
      }

      // Fallback to authentic turn item timestamps if run metadata didn't carry duration yet
      if (startMs === 0) {
        startMs = userMsgTimeMs;
      }
      if (!isActive && !runIsTerminal) {
        for (let k = 0; k < turnItemsInGroup.length; k++) {
          const it = turnItemsInGroup[k];
          if (it.isStreaming || (it.kind === 'tool_group' && it.toolStatus === 'running')) {
            isActive = true;
            break;
          }
        }
      }
      if (!isActive && durationMs === 0 && startMs > 0) {
        let maxItemMs = 0;
        for (let k = 0; k < turnItemsInGroup.length; k++) {
          const tMs = itemTimeMsById.get(turnItemsInGroup[k].id) ?? 0;
          if (tMs > maxItemMs) {
            maxItemMs = tMs;
          }
        }
        if (maxItemMs > startMs && (maxItemMs - startMs) < 12 * 3600 * 1000) {
          durationMs = maxItemMs - startMs;
        }
      }

      if (!isActive && durationMs < 1000) {
        return null;
      }
      // Avoid dual-spinner overlap when a manual `/compact` turn's only active item is already a running CompactionNoticeView
      if (
        isActive &&
        turnItemsInGroup.length === 1 &&
        turnItemsInGroup[0].kind === 'compaction' &&
        turnItemsInGroup[0].toolStatus === 'running'
      ) {
        return null;
      }
      if (isActive && startMs <= 0) {
        startMs = Date.now();
      }
      let footerId = `run_dur_${runId.length > 0 ? runId : anchorKey}`;
      if (usedFooterIds.has(footerId)) {
        footerId = `${footerId}_${anchorKey}`;
      }
      usedFooterIds.add(footerId);
      const durItem = new ThreadMessageItem();
      durItem.id = footerId;
      durItem.kind = 'run_duration';
      durItem.role = 'assistant';
      durItem.runId = runId;
      durItem.runStartMs = startMs;
      durItem.runDurationMs = durationMs;
      durItem.runIsActive = isActive;
      durItem.runPhase = isActive ? detectActiveRunPhase(turnItemsInGroup) : '';
      return durItem;
    };

    let idxCursor = 0;
    let turnSeq = 0;
    while (idxCursor < parsed.length) {
      const cur = parsed[idxCursor];
      if (cur.kind === 'user_message') {
        withRunFooters.push(cur);
        const userMs = itemTimeMsById.get(cur.id) ?? 0;
        let runIdForTurn = cur.runId;
        if (runIdForTurn.length === 0 && cur.messageId.length > 0) {
          const rByMsg = runsByUserMsgId.get(cur.messageId);
          if (rByMsg !== undefined) {
            runIdForTurn = this.str(rByMsg, 'id');
          }
        }
        idxCursor++;
        const turnGroup: ThreadMessageItem[] = [];
        const hasLaterSameRunItem = (startIdx: number, targetRunId: string): boolean => {
          if (targetRunId.length === 0) {
            return false;
          }
          for (let look = startIdx; look < parsed.length && parsed[look].kind !== 'user_message'; look++) {
            if (parsed[look].runId === targetRunId) {
              return true;
            }
          }
          return false;
        };
        while (idxCursor < parsed.length && parsed[idxCursor].kind !== 'user_message') {
          const ag = parsed[idxCursor];
          // Keep standalone auto-compaction rows outside the previous turn ONLY when they belong to a separate
          // auto-compact run and no subsequent item before the next user_message belongs to the current turn.
          const isStandaloneAutoCompact = ag.kind === 'compaction' && (
            (ag.runId.length > 0 && autoCompactRunIds.has(ag.runId)) ||
            (ag.compactionTrigger.length > 0 && (ag.runId.length === 0 || (runIdForTurn.length > 0 && ag.runId !== runIdForTurn)))
          );
          if (isStandaloneAutoCompact && !hasLaterSameRunItem(idxCursor + 1, runIdForTurn)) {
            break;
          }
          if (ag.runId.length > 0) {
            if (activeRunId.length > 0 && ag.runId === activeRunId) {
              runIdForTurn = activeRunId;
            } else if (runIdForTurn.length === 0) {
              runIdForTurn = ag.runId;
            }
          }
          turnGroup.push(ag);
          idxCursor++;
        }
        const isLastTurn = idxCursor >= parsed.length;
        if (isLastTurn && activeRunId.length > 0) {
          runIdForTurn = activeRunId;
        }
        for (let k = 0; k < turnGroup.length; k++) {
          withRunFooters.push(turnGroup[k]);
        }
        const durFooter = buildRunDurationItem(runIdForTurn, cur.id || `t_${turnSeq}`, userMs, turnGroup);
        if (durFooter !== null) {
          withRunFooters.push(durFooter);
        }
        turnSeq++;
      } else if (cur.kind === 'compaction') {
        // Standalone auto-compaction notice (between turns): emit cleanly with NO noisy "Worked for Xs" footer
        withRunFooters.push(cur);
        idxCursor++;
      } else {
        // Leading agent items without a preceding user_message (e.g. subagent child thread)
        const leadGroup: ThreadMessageItem[] = [];
        let leadRunId = '';
        let leadStartMs = 0;
        while (idxCursor < parsed.length && parsed[idxCursor].kind !== 'user_message' && parsed[idxCursor].kind !== 'compaction') {
          const ag = parsed[idxCursor];
          if (ag.runId.length > 0) {
            if (activeRunId.length > 0 && ag.runId === activeRunId) {
              leadRunId = activeRunId;
            } else if (leadRunId.length === 0) {
              leadRunId = ag.runId;
            }
          }
          const ms = itemTimeMsById.get(ag.id) ?? 0;
          if (ms > 0 && (leadStartMs === 0 || ms < leadStartMs)) {
            leadStartMs = ms;
          }
          leadGroup.push(ag);
          idxCursor++;
        }
        const isLastTurn = idxCursor >= parsed.length;
        if (isLastTurn && activeRunId.length > 0) {
          leadRunId = activeRunId;
        }
        for (let k = 0; k < leadGroup.length; k++) {
          withRunFooters.push(leadGroup[k]);
        }
        const durFooter = buildRunDurationItem(leadRunId, `lead_${turnSeq}`, leadStartMs, leadGroup);
        if (durFooter !== null) {
          withRunFooters.push(durFooter);
        }
        turnSeq++;
      }
    }
    parsed.length = 0;
    for (let i = 0; i < withRunFooters.length; i++) {
      parsed.push(withRunFooters[i]);
    }

    // Index turnItems by requestId so we can enrich runtimeRequests with full structured questions & approval options!
    const requestItemById = new Map<string, Record<string, Object>>();
    const allTurnItems = Array.isArray(projection['turnItems']) ? (projection['turnItems'] as Object[]) : visibleRows;
    for (let i = 0; i < allTurnItems.length; i++) {
      const outer = allTurnItems[i] as Record<string, Object>;
      const ti = outer['item'] !== undefined && outer['item'] !== null
        ? (outer['item'] as Record<string, Object>) : outer;
      const reqId = this.str(ti, 'requestId');
      if (reqId.length > 0) {
        requestItemById.set(reqId, ti);
      }
    }

    // Hydrate docked PendingRuntimeRequests (multi-question interactive cards + multi-option approvals)
    const parsedPending: PendingRuntimeRequest[] = [];
    const rawReqs = projection['runtimeRequests'];
    if (Array.isArray(rawReqs)) {
      const rList = rawReqs as Object[];
      for (let i = 0; i < rList.length; i++) {
        const rObj = rList[i] as Record<string, Object>;
        if (this.str(rObj, 'status') !== 'pending') {
          continue;
        }
        const reqId = this.str(rObj, 'requestId') || this.str(rObj, 'id') || `req-${i}`;
        const joined = requestItemById.get(reqId);
        const req = new PendingRuntimeRequest();
        req.requestId = reqId;
        const rawKind = this.str(rObj, 'kind') || (joined !== undefined ? this.str(joined, 'type') : '');
        const isUserInput = rawKind === 'user_input' || rawKind === 'user_input_request';
        req.kind = isUserInput ? 'user_input' : 'approval';
        req.title = (joined !== undefined ? this.str(joined, 'title') : '') ||
          this.str(rObj, 'title') || this.str(rObj, 'kind') ||
          (isUserInput ? I18n.text('需要你的回复', 'Input needed') : I18n.text('需要审批确认', 'Approval needed'));
        req.detail = (joined !== undefined ? (this.str(joined, 'detail') || this.str(joined, 'command')) : '') ||
          this.str(rObj, 'description') || this.str(rObj, 'command') || '';
        req.reason = (joined !== undefined ? this.str(joined, 'reason') : '') || this.str(rObj, 'reason');
        req.canRespond = rObj['canRespond'] !== false && this.str(rObj, 'availability') !== 'not_resumable';
        req.dismissible = (joined !== undefined && joined['dismissible'] === true) || rObj['dismissible'] === true;

        if (isUserInput) {
          const rawQuestions = (joined !== undefined ? joined['questions'] : undefined) ?? rObj['questions'];
          if (Array.isArray(rawQuestions)) {
            const qList = rawQuestions as Object[];
            const parsedQs: PendingUserQuestion[] = [];
            for (let qIdx = 0; qIdx < qList.length; qIdx++) {
              const qo = qList[qIdx] as Record<string, Object>;
              const pq = new PendingUserQuestion();
              pq.id = this.str(qo, 'id') || `q-${qIdx}`;
              pq.header = this.str(qo, 'header');
              pq.question = this.str(qo, 'question') || this.str(qo, 'prompt') || pq.header;
              pq.multiSelect = qo['multiSelect'] === true || qo['isMultiSelect'] === true;
              pq.required = qo['required'] !== false;
              pq.allowCustomAnswer = qo['allowCustomAnswer'] !== false;
              pq.initialAnswer = this.str(qo, 'initialAnswer');
              const rawOpts = qo['options'];
              if (Array.isArray(rawOpts)) {
                const oList = rawOpts as Object[];
                const parsedOpts: PendingQuestionOption[] = [];
                for (let oIdx = 0; oIdx < oList.length; oIdx++) {
                  const rawOpt = oList[oIdx];
                  const po = new PendingQuestionOption();
                  if (typeof rawOpt === 'string') {
                    po.label = rawOpt;
                    po.value = rawOpt;
                  } else if (rawOpt !== null && typeof rawOpt === 'object') {
                    const oo = rawOpt as Record<string, Object>;
                    po.label = this.str(oo, 'label') || this.str(oo, 'value');
                    po.value = this.str(oo, 'value') || po.label;
                    po.description = this.str(oo, 'description');
                    po.preview = this.str(oo, 'preview');
                  }
                  if (po.label.length > 0) {
                    parsedOpts.push(po);
                  }
                }
                pq.options = parsedOpts;
              }
              if (pq.question.length > 0) {
                parsedQs.push(pq);
              }
            }
            req.questions = parsedQs;
          }
        } else {
          const rawAppOpts = (joined !== undefined ? joined['options'] : undefined) ?? rObj['options'];
          const parsedAppOpts: PendingApprovalOption[] = [];
          if (Array.isArray(rawAppOpts)) {
            const aList = rawAppOpts as Object[];
            for (let aIdx = 0; aIdx < aList.length; aIdx++) {
              const ao = aList[aIdx] as Record<string, Object>;
              const opt = new PendingApprovalOption();
              opt.decision = this.str(ao, 'decision') || 'accept';
              opt.label = this.str(ao, 'label') || opt.decision;
              parsedAppOpts.push(opt);
            }
          }
          if (parsedAppOpts.length === 0) {
            const allowOnce = new PendingApprovalOption();
            allowOnce.decision = 'accept';
            allowOnce.label = I18n.text('允许本次', 'Allow once');
            const allowSession = new PendingApprovalOption();
            allowSession.decision = 'acceptForSession';
            allowSession.label = I18n.text('本次会话始终允许', 'Allow for session');
            const decline = new PendingApprovalOption();
            decline.decision = 'decline';
            decline.label = I18n.text('拒绝', 'Decline');
            parsedAppOpts.push(allowOnce, allowSession, decline);
          }
          req.options = parsedAppOpts;
        }
        parsedPending.push(req);
      }
    }
    this.pendingRequestsByThread.set(threadId, parsedPending);
    if (this.selectedThreadId === threadId) {
      this.pendingRequests = parsedPending.slice();
    }
    if (fromDiskCache) {
      for (let rIdx = 0; rIdx < parsedPending.length; rIdx++) {
        const pr = parsedPending[rIdx];
        if (pr.requestId.length > 0) {
          this.notifiedRequestIds.add(pr.requestId);
        }
      }
    } else if (
      this.liveShellBaselineSynced &&
      this.settings.notificationsEnabled &&
      this.settings.notifyNeedsInput &&
      parsedPending.length > 0
    ) {
      const thMeta = this.threadsById.get(threadId) ?? this.allThreadsById.get(threadId);
      if (!(thMeta !== undefined && thMeta.archived) && (thMeta === undefined || !thMeta.isSubagent)) {
        const isFirstHydrationBaseline = !hadPriorProjection &&
          this.lastNotifiedStatusByThread.get(threadId) === 'attention';
        for (let rIdx = 0; rIdx < parsedPending.length; rIdx++) {
          const pr = parsedPending[rIdx];
          if (pr.requestId.length > 0 && !this.notifiedRequestIds.has(pr.requestId)) {
            this.notifiedRequestIds.add(pr.requestId);
            if (isFirstHydrationBaseline) {
              continue;
            }
            const snippet: string = pr.detail.length > 0
              ? pr.detail
              : (pr.reason.length > 0
                  ? pr.reason
                  : (pr.questions.length > 0 ? pr.questions[0].question : pr.title));
            this.dispatchThreadNotification(
              threadId,
              thMeta !== undefined ? thMeta.title : I18n.text('会话', 'Thread'),
              thMeta !== undefined ? thMeta.projectName : '',
              pr.kind === 'approval' ? 'approval' : 'needs_input',
              snippet
            );
          }
        }
      }
    }

    // Hydrate pendingBackgroundTasks & sync projection.thread metadata (runtimeMode, interactionMode, modelSelection)
    const rawBgList: Object[] = [];
    const projThreadObj = this.obj(projection, 'thread');
    if (detailSummary !== undefined && Object.keys(projThreadObj).length > 0) {
      const snapBranch = this.str(projThreadObj, 'branch');
      if (snapBranch.length > 0) {
        detailSummary.branch = snapBranch;
      }
      const snapWorktree = this.str(projThreadObj, 'worktreePath');
      if (snapWorktree.length > 0) {
        detailSummary.worktreePath = snapWorktree;
      }
      const snapRm = this.parseValidRuntimeMode(this.str(projThreadObj, 'runtimeMode'));
      if (snapRm !== null) {
        detailSummary.runtimeMode = snapRm;
      }
      const snapIm = this.parseValidInteractionMode(this.str(projThreadObj, 'interactionMode'));
      if (snapIm !== null) {
        detailSummary.interactionMode = snapIm;
      }
      if (projThreadObj['modelSelection'] !== undefined) {
        const snapModelSel = this.obj(projThreadObj, 'modelSelection');
        const snapProvId = this.str(projThreadObj, 'providerInstanceId') ||
          this.str(snapModelSel, 'instanceId') ||
          this.str(snapModelSel, 'providerInstanceId') ||
          this.str(snapModelSel, 'provider');
        if (snapProvId.length > 0) {
          detailSummary.providerId = snapProvId;
          detailSummary.providerLabel = this.resolveProviderDisplayName(snapProvId);
          detailSummary.providerDriver = this.resolveProviderDriver(snapProvId);
        }
        const snapModelSlug = this.str(snapModelSel, 'model');
        if (snapModelSlug.length > 0) {
          detailSummary.modelId = snapModelSlug;
          detailSummary.modelLabel = this.resolveModelDisplayName(snapModelSlug, detailSummary.providerId);
        }
        const snapEffort = this.extractEffortFromModelSelection(snapModelSel);
        if (snapEffort !== null) {
          detailSummary.effort = snapEffort;
        }
      } else {
        const snapProvOnly = this.str(projThreadObj, 'providerInstanceId');
        if (snapProvOnly.length > 0) {
          detailSummary.providerId = snapProvOnly;
          detailSummary.providerLabel = this.resolveProviderDisplayName(snapProvOnly);
          detailSummary.providerDriver = this.resolveProviderDriver(snapProvOnly);
        }
      }
    }
    const provThreadObj = this.obj(projection, 'providerThread');
    const bgSources: (Object | undefined)[] = [
      projection['pendingBackgroundTasks'],
      projThreadObj['pendingBackgroundTasks'],
      provThreadObj['pendingBackgroundTasks'],
      snap['pendingBackgroundTasks']
    ];
    for (let sIdx = 0; sIdx < bgSources.length; sIdx++) {
      if (Array.isArray(bgSources[sIdx])) {
        const arr = bgSources[sIdx] as Object[];
        for (let bIdx = 0; bIdx < arr.length; bIdx++) {
          rawBgList.push(arr[bIdx]);
        }
      }
    }
    const bgTurnItems = Array.isArray(projection['turnItems'])
      ? (projection['turnItems'] as Object[])
      : visibleRows;
    const parsedBgTasks = this.parsePendingBackgroundTasks(rawBgList, bgTurnItems);
    if (parsedBgTasks.length > 0) {
      this.backgroundTasksByThread.set(threadId, parsedBgTasks);
    } else {
      this.backgroundTasksByThread.delete(threadId);
    }
    if (this.selectedThreadId === threadId) {
      this.backgroundTasks = parsedBgTasks.slice();
      if (parsedBgTasks.length === 0) {
        this.isStoppingBackgroundTasks = false;
      }
    }
    for (let tIdx = 0; tIdx < this.threads.length; tIdx++) {
      if (this.threads[tIdx].id === threadId) {
        this.threads[tIdx].backgroundTaskCount = parsedBgTasks.length;
        break;
      }
    }
    this.syncBackgroundKeepAliveState('work_change');

    // Hydrate server-side queuedRuns into currentQueue
    const rawQueued = projection['queuedRuns'];
    if (Array.isArray(rawQueued)) {
      const qArr = rawQueued as Object[];
      const parsedQueue: QueuedMessage[] = [];
      for (let i = 0; i < qArr.length; i++) {
        const qr = qArr[i] as Record<string, Object>;
        const qm = new QueuedMessage();
        qm.id = this.str(qr, 'runId') || this.str(qr, 'id') || `qr-${i}`;
        qm.text = this.str(qr, 'text') || this.str(qr, 'prompt');
        qm.createdAt = this.formatIsoShort(this.str(qr, 'createdAt'));
        qm.intent = this.str(qr, 'intent') || 'queue';
        const qAtts = qr['attachments'];
        qm.attachmentCount = Array.isArray(qAtts) ? (qAtts as Object[]).length : 0;
        parsedQueue.push(qm);
      }
      this.queuedByThread.set(threadId, parsedQueue);
      if (this.selectedThreadId === threadId) {
        this.currentQueue = parsedQueue.slice();
      }
      const th = this.activeThread();
      if (th !== null && th.id === threadId) {
        th.queuedCount = parsedQueue.length;
      }
    }

    // Preserve user-expanded state & incrementally reconcile ALL items (including empty lists & parallel tool groups!)
    const prevList = this.messagesByThread.get(threadId);
    const prevById = new Map<string, ThreadMessageItem>();
    if (prevList !== undefined) {
      for (let i = 0; i < prevList.length; i++) {
        prevById.set(prevList[i].id, prevList[i]);
      }
    }
    const reconciled: ThreadMessageItem[] = [];
    let anyStructureChanged = prevList === undefined || prevList.length !== parsed.length;
    let anyContentChanged = anyStructureChanged;
    for (let i = 0; i < parsed.length; i++) {
      const inc = parsed[i];
      if (this.isTimelineItemExpanded(threadId, inc.id)) {
        inc.expanded = true;
      }
      const prev = prevById.get(inc.id);
      if (prev !== undefined && prev.kind === inc.kind) {
        let toolsSame = prev.toolCalls.length === inc.toolCalls.length;
        if (toolsSame) {
          for (let t = 0; t < inc.toolCalls.length; t++) {
            const pt = prev.toolCalls[t];
            const it = inc.toolCalls[t];
            if (
              pt.id !== it.id ||
              pt.status !== it.status ||
              pt.title !== it.title ||
              pt.subtitle !== it.subtitle ||
              pt.output !== it.output
            ) {
              toolsSame = false;
              break;
            }
          }
        }
        let todosSame = prev.todoItems.length === inc.todoItems.length;
        if (todosSame) {
          for (let s = 0; s < inc.todoItems.length; s++) {
            const ps = prev.todoItems[s];
            const is = inc.todoItems[s];
            if (
              ps.id !== is.id ||
              ps.label !== is.label ||
              ps.done !== is.done ||
              ps.active !== is.active ||
              ps.failed !== is.failed ||
              ps.skipped !== is.skipped
            ) {
              todosSame = false;
              break;
            }
          }
        }
        const same =
          prev.text === inc.text &&
          prev.title === inc.title &&
          prev.subtitle === inc.subtitle &&
          prev.toolStatus === inc.toolStatus &&
          prev.attachments.length === inc.attachments.length &&
          prev.isStreaming === inc.isStreaming &&
          prev.expanded === inc.expanded &&
          prev.subagentChildThreadId === inc.subagentChildThreadId &&
          prev.subagentSummary === inc.subagentSummary &&
          prev.subagentModel === inc.subagentModel &&
          prev.messageId === inc.messageId &&
          prev.runId === inc.runId &&
          prev.runStartMs === inc.runStartMs &&
          prev.runDurationMs === inc.runDurationMs &&
          prev.runIsActive === inc.runIsActive &&
          prev.runPhase === inc.runPhase &&
          prev.revertCheckpointId === inc.revertCheckpointId &&
          prev.revertScopeId === inc.revertScopeId &&
          prev.revertHasFiles === inc.revertHasFiles &&
          prev.compactionTrigger === inc.compactionTrigger &&
          prev.compactionBeforeTokens === inc.compactionBeforeTokens &&
          prev.compactionAfterTokens === inc.compactionAfterTokens &&
          prev.compactionStopped === inc.compactionStopped &&
          prev.compactionItemId === inc.compactionItemId &&
          toolsSame &&
          todosSame;
        if (!same) {
          // Mutate existing @ObservedV2 instance in place so ArkUI V2 only re-renders changed @Trace fields!
          prev.text = inc.text;
          prev.title = inc.title;
          prev.subtitle = inc.subtitle;
          prev.toolStatus = inc.toolStatus;
          prev.toolCalls = inc.toolCalls;
          prev.attachments = inc.attachments;
          prev.isStreaming = inc.isStreaming;
          prev.expanded = inc.expanded;
          prev.todoItems = inc.todoItems;
          prev.subagentChildThreadId = inc.subagentChildThreadId;
          prev.subagentDriver = inc.subagentDriver;
          prev.subagentModel = inc.subagentModel;
          prev.subagentSummary = inc.subagentSummary;
          prev.subagentRole = inc.subagentRole;
          prev.messageId = inc.messageId;
          prev.runId = inc.runId;
          prev.runStartMs = inc.runStartMs;
          prev.runDurationMs = inc.runDurationMs;
          prev.runIsActive = inc.runIsActive;
          prev.runPhase = inc.runPhase;
          prev.revertCheckpointId = inc.revertCheckpointId;
          prev.revertScopeId = inc.revertScopeId;
          prev.revertHasFiles = inc.revertHasFiles;
          prev.compactionTrigger = inc.compactionTrigger;
          prev.compactionBeforeTokens = inc.compactionBeforeTokens;
          prev.compactionAfterTokens = inc.compactionAfterTokens;
          prev.compactionStopped = inc.compactionStopped;
          prev.compactionItemId = inc.compactionItemId;
          prev.timestamp = inc.timestamp;
          anyContentChanged = true;
        }
        reconciled.push(prev);
        if (!anyStructureChanged && prevList !== undefined && prevList[i] !== prev) {
          anyStructureChanged = true;
          anyContentChanged = true;
        }
        continue;
      }
      anyStructureChanged = true;
      anyContentChanged = true;
      reconciled.push(inc);
    }

    // Preserve any in-flight optimistic user messages (e.g. while uploading attachments)
    // until the server projection includes that messageId!
    const inFlightOpt = this.pendingOptimisticByThread.get(threadId);
    if (inFlightOpt !== undefined && inFlightOpt.length > 0) {
      const presentMsgIds = new Set<string>();
      for (let i = 0; i < reconciled.length; i++) {
        if (reconciled[i].messageId.length > 0) {
          presentMsgIds.add(reconciled[i].messageId);
        }
        presentMsgIds.add(reconciled[i].id);
      }
      const stillPending: ThreadMessageItem[] = [];
      for (let i = 0; i < inFlightOpt.length; i++) {
        const opt = inFlightOpt[i];
        if (!presentMsgIds.has(opt.id) && !presentMsgIds.has(opt.messageId)) {
          reconciled.push(opt);
          stillPending.push(opt);
          anyStructureChanged = true;
          anyContentChanged = true;
        }
      }
      if (stillPending.length > 0) {
        this.pendingOptimisticByThread.set(threadId, stillPending);
      } else {
        this.pendingOptimisticByThread.delete(threadId);
      }
    }

    this.lastThreadResyncAt = Date.now();
    // Clear any superseded buffered text-deltas for this thread since rawProjection already holds them
    this.dropPendingTextDeltasForThread(threadId);
    // Bounded LRU cache for messagesByThread (max 12 threads to keep RSS lean & zero GC jank!)
    if (this.messagesByThread.has(threadId)) {
      this.messagesByThread.delete(threadId);
    } else if (this.messagesByThread.size >= 12) {
      const oldestTid = this.messagesByThread.keys().next().value as string | undefined;
      if (oldestTid !== undefined && oldestTid !== this.selectedThreadId) {
        this.messagesByThread.delete(oldestTid);
      }
    }
    this.messagesByThread.set(threadId, reconciled);
    if (this.selectedThreadId === threadId) {
      if (this.isTimelineScrolling && this.currentMessages.length > 0) {
        // User is actively dragging/flinging the timeline: defer UI array sync until scroll stops!
        this.deferredWindowSyncThreadId = threadId;
      } else {
        const windowChanged = this.syncVisibleWindowForSelectedThread(reconciled, false);
        if (anyContentChanged || windowChanged) {
          this.streamRevision++;
        }
      }
    }
    if (!fromDiskCache && reconciled.length > 0) {
      this.schedulePersistThreadCache(threadId);
    }
    this.addDiagnostic('info', 'thread', `Hydrated ${reconciled.length} timeline items & ${parsedPending.length} pending req(s) & ${parsedBgTasks.length} bg task(s) for ${threadId}`);
  }

  private clearTimelineThrottleTimers(): void {
    if (this.scrollIdleSafetyTimer !== -1) {
      clearTimeout(this.scrollIdleSafetyTimer);
      this.scrollIdleSafetyTimer = -1;
    }
    if (this.deltaFlushTimer !== -1) {
      clearTimeout(this.deltaFlushTimer);
      this.deltaFlushTimer = -1;
    }
    if (this.projectionApplyTimer !== -1) {
      clearTimeout(this.projectionApplyTimer);
      this.projectionApplyTimer = -1;
    }
    this.pendingDeltaFrames.clear();
    this.pendingProjectionApplyThreadId = '';
    this.deferredWindowSyncThreadId = '';
  }

  private dropPendingTextDeltasForThread(threadId: string): void {
    if (this.pendingDeltaFrames.size === 0) {
      return;
    }
    const prefix = `${threadId}|`;
    const toDelete: string[] = [];
    this.pendingDeltaFrames.forEach((_v: PendingTextDelta, k: string) => {
      if (k.startsWith(prefix)) {
        toDelete.push(k);
      }
    });
    for (let i = 0; i < toDelete.length; i++) {
      this.pendingDeltaFrames.delete(toDelete[i]);
    }
  }

  /**
   * Called by `ThreadDetailView` on `List.onScrollStart` / `onScrollStop`.
   * While the user's finger is dragging or flinging, incoming WS deltas and projection updates
   * stay buffered in RAM so 100% of main-thread frame budget goes to silky 120Hz scrolling.
   */
  setTimelineScrolling(scrolling: boolean): void {
    if (scrolling) {
      this.isTimelineScrolling = true;
      if (this.scrollIdleSafetyTimer !== -1) {
        clearTimeout(this.scrollIdleSafetyTimer);
      }
      // Safety net: always unfreeze even if a fling is interrupted without firing onScrollStop
      this.scrollIdleSafetyTimer = setTimeout(() => {
        this.scrollIdleSafetyTimer = -1;
        if (this.isTimelineScrolling) {
          this.setTimelineScrolling(false);
        }
      }, SCROLL_IDLE_SAFETY_MS);
      return;
    }
    if (this.scrollIdleSafetyTimer !== -1) {
      clearTimeout(this.scrollIdleSafetyTimer);
      this.scrollIdleSafetyTimer = -1;
    }
    if (!this.isTimelineScrolling) {
      return;
    }
    this.isTimelineScrolling = false;
    // Flush buffered work in a single crisp micro-batch now that scroll is idle
    const pendingProjTid = this.pendingProjectionApplyThreadId;
    if (pendingProjTid.length > 0) {
      this.flushCoalescedProjectionApply(pendingProjTid);
    }
    if (this.deferredWindowSyncThreadId.length > 0) {
      const defTid = this.deferredWindowSyncThreadId;
      this.deferredWindowSyncThreadId = '';
      if (defTid === this.selectedThreadId) {
        const full = this.messagesByThread.get(defTid);
        if (full !== undefined) {
          this.syncVisibleWindowForSelectedThread(full, false);
          this.streamRevision++;
        }
      }
    }
    if (this.pendingDeltaFrames.size > 0) {
      this.flushPendingTextDeltas();
    }
  }

  private collectUserTurnStartIndices(fullList: ThreadMessageItem[]): number[] {
    const indices: number[] = [];
    for (let i = 0; i < fullList.length; i++) {
      if (fullList[i].kind === 'user_message') {
        indices.push(i);
      }
    }
    return indices;
  }

  private computeTailWindow(fullList: ThreadMessageItem[], forceResetWindow: boolean): TailWindowSlice {
    const total = fullList.length;
    if (total === 0) {
      return { startIdx: 0, hiddenTurns: 0, hiddenItems: 0 };
    }
    if (!forceResetWindow && this.windowShowAll) {
      return { startIdx: 0, hiddenTurns: 0, hiddenItems: 0 };
    }
    const userIndices = this.collectUserTurnStartIndices(fullList);

    // If an anchor item is already pinned for this open thread session, keep starting at that exact item
    // so incoming tail turns NEVER shift items out from under the user while reading!
    if (!forceResetWindow && this.windowAnchorItemId.length > 0) {
      for (let i = 0; i < total; i++) {
        if (fullList[i].id === this.windowAnchorItemId) {
          let hiddenT = 0;
          for (let u = 0; u < userIndices.length; u++) {
            if (userIndices[u] < i) {
              hiddenT++;
            } else {
              break;
            }
          }
          return { startIdx: i, hiddenTurns: hiddenT, hiddenItems: i };
        }
      }
      // Anchor vanished (e.g. checkpoint revert) -> recompute default tail window below
      this.windowAnchorItemId = '';
    }

    if (userIndices.length > 0) {
      let startIdx = 0;
      if (userIndices.length > DEFAULT_VISIBLE_TURNS) {
        startIdx = userIndices[userIndices.length - DEFAULT_VISIBLE_TURNS];
      }
      // Hard item budget for mega-threads (e.g. 2,400+ item agent sessions where 5 turns = 300+ tool items!):
      // Keep initial mount bounded to <= MAX_INITIAL_WINDOW_ITEMS so 120Hz scrolling stays effortless!
      if (total - startIdx > MAX_INITIAL_WINDOW_ITEMS) {
        const minBudgetStart = total - MAX_INITIAL_WINDOW_ITEMS;
        // Prefer a clean user-turn boundary inside [total - 48 .. total - 18] if one exists
        let alignedStart = -1;
        for (let u = userIndices.length - 1; u >= 0; u--) {
          const ui = userIndices[u];
          if (ui >= Math.max(0, total - 48) && ui <= total - 12) {
            alignedStart = ui;
          }
        }
        startIdx = alignedStart >= 0 ? alignedStart : minBudgetStart;
      }
      if (startIdx <= 0) {
        this.windowAnchorItemId = '';
        return { startIdx: 0, hiddenTurns: 0, hiddenItems: 0 };
      }
      let hiddenTurns = 0;
      for (let u = 0; u < userIndices.length; u++) {
        if (userIndices[u] < startIdx) {
          hiddenTurns++;
        } else {
          break;
        }
      }
      this.windowAnchorItemId = fullList[startIdx].id;
      return { startIdx, hiddenTurns, hiddenItems: startIdx };
    }

    // Subagent / pure-tool timeline with no user_message markers -> fall back to item window
    if (total <= FALLBACK_ITEM_WINDOW) {
      this.windowAnchorItemId = '';
      return { startIdx: 0, hiddenTurns: 0, hiddenItems: 0 };
    }
    const startIdx = total - FALLBACK_ITEM_WINDOW;
    this.windowAnchorItemId = fullList[startIdx].id;
    return { startIdx, hiddenTurns: 0, hiddenItems: startIdx };
  }

  private syncVisibleWindowForSelectedThread(fullList: ThreadMessageItem[], forceResetWindow: boolean): boolean {
    const sliceInfo = this.computeTailWindow(fullList, forceResetWindow);
    const startIdx = sliceInfo.startIdx;
    const windowLen = fullList.length - startIdx;
    let changed = false;

    if (this.hiddenTurnCount !== sliceInfo.hiddenTurns) {
      this.hiddenTurnCount = sliceInfo.hiddenTurns;
      changed = true;
    }
    if (this.hiddenMessageCount !== sliceInfo.hiddenItems) {
      this.hiddenMessageCount = sliceInfo.hiddenItems;
      changed = true;
    }
    if (this.totalMessageCount !== fullList.length) {
      this.totalMessageCount = fullList.length;
      changed = true;
    }

    const cur = this.currentMessages;
    if (!forceResetWindow && cur.length === windowLen) {
      let allSameRef = true;
      for (let i = 0; i < windowLen; i++) {
        if (cur[i] !== fullList[startIdx + i]) {
          allSameRef = false;
          break;
        }
      }
      if (allSameRef) {
        return changed;
      }
    }

    // Fast O(k) incremental tail-append path: if existing visible prefix is identical and only new tail items were added,
    // push directly onto the @Trace array instead of replacing the entire array reference!
    if (!forceResetWindow && cur.length > 0 && windowLen > cur.length) {
      let prefixSame = true;
      for (let i = 0; i < cur.length; i++) {
        if (cur[i] !== fullList[startIdx + i]) {
          prefixSame = false;
          break;
        }
      }
      if (prefixSame) {
        for (let i = cur.length; i < windowLen; i++) {
          this.currentMessages.push(fullList[startIdx + i]);
        }
        return true;
      }
    }

    this.currentMessages = startIdx === 0 ? fullList.slice() : fullList.slice(startIdx);
    return true;
  }

  /**
   * Expands the visible timeline window backward by `turnStep` full turns (0ms local RAM slice).
   * Returns the exact number of newly prepended items so `ThreadDetailView` can keep scroll anchored!
   */
  loadEarlierTurns(turnStep: number = DEFAULT_VISIBLE_TURNS): number {
    const tid = this.selectedThreadId;
    if (tid.length === 0) {
      return 0;
    }
    const fullList = this.messagesByThread.get(tid);
    if (fullList === undefined || fullList.length === 0) {
      return 0;
    }
    const curSlice = this.computeTailWindow(fullList, false);
    const oldStart = curSlice.startIdx;
    if (oldStart <= 0) {
      return 0;
    }
    const userIndices = this.collectUserTurnStartIndices(fullList);
    let newStart = 0;
    if (userIndices.length > 0) {
      let turnsBeforeOldStart = 0;
      for (let u = 0; u < userIndices.length; u++) {
        if (userIndices[u] < oldStart) {
          turnsBeforeOldStart++;
        } else {
          break;
        }
      }
      if (turnsBeforeOldStart <= turnStep && oldStart <= LOAD_EARLIER_ITEM_CAP) {
        newStart = 0;
        this.windowShowAll = true;
        this.windowAnchorItemId = '';
      } else {
        const targetTurnIdx = Math.max(0, turnsBeforeOldStart - turnStep);
        const turnAlignedStart = turnsBeforeOldStart > 0 ? userIndices[targetTurnIdx] : 0;
        // On mega-threads where 5 turns contain 300+ items, cap per-click expansion to LOAD_EARLIER_ITEM_CAP
        // so tapping "Load earlier" never stalls the main thread!
        if (oldStart - turnAlignedStart > LOAD_EARLIER_ITEM_CAP) {
          newStart = Math.max(0, oldStart - LOAD_EARLIER_ITEM_CAP);
        } else {
          newStart = turnAlignedStart;
        }
        if (newStart === 0) {
          this.windowShowAll = true;
          this.windowAnchorItemId = '';
        } else {
          this.windowAnchorItemId = fullList[newStart].id;
        }
      }
    } else {
      const stepItems = Math.max(10, turnStep * 5);
      newStart = Math.max(0, oldStart - stepItems);
      if (newStart === 0) {
        this.windowShowAll = true;
        this.windowAnchorItemId = '';
      } else {
        this.windowAnchorItemId = fullList[newStart].id;
      }
    }
    const addedCount = oldStart - newStart;
    if (addedCount <= 0) {
      return 0;
    }
    this.timelineWindowVersion++;
    this.syncVisibleWindowForSelectedThread(fullList, false);
    return addedCount;
  }

  compactTimelineWindowToTail(): void {
    const tid = this.selectedThreadId;
    if (tid.length === 0) {
      return;
    }
    const fullList = this.messagesByThread.get(tid);
    if (fullList === undefined || fullList.length <= MAX_INITIAL_WINDOW_ITEMS) {
      return;
    }
    this.windowAnchorItemId = '';
    this.windowShowAll = false;
    this.timelineWindowVersion++;
    this.syncVisibleWindowForSelectedThread(fullList, true);
  }

  /**
   * Fetches full conversation history on demand when a bounded-cached thread has older turns on the host,
   * keeping the user's current top-visible message anchored and expanding 5 earlier turns immediately!
   */
  async loadMoreRemoteHistory(): Promise<number> {
    const tid = this.selectedThreadId;
    if (tid.length === 0 || this.isLoadingRemoteHistory || this.rpcClient === null || !this.rpcClient.isConnected()) {
      return 0;
    }
    const prevFirstId = this.currentMessages.length > 0 ? this.currentMessages[0].id : '';
    const curEnvEpoch = this.envEpoch;
    this.isLoadingRemoteHistory = true;
    try {
      const snap = await this.rpcClient.fetchThreadSnapshotHttp(tid);
      if (curEnvEpoch !== this.envEpoch || this.selectedThreadId !== tid || snap === null) {
        return 0;
      }
      // Anchor at previous top item so applying the full history never jumps the scroll viewport!
      if (prevFirstId.length > 0) {
        this.windowAnchorItemId = prevFirstId;
        this.windowShowAll = false;
      }
      this.applyThreadSnapshot(tid, snap, false, false);
      return this.loadEarlierTurns(DEFAULT_VISIBLE_TURNS);
    } catch (err) {
      this.showToast(I18n.text(`加载历史记录失败：${String(err)}`, `Failed to load earlier history: ${String(err)}`), true);
      return 0;
    } finally {
      if (this.selectedThreadId === tid) {
        this.isLoadingRemoteHistory = false;
      }
    }
  }

  loadAllEarlierTurns(): number {
    const tid = this.selectedThreadId;
    if (tid.length === 0) {
      return 0;
    }
    const fullList = this.messagesByThread.get(tid);
    if (fullList === undefined || fullList.length === 0) {
      return 0;
    }
    const oldStart = this.computeTailWindow(fullList, false).startIdx;
    if (oldStart <= 0) {
      return 0;
    }
    this.windowShowAll = true;
    this.windowAnchorItemId = '';
    this.timelineWindowVersion++;
    this.syncVisibleWindowForSelectedThread(fullList, false);
    return oldStart;
  }

  private scheduleCoalescedProjectionApply(threadId: string): void {
    this.pendingProjectionApplyThreadId = threadId;
    if (this.isTimelineScrolling && this.selectedThreadId === threadId) {
      // Wait for scroll stop (or safety watchdog) to avoid mid-scroll re-parse & layout churn
      return;
    }
    if (this.projectionApplyTimer !== -1) {
      return;
    }
    this.projectionApplyTimer = setTimeout(() => {
      this.projectionApplyTimer = -1;
      const tid = this.pendingProjectionApplyThreadId;
      if (tid.length > 0) {
        this.flushCoalescedProjectionApply(tid);
      }
    }, PROJECTION_COALESCE_INTERVAL_MS);
  }

  private flushCoalescedProjectionApply(threadId: string): void {
    if (this.projectionApplyTimer !== -1) {
      clearTimeout(this.projectionApplyTimer);
      this.projectionApplyTimer = -1;
    }
    if (this.pendingProjectionApplyThreadId === threadId) {
      this.pendingProjectionApplyThreadId = '';
    }
    const projection = this.rawProjectionByThread.get(threadId);
    if (projection === undefined) {
      return;
    }
    const wrap: Record<string, Object> = {};
    wrap['projection'] = projection;
    this.applyThreadSnapshot(threadId, wrap, true);
  }

  private scheduleDeltaFlush(): void {
    if (this.deltaFlushTimer !== -1) {
      return;
    }
    this.deltaFlushTimer = setTimeout(() => {
      this.deltaFlushTimer = -1;
      if (!this.isTimelineScrolling) {
        this.flushPendingTextDeltas();
      }
    }, DELTA_FLUSH_INTERVAL_MS);
  }

  private flushPendingTextDeltas(): void {
    if (this.deltaFlushTimer !== -1) {
      clearTimeout(this.deltaFlushTimer);
      this.deltaFlushTimer = -1;
    }
    if (this.pendingDeltaFrames.size === 0) {
      return;
    }
    const entries: PendingTextDelta[] = [];
    this.pendingDeltaFrames.forEach((v: PendingTextDelta) => {
      entries.push(v);
    });
    this.pendingDeltaFrames.clear();

    let touchedSelected = false;
    for (let e = 0; e < entries.length; e++) {
      const entry = entries[e];
      const list = this.messagesByThread.get(entry.threadId);
      if (list === undefined || list.length === 0) {
        continue;
      }
      if (entry.isToolReasoning) {
        let updated = false;
        for (let i = list.length - 1; i >= Math.max(0, list.length - 8) && !updated; i--) {
          const m = list[i];
          if (m.kind === 'tool_group' && m.toolCalls.length > 0) {
            for (let t = m.toolCalls.length - 1; t >= 0; t--) {
              const tc = m.toolCalls[t];
              if (tc.id === entry.targetId || (entry.mirrorId.length > 0 && tc.id === entry.mirrorId)) {
                tc.output = entry.text.length > 3000 ? `${entry.text.substring(0, 3000)}…` : entry.text;
                tc.subtitle = this.compactLabel(entry.text, 72);
                if (entry.done) {
                  tc.status = 'completed';
                }
                updated = true;
                break;
              }
            }
          }
        }
        if (updated && entry.threadId === this.selectedThreadId) {
          touchedSelected = true;
        }
      } else {
        let matched: ThreadMessageItem | null = null;
        for (let i = list.length - 1; i >= 0; i--) {
          const m = list[i];
          if (
            (entry.mirrorId.length > 0 && m.id === entry.mirrorId) ||
            (entry.targetId.length > 0 && (m.id === entry.targetId || m.planId === entry.targetId))
          ) {
            matched = m;
            break;
          }
        }
        if (matched === null) {
          for (let i = list.length - 1; i >= Math.max(0, list.length - 3); i--) {
            if (list[i].kind === 'assistant_message' && list[i].isStreaming) {
              matched = list[i];
              break;
            }
          }
        }
        if (matched !== null) {
          if (matched.text !== entry.text) {
            matched.text = entry.text;
          }
          const nextStreaming = !entry.done;
          if (matched.isStreaming !== nextStreaming) {
            matched.isStreaming = nextStreaming;
          }
          // Keep the trailing live run footer synchronized to "generating" as tokens stream in
          const tailFooter = list[list.length - 1];
          if (tailFooter !== undefined && tailFooter.kind === 'run_duration' && tailFooter.runIsActive && nextStreaming) {
            if (tailFooter.runPhase !== 'generating') {
              tailFooter.runPhase = 'generating';
            }
          }
          if (entry.threadId === this.selectedThreadId) {
            touchedSelected = true;
          }
        }
      }
      if (entry.done) {
        this.schedulePersistThreadCache(entry.threadId);
      }
    }
    if (touchedSelected) {
      this.streamRevision++;
    }
  }

  private scheduleThreadResync(threadId: string, immediate: boolean = false): void {
    if (this.rpcClient === null || !this.rpcClient.isConnected() || threadId.length === 0) {
      return;
    }
    if (this.threadResyncInFlight) {
      this.threadResyncPendingAfterInFlight = true;
      return;
    }
    if (this.threadResyncTimer !== -1) {
      if (!immediate) {
        return;
      }
      clearTimeout(this.threadResyncTimer);
      this.threadResyncTimer = -1;
    }
    const elapsed = Date.now() - this.lastThreadResyncAt;
    const delayMs = immediate ? 30 : Math.max(80, 260 - elapsed);
    this.threadResyncTimer = setTimeout(() => {
      this.threadResyncTimer = -1;
      if (this.rpcClient === null || !this.rpcClient.isConnected() || this.selectedThreadId !== threadId) {
        return;
      }
      this.threadResyncInFlight = true;
      this.threadResyncPendingAfterInFlight = false;
      this.lastThreadResyncAt = Date.now();
      const resyncToken = ++this.threadResyncSeq;
      const useBoundedResync =
        this.hasMoreHistoryByThread.get(threadId) !== false ||
        (!this.windowShowAll && this.windowAnchorItemId.length === 0);
      const fetchPromise = useBoundedResync
        ? this.rpcClient.fetchThreadBoundedSnapshotHttp(threadId)
        : this.rpcClient.fetchThreadSnapshotHttp(threadId);
      fetchPromise.then((snap: Record<string, Object> | null) => {
        if (resyncToken !== this.threadResyncSeq) {
          return;
        }
        if (snap !== null) {
          this.applyThreadSnapshot(threadId, snap, false, false, true);
        }
      }).catch((_e: Error) => {}).finally(() => {
        if (resyncToken !== this.threadResyncSeq) {
          return;
        }
        this.threadResyncInFlight = false;
        if (this.threadResyncPendingAfterInFlight && this.selectedThreadId.length > 0) {
          const nextTid = this.selectedThreadId;
          this.threadResyncPendingAfterInFlight = false;
          this.scheduleThreadResync(nextTid, false);
        }
      });
    }, delayMs);
  }

  private scheduleShellResync(immediate: boolean = false): void {
    if (this.rpcClient === null || !this.rpcClient.isConnected()) {
      return;
    }
    if (this.shellResyncInFlight) {
      this.shellResyncPendingAfterInFlight = true;
      return;
    }
    if (this.shellResyncTimer !== -1) {
      if (!immediate) {
        return;
      }
      clearTimeout(this.shellResyncTimer);
      this.shellResyncTimer = -1;
    }
    const elapsed = Date.now() - this.lastShellResyncAt;
    const delayMs = immediate ? 60 : Math.max(220, 900 - elapsed);
    this.shellResyncTimer = setTimeout(() => {
      this.shellResyncTimer = -1;
      if (this.rpcClient === null || !this.rpcClient.isConnected()) {
        return;
      }
      this.shellResyncInFlight = true;
      this.shellResyncPendingAfterInFlight = false;
      this.lastShellResyncAt = Date.now();
      const shellToken = ++this.shellResyncSeq;
      this.rpcClient.fetchShellSnapshotHttp().then((shell: Record<string, Object> | null) => {
        if (shellToken !== this.shellResyncSeq) {
          return;
        }
        if (shell !== null) {
          this.applyShellSnapshot(shell, true);
        }
      }).catch((_e: Error) => {}).finally(() => {
        if (shellToken !== this.shellResyncSeq) {
          return;
        }
        this.shellResyncInFlight = false;
        if (this.shellResyncPendingAfterInFlight) {
          this.shellResyncPendingAfterInFlight = false;
          this.scheduleShellResync(false);
        }
      });
    }, delayMs);
  }

  private upsertProjectionEntity(projection: Record<string, Object>, arrayKey: string, entity: Record<string, Object>): void {
    const id = this.str(entity, 'id');
    if (id.length === 0) {
      return;
    }
    const raw = projection[arrayKey];
    const list: Object[] = Array.isArray(raw) ? (raw as Object[]) : [];
    for (let i = list.length - 1; i >= 0; i--) {
      const cur = list[i] as Record<string, Object>;
      if (this.str(cur, 'id') === id) {
        list[i] = entity;
        projection[arrayKey] = list;
        return;
      }
    }
    list.push(entity);
    projection[arrayKey] = list;
  }

  private upsertVisibleTurnItemInProjection(projection: Record<string, Object>, turnItem: Record<string, Object>): void {
    const id = this.str(turnItem, 'id');
    if (id.length === 0) {
      return;
    }
    const raw = projection['visibleTurnItems'];
    const rows: Object[] = Array.isArray(raw) ? (raw as Object[]) : [];
    for (let i = rows.length - 1; i >= 0; i--) {
      const row = rows[i] as Record<string, Object>;
      const inner = row['item'] !== undefined && row['item'] !== null ? (row['item'] as Record<string, Object>) : row;
      if (this.str(row, 'sourceItemId') === id || this.str(inner, 'id') === id || this.str(row, 'id') === id) {
        if (row['item'] !== undefined && row['item'] !== null) {
          row['item'] = turnItem;
        } else {
          rows[i] = turnItem;
        }
        projection['visibleTurnItems'] = rows;
        return;
      }
    }
    const wrapped: Record<string, Object> = {};
    wrapped['sourceItemId'] = id;
    wrapped['visibility'] = 'local';
    wrapped['item'] = turnItem;
    rows.push(wrapped);
    projection['visibleTurnItems'] = rows;
  }

  /**
   * Official Protocol v2 in-place thread domain event reducer (mirrors `orchestrationV2Projection.ts`):
   * Reduces live WS `kind: "event"` frames directly into local projection in <0.5ms with ZERO HTTP round-trip!
   */
  private applyThreadDomainEvent(threadId: string, seq: number, ev: Record<string, Object>): boolean {
    const curSeq = this.threadSequenceById.get(threadId) ?? 0;
    if (seq > 0 && seq <= curSeq) {
      return true;
    }
    // Note: Protocol v2 orchestration_events.sequence is a GLOBAL workspace sequence shared across all threads
    // and subagents (NOT strictly +1 per thread). Only guard against duplicate/out-of-order (seq <= curSeq),
    // and defer commitSeq() until the event is actually reduced locally!
    const evType = this.str(ev, 'type');
    const payload = this.obj(ev, 'payload');
    const projection = this.rawProjectionByThread.get(threadId);
    if (projection === undefined) {
      return false;
    }

    const commitSeq = (): void => {
      if (seq > 0) {
        this.threadSequenceById.set(threadId, seq);
        this.lastStaleReconciledSeqByThread.delete(threadId);
      }
    };

    if (evType === 'message.updated') {
      commitSeq();
      this.upsertProjectionEntity(projection, 'messages', payload);
      this.scheduleCoalescedProjectionApply(threadId);
      return true;
    }
    if (evType === 'turn-item.updated') {
      commitSeq();
      this.upsertProjectionEntity(projection, 'turnItems', payload);
      this.upsertVisibleTurnItemInProjection(projection, payload);
      this.scheduleCoalescedProjectionApply(threadId);
      return true;
    }
    if (evType === 'plan.updated') {
      commitSeq();
      this.upsertProjectionEntity(projection, 'plans', payload);
      this.scheduleCoalescedProjectionApply(threadId);
      return true;
    }
    if (evType === 'subagent.updated') {
      commitSeq();
      this.upsertProjectionEntity(projection, 'subagents', payload);
      this.scheduleCoalescedProjectionApply(threadId);
      return true;
    }
    if (evType === 'runtime-request.updated') {
      commitSeq();
      this.upsertProjectionEntity(projection, 'runtimeRequests', payload);
      this.scheduleCoalescedProjectionApply(threadId);
      return true;
    }
    if (evType === 'run.created' || evType === 'run.updated' || evType === 'run.background-work-cancelled') {
      commitSeq();
      this.upsertProjectionEntity(projection, 'runs', payload);
      const th = this.threadsById.get(threadId) ?? this.allThreadsById.get(threadId);
      const runStatus = this.str(payload, 'status').toLowerCase();
      if (th !== undefined && runStatus.length > 0) {
        if (runStatus === 'running' || runStatus === 'starting' || runStatus === 'preparing') {
          th.status = 'working';
        } else if (runStatus === 'failed' || runStatus === 'error') {
          th.status = 'error';
        } else if (runStatus === 'completed' || runStatus === 'idle' || runStatus === 'interrupted') {
          th.status = 'idle';
        }
        this.invalidateThreadFilterCache();
      }
      this.scheduleCoalescedProjectionApply(threadId);
      return true;
    }
    if (evType === 'thread.metadata-updated') {
      commitSeq();
      projection['thread'] = payload;
      const th = this.threadsById.get(threadId) ?? this.allThreadsById.get(threadId);
      if (th !== undefined) {
        this.applyPatchToThreadSummary(th, payload);
        this.invalidateThreadFilterCache();
      }
      this.schedulePersistShellCache(this.activeEnvironmentId);
      this.schedulePersistThreadCache(threadId);
      return true;
    }
    if (
      evType === 'thread.runtime-mode-updated' ||
      evType === 'thread.interaction-mode-updated' ||
      evType === 'thread.model-selection-updated'
    ) {
      commitSeq();
      projection['thread'] = payload;
      const sum = this.threadsById.get(threadId) ?? this.allThreadsById.get(threadId);
      if (sum !== undefined) {
        this.applyPatchToThreadSummary(sum, payload);
        this.invalidateThreadFilterCache();
      }
      this.schedulePersistShellCache(this.activeEnvironmentId);
      this.schedulePersistThreadCache(threadId);
      return true;
    }
    if (evType === 'checkpoint.captured') {
      commitSeq();
      this.upsertProjectionEntity(projection, 'checkpoints', payload);
      this.scheduleCoalescedProjectionApply(threadId);
      return true;
    }
    if (evType === 'checkpoint.rollback-requested') {
      // Trigger immediate resync WITHOUT prematurely advancing threadSequenceById!
      return false;
    }
    // Non-visual lifecycle/telemetry events: advance sequence cleanly WITHOUT triggering spurious HTTP resyncs!
    if (
      evType.startsWith('provider-session.') ||
      evType.startsWith('provider-thread.') ||
      evType.startsWith('provider-turn.') ||
      evType === 'checkpoint-scope.created' ||
      evType.startsWith('context-') ||
      evType.startsWith('run-attempt.') ||
      evType === 'node.updated' ||
      evType === 'thread.visited' ||
      evType === 'thread.visit-recorded' ||
      evType === 'thread.tags-updated' ||
      evType === 'thread.tool-overrides-updated'
    ) {
      commitSeq();
      return true;
    }
    return false;
  }

  private applyTextChunkWithOffset(current: string, chunk: string, offset: number): string | null {
    if (offset >= 0) {
      if (offset > current.length) {
        // Gap detected -> signal caller to perform fast resync
        return null;
      }
      if (offset < current.length) {
        return `${current.substring(0, offset)}${chunk}`;
      }
    }
    return `${current}${chunk}`;
  }

  private syncTextDeltaIntoRawProjection(
    threadId: string,
    target: string,
    targetId: string,
    mirrorId: string,
    nextText: string,
    done: boolean
  ): void {
    const projection = this.rawProjectionByThread.get(threadId);
    if (projection === undefined) {
      return;
    }
    if (target === 'message') {
      const rawMsgs = projection['messages'];
      if (Array.isArray(rawMsgs)) {
        const mList = rawMsgs as Object[];
        for (let i = mList.length - 1; i >= 0; i--) {
          const mr = mList[i] as Record<string, Object>;
          if (this.str(mr, 'id') === targetId) {
            mr['text'] = nextText;
            if (done) mr['streaming'] = false;
            break;
          }
        }
      }
    } else if (target === 'plan') {
      const rawPlans = projection['plans'];
      if (Array.isArray(rawPlans)) {
        const pList = rawPlans as Object[];
        for (let i = pList.length - 1; i >= 0; i--) {
          const pr = pList[i] as Record<string, Object>;
          if (this.str(pr, 'id') === targetId) {
            pr['markdown'] = nextText;
            break;
          }
        }
      }
    }
    const itemIdToSync = mirrorId.length > 0 ? mirrorId : (target === 'turn-item' ? targetId : '');
    if (itemIdToSync.length > 0) {
      const updateTurnList = (rawArr: Object | undefined, wrappedInRow: boolean): void => {
        if (!Array.isArray(rawArr)) {
          return;
        }
        const tList = rawArr as Object[];
        for (let i = tList.length - 1; i >= 0; i--) {
          const row = tList[i] as Record<string, Object>;
          const tr = wrappedInRow && row['item'] !== undefined && typeof row['item'] === 'object'
            ? (row['item'] as Record<string, Object>)
            : row;
          if (this.str(tr, 'id') === itemIdToSync) {
            if (this.str(tr, 'type') === 'proposed_plan') {
              tr['markdown'] = nextText;
            } else {
              tr['text'] = nextText;
            }
            if (done) {
              tr['streaming'] = false;
              tr['status'] = 'completed';
            }
            break;
          }
        }
      };
      updateTurnList(projection['turnItems'], false);
      updateTurnList(projection['visibleTurnItems'], true);
    }
  }

  /**
   * Zero-latency token-by-token text-delta reducer (mirrors `applyOrchestrationV2ThreadTextDelta`):
   * - Validates `offset` so overlaps never duplicate text and genuine gaps trigger fast resync
   * - Mutates `@Trace` fields in-place WITHOUT cloning `currentMessages` on every token
   * - Supports `message`, `plan`, and `turn-item` (including live streaming `reasoning` blocks!)
   */
  private applyLiveTextDelta(threadId: string, delta: Record<string, Object>): boolean {
    const seq = typeof delta['sequence'] === 'number' ? (delta['sequence'] as number) : 0;
    const curSeq = this.threadSequenceById.get(threadId) ?? 0;
    if (seq > 0 && seq <= curSeq) {
      return true;
    }
    const chunk = typeof delta['chunk'] === 'string' ? (delta['chunk'] as string) : '';
    const offset = typeof delta['offset'] === 'number' ? (delta['offset'] as number) : -1;
    const done = delta['done'] === true;
    const target = this.str(delta, 'target');
    const targetId = this.str(delta, 'id');
    const mirrorId = this.str(delta, 'mirrorItemId');
    let list = this.messagesByThread.get(threadId);
    if ((list === undefined || list.length === 0) && this.pendingProjectionApplyThreadId === threadId) {
      this.flushCoalescedProjectionApply(threadId);
      list = this.messagesByThread.get(threadId);
    }
    if (list === undefined || list.length === 0) {
      return false;
    }

    const findDirectMatch = (arr: ThreadMessageItem[]): ThreadMessageItem | null => {
      for (let i = arr.length - 1; i >= 0; i--) {
        const m = arr[i];
        if (
          (mirrorId.length > 0 && (m.id === mirrorId || m.compactionItemId === mirrorId)) ||
          (targetId.length > 0 && (m.id === targetId || m.planId === targetId || m.compactionItemId === targetId))
        ) {
          return m;
        }
      }
      return null;
    };

    // 1) Check direct timeline message / plan match (if missing, flush any pending newly-created message event!)
    let matched: ThreadMessageItem | null = findDirectMatch(list);
    if (matched === null && this.pendingProjectionApplyThreadId === threadId) {
      this.flushCoalescedProjectionApply(threadId);
      list = this.messagesByThread.get(threadId) ?? list;
      matched = findDirectMatch(list);
    }

    const bufKey = `${threadId}|${target}|${targetId}|${mirrorId}`;
    if (matched === null && (target === 'message' || target === 'turn-item')) {
      // Check if delta targets a reasoning/thinking ToolCallDetail inside a tool_group!
      for (let i = list.length - 1; i >= Math.max(0, list.length - 8); i--) {
        const m = list[i];
        if (m.kind === 'tool_group' && m.toolCalls.length > 0) {
          for (let t = m.toolCalls.length - 1; t >= 0; t--) {
            const tc = m.toolCalls[t];
            if (tc.id === targetId || (mirrorId.length > 0 && tc.id === mirrorId)) {
              const prevBuf = this.pendingDeltaFrames.get(bufKey);
              const baseOut = prevBuf !== undefined ? prevBuf.text : tc.output;
              const nextOut = this.applyTextChunkWithOffset(baseOut, chunk, offset);
              if (nextOut === null) {
                return false;
              }
              if (seq > 0) {
                this.threadSequenceById.set(threadId, seq);
              }
              this.syncTextDeltaIntoRawProjection(threadId, target, targetId, mirrorId, nextOut, done);
              this.pendingDeltaFrames.set(bufKey, {
                threadId,
                target,
                targetId,
                mirrorId,
                isToolReasoning: true,
                text: nextOut,
                done
              });
              if (done && !this.isTimelineScrolling) {
                this.flushPendingTextDeltas();
              } else if (!this.isTimelineScrolling) {
                this.scheduleDeltaFlush();
              }
              return true;
            }
          }
        }
      }
      // Fallback to active streaming assistant message near tail (skipping trailing run_duration footer)
      for (let i = list.length - 1; i >= Math.max(0, list.length - 3); i--) {
        if (list[i].kind === 'assistant_message' && list[i].isStreaming) {
          matched = list[i];
          break;
        }
      }
    }
    if (matched === null) {
      return false;
    }
    const prevBuf = this.pendingDeltaFrames.get(bufKey);
    const baseText = prevBuf !== undefined ? prevBuf.text : matched.text;
    const nextText = this.applyTextChunkWithOffset(baseText, chunk, offset);
    if (nextText === null) {
      return false;
    }
    if (seq > 0) {
      this.threadSequenceById.set(threadId, seq);
    }
    this.syncTextDeltaIntoRawProjection(threadId, target, targetId, mirrorId, nextText, done);
    this.pendingDeltaFrames.set(bufKey, {
      threadId,
      target,
      targetId,
      mirrorId,
      isToolReasoning: false,
      text: nextText,
      done
    });
    if (done && !this.isTimelineScrolling) {
      this.flushPendingTextDeltas();
    } else if (!this.isTimelineScrolling) {
      this.scheduleDeltaFlush();
    }
    return true;
  }

  private applyPatchToThreadSummary(t: ThreadSummary, patch: Record<string, Object>): boolean {
    let timeChanged = false;
    const title = this.str(patch, 'title');
    if (title.length > 0) t.title = title;
    const branch = this.str(patch, 'branch');
    if (branch.length > 0) t.branch = branch;
    if (patch['archivedAt'] !== undefined) {
      const aStr = this.str(patch, 'archivedAt');
      t.archived = aStr.length > 0;
    }
    if (patch['pinnedAt'] !== undefined) {
      const pStr = this.str(patch, 'pinnedAt');
      t.pinned = pStr.length > 0;
      timeChanged = true;
    }
    if (patch['latestVisibleMessage'] !== undefined) {
      const lm = this.obj(patch, 'latestVisibleMessage');
      const txt = this.str(lm, 'text');
      if (txt.length > 0) t.previewText = txt;
    }
    const bgPatched = patch['pendingBackgroundTasks'] !== undefined && Array.isArray(patch['pendingBackgroundTasks']);
    if (bgPatched) {
      const shellBg = this.parsePendingBackgroundTasks(patch['pendingBackgroundTasks'] as Object[], []);
      t.backgroundTaskCount = shellBg.length;
      if (shellBg.length > 0) {
        this.backgroundTasksByThread.set(t.id, shellBg);
      } else {
        this.backgroundTasksByThread.delete(t.id);
      }
      if (this.selectedThreadId === t.id) {
        this.backgroundTasks = shellBg.slice();
      }
    }
    const latestRunObj = this.obj(patch, 'latestRun');
    const latestRunNestedSt = this.str(latestRunObj, 'status');
    const statusFieldTouched =
      patch['latestRunStatus'] !== undefined ||
      patch['status'] !== undefined ||
      patch['latestRun'] !== undefined ||
      patch['activeRun'] !== undefined ||
      patch['settledAt'] !== undefined ||
      patch['pendingRuntimeRequest'] !== undefined ||
      patch['hasPendingApproval'] !== undefined ||
      patch['hasPendingUserInput'] !== undefined ||
      bgPatched;
    if (statusFieldTouched) {
      const rawStatus = (
        this.str(patch, 'latestRunStatus') ||
        this.str(patch, 'status') ||
        latestRunNestedSt
      ).toLowerCase();
      const hasPendingReq =
        (patch['pendingRuntimeRequest'] !== undefined && patch['pendingRuntimeRequest'] !== null) ||
        patch['hasPendingApproval'] === true ||
        patch['hasPendingUserInput'] === true;
      const explicitlyClearedRun =
        patch['latestRunStatus'] === null ||
        patch['activeRun'] === null ||
        (bgPatched && t.backgroundTaskCount === 0 && rawStatus.length === 0 && !hasPendingReq);
      if (hasPendingReq) {
        t.status = 'attention';
      } else if (
        rawStatus === 'running' ||
        rawStatus === 'working' ||
        rawStatus === 'starting' ||
        rawStatus === 'preparing' ||
        rawStatus === 'queued' ||
        t.backgroundTaskCount > 0
      ) {
        t.status = 'working';
      } else if (patch['settledAt'] !== undefined && patch['settledAt'] !== null && this.str(patch, 'settledAt').length > 0) {
        t.status = 'settled';
      } else if (rawStatus === 'error' || rawStatus === 'failed') {
        t.status = 'error';
      } else if (
        rawStatus.length > 0 ||
        explicitlyClearedRun ||
        (patch['pendingRuntimeRequest'] === null && t.status === 'attention') ||
        (patch['hasPendingApproval'] === false && patch['hasPendingUserInput'] === false && t.status === 'attention')
      ) {
        t.status = 'idle';
      }
    }
    if (patch['runtimeMode'] !== undefined) {
      const rm = this.parseValidRuntimeMode(this.str(patch, 'runtimeMode'));
      if (rm !== null) {
        t.runtimeMode = rm;
      }
    }
    if (patch['interactionMode'] !== undefined) {
      const im = this.parseValidInteractionMode(this.str(patch, 'interactionMode'));
      if (im !== null) {
        t.interactionMode = im;
      }
    }
    if (patch['modelSelection'] !== undefined) {
      const modelSel = this.obj(patch, 'modelSelection');
      const pInstId = this.str(patch, 'providerInstanceId') ||
        this.str(modelSel, 'instanceId') ||
        this.str(modelSel, 'providerInstanceId') ||
        this.str(modelSel, 'provider');
      if (pInstId.length > 0) {
        t.providerId = pInstId;
        t.providerLabel = this.resolveProviderDisplayName(pInstId);
        t.providerDriver = this.resolveProviderDriver(pInstId);
      }
      const mSlug = this.str(modelSel, 'model');
      if (mSlug.length > 0) {
        t.modelId = mSlug;
        t.modelLabel = this.resolveModelDisplayName(mSlug, t.providerId);
      }
      const patchedEffort = this.extractEffortFromModelSelection(modelSel);
      if (patchedEffort !== null) {
        t.effort = patchedEffort;
      }
    }
    const updatedIso = this.str(patch, 'activeOrderAt') || this.str(patch, 'updatedAt');
    if (updatedIso.length > 0) {
      const parsedMs = Date.parse(updatedIso);
      if (Number.isFinite(parsedMs)) {
        t.updatedAtMs = parsedMs;
        t.updatedAt = this.formatRelativeTime(updatedIso);
        timeChanged = true;
      }
    }
    return timeChanged;
  }

  /**
   * Official Protocol v2 in-place shell event reducer (mirrors `shellReducer.ts`):
   * Applies `thread.patched`, `thread.updated`, `thread.removed`, `project.updated`, `project.removed`
   * in <0.3ms directly from WebSocket without downloading the entire shell over HTTP!
   */
  private applyShellStreamEvent(ev: Record<string, Object>): boolean {
    const kind = this.str(ev, 'kind');
    const seq = typeof ev['sequence'] === 'number' ? (ev['sequence'] as number) : 0;
    if (kind === 'snapshot-required') {
      return false;
    }
    if (kind === 'synchronized') {
      if (seq > this.shellSequence) {
        this.shellSequence = seq;
      }
      this.isSyncingShell = false;
      if (!this.liveShellBaselineSynced) {
        for (let i = 0; i < this.threads.length; i++) {
          this.lastNotifiedStatusByThread.set(this.threads[i].id, this.threads[i].status);
        }
        this.liveShellBaselineSynced = true;
      }
      this.schedulePersistShellCache(this.activeEnvironmentId);
      return true;
    }
    if (seq > 0 && seq <= this.shellSequence) {
      return true;
    }
    if (seq > 0) {
      this.shellSequence = seq;
    }
    if (kind === 'cursor') {
      return true;
    }
    if (kind === 'thread.patched') {
      const tid = this.str(ev, 'threadId');
      const location = this.str(ev, 'location');
      if (tid.length === 0) {
        return true;
      }
      if (location.length > 0 && location !== 'active') {
        const nextThreads: ThreadSummary[] = [];
        let movedThread: ThreadSummary | null = null;
        for (let i = 0; i < this.threads.length; i++) {
          if (this.threads[i].id === tid) {
            movedThread = this.threads[i];
          } else {
            nextThreads.push(this.threads[i]);
          }
        }
        if (movedThread !== null) {
          this.threads = nextThreads;
          this.rebuildThreadIndex();
        }
        if (location === 'archived') {
          let archivedTarget: ThreadSummary | null = movedThread;
          if (archivedTarget === null) {
            for (let i = 0; i < this.archivedThreads.length; i++) {
              if (this.archivedThreads[i].id === tid) {
                archivedTarget = this.archivedThreads[i];
                break;
              }
            }
          }
          if (archivedTarget === null) {
            const known = this.allThreadsById.get(tid);
            if (known !== undefined && !known.isSubagent) {
              archivedTarget = known;
            }
          }
          if (archivedTarget !== null) {
            const patch = this.obj(ev, 'patch');
            if (Object.keys(patch).length > 0) {
              this.applyPatchToThreadSummary(archivedTarget, patch);
            }
            archivedTarget.archived = true;
            this.allThreadsById.set(tid, archivedTarget);
            const nextArchived: ThreadSummary[] = [archivedTarget];
            for (let i = 0; i < this.archivedThreads.length; i++) {
              if (this.archivedThreads[i].id !== tid) {
                nextArchived.push(this.archivedThreads[i]);
              }
            }
            nextArchived.sort((a: ThreadSummary, b: ThreadSummary): number => b.updatedAtMs - a.updatedAtMs);
            this.archivedThreads = nextArchived;
            this.invalidateThreadFilterCache();
            this.lastShellFingerprint = 0;
          } else if (movedThread !== null) {
            this.invalidateThreadFilterCache();
            this.lastShellFingerprint = 0;
          }
        } else if (movedThread !== null) {
          this.invalidateThreadFilterCache();
          this.lastShellFingerprint = 0;
        }
        return true;
      }
      let existing = this.threadsById.get(tid) ?? this.allThreadsById.get(tid);
      if (existing === undefined) {
        for (let i = 0; i < this.archivedThreads.length; i++) {
          if (this.archivedThreads[i].id === tid) {
            existing = this.archivedThreads[i];
            break;
          }
        }
      }
      if (existing === undefined) {
        return false;
      }
      const patch = this.obj(ev, 'patch');
      const prevStatus: ThreadStatus = existing.status;
      const orderChanged = this.applyPatchToThreadSummary(existing, patch);
      if (location === 'active') {
        existing.archived = false;
      }
      const promotedToActive = (location === 'active' || (location.length === 0 && !existing.archived)) &&
        !this.threadsById.has(tid) &&
        !existing.isSubagent;
      if (promotedToActive) {
        if (this.archivedThreads.length > 0) {
          const remainingArchived: ThreadSummary[] = [];
          let removedFromArchived = false;
          for (let i = 0; i < this.archivedThreads.length; i++) {
            if (this.archivedThreads[i].id === tid) {
              removedFromArchived = true;
            } else {
              remainingArchived.push(this.archivedThreads[i]);
            }
          }
          if (removedFromArchived) {
            this.archivedThreads = remainingArchived;
          }
        }
        this.allThreadsById.set(tid, existing);
        const nextThreads = this.threads.slice();
        nextThreads.push(existing);
        nextThreads.sort((a: ThreadSummary, b: ThreadSummary): number => {
          if (a.pinned !== b.pinned) return a.pinned ? -1 : 1;
          return b.updatedAtMs - a.updatedAtMs;
        });
        this.threads = nextThreads;
        this.rebuildThreadIndex();
      } else if (orderChanged && !existing.isSubagent && this.threadsById.has(tid)) {
        const resorted = this.threads.slice();
        resorted.sort((a: ThreadSummary, b: ThreadSummary): number => {
          if (a.pinned !== b.pinned) return a.pinned ? -1 : 1;
          return b.updatedAtMs - a.updatedAtMs;
        });
        this.threads = resorted;
      } else if (orderChanged && existing.archived && this.archivedThreads.length > 0) {
        const resortedArchived = this.archivedThreads.slice();
        resortedArchived.sort((a: ThreadSummary, b: ThreadSummary): number => b.updatedAtMs - a.updatedAtMs);
        this.archivedThreads = resortedArchived;
      }
      this.evaluateThreadNotificationTransition(existing, prevStatus, patch);
      this.invalidateThreadFilterCache();
      this.lastShellFingerprint = 0;
      this.schedulePersistShellCache(this.activeEnvironmentId);
      this.reconcileSelectedThreadIfStale(tid, existing.status, orderChanged || prevStatus !== existing.status);
      return true;
    }
    if (kind === 'thread.updated') {
      const location = this.str(ev, 'location');
      const tObj = this.obj(ev, 'thread');
      const tid = this.str(tObj, 'id');
      if (tid.length === 0) {
        return false;
      }
      if ((location.length > 0 && location !== 'active') || !this.isListedThreadRecord(tObj)) {
        const nextThreads: ThreadSummary[] = [];
        let removed = false;
        for (let i = 0; i < this.threads.length; i++) {
          if (this.threads[i].id === tid) removed = true;
          else nextThreads.push(this.threads[i]);
        }
        if (removed) {
          this.threads = nextThreads;
          this.rebuildThreadIndex();
        }
        if (location === 'archived' && this.isListedThreadRecord(tObj)) {
          const env = this.activeEnvironment();
          const archivedItem = this.allThreadsById.get(tid) ?? new ThreadSummary();
          archivedItem.id = tid;
          archivedItem.environmentId = env !== null ? env.id : archivedItem.environmentId;
          archivedItem.projectId = this.str(tObj, 'projectId') || archivedItem.projectId;
          archivedItem.projectName = this.resolveProjectName(archivedItem.projectId);
          archivedItem.title = this.str(tObj, 'title') || archivedItem.title || 'Untitled Thread';
          archivedItem.branch = this.str(tObj, 'branch') || archivedItem.branch || 'main';
          archivedItem.worktreePath = this.str(tObj, 'worktreePath') || archivedItem.worktreePath;
          this.applyPatchToThreadSummary(archivedItem, tObj);
          archivedItem.archived = true;
          this.allThreadsById.set(tid, archivedItem);
          const nextArchived: ThreadSummary[] = [archivedItem];
          for (let i = 0; i < this.archivedThreads.length; i++) {
            if (this.archivedThreads[i].id !== tid) {
              nextArchived.push(this.archivedThreads[i]);
            }
          }
          nextArchived.sort((a: ThreadSummary, b: ThreadSummary): number => b.updatedAtMs - a.updatedAtMs);
          this.archivedThreads = nextArchived;
          this.invalidateThreadFilterCache();
          this.lastShellFingerprint = 0;
        } else if (removed) {
          this.invalidateThreadFilterCache();
          this.lastShellFingerprint = 0;
        }
        return true;
      }
      // If a thread returned to active, ensure it is removed from archivedThreads
      if (this.archivedThreads.length > 0) {
        const remainingArchived: ThreadSummary[] = [];
        let wasArchived = false;
        for (let i = 0; i < this.archivedThreads.length; i++) {
          if (this.archivedThreads[i].id === tid) {
            wasArchived = true;
          } else {
            remainingArchived.push(this.archivedThreads[i]);
          }
        }
        if (wasArchived) {
          this.archivedThreads = remainingArchived;
        }
      }
      const existing = this.threadsById.get(tid);
      if (existing !== undefined) {
        const prevStatus: ThreadStatus = existing.status;
        const orderChanged = this.applyPatchToThreadSummary(existing, tObj);
        this.evaluateThreadNotificationTransition(existing, prevStatus, tObj);
        if (orderChanged) {
          const resorted = this.threads.slice();
          resorted.sort((a: ThreadSummary, b: ThreadSummary): number => {
            if (a.pinned !== b.pinned) return a.pinned ? -1 : 1;
            return b.updatedAtMs - a.updatedAtMs;
          });
          this.threads = resorted;
        }
        this.invalidateThreadFilterCache();
        this.lastShellFingerprint = 0;
        this.reconcileSelectedThreadIfStale(tid, existing.status, orderChanged || prevStatus !== existing.status);
        return true;
      }
      // Brand new active thread created on desktop or another device -> insert immediately!
      const env = this.activeEnvironment();
      const nt = new ThreadSummary();
      nt.id = tid;
      nt.environmentId = env !== null ? env.id : '';
      nt.projectId = this.str(tObj, 'projectId');
      nt.projectName = this.resolveProjectName(nt.projectId);
      nt.title = this.str(tObj, 'title') || 'Untitled Thread';
      nt.branch = this.str(tObj, 'branch') || 'main';
      nt.worktreePath = this.str(tObj, 'worktreePath');
      this.applyPatchToThreadSummary(nt, tObj);
      this.allThreadsById.set(tid, nt);
      if (this.liveShellBaselineSynced && nt.status === 'attention') {
        this.evaluateThreadNotificationTransition(nt, 'idle', tObj);
      } else {
        this.lastNotifiedStatusByThread.set(nt.id, nt.status);
      }
      const nextThreads = this.threads.slice();
      nextThreads.push(nt);
      nextThreads.sort((a: ThreadSummary, b: ThreadSummary): number => {
        if (a.pinned !== b.pinned) return a.pinned ? -1 : 1;
        return b.updatedAtMs - a.updatedAtMs;
      });
      this.threads = nextThreads;
      this.rebuildThreadIndex();
      this.invalidateThreadFilterCache();
      this.lastShellFingerprint = 0;
      return true;
    }
    if (kind === 'thread.removed') {
      const tid = this.str(ev, 'threadId');
      if (tid.length > 0) {
        const nextThreads: ThreadSummary[] = [];
        for (let i = 0; i < this.threads.length; i++) {
          if (this.threads[i].id !== tid) nextThreads.push(this.threads[i]);
        }
        const nextArchived: ThreadSummary[] = [];
        for (let i = 0; i < this.archivedThreads.length; i++) {
          if (this.archivedThreads[i].id !== tid) nextArchived.push(this.archivedThreads[i]);
        }
        this.allThreadsById.delete(tid);
        this.threads = nextThreads;
        this.archivedThreads = nextArchived;
        this.rebuildThreadIndex();
        this.invalidateThreadFilterCache();
        this.lastShellFingerprint = 0;
      }
      return true;
    }
    if (kind === 'project.updated') {
      const pObj = this.obj(ev, 'project');
      const pid = this.str(pObj, 'id');
      if (pid.length === 0) return false;
      const env = this.activeEnvironment();
      const existing = this.projectsById.get(pid);
      const p = existing ?? new ProjectInfo();
      p.id = pid;
      p.environmentId = env !== null ? env.id : '';
      p.name = this.str(pObj, 'title') || this.str(pObj, 'name') || this.str(pObj, 'workspaceRoot') || p.name;
      p.path = this.str(pObj, 'workspaceRoot') || this.str(pObj, 'path') || p.path;
      p.defaultBranch = this.str(pObj, 'defaultBranch') || p.defaultBranch || 'main';
      if (existing === undefined) {
        const nextP = this.projects.slice();
        nextP.push(p);
        this.projects = nextP;
        this.rebuildProjectIndex();
      }
      if (p.name.length > 0) {
        if (this.archivedProjectNamesById.has(pid)) {
          this.archivedProjectNamesById.set(pid, p.name);
        }
        for (let i = 0; i < this.threads.length; i++) {
          if (this.threads[i].projectId === pid) {
            this.threads[i].projectName = p.name;
          }
        }
        for (let i = 0; i < this.archivedThreads.length; i++) {
          if (this.archivedThreads[i].projectId === pid) {
            this.archivedThreads[i].projectName = p.name;
          }
        }
      }
      this.invalidateThreadFilterCache();
      this.lastShellFingerprint = 0;
      return true;
    }
    if (kind === 'project.removed') {
      const pid = this.str(ev, 'projectId');
      if (pid.length > 0) {
        const nextP: ProjectInfo[] = [];
        for (let i = 0; i < this.projects.length; i++) {
          if (this.projects[i].id !== pid) nextP.push(this.projects[i]);
        }
        this.projects = nextP;
        this.rebuildProjectIndex();
        const fallbackName = this.resolveProjectName(pid);
        for (let i = 0; i < this.threads.length; i++) {
          if (this.threads[i].projectId === pid) {
            this.threads[i].projectName = fallbackName;
          }
        }
        for (let i = 0; i < this.archivedThreads.length; i++) {
          if (this.archivedThreads[i].projectId === pid) {
            this.archivedThreads[i].projectName = fallbackName;
          }
        }
        this.invalidateThreadFilterCache();
        this.lastShellFingerprint = 0;
      }
      return true;
    }
    return false;
  }

  private handleRemoteStreamValues(requestId: string, values: Object[]): void {
    if (values.length === 0) {
      return;
    }
    if (requestId === this.shellStreamId) {
      this.shellStreamExitRetries = 0;
      let needsShellResync = false;
      let immediateShellResync = false;
      for (let i = 0; i < values.length; i++) {
        this.shellStreamAcked = true;
        if (this.shellResumeFallbackTimer !== -1) {
          clearTimeout(this.shellResumeFallbackTimer);
          this.shellResumeFallbackTimer = -1;
        }
        const v = values[i] as Record<string, Object>;
        if (v !== null && typeof v === 'object') {
          const kind = this.str(v, 'kind');
          const snapObj = v['snapshot'] !== undefined && typeof v['snapshot'] === 'object'
            ? (v['snapshot'] as Record<string, Object>)
            : null;
          if (snapObj !== null && Array.isArray(snapObj['threads']) && (snapObj['threads'] as Object[]).length > 0) {
            this.applyShellSnapshot(v, false);
            needsShellResync = false;
          } else if (kind === 'snapshot-required') {
            needsShellResync = true;
            immediateShellResync = true;
          } else if (snapObj === null) {
            const handled = this.applyShellStreamEvent(v);
            if (!handled) {
              needsShellResync = true;
            }
          }
        }
      }
      if (needsShellResync) {
        this.scheduleShellResync(immediateShellResync);
      }
      this.syncBackgroundKeepAliveState('work_change');
    } else if (requestId === this.threadStreamId) {
      this.threadStreamAcked = true;
      this.threadStreamExitRetries = 0;
      this.lastThreadStreamFrameAtMs = Date.now();
      this.threadResumeFallbackTimer = this.clearTimer(this.threadResumeFallbackTimer);
      let needsThreadResync = false;
      let immediateThreadResync = false;
      const tid = this.threadStreamThreadId.length > 0 ? this.threadStreamThreadId : this.selectedThreadId;
      for (let i = 0; i < values.length; i++) {
        const v = values[i] as Record<string, Object>;
        if (v === null || typeof v !== 'object') {
          continue;
        }
        const kind = this.str(v, 'kind');
        if (v['projection'] !== undefined) {
          this.applyThreadSnapshot(tid, v, false);
          needsThreadResync = false;
        } else if (kind === 'synchronized' || kind === 'unknown-event') {
          const seq = typeof v['sequence'] === 'number' ? (v['sequence'] as number) : 0;
          if (seq > (this.threadSequenceById.get(tid) ?? 0)) {
            this.threadSequenceById.set(tid, seq);
            this.schedulePersistThreadCache(tid);
          }
          if (this.selectedThreadId === tid) {
            this.isLoadingThread = false;
          }
          // If server says "synchronized" yet our local timeline still shows a frozen streaming/running item
          // while shell knows the thread is NOT active (neither working nor attention), force one reconciliation!
          const thSync = this.threadsById.get(tid) ?? this.allThreadsById.get(tid);
          if (thSync !== undefined && !this.isThreadRunActiveStatus(thSync.status) && this.hasStaleActiveTimeline(tid)) {
            const curSeq = this.threadSequenceById.get(tid) ?? 0;
            const alreadyReconciledSeq = this.lastStaleReconciledSeqByThread.get(tid) ?? -1;
            if (curSeq === 0 || curSeq !== alreadyReconciledSeq) {
              this.lastStaleReconciledSeqByThread.set(tid, curSeq);
              needsThreadResync = true;
              immediateThreadResync = true;
            }
          }
        } else if (kind === 'snapshot-required') {
          needsThreadResync = true;
          immediateThreadResync = true;
        } else if (kind === 'text-delta') {
          const applied = this.applyLiveTextDelta(tid, v);
          if (!applied) {
            needsThreadResync = true;
            immediateThreadResync = true;
          }
        } else if (kind === 'event' && v['event'] !== undefined && typeof v['event'] === 'object') {
          const seq = typeof v['sequence'] === 'number' ? (v['sequence'] as number) : 0;
          const evObj = v['event'] as Record<string, Object>;
          const handled = this.applyThreadDomainEvent(tid, seq, evObj);
          if (!handled) {
            needsThreadResync = true;
          }
        } else {
          needsThreadResync = true;
        }
      }
      if (needsThreadResync) {
        this.scheduleThreadResync(tid, immediateThreadResync);
      }
    } else if (requestId === this.terminalStreamId) {
      this.handleTerminalStreamValues(values);
    } else if (requestId === this.localServersStreamId) {
      this.handleLocalServersStreamValues(values);
    } else if (requestId === this.projectClonesStreamId) {
      this.handleProjectClonesStreamValues(values);
    }
  }

  private resolveProjectName(projectId: string): string {
    const p = this.findProjectById(projectId);
    if (p !== null && p.name.length > 0) {
      return p.name;
    }
    const archivedName = this.archivedProjectNamesById.get(projectId);
    if (archivedName !== undefined && archivedName.length > 0) {
      return archivedName;
    }
    return 'Workspace';
  }

  private formatIsoShort(iso: string): string {
    if (iso.length < 16) {
      return iso.length > 0 ? iso : 'now';
    }
    const tIdx = iso.indexOf('T');
    if (tIdx > 0 && iso.length >= tIdx + 6) {
      return iso.substring(tIdx + 1, tIdx + 6);
    }
    return iso.substring(0, 10);
  }

  // --- Project Creation, Directory Browsing, Branch Lookup & Thread Launch ---

  openNewThreadSheet(startInProjectView: boolean = false): void {
    this.newThreadSubViewStack = [];
    this.newThreadSheetSubView = startInProjectView ? 'new_project' : 'main';
    this.showNewThreadSheet = true;
  }

  navigateNewThreadSubView(next: NewThreadSubView, resetStack: boolean = false): void {
    if (resetStack) {
      this.newThreadSubViewStack = [];
      this.newThreadSheetSubView = next;
      return;
    }
    if (next === this.newThreadSheetSubView) {
      return;
    }
    const nextStack = this.newThreadSubViewStack.slice();
    nextStack.push(this.newThreadSheetSubView);
    this.newThreadSubViewStack = nextStack;
    this.newThreadSheetSubView = next;
  }

  canNavigateBackInNewThreadSheet(): boolean {
    return this.newThreadSubViewStack.length > 0;
  }

  closeNewThreadSheet(): void {
    this.newThreadSubViewStack = [];
    this.newThreadSheetSubView = 'main';
    this.showNewThreadSheet = false;
  }

  handleNewThreadSheetBack(): boolean {
    if (this.newThreadSubViewStack.length > 0) {
      const nextStack = this.newThreadSubViewStack.slice();
      const prev = nextStack.pop() ?? 'main';
      this.newThreadSubViewStack = nextStack;
      this.newThreadSheetSubView = prev;
      return true;
    }
    return false;
  }

  hostPathSeparator(): string {
    const env = this.activeEnvironment();
    if (env !== null) {
      const os = env.osName.trim().toLowerCase();
      if (
        os === 'win32' ||
        os === 'windows' ||
        os.startsWith('win') ||
        os.startsWith('mingw') ||
        os.startsWith('msys') ||
        os.startsWith('cygwin') ||
        env.homeDirectory.indexOf('\\') >= 0 ||
        env.hostCwd.indexOf('\\') >= 0
      ) {
        return '\\';
      }
      if (os.length > 0) {
        return '/';
      }
    }
    // Cold-start / offline fallback before server.getConfig returns: inspect cached project paths
    for (let i = 0; i < this.projects.length; i++) {
      const p = this.projects[i].path;
      if (/^[A-Za-z]:\\/.test(p) || p.indexOf('\\') >= 0) {
        return '\\';
      }
    }
    return '/';
  }

  getManagedProjectsRoot(): string {
    const sep = this.hostPathSeparator();
    const env = this.activeEnvironment();
    if (env !== null && env.homeDirectory.length > 0) {
      const cleanHome = env.homeDirectory.replace(/[\\/]+$/, '');
      const normalizedHome = sep === '\\' ? cleanHome.replace(/\//g, '\\') : cleanHome;
      return `${normalizedHome}${sep}.t3${sep}projects`;
    }
    for (let i = 0; i < this.projects.length; i++) {
      const p = this.projects[i].path;
      const posixIdx = p.indexOf('/.t3/projects/');
      if (posixIdx > 0) {
        const raw = p.substring(0, posixIdx + '/.t3/projects'.length);
        return sep === '\\' ? raw.replace(/\//g, '\\') : raw;
      }
      const winIdx = p.indexOf('\\.t3\\projects\\');
      if (winIdx > 0) {
        const raw = p.substring(0, winIdx + '\\.t3\\projects'.length);
        return sep === '\\' ? raw : raw.replace(/\\/g, '/');
      }
    }
    return sep === '\\' ? '~\\.t3\\projects' : '~/.t3/projects';
  }

  private upsertLocalProject(projectId: string, title: string, workspaceRoot: string): ProjectInfo {
    const envId = this.activeEnvironmentId;
    const existing = this.projectsById.get(projectId);
    const p = existing ?? new ProjectInfo();
    p.id = projectId;
    p.environmentId = envId;
    p.name = title.trim().length > 0 ? title.trim() : this.folderBaseName(workspaceRoot);
    p.path = workspaceRoot;
    if (p.defaultBranch.length === 0) {
      p.defaultBranch = 'main';
    }
    if (p.currentBranch.length === 0) {
      p.currentBranch = p.defaultBranch;
    }
    if (existing === undefined) {
      const next = this.projects.slice();
      next.unshift(p);
      this.projects = next;
      this.rebuildProjectIndex();
    }
    this.lastShellFingerprint = 0;
    this.invalidateThreadFilterCache();
    this.scheduleShellResync();
    return p;
  }

  private folderBaseName(fullPath: string): string {
    const clean = fullPath.trim().replace(/[\\/]+$/, '');
    const slash = Math.max(clean.lastIndexOf('/'), clean.lastIndexOf('\\'));
    if (slash >= 0 && slash < clean.length - 1) {
      return clean.substring(slash + 1);
    }
    return clean.length > 0 ? clean : 'Project';
  }

  private generateProjectId(): string {
    const rand = Math.floor(Math.random() * 1000000).toString(36);
    return `proj-${Date.now().toString(36)}-${rand}`;
  }

  async createNewProject(name: string): Promise<ProjectInfo | null> {
    const cleanName = name.trim();
    if (cleanName.length === 0) {
      this.showToast(I18n.text('请输入项目名称', 'Enter a project name'), true);
      return null;
    }
    if (this.rpcClient === null || !this.rpcClient.isConnected()) {
      this.showToast(I18n.text('主机未连接，无法新建项目', 'Host offline — cannot create project'), true);
      return null;
    }
    try {
      const payload: Record<string, Object> = {};
      payload['name'] = cleanName;
      const resRaw = await this.rpcClient.callRpc('projects.createNew', payload, 20000);
      const res: Record<string, Object> = (resRaw !== null && resRaw !== undefined && typeof resRaw === 'object')
        ? (resRaw as Record<string, Object>)
        : {};
      const pid = this.str(res, 'projectId') || this.str(res, 'id');
      const sep = this.hostPathSeparator();
      const root = this.str(res, 'workspaceRoot') || `${this.getManagedProjectsRoot()}${sep}${cleanName}`;
      const commitErr = this.str(res, 'commitError');
      if (pid.length === 0) {
        this.showToast(I18n.text('服务端未返回有效项目 ID', 'Server returned empty projectId'), true);
        return null;
      }
      const proj = this.upsertLocalProject(pid, cleanName, root);
      this.addDiagnostic('info', 'project', `Created new project "${proj.name}" (${pid})`);
      if (commitErr.length > 0) {
        this.showToast(I18n.text(`已创建项目「${proj.name}」（初始提交提示：${commitErr}）`, `Created "${proj.name}" (init commit note)`));
      } else {
        this.showToast(I18n.text(`已创建并初始化项目「${proj.name}」`, `Created project "${proj.name}"`));
      }
      return proj;
    } catch (err) {
      const msg = this.formatRpcErrorMessage(err instanceof Error ? err.message : String(err));
      this.addDiagnostic('warn', 'project', `projects.createNew failed: ${msg}`);
      this.showToast(I18n.text(`新建项目失败：${msg}`, `Failed to create project: ${msg}`), true);
      return null;
    }
  }

  async addExistingProject(
    workspaceRoot: string,
    title: string,
    createIfMissing: boolean
  ): Promise<ProjectInfo | null> {
    const cleanRoot = workspaceRoot.trim();
    if (cleanRoot.length === 0) {
      this.showToast(I18n.text('请输入或选择主机目录路径', 'Enter or browse a host directory path'), true);
      return null;
    }
    if (this.rpcClient === null || !this.rpcClient.isConnected()) {
      this.showToast(I18n.text('主机未连接，无法添加项目', 'Host offline — cannot add project'), true);
      return null;
    }
    const cleanTitle = title.trim().length > 0 ? title.trim() : this.folderBaseName(cleanRoot);
    const projectId = this.generateProjectId();
    try {
      const payload: Record<string, Object> = {};
      payload['type'] = 'project.create';
      payload['commandId'] = `cmd-proj-${Date.now()}-${Math.floor(Math.random() * 10000)}`;
      payload['projectId'] = projectId;
      payload['title'] = cleanTitle;
      payload['workspaceRoot'] = cleanRoot;
      payload['createWorkspaceRootIfMissing'] = createIfMissing;
      const resRaw = await this.rpcClient.callRpc('projects.mutate', payload, 15000);
      const res: Record<string, Object> = (resRaw !== null && resRaw !== undefined && typeof resRaw === 'object')
        ? (resRaw as Record<string, Object>)
        : {};
      const realId = this.str(res, 'id') || this.str(res, 'projectId') || projectId;
      const realTitle = this.str(res, 'title') || cleanTitle;
      const realRoot = this.str(res, 'workspaceRoot') || cleanRoot;
      const proj = this.upsertLocalProject(realId, realTitle, realRoot);
      this.addDiagnostic('info', 'project', `Registered host directory as project "${proj.name}" (${realId})`);
      this.showToast(I18n.text(`已添加项目「${proj.name}」`, `Added project "${proj.name}"`));
      return proj;
    } catch (err) {
      const msg = this.formatRpcErrorMessage(err instanceof Error ? err.message : String(err));
      this.addDiagnostic('warn', 'project', `projects.mutate(project.create) failed: ${msg}`);
      this.showToast(I18n.text(`添加项目失败：${msg}`, `Failed to add project: ${msg}`), true);
      return null;
    }
  }

  async cloneGitProject(
    remoteUrl: string,
    title: string,
    destinationPath: string
  ): Promise<ProjectInfo | null> {
    let cleanUrl = remoteUrl.trim();
    if (cleanUrl.length === 0) {
      this.showToast(I18n.text('请输入 Git 仓库地址', 'Enter a Git repository URL'), true);
      return null;
    }
    // Support GitHub shorthand like "owner/repo"
    if (/^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/.test(cleanUrl)) {
      cleanUrl = `https://github.com/${cleanUrl}.git`;
    }
    if (this.rpcClient === null || !this.rpcClient.isConnected()) {
      this.showToast(I18n.text('主机未连接，无法克隆仓库', 'Host offline — cannot clone repository'), true);
      return null;
    }
    const derivedName = cleanUrl
      .replace(/\.git$/i, '')
      .replace(/\/+$/, '')
      .split(/[/:]/)
      .pop() ?? 'cloned-repo';
    const cleanTitle = title.trim().length > 0 ? title.trim() : derivedName;
    const sep = this.hostPathSeparator();
    const cleanDest = destinationPath.trim().length > 0
      ? destinationPath.trim()
      : `${this.getManagedProjectsRoot()}${sep}${cleanTitle}`;
    const projectId = this.generateProjectId();
    this.ensureProjectClonesStream();
    try {
      const payload: Record<string, Object> = {};
      payload['projectId'] = projectId;
      payload['title'] = cleanTitle;
      payload['createdAt'] = new Date().toISOString();
      payload['remoteUrl'] = cleanUrl;
      payload['destinationPath'] = cleanDest;
      const resRaw = await this.rpcClient.callRpc('projectClone.start', payload, 20000);
      const res: Record<string, Object> = (resRaw !== null && resRaw !== undefined && typeof resRaw === 'object')
        ? (resRaw as Record<string, Object>)
        : {};
      const realId = this.str(res, 'projectId') || projectId;
      const realCwd = this.str(res, 'cwd') || cleanDest;
      const proj = this.upsertLocalProject(realId, cleanTitle, realCwd);
      this.projectCloneOptimisticAt.set(realId, Date.now());
      let existingClone: ProjectCloneState | null = null;
      for (let i = 0; i < this.projectClones.length; i++) {
        if (this.projectClones[i].projectId === realId) {
          existingClone = this.projectClones[i];
          break;
        }
      }
      if (existingClone === null) {
        const cloneSt = new ProjectCloneState();
        cloneSt.projectId = realId;
        cloneSt.remoteUrl = cleanUrl;
        cloneSt.destinationPath = realCwd;
        cloneSt.phase = 'running';
        cloneSt.stage = 'connecting';
        cloneSt.percent = -1;
        const nextClones = this.projectClones.slice();
        nextClones.push(cloneSt);
        this.projectClones = nextClones;
      } else {
        if (existingClone.remoteUrl.length === 0) {
          existingClone.remoteUrl = cleanUrl;
        }
        if (existingClone.destinationPath.length === 0) {
          existingClone.destinationPath = realCwd;
        }
      }
      this.projectCloneRevision++;
      this.ensureProjectClonesStream();
      this.syncBackgroundKeepAliveState('work_change');
      this.addDiagnostic('info', 'project', `Started cloning repo into project "${proj.name}" (${realId})`);
      this.showToast(I18n.text(`已开始克隆并添加项目「${proj.name}」`, `Cloning repository "${proj.name}"`));
      return proj;
    } catch (err) {
      const msg = this.formatRpcErrorMessage(err instanceof Error ? err.message : String(err));
      this.addDiagnostic('warn', 'project', `projectClone.start failed: ${msg}`);
      this.showToast(I18n.text(`克隆仓库失败：${msg}`, `Clone failed: ${msg}`), true);
      return null;
    }
  }

  private ensureProjectClonesStream(): void {
    if (this.rpcClient !== null && this.rpcClient.isConnected() && this.projectClonesStreamId.length === 0) {
      const emptyPayload: Record<string, Object> = {};
      this.projectClonesStreamId = this.rpcClient.subscribeStream('subscribeProjectClones', emptyPayload);
    }
  }

  private parseValidClonePhase(raw: string): ProjectClonePhase {
    const v = raw.trim().toLowerCase();
    if (v === 'done' || v === 'completed' || v === 'succeeded') {
      return 'done';
    }
    if (v === 'failed' || v === 'error') {
      return 'failed';
    }
    if (v === 'cancelled' || v === 'canceled') {
      return 'cancelled';
    }
    return 'running';
  }

  private handleProjectClonesStreamValues(values: Object[]): void {
    if (values.length === 0) {
      return;
    }
    const snapshotArrays: Object[][] = [];
    const snapshotAuthoritative: boolean[] = [];
    const directItems: Object[] = [];
    for (let i = 0; i < values.length; i++) {
      const v = values[i];
      if (v === null || v === undefined) {
        continue;
      }
      if (Array.isArray(v)) {
        snapshotArrays.push(v as Object[]);
        snapshotAuthoritative.push(true);
      } else if (typeof v === 'object') {
        const rec = v as Record<string, Object>;
        if (Array.isArray(rec['clones'])) {
          snapshotArrays.push(rec['clones'] as Object[]);
          snapshotAuthoritative.push(true);
        } else if (Array.isArray(rec['items'])) {
          snapshotArrays.push(rec['items'] as Object[]);
          snapshotAuthoritative.push(true);
        } else if (Array.isArray(rec['snapshot'])) {
          snapshotArrays.push(rec['snapshot'] as Object[]);
          snapshotAuthoritative.push(true);
        } else if (this.str(rec, 'projectId').length > 0) {
          directItems.push(rec);
        }
      }
    }
    if (directItems.length > 0) {
      snapshotArrays.push(directItems);
      snapshotAuthoritative.push(false);
    }
    if (snapshotArrays.length === 0) {
      return;
    }

    const byId = new Map<string, ProjectCloneState>();
    for (let i = 0; i < this.projectClones.length; i++) {
      const existing = this.projectClones[i];
      if (existing.projectId.length > 0) {
        byId.set(existing.projectId, existing);
      }
    }

    let triggerShellResync = false;
    let completedToast = false;
    let failedToastMsg = '';
    const nowMs = Date.now();

    for (let s = 0; s < snapshotArrays.length; s++) {
      const snapArr = snapshotArrays[s];
      const isAuthoritative = snapshotAuthoritative[s];
      const seenIds = new Set<string>();

      for (let i = 0; i < snapArr.length; i++) {
        const rawItem = snapArr[i];
        if (rawItem === null || rawItem === undefined || typeof rawItem !== 'object') {
          continue;
        }
        const item = rawItem as Record<string, Object>;
        const pid = this.str(item, 'projectId') || this.str(item, 'id');
        if (pid.length === 0) {
          continue;
        }
        seenIds.add(pid);
        let st = byId.get(pid);
        const existedBefore = st !== undefined;
        const prevPhase: ProjectClonePhase = st !== undefined ? st.phase : 'running';
        if (st === undefined) {
          st = new ProjectCloneState();
          st.projectId = pid;
          byId.set(pid, st);
        }
        const incSeq = typeof item['sequence'] === 'number' ? (item['sequence'] as number) : 0;
        if (incSeq > 0 && st.sequence > 0 && incSeq < st.sequence) {
          continue;
        }
        st.sequence = incSeq > 0 ? incSeq : Math.max(1, st.sequence);

        const nextUrl = this.str(item, 'remoteUrl') || this.str(item, 'url');
        if (nextUrl.length > 0) {
          st.remoteUrl = nextUrl;
        }
        const nextDest = this.str(item, 'destinationPath') || this.str(item, 'cwd') || this.str(item, 'workspaceRoot');
        if (nextDest.length > 0) {
          st.destinationPath = nextDest;
        }
        const nextPhase = this.parseValidClonePhase(this.str(item, 'phase') || this.str(item, 'status'));
        const nextStage = this.str(item, 'stage');
        const nextPct = typeof item['percent'] === 'number' && Number.isFinite(item['percent'] as number)
          ? Math.round(item['percent'] as number)
          : -1;
        const nextDetail = this.str(item, 'detail') || this.str(item, 'message');
        const nextStalled = item['stalled'] === true;
        const rawErr = item['error'];
        const nextErr = typeof rawErr === 'string'
          ? rawErr
          : (rawErr !== null && rawErr !== undefined && typeof rawErr === 'object'
              ? (this.str(rawErr as Record<string, Object>, 'message') || this.str(rawErr as Record<string, Object>, 'detail'))
              : '');

        st.phase = nextPhase;
        if (nextStage.length > 0 || nextPhase !== 'running') {
          st.stage = nextStage;
        }
        st.percent = nextPct;
        st.detail = nextDetail;
        st.stalled = nextStalled;
        st.error = nextErr;

        if (existedBefore && prevPhase === 'running' && nextPhase === 'done') {
          triggerShellResync = true;
          completedToast = true;
        } else if (existedBefore && prevPhase === 'running' && nextPhase === 'failed') {
          failedToastMsg = nextErr.length > 0
            ? nextErr
            : I18n.text('仓库克隆失败', 'Repository clone failed');
        }
      }

      if (isAuthoritative) {
        byId.forEach((st: ProjectCloneState, pid: string) => {
          if (!seenIds.has(pid) && st.phase === 'running') {
            const startedAt = this.projectCloneOptimisticAt.get(pid) ?? 0;
            if (st.sequence > 0 || startedAt === 0 || (nowMs - startedAt) >= 3000) {
              st.phase = 'done';
              st.stalled = false;
              st.percent = 100;
              triggerShellResync = true;
              completedToast = true;
            }
          }
        });
      }
    }

    const nextList: ProjectCloneState[] = [];
    byId.forEach((st: ProjectCloneState) => {
      nextList.push(st);
    });
    this.projectClones = nextList;
    this.projectCloneRevision++;

    if (triggerShellResync) {
      this.scheduleShellResync(true);
    }
    this.syncBackgroundKeepAliveState('work_change');
    if (failedToastMsg.length > 0) {
      this.showToast(failedToastMsg, true);
    } else if (completedToast) {
      this.showToast(I18n.text('仓库克隆已完成', 'Repository clone completed'));
    }
  }

  getProjectCloneState(projectId: string): ProjectCloneState | null {
    const _rev = this.projectCloneRevision;
    if (_rev < 0 || projectId.length === 0) {
      return null;
    }
    for (let i = 0; i < this.projectClones.length; i++) {
      if (this.projectClones[i].projectId === projectId) {
        return this.projectClones[i];
      }
    }
    return null;
  }

  async cancelProjectClone(projectId: string): Promise<boolean> {
    if (projectId.length === 0 || this.rpcClient === null || !this.rpcClient.isConnected()) {
      this.showToast(I18n.text('主机未连接，无法取消克隆', 'Host offline — cannot cancel clone'), true);
      return false;
    }
    try {
      const payload: Record<string, Object> = {};
      payload['projectId'] = projectId;
      const resRaw = await this.rpcClient.callRpc('projectClone.cancel', payload, 10000);
      const res: Record<string, Object> = (resRaw !== null && resRaw !== undefined && typeof resRaw === 'object')
        ? (resRaw as Record<string, Object>)
        : {};
      if (res['applied'] === true) {
        const st = this.getProjectCloneState(projectId);
        if (st !== null) {
          st.phase = 'cancelled';
          st.stalled = false;
        }
        this.projectCloneRevision++;
        this.syncBackgroundKeepAliveState('work_change');
        this.showToast(I18n.text('已取消仓库克隆', 'Cancelled repository clone'));
        return true;
      }
      return false;
    } catch (err) {
      const msg = this.formatRpcErrorMessage(err instanceof Error ? err.message : String(err));
      this.addDiagnostic('warn', 'project', `projectClone.cancel failed: ${msg}`);
      this.showToast(I18n.text(`取消克隆失败：${msg}`, `Failed to cancel clone: ${msg}`), true);
      return false;
    }
  }

  async retryProjectClone(projectId: string): Promise<boolean> {
    if (projectId.length === 0 || this.rpcClient === null || !this.rpcClient.isConnected()) {
      this.showToast(I18n.text('主机未连接，无法重试克隆', 'Host offline — cannot retry clone'), true);
      return false;
    }
    this.ensureProjectClonesStream();
    const existingBefore = this.getProjectCloneState(projectId);
    const seqBefore = existingBefore !== null ? existingBefore.sequence : 0;
    try {
      const payload: Record<string, Object> = {};
      payload['projectId'] = projectId;
      const resRaw = await this.rpcClient.callRpc('projectClone.retry', payload, 15000);
      const res: Record<string, Object> = (resRaw !== null && resRaw !== undefined && typeof resRaw === 'object')
        ? (resRaw as Record<string, Object>)
        : {};
      if (res['applied'] === true) {
        this.projectCloneOptimisticAt.set(projectId, Date.now());
        let st = this.getProjectCloneState(projectId);
        if (st === null) {
          st = new ProjectCloneState();
          st.projectId = projectId;
          const nextClones = this.projectClones.slice();
          nextClones.push(st);
          this.projectClones = nextClones;
        }
        if (st.sequence === seqBefore) {
          st.phase = 'running';
          st.stage = 'connecting';
          st.error = '';
          st.detail = '';
          st.percent = -1;
          st.stalled = false;
          st.sequence = 0;
        }
        this.projectCloneRevision++;
        this.syncBackgroundKeepAliveState('work_change');
        this.showToast(I18n.text('正在重新克隆仓库…', 'Retrying repository clone…'));
        return true;
      }
      return false;
    } catch (err) {
      const msg = this.formatRpcErrorMessage(err instanceof Error ? err.message : String(err));
      this.addDiagnostic('warn', 'project', `projectClone.retry failed: ${msg}`);
      this.showToast(I18n.text(`重试克隆失败：${msg}`, `Failed to retry clone: ${msg}`), true);
      return false;
    }
  }

  async ensureScratchProject(): Promise<ProjectInfo | null> {
    if (this.rpcClient === null || !this.rpcClient.isConnected()) {
      this.showToast(I18n.text('主机未连接，无法启动临时沙箱', 'Host offline — cannot start scratch thread'), true);
      return null;
    }
    try {
      const payload: Record<string, Object> = {};
      const resRaw = await this.rpcClient.callRpc('projects.ensureScratch', payload, 12000);
      const res: Record<string, Object> = (resRaw !== null && resRaw !== undefined && typeof resRaw === 'object')
        ? (resRaw as Record<string, Object>)
        : {};
      const pid = this.str(res, 'projectId') || this.str(res, 'id');
      if (pid.length === 0) {
        return null;
      }
      const existing = this.projectsById.get(pid);
      if (existing !== undefined) {
        return existing;
      }
      const p = new ProjectInfo();
      p.id = pid;
      p.environmentId = this.activeEnvironmentId;
      p.name = I18n.text('临时沙箱', 'Scratch');
      return p;
    } catch (err) {
      const msg = this.formatRpcErrorMessage(err instanceof Error ? err.message : String(err));
      this.addDiagnostic('warn', 'project', `projects.ensureScratch failed: ${msg}`);
      this.showToast(I18n.text(`无法初始化临时沙箱：${msg}`, `Scratch setup failed: ${msg}`), true);
      return null;
    }
  }

  async browseHostDirectories(partialPath: string, cwd: string = ''): Promise<HostBrowseDirResult> {
    if (this.rpcClient === null || !this.rpcClient.isConnected()) {
      return {
        parentPath: partialPath,
        entries: [],
        error: I18n.text('主机未连接', 'Host offline')
      };
    }
    try {
      const payload: Record<string, Object> = {};
      payload['partialPath'] = partialPath.length > 0 ? partialPath : '~/';
      if (cwd.length > 0) {
        payload['cwd'] = cwd;
      }
      const resRaw = await this.rpcClient.callRpc('filesystem.browse', payload, 10000);
      const res: Record<string, Object> = (resRaw !== null && resRaw !== undefined && typeof resRaw === 'object')
        ? (resRaw as Record<string, Object>)
        : {};
      const parentPath = this.str(res, 'parentPath') || partialPath;
      const rawEntries = res['entries'];
      const entries: HostBrowseDirEntry[] = [];
      if (Array.isArray(rawEntries)) {
        const arr = rawEntries as Object[];
        for (let i = 0; i < arr.length; i++) {
          const item = arr[i] as Record<string, Object>;
          const name = this.str(item, 'name');
          const fullPath = this.str(item, 'fullPath');
          if (name.length > 0 && fullPath.length > 0) {
            entries.push({ name, fullPath });
          }
        }
      }
      return { parentPath, entries, error: '' };
    } catch (err) {
      const msg = this.formatRpcErrorMessage(err instanceof Error ? err.message : String(err));
      return { parentPath: partialPath, entries: [], error: msg };
    }
  }

  async fetchProjectBranches(projectPath: string): Promise<ProjectBranchesResult> {
    if (projectPath.trim().length === 0 || this.rpcClient === null || !this.rpcClient.isConnected()) {
      return { isRepo: false, hasPrimaryRemote: false, branches: [], error: '' };
    }
    try {
      const payload: Record<string, Object> = {};
      payload['cwd'] = projectPath;
      payload['refKind'] = 'local';
      payload['limit'] = 60;
      const resRaw = await this.rpcClient.callRpc('vcs.listRefs', payload, 10000);
      const res: Record<string, Object> = (resRaw !== null && resRaw !== undefined && typeof resRaw === 'object')
        ? (resRaw as Record<string, Object>)
        : {};
      const isRepo = res['isRepo'] === true;
      const hasPrimaryRemote = res['hasPrimaryRemote'] === true;
      const rawRefs = res['refs'];
      const branches: ProjectBranchRef[] = [];
      if (Array.isArray(rawRefs)) {
        const arr = rawRefs as Object[];
        for (let i = 0; i < arr.length; i++) {
          const r = arr[i] as Record<string, Object>;
          const name = this.str(r, 'name');
          if (name.length > 0 && r['isRemote'] !== true) {
            branches.push({
              name,
              current: r['current'] === true,
              isDefault: r['isDefault'] === true
            });
          }
        }
      }
      return { isRepo, hasPrimaryRemote, branches, error: '' };
    } catch (err) {
      const msg = this.formatRpcErrorMessage(err instanceof Error ? err.message : String(err));
      return { isRepo: false, hasPrimaryRemote: false, branches: [], error: msg };
    }
  }

  async launchNewThread(opts: LaunchThreadOptions): Promise<ThreadSummary | null> {
    const env = this.activeEnvironment();
    if (env === null || this.rpcClient === null || !this.rpcClient.isConnected()) {
      this.showToast(I18n.text('主机未连接，无法新建会话', 'Host offline — cannot create thread'), true);
      return null;
    }

    let targetProjectId = opts.projectId.trim();
    let projectName = '';
    if (opts.useScratch || targetProjectId.length === 0) {
      const scratch = await this.ensureScratchProject();
      if (scratch === null) {
        return null;
      }
      targetProjectId = scratch.id;
      projectName = scratch.name || I18n.text('临时沙箱', 'Scratch');
    } else {
      projectName = this.resolveProjectName(targetProjectId);
    }

    const cleanPrompt = opts.initialPrompt.trim();
    const rawTitle = opts.title.trim();
    const shouldGenerateTitle = rawTitle.length === 0 && cleanPrompt.length > 0;
    const cleanTitle = rawTitle.length > 0
      ? rawTitle
      : (cleanPrompt.length > 0
          ? this.compactLabel(cleanPrompt.replace(/\s+/g, ' '), 44)
          : I18n.text('新会话', 'New Thread'));

    const pickedModel = opts.modelId.length > 0
      ? opts.modelId
      : (this.models.length > 0 ? this.models[0].id : 'claude-sonnet-4-6');
    let pickedProvId = opts.providerId;
    if (pickedProvId.length === 0) {
      const modelObj: ModelOption | undefined = this.modelsByIdOnly.get(pickedModel);
      pickedProvId = modelObj !== undefined
        ? modelObj.providerId
        : (env.providers.length > 0 ? env.providers[0].id : '');
    }

    const projObj = this.findProjectById(targetProjectId);
    const defaultBase = opts.baseRef.trim().length > 0
      ? opts.baseRef.trim()
      : (projObj !== null && projObj.currentBranch.length > 0
          ? projObj.currentBranch
          : (projObj !== null && projObj.defaultBranch.length > 0 ? projObj.defaultBranch : 'main'));
    const cleanNewBranch = opts.branchName.trim();
    const displayBranch = opts.useWorktree
      ? (cleanNewBranch.length > 0 ? cleanNewBranch : defaultBase)
      : defaultBase;

    let realThreadId = '';
    let initProjection: Record<string, Object> | null = null;
    let initSeq: number = 0;
    try {
      const launchPayload: Record<string, Object> = {};
      launchPayload['commandId'] = `cmd-launch-${Date.now()}-${Math.floor(Math.random() * 10000)}`;
      launchPayload['creationSource'] = 'mobile';
      launchPayload['projectId'] = targetProjectId;
      launchPayload['title'] = cleanTitle;
      if (shouldGenerateTitle) {
        launchPayload['generateTitle'] = true;
      }

      const modelSel: Record<string, Object> = {};
      modelSel['model'] = pickedModel;
      if (pickedProvId.length > 0) {
        modelSel['instanceId'] = pickedProvId;
      }
      const wireOpts = this.buildWireReasoningOptions(pickedProvId, pickedModel, opts.effort);
      if (wireOpts.length > 0) {
        modelSel['options'] = wireOpts;
      }
      launchPayload['modelSelection'] = modelSel;
      launchPayload['runtimeMode'] = opts.runtimeMode;
      launchPayload['interactionMode'] = opts.interactionMode;

      const wsStrategy: Record<string, Object> = {};
      if (opts.useWorktree && !opts.useScratch) {
        wsStrategy['type'] = 'worktree';
        wsStrategy['baseRef'] = defaultBase;
        if (cleanNewBranch.length > 0) {
          wsStrategy['branch'] = cleanNewBranch;
        }
        if (opts.startFromOrigin) {
          wsStrategy['startFromOrigin'] = true;
        }
      } else {
        wsStrategy['type'] = 'root';
      }
      launchPayload['workspaceStrategy'] = wsStrategy;

      if (cleanPrompt.length > 0) {
        const initMsg: Record<string, Object> = {};
        initMsg['messageId'] = `msg-${Date.now()}-${Math.floor(Math.random() * 10000)}`;
        initMsg['text'] = cleanPrompt;
        initMsg['attachments'] = [];
        launchPayload['initialMessage'] = initMsg;
      }

      const res = await this.rpcClient.callRpc('orchestration.launchThread', launchPayload, 18000);
      if (res !== null && typeof res === 'object') {
        const obj = res as Record<string, Object>;
        realThreadId = this.str(obj, 'threadId') || this.str(this.obj(obj, 'thread'), 'id');
        if (obj['projection'] !== undefined && obj['projection'] !== null && typeof obj['projection'] === 'object') {
          initProjection = obj['projection'] as Record<string, Object>;
        }
        if (typeof obj['sequence'] === 'number') {
          initSeq = obj['sequence'] as number;
        } else if (typeof obj['snapshotSequence'] === 'number') {
          initSeq = obj['snapshotSequence'] as number;
        }
      }
    } catch (err) {
      const msg = this.formatRpcErrorMessage(err instanceof Error ? err.message : String(err));
      this.addDiagnostic('warn', 'rpc', `launchThread failed: ${msg}`);
      this.showToast(I18n.text(`创建会话失败：${msg}`, `Failed to create thread: ${msg}`), true);
      return null;
    }

    if (realThreadId.length === 0) {
      this.showToast(I18n.text('服务端未返回有效会话 ID', 'Server returned empty threadId'), true);
      return null;
    }

    const th = new ThreadSummary();
    th.id = realThreadId;
    th.environmentId = this.activeEnvironmentId;
    th.projectId = targetProjectId;
    th.projectName = projectName;
    th.title = cleanTitle;
    th.branch = displayBranch;
    th.status = cleanPrompt.length > 0 ? 'working' : 'idle';
    th.providerId = pickedProvId;
    th.providerLabel = this.resolveProviderDisplayName(pickedProvId);
    th.providerDriver = this.resolveProviderDriver(pickedProvId);
    th.modelId = pickedModel;
    th.modelLabel = this.resolveModelDisplayName(pickedModel, pickedProvId);
    th.effort = opts.effort;
    th.interactionMode = opts.interactionMode;
    th.runtimeMode = opts.runtimeMode;
    th.updatedAt = 'now';
    th.updatedAtMs = Date.now();
    th.previewText = cleanPrompt.length > 0
      ? this.compactLabel(cleanPrompt, 120)
      : I18n.text('输入指令以启动 Agent…', 'Send a message to start the agent...');

    const next = this.threads.slice();
    next.unshift(th);
    this.threads = next;
    this.allThreadsById.set(th.id, th);
    this.rebuildThreadIndex();
    this.invalidateThreadFilterCache();
    if (initProjection !== null) {
      const initSnap: Record<string, Object> = {};
      initSnap['projection'] = initProjection;
      if (initSeq > 0) {
        initSnap['snapshotSequence'] = initSeq;
      }
      initSnap['hasMoreHistory'] = false;
      this.applyThreadSnapshot(realThreadId, initSnap, false, false);
    }
    this.closeNewThreadSheet();
    this.activeTab = 'threads';
    this.selectThread(th.id, true);
    this.scheduleShellResync();
    return th;
  }

  async createNewThread(
    projectId: string,
    title: string,
    branch: string,
    createWorktree: boolean,
    modelId: string
  ): Promise<ThreadSummary | null> {
    const pickedModel = modelId.length > 0 ? modelId : (this.models.length > 0 ? this.models[0].id : 'claude-sonnet-4-6');
    const modelObj: ModelOption | undefined = this.modelsByIdOnly.get(pickedModel);
    const active = this.activeThread();
    return await this.launchNewThread({
      projectId,
      useScratch: projectId.trim().length === 0,
      title,
      initialPrompt: '',
      modelId: pickedModel,
      providerId: modelObj !== undefined ? modelObj.providerId : '',
      effort: active !== null ? active.effort : 'high',
      interactionMode: 'default',
      runtimeMode: active !== null ? active.runtimeMode : 'full-access',
      useWorktree: createWorktree,
      baseRef: '',
      branchName: createWorktree ? branch : '',
      startFromOrigin: false
    });
  }

  private formatRpcErrorMessage(raw: string): string {
    const clean = raw.trim();
    if (clean.startsWith('{') && clean.indexOf('"defect"') >= 0) {
      try {
        const parsed = JSON.parse(clean) as Record<string, Object>;
        const cause = parsed['cause'];
        if (Array.isArray(cause) && (cause as Object[]).length > 0) {
          const first = (cause as Object[])[0] as Record<string, Object>;
          const defect = this.str(first, 'defect') || this.str(first, 'message');
          if (defect.length > 0) {
            return defect.replace(/\n+/g, ' ');
          }
        }
        const msg = this.str(parsed, 'message');
        if (msg.length > 0) {
          return msg;
        }
      } catch (_e) {}
    }
    return clean.length > 140 ? `${clean.substring(0, 140)}…` : clean;
  }

  private removeOptimisticMessage(threadId: string, msgId: string): void {
    const existing = this.messagesByThread.get(threadId);
    if (existing === undefined) {
      return;
    }
    const next: ThreadMessageItem[] = [];
    for (let i = 0; i < existing.length; i++) {
      if (existing[i].id !== msgId) {
        next.push(existing[i]);
      }
    }
    this.messagesByThread.set(threadId, next);
    if (this.selectedThreadId === threadId) {
      this.syncVisibleWindowForSelectedThread(next, false);
      this.streamRevision++;
    }
  }

  sendMessage(rawText: string, queueIfBusy: boolean = false): boolean {
    const text = (rawText ?? '').trim();
    const attached = this.composerAttachments.slice();
    const th = this.activeThread();
    if ((text.length === 0 && attached.length === 0) || th === null) {
      return false;
    }
    const env = this.activeEnvironment();
    if (env === null || this.rpcClient === null || !this.rpcClient.isConnected()) {
      this.showToast(I18n.text('主机未连接，请先连接主机后再发送消息', 'Host offline — connect to a host first'), true);
      this.showConnectionsSheet = true;
      return false;
    }

    // Idempotent rapid-tap duplicate guard: prevents double-tap / IME echo from dispatching
    // an identical second message straight into Queue while the first turn just started.
    const attSig = attached.map((a: ComposerAttachment) => `${a.uri}|${a.name}|${a.sizeBytes}`).join(';');
    const fingerprint = `${text}\0${attSig}`;
    const now = Date.now();
    if (
      this.lastSendThreadId === th.id &&
      this.lastSendFingerprint === fingerprint &&
      now - this.lastSendAtMs < 500
    ) {
      this.composerText = '';
      this.editingRevertedHint = '';
      this.draftsByThread.delete(th.id);
      this.composerAttachments = [];
      return false;
    }
    this.lastSendThreadId = th.id;
    this.lastSendFingerprint = fingerprint;
    this.lastSendAtMs = now;

    const prevStatus = th.status;
    const isQueuedSend = prevStatus === 'working' && queueIfBusy;

    this.composerText = '';
    this.editingRevertedHint = '';
    this.draftsByThread.delete(th.id);
    this.scheduleDraftFlush();
    this.composerAttachments = [];

    const displayPrompt = text.length > 0
      ? text
      : I18n.text(`发送了 ${attached.length} 个附件`, `Sent ${attached.length} attachment(s)`);

    const uniqueId = `msg-${Date.now()}-${this.msgCounter++}`;
    const userMsg = new ThreadMessageItem();
    userMsg.id = uniqueId;
    userMsg.messageId = uniqueId;
    userMsg.kind = 'user_message';
    userMsg.role = 'user';
    userMsg.text = displayPrompt;
    userMsg.attachments = attached;
    userMsg.timestamp = this.nowClock();

    let optimisticQueueId = '';
    if (isQueuedSend) {
      const q = new QueuedMessage();
      q.id = `q-${Date.now()}-${this.msgCounter++}`;
      optimisticQueueId = q.id;
      q.text = displayPrompt;
      q.createdAt = this.nowClock();
      q.intent = 'queue';
      q.attachmentCount = attached.length;
      const existingQ = this.queuedByThread.get(th.id) ?? [];
      existingQ.push(q);
      this.queuedByThread.set(th.id, existingQ);
      this.currentQueue = existingQ.slice();
      th.queuedCount = existingQ.length;
      this.showToast(I18n.text('已发送排队追问', 'Queued follow-up sent'));
    } else {
      const pendingOpt = this.pendingOptimisticByThread.get(th.id) ?? [];
      pendingOpt.push(userMsg);
      this.pendingOptimisticByThread.set(th.id, pendingOpt);
      this.appendMessage(th.id, userMsg);
      th.status = 'working';
      th.updatedAt = 'now';
      th.updatedAtMs = Date.now();
      th.previewText = displayPrompt;
      this.invalidateThreadFilterCache();
      this.syncBackgroundKeepAliveState('work_change');
    }

    this.dispatchRemoteMessageWithUploads(th, userMsg, text, attached, isQueuedSend, prevStatus, optimisticQueueId);
    return true;
  }

  private rollbackFailedSend(
    th: ThreadSummary,
    userMsg: ThreadMessageItem,
    text: string,
    attached: ComposerAttachment[],
    isQueuedSend: boolean,
    prevStatus: 'idle' | 'working' | 'attention' | 'settled' | 'error',
    optimisticQueueId: string,
    reason: string
  ): void {
    this.clearPendingOptimistic(th.id, userMsg.id);
    if (isQueuedSend && optimisticQueueId.length > 0) {
      const existingQ = this.queuedByThread.get(th.id) ?? [];
      const nextQ: QueuedMessage[] = [];
      for (let i = 0; i < existingQ.length; i++) {
        if (existingQ[i].id !== optimisticQueueId) {
          nextQ.push(existingQ[i]);
        }
      }
      this.queuedByThread.set(th.id, nextQ);
      if (this.selectedThreadId === th.id) {
        this.currentQueue = nextQ.slice();
      }
      th.queuedCount = nextQ.length;
    } else if (!isQueuedSend) {
      this.removeOptimisticMessage(th.id, userMsg.id);
      th.status = prevStatus === 'working' ? 'working' : 'idle';
      this.invalidateThreadFilterCache();
      this.syncBackgroundKeepAliveState('work_change');
    }
    if (this.selectedThreadId === th.id && this.composerText.trim().length === 0) {
      this.setComposerDraft(text);
      if (attached.length > 0 && this.composerAttachments.length === 0) {
        this.composerAttachments = attached.slice();
      }
    } else if (this.selectedThreadId !== th.id && text.length > 0) {
      const existingDraft = this.draftsByThread.get(th.id) ?? '';
      if (existingDraft.trim().length === 0) {
        this.draftsByThread.set(th.id, text);
        this.scheduleDraftFlush();
      }
    }
    // Allow immediate retry after a failed send
    if (this.lastSendThreadId === th.id) {
      this.lastSendAtMs = 0;
      this.lastSendFingerprint = '';
    }
    this.showToast(reason, true);
  }

  private async dispatchRemoteMessageWithUploads(
    th: ThreadSummary,
    userMsg: ThreadMessageItem,
    text: string,
    attached: ComposerAttachment[],
    isQueuedSend: boolean = false,
    prevStatus: 'idle' | 'working' | 'attention' | 'settled' | 'error' = 'idle',
    optimisticQueueId: string = ''
  ): Promise<void> {
    if (this.rpcClient === null || !this.rpcClient.isConnected()) {
      return;
    }
    const base = this.rpcClient.getBaseUrl();
    const wireAttachments: Object[] = [];
    const MAX_UPLOAD_BYTES = 25 * 1024 * 1024;

    for (let i = 0; i < attached.length; i++) {
      const a = attached[i];
      let uploadedId = a.id;
      if (a.uri.length > 0 && a.sizeBytes > 0) {
        if (a.sizeBytes > MAX_UPLOAD_BYTES) {
          this.rollbackFailedSend(
            th, userMsg, text, attached, isQueuedSend, prevStatus, optimisticQueueId,
            I18n.text(`附件「${a.name}」超过 25MB 上限`, `Attachment "${a.name}" exceeds 25MB limit`)
          );
          return;
        }
        let uploadSucceeded = false;
        let uploadErrMsg = '';
        try {
          const mintPayload: Record<string, Object> = {};
          mintPayload['type'] = a.kind;
          mintPayload['name'] = a.name;
          mintPayload['mimeType'] = a.mimeType;
          mintPayload['sizeBytes'] = a.sizeBytes;
          const mintRaw = await this.rpcClient.callRpc('attachments.createUploadUrl', mintPayload, 12000);
          if (mintRaw !== null && typeof mintRaw === 'object') {
            const mintObj = mintRaw as Record<string, Object>;
            const attId = this.str(mintObj, 'attachmentId');
            const relUrl = this.str(mintObj, 'relativeUrl');
            if (attId.length > 0 && relUrl.length > 0) {
              const fullUrl = relUrl.startsWith('http://') || relUrl.startsWith('https://')
                ? relUrl
                : `${base}${relUrl.startsWith('/') ? '' : '/'}${relUrl}`;
              let file: fileIo.File | null = null;
              try {
                file = await fileIo.open(a.uri, fileIo.OpenMode.READ_ONLY);
                const buf = new ArrayBuffer(a.sizeBytes);
                await fileIo.read(file.fd, buf);
                const code = await this.rpcClient.uploadBinaryToUrl(fullUrl, buf, a.mimeType);
                if (code >= 200 && code < 300) {
                  uploadedId = attId;
                  a.id = attId;
                  uploadSucceeded = true;
                } else {
                  uploadErrMsg = `HTTP ${code}`;
                }
              } finally {
                if (file !== null) {
                  try {
                    await fileIo.close(file);
                  } catch (_e) {}
                }
              }
            }
          }
        } catch (err) {
          uploadErrMsg = err instanceof Error ? err.message : String(err);
        }
        if (!uploadSucceeded) {
          this.addDiagnostic('error', 'upload', `Attachment upload failed for ${a.name}: ${uploadErrMsg}`);
          this.rollbackFailedSend(
            th, userMsg, text, attached, isQueuedSend, prevStatus, optimisticQueueId,
            I18n.text(`附件「${a.name}」上传失败，消息未发送`, `Failed to upload "${a.name}" — message not sent`)
          );
          return;
        }
      }
      const attObj: Record<string, Object> = {};
      attObj['type'] = a.kind;
      attObj['id'] = uploadedId;
      attObj['name'] = a.name;
      attObj['mimeType'] = a.mimeType;
      attObj['sizeBytes'] = a.sizeBytes > 0 ? a.sizeBytes : 1;
      wireAttachments.push(attObj);
    }

    // Official Protocol v2 `message.dispatch` command schema:
    // MUST include `createdBy: 'user'` and `creationSource: 'mobile'` (OrchestrationV2CreationFields)!
    const dispatchMode: Record<string, Object> = {};
    dispatchMode['type'] = isQueuedSend ? 'queue_after_active' : 'start_immediately';
    const cmdPayload: Record<string, Object> = {};
    cmdPayload['type'] = 'message.dispatch';
    cmdPayload['createdBy'] = 'user';
    cmdPayload['creationSource'] = 'mobile';
    cmdPayload['commandId'] = `cmd-${Date.now()}-${this.msgCounter++}`;
    cmdPayload['threadId'] = th.id;
    cmdPayload['messageId'] = userMsg.id;
    cmdPayload['text'] = text;
    cmdPayload['attachments'] = wireAttachments;
    cmdPayload['dispatchMode'] = dispatchMode;
    this.rpcClient.callRpc('orchestration.dispatchCommand', cmdPayload).then(() => {
      this.clearPendingOptimistic(th.id, userMsg.id);
    }).catch((err: Error) => {
      const friendly = this.formatRpcErrorMessage(err.message);
      this.addDiagnostic('error', 'rpc', `message.dispatch failed: ${err.message}`);
      this.rollbackFailedSend(
        th, userMsg, text, attached, isQueuedSend, prevStatus, optimisticQueueId,
        I18n.text(`发送失败：${friendly}`, `Send failed: ${friendly}`)
      );
    });
  }

  private clearPendingOptimistic(threadId: string, msgId: string): void {
    const list = this.pendingOptimisticByThread.get(threadId);
    if (list === undefined) {
      return;
    }
    const next: ThreadMessageItem[] = [];
    for (let i = 0; i < list.length; i++) {
      if (list[i].id !== msgId) {
        next.push(list[i]);
      }
    }
    if (next.length > 0) {
      this.pendingOptimisticByThread.set(threadId, next);
    } else {
      this.pendingOptimisticByThread.delete(threadId);
    }
  }

  // --- Edit Previous Message & Checkpoint Revert (Official Protocol v2 `checkpoint.rollback`) ---

  openRevertForMessage(item: ThreadMessageItem, editAfter: boolean): void {
    const cleanText = item.text
      .replace(/!?\[[^\]]*\]\(t3-context:\/\/[^)]+\)/g, '')
      .trim();
    if (item.revertCheckpointId.length === 0 || item.revertScopeId.length === 0) {
      if (editAfter && cleanText.length > 0) {
        this.setComposerDraft(cleanText);
        this.editingRevertedHint = I18n.text('已载入历史消息到输入框（当前消息无可用检查点，可直接修改重发）', 'Loaded message into composer (no rollback checkpoint)');
        this.showToast(I18n.text('已复制到输入框，可直接编辑发送', 'Loaded into composer for editing'));
      } else {
        this.showToast(I18n.text('该消息暂无可回退的检查点', 'No rollback checkpoint available for this message'));
      }
      return;
    }
    this.revertModalItem = item;
    this.revertModalEditAfter = editAfter;
    this.revertModalRestoreFiles = item.revertHasFiles;
  }

  closeRevertModal(): void {
    if (this.isRevertingCheckpoint) {
      return;
    }
    this.revertModalItem = null;
  }

  clearEditingRevertedHint(): void {
    this.editingRevertedHint = '';
  }

  async confirmRevertCheckpoint(restoreFiles: boolean): Promise<void> {
    const item = this.revertModalItem;
    const th = this.activeThread();
    if (item === null || th === null || this.rpcClient === null || !this.rpcClient.isConnected()) {
      this.revertModalItem = null;
      return;
    }
    if (item.revertCheckpointId.length === 0 || item.revertScopeId.length === 0) {
      this.revertModalItem = null;
      return;
    }
    const editAfter = this.revertModalEditAfter;
    const originalText = item.text
      .replace(/!?\[[^\]]*\]\(t3-context:\/\/[^)]+\)/g, '')
      .trim();
    this.isRevertingCheckpoint = true;
    try {
      const cmdPayload: Record<string, Object> = {};
      cmdPayload['type'] = 'checkpoint.rollback';
      cmdPayload['commandId'] = `cmd-${Date.now()}-${this.msgCounter++}`;
      cmdPayload['threadId'] = th.id;
      cmdPayload['scopeId'] = item.revertScopeId;
      cmdPayload['checkpointId'] = item.revertCheckpointId;
      cmdPayload['restoreFiles'] = restoreFiles;
      await this.rpcClient.callRpc('orchestration.dispatchCommand', cmdPayload, 15000);
      this.revertModalItem = null;
      th.status = 'idle';
      this.invalidateThreadFilterCache();
      if (editAfter && originalText.length > 0) {
        this.setComposerDraft(originalText);
        this.editingRevertedHint = I18n.text(
          '已回退至该消息前 · 修改后点击发送即可重新执行',
          'Reverted to before this message · edit & resend'
        );
      }
      this.showToast(
        editAfter
          ? I18n.text(
              restoreFiles ? '已回退代码与对话，请修改后重发' : '已回退对话，请修改后重发',
              restoreFiles ? 'Reverted files & conversation — ready to edit' : 'Reverted conversation — ready to edit'
            )
          : I18n.text(
              restoreFiles ? '已回退代码与对话到此节点' : '已回退对话到此节点',
              restoreFiles ? 'Reverted files & conversation' : 'Reverted conversation'
            )
      );
      this.scheduleThreadResync(th.id, true);
      this.scheduleShellResync(true);
    } catch (err) {
      const msg = this.formatRpcErrorMessage(err instanceof Error ? err.message : String(err));
      this.addDiagnostic('error', 'revert', `checkpoint.rollback failed: ${msg}`);
      this.showToast(I18n.text(`回退失败：${msg}`, `Revert failed: ${msg}`), true);
    } finally {
      this.isRevertingCheckpoint = false;
    }
  }

  private parsePendingBackgroundTasks(
    rawList: Object[],
    turnItems: Object[]
  ): PendingBackgroundTask[] {
    if (rawList.length === 0) {
      return [];
    }
    // Index turnItems by both `id` and `nativeItemRef.nativeId` for O(1) lookup
    const itemById = new Map<string, Record<string, Object>>();
    for (let i = 0; i < turnItems.length; i++) {
      const it = turnItems[i] as Record<string, Object>;
      if (it === null || typeof it !== 'object') {
        continue;
      }
      const id = this.str(it, 'id');
      if (id.length > 0) {
        itemById.set(id, it);
      }
      const nativeRef = this.obj(it, 'nativeItemRef');
      const nativeId = this.str(nativeRef, 'nativeId');
      if (nativeId.length > 0) {
        itemById.set(nativeId, it);
      }
    }

    const result: PendingBackgroundTask[] = [];
    const seenIds = new Set<string>();
    for (let i = 0; i < rawList.length; i++) {
      const raw = rawList[i] as Record<string, Object>;
      if (raw === null || typeof raw !== 'object') {
        continue;
      }
      const taskId = this.str(raw, 'taskId') || this.str(raw, 'id') || `bg-${i}`;
      if (seenIds.has(taskId)) {
        continue;
      }
      seenIds.add(taskId);

      const task = new PendingBackgroundTask();
      task.taskId = taskId;
      const rawKind = this.str(raw, 'kind').toLowerCase();
      if (rawKind === 'command') {
        task.kind = 'command';
      } else if (rawKind === 'subagent') {
        task.kind = 'subagent';
      } else if (rawKind === 'monitor') {
        task.kind = 'monitor';
      } else {
        task.kind = 'background_task';
      }
      task.description = this.str(raw, 'description') || this.str(raw, 'label') || this.str(raw, 'title');
      task.command = this.str(raw, 'command');
      task.itemId = this.str(raw, 'itemId');
      task.nativeItemId = this.str(raw, 'nativeItemId');
      task.childThreadId = this.str(raw, 'childThreadId');
      task.awaited = raw['awaited'] === true;
      task.needsUserAction = raw['needsUserAction'] === true;
      task.status = task.awaited ? 'waiting' : 'running';

      // Enrich with live turnItem command, output/progress, and startedAt timestamp
      const linkedItem =
        (task.itemId.length > 0 ? itemById.get(task.itemId) : undefined) ??
        (task.nativeItemId.length > 0 ? itemById.get(task.nativeItemId) : undefined) ??
        itemById.get(task.taskId);
      if (linkedItem !== undefined) {
        const started = this.str(linkedItem, 'startedAt') || this.str(linkedItem, 'createdAt');
        if (started.length > 0) {
          task.startedAt = started;
        }
        const st = this.str(linkedItem, 'status');
        if (st.length > 0) {
          task.status = st;
        }
        const inputObj = this.obj(linkedItem, 'input');
        if (task.command.length === 0) {
          task.command = this.str(inputObj, 'command') || this.str(linkedItem, 'command');
        }
        if (task.description.length === 0) {
          task.description = this.str(inputObj, 'description') || this.str(linkedItem, 'title');
        }
        const prog = this.str(linkedItem, 'progress') ||
          this.str(linkedItem, 'output') ||
          this.str(linkedItem, 'stdout') ||
          this.str(linkedItem, 'text');
        if (prog.length > 0) {
          task.output = prog.length > 1600 ? prog.substring(prog.length - 1600) : prog;
        }
      }
      if (task.description.length === 0) {
        task.description = task.command.length > 0
          ? task.command
          : (task.kind === 'command'
              ? I18n.text('后台命令', 'Background command')
              : task.kind === 'subagent'
                ? I18n.text('子代理任务', 'Subagent')
                : task.kind === 'monitor'
                  ? I18n.text('后台监控', 'Monitor')
                  : I18n.text('后台任务', 'Background task'));
      }
      result.push(task);
    }
    return result;
  }

  stopBackgroundTasks(): void {
    const th = this.activeThread();
    if (th === null) {
      return;
    }
    if (this.rpcClient === null || !this.rpcClient.isConnected()) {
      this.showToast(I18n.text('主机未连接', 'Host offline'), true);
      return;
    }
    this.isStoppingBackgroundTasks = true;
    const stopPayload: Record<string, Object> = {};
    stopPayload['type'] = 'thread.stop';
    stopPayload['commandId'] = `cmd-${Date.now()}`;
    stopPayload['threadId'] = th.id;
    stopPayload['stopDelegatedTasks'] = true;
    this.rpcClient.callRpc('orchestration.dispatchCommand', stopPayload, 10000).then(() => {
      this.showToast(I18n.text('已发送停止后台任务指令', 'Sent stop request'));
      if (this.bgStopRefreshTimer !== -1) {
        clearTimeout(this.bgStopRefreshTimer);
      }
      this.bgStopRefreshTimer = setTimeout(() => {
        this.bgStopRefreshTimer = -1;
        this.scheduleThreadResync(th.id);
        this.scheduleShellResync();
      }, 600);
    }).catch((err: Error) => {
      // Fallback to run.interrupt if server rejects thread.stop
      const fallback: Record<string, Object> = {};
      fallback['type'] = 'run.interrupt';
      fallback['commandId'] = `cmd-${Date.now()}`;
      fallback['threadId'] = th.id;
      this.rpcClient?.callRpc('orchestration.dispatchCommand', fallback, 8000).catch((_e2: Error) => {});
      this.addDiagnostic('warn', 'bg', `thread.stop fallback: ${err.message}`);
      this.isStoppingBackgroundTasks = false;
    });
  }

  interruptActiveThread(): void {
    const th = this.activeThread();
    if (th === null) {
      return;
    }
    th.status = 'idle';
    this.locallyInterruptedAtByThread.set(th.id, Date.now());
    this.lastNotifiedStatusByThread.set(th.id, 'idle');
    this.invalidateThreadFilterCache();
    const msgs = this.messagesByThread.get(th.id);
    if (msgs !== undefined) {
      const nowMs = Date.now();
      for (let i = 0; i < msgs.length; i++) {
        msgs[i].isStreaming = false;
        if (msgs[i].kind === 'run_duration' && msgs[i].runIsActive) {
          msgs[i].runIsActive = false;
          msgs[i].runPhase = '';
          if (msgs[i].runStartMs > 0) {
            msgs[i].runDurationMs = Math.max(msgs[i].runDurationMs, nowMs - msgs[i].runStartMs);
          }
        }
      }
    }
    const env = this.activeEnvironment();
    if (env !== null && this.rpcClient !== null && this.rpcClient.isConnected()) {
      const activeRunId = this.activeRunIdByThread.get(th.id) ?? '';
      const stopPayload: Record<string, Object> = {};
      if (this.backgroundTasks.length === 0 && activeRunId.length > 0) {
        stopPayload['type'] = 'run.interrupt';
        stopPayload['runId'] = activeRunId;
      } else {
        stopPayload['type'] = 'thread.stop';
        stopPayload['stopDelegatedTasks'] = true;
      }
      stopPayload['commandId'] = `cmd-${Date.now()}-${this.msgCounter++}`;
      stopPayload['threadId'] = th.id;
      this.rpcClient.callRpc('orchestration.dispatchCommand', stopPayload).catch((_e: Error) => {});
    }
    this.syncBackgroundKeepAliveState('work_change');
    this.showToast(I18n.text('已停止当前执行', 'Interrupted current run'));
  }

  respondRuntimeRequest(requestId: string, decision: string): void {
    const th = this.activeThread();
    if (th === null) {
      return;
    }
    const approve = decision !== 'decline' && decision !== 'cancel';
    this.removePendingRequestLocally(th.id, requestId);
    th.status = approve ? 'working' : 'idle';
    this.invalidateThreadFilterCache();
    this.syncBackgroundKeepAliveState('work_change');
    this.showToast(
      approve ? I18n.text('已发送审批决策', 'Approval sent') : I18n.text('已拒绝该请求', 'Declined request')
    );

    const env = this.activeEnvironment();
    if (env !== null && this.rpcClient !== null && this.rpcClient.isConnected()) {
      this.isRespondingRequest = true;
      const respPayload: Record<string, Object> = {};
      respPayload['type'] = 'runtime-request.respond';
      respPayload['commandId'] = `cmd-${Date.now()}`;
      respPayload['threadId'] = th.id;
      respPayload['requestId'] = requestId;
      respPayload['decision'] = decision;
      this.rpcClient.callRpc('orchestration.dispatchCommand', respPayload).catch((err: Error) => {
        this.showToast(err.message, true);
      }).finally(() => {
        this.isRespondingRequest = false;
      });
    }
  }

  submitUserInputAnswers(requestId: string, answers: Record<string, Object>): void {
    const th = this.activeThread();
    if (th === null) {
      return;
    }
    this.removePendingRequestLocally(th.id, requestId);
    th.status = 'working';
    this.invalidateThreadFilterCache();
    this.syncBackgroundKeepAliveState('work_change');
    this.showToast(I18n.text('已提交回答', 'Submitted answers'));

    const env = this.activeEnvironment();
    if (env !== null && this.rpcClient !== null && this.rpcClient.isConnected()) {
      this.isRespondingRequest = true;
      const respPayload: Record<string, Object> = {};
      respPayload['type'] = 'runtime-request.respond';
      respPayload['commandId'] = `cmd-${Date.now()}`;
      respPayload['threadId'] = th.id;
      respPayload['requestId'] = requestId;
      respPayload['answers'] = answers;
      this.rpcClient.callRpc('orchestration.dispatchCommand', respPayload).catch((err: Error) => {
        this.showToast(err.message, true);
      }).finally(() => {
        this.isRespondingRequest = false;
      });
    }
  }

  dismissRuntimeRequest(requestId: string): void {
    this.respondRuntimeRequest(requestId, 'decline');
  }

  private removePendingRequestLocally(threadId: string, requestId: string): void {
    const existing = this.pendingRequestsByThread.get(threadId) ?? [];
    const remaining: PendingRuntimeRequest[] = [];
    for (let i = 0; i < existing.length; i++) {
      if (existing[i].requestId !== requestId) {
        remaining.push(existing[i]);
      }
    }
    this.pendingRequestsByThread.set(threadId, remaining);
    if (this.selectedThreadId === threadId) {
      this.pendingRequests = remaining.slice();
    }
  }

  promoteQueuedMessage(queueId: string): void {
    const th = this.activeThread();
    if (th === null) {
      return;
    }
    const list = this.queuedByThread.get(th.id) ?? [];
    let picked: QueuedMessage | null = null;
    const remaining: QueuedMessage[] = [];
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === queueId) {
        picked = list[i];
      } else {
        remaining.push(list[i]);
      }
    }
    this.queuedByThread.set(th.id, remaining);
    this.currentQueue = remaining.slice();
    th.queuedCount = remaining.length;
    if (picked !== null) {
      const tid = th.id;
      const runToCancel = picked.id;
      const promptText = picked.text;
      // P1-4 fix: cancel queued run + interrupt active run BEFORE dispatching promoted prompt!
      (async (): Promise<void> => {
        if (this.rpcClient !== null && this.rpcClient.isConnected()) {
          if (runToCancel.length > 0 && !runToCancel.startsWith('q-')) {
            const cancelCmd: Record<string, Object> = {};
            cancelCmd['type'] = 'run.cancel';
            cancelCmd['commandId'] = `cmd-${Date.now()}-${this.msgCounter++}`;
            cancelCmd['threadId'] = tid;
            cancelCmd['runId'] = runToCancel;
            await this.rpcClient.callRpc('orchestration.dispatchCommand', cancelCmd, 8000).catch((_e: Error) => {});
          }
          const activeRunId = this.activeRunIdByThread.get(tid) ?? '';
          if (activeRunId.length > 0) {
            const intCmd: Record<string, Object> = {};
            intCmd['type'] = 'run.interrupt';
            intCmd['commandId'] = `cmd-${Date.now()}-${this.msgCounter++}`;
            intCmd['threadId'] = tid;
            intCmd['runId'] = activeRunId;
            await this.rpcClient.callRpc('orchestration.dispatchCommand', intCmd, 8000).catch((_e: Error) => {});
          }
        }
        this.sendMessage(promptText, false);
      })();
    }
  }

  removeQueuedMessage(queueId: string): void {
    const th = this.activeThread();
    if (th === null) {
      return;
    }
    const prevList = (this.queuedByThread.get(th.id) ?? []).slice();
    const remaining: QueuedMessage[] = [];
    for (let i = 0; i < prevList.length; i++) {
      if (prevList[i].id !== queueId) {
        remaining.push(prevList[i]);
      }
    }
    this.queuedByThread.set(th.id, remaining);
    this.currentQueue = remaining.slice();
    th.queuedCount = remaining.length;
    // P1-4 fix: dispatch real `run.cancel` command to server when cancelling a server-queued run
    if (this.rpcClient !== null && this.rpcClient.isConnected() && queueId.length > 0 && !queueId.startsWith('q-')) {
      const cmd: Record<string, Object> = {};
      cmd['type'] = 'run.cancel';
      cmd['commandId'] = `cmd-${Date.now()}-${this.msgCounter++}`;
      cmd['threadId'] = th.id;
      cmd['runId'] = queueId;
      this.rpcClient.callRpc('orchestration.dispatchCommand', cmd, 10000).catch((err: Error) => {
        this.queuedByThread.set(th.id, prevList);
        this.currentQueue = prevList.slice();
        th.queuedCount = prevList.length;
        this.showToast(I18n.text(`取消排队失败：${this.formatRpcErrorMessage(err.message)}`, `Cancel failed: ${err.message}`), true);
      });
    }
  }

  togglePinThread(threadId: string): void {
    const th = this.threadsById.get(threadId);
    if (th === undefined) {
      return;
    }
    const nextPinned = !th.pinned;
    th.pinned = nextPinned;
    this.invalidateThreadFilterCache();
    this.showToast(
      nextPinned
        ? I18n.text('已置顶会话', 'Pinned thread')
        : I18n.text('已取消置顶', 'Unpinned thread')
    );
    if (this.rpcClient !== null && this.rpcClient.isConnected()) {
      const cmd: Record<string, Object> = {};
      cmd['type'] = nextPinned ? 'thread.pin' : 'thread.unpin';
      cmd['commandId'] = `cmd-${Date.now()}`;
      cmd['threadId'] = threadId;
      this.rpcClient.callRpc('orchestration.dispatchCommand', cmd, 10000).catch((err: Error) => {
        th.pinned = !nextPinned;
        this.invalidateThreadFilterCache();
        this.showToast(err.message, true);
      });
    }
  }

  toggleArchiveThread(threadId: string): void {
    const th = this.threadsById.get(threadId) ?? this.allThreadsById.get(threadId);
    if (th === undefined) {
      return;
    }
    const nextArchived = !th.archived;
    const prevThreads = this.threads.slice();
    const prevArchived = this.archivedThreads.slice();
    th.archived = nextArchived;
    if (nextArchived) {
      const nextActive: ThreadSummary[] = [];
      for (let i = 0; i < this.threads.length; i++) {
        if (this.threads[i].id !== threadId) {
          nextActive.push(this.threads[i]);
        }
      }
      this.threads = nextActive;
      const nextArch: ThreadSummary[] = [th];
      for (let i = 0; i < this.archivedThreads.length; i++) {
        if (this.archivedThreads[i].id !== threadId) {
          nextArch.push(this.archivedThreads[i]);
        }
      }
      nextArch.sort((a: ThreadSummary, b: ThreadSummary): number => b.updatedAtMs - a.updatedAtMs);
      this.archivedThreads = nextArch;
    } else {
      const nextArch: ThreadSummary[] = [];
      for (let i = 0; i < this.archivedThreads.length; i++) {
        if (this.archivedThreads[i].id !== threadId) {
          nextArch.push(this.archivedThreads[i]);
        }
      }
      this.archivedThreads = nextArch;
      const nextActive: ThreadSummary[] = this.threads.slice();
      let existsInActive = false;
      for (let i = 0; i < nextActive.length; i++) {
        if (nextActive[i].id === threadId) {
          existsInActive = true;
          break;
        }
      }
      if (!existsInActive) {
        nextActive.push(th);
        nextActive.sort((a: ThreadSummary, b: ThreadSummary): number => {
          if (a.pinned !== b.pinned) return a.pinned ? -1 : 1;
          return b.updatedAtMs - a.updatedAtMs;
        });
      }
      this.threads = nextActive;
    }
    this.rebuildThreadIndex();
    this.invalidateThreadFilterCache();
    this.showToast(
      nextArchived
        ? I18n.text('已归档会话', 'Archived thread')
        : I18n.text('已恢复会话', 'Restored thread')
    );
    if (this.rpcClient !== null && this.rpcClient.isConnected()) {
      const cmd: Record<string, Object> = {};
      cmd['type'] = nextArchived ? 'thread.archive' : 'thread.unarchive';
      cmd['commandId'] = `cmd-${Date.now()}`;
      cmd['threadId'] = threadId;
      this.rpcClient.callRpc('orchestration.dispatchCommand', cmd, 10000).catch((err: Error) => {
        th.archived = !nextArchived;
        this.threads = prevThreads;
        this.archivedThreads = prevArchived;
        this.rebuildThreadIndex();
        this.invalidateThreadFilterCache();
        this.showToast(err.message, true);
      });
    }
  }

  updateActiveModel(modelId: string, effort: ReasoningEffort, providerId: string = ''): void {
    const th = this.activeThread();
    if (th === null) {
      return;
    }
    th.modelId = modelId;
    if (providerId.length > 0) {
      th.providerId = providerId;
      th.providerLabel = this.resolveProviderDisplayName(providerId);
      th.providerDriver = this.resolveProviderDriver(providerId);
    }
    th.modelLabel = this.resolveModelDisplayName(modelId, th.providerId);
    th.effort = effort;
    this.showToast(`${th.modelLabel} · ${effort}`);

    const env = this.activeEnvironment();
    if (env !== null && this.rpcClient !== null && this.rpcClient.isConnected()) {
      const modelSel: Record<string, Object> = {};
      modelSel['model'] = modelId;
      if (th.providerId.length > 0) {
        modelSel['instanceId'] = th.providerId;
        modelSel['providerInstanceId'] = th.providerId;
      }
      const wireOpts = this.buildWireReasoningOptions(th.providerId, modelId, effort);
      if (wireOpts.length > 0) {
        modelSel['options'] = wireOpts;
      }

      const cmdPayload: Record<string, Object> = {};
      cmdPayload['type'] = 'thread.model-selection.set';
      cmdPayload['commandId'] = `cmd-${Date.now()}`;
      cmdPayload['threadId'] = th.id;
      cmdPayload['modelSelection'] = modelSel;
      this.rpcClient.callRpc('orchestration.dispatchCommand', cmdPayload).catch((err: Error) => {
        this.addDiagnostic('warn', 'rpc', `model-selection.set failed: ${err.message}`);
      });
    }
  }

  updateActiveModes(interaction: InteractionMode, runtime: RuntimeMode): void {
    const th = this.activeThread();
    if (th === null) {
      return;
    }
    const prevInteraction = th.interactionMode;
    const prevRuntime = th.runtimeMode;
    th.interactionMode = interaction;
    th.runtimeMode = runtime;
    if (this.rpcClient !== null && this.rpcClient.isConnected()) {
      if (interaction !== prevInteraction) {
        const cmd1: Record<string, Object> = {};
        cmd1['type'] = 'thread.interaction-mode.set';
        cmd1['commandId'] = `cmd-${Date.now()}-im`;
        cmd1['threadId'] = th.id;
        cmd1['interactionMode'] = interaction;
        this.rpcClient.callRpc('orchestration.dispatchCommand', cmd1).catch((err: Error) => {
          th.interactionMode = prevInteraction;
          this.showToast(err.message, true);
        });
      }
      if (runtime !== prevRuntime) {
        const cmd2: Record<string, Object> = {};
        cmd2['type'] = 'thread.runtime-mode.set';
        cmd2['commandId'] = `cmd-${Date.now()}-rm`;
        cmd2['threadId'] = th.id;
        cmd2['runtimeMode'] = runtime;
        this.rpcClient.callRpc('orchestration.dispatchCommand', cmd2).catch((err: Error) => {
          th.runtimeMode = prevRuntime;
          this.showToast(err.message, true);
        });
      }
    }
  }

  // --- Diffs, Git, PR, Issue, Terminal Actions ---

  toggleDiffViewed(path: string): void {
    for (let i = 0; i < this.diffs.length; i++) {
      if (this.diffs[i].path === path) {
        this.diffs[i].viewed = !this.diffs[i].viewed;
        break;
      }
    }
  }

  addInlineReviewComment(filePath: string, lineNumber: number, body: string): void {
    const clean = body.trim();
    if (clean.length === 0) {
      return;
    }
    for (let i = 0; i < this.diffs.length; i++) {
      if (this.diffs[i].path === filePath) {
        const c = new ReviewComment();
        c.id = `rc-${Date.now()}`;
        c.filePath = filePath;
        c.lineNumber = lineNumber;
        c.author = 'ricky';
        c.body = clean;
        c.createdAt = this.nowClock();
        const next = this.diffs[i].comments.slice();
        next.push(c);
        this.diffs[i].comments = next;
        this.showToast(I18n.text('已添加行内批注', 'Review comment added'));
        break;
      }
    }
  }

  switchGitBranch(branch: string): void {
    this.showToast(I18n.text(`请在对话中让 Agent 切换分支 ${branch}`, `Ask the agent to switch to ${branch}`));
  }

  async submitPrReview(prId: string, decision: string, comment: string): Promise<boolean> {
    const env = this.activeEnvironment();
    if (env !== null && env.prRouting !== 'read_and_act') {
      this.showToast(I18n.text('当前主机未开启 PR 写入权限（仅只读模式）', 'PR write permission is disabled for this host'), true);
      return false;
    }
    if (this.rpcClient === null || !this.rpcClient.isConnected()) {
      this.showToast(I18n.text('主机未连接，无法提交评审', 'Host offline — cannot submit review'), true);
      return false;
    }
    let pr: PullRequestItem | null = null;
    for (let i = 0; i < this.pullRequests.length; i++) {
      if (this.pullRequests[i].id === prId) {
        pr = this.pullRequests[i];
        break;
      }
    }
    if (pr === null || pr.projectId.length === 0 || pr.repo.length === 0 || pr.number <= 0) {
      this.showToast(I18n.text('缺少 PR 仓库信息，无法提交', 'Missing PR repository metadata'), true);
      return false;
    }

    const cleanComment = comment.trim();
    const isReviewVerdict = decision === 'Approved' || decision === 'Changes Requested';
    if (!isReviewVerdict && cleanComment.length === 0) {
      this.showToast(I18n.text('请输入评论内容', 'Please enter a comment'), true);
      return false;
    }

    // Snapshot for clean rollback on failure
    const prevDecision = pr.reviewDecision;
    const prevComments = pr.comments.slice();
    const prevCount = pr.commentsCount;

    if (isReviewVerdict) {
      pr.reviewDecision = decision;
    }
    if (cleanComment.length > 0) {
      const c = new ReviewComment();
      c.id = `prc-${Date.now()}`;
      c.author = this.cloudAccount.displayName || 'Me';
      c.body = cleanComment;
      c.createdAt = this.nowClock();
      const next = pr.comments.slice();
      next.push(c);
      pr.comments = next;
      pr.commentsCount = pr.commentsCount + 1;
    }

    const payload: Record<string, Object> = {};
    payload['projectId'] = pr.projectId;
    if (pr.host.length > 0) {
      payload['host'] = pr.host;
    }
    payload['repository'] = pr.repo;
    payload['number'] = pr.number;
    const method = isReviewVerdict ? 'pullRequests.submitReview' : 'pullRequests.comment';
    if (isReviewVerdict) {
      payload['verdict'] = decision === 'Approved' ? 'approve' : 'request-changes';
      payload['body'] = cleanComment;
      payload['comments'] = [];
    } else {
      payload['body'] = cleanComment;
    }

    try {
      await this.rpcClient.callRpc(method, payload, 12000);
      this.showToast(I18n.text(`已提交：${decision}`, `Submitted: ${decision}`));
      return true;
    } catch (err) {
      // Full rollback so failed writes never pollute UI state
      pr.reviewDecision = prevDecision;
      pr.comments = prevComments;
      pr.commentsCount = prevCount;
      const msg = err instanceof Error ? err.message : String(err);
      this.showToast(I18n.text(`提交失败：${msg}`, `Submit failed: ${msg}`), true);
      return false;
    }
  }

  async submitIssueComment(issueId: string, body: string): Promise<boolean> {
    const clean = body.trim();
    if (clean.length === 0) {
      this.showToast(I18n.text('请输入评论内容', 'Please enter a comment'), true);
      return false;
    }
    if (this.rpcClient === null || !this.rpcClient.isConnected()) {
      this.showToast(I18n.text('主机未连接，无法发表评论', 'Host offline — cannot post comment'), true);
      return false;
    }
    let iss: IssueItem | null = null;
    for (let i = 0; i < this.issues.length; i++) {
      if (this.issues[i].id === issueId) {
        iss = this.issues[i];
        break;
      }
    }
    if (iss === null || iss.projectId.length === 0 || iss.scope.length === 0) {
      this.showToast(I18n.text('缺少议题仓库信息，无法评论', 'Missing issue metadata'), true);
      return false;
    }

    const prevComments = iss.comments.slice();
    const prevCount = iss.commentsCount;
    const c = new ReviewComment();
    c.id = `issc-${Date.now()}`;
    c.author = this.cloudAccount.displayName || 'Me';
    c.body = clean;
    c.createdAt = this.nowClock();
    const next = iss.comments.slice();
    next.push(c);
    iss.comments = next;
    iss.commentsCount = iss.commentsCount + 1;

    const payload: Record<string, Object> = {};
    payload['projectId'] = iss.projectId;
    payload['tracker'] = iss.tracker;
    if (iss.host.length > 0) {
      payload['host'] = iss.host;
    }
    payload['scope'] = iss.scope;
    payload['key'] = iss.key;
    payload['body'] = clean;
    try {
      await this.rpcClient.callRpc('issues.comment', payload, 12000);
      this.showToast(I18n.text('已发表评论', 'Comment posted'));
      return true;
    } catch (err) {
      iss.comments = prevComments;
      iss.commentsCount = prevCount;
      const msg = err instanceof Error ? err.message : String(err);
      this.showToast(I18n.text(`评论失败：${msg}`, `Comment failed: ${msg}`), true);
      return false;
    }
  }

  async startThreadFromPullRequest(pr: PullRequestItem): Promise<void> {
    const projectId = pr.projectId.length > 0
      ? pr.projectId
      : (this.projects.length > 0 ? this.projects[0].id : '');
    if (projectId.length === 0) {
      this.showToast(I18n.text('请先连接包含项目的主机', 'Connect a host with projects first'), true);
      return;
    }
    const defaultModel = this.models.length > 0 ? this.models[0].id : 'claude-sonnet-4-6';
    const th = await this.createNewThread(projectId, `Review PR #${pr.number}: ${pr.title}`, pr.branch || 'main', false, defaultModel);
    if (th !== null) {
      th.linkedPrNumber = pr.number;
      th.linkedPrState = pr.state;
      pr.linkedThreadId = th.id;
      this.activeTab = 'threads';
      this.mobileDetailOpen = true;
    }
  }

  async startThreadFromIssue(issue: IssueItem): Promise<void> {
    const projectId = issue.projectId.length > 0
      ? issue.projectId
      : (this.projects.length > 0 ? this.projects[0].id : '');
    if (projectId.length === 0) {
      this.showToast(I18n.text('请先连接包含项目的主机', 'Connect a host with projects first'), true);
      return;
    }
    const defaultModel = this.models.length > 0 ? this.models[0].id : 'claude-sonnet-4-6';
    const labelKey = issue.displayKey || issue.key;
    const th = await this.createNewThread(projectId, `${labelKey}: ${issue.title}`, `fix/${issue.key.toLowerCase()}`, true, defaultModel);
    if (th !== null) {
      th.linkedIssueKey = labelKey;
      issue.linkedThreadId = th.id;
      issue.state = 'in_progress';
      this.cachedIssueRef = null;
      this.activeTab = 'threads';
      this.mobileDetailOpen = true;
    }
  }

  answerWorkflow(wfId: string, approved: boolean): void {
    for (let i = 0; i < this.workflows.length; i++) {
      if (this.workflows[i].id === wfId) {
        this.workflows[i].status = approved ? 'completed' : 'failed';
        this.workflows[i].pendingPrompt = '';
        this.workflows[i].stepSummary = approved
          ? I18n.text('已人工批准并执行完成', 'Approved & completed')
          : I18n.text('已取消该工作流步骤', 'Cancelled by user');
        this.showToast(approved ? I18n.text('工作流已继续完成', 'Workflow approved') : I18n.text('已取消工作流', 'Workflow cancelled'));
        break;
      }
    }
  }

  runTerminalCommand(cmd: string): void {
    const clean = cmd.trim();
    if (clean.length === 0) {
      return;
    }
    if (clean === 'clear') {
      this.clearRemoteTerminal();
      this.sendTerminalRawInput('clear\r');
      return;
    }
    this.sendTerminalRawInput(`${clean}\r`);
  }

  // --- T3 Account & T3 Connect Cloud Actions ---

  async startCloudEmailSignIn(email: string): Promise<ClerkSignInStepResult> {
    if (!this.privacyAccepted) {
      return {
        signInId: '',
        status: 'blocked',
        clientToken: '',
        supportsPassword: false,
        supportsEmailCode: false,
        emailAddressId: '',
        supportedOAuthStrategies: [],
        account: null,
        errorMessage: I18n.text('请先同意隐私声明', 'Please accept the Privacy Policy first')
      };
    }
    this.addDiagnostic('info', 'cloud', `Starting Clerk sign-in for ${email}`);
    return await this.cloudClient.startEmailSignIn(email);
  }

  async startCloudOAuth(strategy: OAuthStrategy): Promise<OAuthStartResult> {
    if (!this.privacyAccepted) {
      return {
        ok: false,
        redirectUrl: '',
        signInId: '',
        clientToken: '',
        errorMessage: I18n.text('请先同意隐私声明', 'Please accept the Privacy Policy first')
      };
    }
    this.addDiagnostic('info', 'cloud', `Starting native Clerk OAuth flow: ${strategy}`);
    const res = await this.cloudClient.startOAuthSignIn(strategy);
    if (res.clientToken.length > 0) {
      this.pendingOAuthClientToken = res.clientToken;
    }
    this.pendingOAuthSignInId = res.signInId;
    return res;
  }

  async completeCloudOAuthCallback(callbackUrl: string, webCookieHeader: string = ''): Promise<boolean> {
    if (!this.privacyAccepted || this.completingOAuthInFlight || this.cloudAccount.isSignedIn) {
      return this.cloudAccount.isSignedIn;
    }
    this.completingOAuthInFlight = true;
    this.addDiagnostic(
      'info',
      'cloud',
      `Completing native Clerk OAuth callback (signInId=${this.pendingOAuthSignInId.length > 0 ? 'yes' : 'no'}, token=${this.pendingOAuthClientToken.length > 0 ? 'yes' : 'no'})`
    );
    try {
      const account = await this.cloudClient.completeOAuthCallback(
        callbackUrl,
        this.pendingOAuthClientToken,
        this.pendingOAuthSignInId,
        webCookieHeader
      );
      if (account !== null) {
        this.pendingOAuthClientToken = '';
        this.pendingOAuthSignInId = '';
        this.completeCloudSignIn(account);
        return true;
      }
      this.addDiagnostic('warn', 'cloud', 'OAuth callback completed without an active Clerk session');
      this.showToast(I18n.text('OAuth 授权返回但未获取到有效会话，请重试', 'OAuth returned without an active session'), true);
      return false;
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      this.addDiagnostic('warn', 'cloud', `OAuth callback error: ${msg}`);
      this.showToast(msg, true);
      return false;
    } finally {
      this.completingOAuthInFlight = false;
    }
  }

  async captureAccountFromWebCookie(cookieHeader: string): Promise<boolean> {
    if (!this.privacyAccepted) {
      return false;
    }
    const account = await this.cloudClient.fetchAccountFromClerkCookie(cookieHeader);
    if (account !== null) {
      this.completeCloudSignIn(account);
      return true;
    }
    return false;
  }

  async sendCloudEmailOtp(signInId: string, emailAddressId: string, clientToken: string): Promise<EmailOtpPrepareResult> {
    const res = await this.cloudClient.prepareEmailCode(signInId, emailAddressId, clientToken);
    this.showToast(
      res.ok
        ? I18n.text('已发送邮箱验证码', 'Verification code sent')
        : (res.errorMessage.length > 0 ? res.errorMessage : I18n.text('发送验证码失败', 'Failed to send code')),
      !res.ok
    );
    return res;
  }

  async verifyCloudSignInFactor(
    signInId: string,
    strategy: 'password' | 'email_code',
    secret: string,
    clientToken: string
  ): Promise<string> {
    const res = await this.cloudClient.attemptFirstFactor(signInId, strategy, secret, clientToken);
    if (res.errorMessage.length > 0) {
      return res.errorMessage;
    }
    if (res.account !== null) {
      this.completeCloudSignIn(res.account);
      return '';
    }
    return I18n.text('登录未完成，请尝试网页 OAuth 登录', 'Sign-in incomplete; try Web OAuth');
  }

  completeCloudSignIn(account: CloudAccountState): void {
    this.cloudAccount = account;
    this.cloudClient.clearDpopCache();
    this.settingsStore.saveCloudAccount(account);
    this.addDiagnostic('info', 'cloud', `Signed in T3 account: ${account.email || account.userId}`);
    this.showToast(I18n.text(`已登录 T3 账号：${account.displayName || account.email}`, `Signed in as ${account.displayName || account.email}`));
    this.refreshCloudRelayState();
  }

  private async ensureFreshRelayJwt(): Promise<string> {
    let jwt = this.cloudAccount.relayJwt;
    if (this.cloudAccount.sessionId.length > 0 && this.cloudAccount.clerkClientToken.length > 0) {
      const fresh = await this.cloudClient.mintRelayJwt(
        this.cloudAccount.sessionId,
        this.cloudAccount.clerkClientToken
      );
      if (fresh.length > 0) {
        jwt = fresh;
        this.cloudAccount.relayJwt = fresh;
        this.settingsStore.saveCloudAccount(this.cloudAccount);
      }
    }
    return jwt;
  }

  async refreshCloudRelayState(): Promise<void> {
    if (!this.privacyAccepted || !this.cloudAccount.isSignedIn || this.isCloudSyncing) {
      return;
    }
    this.isCloudSyncing = true;
    try {
      const jwt = await this.ensureFreshRelayJwt();
      if (jwt.length === 0) {
        this.addDiagnostic('warn', 'cloud', 'No t3-relay JWT available yet; re-authenticate to sync servers');
        return;
      }
      const envs = await this.cloudClient.listRelayEnvironments(this.cloudAccount.relayUrl, jwt);
      // Preserve any previously discovered LAN URLs
      const prevLanByEnvId = new Map<string, string>();
      for (let i = 0; i < this.relayEnvironments.length; i++) {
        if (this.relayEnvironments[i].discoveredLanUrl.length > 0) {
          prevLanByEnvId.set(this.relayEnvironments[i].environmentId, this.relayEnvironments[i].discoveredLanUrl);
        }
      }
      for (let i = 0; i < envs.length; i++) {
        const savedLan = prevLanByEnvId.get(envs[i].environmentId);
        if (savedLan !== undefined) {
          envs[i].discoveredLanUrl = savedLan;
        }
        // If already discovered in LAN hosts, match immediately
        for (let d = 0; d < this.discoveredLanHosts.length; d++) {
          const hit = this.discoveredLanHosts[d];
          if (hit.environmentId === envs[i].environmentId || hit.label === envs[i].label) {
            envs[i].discoveredLanUrl = hit.httpBaseUrl;
          }
        }
        envs[i].onlineStatus = 'checking';
      }
      this.relayEnvironments = envs;

      const reqs = await this.cloudClient.listHostRequests(this.cloudAccount.relayUrl, jwt);
      this.relayHostRequests = reqs;
      const t3ChatEmail = await this.cloudClient.fetchT3ChatLink(this.cloudAccount.relayUrl, jwt);
      this.cloudAccount.t3ChatLinked = t3ChatEmail.length > 0;
      this.cloudAccount.t3ChatEmail = t3ChatEmail;
      this.cloudAccount.lastSyncedAt = this.nowClock();
      this.addDiagnostic('info', 'cloud', `Synced ${envs.length} T3 Connect server(s), ${reqs.length} host request(s)`);

      // Probe DPoP status for each relay environment + run silent LAN discovery in parallel!
      this.probeRelayStatuses(jwt, envs);
      this.scanLanHosts(true).then(() => {
        if (!this.privacyAccepted) {
          return;
        }
        // Auto-connect seamlessly on first sign-in when no host is saved yet and a T3 Connect machine is ready
        if (
          this.environments.length === 0 &&
          !this.awaitingApprovalActive &&
          this.connectingRelayEnvId.length === 0 &&
          this.relayEnvironments.length > 0
        ) {
          let candidate: RelayEnvironmentRecord | null = null;
          for (let i = 0; i < this.relayEnvironments.length; i++) {
            const rec = this.relayEnvironments[i];
            if (rec.discoveredLanUrl.length > 0 || rec.onlineStatus === 'online') {
              candidate = rec;
              break;
            }
          }
          if (candidate === null && this.relayEnvironments.length === 1) {
            candidate = this.relayEnvironments[0];
          }
          if (candidate !== null) {
            this.addDiagnostic('info', 'autoconnect', `Auto-connecting to ${candidate.label}`);
            this.connectToRelayEnvironment(candidate);
          }
        }
      });
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      this.addDiagnostic('warn', 'cloud', `T3 Connect sync: ${msg}`);
    } finally {
      this.isCloudSyncing = false;
    }
  }

  private async probeRelayStatuses(jwt: string, envs: RelayEnvironmentRecord[]): Promise<void> {
    for (let i = 0; i < envs.length; i++) {
      if (!this.privacyAccepted) {
        return;
      }
      const rec = envs[i];
      try {
        const st = await this.cloudClient.getEnvironmentStatus(
          this.cloudAccount.relayUrl,
          jwt,
          rec.environmentId,
          this.dpopSigner
        );
        if (st.httpBaseUrl.length > 0) {
          rec.httpBaseUrl = st.httpBaseUrl;
          rec.endpointUrl = st.httpBaseUrl;
        }
        if (st.wsBaseUrl.length > 0) {
          rec.wsBaseUrl = st.wsBaseUrl;
        }
        if (st.providerKind.length > 0) {
          rec.providerKind = st.providerKind;
        }
        rec.onlineStatus = st.ok ? st.status : 'offline';
        rec.offlineReason = st.offlineReason;
        rec.serverVersion = st.serverVersion;
        rec.osName = st.osName;
        rec.statusDetail = st.errorMessage;
      } catch (_e) {
        rec.onlineStatus = 'offline';
      }
    }
  }

  /**
   * Smart Connect for a T3 Connect machine:
   * 1. Obtains real DPoP-bound environment credential via `POST /v1/environments/:id/connect`
   * 2. Prefers reachable direct LAN route (`preferredLanUrl` / `rec.discoveredLanUrl` / `manual` endpoint) when on same Wi-Fi!
   * 3. Falls back cleanly to T3 Connect managed tunnel (`endpoint.httpBaseUrl`)
   * 4. If cloud tunnel is off/unreachable, connects directly via LAN or opens pairing pre-filled with the LAN address!
   */
  async connectToRelayEnvironment(rec: RelayEnvironmentRecord, preferredLanUrl: string = ''): Promise<void> {
    if (!this.privacyAccepted || this.connectingRelayEnvId.length > 0) {
      return;
    }
    this.connectingRelayEnvId = rec.environmentId;
    try {
      const jwt = await this.ensureFreshRelayJwt();
      const normalizedLan = PairingParser.normalizeHostUrl(
        preferredLanUrl.trim().length > 0 ? preferredLanUrl : rec.discoveredLanUrl
      );

      // Step 1: Try real RFC 9449 DPoP connect against relay.t3.codes
      let relayResult = jwt.length > 0
        ? await this.cloudClient.connectRelayEnvironment(
            this.cloudAccount.relayUrl,
            jwt,
            rec.environmentId,
            this.dpopSigner
          )
        : null;

      if (relayResult !== null && relayResult.ok) {
        const extraRoutes: EnvironmentRoute[] = [];
        const relayRoute = new EnvironmentRoute();
        relayRoute.url = relayResult.httpBaseUrl;
        relayRoute.kind = relayResult.providerKind === 'manual' ? 'lan' : 'relay';
        relayRoute.source = 'relay';
        relayRoute.inUse = false;

        // If a reachable LAN direct URL exists on the same network, try LAN direct FIRST using the relay credential!
        if (normalizedLan.length > 0 && normalizedLan !== PairingParser.normalizeHostUrl(relayResult.httpBaseUrl)) {
          const lanHit = await LanDiscovery.probeHost(normalizedLan, 1200);
          if (lanHit !== null) {
            extraRoutes.push(relayRoute);
            const lanOk = await this.pairAndAddEnvironment(
              normalizedLan,
              relayResult.credential,
              rec.label,
              'lan',
              rec.environmentId,
              true,
              extraRoutes
            );
            if (lanOk) {
              this.showAccountSheet = false;
              return;
            }
          }
        }

        // Otherwise connect via the relay endpoint (which for `manual` is already the direct LAN URL!)
        if (normalizedLan.length > 0) {
          const lanRoute = new EnvironmentRoute();
          lanRoute.url = normalizedLan;
          lanRoute.kind = 'lan';
          lanRoute.source = 'auto';
          extraRoutes.push(lanRoute);
        }
        const connMethod: ConnectionMethod = relayResult.providerKind === 'manual' ? 'lan' : 'relay';
        const ok = await this.pairAndAddEnvironment(
          relayResult.httpBaseUrl,
          relayResult.credential,
          rec.label,
          connMethod,
          rec.environmentId,
          true,
          extraRoutes
        );
        if (ok) {
          this.showAccountSheet = false;
          return;
        }
      }

      // Step 2: Relay tunnel offline / unavailable -> seamlessly use Direct LAN!
      const fallbackLan = normalizedLan.length > 0
        ? normalizedLan
        : (rec.providerKind === 'manual' ? PairingParser.normalizeHostUrl(rec.httpBaseUrl) : '');

      if (fallbackLan.length > 0) {
        // Check if we already have a saved profile with credentials for this machine
        const existingEnv = this.findEnvironmentByRelayId(rec.environmentId);
        if (existingEnv !== null && existingEnv.accessToken.length > 0) {
          await this.addEnvironmentRoute(existingEnv.id, fallbackLan, 'lan');
          await this.switchEnvironmentRoute(existingEnv.id, fallbackLan);
          this.showAccountSheet = false;
          return;
        }

        // Probe LAN host directly
        const lanHit = await LanDiscovery.probeHost(fallbackLan, 1500);
        if (lanHit !== null) {
          const directOk = await this.pairAndAddEnvironment(
            fallbackLan,
            '',
            rec.label || lanHit.label,
            'lan',
            rec.environmentId,
            false
          );
          if (directOk) {
            this.showAccountSheet = false;
            return;
          }
          // LAN server is live & reachable, just needs a 1-time pairing code -> prefill ConnectionsSheet!
          this.pendingPairHostPrefill = fallbackLan;
          this.pendingPairLabelPrefill = rec.label || lanHit.label;
          this.showAccountSheet = false;
          this.showConnectionsSheet = true;
          this.showToast(
            I18n.text(`已找到局域网主机 ${fallbackLan}，请粘贴配对码完成直连`, `Found LAN host ${fallbackLan}; paste pairing code to connect`)
          );
          return;
        }
      }

      // Step 3: Neither cloud tunnel nor LAN reachable yet -> report exact reason cleanly
      const reasonText = relayResult !== null && relayResult.errorMessage.length > 0
        ? relayResult.errorMessage
        : I18n.text('云端隧道离线，请在下方输入局域网 IP 或点击「扫描局域网」直连', 'Cloud tunnel offline — scan LAN or enter local IP below');
      this.showToast(reasonText, true);
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      this.showToast(msg, true);
    } finally {
      this.connectingRelayEnvId = '';
    }
  }

  openLanPairingForHost(host: DiscoveredLanHost): void {
    // If signed in to T3 Account and this LAN host matches a linked T3 Connect machine,
    // use DPoP 1-tap host approval directly over LAN (zero manual pairing code!).
    if (this.cloudAccount.isSignedIn && this.relayEnvironments.length > 0) {
      for (let i = 0; i < this.relayEnvironments.length; i++) {
        const rec = this.relayEnvironments[i];
        if (
          (host.environmentId.length > 0 && rec.environmentId === host.environmentId) ||
          (host.label.length > 0 && rec.label === host.label)
        ) {
          rec.discoveredLanUrl = host.httpBaseUrl;
          this.connectToRelayEnvironment(rec, host.httpBaseUrl);
          return;
        }
      }
    }

    // Otherwise try open LAN session first; if pairing code required, pre-fill the pairing form
    this.pairAndAddEnvironment(host.httpBaseUrl, '', host.label, 'lan', host.environmentId, false).then((ok: boolean) => {
      if (!ok) {
        this.pendingPairHostPrefill = host.httpBaseUrl;
        this.pendingPairLabelPrefill = host.label;
        this.showAccountSheet = false;
        this.showConnectionsSheet = true;
      }
    });
  }

  async decideRelayHostRequest(req: RelayHostRequestItem, approve: boolean): Promise<void> {
    const jwt = await this.ensureFreshRelayJwt();
    if (jwt.length === 0) {
      this.showToast(I18n.text('账号令牌已过期，请重新登录', 'Account session expired — please sign in again'), true);
      return;
    }
    const ok = await this.cloudClient.decideHostRequest(
      this.cloudAccount.relayUrl,
      jwt,
      req.requestId,
      approve,
      req.hostKeyThumbprint
    );
    if (ok) {
      const next: RelayHostRequestItem[] = [];
      for (let i = 0; i < this.relayHostRequests.length; i++) {
        if (this.relayHostRequests[i].requestId !== req.requestId) {
          next.push(this.relayHostRequests[i]);
        }
      }
      this.relayHostRequests = next;
      this.showToast(approve ? I18n.text('已批准主机加入', 'Host approved') : I18n.text('已拒绝主机请求', 'Host rejected'));
      if (approve) {
        this.refreshCloudRelayState();
      }
    } else {
      this.showToast(I18n.text('操作失败，请稍后重试', 'Request failed — please try again'), true);
    }
  }

  async deregisterRelayEnvironment(rec: RelayEnvironmentRecord): Promise<void> {
    const jwt = await this.ensureFreshRelayJwt();
    if (jwt.length === 0) {
      this.showToast(I18n.text('账号令牌已过期，请重新登录', 'Account session expired — please sign in again'), true);
      return;
    }
    const ok = await this.cloudClient.unlinkRelayEnvironment(
      this.cloudAccount.relayUrl,
      jwt,
      rec.environmentId
    );
    if (ok) {
      const next: RelayEnvironmentRecord[] = [];
      for (let i = 0; i < this.relayEnvironments.length; i++) {
        if (this.relayEnvironments[i].environmentId !== rec.environmentId) {
          next.push(this.relayEnvironments[i]);
        }
      }
      this.relayEnvironments = next;
      // Remove any saved relay-only environment profile linked to this deregistered server
      const remainingEnvs: EnvironmentProfile[] = [];
      let removedActive = false;
      for (let i = 0; i < this.environments.length; i++) {
        const e = this.environments[i];
        if (e.relayEnvironmentId === rec.environmentId && e.connectionMethod === 'relay') {
          if (e.id === this.activeEnvironmentId) removedActive = true;
          continue;
        }
        remainingEnvs.push(e);
      }
      if (remainingEnvs.length !== this.environments.length) {
        this.environments = remainingEnvs;
        if (removedActive) {
          this.switchEnvironment(remainingEnvs.length > 0 ? remainingEnvs[0].id : '');
        } else {
          this.settingsStore.saveEnvironments(this.environments, this.activeEnvironmentId);
        }
      }
      this.showToast(I18n.text(`已解绑 ${rec.label}`, `Deregistered ${rec.label}`));
    } else {
      this.showToast(I18n.text('解绑失败，请稍后重试', 'Unlink failed — please try again'), true);
    }
  }

  async deleteCloudAccount(): Promise<DeleteAccountResult> {
    if (!this.cloudAccount.isSignedIn) {
      return { ok: false, requiresBrowserReauth: false, errorMessage: '' };
    }
    const res = await this.cloudClient.deleteAccount(this.cloudAccount.clerkClientToken);
    if (res.ok) {
      this.signOutCloudAccount(true);
      this.addDiagnostic('info', 'cloud', 'T3 account permanently deleted');
      this.showToast(
        I18n.text('T3 账号已永久注销并清除本地云端数据', 'T3 Account permanently deleted and local data cleared')
      );
      return res;
    }
    if (res.requiresBrowserReauth) {
      this.addDiagnostic('warn', 'cloud', 'Account deletion requires browser reverification');
      this.openExternalUrl(T3_WEB_APP_URL);
      this.showToast(
        I18n.text(
          '为保障账号安全，请在打开的系统浏览器中完成身份确认并删除账号',
          'For security, please verify and delete your account in the opened browser page'
        ),
        true
      );
      return res;
    }
    this.showToast(
      res.errorMessage.length > 0
        ? res.errorMessage
        : I18n.text('账号注销失败，请稍后重试', 'Could not delete account — please try again'),
      true
    );
    return res;
  }

  signOutCloudAccount(silent: boolean = false): void {
    const empty = new CloudAccountState();
    this.cloudAccount = empty;
    this.pendingOAuthClientToken = '';
    this.pendingOAuthSignInId = '';
    this.cloudClient.clearDpopCache();
    this.relayEnvironments = [];
    this.relayHostRequests = [];
    // Clear persisted ArkWeb Clerk cookies so subsequent sign-in doesn't auto-relogin to the signed-out account
    try {
      webview.WebCookieManager.clearAllCookiesSync();
      webview.WebCookieManager.saveCookieAsync().catch((_e: Error) => {});
    } catch (_e) {}
    const remaining: EnvironmentProfile[] = [];
    for (let i = 0; i < this.environments.length; i++) {
      if (this.environments[i].connectionMethod !== 'relay') {
        remaining.push(this.environments[i]);
      }
    }
    this.environments = remaining;
    if (this.findEnvironment(this.activeEnvironmentId) === null) {
      this.switchEnvironment(remaining.length > 0 ? remaining[0].id : '');
    } else {
      this.settingsStore.saveEnvironments(this.environments, this.activeEnvironmentId);
    }
    this.settingsStore.saveCloudAccount(empty);
    if (!silent) {
      this.addDiagnostic('info', 'cloud', 'Signed out of T3 account');
      this.showToast(I18n.text('已退出 T3 账号', 'Signed out of T3 account'));
    }
  }

  // --- Settings Mutations ---

  setAppearance(mode: AppearanceMode): void {
    this.settings.appearance = mode;
    if (mode === 'dark') {
      this.isDark = true;
    } else if (mode === 'light') {
      this.isDark = false;
    } else if (this.uiContext !== null) {
      const sysMode = this.uiContext.config.colorMode;
      if (sysMode !== undefined && sysMode !== ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET) {
        this.isDark = sysMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
      }
    }
    if (this.themeListener !== null) {
      this.themeListener(this.isDark);
    }
    this.settingsStore.saveSettings(this.settings);
  }

  setHandAdaptive(enabled: boolean): void {
    this.settings.handAdaptive = enabled;
    this.settingsStore.saveSettings(this.settings);
    if (this.handAdaptiveListener !== null) {
      this.handAdaptiveListener(enabled);
    }
  }

  setAccent(accent: AccentPreset): void {
    this.settings.accent = accent;
    this.settingsStore.saveSettings(this.settings);
  }

  setLanguage(pref: LanguagePreference): void {
    this.settings.language = pref;
    I18n.setLanguage(pref);
    this.language = I18n.language();
    this.settingsStore.saveSettings(this.settings);
  }

  setChatFontScale(scale: number): void {
    const clamped = Math.max(0.85, Math.min(1.4, Math.round(scale * 100) / 100));
    if (this.settings.chatFontScale === clamped) {
      return;
    }
    this.settings.chatFontScale = clamped;
    this.settingsStore.saveSettings(this.settings);
  }

  scaledChatFont(baseVp: number, minVp: number = 10, maxVp: number = 24): number {
    const scaled = Math.round(baseVp * this.settings.chatFontScale * 10) / 10;
    return Math.max(minVp, Math.min(maxVp, scaled));
  }

  saveSettings(): void {
    this.settingsStore.saveSettings(this.settings);
  }

  // --- Helpers ---

  private appendMessage(threadId: string, msg: ThreadMessageItem): void {
    const list = this.messagesByThread.get(threadId) ?? [];
    list.push(msg);
    this.messagesByThread.set(threadId, list);
    if (this.selectedThreadId === threadId) {
      this.syncVisibleWindowForSelectedThread(list, false);
    }
  }

  private sanitizeDiagnosticText(raw: string, maskPii: boolean = false): string {
    if (raw.length === 0) {
      return '';
    }
    let out = raw.replace(
      /(wsTicket|dpop|rotating_token_nonce|subject_token|access_token|refresh_token|authorization|token|code|ticket)=([^&\s"']+)/gi,
      '$1=[REDACTED]'
    );
    out = out.replace(
      /eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}/g,
      '[JWT_REDACTED]'
    );
    if (maskPii) {
      out = out.replace(
        /[A-Za-z0-9._%+-]+@([A-Za-z0-9.-]+\.[A-Za-z]{2,})/g,
        '***@$1'
      );
      out = out.replace(
        /(https?:\/\/)([^./\s]+)(\.relay\.t3\.codes)/gi,
        '$1***$3'
      );
    }
    return out;
  }

  addDiagnostic(level: 'info' | 'warn' | 'error', category: string, message: string): void {
    const safeMsg = this.sanitizeDiagnosticText(message, false);
    const ev = new DiagnosticEvent();
    ev.id = `diag-${Date.now()}-${Math.floor(Math.random() * 10000)}`;
    ev.timestamp = this.nowClockWithSeconds();
    ev.fullTimestamp = this.nowDateClockWithSeconds();
    ev.level = level;
    ev.category = category;
    ev.message = safeMsg;
    const next = this.diagnostics.slice();
    next.unshift(ev);
    if (next.length > 250) {
      next.pop();
    }
    this.diagnostics = next;
    const hilogMsg = this.sanitizeDiagnosticText(safeMsg, true);
    hilog.info(DOMAIN, TAG, '[%{public}s] %{public}s', category, hilogMsg);
  }

  clearDiagnostics(): void {
    this.diagnostics = [];
    this.addDiagnostic('info', 'diag', I18n.text('诊断日志已清空', 'Diagnostics log cleared'));
  }

  buildDiagnosticsReportText(events: DiagnosticEvent[], viewportSummary: string): string {
    const env = this.activeEnvironment();
    const lines: string[] = [];
    lines.push('=== Molly T3Code Diagnostics Report ===');
    lines.push(`Generated: ${new Date().toISOString()}`);
    lines.push(`App: Molly T3Code v${APP_VERSION_NAME} (Protocol v${APP_PROTOCOL_VERSION})`);
    lines.push(`Viewport: ${viewportSummary}`);
    lines.push(`Host: ${env !== null ? `${env.label} (${env.status})` : 'None (offline)'}`);
    const activeUrl = env !== null && env.hostUrl.length > 0
      ? this.sanitizeDiagnosticText(env.hostUrl, true)
      : 'n/a';
    lines.push(`Active URL: ${activeUrl}`);
    lines.push(`Threads: active=${this.threads.length}, archived=${this.archivedThreads.length}${this.archivedThreadsLoaded ? '' : ' (unloaded)'}`);
    lines.push(`Notifications: enabled=${this.settings.notificationsEnabled}, granted=${this.systemNotificationsGranted}`);
    lines.push(`Keep-Alive: enabled=${this.settings.backgroundKeepAlive}, mode=${this.keepAliveMode} (${this.keepAliveDetail || 'n/a'})`);
    lines.push(`Events (${events.length}/${this.diagnostics.length}):`);
    lines.push('---------------------------------------');
    for (let i = 0; i < events.length; i++) {
      const ev = events[i];
      const ts = ev.fullTimestamp.length > 0 ? ev.fullTimestamp : ev.timestamp;
      lines.push(`[${ts}] [${ev.level.toUpperCase()}] [${ev.category.toUpperCase()}] ${this.sanitizeDiagnosticText(ev.message, true)}`);
    }
    return lines.join('\n');
  }

  private nowClockWithSeconds(): string {
    const d = new Date();
    const hh = String(d.getHours()).padStart(2, '0');
    const mm = String(d.getMinutes()).padStart(2, '0');
    const ss = String(d.getSeconds()).padStart(2, '0');
    return `${hh}:${mm}:${ss}`;
  }

  private nowDateClockWithSeconds(): string {
    const d = new Date();
    const mo = String(d.getMonth() + 1).padStart(2, '0');
    const da = String(d.getDate()).padStart(2, '0');
    const hh = String(d.getHours()).padStart(2, '0');
    const mm = String(d.getMinutes()).padStart(2, '0');
    const ss = String(d.getSeconds()).padStart(2, '0');
    return `${mo}-${da} ${hh}:${mm}:${ss}`;
  }

  showToast(message: string, isError: boolean = false): void {
    const raw = (message ?? '').replace(/\s+/g, ' ').trim();
    if (raw.length === 0) {
      return;
    }
    const text = raw.length > 140 ? `${raw.substring(0, 139)}…` : raw;
    if (this.toastPresenter !== null) {
      this.toastPresenter(text, isError);
    } else {
      this.pendingEarlyToastMessage = text;
      this.pendingEarlyToastIsError = isError;
    }
  }

  private nowClock(): string {
    const d = new Date();
    const hh = String(d.getHours()).padStart(2, '0');
    const mm = String(d.getMinutes()).padStart(2, '0');
    return `${hh}:${mm}`;
  }

  private obj(parent: Record<string, Object>, key: string): Record<string, Object> {
    const val = parent[key];
    if (val !== null && val !== undefined && typeof val === 'object') {
      return val as Record<string, Object>;
    }
    return {};
  }

  private str(parent: Record<string, Object>, key: string): string {
    const val = parent[key];
    return typeof val === 'string' ? val : '';
  }
}
