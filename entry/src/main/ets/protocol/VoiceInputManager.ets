import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit';
import { speechRecognizer } from '@kit.CoreSpeechKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { I18n } from '../common/I18n';

function cleanChineseFillers(text: string): string {
  return text
    .replace(/^(?:嗯+|呃+|啊+|那个)[，,、\s]*/g, '')
    .replace(/[，,]\s*(?:嗯+|呃+|那个)(?=[，,。！？\s]|$)/g, '')
    .trim();
}

/**
 * Native HarmonyOS real-time microphone voice dictation powered by `@kit.CoreSpeechKit`.
 * Guarded by `canIUse('SystemCapability.AI.SpeechRecognizer')` + runtime `ohos.permission.MICROPHONE`.
 */
export class VoiceInputManager {
  private static _instance: VoiceInputManager | null = null;

  static instance(): VoiceInputManager {
    if (VoiceInputManager._instance === null) {
      VoiceInputManager._instance = new VoiceInputManager();
    }
    return VoiceInputManager._instance;
  }

  private engine: speechRecognizer.SpeechRecognitionEngine | null = null;
  private activeSessionId: string = '';
  private active: boolean = false;
  private starting: boolean = false;
  private committedClauses: string = '';
  private lastFinalClause: string = '';
  private onPartialCb: ((text: string, isFinal: boolean) => void) | null = null;
  private onStateCb: ((listening: boolean, error: string) => void) | null = null;
  private sessionSeq: number = 0;

  isSupported(): boolean {
    try {
      return canIUse('SystemCapability.AI.SpeechRecognizer');
    } catch (_e) {
      return false;
    }
  }

  private async ensureMicPermission(ctx: common.UIAbilityContext | null): Promise<boolean> {
    if (ctx === null) {
      return false;
    }
    try {
      const atManager = abilityAccessCtrl.createAtManager();
      const permissions: Array<Permissions> = ['ohos.permission.MICROPHONE'];
      const res = await atManager.requestPermissionsFromUser(ctx, permissions);
      return res.authResults.length > 0 && res.authResults[0] === 0;
    } catch (_e) {
      return false;
    }
  }

