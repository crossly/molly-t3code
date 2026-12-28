/**
 * Domain models for Molly T3 (HarmonyOS native T3 Code client).
 * Strictly typed for ArkTS V2 (@ObservedV2 / @Trace).
 */

export type ConnectionMethod = 'lan' | 'tailscale' | 'relay' | 'ssh';
export type ConnectionStatus = 'connected' | 'connecting' | 'reconnecting' | 'offline' | 'auth_error';
export type AuthTokenScheme = 'Bearer' | 'DPoP';
export type RouteKind = 'lan' | 'tailscale' | 'relay' | 'manual';
export type RouteSource = 'paired' | 'auto' | 'relay' | 'manual';
export type PrRoutingMode = 'off' | 'read' | 'read_and_act';

export type RouteProbeState = 'unknown' | 'probing' | 'reachable' | 'unreachable';

@ObservedV2
export class EnvironmentRoute {
  @Trace url: string = '';
  @Trace kind: RouteKind = 'lan';
  @Trace source: RouteSource = 'paired';
  @Trace inUse: boolean = false;
  @Trace latencyMs: number = 0;
  @Trace probeState: RouteProbeState = 'unknown';
  @Trace lastProbedAt: number = 0;
}

@ObservedV2
export class ServerProviderInfo {
  @Trace id: string = '';
  @Trace label: string = '';
  @Trace driverKind: string = '';
  @Trace version: string = '';
  @Trace latestVersion: string = '';
  @Trace state: string = 'ready';
  @Trace statusText: string = '';
  @Trace enabled: boolean = true;
  @Trace installed: boolean = true;
  @Trace authStatus: string = 'authenticated';
  @Trace authLabel: string = '';
}

export type WorkspaceTabId = 'threads' | 'pullRequests' | 'issues' | 'workflows' | 'usage' | 'settings';
export type ThreadStatus = 'working' | 'attention' | 'idle' | 'settled' | 'error';
export type InteractionMode = 'default' | 'plan';
export type RuntimeMode = 'approval-required' | 'auto-accept-edits' | 'auto' | 'full-access';
export type NewThreadSubView = 'main' | 'pick_project' | 'new_project' | 'pick_model' | 'pick_branch';
export type ReasoningEffort = 'none' | 'minimal' | 'low' | 'medium' | 'high' | 'xhigh' | 'max';
export type ProjectClonePhase = 'running' | 'done' | 'failed' | 'cancelled';

export function normalizeReasoningEffort(raw: string): ReasoningEffort | null {
  const v = raw.trim().toLowerCase();
  if (
    v === 'none' ||
    v === 'minimal' ||
    v === 'low' ||
    v === 'medium' ||
    v === 'high' ||
    v === 'xhigh' ||
    v === 'max'
  ) {
    return v;
  }
  return null;
}

@ObservedV2
export class ProjectCloneState {
  @Trace projectId: string = '';
  @Trace remoteUrl: string = '';
  @Trace destinationPath: string = '';
  @Trace phase: ProjectClonePhase = 'running';
  @Trace stage: string = 'connecting';
  @Trace percent: number = -1;
  @Trace detail: string = '';
  @Trace stalled: boolean = false;
  @Trace error: string = '';
  @Trace sequence: number = 0;
}

export type TimelineItemKind =
  | 'user_message'
  | 'assistant_message'
  | 'reasoning'
  | 'proposed_plan'
  | 'todo_list'
  | 'tool_group'
  | 'command_execution'
  | 'file_change'
  | 'file_search'
  | 'web_search'
  | 'approval_request'
  | 'user_input_request'
  | 'checkpoint'
  | 'subagent'
  | 'dynamic_tool'
  | 'system_notice'
  | 'error'
  | 'handoff'
  | 'fork'
  | 'compaction'
  | 'run_duration';

export type ToolRunStatus = 'running' | 'completed' | 'failed' | 'pending';

export type InspectorPaneTab = 'files' | 'diffs' | 'git' | 'terminal' | 'preview';

