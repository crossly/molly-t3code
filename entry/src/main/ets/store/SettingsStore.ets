import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { LanguagePreference } from '../common/I18n';
import { AccentPreset } from '../common/ThemeTokens';
import {
  AuthTokenScheme,
  CloudAccountState,
  ConnectionMethod,
  EnvironmentProfile,
  EnvironmentRoute,
  PrRoutingMode,
  RouteKind,
  RouteSource
} from '../model/T3Models';
import { PersistedDpopKeyPair } from '../protocol/DpopSigner';

export type AppearanceMode = 'system' | 'light' | 'dark';

@ObservedV2
export class AppSettings {
  @Trace appearance: AppearanceMode = 'system';
  @Trace accent: AccentPreset = 't3blue';
  @Trace language: LanguagePreference = 'system';
  @Trace floatingTabs: boolean = true;
  @Trace handAdaptive: boolean = true;
  @Trace reduceMotion: boolean = false;
  @Trace compactList: boolean = false;
  @Trace showWorkflowsTab: boolean = true;
  @Trace codeFontSize: number = 12.5;
  @Trace chatFontScale: number = 1.0;
  @Trace autoScrollStream: boolean = true;
  @Trace hapticFeedback: boolean = true;
  @Trace notificationsEnabled: boolean = true;
  @Trace notifyNeedsInput: boolean = true;
  @Trace notifyTaskCompleted: boolean = true;
  @Trace backgroundKeepAlive: boolean = false;
}

interface SavedRouteDto {
  url: string;
  kind: RouteKind;
  source: RouteSource;
  inUse: boolean;
}

interface SavedEnvDto {
  id: string;
  relayEnvironmentId?: string;
  label: string;
  hostUrl: string;
  accessToken: string;
  tokenType?: AuthTokenScheme;
  connectionMethod: ConnectionMethod;
  enabled?: boolean;
  prRouting?: PrRoutingMode;
  osName?: string;
  homeDirectory?: string;
  routes?: SavedRouteDto[];
}

interface SavedCloudAccountDto {
  isSignedIn: boolean;
  userId: string;
  email: string;
  displayName: string;
  avatarUrl: string;
  sessionId: string;
  relayJwt: string;
  clerkClientToken: string;
  relayUrl: string;
}

export class SettingsStore {
  private static readonly PREF_NAME = 'molly_t3_settings_v1';
  private static readonly KEY_SETTINGS = 'app_settings_json';
  private static readonly KEY_ENVS = 'saved_environments_json';
  private static readonly KEY_ACTIVE_ENV = 'active_environment_id';
  private static readonly KEY_CLOUD_ACCOUNT = 'cloud_account_json';
  private static readonly KEY_DPOP_KEYPAIR = 'dpop_p256_keypair_json';
  private static readonly KEY_DRAFTS = 'composer_drafts_json';
  private static readonly KEY_SHELL_CACHE_PREFIX = 'shell_cache_v1_';
  private static readonly KEY_PRIVACY_VERSION = 'privacy_accepted_version';

  private pref: preferences.Preferences | null = null;

  init(ctx: common.UIAbilityContext): void {
    try {
      this.pref = preferences.getPreferencesSync(ctx, { name: SettingsStore.PREF_NAME });
    } catch (_e) {
      this.pref = null;
    }
  }