  async start(
    ctx: common.UIAbilityContext | null,
    onResult: (text: string, isFinal: boolean) => void,
    onStateChange: (listening: boolean, error: string) => void
  ): Promise<void> {
    if (this.starting) {
      return;
    }
    if (this.active) {
      await this.stop();
      return;
    }
    this.starting = true;
    // Advance session token immediately before awaiting permission so any stale stop() cleanup timer is invalidated
    this.sessionSeq += 1;
    const sessionId = `mollyvoice_${Date.now()}_${this.sessionSeq}`;
    this.activeSessionId = sessionId;

    if (!this.isSupported()) {
      this.starting = false;
      onStateChange(
        false,
        I18n.text('当前设备不支持原生语音识别能力', 'Native speech recognition is unavailable on this device')
      );
      return;
    }

    const granted = await this.ensureMicPermission(ctx);
    if (!granted || this.activeSessionId !== sessionId) {
      this.starting = false;
      if (!granted) {
        onStateChange(
          false,
          I18n.text('未授予麦克风权限，请在系统设置中开启', 'Microphone permission denied — enable it in Settings')
        );
      }
      return;
    }

    this.onPartialCb = onResult;
    this.onStateCb = onStateChange;
    this.committedClauses = '';
    this.lastFinalClause = '';

    try {
      const extraCreate: Record<string, Object> = {};
      extraCreate['locate'] = 'CN';
      extraCreate['recognizerMode'] = 'long';
      const createParams: speechRecognizer.CreateEngineParams = {
        language: I18n.language() === 'en' ? 'en-US' : 'zh-CN',
        online: 1,
        extraParams: extraCreate
      };
      const eng = await speechRecognizer.createEngine(createParams);
      if (this.activeSessionId !== sessionId) {
        this.starting = false;
        try {
          eng.shutdown();
        } catch (_e) {}
        return;
      }
      this.engine = eng;

      const listener: speechRecognizer.RecognitionListener = {
        onStart: (_sid: string, _msg: string): void => {},
        onEvent: (_sid: string, _code: number, _msg: string): void => {},
        onResult: (sid: string, result: speechRecognizer.SpeechRecognitionResult): void => {
          if (sid !== this.activeSessionId) {
            return;
          }
          const rawText = result.result ?? '';
          if (rawText.length === 0) {
            return;
          }
          const cleaned = cleanChineseFillers(rawText);
          if (cleaned.length === 0) {
            return;
          }
          const clauseDone = result.isFinal === true;
          const allDone = result.isLast === true;
          let fullText = '';
          if (clauseDone) {
            if (cleaned !== this.lastFinalClause) {
              this.committedClauses =
                this.committedClauses.length > 0 ? `${this.committedClauses}${cleaned}` : cleaned;
              this.lastFinalClause = cleaned;
            }
            fullText = this.committedClauses;
          } else {
            this.lastFinalClause = '';
            fullText = this.committedClauses.length > 0 ? `${this.committedClauses}${cleaned}` : cleaned;
          }
          if (fullText.length > 0 && this.onPartialCb !== null) {
            this.onPartialCb(fullText, allDone);
          }
        },
        onComplete: (sid: string, _msg: string): void => {
          if (sid === this.activeSessionId) {
            this.cleanupInternal('');
          }
        },
        onError: (sid: string, errorCode: number, errorMessage: string): void => {
          if (sid !== this.activeSessionId) {
            return;
          }
          const msg = errorMessage.length > 0
            ? `${errorMessage} (${errorCode})`
            : I18n.text(`语音识别异常 (${errorCode})`, `Speech recognition error (${errorCode})`);
          this.cleanupInternal(msg);
        }
      };
      this.engine.setListener(listener);

      const extraStart: Record<string, Object> = {};
      extraStart['recognitionMode'] = 0; // built-in microphone streaming ASR
      extraStart['vadBegin'] = 5000;
      extraStart['vadEnd'] = 2800;
      extraStart['maxAudioDuration'] = 60000;
      const startParams: speechRecognizer.StartParams = {
        sessionId,
        audioInfo: {
          audioType: 'pcm',
          sampleRate: 16000,
          soundChannel: 1,
          sampleBit: 16
        },
        extraParams: extraStart
      };
      this.engine.startListening(startParams);

      this.starting = false;
      this.active = true;
      onStateChange(true, '');
    } catch (error) {
      const biz = error as BusinessError;
      const detail = biz?.message ?? String(error);
      this.cleanupInternal(I18n.text(`启动语音输入失败：${detail}`, `Voice input failed: ${detail}`));
    }
  }

  async stop(): Promise<void> {
    if (!this.active && this.engine === null) {
      return;
    }
    const sid = this.activeSessionId;
    this.active = false;
    if (this.engine !== null && sid.length > 0) {
      try {
        this.engine.finish(sid);
      } catch (_e) {}
      setTimeout(() => {
        if (!this.active && this.activeSessionId === sid) {
          this.cleanupInternal('');
        }
      }, 600);
    } else {
      this.cleanupInternal('');
    }
  }

  async cancel(): Promise<void> {
    this.active = false;
    const sid = this.activeSessionId;
    if (this.engine !== null && sid.length > 0) {
      try {
        this.engine.cancel(sid);
      } catch (_e) {}
    }
    this.cleanupInternal('');
  }

  private cleanupInternal(errorMessage: string): void {
    const cb = this.onStateCb;
    this.starting = false;
    this.active = false;
    this.activeSessionId = '';
    this.committedClauses = '';
    this.lastFinalClause = '';
    this.onPartialCb = null;
    this.onStateCb = null;
    const eng = this.engine;
    this.engine = null;
    if (eng !== null) {
      try {
        eng.shutdown();
      } catch (_e) {}
    }
    if (cb !== null) {
      cb(false, errorMessage);
    }
  }
}