@ObservedV2
export class EnvironmentProfile {
  @Trace id: string = '';
  @Trace relayEnvironmentId: string = '';
  @Trace label: string = '';
  @Trace hostUrl: string = '';
  @Trace accessToken: string = '';
  @Trace tokenType: AuthTokenScheme = 'Bearer';
  @Trace pairingCode: string = '';
  @Trace connectionMethod: ConnectionMethod = 'lan';
  @Trace status: ConnectionStatus = 'offline';
  @Trace statusMessage: string = '';
  @Trace lastLatencyMs: number = 0;
  @Trace serverVersion: string = '';
  @Trace osName: string = '';
  @Trace machineKind: string = '';
  @Trace homeDirectory: string = '';
  @Trace hostCwd: string = '';
  @Trace enabled: boolean = true;
  @Trace prRouting: PrRoutingMode = 'read_and_act';
  @Trace routes: EnvironmentRoute[] = [];
  @Trace providers: ServerProviderInfo[] = [];
}

@ObservedV2
export class ProjectInfo {
  @Trace id: string = '';
  @Trace environmentId: string = '';
  @Trace name: string = '';
  @Trace path: string = '';
  @Trace defaultBranch: string = 'main';
  @Trace currentBranch: string = 'main';
  @Trace iconKind: string = '';
  @Trace iconEmoji: string = '';
  @Trace iconText: string = '';
  @Trace iconColor: string = '';
  @Trace faviconPath: string = '';
}

export interface HostBrowseDirEntry {
  name: string;
  fullPath: string;
}

export interface HostBrowseDirResult {
  parentPath: string;
  entries: HostBrowseDirEntry[];
  error: string;
}

export interface ProjectBranchRef {
  name: string;
  current: boolean;
  isDefault: boolean;
}

export interface ProjectBranchesResult {
  isRepo: boolean;
  hasPrimaryRemote: boolean;
  branches: ProjectBranchRef[];
  error: string;
}

export interface LaunchThreadOptions {
  projectId: string;
  useScratch: boolean;
  title: string;
  initialPrompt: string;
  modelId: string;
  providerId: string;
  effort: ReasoningEffort;
  interactionMode: InteractionMode;
  runtimeMode: RuntimeMode;
  useWorktree: boolean;
  baseRef: string;
  branchName: string;
  startFromOrigin: boolean;
}

@ObservedV2
export class ThreadSummary {
  @Trace id: string = '';
  @Trace environmentId: string = '';
  @Trace projectId: string = '';
  @Trace projectName: string = '';
  @Trace title: string = '';
  @Trace branch: string = 'main';
  @Trace worktreePath: string = '';
  @Trace status: ThreadStatus = 'idle';
  @Trace pinned: boolean = false;
  @Trace archived: boolean = false;
  @Trace unreadCount: number = 0;
  @Trace providerId: string = 'claude';
  @Trace providerLabel: string = '';
  @Trace providerDriver: string = '';
  @Trace modelId: string = 'claude-sonnet-4-6';
  @Trace modelLabel: string = '';
  @Trace effort: ReasoningEffort = 'high';
  @Trace interactionMode: InteractionMode = 'default';
  @Trace runtimeMode: RuntimeMode = 'full-access';
  @Trace linkedPrNumber: number = 0;
  @Trace linkedPrState: string = '';
  @Trace linkedIssueKey: string = '';
  @Trace diffAdded: number = 0;
  @Trace diffRemoved: number = 0;
  @Trace updatedAt: string = '';
  @Trace updatedAtMs: number = 0;
  @Trace previewText: string = '';
  @Trace subagentCount: number = 0;
  @Trace queuedCount: number = 0;
  @Trace backgroundTaskCount: number = 0;
  @Trace parentThreadId: string = '';
  @Trace rootThreadId: string = '';
  @Trace isSubagent: boolean = false;
}

@ObservedV2
export class SubagentThreadRecord {
  @Trace id: string = '';
  @Trace childThreadId: string = '';
  @Trace parentThreadId: string = '';
  @Trace title: string = '';
  @Trace summary: string = '';
  @Trace prompt: string = '';
  @Trace driver: string = '';
  @Trace providerInstanceId: string = '';
  @Trace providerLabel: string = '';
  @Trace modelLabel: string = '';
  @Trace role: string = '';
  @Trace status: 'running' | 'completed' | 'failed' | 'queued' = 'completed';
  @Trace updatedAt: string = '';
  @Trace updatedAtMs: number = 0;
}

@ObservedV2
export class HostDirEntry {
  @Trace path: string = '';
  @Trace name: string = '';
  @Trace isDir: boolean = false;
  @Trace ignored: boolean = false;
}

@ObservedV2
export class TodoItem {
  @Trace id: string = '';
  @Trace label: string = '';
  @Trace done: boolean = false;
  @Trace active: boolean = false;
  @Trace failed: boolean = false;
  @Trace skipped: boolean = false;
}