  loadSettings(): AppSettings {
    const settings = new AppSettings();
    if (this.pref === null) {
      return settings;
    }
    try {
      const raw = this.pref.getSync(SettingsStore.KEY_SETTINGS, '') as string;
      if (raw.length > 0) {
        const obj = JSON.parse(raw) as Record<string, Object>;
        const app = obj['appearance'];
        if (app === 'system') {
          settings.appearance = 'system';
        } else if (app === 'light') {
          settings.appearance = 'light';
        } else if (app === 'dark') {
          settings.appearance = 'dark';
        }
        const acc = obj['accent'];
        if (acc === 'indigo') {
          settings.accent = 'indigo';
        } else if (acc === 't3blue') {
          settings.accent = 't3blue';
        } else if (acc === 'jasmine') {
          settings.accent = 'jasmine';
        }
        const lang = obj['language'];
        if (lang === 'system') {
          settings.language = 'system';
        } else if (lang === 'zh') {
          settings.language = 'zh';
        } else if (lang === 'en') {
          settings.language = 'en';
        }
        if (typeof obj['floatingTabs'] === 'boolean') {
          settings.floatingTabs = obj['floatingTabs'] as boolean;
        }
        if (typeof obj['handAdaptive'] === 'boolean') {
          settings.handAdaptive = obj['handAdaptive'] as boolean;
        }
        if (typeof obj['reduceMotion'] === 'boolean') {
          settings.reduceMotion = obj['reduceMotion'] as boolean;
        }
        if (typeof obj['compactList'] === 'boolean') {
          settings.compactList = obj['compactList'] as boolean;
        }
        if (typeof obj['showWorkflowsTab'] === 'boolean') {
          settings.showWorkflowsTab = obj['showWorkflowsTab'] as boolean;
        }
        if (typeof obj['codeFontSize'] === 'number') {
          settings.codeFontSize = obj['codeFontSize'] as number;
        }
        if (typeof obj['chatFontScale'] === 'number') {
          const rawScale = obj['chatFontScale'] as number;
          if (Number.isFinite(rawScale)) {
            settings.chatFontScale = Math.max(0.85, Math.min(1.4, Math.round(rawScale * 100) / 100));
          }
        }
        if (typeof obj['autoScrollStream'] === 'boolean') {
          settings.autoScrollStream = obj['autoScrollStream'] as boolean;
        }
        if (typeof obj['hapticFeedback'] === 'boolean') {
          settings.hapticFeedback = obj['hapticFeedback'] as boolean;
        }
        if (typeof obj['notificationsEnabled'] === 'boolean') {
          settings.notificationsEnabled = obj['notificationsEnabled'] as boolean;
        }
        if (typeof obj['notifyNeedsInput'] === 'boolean') {
          settings.notifyNeedsInput = obj['notifyNeedsInput'] as boolean;
        }
        if (typeof obj['notifyTaskCompleted'] === 'boolean') {
          settings.notifyTaskCompleted = obj['notifyTaskCompleted'] as boolean;
        }
        if (typeof obj['backgroundKeepAlive'] === 'boolean') {
          settings.backgroundKeepAlive = obj['backgroundKeepAlive'] as boolean;
        }
      }
    } catch (_e) {}
    return settings;
  }

  saveSettings(settings: AppSettings): void {
    if (this.pref === null) {
      return;
    }
    try {
      const payload = JSON.stringify({
        appearance: settings.appearance,
        accent: settings.accent,
        language: settings.language,
        floatingTabs: settings.floatingTabs,
        handAdaptive: settings.handAdaptive,
        reduceMotion: settings.reduceMotion,
        compactList: settings.compactList,
        showWorkflowsTab: settings.showWorkflowsTab,
        codeFontSize: settings.codeFontSize,
        chatFontScale: settings.chatFontScale,
        autoScrollStream: settings.autoScrollStream,
        hapticFeedback: settings.hapticFeedback,
        notificationsEnabled: settings.notificationsEnabled,
        notifyNeedsInput: settings.notifyNeedsInput,
        notifyTaskCompleted: settings.notifyTaskCompleted,
        backgroundKeepAlive: settings.backgroundKeepAlive
      });
      this.pref.putSync(SettingsStore.KEY_SETTINGS, payload);
      this.pref.flush();
    } catch (_e) {}
  }

  loadPrivacyAcceptedVersion(): string {
    if (this.pref === null) {
      return '';
    }
    try {
      return (this.pref.getSync(SettingsStore.KEY_PRIVACY_VERSION, '') as string) || '';
    } catch (_e) {
      return '';
    }
  }

  savePrivacyAcceptedVersion(version: string): void {
    if (this.pref === null) {
      return;
    }
    try {
      this.pref.putSync(SettingsStore.KEY_PRIVACY_VERSION, version);
      this.pref.flush();
    } catch (_e) {}
  }

