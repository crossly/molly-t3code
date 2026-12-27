import { I18n } from '../common/I18n';
import { MotionTokens } from '../common/MotionTokens';
import { ThemeTokens } from '../common/ThemeTokens';
import {
  HostBrowseDirEntry,
  InteractionMode,
  ModelOption,
  NewThreadSubView,
  normalizeReasoningEffort,
  ProjectBranchRef,
  ProjectCloneState,
  ProjectInfo,
  ReasoningEffort,
  RuntimeMode
} from '../model/T3Models';
import { T3AppStore } from '../store/T3AppStore';
import { ProjectIconBadge } from './ProjectIconBadge';
import { reasoningEffortShortLabel, RuntimeModePicker } from './RuntimeModePicker';
import { WindowInsets } from './WindowInsets';

type AddProjectMode = 'create' | 'existing' | 'clone';

interface NewThreadProviderTab {
  id: string;
  label: string;
  driverKind: string;
  count: number;
}

/**
 * Zero-Horizontal-Scroll, High-Efficiency New Agent Thread & New Project Sheet:
 * - Main view fits cleanly on a single screen with ZERO horizontal ScrollViews:
 *   1. Prompt-first composer at top (with optional collapsible custom title)
 *   2. Compact Apple-style grouped rows for Workspace/Project, Model & Effort, Mode, and Git Worktree
 *   3. Official 4-tier Permissions card (Supervised / Auto-accept edits / Auto / Full access)
 *   4. Sticky primary launch button
 * - Dedicated, on-demand searchable VERTICAL list subviews (back-button aware, high 120Hz performance):
 *   * `pick_project`: Searchable vertical project list + Scratch + 1-tap New Project
 *   * `new_project`: New Blank (`projects.createNew`), Existing Host Dir (`filesystem.browse` + `projects.mutate`), Clone Repo (`projectClone.start`)
 *   * `pick_model`: Searchable vertical model list + wrapping provider filter + Effort segmented control
 *   * `pick_branch`: Searchable vertical local Git branch picker (`vcs.listRefs`)
 */
@ComponentV2
export struct NewThreadSheet {
  @Param store: T3AppStore = T3AppStore.instance();
  @Param insets: WindowInsets = WindowInsets.connect();

  // --- Thread Creation State ---
  @Local selectedProjectId: string = '';
  @Local useScratch: boolean = false;
  @Local promptInput: string = '';
  @Local showCustomTitle: boolean = false;
  @Local titleInput: string = '';
  @Local selectedModelId: string = '';
  @Local selectedProviderId: string = '';
  @Local selectedEffort: ReasoningEffort = 'high';
  @Local selectedInteraction: InteractionMode = 'default';
  @Local selectedRuntime: RuntimeMode = 'full-access';

  // --- Subview Search & Filters ---
  @Local projectSearchText: string = '';
  @Local modelSearchText: string = '';
  @Local selectedProviderFilter: string = '';
  @Local showLegacyModels: boolean = false;
  @Local branchSearchText: string = '';

  // --- Git / Worktree State ---
  @Local useWorktree: boolean = false;
  @Local isLoadingBranches: boolean = false;
  @Local projectIsRepo: boolean = false;
  @Local projectHasRemote: boolean = false;
  @Local projectBranches: ProjectBranchRef[] = [];
  @Local selectedBaseRef: string = 'main';
  @Local newBranchInput: string = '';
  @Local startFromOrigin: boolean = true;

  // --- New / Add / Clone Project Subview State ---
  @Local addProjectMode: AddProjectMode = 'create';
  @Local newProjectNameInput: string = '';
  @Local existingPathInput: string = '';
  @Local existingTitleInput: string = '';
  @Local existingTitleTouched: boolean = false;
  @Local createDirIfMissing: boolean = true;
  @Local browseParentPath: string = '';
  @Local browseEntries: HostBrowseDirEntry[] = [];
  @Local browseLoading: boolean = false;
  @Local browseError: string = '';
  @Local cloneUrlInput: string = '';
  @Local cloneTitleInput: string = '';
  @Local cloneTitleTouched: boolean = false;
  @Local cloneDestInput: string = '';
  @Local cloneDestTouched: boolean = false;

  // --- Submission Guards ---
  @Local isSubmittingThread: boolean = false;
  @Local isSubmittingProject: boolean = false;

  private branchRequestSeq: number = 0;
  private browseRequestSeq: number = 0;
  private isDisposed: boolean = false;

  aboutToAppear(): void {
    this.isDisposed = false;
    const active = this.store.activeThread();
    if (this.store.projects.length > 0) {
      if (this.store.selectedProjectId.length > 0 && this.store.findProjectById(this.store.selectedProjectId) !== null) {
        this.selectedProjectId = this.store.selectedProjectId;
      } else if (active !== null && active.projectId.length > 0 && this.store.findProjectById(active.projectId) !== null) {
        this.selectedProjectId = active.projectId;
      } else {
        this.selectedProjectId = this.store.projects[0].id;
      }
      this.useScratch = false;
    } else {
      this.selectedProjectId = '';
      this.useScratch = true;
    }

    if (active !== null && active.modelId.length > 0) {
      this.selectedModelId = active.modelId;
      this.selectedProviderId = active.providerId;
      this.selectedEffort = active.effort;
      this.selectedRuntime = active.runtimeMode;
    } else if (this.store.models.length > 0) {
      const first = this.pickDefaultModel();
      this.selectedModelId = first.id;
      this.selectedProviderId = first.providerId;
      const firstDef = normalizeReasoningEffort(first.defaultEffort);
      if (firstDef !== null) {
        this.selectedEffort = firstDef;
      }
    }
    this.clampEffortToSelectedModel();

    if (!this.useScratch && this.selectedProjectId.length > 0) {
      this.loadBranchesForSelectedProject();
    }

    if (this.store.newThreadSheetSubView === 'new_project') {
      this.prepareProjectSubview();
    }
  }

  aboutToDisappear(): void {
    this.isDisposed = true;
    this.branchRequestSeq++;
    this.browseRequestSeq++;
  }

  @Monitor('store.newThreadSheetSubView')
  onSubViewChanged(): void {
    if (this.store.newThreadSheetSubView === 'new_project') {
      this.prepareProjectSubview();
    }
  }

  @Monitor('store.projectCloneRevision')
  onCloneStateChanged(): void {
    const cs = this.activeProjectClone;
    if (cs !== null && cs.phase === 'done' && !this.projectIsRepo && !this.isLoadingBranches) {
      this.loadBranchesForSelectedProject();
    }
  }

  private isWideLayout(): boolean {
    return this.insets.widthVp >= 680;
  }

  private isKeyboardOpen(): boolean {
    return this.insets.keyboardHeightVp > 0;
  }

  private clearFocusSafely(): void {
    try {
      this.getUIContext().getFocusController().clearFocus();
    } catch (_e) {}
  }

  private closeSheet(): void {
    this.clearFocusSafely();
    this.store.closeNewThreadSheet();
  }