@ObservedV2
export class ComposerAttachment {
  @Trace id: string = '';
  @Trace kind: 'image' | 'file' | 'tool_image' = 'file';
  @Trace name: string = '';
  @Trace uri: string = '';
  @Trace mimeType: string = 'application/octet-stream';
  @Trace sizeBytes: number = 0;
  @Trace dataUrl: string = '';
  @Trace toolItemId: string = '';
  @Trace toolImageIndex: number = 0;
}

@ObservedV2
export class ToolCallDetail {
  @Trace id: string = '';
  @Trace category: string = 'tool';
  @Trace title: string = '';
  @Trace subtitle: string = '';
  @Trace status: ToolRunStatus = 'completed';
  @Trace command: string = '';
  @Trace output: string = '';
  @Trace filePath: string = '';
}

@ObservedV2
export class ThreadMessageItem {
  @Trace id: string = '';
  @Trace kind: TimelineItemKind = 'assistant_message';
  @Trace role: string = 'assistant';
  @Trace title: string = '';
  @Trace subtitle: string = '';
  @Trace text: string = '';
  @Trace toolStatus: ToolRunStatus = 'completed';
  @Trace toolCalls: ToolCallDetail[] = [];
  @Trace attachments: ComposerAttachment[] = [];
  @Trace planId: string = '';
  @Trace todoItems: TodoItem[] = [];
  @Trace expanded: boolean = false;
  @Trace timestamp: string = '';
  @Trace isStreaming: boolean = false;
  @Trace subagentChildThreadId: string = '';
  @Trace subagentDriver: string = '';
  @Trace subagentModel: string = '';
  @Trace subagentSummary: string = '';
  @Trace subagentRole: string = '';
  // Protocol v2 message/run/checkpoint linkage for Edit & Revert (checkpoint.rollback) & per-turn work timer
  @Trace messageId: string = '';
  @Trace runId: string = '';
  @Trace runStartMs: number = 0;
  @Trace runDurationMs: number = 0;
  @Trace runIsActive: boolean = false;
  @Trace runPhase: string = '';
  @Trace revertCheckpointId: string = '';
  @Trace revertScopeId: string = '';
  @Trace revertHasFiles: boolean = false;
  // Protocol v2 context compaction metadata (idle auto-compaction & manual / provider compaction)
  @Trace compactionTrigger: string = '';
  @Trace compactionBeforeTokens: number = -1;
  @Trace compactionAfterTokens: number = -1;
  @Trace compactionStopped: boolean = false;
  @Trace compactionItemId: string = '';
}

@ObservedV2
export class QueuedMessage {
  @Trace id: string = '';
  @Trace text: string = '';
  @Trace createdAt: string = '';
  @Trace intent: string = 'queue';
  @Trace attachmentCount: number = 0;
}

@ObservedV2
export class PendingQuestionOption {
  @Trace value: string = '';
  @Trace label: string = '';
  @Trace description: string = '';
  @Trace preview: string = '';
}

@ObservedV2
export class PendingUserQuestion {
  @Trace id: string = '';
  @Trace header: string = '';
  @Trace question: string = '';
  @Trace multiSelect: boolean = false;
  @Trace required: boolean = true;
  @Trace allowCustomAnswer: boolean = true;
  @Trace initialAnswer: string = '';
  @Trace options: PendingQuestionOption[] = [];
}

@ObservedV2
export class PendingApprovalOption {
  @Trace decision: string = 'accept';
  @Trace label: string = '';
}

@ObservedV2
export class PendingRuntimeRequest {
  @Trace requestId: string = '';
  @Trace kind: 'approval' | 'user_input' = 'approval';
  @Trace title: string = '';
  @Trace detail: string = '';
  @Trace reason: string = '';
  @Trace canRespond: boolean = true;
  @Trace dismissible: boolean = false;
  @Trace options: PendingApprovalOption[] = [];
  @Trace questions: PendingUserQuestion[] = [];
}

@ObservedV2
export class PendingBackgroundTask {
  @Trace taskId: string = '';
  @Trace kind: 'command' | 'subagent' | 'monitor' | 'background_task' = 'background_task';
  @Trace description: string = '';
  @Trace command: string = '';
  @Trace itemId: string = '';
  @Trace nativeItemId: string = '';
  @Trace childThreadId: string = '';
  @Trace awaited: boolean = false;
  @Trace needsUserAction: boolean = false;
  @Trace startedAt: string = '';
  @Trace status: string = 'running';
  @Trace output: string = '';
}

