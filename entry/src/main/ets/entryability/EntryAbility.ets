import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { display, KeyboardAvoidMode, window } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { motion } from '@kit.MultimodalAwarenessKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppLifecycleState } from '../common/AppLifecycleState';
import { FoldStatusName } from '../common/BreakpointSystem';
import { I18n } from '../common/I18n';
import { HoldingHandState, WindowInsets } from '../components/WindowInsets';
import { T3AppStore } from '../store/T3AppStore';

const DOMAIN = 0x0003;
const TAG = 'MollyT3Ability';

export default class EntryAbility extends UIAbility {
  private mainWindow: window.Window | null = null;
  private avoidAreaCallback: ((data: window.AvoidAreaOptions) => void) | null = null;
  private windowSizeCallback: ((size: window.Size) => void) | null = null;
  private pendingDeepLink: string = '';
  private pendingNotifyThreadId: string = '';
  private pendingNotifyEnvId: string = '';
  private foldListenerBound: boolean = false;
  private holdingHandBound: boolean = false;
  private operatingHandBound: boolean = false;
  private handDebounceTimer: number = -1;
  private deferredInitTimer: number = -1;
  private handInitTimer: number = -1;
  private latestHoldingState: HoldingHandState = 'unknown';
  private lastAppliedAppColorMode: ConfigurationConstant.ColorMode | null = null;
  private destroyed: boolean = false;

  private foldStatusCb: (status: display.FoldStatus) => void = (status: display.FoldStatus) => {
    if (this.destroyed) {
      return;
    }
    const insets = WindowInsets.connect();
    insets.updateFoldStatus(this.mapFoldStatus(status));
    if (this.mainWindow) {
      this.refreshFoldCrease(this.mainWindow, insets);
    }
  };

  private holdingHandCb: (status: motion.HoldingHandStatus) => void = (status: motion.HoldingHandStatus) => {
    if (this.destroyed || !this.canUseMotionAwareness() || !T3AppStore.instance().settings.handAdaptive) {
      return;
    }
    const mapped = this.mapHoldingHand(status);
    this.latestHoldingState = mapped;
    this.scheduleHandUpdate(mapped, 340);
  };

  private operatingHandCb: (status: motion.OperatingHandStatus) => void = (status: motion.OperatingHandStatus) => {
    if (this.destroyed || !this.canUseMotionAwareness() || !T3AppStore.instance().settings.handAdaptive) {
      return;
    }
    if (this.latestHoldingState === 'left' || this.latestHoldingState === 'right') {
      return;
    }
    const mapped = this.mapOperatingHand(status);
    if (mapped === 'left' || mapped === 'right') {
      this.scheduleHandUpdate(mapped, 280);
    }
  };

  onCreate(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onCreate');
    this.pendingDeepLink = this.extractDeepLink(want);
    this.captureNotificationTarget(want);
    T3AppStore.instance().initFast(this.context);
    T3AppStore.instance().setThemeChangeListener((dark: boolean) => {
      this.applyApplicationColorMode(T3AppStore.instance().settings.appearance);
      this.applySystemBarColors(dark);
    });
    T3AppStore.instance().setHandAdaptiveListener((enabled: boolean) => {
      if (enabled) {
        this.scheduleHandObserverBind();
      } else {
        if (this.handInitTimer !== -1) {
          clearTimeout(this.handInitTimer);
          this.handInitTimer = -1;
        }
        this.unbindHandGestureObservers();
      }
    });
    this.syncColorMode(this.context.config.colorMode);
  }

  private scheduleDeferredInit(): void {
    if (this.destroyed || this.deferredInitTimer !== -1) {
      return;
    }
    this.deferredInitTimer = setTimeout(() => {
      this.deferredInitTimer = -1;
      if (this.destroyed) {
        return;
      }
      T3AppStore.instance().initDeferred().then(() => {
        if (this.destroyed) {
          return;
        }
        const store = T3AppStore.instance();
        if (this.pendingDeepLink.length > 0) {
          const uri = this.pendingDeepLink;
          this.pendingDeepLink = '';
          if (!store.privacyAccepted) {
            hilog.info(DOMAIN, TAG, 'Deferring deep link until privacy consent is accepted');
          }
          store.handleDeepLink(uri);
        }
        if (this.pendingNotifyThreadId.length > 0) {
          const tid = this.pendingNotifyThreadId;
          const eid = this.pendingNotifyEnvId;
          this.pendingNotifyThreadId = '';
          this.pendingNotifyEnvId = '';
          if (!store.privacyAccepted) {
            hilog.info(DOMAIN, TAG, 'Deferring notification target until privacy consent is accepted');
          }
          store.openThreadFromNotification(tid, eid);
        }
        this.syncColorMode(this.context.config.colorMode);
      }).catch((err: Error) => {
        hilog.error(DOMAIN, TAG, 'Deferred init failed: %{public}s', err.message);
      });
    }, 0);
  }

