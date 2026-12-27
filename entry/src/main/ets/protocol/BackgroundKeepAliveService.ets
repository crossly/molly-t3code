import { common, wantAgent, WantAgent } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { I18n } from '../common/I18n';

const DOMAIN = 0x0003;
const TAG = 'MollyT3KeepAlive';

interface HarmonyBusinessError {
  code?: number;
  message?: string;
}

export type KeepAliveActiveMode = 'off' | 'requesting' | 'reclaimed' | 'task_keeping' | 'data_transfer' | 'transient' | 'failed';

export interface KeepAliveStatusUpdate {
  mode: KeepAliveActiveMode;
  detail: string;
}

/**
 * Native HarmonyOS Background Keep-Alive Service (`@kit.BackgroundTasksKit`):
 * - Tier 1: `TASK_KEEPING` (computing task — natively supported on HarmonyOS PC/2-in-1 & ACL-authorized devices)
 * - Tier 2: `DATA_TRANSFER` (continuous background data sync task — automatic fallback on standard phones)
 * - Tier 3: `requestSuspendDelay` (transient suspend-delay extension fallback when continuous tasks are restricted)
 * - Listens to `continuousTaskCancel` (API 15+) so the UI always reflects the truthful OS state.
 */
export class BackgroundKeepAliveService {
  private ctx: common.UIAbilityContext | null = null;
  private mode: KeepAliveActiveMode = 'off';
  private detail: string = '';
  private transientRequestId: number = -1;
  private cancelListenerBound: boolean = false;
  private statusCb: ((u: KeepAliveStatusUpdate) => void) | null = null;

  private readonly onSystemCancelCb = (info: backgroundTaskManager.ContinuousTaskCancelInfo): void => {
    const reason = info !== undefined && info !== null ? String(info.reason) : 'unknown';
    hilog.warn(DOMAIN, TAG, 'System canceled continuous task: reason=%{public}s', reason);
    if (this.mode === 'task_keeping' || this.mode === 'data_transfer') {
      this.emit(
        'reclaimed',
        I18n.text(`长时任务已被系统回收 (${reason})，下次切后台将自动重申`, `Continuous task reclaimed by OS (${reason}); will retry in background`)
      );
    }
  };

  init(ctx: common.UIAbilityContext, onStatusChange: (u: KeepAliveStatusUpdate) => void): void {
    this.ctx = ctx;
    this.statusCb = onStatusChange;
    this.bindCancelListener();
  }

  getMode(): KeepAliveActiveMode {
    return this.mode;
  }

  private formatError(err: Object | null | undefined): string {
    if (err === null || err === undefined) {
      return I18n.text('未知系统错误', 'Unknown OS error');
    }
    if (err instanceof Error && err.message && err.message.length > 0) {
      return err.message;
    }
    const biz = err as HarmonyBusinessError;
    const code = typeof biz.code === 'number' ? biz.code : -1;
    const rawMsg = typeof biz.message === 'string' ? biz.message.trim() : '';
    if (code === 201) {
      return I18n.text('系统权限校验未通过 (201)', 'Permission denied (201)');
    }
    if (code === 9800002) {
      return I18n.text('短时延期仅在切后台时生效 (9800002)', 'Transient delay activates on background (9800002)');
    }
    if (code === 9800005) {
      return I18n.text('系统后台任务校验受限 (9800005)', 'Continuous task verification restricted (9800005)');
    }
    if (code === 9800006) {
      return I18n.text('系统通知未开启或后台任务受限 (9800006)', 'Notification required or task restricted (9800006)');
    }
    if (code >= 0 && rawMsg.length > 0) {
      return `${rawMsg} (${code})`;
    }
    if (code >= 0) {
      return I18n.text(`系统错误码 ${code}`, `OS error ${code}`);
    }
    if (rawMsg.length > 0) {
      return rawMsg;
    }
    try {
      const serialized = JSON.stringify(err);
      if (serialized && serialized !== '{}') {
        return serialized;
      }
    } catch (_e) {}
    return I18n.text('系统拒绝启动后台任务', 'Background task rejected by OS');
  }

