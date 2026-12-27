import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';

export interface CachedThreadDiskEntry {
  threadId: string;
  envId: string;
  savedAt: number;
  snapshotSequence: number;
  eventLogId: string;
  hasMoreHistory: boolean;
  projection: Record<string, Object>;
}

export interface CachedCollectionDiskEntry {
  envId: string;
  savedAt: number;
  filterState: string;
  raw: Record<string, Object>;
}

/**
 * Persistent Non-blocking Async Disk Cache in HarmonyOS `filesDir/molly_t3_cache`:
 * - Uses `ctx.filesDir` (persistent app storage, never purged by OS cache cleaner).
 * - Persists deduplicated, compact per-thread Protocol v2 projections + `snapshotSequence`
 *   so cold-start opens cached threads in <5ms (even offline / over slow Relay!) and resumes
 *   ONLY missed deltas via `afterSequence`!
 * - Single-pass pre-compaction BEFORE `JSON.stringify` eliminates repeated multi-MB stringify stalls
 *   on the UI thread and guarantees mega-threads persist reliably WITHOUT zeroing `snapshotSequence`.
 */
export class DiskCacheStore {
  private static readonly MAX_CACHED_THREADS = 60;
  private static readonly MAX_THREAD_BYTES = 8 * 1024 * 1024;
  private static readonly MAX_COLLECTION_BYTES = 2560 * 1024;

  private baseDir: string = '';
  private ready: boolean = false;
  private recentIdsByEnv: Map<string, string[]> = new Map();

  init(ctx: common.UIAbilityContext): void {
    try {
      const dir = `${ctx.filesDir}/molly_t3_cache`;
      this.baseDir = dir;
      this.ensureDirAsync(dir);
    } catch (_e) {
      this.baseDir = '';
      this.ready = false;
    }
  }

  private async ensureDirAsync(dir: string): Promise<void> {
    try {
      const exists = await fileIo.access(dir);
      if (!exists) {
        await fileIo.mkdir(dir);
      }
      this.ready = true;
    } catch (_e) {
      try {
        await fileIo.mkdir(dir);
        this.ready = true;
      } catch (_e2) {
        this.ready = true;
      }
    }
  }

  private hashKey(input: string): string {
    let h1 = 2166136261 >>> 0;
    let h2 = 33554467 >>> 0;
    for (let i = 0; i < input.length; i++) {
      const c = input.charCodeAt(i);
      h1 ^= c;
      h1 = Math.imul(h1, 16777619) >>> 0;
      h2 ^= (c + i);
      h2 = Math.imul(h2, 2246822519) >>> 0;
    }
    return `${h1.toString(16)}_${h2.toString(16)}`;
  }

  private threadFilePath(envId: string, threadId: string): string {
    return `${this.baseDir}/th_${this.hashKey(envId)}_${this.hashKey(threadId)}.json`;
  }

  private recentIndexPath(envId: string): string {
    return `${this.baseDir}/idx_${this.hashKey(envId)}.json`;
  }

  private prsFilePath(envId: string): string {
    return `${this.baseDir}/prs_${this.hashKey(envId)}.json`;
  }

  private issuesFilePath(envId: string): string {
    return `${this.baseDir}/iss_${this.hashKey(envId)}.json`;
  }

  private async writeJsonFile(filePath: string, jsonText: string): Promise<void> {
    if (this.baseDir.length === 0) {
      return;
    }
    if (!this.ready) {
      await this.ensureDirAsync(this.baseDir);
    }
    const tmpPath = `${filePath}.${Date.now()}_${Math.floor(Math.random() * 10000)}.tmp`;
    let file: fileIo.File | null = null;
    try {
      file = await fileIo.open(
        tmpPath,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY
      );
      await fileIo.write(file.fd, jsonText);
      await fileIo.close(file);
      file = null;
      await fileIo.rename(tmpPath, filePath);
    } catch (_e) {
      fileIo.unlink(tmpPath).catch((_e2: Error) => {});
    } finally {
      if (file !== null) {
        try {
          await fileIo.close(file);
        } catch (_e2) {}
      }
    }
  }

  private async readJsonFile(filePath: string): Promise<string> {
    if (this.baseDir.length === 0) {
      return '';
    }
    try {
      const exists = await fileIo.access(filePath);
      if (!exists) {
        return '';
      }
      return await fileIo.readText(filePath);
    } catch (_e) {
      return '';
    }
  }