  onNewWant(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    const store = T3AppStore.instance();
    const prevNotifyTid = this.pendingNotifyThreadId;
    this.captureNotificationTarget(want);
    if (this.pendingNotifyThreadId.length > 0 && this.pendingNotifyThreadId !== prevNotifyTid) {
      if (store.ready) {
        const tid = this.pendingNotifyThreadId;
        const eid = this.pendingNotifyEnvId;
        this.pendingNotifyThreadId = '';
        this.pendingNotifyEnvId = '';
        if (!store.privacyAccepted) {
          hilog.info(DOMAIN, TAG, 'Deferring onNewWant notification target until privacy consent');
        }
        store.openThreadFromNotification(tid, eid);
      }
      return;
    }
    const deepLink = this.extractDeepLink(want);
    if (deepLink.length > 0) {
      if (store.ready) {
        if (!store.privacyAccepted) {
          hilog.info(DOMAIN, TAG, 'Deferring onNewWant deep link until privacy consent');
        }
        store.handleDeepLink(deepLink);
      } else {
        this.pendingDeepLink = deepLink;
      }
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    const isDark = T3AppStore.instance().isDark;
    try {
      const preWin = windowStage.getMainWindowSync();
      this.mainWindow = preWin;
      preWin.setWindowLayoutFullScreen(true).catch((_e: Error) => {});
      try {
        preWin.setWindowBackgroundColor(isDark ? '#0A0A0A' : '#FCFCFC');
      } catch (_bgErr) {}
      this.applySystemBarColors(isDark);
    } catch (_preErr) {}

    windowStage.loadContent('pages/Index', (err) => {
      if (err && err.code) {
        hilog.error(DOMAIN, TAG, 'Failed to load pages/Index: %{public}s', JSON.stringify(err));
        return;
      }
      try {
        const win = windowStage.getMainWindowSync();
        this.configureImmersiveWindow(win);
      } catch (_syncErr) {
        windowStage.getMainWindow().then((win: window.Window) => {
          if (!this.destroyed) {
            this.configureImmersiveWindow(win);
          }
        }).catch((_e: Error) => {});
      }
      this.scheduleDeferredInit();
    });
  }

  onWindowStageDestroy(): void {
    this.clearTimers();
    this.unbindWindowListeners();
    this.mainWindow = null;
    this.unbindFoldDisplayObserver();
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    this.syncColorMode(newConfig.colorMode, false);
    const store = T3AppStore.instance();
    if (store.settings.language === 'system') {
      I18n.setLanguage('system');
      const nextLang = I18n.language();
      if (store.language !== nextLang) {
        store.language = nextLang;
      }
    }
  }

  onForeground(): void {
    AppLifecycleState.connect().inBackground = false;
    T3AppStore.instance().onAppForeground();
    if (this.mainWindow !== null) {
      this.scheduleHandObserverBind();
    }
  }

  onBackground(): void {
    AppLifecycleState.connect().inBackground = true;
    T3AppStore.instance().onAppBackground();
    if (this.handInitTimer !== -1) {
      clearTimeout(this.handInitTimer);
      this.handInitTimer = -1;
    }
    this.unbindHandGestureObservers();
  }

  onDestroy(): void {
    this.destroyed = true;
    this.clearTimers();
    this.unbindWindowListeners();
    this.mainWindow = null;
    this.unbindHandGestureObservers();
    this.unbindFoldDisplayObserver();
    T3AppStore.instance().setThemeChangeListener(null);
    T3AppStore.instance().setHandAdaptiveListener(null);
    T3AppStore.instance().destroy();
  }

  private clearTimers(): void {
    if (this.deferredInitTimer !== -1) {
      clearTimeout(this.deferredInitTimer);
      this.deferredInitTimer = -1;
    }
    if (this.handInitTimer !== -1) {
      clearTimeout(this.handInitTimer);
      this.handInitTimer = -1;
    }
    if (this.handDebounceTimer !== -1) {
      clearTimeout(this.handDebounceTimer);
      this.handDebounceTimer = -1;
    }
  }

  private canUseMotionAwareness(): boolean {
    try {
      return deviceInfo.deviceType === 'phone' &&
        deviceInfo.sdkApiVersion >= 20 &&
        canIUse('SystemCapability.MultimodalAwareness.Motion');
    } catch (_e) {
      return false;
    }
  }

  private scheduleHandObserverBind(): void {
    if (
      this.destroyed ||
      !T3AppStore.instance().privacyAccepted ||
      !T3AppStore.instance().settings.handAdaptive ||
      !this.canUseMotionAwareness() ||
      (this.holdingHandBound && this.operatingHandBound)
    ) {
      return;
    }
    if (this.handInitTimer !== -1) {
      clearTimeout(this.handInitTimer);
    }
    this.handInitTimer = setTimeout(() => {
      this.handInitTimer = -1;
      if (!this.destroyed && T3AppStore.instance().privacyAccepted && this.canUseMotionAwareness()) {
        this.bindHandGestureObservers();
      }
    }, 180);
  }

  private mapHoldingHand(status: motion.HoldingHandStatus): HoldingHandState {
    try {
      if (status === motion.HoldingHandStatus.LEFT_HAND_HELD) {
        return 'left';
      }
      if (status === motion.HoldingHandStatus.RIGHT_HAND_HELD) {
        return 'right';
      }
      if (status === motion.HoldingHandStatus.BOTH_HANDS_HELD) {
        return 'both';
      }
      if (status === motion.HoldingHandStatus.NOT_HELD) {
        return 'none';
      }
    } catch (_e) {}
    return 'unknown';
  }

  private mapOperatingHand(status: motion.OperatingHandStatus): HoldingHandState {
    try {
      if (status === motion.OperatingHandStatus.LEFT_HAND_OPERATED) {
        return 'left';
      }
      if (status === motion.OperatingHandStatus.RIGHT_HAND_OPERATED) {
        return 'right';
      }
    } catch (_e) {}
    return 'unknown';
  }

  private scheduleHandUpdate(nextState: HoldingHandState, delayMs: number): void {
    if (this.handDebounceTimer !== -1) {
      clearTimeout(this.handDebounceTimer);
      this.handDebounceTimer = -1;
    }
    if (this.destroyed) {
      return;
    }
    if (nextState !== 'left' && nextState !== 'right') {
      WindowInsets.connect().updateHoldingHand(nextState);
      return;
    }
    this.handDebounceTimer = setTimeout(() => {
      this.handDebounceTimer = -1;
      if (!this.destroyed) {
        WindowInsets.connect().updateHoldingHand(nextState);
      }
    }, delayMs);
  }

  private bindHandGestureObservers(): void {
    if (
      this.destroyed ||
      !T3AppStore.instance().privacyAccepted ||
      !this.canUseMotionAwareness() ||
      !T3AppStore.instance().settings.handAdaptive
    ) {
      return;
    }
    try {
      const recent = this.mapOperatingHand(motion.getRecentOperatingHandStatus());
      if (recent === 'left' || recent === 'right') {
        WindowInsets.connect().updateHoldingHand(recent);
      }
    } catch (_e) {}

    if (!this.holdingHandBound) {
      try {
        motion.on('holdingHandChanged', this.holdingHandCb);
        this.holdingHandBound = true;
      } catch (_e) {}
    }
    if (!this.operatingHandBound) {
      try {
        motion.on('operatingHandChanged', this.operatingHandCb);
        this.operatingHandBound = true;
      } catch (_e) {}
    }
  }

  private unbindHandGestureObservers(): void {
    if (this.handDebounceTimer !== -1) {
      clearTimeout(this.handDebounceTimer);
      this.handDebounceTimer = -1;
    }
    this.latestHoldingState = 'unknown';
    if (this.holdingHandBound) {
      try {
        motion.off('holdingHandChanged', this.holdingHandCb);
      } catch (_e) {}
      this.holdingHandBound = false;
    }
    if (this.operatingHandBound) {
      try {
        motion.off('operatingHandChanged', this.operatingHandCb);
      } catch (_e) {}
      this.operatingHandBound = false;
    }
  }

  private mapFoldStatus(status: display.FoldStatus): FoldStatusName {
    if (status === display.FoldStatus.FOLD_STATUS_EXPANDED) {
      return 'expanded';
    }
    if (status === display.FoldStatus.FOLD_STATUS_HALF_FOLDED) {
      return 'halfFolded';
    }
    if (status === display.FoldStatus.FOLD_STATUS_FOLDED) {
      return 'folded';
    }
    return 'unknown';
  }

  private refreshFoldCrease(win: window.Window, insets: WindowInsets): void {
    try {
      if (!display.isFoldable()) {
        return;
      }
      const uiContext = win.getUIContext();
      const region = display.getCurrentFoldCreaseRegion();
      if (region && region.creaseRects && region.creaseRects.length > 0) {
        const rect = region.creaseRects[0];
        const wVp = uiContext.px2vp(rect.width);
        const hVp = uiContext.px2vp(rect.height);
        const topVp = uiContext.px2vp(rect.top);
        insets.updateCreaseRegion(topVp, hVp, wVp > hVp && hVp > 0);
      }
    } catch (_e) {}
  }

  private bindFoldDisplayObserver(insets: WindowInsets): void {
    try {
      if (display.isFoldable()) {
        insets.updateFoldStatus(this.mapFoldStatus(display.getFoldStatus()));
        if (!this.foldListenerBound) {
          display.on('foldStatusChange', this.foldStatusCb);
          this.foldListenerBound = true;
        }
      }
    } catch (_e) {}
  }

  private unbindFoldDisplayObserver(): void {
    if (this.foldListenerBound) {
      try {
        display.off('foldStatusChange', this.foldStatusCb);
      } catch (_e) {}
      this.foldListenerBound = false;
    }
  }

  private captureNotificationTarget(want: Want): void {
    if (!want || !want.parameters) {
      return;
    }
    const rawTid = want.parameters['t3OpenThreadId'];
    const rawEid = want.parameters['t3OpenEnvId'];
    if (typeof rawTid === 'string' && rawTid.length > 0 && rawTid !== '__test_notification__') {
      this.pendingNotifyThreadId = rawTid;
      this.pendingNotifyEnvId = typeof rawEid === 'string' ? rawEid : '';
    }
  }

  private extractDeepLink(want: Want): string {
    if (want && want.uri && want.uri.length > 0) {
      const uri = want.uri.trim();
      const lower = uri.toLowerCase();
      if (
        lower.startsWith('t3code://') ||
        lower.startsWith('t3code-dev://') ||
        lower.startsWith('com.t3tools.t3code://') ||
        lower.startsWith('molly-t3://') ||
        lower.startsWith('https://t3.codes/')
      ) {
        return uri;
      }
    }
    return '';
  }

  private applyApplicationColorMode(pref: string): void {
    const target =
      pref === 'dark'
        ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK
        : (pref === 'light'
          ? ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT
          : ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    if (this.lastAppliedAppColorMode === target) {
      return;
    }
    this.lastAppliedAppColorMode = target;
    try {
      this.context.getApplicationContext().setColorMode(target);
    } catch (_e) {}
  }

  private syncColorMode(
    systemMode: ConfigurationConstant.ColorMode | undefined,
    syncAppColorMode: boolean = true
  ): void {
    const store = T3AppStore.instance();
    const pref = store.settings.appearance;
    if (syncAppColorMode) {
      this.applyApplicationColorMode(pref);
    }
    let isDark = true;
    if (pref === 'dark') {
      isDark = true;
    } else if (pref === 'light') {
      isDark = false;
    } else {
      if (systemMode === undefined || systemMode === ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET) {
        return;
      }
      isDark = systemMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    }
    store.isDark = isDark;
    this.applySystemBarColors(isDark);
  }

  private applySystemBarColors(isDark: boolean): void {
    if (!this.mainWindow) {
      return;
    }
    const props: window.SystemBarProperties = {
      statusBarColor: '#00000000',
      navigationBarColor: '#00000000',
      statusBarContentColor: isDark ? '#F5F5F7' : '#27272A',
      navigationBarContentColor: isDark ? '#F5F5F7' : '#27272A'
    };
    this.mainWindow.setWindowSystemBarProperties(props).catch((_e: Error) => {});
  }

  private unbindWindowListeners(): void {
    const win = this.mainWindow;
    if (win !== null) {
      if (this.avoidAreaCallback !== null) {
        try {
          win.off('avoidAreaChange', this.avoidAreaCallback);
        } catch (_e) {}
      }
      if (this.windowSizeCallback !== null) {
        try {
          win.off('windowSizeChange', this.windowSizeCallback);
        } catch (_e) {}
      }
    }
    this.avoidAreaCallback = null;
    this.windowSizeCallback = null;
  }

  private configureImmersiveWindow(win: window.Window): void {
    this.unbindWindowListeners();
    this.mainWindow = win;
    win.setWindowLayoutFullScreen(true).catch((_e: Error) => {});
    try {
      // Use RESIZE mode so the thread header & side rail stay pinned below the status bar when the keyboard opens
      win.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
    } catch (_kbErr) {}

    const insets = WindowInsets.connect();
    this.bindFoldDisplayObserver(insets);
    this.refreshWindowMetrics(win, insets);
    this.syncColorMode(this.context.config.colorMode);
    this.scheduleHandObserverBind();

    this.avoidAreaCallback = (data: window.AvoidAreaOptions) => {
      if (this.destroyed || this.mainWindow !== win) {
        return;
      }
      try {
        const uiContext = win.getUIContext();
        if (data.type === window.AvoidAreaType.TYPE_SYSTEM) {
          insets.statusBarVp = Math.max(0, uiContext.px2vp(data.area.topRect.height));
        } else if (data.type === window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR) {
          insets.navBarVp = Math.max(0, uiContext.px2vp(data.area.bottomRect.height));
        } else if (data.type === window.AvoidAreaType.TYPE_CUTOUT) {
          insets.updateHorizontalCutouts(
            uiContext.px2vp(data.area.leftRect.width),
            uiContext.px2vp(data.area.rightRect.width)
          );
        } else if (data.type === window.AvoidAreaType.TYPE_KEYBOARD) {
          insets.updateKeyboardHeight(uiContext.px2vp(data.area.bottomRect.height));
        }
      } catch (_err) {}
    };
    try {
      win.on('avoidAreaChange', this.avoidAreaCallback);
    } catch (_err) {
      this.avoidAreaCallback = null;
    }

    this.windowSizeCallback = (size: window.Size) => {
      if (this.destroyed || this.mainWindow !== win) {
        return;
      }
      try {
        const uiContext = win.getUIContext();
        insets.updateSize(uiContext.px2vp(size.width), uiContext.px2vp(size.height));
        this.refreshCutoutInsets(win, insets);
        this.refreshFoldCrease(win, insets);
      } catch (_err) {}
    };
    try {
      win.on('windowSizeChange', this.windowSizeCallback);
    } catch (_err) {
      this.windowSizeCallback = null;
    }
  }

  private refreshCutoutInsets(win: window.Window, insets: WindowInsets): void {
    try {
      const uiContext = win.getUIContext();
      const cutout = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT);
      insets.updateHorizontalCutouts(
        uiContext.px2vp(cutout.leftRect.width),
        uiContext.px2vp(cutout.rightRect.width)
      );
    } catch (_err) {}
  }

  private refreshWindowMetrics(win: window.Window, insets: WindowInsets): void {
    try {
      const uiContext = win.getUIContext();
      const props = win.getWindowProperties();
      const rect = props.windowRect;
      insets.updateSize(uiContext.px2vp(rect.width), uiContext.px2vp(rect.height));

      const sysArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      insets.statusBarVp = Math.max(0, uiContext.px2vp(sysArea.topRect.height));

      const navArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      insets.navBarVp = Math.max(0, uiContext.px2vp(navArea.bottomRect.height));

      const kbArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_KEYBOARD);
      insets.updateKeyboardHeight(uiContext.px2vp(kbArea.bottomRect.height));

      this.refreshCutoutInsets(win, insets);
      this.refreshFoldCrease(win, insets);
    } catch (_err) {}
  }
}
