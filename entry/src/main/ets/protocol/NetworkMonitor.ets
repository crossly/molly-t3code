import { connection } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';

export interface NetworkStateSnapshot {
  offline: boolean;
  signature: string;
}

export type NetworkTransition = 'none' | 'offline' | 'online' | 'path-changed';

export interface NetworkObserver {
  onOffline: () => void;
  onOnline: () => void;
  onPathChanged: () => void;
}

const NET_LOST_DEBOUNCE_MS = 600;
const MONITOR_RESTART_DELAY_MS = 1200;

/**
 * Event-driven HarmonyOS network path monitor (`@kit.NetworkKit` `connection.createNetConnection`).
 * Detects Wi-Fi <-> 5G / Tailnet / offline transitions without polling so Molly T3 can
 * immediately re-probe multi-route endpoints and fail over seamlessly.
 */
export class NetworkMonitor {
  private activeConnection: connection.NetConnection | null = null;
  private currentState: NetworkStateSnapshot = { offline: false, signature: '' };
  private lostTimer: number = -1;
  private restartTimer: number = -1;
  private epoch: number = 0;

  private bearerSignature(bearerTypes: number[]): string {
    const unique: number[] = [];
    for (let i = 0; i < bearerTypes.length; i++) {
      const b = bearerTypes[i];
      if (typeof b === 'number' && Number.isFinite(b) && unique.indexOf(b) < 0) {
        unique.push(b);
      }
    }
    unique.sort((a: number, b: number) => a - b);
    return unique.join(',');
  }

  private classifyTransition(prev: NetworkStateSnapshot, next: NetworkStateSnapshot): NetworkTransition {
    if (next.offline) {
      return prev.offline ? 'none' : 'offline';
    }
    if (prev.offline) {
      return 'online';
    }
    if (prev.signature.length > 0 && next.signature.length > 0 && prev.signature !== next.signature) {
      return 'path-changed';
    }
    return 'none';
  }

  private readBearerSignature(handle: connection.NetHandle | undefined): string {
    if (handle === undefined || handle === null || handle.netId <= 0) {
      return '';
    }
    try {
      const caps = connection.getNetCapabilitiesSync(handle);
      if (caps !== undefined && caps !== null && Array.isArray(caps.bearerTypes)) {
        return this.bearerSignature(caps.bearerTypes as number[]);
      }
    } catch (_e) {}
    return '';
  }

  private readDefaultSnapshot(): NetworkStateSnapshot {
    try {
      const defaultNet = connection.getDefaultNetSync();
      if (defaultNet !== undefined && defaultNet !== null && defaultNet.netId > 0) {
        return { offline: false, signature: this.readBearerSignature(defaultNet) };
      }
    } catch (_e) {}
    return { offline: false, signature: '' };
  }

  private applyTransition(next: NetworkStateSnapshot, observer: NetworkObserver): void {
    const transition = this.classifyTransition(this.currentState, next);
    this.currentState = {
      offline: next.offline,
      signature: next.offline ? '' : (next.signature.length > 0 ? next.signature : this.currentState.signature)
    };
    try {
      if (transition === 'offline') {
        observer.onOffline();
      } else if (transition === 'online') {
        observer.onOnline();
      } else if (transition === 'path-changed') {
        observer.onPathChanged();
      }
    } catch (_e) {
      // Never let observer exceptions kill the monitor
    }
  }

  private clearLostTimer(): void {
    if (this.lostTimer !== -1) {
      clearTimeout(this.lostTimer);
      this.lostTimer = -1;
    }
  }

  private releaseActiveConnection(): void {
    this.clearLostTimer();
    const existing = this.activeConnection;
    this.activeConnection = null;
    if (existing !== null) {
      try {
        existing.unregister((_err: BusinessError) => {});
      } catch (_e) {}
    }
  }

  private scheduleRestart(observer: NetworkObserver, epoch: number): void {
    if (epoch !== this.epoch || this.restartTimer !== -1) {
      return;
    }
    this.restartTimer = setTimeout(() => {
      this.restartTimer = -1;
      if (epoch !== this.epoch) {
        return;
      }
      this.attach(observer, epoch, true);
    }, MONITOR_RESTART_DELAY_MS);
  }

  private attach(observer: NetworkObserver, epoch: number, isRestart: boolean): void {
    this.releaseActiveConnection();
    if (epoch !== this.epoch) {
      return;
    }
    try {
      const snap = this.readDefaultSnapshot();
      if (isRestart) {
        this.applyTransition(snap, observer);
      } else {
        this.currentState = snap;
      }

      const netCon = connection.createNetConnection();
      this.activeConnection = netCon;

      const scheduleLost = (): void => {
        this.clearLostTimer();
        this.lostTimer = setTimeout(() => {
          this.lostTimer = -1;
          if (this.activeConnection !== netCon || epoch !== this.epoch) {
            return;
          }
          try {
            const defNet = connection.getDefaultNetSync();
            if (defNet !== undefined && defNet !== null && defNet.netId > 0) {
              const sig = this.readBearerSignature(defNet);
              if (sig.length > 0) {
                this.applyTransition({ offline: false, signature: sig }, observer);
                return;
              }
            }
          } catch (_e) {}
          this.applyTransition({ offline: true, signature: '' }, observer);
        }, NET_LOST_DEBOUNCE_MS);
      };

      netCon.on('netAvailable', (handle: connection.NetHandle) => {
        if (this.activeConnection !== netCon || epoch !== this.epoch) {
          return;
        }
        this.clearLostTimer();
        const sig = this.readBearerSignature(handle);
        this.applyTransition({ offline: false, signature: sig }, observer);
      });

      netCon.on('netCapabilitiesChange', (info: connection.NetCapabilityInfo) => {
        if (this.activeConnection !== netCon || epoch !== this.epoch) {
          return;
        }
        this.clearLostTimer();
        const bearers: number[] =
          info.netCap !== undefined && info.netCap !== null && Array.isArray(info.netCap.bearerTypes)
            ? (info.netCap.bearerTypes as number[])
            : [];
        const sig = this.bearerSignature(bearers);
        this.applyTransition({ offline: false, signature: sig }, observer);
      });

      netCon.on('netLost', () => {
        if (this.activeConnection !== netCon || epoch !== this.epoch) {
          return;
        }
        scheduleLost();
      });

      netCon.on('netUnavailable', () => {
        if (this.activeConnection !== netCon || epoch !== this.epoch) {
          return;
        }
        scheduleLost();
      });

      netCon.register((error: BusinessError) => {
        if (this.activeConnection !== netCon || epoch !== this.epoch) {
          return;
        }
        if (error !== undefined && error !== null && error.code !== 0) {
          this.releaseActiveConnection();
          this.scheduleRestart(observer, epoch);
        }
      });
    } catch (_e) {
      this.releaseActiveConnection();
      this.scheduleRestart(observer, epoch);
    }
  }

  start(observer: NetworkObserver): void {
    this.stop();
    const currentEpoch = this.epoch;
    this.attach(observer, currentEpoch, false);
  }

  stop(): void {
    this.epoch++;
    if (this.restartTimer !== -1) {
      clearTimeout(this.restartTimer);
      this.restartTimer = -1;
    }
    this.releaseActiveConnection();
  }
}