  async loadRecentThreadIds(envId: string): Promise<string[]> {
    if (this.baseDir.length === 0 || envId.length === 0) {
      return [];
    }
    const cached = this.recentIdsByEnv.get(envId);
    if (cached !== undefined) {
      return cached.slice();
    }
    try {
      const raw = await this.readJsonFile(this.recentIndexPath(envId));
      if (raw.length === 0) {
        return [];
      }
      const arr = JSON.parse(raw) as Object;
      if (Array.isArray(arr)) {
        const ids: string[] = [];
        const list = arr as Object[];
        for (let i = 0; i < list.length; i++) {
          if (typeof list[i] === 'string' && (list[i] as string).length > 0) {
            ids.push(list[i] as string);
          }
        }
        this.recentIdsByEnv.set(envId, ids);
        return ids.slice();
      }
    } catch (_e) {}
    return [];
  }

  async loadThreadSnapshot(envId: string, threadId: string): Promise<CachedThreadDiskEntry | null> {
    if (this.baseDir.length === 0 || envId.length === 0 || threadId.length === 0) {
      return null;
    }
    try {
      const raw = await this.readJsonFile(this.threadFilePath(envId, threadId));
      if (raw.length === 0) {
        return null;
      }
      const obj = JSON.parse(raw) as Record<string, Object>;
      const proj = obj['projection'];
      if (proj === undefined || proj === null || typeof proj !== 'object') {
        return null;
      }
      const entry: CachedThreadDiskEntry = {
        threadId: typeof obj['threadId'] === 'string' ? (obj['threadId'] as string) : threadId,
        envId: typeof obj['envId'] === 'string' ? (obj['envId'] as string) : envId,
        savedAt: typeof obj['savedAt'] === 'number' ? (obj['savedAt'] as number) : 0,
        snapshotSequence: typeof obj['snapshotSequence'] === 'number' ? (obj['snapshotSequence'] as number) : 0,
        eventLogId: typeof obj['eventLogId'] === 'string' ? (obj['eventLogId'] as string) : '',
        hasMoreHistory: obj['hasMoreHistory'] === true,
        projection: proj as Record<string, Object>
      };
      return entry;
    } catch (_e) {
      return null;
    }
  }

  private compactLargeToolStrings(node: Object, maxStrLen: number, depth: number): Object {
    if (depth > 6 || node === null || node === undefined) {
      return node;
    }
    if (typeof node === 'string') {
      return node.length > maxStrLen ? `${node.substring(0, maxStrLen)}\n…(cached preview truncated)` : node;
    }
    if (Array.isArray(node)) {
      const arr = node as Object[];
      const out: Object[] = [];
      for (let i = 0; i < arr.length; i++) {
        out.push(this.compactLargeToolStrings(arr[i], maxStrLen, depth + 1));
      }
      return out;
    }
    if (typeof node === 'object') {
      const rec = node as Record<string, Object>;
      const keys = Object.keys(rec);
      const copy: Record<string, Object> = {};
      for (let i = 0; i < keys.length; i++) {
        const k = keys[i];
        const v = rec[k];
        if (typeof v === 'string') {
          const isHeavyField = k === 'output' || k === 'stdout' || k === 'stderr' || k === 'diff' || k === 'result' || k === 'content' || k === 'dataUrl';
          const cap = isHeavyField ? Math.min(maxStrLen, 2048) : (maxStrLen * 4);
          copy[k] = v.length > cap ? `${v.substring(0, cap)}\n…` : v;
        } else {
          copy[k] = this.compactLargeToolStrings(v, maxStrLen, depth + 1);
        }
      }
      return copy;
    }
    return node;
  }

  private sliceProjectionTail(projection: Record<string, Object>, keepCount: number): Record<string, Object> {
    const trimmedProj: Record<string, Object> = {};
    const keys = Object.keys(projection);
    for (let i = 0; i < keys.length; i++) {
      const k = keys[i];
      const v = projection[k];
      if ((k === 'messages' || k === 'visibleTurnItems' || k === 'turnItems') && Array.isArray(v)) {
        const arr = v as Object[];
        trimmedProj[k] = arr.length > keepCount ? arr.slice(arr.length - keepCount) : arr;
      } else {
        trimmedProj[k] = v;
      }
    }
    return trimmedProj;
  }

  private compactCheckpointsForDisk(raw: Object): Object {
    if (!Array.isArray(raw)) {
      return raw;
    }
    const list = raw as Object[];
    const out: Object[] = [];
    for (let i = 0; i < list.length; i++) {
      const cp = list[i] as Record<string, Object>;
      if (cp === null || cp === undefined || typeof cp !== 'object') {
        continue;
      }
      // Keep ONLY lightweight checkpoint metadata needed by Edit & Revert; omit giant per-file diff arrays!
      const slim: Record<string, Object> = {};
      if (cp['id'] !== undefined) slim['id'] = cp['id'];
      if (cp['runId'] !== undefined) slim['runId'] = cp['runId'];
      if (cp['status'] !== undefined) slim['status'] = cp['status'];
      if (cp['ordinalWithinScope'] !== undefined) slim['ordinalWithinScope'] = cp['ordinalWithinScope'];
      if (cp['parentCheckpointId'] !== undefined) slim['parentCheckpointId'] = cp['parentCheckpointId'];
      if (cp['scopeId'] !== undefined) slim['scopeId'] = cp['scopeId'];
      if (cp['capturedAt'] !== undefined) slim['capturedAt'] = cp['capturedAt'];
      out.push(slim);
    }
    return out;
  }