@ObservedV2
export class FileEntry {
  @Trace path: string = '';
  @Trace name: string = '';
  @Trace isDir: boolean = false;
  @Trace size: number = 0;
  @Trace gitStatus: string = '';
  @Trace depth: number = 0;
  @Trace expanded: boolean = false;
}

@ObservedV2
export class DiffLine {
  @Trace lineType: 'add' | 'del' | 'context' | 'hunk' = 'context';
  @Trace oldLine: number = 0;
  @Trace newLine: number = 0;
  @Trace text: string = '';
}

@ObservedV2
export class ReviewComment {
  @Trace id: string = '';
  @Trace filePath: string = '';
  @Trace lineNumber: number = 0;
  @Trace author: string = '';
  @Trace body: string = '';
  @Trace createdAt: string = '';
  @Trace resolved: boolean = false;
}

@ObservedV2
export class DiffFile {
  @Trace path: string = '';
  @Trace oldPath: string = '';
  @Trace status: 'modified' | 'added' | 'deleted' | 'renamed' = 'modified';
  @Trace additions: number = 0;
  @Trace deletions: number = 0;
  @Trace viewed: boolean = false;
  @Trace expanded: boolean = true;
  @Trace lines: DiffLine[] = [];
  @Trace comments: ReviewComment[] = [];
}

@ObservedV2
export class GitCommitInfo {
  @Trace hash: string = '';
  @Trace message: string = '';
  @Trace author: string = '';
  @Trace date: string = '';
}

@ObservedV2
export class GitStatusInfo {
  @Trace branch: string = 'main';
  @Trace upstream: string = 'origin/main';
  @Trace ahead: number = 0;
  @Trace behind: number = 0;
  @Trace stagedFiles: string[] = [];
  @Trace unstagedFiles: string[] = [];
  @Trace untrackedFiles: string[] = [];
  @Trace branches: string[] = [];
  @Trace recentCommits: GitCommitInfo[] = [];
}

@ObservedV2
export class PullRequestItem {
  @Trace id: string = '';
  @Trace projectId: string = '';
  @Trace host: string = '';
  @Trace provider: string = 'github';
  @Trace number: number = 0;
  @Trace title: string = '';
  @Trace repo: string = '';
  @Trace author: string = '';
  @Trace state: 'open' | 'draft' | 'merged' | 'closed' = 'open';
  @Trace isDraft: boolean = false;
  @Trace mergeability: string = 'unknown';
  @Trace branch: string = '';
  @Trace baseBranch: string = 'main';
  @Trace checksStatus: 'passing' | 'pending' | 'failing' | 'none' = 'none';
  @Trace reviewDecision: string = '';
  @Trace additions: number = 0;
  @Trace deletions: number = 0;
  @Trace changedFilesCount: number = 0;
  @Trace commentsCount: number = 0;
  @Trace updatedAt: string = '';
  @Trace body: string = '';
  @Trace labels: string[] = [];
  @Trace linkedThreadId: string = '';
  @Trace url: string = '';
  @Trace comments: ReviewComment[] = [];
}

@ObservedV2
export class IssueItem {
  @Trace id: string = '';
  @Trace projectId: string = '';
  @Trace host: string = '';
  @Trace scope: string = '';
  @Trace key: string = '';
  @Trace displayKey: string = '';
  @Trace title: string = '';
  @Trace repo: string = '';
  @Trace tracker: 'github' | 'linear' | 'jira' = 'github';
  @Trace state: 'open' | 'in_progress' | 'closed' = 'open';
  @Trace priority: 'urgent' | 'high' | 'medium' | 'low' = 'medium';
  @Trace author: string = '';
  @Trace labels: string[] = [];
  @Trace commentsCount: number = 0;
  @Trace updatedAt: string = '';
  @Trace body: string = '';
  @Trace linkedThreadId: string = '';
  @Trace url: string = '';
  @Trace comments: ReviewComment[] = [];
}

@ObservedV2
export class WorkflowRunItem {
  @Trace id: string = '';
  @Trace name: string = '';
  @Trace status: 'running' | 'waiting' | 'completed' | 'failed' = 'running';
  @Trace stepSummary: string = '';
  @Trace startedAt: string = '';
  @Trace threadId: string = '';
  @Trace pendingPrompt: string = '';
}