  private navigateToSubView(view: NewThreadSubView, resetStack: boolean = false): void {
    this.clearFocusSafely();
    if (view === 'pick_project') {
      this.projectSearchText = '';
    } else if (view === 'pick_model') {
      this.modelSearchText = '';
    } else if (view === 'pick_branch') {
      this.branchSearchText = '';
    }
    MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
      this.store.navigateNewThreadSubView(view, resetStack);
    });
    if (view === 'new_project') {
      this.prepareProjectSubview();
    }
  }

  private openNewProjectMode(mode: AddProjectMode): void {
    this.addProjectMode = mode;
    this.navigateToSubView('new_project');
  }

  private prepareProjectSubview(): void {
    if (this.addProjectMode === 'existing' && this.browseEntries.length === 0 && !this.browseLoading) {
      const initialDir = this.existingPathInput.trim().length > 0
        ? this.existingPathInput.trim()
        : this.initialBrowsePath();
      this.existingPathInput = initialDir;
      this.loadHostDirectories(initialDir);
    }
  }

  private initialBrowsePath(): string {
    const sep = this.store.hostPathSeparator();
    const env = this.store.activeEnvironment();
    if (env !== null && env.homeDirectory.length > 0) {
      return env.homeDirectory.replace(/[\\/]+$/, '') + sep;
    }
    return sep === '\\' ? '~\\' : '~/';
  }

  private pickDefaultModel(): ModelOption {
    for (let i = 0; i < this.store.models.length; i++) {
      if (this.store.models[i].isDefault && !this.store.models[i].isLegacy) {
        return this.store.models[i];
      }
    }
    for (let i = 0; i < this.store.models.length; i++) {
      if (!this.store.models[i].isLegacy) {
        return this.store.models[i];
      }
    }
    return this.store.models[0];
  }

  @Computed
  get selectedProjectObj(): ProjectInfo | null {
    if (this.useScratch || this.selectedProjectId.length === 0) {
      return null;
    }
    for (let i = 0; i < this.store.projects.length; i++) {
      if (this.store.projects[i].id === this.selectedProjectId) {
        return this.store.projects[i];
      }
    }
    return null;
  }

  @Computed
  get activeProjectClone(): ProjectCloneState | null {
    const rev = this.store.projectCloneRevision;
    if (rev < 0 || this.useScratch || this.selectedProjectId.length === 0) {
      return null;
    }
    return this.store.getProjectCloneState(this.selectedProjectId);
  }

  @Computed
  get filteredProjects(): ProjectInfo[] {
    const q = this.projectSearchText.trim().toLowerCase();
    if (q.length === 0) {
      return this.store.projects;
    }
    const out: ProjectInfo[] = [];
    for (let i = 0; i < this.store.projects.length; i++) {
      const p = this.store.projects[i];
      const hay = `${p.name} ${p.path}`.toLowerCase();
      if (hay.indexOf(q) >= 0) {
        out.push(p);
      }
    }
    return out;
  }

  @Computed
  get hasLegacyModels(): boolean {
    for (let i = 0; i < this.store.models.length; i++) {
      if (this.store.models[i].isLegacy) {
        return true;
      }
    }
    return false;
  }

  @Computed
  get activeModelsPool(): ModelOption[] {
    const out: ModelOption[] = [];
    for (let i = 0; i < this.store.models.length; i++) {
      const m = this.store.models[i];
      if (!this.showLegacyModels && m.isLegacy && !this.isModelSelected(m)) {
        continue;
      }
      out.push(m);
    }
    return out;
  }

  @Computed
  get providerTabs(): NewThreadProviderTab[] {
    const pool = this.activeModelsPool;
    const countMap = new Map<string, number>();
    const labelMap = new Map<string, string>();
    const driverMap = new Map<string, string>();
    const order: string[] = [];
    for (let i = 0; i < pool.length; i++) {
      const m = pool[i];
      const pid = m.providerId || 'default';
      const prev = countMap.get(pid);
      if (prev === undefined) {
        order.push(pid);
        labelMap.set(pid, m.providerLabel || pid);
        driverMap.set(pid, m.driverKind || '');
        countMap.set(pid, 1);
      } else {
        countMap.set(pid, prev + 1);
      }
    }
    const tabs: NewThreadProviderTab[] = [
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

  @Computed
  get filteredModels(): ModelOption[] {
    const pool = this.activeModelsPool;
    const q = this.modelSearchText.trim().toLowerCase();
    const out: ModelOption[] = [];
    for (let i = 0; i < pool.length; i++) {
      const m = pool[i];
      if (this.selectedProviderFilter.length > 0 && m.providerId !== this.selectedProviderFilter) {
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

  @Computed
  get selectedModelObj(): ModelOption | null {
    for (let i = 0; i < this.store.models.length; i++) {
      if (this.isModelSelected(this.store.models[i])) {
        return this.store.models[i];
      }
    }
    return null;
  }

  @Computed
  get activeEffortChoices(): ReasoningEffort[] {
    const sel = this.selectedModelObj;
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
    return ['low', 'medium', 'high', 'xhigh'];
  }

  @Computed
  get filteredBranches(): ProjectBranchRef[] {
    const q = this.branchSearchText.trim().toLowerCase();
    if (q.length === 0) {
      return this.projectBranches;
    }
    const out: ProjectBranchRef[] = [];
    for (let i = 0; i < this.projectBranches.length; i++) {
      if (this.projectBranches[i].name.toLowerCase().indexOf(q) >= 0) {
        out.push(this.projectBranches[i]);
      }
    }
    return out;
  }

  @Computed
  get newProjectPathPreview(): string {
    const sep = this.store.hostPathSeparator();
    const root = this.store.getManagedProjectsRoot().replace(/[\\/]+$/, '');
    const raw = this.newProjectNameInput.trim();
    if (raw.length === 0) {
      return root;
    }
    const slug = raw
      .toLowerCase()
      .replace(/[^a-z0-9\u4e00-\u9fff._-]+/g, '-')
      .replace(/^-+|-+$/g, '') || raw;
    return `${root}${sep}${slug}`;
  }

  @Computed
  get derivedCloneRepoName(): string {
    const raw = this.cloneUrlInput.trim();
    if (raw.length === 0) {
      return '';
    }
    const clean = raw.replace(/\.git$/i, '').replace(/[\\/]+$/, '');
    const parts = clean.split(/[\\/:]/);
    return parts.length > 0 ? parts[parts.length - 1] : '';
  }

  private isModelSelected(m: ModelOption): boolean {
    if (this.selectedModelId !== m.id) {
      return false;
    }
    if (this.selectedProviderId.length > 0 && m.providerId.length > 0) {
      return this.selectedProviderId === m.providerId;
    }
    return true;
  }

  private clampEffortToSelectedModel(): void {
    const choices = this.activeEffortChoices;
    if (choices.length > 0 && choices.indexOf(this.selectedEffort) < 0) {
      const defEf = this.selectedModelObj !== null
        ? normalizeReasoningEffort(this.selectedModelObj.defaultEffort)
        : null;
      if (defEf !== null && choices.indexOf(defEf) >= 0) {
        this.selectedEffort = defEf;
      } else if (choices.indexOf('high') >= 0) {
        this.selectedEffort = 'high';
      } else {
        this.selectedEffort = choices[choices.length - 1];
      }
    }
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

  private isCloneBlockingLaunch(): boolean {
    const cs = this.activeProjectClone;
    return cs !== null && cs.phase !== 'done';
  }

  private isActiveCloneRunning(): boolean {
    const cs = this.activeProjectClone;
    return cs !== null && cs.phase === 'running';
  }

  private activeCloneBannerTitle(): string {
    const cs = this.activeProjectClone;
    if (cs === null) {
      return '';
    }
    if (cs.phase === 'running') {
      return cs.percent >= 0
        ? I18n.text(`正在克隆仓库 (${cs.percent}%)…`, `Cloning repository (${cs.percent}%)…`)
        : I18n.text('正在克隆代码仓库…', 'Cloning repository…');
    }
    return cs.phase === 'cancelled'
      ? I18n.text('仓库克隆已取消', 'Clone cancelled')
      : I18n.text('仓库克隆未完成', 'Repository clone failed');
  }

  private activeCloneBannerSubtitle(): string {
    const cs = this.activeProjectClone;
    if (cs === null) {
      return '';
    }
    if (cs.phase === 'running') {
      return cs.detail.length > 0 ? cs.detail : cs.remoteUrl;
    }
    return cs.error.length > 0 ? cs.error : cs.remoteUrl;
  }

  private cancelActiveProjectClone(): void {
    const cs = this.activeProjectClone;
    if (cs !== null) {
      this.store.cancelProjectClone(cs.projectId);
    }
  }

  private retryActiveProjectClone(): void {
    const cs = this.activeProjectClone;
    if (cs !== null) {
      this.store.retryProjectClone(cs.projectId);
    }
  }

  private hostStatusLabel(): string {
    const env = this.store.activeEnvironment();
    if (env === null) {
      return I18n.text('未连接主机', 'No host');
    }
    return env.status === 'connected'
      ? env.label
      : `${env.label} · ${I18n.text('离线', 'Offline')}`;
  }

  private isHostConnected(): boolean {
    const env = this.store.activeEnvironment();
    return env !== null && env.status === 'connected';
  }

  private currentModelTitle(): string {
    const sel = this.selectedModelObj;
    if (sel !== null) {
      return sel.name || sel.shortName || sel.id;
    }
    if (this.selectedModelId.length > 0) {
      return this.store.resolveModelDisplayName(this.selectedModelId, this.selectedProviderId);
    }
    return I18n.text('选择模型', 'Select model');
  }

  private currentModelSubtitle(): string {
    const sel = this.selectedModelObj;
    const prov = sel !== null
      ? (sel.providerLabel || sel.providerId)
      : this.store.resolveProviderDisplayName(this.selectedProviderId);
    if (this.activeEffortChoices.length > 0) {
      const eff = `${I18n.text('推理', 'Effort')} ${this.effortLabel(this.selectedEffort)}`;
      return prov.length > 0 ? `${prov} · ${eff}` : eff;
    }
    return prov;
  }

  private currentWorkspaceSubtitle(): string {
    if (this.useScratch) {
      return I18n.text('主机临时目录 · 无需绑定代码仓库', 'Temporary workspace · No repo needed');
    }
    const proj = this.selectedProjectObj;
    if (proj === null) {
      return I18n.text('点击选择或新建项目', 'Tap to select or create a project');
    }
    const shortPath = this.compactPath(proj.path);
    if (this.projectIsRepo && this.selectedBaseRef.length > 0) {
      return `${shortPath} · ${this.selectedBaseRef}`;
    }
    return shortPath;
  }

  private compactPath(p: string): string {
    const sep = this.store.hostPathSeparator();
    const env = this.store.activeEnvironment();
    if (env !== null && env.homeDirectory.length > 0) {
      const home = env.homeDirectory.replace(/[\\/]+$/, '');
      if (home.length > 0) {
        const matchPrefix = sep === '\\'
          ? p.toLowerCase().startsWith(home.toLowerCase())
          : p.startsWith(home);
        if (matchPrefix) {
          const rest = p.substring(home.length);
          if (rest.length === 0) {
            return '~';
          }
          if (rest.startsWith('/') || rest.startsWith('\\')) {
            const normalizedRest = sep === '\\' ? rest.replace(/\//g, '\\') : rest;
            return `~${normalizedRest}`;
          }
        }
      }
    }
    return p;
  }

  private sheetHeaderTitle(): string {
    const view = this.store.newThreadSheetSubView;
    if (view === 'pick_project') {
      return I18n.text('选择项目', 'Select Workspace');
    }
    if (view === 'new_project') {
      return I18n.text('新建 / 添加项目', 'New / Add Project');
    }
    if (view === 'pick_model') {
      return I18n.text('选择模型与推理', 'Model & Reasoning');
    }
    if (view === 'pick_branch') {
      return I18n.text('选择基线分支', 'Base Branch');
    }
    return I18n.text('新建 Agent 会话', 'New Agent Thread');
  }

  private selectProject(projId: string): void {
    this.useScratch = false;
    this.selectedProjectId = projId;
    this.useWorktree = false;
    this.newBranchInput = '';
    this.loadBranchesForSelectedProject();
  }

  private selectScratchMode(): void {
    this.useScratch = true;
    this.useWorktree = false;
    this.projectIsRepo = false;
    this.projectBranches = [];
  }

  private loadBranchesForSelectedProject(): void {
    const proj = this.selectedProjectObj;
    if (proj === null || proj.path.length === 0) {
      this.projectIsRepo = false;
      this.projectHasRemote = false;
      this.projectBranches = [];
      this.isLoadingBranches = false;
      return;
    }
    const seq = ++this.branchRequestSeq;
    this.isLoadingBranches = true;
    this.selectedBaseRef = proj.currentBranch || proj.defaultBranch || 'main';
    this.store.fetchProjectBranches(proj.path).then((res) => {
      if (this.isDisposed || seq !== this.branchRequestSeq) {
        return;
      }
      this.isLoadingBranches = false;
      this.projectIsRepo = res.isRepo;
      this.projectHasRemote = res.hasPrimaryRemote;
      this.projectBranches = res.branches;
      this.startFromOrigin = res.hasPrimaryRemote;
      if (res.branches.length > 0) {
        let picked = res.branches[0].name;
        for (let i = 0; i < res.branches.length; i++) {
          if (res.branches[i].current) {
            picked = res.branches[i].name;
            break;
          }
          if (res.branches[i].isDefault) {
            picked = res.branches[i].name;
          }
        }
        this.selectedBaseRef = picked;
      }
    }).catch((_e: Error) => {
      if (!this.isDisposed && seq === this.branchRequestSeq) {
        this.isLoadingBranches = false;
      }
    });
  }

  private loadHostDirectories(targetPath: string): void {
    const sep = this.store.hostPathSeparator();
    const fallback = sep === '\\' ? '~\\' : '~/';
    const clean = targetPath.trim().length > 0 ? targetPath.trim() : fallback;
    const queryPath = clean.endsWith('/') || clean.endsWith('\\') ? clean : `${clean}${sep}`;
    const seq = ++this.browseRequestSeq;
    this.browseLoading = true;
    this.browseError = '';
    this.store.browseHostDirectories(queryPath).then((res) => {
      if (this.isDisposed || seq !== this.browseRequestSeq) {
        return;
      }
      this.browseLoading = false;
      this.browseParentPath = res.parentPath;
      this.browseEntries = res.entries;
      this.browseError = res.error;
      if (res.parentPath.length > 0) {
        this.existingPathInput = res.parentPath;
        if (!this.existingTitleTouched) {
          this.existingTitleInput = this.extractFolderName(res.parentPath);
        }
      }
    }).catch((err: Error) => {
      if (!this.isDisposed && seq === this.browseRequestSeq) {
        this.browseLoading = false;
        this.browseError = err.message;
      }
    });
  }

  private navigateBrowseUp(): void {
    const sep = this.store.hostPathSeparator();
    const raw = (this.browseParentPath || this.existingPathInput).trim();
    if (raw.length === 0) {
      return;
    }
    const cur = raw.replace(/[\\/]+$/, '');
    if (cur.length === 0) {
      return;
    }
    if (/^[A-Za-z]:$/.test(cur)) {
      this.loadHostDirectories(`${cur.substring(0, 2)}\\`);
      return;
    }
    const slash = Math.max(cur.lastIndexOf('/'), cur.lastIndexOf('\\'));
    if (slash < 0) {
      return;
    }
    const prefix = cur.substring(0, slash);
    if (/^[A-Za-z]:$/.test(prefix)) {
      this.loadHostDirectories(`${prefix}\\`);
      return;
    }
    const parent = slash > 0 ? prefix : (sep === '\\' ? '\\' : '/');
    this.loadHostDirectories(parent);
  }

  private extractFolderName(pathStr: string): string {
    const clean = pathStr.trim().replace(/[\\/]+$/, '');
    const slash = Math.max(clean.lastIndexOf('/'), clean.lastIndexOf('\\'));
    if (slash >= 0 && slash < clean.length - 1) {
      return clean.substring(slash + 1);
    }
    return clean;
  }

  private launchButtonLabel(): string {
    if (this.isSubmittingThread) {
      return I18n.text('正在创建会话…', 'Launching thread…');
    }
    const cs = this.activeProjectClone;
    if (cs !== null && cs.phase === 'running') {
      return cs.percent >= 0
        ? I18n.text(`正在克隆仓库 (${cs.percent}%)…`, `Cloning repo (${cs.percent}%)…`)
        : I18n.text('等待仓库克隆完成…', 'Waiting for clone…');
    }
    if (cs !== null && (cs.phase === 'failed' || cs.phase === 'cancelled')) {
      return I18n.text('请先完成或重试仓库克隆', 'Retry clone before launching');
    }
    const hasPrompt = this.promptInput.trim().length > 0;
    if (this.useScratch) {
      return hasPrompt
        ? I18n.text('创建临时沙箱并发送', 'Launch Scratch & Send')
        : I18n.text('创建临时沙箱会话', 'Start Scratch Thread');
    }
    return hasPrompt
      ? I18n.text('创建并立即开始', 'Launch & Start Agent')
      : I18n.text('创建并进入会话', 'Create Thread');
  }

  private projectSubmitLabel(): string {
    if (this.isSubmittingProject) {
      if (this.addProjectMode === 'clone') {
        return I18n.text('正在启动克隆…', 'Starting clone…');
      }
      return I18n.text('正在创建项目…', 'Creating project…');
    }
    if (this.addProjectMode === 'create') {
      return I18n.text('创建并选用该项目', 'Create & Select Project');
    }
    if (this.addProjectMode === 'existing') {
      return I18n.text('添加当前目录为项目', 'Add Folder as Project');
    }
    return I18n.text('克隆并添加项目', 'Clone & Add Project');
  }

  private submitLaunchThread(): void {
    if (this.isSubmittingThread) {
      return;
    }
    if (!this.isHostConnected()) {
      this.store.showToast(I18n.text('请先连接 T3 主机', 'Connect to a T3 host first'), true);
      return;
    }
    const cs = this.activeProjectClone;
    if (cs !== null && cs.phase === 'running') {
      this.store.showToast(
        I18n.text('代码仓库正在后台克隆，完成后即可启动会话', 'Repository is still cloning — wait a moment'),
        true
      );
      return;
    }
    if (cs !== null && (cs.phase === 'failed' || cs.phase === 'cancelled')) {
      this.store.showToast(
        I18n.text('仓库尚未克隆成功，请点击重试或切换其他项目', 'Repository clone incomplete — retry or pick another project'),
        true
      );
      return;
    }
    this.clearFocusSafely();
    this.isSubmittingThread = true;
    this.store.launchNewThread({
      projectId: this.useScratch ? '' : this.selectedProjectId,
      useScratch: this.useScratch,
      title: this.showCustomTitle ? this.titleInput : '',
      initialPrompt: this.promptInput,
      modelId: this.selectedModelId,
      providerId: this.selectedProviderId,
      effort: this.selectedEffort,
      interactionMode: this.selectedInteraction,
      runtimeMode: this.selectedRuntime,
      useWorktree: this.useWorktree && this.projectIsRepo && !this.useScratch,
      baseRef: this.selectedBaseRef,
      branchName: this.newBranchInput,
      startFromOrigin: this.startFromOrigin
    }).finally(() => {
      if (!this.isDisposed) {
        this.isSubmittingThread = false;
      }
    });
  }

  private submitAddProject(): void {
    if (this.isSubmittingProject) {
      return;
    }
    if (!this.isHostConnected()) {
      this.store.showToast(I18n.text('请先连接 T3 主机', 'Connect to a T3 host first'), true);
      return;
    }
    this.clearFocusSafely();
    this.isSubmittingProject = true;
    let task: Promise<ProjectInfo | null>;
    if (this.addProjectMode === 'create') {
      task = this.store.createNewProject(this.newProjectNameInput);
    } else if (this.addProjectMode === 'existing') {
      task = this.store.addExistingProject(
        this.existingPathInput,
        this.existingTitleInput,
        this.createDirIfMissing
      );
    } else {
      const sep = this.store.hostPathSeparator();
      const dest = this.cloneDestTouched
        ? this.cloneDestInput
        : (this.derivedCloneRepoName.length > 0
            ? `${this.store.getManagedProjectsRoot().replace(/[\\/]+$/, '')}${sep}${this.derivedCloneRepoName}`
            : '');
      const title = this.cloneTitleTouched ? this.cloneTitleInput : this.derivedCloneRepoName;
      task = this.store.cloneGitProject(this.cloneUrlInput, title, dest);
    }

    task.then((proj: ProjectInfo | null) => {
      if (this.isDisposed) {
        return;
      }
      if (proj !== null) {
        this.selectProject(proj.id);
        this.newProjectNameInput = '';
        this.cloneUrlInput = '';
        this.cloneTitleInput = '';
        this.cloneTitleTouched = false;
        this.cloneDestInput = '';
        this.cloneDestTouched = false;
        this.navigateToSubView('main', true);
      }
    }).finally(() => {
      if (!this.isDisposed) {
        this.isSubmittingProject = false;
      }
    });
  }

  @Builder
  private rowDivider() {
    Divider()
      .strokeWidth(0.5)
      .color(ThemeTokens.separatorColor(this.store.isDark))
      .margin({ left: 14, right: 14 })
  }

  @Builder
  private sectionLabel(text: string) {
    Text(text)
      .fontSize(12)
      .fontWeight(600)
      .fontColor(ThemeTokens.textSecondary(this.store.isDark))
  }

  @Builder
  private projectCloneBanner() {
    Row({ space: 10 }) {
      if (this.isActiveCloneRunning()) {
        LoadingProgress()
          .width(15)
          .height(15)
          .color(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
      } else {
        SymbolGlyph($r('sys.symbol.exclamationmark_triangle_fill'))
          .fontSize(15)
          .fontColor([ThemeTokens.warningText(this.store.isDark)])
      }

      Column({ space: 2 }) {
        Text(this.activeCloneBannerTitle())
          .fontSize(12.5)
          .fontWeight(600)
          .fontColor(
            this.isActiveCloneRunning()
              ? ThemeTokens.textPrimary(this.store.isDark)
              : ThemeTokens.warningText(this.store.isDark)
          )
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.activeCloneBannerSubtitle().length > 0) {
          Text(this.activeCloneBannerSubtitle())
            .fontSize(11.5)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            .maxLines(this.isActiveCloneRunning() ? 1 : 2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.isActiveCloneRunning()) {
        Text(I18n.text('取消', 'Cancel'))
          .fontSize(12)
          .fontWeight(600)
          .fontColor(ThemeTokens.textSecondary(this.store.isDark))
          .padding({ left: 11, right: 11, top: 6, bottom: 6 })
          .borderRadius(99)
          .backgroundColor(ThemeTokens.surfaceControlBg(this.store.isDark))
          .stateStyles({
            normal: { .opacity(1) },
            pressed: { .opacity(0.72) }
          })
          .onClick(() => {
            this.cancelActiveProjectClone();
          })
      } else {
        Text(I18n.text('重试', 'Retry'))
          .fontSize(12)
          .fontWeight(600)
          .fontColor(ThemeTokens.warningText(this.store.isDark))
          .padding({ left: 11, right: 11, top: 6, bottom: 6 })
          .borderRadius(99)
          .backgroundColor(ThemeTokens.surfaceControlBg(this.store.isDark))
          .stateStyles({
            normal: { .opacity(1) },
            pressed: { .opacity(0.72) }
          })
          .onClick(() => {
            this.retryActiveProjectClone();
          })
      }
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .borderRadius(14)
    .backgroundColor(
      this.isActiveCloneRunning()
        ? ThemeTokens.groupedCardBg(this.store.isDark)
        : ThemeTokens.warningBg(this.store.isDark)
    )
    .border({
      width: 0.6,
      color: this.isActiveCloneRunning()
        ? ThemeTokens.accentBorderColor(this.store.isDark, this.store.settings.accent)
        : ThemeTokens.warningBorder(this.store.isDark)
    })
  }

  @Builder
  private projectModeTab(mode: AddProjectMode, titleZh: string, titleEn: string) {
    Text(I18n.text(titleZh, titleEn))
      .fontSize(12.5)
      .fontWeight(this.addProjectMode === mode ? 600 : FontWeight.Medium)
      .fontColor(
        this.addProjectMode === mode
          ? ThemeTokens.textPrimary(this.store.isDark)
          : ThemeTokens.textSecondary(this.store.isDark)
      )
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .padding({ top: 7, bottom: 7 })
      .borderRadius(9)
      .backgroundColor(
        this.addProjectMode === mode
          ? ThemeTokens.cardBg(this.store.isDark)
          : Color.Transparent
      )
      .onClick(() => {
        MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
          this.addProjectMode = mode;
        });
        if (mode === 'existing' && this.browseEntries.length === 0 && !this.browseLoading) {
          const startPath = this.existingPathInput.trim().length > 0
            ? this.existingPathInput.trim()
            : this.initialBrowsePath();
          this.existingPathInput = startPath;
          this.loadHostDirectories(startPath);
        }
      })
  }

  // =========================================================================
  // VIEW 1: Main New Agent Thread Form (ZERO Horizontal Scrolling, 1-Screen)
  // =========================================================================
  @Builder
  private mainThreadView() {
    Column({ space: 10 }) {
      Scroll() {
        Column({ space: 12 }) {
          // 1. Prompt-First Task Box (top priority, ready to type immediately)
          Column({ space: 6 }) {
            if (this.showCustomTitle) {
              TextInput({
                text: this.titleInput,
                placeholder: I18n.text('自定义会话标题（留空由服务端自动生成）', 'Custom title (auto-generated if blank)')
              })
                .height(38)
                .fontSize(13.5)
                .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                .placeholderColor(ThemeTokens.placeholderColor(this.store.isDark))
                .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
                .borderRadius(12)
                .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
                .onChange((val: string) => {
                  this.titleInput = val;
                })
            }

            Column({ space: 0 }) {
              TextArea({
                text: this.promptInput,
                placeholder: I18n.text(
                  '你想让 Agent 做什么？留空则创建空白会话…',
                  'What should we work on? Leave blank for an idle thread…'
                )
              })
                .width('100%')
                .height(this.isKeyboardOpen() ? 72 : 84)
                .fontSize(14)
                .lineHeight(20)
                .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                .placeholderColor(ThemeTokens.placeholderColor(this.store.isDark))
                .backgroundColor(Color.Transparent)
                .padding({ left: 12, right: 12, top: 10, bottom: 6 })
                .onChange((val: string) => {
                  this.promptInput = val;
                })

              // Quiet bottom inline action bar inside prompt box
              Row({ space: 8 }) {
                Text(
                  this.showCustomTitle
                    ? I18n.text('收起标题', 'Hide title')
                    : I18n.text('+ 自定义标题', '+ Custom title')
                )
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                  .onClick(() => {
                    MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
                      this.showCustomTitle = !this.showCustomTitle;
                    });
                  })
                Row().layoutWeight(1)
                if (this.promptInput.length > 0) {
                  Text(I18n.text('清空', 'Clear'))
                    .fontSize(11.5)
                    .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                    .onClick(() => {
                      this.promptInput = '';
                    })
                }
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 2, bottom: 8 })
            }
            .width('100%')
            .borderRadius(16)
            .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
            .border({
              width: 0.7,
              color: this.selectedInteraction === 'plan'
                ? ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent)
                : ThemeTokens.borderSubtle(this.store.isDark)
            })
          }
          .width('100%')

          // 2. Compact Grouped Configuration Card (Vertical Picker Rows, Zero Horizontal Scroll!)
          Column({ space: 0 }) {
            // Row A: Target Project / Scratch Workspace -> taps into vertical searchable picker
            Row({ space: 10 }) {
              if (this.useScratch || this.selectedProjectObj === null) {
                Row() {
                  SymbolGlyph($r('sys.symbol.wand_and_stars'))
                    .fontSize(15)
                    .fontColor([ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent)])
                }
                .width(30)
                .height(30)
                .borderRadius(9)
                .justifyContent(FlexAlign.Center)
                .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))
              } else {
                ProjectIconBadge({
                  store: this.store,
                  projectId: this.selectedProjectObj.id,
                  projectName: this.selectedProjectObj.name,
                  status: 'idle',
                  boxSize: 30
                })
              }

              Column({ space: 2 }) {
                Text(
                  this.useScratch
                    ? I18n.text('临时沙箱', 'Scratch')
                    : (this.selectedProjectObj !== null
                        ? this.selectedProjectObj.name
                        : I18n.text('选择项目', 'Select project'))
                )
                  .fontSize(14.5)
                  .fontWeight(600)
                  .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(this.currentWorkspaceSubtitle())
                  .fontSize(11.5)
                  .fontFamily(this.useScratch ? undefined : 'monospace')
                  .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Row({ space: 3 }) {
                SymbolGlyph($r('sys.symbol.plus'))
                  .fontSize(11)
                  .fontColor([ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)])
                Text(I18n.text('新建', 'New'))
                  .fontSize(11.5)
                  .fontWeight(600)
                  .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
              }
              .padding({ left: 8, right: 9, top: 5, bottom: 5 })
              .borderRadius(99)
              .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))
              .hitTestBehavior(HitTestMode.Block)
              .onClick(() => {
                this.openNewProjectMode('create');
              })

              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(12.5)
                .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 11, bottom: 11 })
            .stateStyles({
              normal: { .opacity(1) },
              pressed: { .opacity(0.75) }
            })
            .onClick(() => {
              this.navigateToSubView('pick_project');
            })

            this.rowDivider()

            // Row B: Model & Reasoning Effort -> taps into vertical searchable picker
            Row({ space: 10 }) {
              Row() {
                Column()
                  .width(9)
                  .height(9)
                  .borderRadius(99)
                  .backgroundColor(
                    this.driverDotColor(
                      this.selectedModelObj !== null ? this.selectedModelObj.driverKind : ''
                    )
                  )
              }
              .width(30)
              .height(30)
              .borderRadius(9)
              .justifyContent(FlexAlign.Center)
              .backgroundColor(ThemeTokens.surfaceControlBg(this.store.isDark))

              Column({ space: 2 }) {
                Text(this.currentModelTitle())
                  .fontSize(14.5)
                  .fontWeight(600)
                  .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                if (this.currentModelSubtitle().length > 0) {
                  Text(this.currentModelSubtitle())
                    .fontSize(11.5)
                    .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(12.5)
                .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 11, bottom: 11 })
            .stateStyles({
              normal: { .opacity(1) },
              pressed: { .opacity(0.75) }
            })
            .onClick(() => {
              this.navigateToSubView('pick_model');
            })

            this.rowDivider()

            // Row C: Interaction Mode (Chat / Plan)
            Row({ space: 10 }) {
              Text(I18n.text('交互模式', 'Mode'))
                .fontSize(13.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(ThemeTokens.textPrimary(this.store.isDark))
              Row().layoutWeight(1)
              Row({ space: 2 }) {
                Row({ space: 4 }) {
                  SymbolGlyph($r('sys.symbol.message'))
                    .fontSize(12)
                    .fontColor([
                      this.selectedInteraction === 'default'
                        ? ThemeTokens.textPrimary(this.store.isDark)
                        : ThemeTokens.textSecondary(this.store.isDark)
                    ])
                  Text(I18n.text('对话', 'Chat'))
                    .fontSize(12)
                    .fontWeight(this.selectedInteraction === 'default' ? 600 : FontWeight.Regular)
                    .fontColor(
                      this.selectedInteraction === 'default'
                        ? ThemeTokens.textPrimary(this.store.isDark)
                        : ThemeTokens.textSecondary(this.store.isDark)
                    )
                }
                .padding({ left: 11, right: 11, top: 5, bottom: 5 })
                .borderRadius(8)
                .backgroundColor(
                  this.selectedInteraction === 'default'
                    ? (this.store.isDark ? '#2C2E33' : '#FFFFFF')
                    : Color.Transparent
                )
                .onClick(() => {
                  this.selectedInteraction = 'default';
                })

                Row({ space: 4 }) {
                  SymbolGlyph($r('sys.symbol.list_bullet'))
                    .fontSize(12)
                    .fontColor([
                      this.selectedInteraction === 'plan'
                        ? ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
                        : ThemeTokens.textSecondary(this.store.isDark)
                    ])
                  Text(I18n.text('规划', 'Plan'))
                    .fontSize(12)
                    .fontWeight(this.selectedInteraction === 'plan' ? 600 : FontWeight.Regular)
                    .fontColor(
                      this.selectedInteraction === 'plan'
                        ? ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
                        : ThemeTokens.textSecondary(this.store.isDark)
                    )
                }
                .padding({ left: 11, right: 11, top: 5, bottom: 5 })
                .borderRadius(8)
                .backgroundColor(
                  this.selectedInteraction === 'plan'
                    ? ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent)
                    : Color.Transparent
                )
                .onClick(() => {
                  this.selectedInteraction = 'plan';
                })
              }
              .padding(3)
              .borderRadius(10)
              .backgroundColor(ThemeTokens.surfaceControlBg(this.store.isDark))
            }
            .width('100%')
            .padding({ left: 14, right: 12, top: 9, bottom: 9 })

            // Row D: Git Workspace Strategy (ONLY shown for Git repos — zero clutter for Scratch/non-Git)
            if (!this.useScratch && this.projectIsRepo) {
              this.rowDivider()
              Column({ space: 8 }) {
                Row({ space: 10 }) {
                  Text(I18n.text('代码工作区', 'Workspace'))
                    .fontSize(13.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                  Row().layoutWeight(1)
                  Row({ space: 2 }) {
                    Text(I18n.text('主目录', 'Local'))
                      .fontSize(12)
                      .fontWeight(!this.useWorktree ? 600 : FontWeight.Regular)
                      .fontColor(
                        !this.useWorktree
                          ? ThemeTokens.textPrimary(this.store.isDark)
                          : ThemeTokens.textSecondary(this.store.isDark)
                      )
                      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                      .borderRadius(8)
                      .backgroundColor(
                        !this.useWorktree
                          ? (this.store.isDark ? '#2C2E33' : '#FFFFFF')
                          : Color.Transparent
                      )
                      .onClick(() => {
                        MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
                          this.useWorktree = false;
                        });
                      })
                    Text(I18n.text('独立 Worktree', 'Worktree'))
                      .fontSize(12)
                      .fontWeight(this.useWorktree ? 600 : FontWeight.Regular)
                      .fontColor(
                        this.useWorktree
                          ? ThemeTokens.textPrimary(this.store.isDark)
                          : ThemeTokens.textSecondary(this.store.isDark)
                      )
                      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                      .borderRadius(8)
                      .backgroundColor(
                        this.useWorktree
                          ? (this.store.isDark ? '#2C2E33' : '#FFFFFF')
                          : Color.Transparent
                      )
                      .onClick(() => {
                        MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
                          this.useWorktree = true;
                        });
                      })
                  }
                  .padding(3)
                  .borderRadius(10)
                  .backgroundColor(ThemeTokens.surfaceControlBg(this.store.isDark))
                }
                .width('100%')

                if (this.useWorktree) {
                  Column({ space: 8 }) {
                    // Tap to open vertical searchable branch picker (no horizontal scroll!)
                    Row({ space: 8 }) {
                      Text(I18n.text('基线分支', 'Base ref'))
                        .fontSize(12.5)
                        .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                      Row().layoutWeight(1)
                      if (this.isLoadingBranches) {
                        LoadingProgress()
                          .width(14)
                          .height(14)
                          .color(ThemeTokens.textTertiary(this.store.isDark))
                      } else {
                        Text(this.selectedBaseRef || 'main')
                          .fontSize(12.5)
                          .fontFamily('monospace')
                          .fontWeight(600)
                          .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .constraintSize({ maxWidth: 180 })
                      }
                      SymbolGlyph($r('sys.symbol.chevron_right'))
                        .fontSize(12)
                        .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
                    }
                    .width('100%')
                    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                    .borderRadius(10)
                    .backgroundColor(ThemeTokens.surfaceControlBg(this.store.isDark))
                    .onClick(() => {
                      if (this.projectBranches.length > 0) {
                        this.navigateToSubView('pick_branch');
                      }
                    })

                    TextInput({
                      text: this.newBranchInput,
                      placeholder: I18n.text('新分支名（选填，留空自动生成）', 'New branch name (optional)')
                    })
                      .height(36)
                      .fontSize(12.5)
                      .fontFamily('monospace')
                      .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                      .placeholderColor(ThemeTokens.placeholderColor(this.store.isDark))
                      .backgroundColor(ThemeTokens.surfaceControlBg(this.store.isDark))
                      .borderRadius(10)
                      .onChange((val: string) => {
                        this.newBranchInput = val;
                      })

                    if (this.projectHasRemote) {
                      Row({ space: 8 }) {
                        Text(I18n.text('从远端最新分支切出 (origin)', 'Start from latest remote ref'))
                          .fontSize(12)
                          .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                          .layoutWeight(1)
                        Toggle({ type: ToggleType.Switch, isOn: this.startFromOrigin })
                          .selectedColor(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
                          .onChange((on: boolean) => {
                            this.startFromOrigin = on;
                          })
                      }
                      .width('100%')
                    }
                  }
                  .width('100%')
                }
              }
              .width('100%')
              .padding({ left: 14, right: 12, top: 9, bottom: 10 })
            }
          }
          .width('100%')
          .borderRadius(16)
          .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
          .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })

          if (this.activeProjectClone !== null && this.activeProjectClone.phase !== 'done') {
            this.projectCloneBanner()
          }

          // 3. Official T3 Code 4-tier Permissions Card (Supervised / Auto-accept edits / Auto / Full access)
          RuntimeModePicker({
            selected: this.selectedRuntime,
            isDark: this.store.isDark,
            reduceMotion: this.store.settings.reduceMotion,
            compact: false,
            onSelect: (mode: RuntimeMode) => {
              this.selectedRuntime = mode;
            }
          })
        }
        .width('100%')
        .padding({ bottom: 4 })
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)

      // Bottom Fixed Primary Launch CTA
      Row({ space: 8 }) {
        if (this.isSubmittingThread) {
          LoadingProgress()
            .width(16)
            .height(16)
            .color('#FFFFFF')
        }
        Text(this.launchButtonLabel())
          .fontSize(14.5)
          .fontWeight(600)
          .fontColor('#FFFFFF')
      }
      .width('100%')
      .height(46)
      .justifyContent(FlexAlign.Center)
      .borderRadius(14)
      .backgroundColor(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
      .opacity(this.isSubmittingThread || !this.isHostConnected() || this.isCloneBlockingLaunch() ? 0.6 : 1)
      .onClick(() => {
        this.submitLaunchThread();
      })
    }
    .width('100%')
    .layoutWeight(1)
  }

  // =========================================================================
  // VIEW 2: Searchable Vertical Project Picker (Zero Horizontal Scrolling)
  // =========================================================================
  @Builder
  private projectPickerSubView() {
    Column({ space: 10 }) {
      // Search input
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.magnifyingglass'))
          .fontSize(14)
          .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
        TextInput({
          text: this.projectSearchText,
          placeholder: I18n.text('搜索项目名称或路径…', 'Search projects or paths…')
        })
          .layoutWeight(1)
          .height(36)
          .fontSize(13.5)
          .fontColor(ThemeTokens.textPrimary(this.store.isDark))
          .placeholderColor(ThemeTokens.placeholderColor(this.store.isDark))
          .backgroundColor(Color.Transparent)
          .padding(0)
          .onChange((val: string) => {
            this.projectSearchText = val;
          })
        if (this.projectSearchText.length > 0) {
          SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
            .fontSize(15)
            .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
            .onClick(() => {
              this.projectSearchText = '';
            })
        }
      }
      .width('100%')
      .padding({ left: 11, right: 10, top: 2, bottom: 2 })
      .borderRadius(12)
      .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
      .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })

      // 3-Button Quick Add Project Strip (equal-width Row, zero horizontal scroll)
      Row({ space: 6 }) {
        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.plus'))
            .fontSize(12)
            .fontColor([ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)])
          Text(I18n.text('新建空白', 'New blank'))
            .fontSize(12)
            .fontWeight(600)
            .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
        }
        .layoutWeight(1)
        .height(36)
        .justifyContent(FlexAlign.Center)
        .borderRadius(11)
        .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))
        .onClick(() => this.openNewProjectMode('create'))

        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.folder'))
            .fontSize(12)
            .fontColor([ThemeTokens.textPrimary(this.store.isDark)])
          Text(I18n.text('已有目录', 'Open dir'))
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
        }
        .layoutWeight(1)
        .height(36)
        .justifyContent(FlexAlign.Center)
        .borderRadius(11)
        .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
        .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
        .onClick(() => this.openNewProjectMode('existing'))

        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.link'))
            .fontSize(12)
            .fontColor([ThemeTokens.textPrimary(this.store.isDark)])
          Text(I18n.text('克隆仓库', 'Clone'))
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
        }
        .layoutWeight(1)
        .height(36)
        .justifyContent(FlexAlign.Center)
        .borderRadius(11)
        .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
        .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
        .onClick(() => this.openNewProjectMode('clone'))
      }
      .width('100%')

      // Virtualized Vertical List: Scratch + All Matching Projects
      List({ space: 6 }) {
        if (this.projectSearchText.trim().length === 0) {
          ListItem() {
            Row({ space: 10 }) {
              Row() {
                SymbolGlyph($r('sys.symbol.wand_and_stars'))
                  .fontSize(15)
                  .fontColor([ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent)])
              }
              .width(32)
              .height(32)
              .borderRadius(9)
              .justifyContent(FlexAlign.Center)
              .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))

              Column({ space: 2 }) {
                Text(I18n.text('临时沙箱', 'Scratch'))
                  .fontSize(14)
                  .fontWeight(600)
                  .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                Text(I18n.text('在独立临时目录启动，无需绑定代码仓库', 'Quick temporary workspace without binding a repository'))
                  .fontSize(11.5)
                  .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              if (this.useScratch) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(15)
                  .fontColor([ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent)])
              }
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .borderRadius(14)
            .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
            .border({
              width: this.useScratch ? 1 : 0.6,
              color: this.useScratch
                ? ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent)
                : ThemeTokens.borderSubtle(this.store.isDark)
            })
            .onClick(() => {
              this.selectScratchMode();
              this.navigateToSubView('main', true);
            })
          }
        }

        ForEach(this.filteredProjects, (proj: ProjectInfo) => {
          ListItem() {
            Row({ space: 10 }) {
              ProjectIconBadge({
                store: this.store,
                projectId: proj.id,
                projectName: proj.name,
                status: 'idle',
                boxSize: 32
              })

              Column({ space: 2 }) {
                Text(proj.name)
                  .fontSize(14)
                  .fontWeight(600)
                  .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(this.compactPath(proj.path))
                  .fontSize(11.5)
                  .fontFamily('monospace')
                  .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              if (!this.useScratch && this.selectedProjectId === proj.id) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(15)
                  .fontColor([ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent)])
              }
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .borderRadius(14)
            .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
            .border({
              width: !this.useScratch && this.selectedProjectId === proj.id ? 1 : 0.6,
              color: !this.useScratch && this.selectedProjectId === proj.id
                ? ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent)
                : ThemeTokens.borderSubtle(this.store.isDark)
            })
            .onClick(() => {
              this.selectProject(proj.id);
              this.navigateToSubView('main', true);
            })
          }
        }, (proj: ProjectInfo) => `${proj.id}_${!this.useScratch && this.selectedProjectId === proj.id ? 1 : 0}`)
      }
      .width('100%')
      .layoutWeight(1)
      .cachedCount(8)
      .scrollBar(BarState.Auto)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .layoutWeight(1)
  }

  // =========================================================================
  // VIEW 3: Create / Add Existing / Clone Project Subview
  // =========================================================================
  @Builder
  private addProjectSubView() {
    Column({ space: 12 }) {
      Row({ space: 3 }) {
        this.projectModeTab('create', '新建空白', 'New blank')
        this.projectModeTab('existing', '已有目录', 'Existing dir')
        this.projectModeTab('clone', '克隆仓库', 'Clone repo')
      }
      .width('100%')
      .padding(3)
      .borderRadius(12)
      .backgroundColor(ThemeTokens.surfaceControlBg(this.store.isDark))

      Scroll() {
        Column({ space: 12 }) {
          if (this.addProjectMode === 'create') {
            Column({ space: 6 }) {
              this.sectionLabel(I18n.text('项目名称', 'Project name'))
              TextInput({
                text: this.newProjectNameInput,
                placeholder: I18n.text('例如：my-next-app 或 ai-assistant', 'e.g. my-next-app or ai-assistant')
              })
                .height(44)
                .fontSize(14)
                .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                .placeholderColor(ThemeTokens.placeholderColor(this.store.isDark))
                .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
                .borderRadius(12)
                .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
                .onChange((val: string) => {
                  this.newProjectNameInput = val;
                })
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')

            Row({ space: 10 }) {
              Row() {
                SymbolGlyph($r('sys.symbol.folder_fill'))
                  .fontSize(18)
                  .fontColor([ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent)])
              }
              .width(36)
              .height(36)
              .borderRadius(10)
              .justifyContent(FlexAlign.Center)
              .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))

              Column({ space: 3 }) {
                Text(
                  this.newProjectNameInput.trim().length > 0
                    ? this.newProjectNameInput.trim()
                    : I18n.text('新建托管项目', 'New managed project')
                )
                  .fontSize(13.5)
                  .fontWeight(600)
                  .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(
                  I18n.text(
                    `将创建于 ${this.newProjectPathPreview}`,
                    `Creates ${this.newProjectPathPreview}`
                  )
                )
                  .fontSize(11.5)
                  .fontFamily('monospace')
                  .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(I18n.text('自动初始化 Git 仓库、README、项目图标与首个提交', 'Auto-initializes Git repo, README, icon & first commit'))
                  .fontSize(11.5)
                  .fontColor(ThemeTokens.textTertiary(this.store.isDark))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
            }
            .width('100%')
            .padding(12)
            .borderRadius(14)
            .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
            .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
          } else if (this.addProjectMode === 'existing') {
            Column({ space: 6 }) {
              this.sectionLabel(I18n.text('主机目录路径', 'Host directory path'))
              Row({ space: 8 }) {
                TextInput({
                  text: this.existingPathInput,
                  placeholder: this.store.hostPathSeparator() === '\\'
                    ? 'C:\\Users\\name\\projects\\my-repo'
                    : I18n.text('/Users/name/projects/my-repo', '/path/to/your/project')
                })
                  .layoutWeight(1)
                  .height(40)
                  .fontSize(13)
                  .fontFamily('monospace')
                  .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                  .placeholderColor(ThemeTokens.placeholderColor(this.store.isDark))
                  .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
                  .borderRadius(11)
                  .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
                  .onChange((val: string) => {
                    this.existingPathInput = val;
                    if (!this.existingTitleTouched) {
                      this.existingTitleInput = this.extractFolderName(val);
                    }
                  })

                Text(I18n.text('浏览', 'Open'))
                  .fontSize(12.5)
                  .fontWeight(600)
                  .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
                  .padding({ left: 12, right: 12, top: 10, bottom: 10 })
                  .borderRadius(11)
                  .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))
                  .onClick(() => {
                    this.loadHostDirectories(this.existingPathInput);
                  })
              }
              .width('100%')

              // 3 Equal-width quick-jump buttons (zero horizontal scroll)
              Row({ space: 6 }) {
                Text(I18n.text('↑ 上一级', '↑ Up'))
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                  .textAlign(TextAlign.Center)
                  .layoutWeight(1)
                  .padding({ top: 6, bottom: 6 })
                  .borderRadius(8)
                  .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
                  .onClick(() => this.navigateBrowseUp())
                Text(I18n.text('~ 主目录', '~ Home'))
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                  .textAlign(TextAlign.Center)
                  .layoutWeight(1)
                  .padding({ top: 6, bottom: 6 })
                  .borderRadius(8)
                  .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
                  .onClick(() => this.loadHostDirectories(this.initialBrowsePath()))
                Text(I18n.text('T3 项目目录', 'T3 Projects'))
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                  .textAlign(TextAlign.Center)
                  .layoutWeight(1)
                  .padding({ top: 6, bottom: 6 })
                  .borderRadius(8)
                  .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
                  .onClick(() => this.loadHostDirectories(this.store.getManagedProjectsRoot()))
              }
              .width('100%')
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')

            Column({ space: 0 }) {
              if (this.browseLoading) {
                Row({ space: 8 }) {
                  LoadingProgress()
                    .width(16)
                    .height(16)
                    .color(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
                  Text(I18n.text('正在读取主机目录…', 'Browsing host directories…'))
                    .fontSize(12.5)
                    .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                }
                .width('100%')
                .height(84)
                .justifyContent(FlexAlign.Center)
              } else if (this.browseError.length > 0) {
                Column({ space: 6 }) {
                  Text(this.browseError)
                    .fontSize(12)
                    .fontColor(ThemeTokens.warningText(this.store.isDark))
                    .textAlign(TextAlign.Center)
                  Text(I18n.text('若目录尚未创建，可勾选下方「自动创建目录」直接添加', 'Enable "Create folder if missing" below to add a new path'))
                    .fontSize(11.5)
                    .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                    .textAlign(TextAlign.Center)
                }
                .width('100%')
                .padding(14)
              } else if (this.browseEntries.length === 0) {
                Text(I18n.text('当前目录下没有子文件夹，可直接添加此目录', 'No subfolders here — tap below to add this folder'))
                  .fontSize(12)
                  .fontColor(ThemeTokens.textTertiary(this.store.isDark))
                  .width('100%')
                  .textAlign(TextAlign.Center)
                  .padding(16)
              } else {
                List({ space: 0 }) {
                  ForEach(this.browseEntries, (entry: HostBrowseDirEntry, idx: number) => {
                    ListItem() {
                      Column({ space: 0 }) {
                        if (idx > 0) {
                          Divider()
                            .strokeWidth(0.5)
                            .color(ThemeTokens.separatorColor(this.store.isDark))
                            .margin({ left: 38 })
                        }
                        Row({ space: 10 }) {
                          SymbolGlyph($r('sys.symbol.folder_fill'))
                            .fontSize(16)
                            .fontColor([ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent)])
                          Text(entry.name)
                            .fontSize(13.5)
                            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .layoutWeight(1)
                          SymbolGlyph($r('sys.symbol.chevron_right'))
                            .fontSize(12)
                            .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
                        }
                        .width('100%')
                        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
                        .onClick(() => {
                          this.loadHostDirectories(entry.fullPath);
                        })
                      }
                    }
                  }, (entry: HostBrowseDirEntry) => entry.fullPath)
                }
                .width('100%')
                .constraintSize({ maxHeight: 168 })
                .scrollBar(BarState.Auto)
                .nestedScroll({
                  scrollForward: NestedScrollMode.SELF_FIRST,
                  scrollBackward: NestedScrollMode.SELF_FIRST
                })
              }
            }
            .width('100%')
            .borderRadius(14)
            .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
            .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })

            TextInput({
              text: this.existingTitleInput,
              placeholder: I18n.text('项目显示名（自动取目录名）', 'Project title (auto from folder)')
            })
              .width('100%')
              .height(40)
              .fontSize(13)
              .fontColor(ThemeTokens.textPrimary(this.store.isDark))
              .placeholderColor(ThemeTokens.placeholderColor(this.store.isDark))
              .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
              .borderRadius(11)
              .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
              .onChange((val: string) => {
                this.existingTitleInput = val;
                this.existingTitleTouched = val.trim().length > 0;
              })

            Row({ space: 10 }) {
              Column({ space: 2 }) {
                Text(I18n.text('目录不存在时自动创建', 'Create folder if missing'))
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                Text(I18n.text('支持手动输入全新绝对路径并在主机自动建目录', 'Allow typing a brand-new path to create on host'))
                  .fontSize(11.5)
                  .fontColor(ThemeTokens.textTertiary(this.store.isDark))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.createDirIfMissing })
                .selectedColor(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
                .onChange((on: boolean) => {
                  this.createDirIfMissing = on;
                })
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .borderRadius(12)
            .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
          } else {
            Column({ space: 6 }) {
              this.sectionLabel(I18n.text('Git 仓库地址（支持 owner/repo 简写）', 'Git repository URL or owner/repo'))
              TextInput({
                text: this.cloneUrlInput,
                placeholder: 'https://github.com/org/repo.git  或  org/repo'
              })
                .height(44)
                .fontSize(13.5)
                .fontFamily('monospace')
                .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                .placeholderColor(ThemeTokens.placeholderColor(this.store.isDark))
                .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
                .borderRadius(12)
                .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
                .onChange((val: string) => {
                  this.cloneUrlInput = val;
                  if (!this.cloneTitleTouched) {
                    this.cloneTitleInput = this.derivedCloneRepoName;
                  }
                  if (!this.cloneDestTouched) {
                    const base = this.derivedCloneRepoName;
                    const sep = this.store.hostPathSeparator();
                    this.cloneDestInput = base.length > 0
                      ? `${this.store.getManagedProjectsRoot().replace(/[\\/]+$/, '')}${sep}${base}`
                      : '';
                  }
                })
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')

            Column({ space: 6 }) {
              this.sectionLabel(I18n.text('项目名称', 'Project title'))
              TextInput({
                text: this.cloneTitleInput,
                placeholder: I18n.text('自动从仓库地址提取', 'Auto-derived from repository URL')
              })
                .height(40)
                .fontSize(13.5)
                .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                .placeholderColor(ThemeTokens.placeholderColor(this.store.isDark))
                .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
                .borderRadius(11)
                .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
                .onChange((val: string) => {
                  this.cloneTitleInput = val;
                  this.cloneTitleTouched = val.trim().length > 0;
                })
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')

            Column({ space: 6 }) {
              this.sectionLabel(I18n.text('主机保存路径', 'Destination path on host'))
              TextInput({
                text: this.cloneDestInput,
                placeholder: `${this.store.getManagedProjectsRoot().replace(/[\\/]+$/, '')}${this.store.hostPathSeparator()}repo`
              })
                .height(40)
                .fontSize(12.5)
                .fontFamily('monospace')
                .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                .placeholderColor(ThemeTokens.placeholderColor(this.store.isDark))
                .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
                .borderRadius(11)
                .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
                .onChange((val: string) => {
                  this.cloneDestInput = val;
                  this.cloneDestTouched = val.trim().length > 0;
                })
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
          }
        }
        .width('100%')
        .padding({ bottom: 4 })
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)

      Row({ space: 8 }) {
        if (this.isSubmittingProject) {
          LoadingProgress()
            .width(16)
            .height(16)
            .color('#FFFFFF')
        }
        Text(this.projectSubmitLabel())
          .fontSize(14.5)
          .fontWeight(600)
          .fontColor('#FFFFFF')
      }
      .width('100%')
      .height(46)
      .justifyContent(FlexAlign.Center)
      .borderRadius(14)
      .backgroundColor(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
      .opacity(this.isSubmittingProject || !this.isHostConnected() ? 0.6 : 1)
      .onClick(() => {
        this.submitAddProject();
      })
    }
    .width('100%')
    .layoutWeight(1)
  }

  // =========================================================================
  // VIEW 4: Searchable Vertical Model & Effort Picker (Zero Horizontal Scroll)
  // =========================================================================
  @Builder
  private modelPickerSubView() {
    Column({ space: 10 }) {
      // Search + Legacy toggle
      Row({ space: 8 }) {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(14)
            .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
          TextInput({
            text: this.modelSearchText,
            placeholder: I18n.text('搜索模型名或提供方…', 'Search models or providers…')
          })
            .layoutWeight(1)
            .height(36)
            .fontSize(13.5)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
            .placeholderColor(ThemeTokens.placeholderColor(this.store.isDark))
            .backgroundColor(Color.Transparent)
            .padding(0)
            .onChange((val: string) => {
              this.modelSearchText = val;
            })
          if (this.modelSearchText.length > 0) {
            SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
              .fontSize(15)
              .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
              .onClick(() => {
                this.modelSearchText = '';
              })
          }
        }
        .layoutWeight(1)
        .padding({ left: 11, right: 10, top: 2, bottom: 2 })
        .borderRadius(12)
        .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
        .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })

        if (this.hasLegacyModels) {
          Text(this.showLegacyModels ? I18n.text('隐藏旧版', 'Hide old') : I18n.text('旧版', 'Legacy'))
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(
              this.showLegacyModels
                ? ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
                : ThemeTokens.textSecondary(this.store.isDark)
            )
            .padding({ left: 10, right: 10, top: 10, bottom: 10 })
            .borderRadius(11)
            .backgroundColor(
              this.showLegacyModels
                ? ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent)
                : ThemeTokens.groupedCardBg(this.store.isDark)
            )
            .onClick(() => {
              this.showLegacyModels = !this.showLegacyModels;
            })
        }
      }
      .width('100%')

      // Wrapping Provider Filter Chips (FlexWrap.Wrap — ZERO horizontal scrolling!)
      if (this.providerTabs.length > 2) {
        Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
          ForEach(this.providerTabs, (tab: NewThreadProviderTab) => {
            Row({ space: 5 }) {
              if (tab.id.length > 0) {
                Column()
                  .width(6)
                  .height(6)
                  .borderRadius(99)
                  .backgroundColor(this.driverDotColor(tab.driverKind))
              }
              Text(`${tab.label} ${tab.count}`)
                .fontSize(11.5)
                .fontWeight(this.selectedProviderFilter === tab.id ? 600 : FontWeight.Medium)
                .fontColor(
                  this.selectedProviderFilter === tab.id
                    ? ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
                    : ThemeTokens.textSecondary(this.store.isDark)
                )
            }
            .padding({ left: 9, right: 9, top: 5, bottom: 5 })
            .margin({ right: 6, bottom: 6 })
            .borderRadius(8)
            .backgroundColor(
              this.selectedProviderFilter === tab.id
                ? ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent)
                : ThemeTokens.surfaceControlBg(this.store.isDark)
            )
            .onClick(() => {
              this.selectedProviderFilter = tab.id;
            })
          }, (tab: NewThreadProviderTab) => `${tab.id}_${tab.count}_${this.selectedProviderFilter === tab.id ? 1 : 0}`)
        }
        .width('100%')
      }

      // Dynamic Reasoning Effort Segmented Control
      if (this.activeEffortChoices.length > 0) {
        Row({ space: 8 }) {
          Text(I18n.text('推理强度', 'Effort'))
            .fontSize(12.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
          Row({ space: 2 }) {
            ForEach(this.activeEffortChoices, (ef: ReasoningEffort) => {
              Text(this.effortLabel(ef))
                .fontSize(this.activeEffortChoices.length > 5 ? 11 : 12)
                .fontWeight(this.selectedEffort === ef ? 600 : FontWeight.Regular)
                .fontColor(
                  this.selectedEffort === ef
                    ? ThemeTokens.textPrimary(this.store.isDark)
                    : ThemeTokens.textSecondary(this.store.isDark)
                )
                .textAlign(TextAlign.Center)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
                .padding({ top: 6, bottom: 6, left: 2, right: 2 })
                .borderRadius(8)
                .backgroundColor(
                  this.selectedEffort === ef
                    ? (this.store.isDark ? '#2C2E33' : '#FFFFFF')
                    : Color.Transparent
                )
                .onClick(() => {
                  this.selectedEffort = ef;
                })
            }, (ef: ReasoningEffort) => `${ef}_${this.selectedEffort === ef ? 1 : 0}`)
          }
          .layoutWeight(1)
          .padding(3)
          .borderRadius(10)
          .backgroundColor(ThemeTokens.surfaceControlBg(this.store.isDark))
        }
        .width('100%')
      }

      // Virtualized Vertical Model List
      List({ space: 6 }) {
        ForEach(this.filteredModels, (m: ModelOption) => {
          ListItem() {
            Row({ space: 10 }) {
              Column()
                .width(8)
                .height(8)
                .borderRadius(99)
                .backgroundColor(this.driverDotColor(m.driverKind))

              Column({ space: 2 }) {
                Row({ space: 6 }) {
                  Text(m.name || m.shortName)
                    .fontSize(14)
                    .fontWeight(600)
                    .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  if (m.isDefault) {
                    Text(I18n.text('推荐', 'Default'))
                      .fontSize(10)
                      .fontWeight(600)
                      .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
                      .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                      .borderRadius(4)
                      .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))
                  }
                }
                Text(m.providerLabel || m.providerId)
                  .fontSize(11.5)
                  .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              if (this.isModelSelected(m)) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(15)
                  .fontColor([ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent)])
              }
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .borderRadius(13)
            .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
            .border({
              width: this.isModelSelected(m) ? 1 : 0.6,
              color: this.isModelSelected(m)
                ? ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent)
                : ThemeTokens.borderSubtle(this.store.isDark)
            })
            .onClick(() => {
              this.selectedModelId = m.id;
              this.selectedProviderId = m.providerId;
              this.clampEffortToSelectedModel();
              this.navigateToSubView('main', true);
            })
          }
        }, (m: ModelOption) => `${m.providerId}_${m.id}_${this.isModelSelected(m) ? 1 : 0}`)
      }
      .width('100%')
      .layoutWeight(1)
      .cachedCount(8)
      .scrollBar(BarState.Auto)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .layoutWeight(1)
  }

  // =========================================================================
  // VIEW 5: Searchable Vertical Base Branch Picker (Zero Horizontal Scroll)
  // =========================================================================
  @Builder
  private branchPickerSubView() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.magnifyingglass'))
          .fontSize(14)
          .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
        TextInput({
          text: this.branchSearchText,
          placeholder: I18n.text('搜索本地分支名…', 'Filter local branches…')
        })
          .layoutWeight(1)
          .height(36)
          .fontSize(13.5)
          .fontFamily('monospace')
          .fontColor(ThemeTokens.textPrimary(this.store.isDark))
          .placeholderColor(ThemeTokens.placeholderColor(this.store.isDark))
          .backgroundColor(Color.Transparent)
          .padding(0)
          .onChange((val: string) => {
            this.branchSearchText = val;
          })
        if (this.branchSearchText.length > 0) {
          SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
            .fontSize(15)
            .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
            .onClick(() => {
              this.branchSearchText = '';
            })
        }
      }
      .width('100%')
      .padding({ left: 11, right: 10, top: 2, bottom: 2 })
      .borderRadius(12)
      .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
      .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })

      List({ space: 6 }) {
        ForEach(this.filteredBranches, (br: ProjectBranchRef) => {
          ListItem() {
            Row({ space: 8 }) {
              Text(br.name)
                .fontSize(13.5)
                .fontFamily('monospace')
                .fontWeight(this.selectedBaseRef === br.name ? 600 : FontWeight.Medium)
                .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)

              if (br.current) {
                Text(I18n.text('当前', 'HEAD'))
                  .fontSize(10.5)
                  .fontWeight(600)
                  .fontColor(ThemeTokens.successText(this.store.isDark))
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .borderRadius(6)
                  .backgroundColor(ThemeTokens.successBg(this.store.isDark))
              } else if (br.isDefault) {
                Text(I18n.text('默认', 'Default'))
                  .fontSize(10.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .borderRadius(6)
                  .backgroundColor(ThemeTokens.surfaceControlBg(this.store.isDark))
              }

              if (this.selectedBaseRef === br.name) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(15)
                  .fontColor([ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent)])
              }
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 11, bottom: 11 })
            .borderRadius(12)
            .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
            .border({
              width: this.selectedBaseRef === br.name ? 1 : 0.6,
              color: this.selectedBaseRef === br.name
                ? ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent)
                : ThemeTokens.borderSubtle(this.store.isDark)
            })
            .onClick(() => {
              this.selectedBaseRef = br.name;
              this.navigateToSubView('main', true);
            })
          }
        }, (br: ProjectBranchRef) => `${br.name}_${this.selectedBaseRef === br.name ? 1 : 0}`)
      }
      .width('100%')
      .layoutWeight(1)
      .cachedCount(10)
      .scrollBar(BarState.Auto)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .layoutWeight(1)
  }

  build() {
    Column({ space: 10 }) {
      if (!this.isWideLayout()) {
        Row() {
          Column()
            .width(36)
            .height(4)
            .borderRadius(99)
            .backgroundColor(ThemeTokens.borderColor(this.store.isDark))
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ top: 2, bottom: 2 })
      }

      // Unified Header with Back Chevron for any Sub-View
      Row({ space: 8 }) {
        if (this.store.canNavigateBackInNewThreadSheet()) {
          Row() {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(16)
              .fontColor([ThemeTokens.textPrimary(this.store.isDark)])
          }
          .width(32)
          .height(32)
          .justifyContent(FlexAlign.Center)
          .borderRadius(99)
          .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
          .onClick(() => {
            this.clearFocusSafely();
            MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
              this.store.handleNewThreadSheetBack();
            });
          })
        }

        Column({ space: 2 }) {
          Text(this.sheetHeaderTitle())
            .fontSize(17.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
          Row({ space: 5 }) {
            Column()
              .width(6)
              .height(6)
              .borderRadius(99)
              .backgroundColor(
                this.isHostConnected()
                  ? ThemeTokens.successText(this.store.isDark)
                  : ThemeTokens.warningText(this.store.isDark)
              )
            Text(this.hostStatusLabel())
              .fontSize(11.5)
              .fontColor(ThemeTokens.textSecondary(this.store.isDark))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Row() {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(14.5)
            .fontColor([ThemeTokens.textPrimary(this.store.isDark)])
        }
        .width(32)
        .height(32)
        .justifyContent(FlexAlign.Center)
        .borderRadius(99)
        .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
        .onClick(() => {
          this.closeSheet();
        })
      }
      .width('100%')

      if (this.store.newThreadSheetSubView === 'pick_project') {
        this.projectPickerSubView()
      } else if (this.store.newThreadSheetSubView === 'new_project') {
        this.addProjectSubView()
      } else if (this.store.newThreadSheetSubView === 'pick_model') {
        this.modelPickerSubView()
      } else if (this.store.newThreadSheetSubView === 'pick_branch') {
        this.branchPickerSubView()
      } else {
        this.mainThreadView()
      }
    }
    .width('100%')
    .height(this.isKeyboardOpen() ? '96%' : (this.isWideLayout() ? '84%' : '86%'))
    .constraintSize({
      maxWidth: this.isWideLayout() ? 580 : '100%',
      maxHeight: this.isWideLayout()
        ? '88%'
        : `calc(100% - ${Math.round(this.insets.statusBarVp + 8)}vp)`
    })
    .padding({
      left: 16,
      right: 16,
      top: this.isWideLayout() ? 18 : 10,
      bottom: this.isKeyboardOpen()
        ? 8
        : (this.isWideLayout() ? 16 : Math.max(16, this.insets.navBarVp + 8))
    })
    .borderRadius(
      this.isWideLayout()
        ? 24
        : { topLeft: 26, topRight: 26, bottomLeft: 0, bottomRight: 0 }
    )
    .backgroundEffect(ThemeTokens.glassSheet(this.store.isDark))
    .border({ width: 0.7, color: ThemeTokens.borderColor(this.store.isDark) })
  }
}