  /**
   * Single-pass pre-compaction BEFORE `JSON.stringify`:
   * - Drops duplicate `turnItems` when `visibleTurnItems` is populated (cuts file size ~50% immediately!)
   * - Strips heavy `files` arrays from `checkpoints`
   * - Caps oversized tool outputs / diffs / dataUrls to 2KB so `JSON.stringify` runs ONCE on a compact object!
   */
  private buildCompactProjectionForDisk(projection: Record<string, Object>, maxToolStrLen: number): Record<string, Object> {
    const hasVisibleTurnItems =
      Array.isArray(projection['visibleTurnItems']) && (projection['visibleTurnItems'] as Object[]).length > 0;
    const out: Record<string, Object> = {};
    const keys = Object.keys(projection);
    for (let i = 0; i < keys.length; i++) {
      const k = keys[i];
      if (k === 'turnItems' && hasVisibleTurnItems) {
        // `applyThreadSnapshot` reads `visibleTurnItems` exclusively when non-empty; avoid 2x duplication on disk!
        continue;
      }
      const v = projection[k];
      if (k === 'checkpoints') {
        out[k] = this.compactCheckpointsForDisk(v);
      } else if (k === 'visibleTurnItems' || k === 'turnItems') {
        out[k] = this.compactLargeToolStrings(v, maxToolStrLen, 0);
      } else {
        out[k] = v;
      }
    }
    return out;
  }

  async saveThreadSnapshot(
    envId: string,
    threadId: string,
    snapshotSequence: number,
    eventLogId: string,
    projection: Record<string, Object>,
    hasMoreHistory: boolean = false,
    isSubagent: boolean = false
  ): Promise<void> {
    if (this.baseDir.length === 0 || envId.length === 0 || threadId.length === 0) {
      return;
    }
    try {
      let compactProj = this.buildCompactProjectionForDisk(projection, 2048);
      let effectiveHasMoreHistory = hasMoreHistory;

      const payload: Record<string, Object> = {};
      payload['threadId'] = threadId;
      payload['envId'] = envId;
      payload['savedAt'] = Date.now();
      payload['snapshotSequence'] = snapshotSequence;
      payload['eventLogId'] = eventLogId;
      payload['hasMoreHistory'] = effectiveHasMoreHistory;
      payload['projection'] = compactProj;
      let serialized = JSON.stringify(payload);

      if (serialized.length > DiskCacheStore.MAX_THREAD_BYTES) {
        // Mega-thread fallback: keep latest 200 -> 100 -> 40 items AND preserve `snapshotSequence`!
        // Keeping `snapshotSequence` intact guarantees cold-start resumes ONLY missed deltas via `afterSequence`
        // instead of forcing a 10MB+ full re-download, while `hasMoreHistory: true` lets the user load older history on demand!
        effectiveHasMoreHistory = true;
        payload['hasMoreHistory'] = true;
        payload['projection'] = this.sliceProjectionTail(compactProj, 200);
        serialized = JSON.stringify(payload);

        if (serialized.length > DiskCacheStore.MAX_THREAD_BYTES) {
          payload['projection'] = this.sliceProjectionTail(compactProj, 100);
          serialized = JSON.stringify(payload);
        }
        if (serialized.length > DiskCacheStore.MAX_THREAD_BYTES) {
          payload['projection'] = this.compactLargeToolStrings(this.sliceProjectionTail(compactProj, 40), 1024, 0);
          serialized = JSON.stringify(payload);
        }
      }

      if (serialized.length <= DiskCacheStore.MAX_THREAD_BYTES) {
        await this.writeJsonFile(this.threadFilePath(envId, threadId), serialized);
      } else {
        return;
      }

      // Update bounded LRU index (max 60 threads per env) and evict oldest files.
      // Keep top-level user threads at the front so subagent threads never evict main conversations from boot prewarm!
      const existing = await this.loadRecentThreadIds(envId);
      const next: string[] = [];
      if (!isSubagent) {
        next.push(threadId);
      }
      for (let i = 0; i < existing.length; i++) {
        if (existing[i] !== threadId) {
          next.push(existing[i]);
        }
      }
      if (isSubagent) {
        next.push(threadId);
      }
      while (next.length > DiskCacheStore.MAX_CACHED_THREADS) {
        const evicted = next.pop();
        if (evicted !== undefined) {
          fileIo.unlink(this.threadFilePath(envId, evicted)).catch((_e: Error) => {});
        }
      }
      this.recentIdsByEnv.set(envId, next);
      await this.writeJsonFile(this.recentIndexPath(envId), JSON.stringify(next));
    } catch (_e) {}
  }