  private isErrorCode(err: Object | null | undefined, targetCode: number): boolean {
    if (err === null || err === undefined) {
      return false;
    }
    const biz = err as HarmonyBusinessError;
    return typeof biz.code === 'number' && biz.code === targetCode;
  }

  private emit(mode: KeepAliveActiveMode, detail: string): void {
    this.mode = mode;
    this.detail = detail;
    if (this.statusCb !== null) {
      this.statusCb({ mode, detail });
    }
  }

  private bindCancelListener(): void {
    if (this.cancelListenerBound) {
      return;
    }
    try {
      if (deviceInfo.sdkApiVersion >= 15) {
        backgroundTaskManager.on('continuousTaskCancel', this.onSystemCancelCb);
        this.cancelListenerBound = true;
      }
    } catch (_e) {
      this.cancelListenerBound = false;
    }
  }

  private unbindCancelListener(): void {
    if (!this.cancelListenerBound) {
      return;
    }
    try {
      if (deviceInfo.sdkApiVersion >= 15) {
        backgroundTaskManager.off('continuousTaskCancel', this.onSystemCancelCb);
      }
    } catch (_e) {}
    this.cancelListenerBound = false;
  }

  private async buildAgent(): Promise<WantAgent> {
    const bundleName = this.ctx?.abilityInfo?.bundleName || 'dev.mollystudio.t3code';
    const info: wantAgent.WantAgentInfo = {
      wants: [
        {
          bundleName: bundleName,
          abilityName: 'EntryAbility'
        }
      ],
      actionType: wantAgent.OperationType.START_ABILITY,
      requestCode: 8801,
      actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
    };
    return await wantAgent.getWantAgent(info);
  }

  private cancelTransientDelay(): void {
    if (this.transientRequestId !== -1) {
      const id = this.transientRequestId;
      this.transientRequestId = -1;
      try {
        backgroundTaskManager.cancelSuspendDelay(id);
      } catch (_e) {}
    }
  }

  private requestTransientFallback(priorReason: string): boolean {
    this.cancelTransientDelay();
    try {
      const delayInfo = backgroundTaskManager.requestSuspendDelay(
        'Molly T3Code background WebSocket sync and notification delivery',
        () => {
          this.cancelTransientDelay();
          if (this.mode === 'transient') {
            this.emit('off', I18n.text('短时后台延期已到期', 'Transient background delay expired'));
          }
        }
      );
      this.transientRequestId = delayInfo.requestId;
      const secs = Math.max(0, Math.round((delayInfo.actualDelayTime ?? 0) / 1000));
      const detail = secs > 0
        ? I18n.text(`短时延期保活（约 ${secs}s）· ${priorReason}`, `Transient delay (~${secs}s) · ${priorReason}`)
        : I18n.text(`短时延期保活已启动 · ${priorReason}`, `Transient delay active · ${priorReason}`);
      this.emit('transient', detail);
      return true;
    } catch (err) {
      const msg = this.formatError(err as Object);
      hilog.warn(DOMAIN, TAG, 'requestSuspendDelay failed: %{public}s', msg);
      // On HarmonyOS, requestSuspendDelay fails with 9800002 while the app is still in foreground;
      // treat that cleanly as armed-for-background rather than a red error!
      if (this.isErrorCode(err as Object, 9800002)) {
        const armedDetail = I18n.text(
          '已待命 · 切入后台时自动申请系统延期并保持连接',
          'Armed · will request OS suspend delay upon entering background'
        );
        this.emit('transient', armedDetail);
        return true;
      }
      return false;
    }
  }