  loadEnvironments(): EnvironmentProfile[] {
    const result: EnvironmentProfile[] = [];
    if (this.pref === null) {
      return result;
    }
    try {
      const raw = this.pref.getSync(SettingsStore.KEY_ENVS, '') as string;
      if (raw.length > 0) {
        const list = JSON.parse(raw) as SavedEnvDto[];
        if (Array.isArray(list)) {
          for (let i = 0; i < list.length; i++) {
            const dto = list[i];
            const env = new EnvironmentProfile();
            env.id = dto.id || `env-${i}`;
            env.relayEnvironmentId = dto.relayEnvironmentId || '';
            env.label = dto.label || dto.hostUrl;
            env.hostUrl = dto.hostUrl || '';
            env.accessToken = dto.accessToken || '';
            env.tokenType = dto.tokenType === 'DPoP' ? 'DPoP' : 'Bearer';
            env.connectionMethod = dto.connectionMethod || 'lan';
            env.enabled = dto.enabled !== false;
            env.prRouting = dto.prRouting || 'read_and_act';
            env.osName = dto.osName || '';
            env.homeDirectory = dto.homeDirectory || '';
            if (Array.isArray(dto.routes) && dto.routes.length > 0) {
              const restoredRoutes: EnvironmentRoute[] = [];
              for (let r = 0; r < dto.routes.length; r++) {
                const rd = dto.routes[r];
                const route = new EnvironmentRoute();
                route.url = rd.url || '';
                route.kind = rd.kind || 'lan';
                route.source = rd.source || 'paired';
                route.inUse = rd.inUse === true;
                if (route.url.length > 0) {
                  restoredRoutes.push(route);
                }
              }
              env.routes = restoredRoutes;
            } else if (env.hostUrl.length > 0) {
              const fallbackRoute = new EnvironmentRoute();
              fallbackRoute.url = env.hostUrl;
              fallbackRoute.kind = env.connectionMethod === 'relay' ? 'relay'
                : env.connectionMethod === 'tailscale' ? 'tailscale' : 'lan';
              fallbackRoute.source = env.connectionMethod === 'relay' ? 'relay' : 'paired';
              fallbackRoute.inUse = true;
              env.routes = [fallbackRoute];
            }
            if (dto.id === 'env-demo-local') {
              continue;
            }
            env.status = 'offline';
            result.push(env);
          }
        }
      }
    } catch (_e) {}
    return result;
  }

  saveEnvironments(envs: EnvironmentProfile[], activeEnvId: string): void {
    if (this.pref === null) {
      return;
    }
    try {
      const persisted: SavedEnvDto[] = [];
      for (let i = 0; i < envs.length; i++) {
        const savedRoutes: SavedRouteDto[] = [];
        for (let r = 0; r < envs[i].routes.length; r++) {
          savedRoutes.push({
            url: envs[i].routes[r].url,
            kind: envs[i].routes[r].kind,
            source: envs[i].routes[r].source,
            inUse: envs[i].routes[r].inUse
          });
        }
        persisted.push({
          id: envs[i].id,
          relayEnvironmentId: envs[i].relayEnvironmentId,
          label: envs[i].label,
          hostUrl: envs[i].hostUrl,
          accessToken: envs[i].accessToken,
          tokenType: envs[i].tokenType,
          connectionMethod: envs[i].connectionMethod,
          enabled: envs[i].enabled,
          prRouting: envs[i].prRouting,
          osName: envs[i].osName,
          homeDirectory: envs[i].homeDirectory,
          routes: savedRoutes
        });
      }
      this.pref.putSync(SettingsStore.KEY_ENVS, JSON.stringify(persisted));
      this.pref.putSync(SettingsStore.KEY_ACTIVE_ENV, activeEnvId);
      this.pref.flush();
    } catch (_e) {}
  }

  loadActiveEnvId(): string {
    if (this.pref === null) {
      return '';
    }
    try {
      return this.pref.getSync(SettingsStore.KEY_ACTIVE_ENV, '') as string;
    } catch (_e) {
      return '';
    }
  }

  loadCloudAccount(): CloudAccountState {
    const state = new CloudAccountState();
    if (this.pref === null) {
      return state;
    }
    try {
      const raw = this.pref.getSync(SettingsStore.KEY_CLOUD_ACCOUNT, '') as string;
      if (raw.length > 0) {
        const dto = JSON.parse(raw) as SavedCloudAccountDto;
        state.isSignedIn = dto.isSignedIn === true;
        state.userId = dto.userId || '';
        state.email = dto.email || '';
        state.displayName = dto.displayName || '';
        state.avatarUrl = dto.avatarUrl || '';
        state.sessionId = dto.sessionId || '';
        state.relayJwt = dto.relayJwt || '';
        state.clerkClientToken = dto.clerkClientToken || '';
        state.relayUrl = dto.relayUrl || 'https://relay.t3.codes';
      }
    } catch (_e) {}
    return state;
  }