@ObservedV2
export class ModelOption {
  @Trace id: string = '';
  @Trace name: string = '';
  @Trace shortName: string = '';
  @Trace providerId: string = '';
  @Trace providerLabel: string = '';
  @Trace driverKind: string = '';
  @Trace supportsEffort: boolean = true;
  @Trace reasoningOptionId: string = 'effort';
  @Trace defaultEffort: string = '';
  @Trace effortOptions: string[] = [];
  @Trace rawEffortValues: string[] = [];
  @Trace isLegacy: boolean = false;
  @Trace isDefault: boolean = false;
  @Trace badge: string = '';
}

@ObservedV2
export class UsageLimitItem {
  @Trace id: string = '';
  @Trace providerId: string = '';
  @Trace providerLabel: string = '';
  @Trace driverKind: string = '';
  @Trace windowKind: string = 'other';
  @Trace windowLabel: string = '';
  @Trace usedPercent: number = 0;
  @Trace resetText: string = '';
  @Trace costUsd: number = 0;
  @Trace tokensMillions: number = 0;
  @Trace status: 'healthy' | 'warning' | 'limited' = 'healthy';
}

@ObservedV2
export class UsageDailyPoint {
  @Trace key: string = '';
  @Trace label: string = '';
  @Trace shortLabel: string = '';
  @Trace costUsd: number = 0;
  @Trace totalTokens: number = 0;
  @Trace records: number = 0;
}

@ObservedV2
export class UsageBreakdownRow {
  @Trace id: string = '';
  @Trace label: string = '';
  @Trace subLabel: string = '';
  @Trace provider: string = '';
  @Trace costUsd: number = 0;
  @Trace cacheSavingsUsd: number = 0;
  @Trace totalTokens: number = 0;
  @Trace inputTokens: number = 0;
  @Trace cachedInputTokens: number = 0;
  @Trace cacheWriteTokens: number = 0;
  @Trace outputTokens: number = 0;
  @Trace reasoningTokens: number = 0;
  @Trace records: number = 0;
  @Trace sharePercent: number = 0;
}

@ObservedV2
export class UsageAccessNotice {
  @Trace instanceId: string = '';
  @Trace provider: string = '';
  @Trace driver: string = '';
  @Trace pathsText: string = '';
}

@ObservedV2
export class TerminalSession {
  @Trace id: string = '';
  @Trace title: string = '';
  @Trace cwd: string = '';
  @Trace running: boolean = true;
  @Trace lines: string[] = [];
}

@ObservedV2
export class PreviewTarget {
  @Trace id: string = '';
  @Trace title: string = '';
  @Trace url: string = '';
  @Trace kind: 'browser' | 'local' | 'device' = 'local';
  @Trace platform: string = '';
}

@ObservedV2
export class DiagnosticEvent {
  @Trace id: string = '';
  @Trace timestamp: string = '';
  @Trace fullTimestamp: string = '';
  @Trace level: 'info' | 'warn' | 'error' = 'info';
  @Trace category: string = '';
  @Trace message: string = '';
}

@ObservedV2
export class CloudAccountState {
  @Trace isSignedIn: boolean = false;
  @Trace userId: string = '';
  @Trace email: string = '';
  @Trace displayName: string = '';
  @Trace avatarUrl: string = '';
  @Trace sessionId: string = '';
  @Trace relayJwt: string = '';
  @Trace clerkClientToken: string = '';
  @Trace relayUrl: string = 'https://relay.t3.codes';
  @Trace t3ChatLinked: boolean = false;
  @Trace t3ChatEmail: string = '';
  @Trace lastSyncedAt: string = '';
}

@ObservedV2
export class RelayEnvironmentRecord {
  @Trace environmentId: string = '';
  @Trace label: string = '';
  @Trace providerKind: string = 'cloudflare_tunnel';
  @Trace httpBaseUrl: string = '';
  @Trace wsBaseUrl: string = '';
  @Trace endpointUrl: string = '';
  @Trace linkedAt: string = '';
  @Trace onlineStatus: 'unknown' | 'checking' | 'online' | 'offline' = 'unknown';
  @Trace statusDetail: string = '';
  @Trace offlineReason: string = '';
  @Trace serverVersion: string = '';
  @Trace osName: string = '';
  @Trace discoveredLanUrl: string = '';
}

@ObservedV2
export class RelayHostRequestItem {
  @Trace requestId: string = '';
  @Trace hostLabel: string = '';
  @Trace hostOs: string = '';
  @Trace hostKeyThumbprint: string = '';
  @Trace status: string = 'pending';
  @Trace requestedAt: string = '';
}