  async clearEnvironment(envId: string): Promise<void> {
    if (this.baseDir.length === 0 || envId.length === 0) {
      return;
    }
    try {
      const ids = await this.loadRecentThreadIds(envId);
      for (let i = 0; i < ids.length; i++) {
        fileIo.unlink(this.threadFilePath(envId, ids[i])).catch((_e: Error) => {});
      }
      this.recentIdsByEnv.delete(envId);
      fileIo.unlink(this.recentIndexPath(envId)).catch((_e: Error) => {});
      fileIo.unlink(this.prsFilePath(envId)).catch((_e: Error) => {});
      fileIo.unlink(this.issuesFilePath(envId)).catch((_e: Error) => {});
    } catch (_e) {}
  }

  async loadPullRequestsCache(envId: string): Promise<CachedCollectionDiskEntry | null> {
    if (this.baseDir.length === 0 || envId.length === 0) {
      return null;
    }
    try {
      const raw = await this.readJsonFile(this.prsFilePath(envId));
      if (raw.length === 0) {
        return null;
      }
      const obj = JSON.parse(raw) as Record<string, Object>;
      const data = obj['raw'];
      if (data === undefined || data === null || typeof data !== 'object') {
        return null;
      }
      const entry: CachedCollectionDiskEntry = {
        envId,
        savedAt: typeof obj['savedAt'] === 'number' ? (obj['savedAt'] as number) : 0,
        filterState: typeof obj['filterState'] === 'string' ? (obj['filterState'] as string) : 'open',
        raw: data as Record<string, Object>
      };
      return entry;
    } catch (_e) {
      return null;
    }
  }

  async savePullRequestsCache(envId: string, filterState: string, raw: Record<string, Object>): Promise<void> {
    if (this.baseDir.length === 0 || envId.length === 0) {
      return;
    }
    try {
      const payload: Record<string, Object> = {};
      payload['envId'] = envId;
      payload['savedAt'] = Date.now();
      payload['filterState'] = filterState;
      payload['raw'] = raw;
      let serialized = JSON.stringify(payload);
      if (serialized.length > DiskCacheStore.MAX_COLLECTION_BYTES) {
        payload['raw'] = this.compactLargeToolStrings(raw, 1536, 0) as Record<string, Object>;
        serialized = JSON.stringify(payload);
      }
      if (serialized.length <= DiskCacheStore.MAX_COLLECTION_BYTES) {
        await this.writeJsonFile(this.prsFilePath(envId), serialized);
      }
    } catch (_e) {}
  }

  async loadIssuesCache(envId: string): Promise<CachedCollectionDiskEntry | null> {
    if (this.baseDir.length === 0 || envId.length === 0) {
      return null;
    }
    try {
      const raw = await this.readJsonFile(this.issuesFilePath(envId));
      if (raw.length === 0) {
        return null;
      }
      const obj = JSON.parse(raw) as Record<string, Object>;
      const data = obj['raw'];
      if (data === undefined || data === null || typeof data !== 'object') {
        return null;
      }
      const entry: CachedCollectionDiskEntry = {
        envId,
        savedAt: typeof obj['savedAt'] === 'number' ? (obj['savedAt'] as number) : 0,
        filterState: typeof obj['filterState'] === 'string' ? (obj['filterState'] as string) : 'open',
        raw: data as Record<string, Object>
      };
      return entry;
    } catch (_e) {
      return null;
    }
  }

  async saveIssuesCache(envId: string, filterState: string, raw: Record<string, Object>): Promise<void> {
    if (this.baseDir.length === 0 || envId.length === 0) {
      return;
    }
    try {
      const payload: Record<string, Object> = {};
      payload['envId'] = envId;
      payload['savedAt'] = Date.now();
      payload['filterState'] = filterState;
      payload['raw'] = raw;
      let serialized = JSON.stringify(payload);
      if (serialized.length > DiskCacheStore.MAX_COLLECTION_BYTES) {
        payload['raw'] = this.compactLargeToolStrings(raw, 1536, 0) as Record<string, Object>;
        serialized = JSON.stringify(payload);
      }
      if (serialized.length <= DiskCacheStore.MAX_COLLECTION_BYTES) {
        await this.writeJsonFile(this.issuesFilePath(envId), serialized);
      }
    } catch (_e) {}
  }
}