  saveCloudAccount(account: CloudAccountState): void {
    if (this.pref === null) {
      return;
    }
    try {
      const dto: SavedCloudAccountDto = {
        isSignedIn: account.isSignedIn,
        userId: account.userId,
        email: account.email,
        displayName: account.displayName,
        avatarUrl: account.avatarUrl,
        sessionId: account.sessionId,
        relayJwt: account.relayJwt,
        clerkClientToken: account.clerkClientToken,
        relayUrl: account.relayUrl
      };
      this.pref.putSync(SettingsStore.KEY_CLOUD_ACCOUNT, JSON.stringify(dto));
      this.pref.flush();
    } catch (_e) {}
  }

  loadDpopKeyPair(): PersistedDpopKeyPair | null {
    if (this.pref === null) {
      return null;
    }
    try {
      const raw = this.pref.getSync(SettingsStore.KEY_DPOP_KEYPAIR, '') as string;
      if (raw.length > 0) {
        const parsed = JSON.parse(raw) as PersistedDpopKeyPair;
        if (parsed.pubBase64 && parsed.priBase64) {
          return parsed;
        }
      }
    } catch (_e) {}
    return null;
  }

  saveDpopKeyPair(pair: PersistedDpopKeyPair): void {
    if (this.pref === null) {
      return;
    }
    try {
      this.pref.putSync(SettingsStore.KEY_DPOP_KEYPAIR, JSON.stringify(pair));
      this.pref.flush();
    } catch (_e) {}
  }

  loadDrafts(): Map<string, string> {
    const out = new Map<string, string>();
    if (this.pref === null) {
      return out;
    }
    try {
      const raw = this.pref.getSync(SettingsStore.KEY_DRAFTS, '') as string;
      if (raw.length > 0) {
        const parsed = JSON.parse(raw) as Record<string, Object>;
        const keys = Object.keys(parsed);
        for (let i = 0; i < keys.length; i++) {
          const val = parsed[keys[i]];
          if (typeof val === 'string' && val.length > 0) {
            out.set(keys[i], val);
          }
        }
      }
    } catch (_e) {}
    return out;
  }

  saveDrafts(drafts: Map<string, string>): void {
    if (this.pref === null) {
      return;
    }
    try {
      const entries: Array<[string, string]> = [];
      drafts.forEach((value: string, key: string) => {
        if (value.length > 0) {
          entries.push([key, value]);
        }
      });
      // Persist the MOST RECENT 80 drafts (tail of Map insertion order) so drafts never stop saving past #80
      const start = entries.length > 80 ? entries.length - 80 : 0;
      const obj: Record<string, string> = {};
      for (let i = start; i < entries.length; i++) {
        obj[entries[i][0]] = entries[i][1];
      }
      this.pref.putSync(SettingsStore.KEY_DRAFTS, JSON.stringify(obj));
      this.pref.flush();
    } catch (_e) {}
  }

  loadShellCache(envId: string): string {
    if (this.pref === null || envId.length === 0) {
      return '';
    }
    try {
      return this.pref.getSync(`${SettingsStore.KEY_SHELL_CACHE_PREFIX}${envId}`, '') as string;
    } catch (_e) {
      return '';
    }
  }

  saveShellCache(envId: string, jsonPayload: string): void {
    if (this.pref === null || envId.length === 0 || jsonPayload.length === 0 || jsonPayload.length > 262144) {
      return;
    }
    try {
      this.pref.putSync(`${SettingsStore.KEY_SHELL_CACHE_PREFIX}${envId}`, jsonPayload);
      this.pref.flush();
    } catch (_e) {}
  }

  deleteShellCache(envId: string): void {
    if (this.pref === null || envId.length === 0) {
      return;
    }
    try {
      this.pref.deleteSync(`${SettingsStore.KEY_SHELL_CACHE_PREFIX}${envId}`);
      this.pref.flush();
    } catch (_e) {}
  }
}