  async start(): Promise<KeepAliveStatusUpdate> {
    if (this.ctx === null) {
      const res: KeepAliveStatusUpdate = {
        mode: 'failed',
        detail: I18n.text('应用上下文未就绪', 'Ability context unavailable')
      };
      this.emit(res.mode, res.detail);
      return res;
    }
    if (this.mode === 'task_keeping' || this.mode === 'data_transfer') {
      return { mode: this.mode, detail: this.detail };
    }

    this.cancelTransientDelay();
    this.emit('requesting', I18n.text('正在申请系统后台任务…', 'Requesting background task…'));
    let agent: WantAgent;
    try {
      agent = await this.buildAgent();
    } catch (err) {
      const msg = this.formatError(err as Object);
      this.emit('failed', msg);
      return { mode: 'failed', detail: msg };
    }

    // Tier 1: Computing task (TASK_KEEPING — PC/2-in-1 & ACL-authorized devices)
    let taskKeepingErr = '';
    try {
      await backgroundTaskManager.startBackgroundRunning(
        this.ctx,
        backgroundTaskManager.BackgroundMode.TASK_KEEPING,
        agent
      );
      const detail = I18n.text('计算任务长时保活运行中 (TASK_KEEPING)', 'Computing task active (TASK_KEEPING)');
      this.emit('task_keeping', detail);
      hilog.info(DOMAIN, TAG, 'Started TASK_KEEPING continuous task');
      return { mode: 'task_keeping', detail };
    } catch (err) {
      taskKeepingErr = this.formatError(err as Object);
      hilog.info(DOMAIN, TAG, 'TASK_KEEPING unavailable on this device (%{public}s), trying DATA_TRANSFER', taskKeepingErr);
    }

    // Tier 2a: Data transfer continuous task via API 12+ bgModes string[] overload
    let dataTransferErr = '';
    try {
      await backgroundTaskManager.startBackgroundRunning(
        this.ctx,
        ['dataTransfer'],
        agent
      );
      const detail = I18n.text('数据传输长时保活运行中 (DATA_TRANSFER)', 'Data transfer task active (DATA_TRANSFER)');
      this.emit('data_transfer', detail);
      hilog.info(DOMAIN, TAG, 'Started DATA_TRANSFER continuous task (bgModes)');
      return { mode: 'data_transfer', detail };
    } catch (err) {
      dataTransferErr = this.formatError(err as Object);
      hilog.info(DOMAIN, TAG, 'DATA_TRANSFER (bgModes) failed: %{public}s, trying enum overload', dataTransferErr);
    }

    // Tier 2b: Data transfer continuous task via BackgroundMode enum overload
    try {
      await backgroundTaskManager.startBackgroundRunning(
        this.ctx,
        backgroundTaskManager.BackgroundMode.DATA_TRANSFER,
        agent
      );
      const detail = I18n.text('数据传输长时保活运行中 (DATA_TRANSFER)', 'Data transfer task active (DATA_TRANSFER)');
      this.emit('data_transfer', detail);
      hilog.info(DOMAIN, TAG, 'Started DATA_TRANSFER continuous task (enum)');
      return { mode: 'data_transfer', detail };
    } catch (err) {
      dataTransferErr = this.formatError(err as Object);
      hilog.warn(DOMAIN, TAG, 'DATA_TRANSFER unavailable (%{public}s), falling back to transient delay', dataTransferErr);
    }

    // Tier 3: Transient suspend delay fallback (or armed for background transition)
    const fallbackNote = I18n.text('机型限制长时任务', 'Continuous task restricted on device');
    if (this.requestTransientFallback(fallbackNote)) {
      return { mode: this.mode, detail: this.detail };
    }

    const finalErr = dataTransferErr.length > 0 ? dataTransferErr : taskKeepingErr;
    this.emit('failed', finalErr);
    return { mode: 'failed', detail: finalErr };
  }

  async ensureOnBackground(): Promise<void> {
    if (this.mode === 'task_keeping' || this.mode === 'data_transfer') {
      return;
    }
    await this.start();
  }

  async stop(): Promise<void> {
    this.cancelTransientDelay();
    if (this.ctx !== null && (this.mode === 'task_keeping' || this.mode === 'data_transfer')) {
      try {
        await backgroundTaskManager.stopBackgroundRunning(this.ctx);
      } catch (_e) {}
    }
    this.emit('off', '');
  }

  destroy(): void {
    this.unbindCancelListener();
    this.stop().catch((_e: Error) => {});
  }
}
