import { common, wantAgent, WantAgent } from '@kit.AbilityKit';
import { notificationManager } from '@kit.NotificationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { I18n } from '../common/I18n';

const DOMAIN = 0x0003;
const TAG = 'MollyT3Notify';
const THREAD_NOTIFY_LABEL = 'molly_t3_thread';
const THREAD_NOTIFY_GROUP = 'molly_t3_threads';

export type ThreadNotificationKind = 'needs_input' | 'approval' | 'completed' | 'error';

/**
 * Native HarmonyOS Notification Service (`@kit.NotificationKit` + `wantAgent`):
 * - Uses deterministic per-thread notification IDs so updates for the same thread replace cleanly
 *   while different threads keep distinct cards in the HarmonyOS notification shade.
 * - Attaches a WantAgent targeting `EntryAbility` with `t3OpenThreadId` so tapping any system
 *   notification jumps directly into that conversation (both cold start and warm resume).
 * - Automatically cancels a thread's notification as soon as the user opens that thread.
 */
export class NotificationService {
  private ctx: common.UIAbilityContext | null = null;
  private slotReady: boolean = false;

  init(ctx: common.UIAbilityContext): void {
    this.ctx = ctx;
  }

  private notificationIdForThread(threadId: string): number {
    let h = 2166136261 >>> 0;
    for (let i = 0; i < threadId.length; i++) {
      h ^= threadId.charCodeAt(i);
      h = Math.imul(h, 16777619) >>> 0;
    }
    return 10000 + (h % 800000);
  }

  async isSystemEnabled(): Promise<boolean> {
    try {
      return await notificationManager.isNotificationEnabled();
    } catch (_e) {
      return false;
    }
  }

  async ensureSlot(): Promise<void> {
    if (this.slotReady) {
      return;
    }
    try {
      await notificationManager.addSlot(notificationManager.SlotType.SERVICE_INFORMATION);
      this.slotReady = true;
    } catch (_e) {
      // Slot may already exist or device restricts programmatic slot creation; publish still works
    }
  }

  async requestPermission(): Promise<boolean> {
    if (this.ctx === null) {
      return false;
    }
    try {
      const already = await notificationManager.isNotificationEnabled();
      if (already) {
        await this.ensureSlot();
        return true;
      }
      await notificationManager.requestEnableNotification(this.ctx);
      const granted = await notificationManager.isNotificationEnabled();
      if (granted) {
        await this.ensureSlot();
      }
      return granted;
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      hilog.warn(DOMAIN, TAG, 'requestEnableNotification failed: %{public}s', msg);
      return await this.isSystemEnabled();
    }
  }

  private async buildThreadWantAgent(threadId: string, envId: string, reqCode: number): Promise<WantAgent | undefined> {
    if (this.ctx === null) {
      return undefined;
    }
    try {
      const bundleName = this.ctx.abilityInfo?.bundleName || 'dev.mollystudio.t3code';
      const params: Record<string, Object> = {};
      if (threadId.length > 0) {
        params['t3OpenThreadId'] = threadId;
      }
      if (envId.length > 0) {
        params['t3OpenEnvId'] = envId;
      }
      const info: wantAgent.WantAgentInfo = {
        wants: [
          {
            bundleName: bundleName,
            abilityName: 'EntryAbility',
            uri: threadId.length > 0 ? `molly-t3://thread/${encodeURIComponent(threadId)}` : 'molly-t3://threads',
            parameters: params
          }
        ],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: reqCode,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      };
      return await wantAgent.getWantAgent(info);
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      hilog.warn(DOMAIN, TAG, 'getWantAgent failed: %{public}s', msg);
      return undefined;
    }
  }

  async publishThreadAlert(
    threadId: string,
    envId: string,
    title: string,
    body: string,
    additionalText: string
  ): Promise<boolean> {
    if (this.ctx === null) {
      return false;
    }
    try {
      const enabled = await notificationManager.isNotificationEnabled();
      if (!enabled) {
        return false;
      }
      await this.ensureSlot();
      const id = this.notificationIdForThread(threadId);
      const agent = await this.buildThreadWantAgent(threadId, envId, id);
      const req: notificationManager.NotificationRequest = {
        id: id,
        label: THREAD_NOTIFY_LABEL,
        groupName: THREAD_NOTIFY_GROUP,
        notificationSlotType: notificationManager.SlotType.SERVICE_INFORMATION,
        tapDismissed: true,
        showDeliveryTime: true,
        deliveryTime: Date.now(),
        wantAgent: agent,
        content: {
          notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
          normal: {
            title: title,
            text: body,
            additionalText: additionalText
          }
        }
      };
      await notificationManager.publish(req);
      return true;
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      hilog.warn(DOMAIN, TAG, 'publishThreadAlert failed: %{public}s', msg);
      return false;
    }
  }

  async publishTestNotification(threadId: string, envId: string): Promise<boolean> {
    const granted = await this.requestPermission();
    if (!granted) {
      return false;
    }
    return await this.publishThreadAlert(
      threadId.length > 0 ? threadId : '__test_notification__',
      envId,
      I18n.text('茉莉 T3Code 通知已就绪', 'Molly T3Code Notifications Ready'),
      I18n.text('当其他会话需要你的输入、审批或任务完成时，会第一时间在此提醒你。', 'You will be notified here when a thread needs input, approval, or finishes.'),
      I18n.text('测试通知', 'Test')
    );
  }

  cancelForThread(threadId: string): void {
    if (threadId.length === 0) {
      return;
    }
    try {
      const id = this.notificationIdForThread(threadId);
      notificationManager.cancel(id, THREAD_NOTIFY_LABEL).catch((_e: Error) => {});
    } catch (_e) {}
  }
}
