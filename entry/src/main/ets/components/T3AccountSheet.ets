import { webview } from '@kit.ArkWeb';
import { I18n } from '../common/I18n';
import { MotionTokens } from '../common/MotionTokens';
import { ThemeTokens } from '../common/ThemeTokens';
import {
  CloudAccountState,
  RelayEnvironmentRecord,
  RelayHostRequestItem
} from '../model/T3Models';
import {
  OAuthStrategy,
  T3_CLERK_FAPI_BASE,
  T3_CLERK_JWT_TEMPLATE,
  T3_DEFAULT_RELAY_URL,
  T3_WEB_APP_URL
} from '../protocol/T3CloudClient';
import { T3AppStore } from '../store/T3AppStore';
import { WindowInsets } from './WindowInsets';

interface OAuthProviderOption {
  label: string;
  icon: Resource;
  monochrome: boolean;
  strategy: OAuthStrategy;
}

const OAUTH_PROVIDERS: OAuthProviderOption[] = [
  { label: 'Google', icon: $r('app.media.ic_oauth_google'), monochrome: false, strategy: 'oauth_google' },
  { label: 'Apple', icon: $r('app.media.ic_oauth_apple'), monochrome: true, strategy: 'oauth_apple' },
  { label: 'GitHub', icon: $r('app.media.ic_oauth_github'), monochrome: true, strategy: 'oauth_github' },
  { label: 'Microsoft', icon: $r('app.media.ic_oauth_microsoft'), monochrome: false, strategy: 'oauth_microsoft' }
];

function isStrictOAuthCallbackUrl(reqUrl: string): boolean {
  if (!reqUrl || reqUrl.length === 0) {
    return false;
  }
  if (reqUrl.startsWith('com.t3tools.t3code://') || reqUrl.startsWith('t3code://')) {
    return true;
  }
  if (reqUrl.indexOf('rotating_token_nonce=') >= 0) {
    const host = reqUrl.replace(/^https?:\/\//i, '').split(/[/:?#]/)[0].toLowerCase();
    return host === 't3.codes' || host.endsWith('.t3.codes') || host === 'localhost' || host === '127.0.0.1';
  }
  return false;
}

@CustomDialog
struct OAuthPopupWebDialog {
  controller?: CustomDialogController;
  webController: webview.WebviewController = new webview.WebviewController();
  isDark: boolean = true;
  onPopupClosed?: () => void;
  onOAuthCallback?: (url: string) => void;
  private callbackHandled: boolean = false;

  private finish(): void {
    this.controller?.close();
    this.onPopupClosed?.();
  }

  build() {
    Column({ space: 8 }) {
      Row() {
        Text(I18n.text('第三方账号授权', 'OAuth Authorization'))
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(ThemeTokens.textPrimary(this.isDark))
          .layoutWeight(1)
        Button(I18n.text('完成', 'Done'))
          .height(30)
          .fontSize(12.5)
          .fontColor(ThemeTokens.prominentActionFg(this.isDark))
          .backgroundColor(ThemeTokens.prominentActionBg(this.isDark))
          .borderRadius(99)
          .onClick(() => this.finish())
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 10 })

      Web({ src: '', controller: this.webController })
        .width('100%')
        .layoutWeight(1)
        .javaScriptAccess(true)
        .domStorageAccess(true)
        .databaseAccess(true)
        .mixedMode(MixedMode.None)
        .onLoadIntercept((event) => {
          const reqUrl = event.data.getRequestUrl();
          if (isStrictOAuthCallbackUrl(reqUrl)) {
            if (!this.callbackHandled) {
              this.callbackHandled = true;
              this.controller?.close();
              this.onOAuthCallback?.(reqUrl);
            }
            return true;
          }
          return false;
        })
        .onWindowExit(() => this.finish())
    }
    .width('94%')
    .height('82%')
    .backgroundColor(ThemeTokens.drawerBg(this.isDark))
    .borderRadius(22)
    .border({ width: 0.7, color: ThemeTokens.borderColor(this.isDark) })
    .clip(true)
  }
}

/**
 * Editorial T3 Account & T3 Connect Sheet (unified with ConnectionsSheet & SettingsView):
 * - Native bottom sheet on phone (grabber handle + safe navBar inset) & centered modal on wide screens (>=680vp)
 * - Clean monochrome editorial surfaces (drawerBg / cardBg / groupedCardBg, zero heavy blur lag)
 * - Full Clerk Email / Password / OTP + 2x2 OAuth + ArkWeb Popup & Cookie session capture
 * - Grouped T3 Connect servers with live LAN auto-discovery, custom LAN IP direct connect, host approval & 2-step sign out
 */
@ComponentV2
export struct T3AccountSheet {
  @Param store: T3AppStore = T3AppStore.instance();
  @Param insets: WindowInsets = WindowInsets.connect();

  @Local showWebAuth: boolean = false;
  @Local emailInput: string = '';
  @Local secretInput: string = '';
  @Local signInStep: 'email' | 'password' | 'code' = 'email';
  @Local pendingSignInId: string = '';
  @Local pendingClientToken: string = '';
  @Local pendingEmailAddrId: string = '';
  @Local authBusy: boolean = false;
  @Local busyStrategy: string = '';
  @Local authError: string = '';
  @Local highlightedStrategies: OAuthStrategy[] = [];

  @Local confirmSignOut: boolean = false;
  @Local confirmDeleteAccount: boolean = false;
  @Local deletingAccount: boolean = false;
  @Local confirmUnlinkEnvId: string = '';
  @Local expandedLanEnvId: string = '';
  @Local manualLanInput: string = '';

  @Local webLoading: boolean = true;
  @Local webUrl: string = T3_WEB_APP_URL;
  @Local currentWebHost: string = 'app.t3.codes';
  @Local webAuthProviderLabel: string = '';
  @Local completingOAuthUi: boolean = false;

  private webController: webview.WebviewController = new webview.WebviewController();
  private webControllerAttached: boolean = false;
  private clerkPollTimer: number = -1;
  private capturingSession: boolean = false;
  private completingOAuthCallback: boolean = false;
  private popupDialogController: CustomDialogController | null = null;
  private isDestroyed: boolean = false;

  @Monitor('store.cloudAccount.isSignedIn')
  onCloudSignedInChanged(): void {
    if (this.store.cloudAccount.isSignedIn) {
      this.stopClerkWebPoll();
      this.webControllerAttached = false;
      this.completingOAuthCallback = false;
      this.completingOAuthUi = false;
      this.showWebAuth = false;
      this.authError = '';
      this.secretInput = '';
      this.signInStep = 'email';
      this.highlightedStrategies = [];
    }
  }

  aboutToAppear(): void {
    this.isDestroyed = false;
    this.store.setAccountSheetBackHandler(() => this.handleBackNavigation());
    try {
      webview.WebCookieManager.putAcceptCookieEnabled(true);
      webview.WebCookieManager.putAcceptThirdPartyCookieEnabled(true);
    } catch (_e) {}
    if (this.store.cloudAccount.isSignedIn && this.store.discoveredLanHosts.length === 0) {
      this.store.scanLanHosts(true);
    }
  }

  aboutToDisappear(): void {
    this.isDestroyed = true;
    this.store.setAccountSheetBackHandler(null);
    this.webControllerAttached = false;
    this.stopClerkWebPoll();
    if (this.popupDialogController !== null) {
      try {
        this.popupDialogController.close();
      } catch (_e) {}
      this.popupDialogController = null;
    }
    try {
      this.webController.stop();
    } catch (_e) {}
    try {
      webview.WebCookieManager.putAcceptThirdPartyCookieEnabled(false);
    } catch (_e) {}
  }

  private handleBackNavigation(): boolean {
    if (!this.store.cloudAccount.isSignedIn && this.showWebAuth) {
      try {
        if (this.webControllerAttached && this.webController.accessBackward()) {
          this.webController.backward();
          return true;
        }
      } catch (_e) {}
      this.exitWebAuth();
      return true;
    }
    if (!this.store.cloudAccount.isSignedIn && this.signInStep !== 'email') {
      this.resetEmailStep();
      return true;
    }
    return false;
  }

  private isWideLayout(): boolean {
    return this.insets.widthVp >= 680;
  }

  private closeSheet(): void {
    this.stopClerkWebPoll();
    this.webControllerAttached = false;
    this.completingOAuthCallback = false;
    this.store.showAccountSheet = false;
  }

  private extractHost(url: string): string {
    return url.replace(/^https?:\/\//i, '').split('/')[0] || 'app.t3.codes';
  }

  private isOAuthCallbackUrl(reqUrl: string): boolean {
    return isStrictOAuthCallbackUrl(reqUrl);
  }

  private handleInterceptedOAuthCallback(cbUrl: string): void {
    if (this.isDestroyed || this.completingOAuthCallback || this.store.cloudAccount.isSignedIn) {
      return;
    }
    this.completingOAuthCallback = true;
    this.completingOAuthUi = true;
    this.webLoading = true;
    this.stopClerkWebPoll();
    let clerkCookies = '';
    try {
      clerkCookies = webview.WebCookieManager.fetchCookieSync(T3_CLERK_FAPI_BASE) || '';
    } catch (_e) {}
    this.store.completeCloudOAuthCallback(cbUrl, clerkCookies).then((ok: boolean) => {
      if (this.isDestroyed) {
        return;
      }
      this.completingOAuthCallback = false;
      this.completingOAuthUi = false;
      this.webLoading = false;
      if (ok) {
        this.webControllerAttached = false;
        this.showWebAuth = false;
      } else {
        // Exit WebView back to the clean login sheet so the user can retry or switch provider cleanly
        this.webControllerAttached = false;
        MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
          this.showWebAuth = false;
        });
      }
    }).catch((_e: Error) => {
      if (!this.isDestroyed) {
        this.completingOAuthCallback = false;
        this.completingOAuthUi = false;
        this.webLoading = false;
      }
    });
  }

  private openWebOAuthUrl(targetUrl: string, providerLabel: string = ''): void {
    this.webUrl = targetUrl;
    this.webAuthProviderLabel = providerLabel;
    this.currentWebHost = this.extractHost(targetUrl);
    this.webLoading = true;
    this.completingOAuthCallback = false;
    this.completingOAuthUi = false;
    MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
      this.showWebAuth = true;
    });
    if (this.webControllerAttached) {
      try {
        this.webController.loadUrl(targetUrl);
      } catch (_e) {}
    }
    this.startClerkWebPoll();
  }

  private exitWebAuth(): void {
    this.stopClerkWebPoll();
    this.webControllerAttached = false;
    this.completingOAuthCallback = false;
    this.completingOAuthUi = false;
    this.webAuthProviderLabel = '';
    MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
      this.showWebAuth = false;
    });
  }

  private providerDisplayName(strategy: OAuthStrategy): string {
    for (let i = 0; i < OAUTH_PROVIDERS.length; i++) {
      if (OAUTH_PROVIDERS[i].strategy === strategy) {
        return OAUTH_PROVIDERS[i].label;
      }
    }
    return '';
  }

  private isStrategyHighlighted(strategy: OAuthStrategy): boolean {
    for (let i = 0; i < this.highlightedStrategies.length; i++) {
      if (this.highlightedStrategies[i] === strategy) {
        return true;
      }
    }
    return false;
  }

  private async launchOAuthProvider(strategy: OAuthStrategy): Promise<void> {
    if (this.authBusy) return;
    this.authBusy = true;
    this.busyStrategy = strategy;
    this.authError = '';
    const providerName = this.providerDisplayName(strategy);
    try {
      const res = await this.store.startCloudOAuth(strategy);
      if (this.isDestroyed) return;
      if (res.ok && res.redirectUrl.length > 0) {
        // RFC 8252 / Google OAuth compliant: launch third-party OAuth in the system browser
        // and return seamlessly via the registered `com.t3tools.t3code://callback` deep link.
        this.store.openExternalUrl(res.redirectUrl);
        this.store.showToast(
          I18n.text(
            `已在系统浏览器中打开 ${providerName} 授权，完成后自动返回`,
            `Opened ${providerName} sign-in in system browser — returns automatically`
          )
        );
      } else {
        this.authError = res.errorMessage || I18n.text('无法发起第三方授权，请稍后重试', 'Could not start OAuth sign-in — please try again');
      }
    } finally {
      if (!this.isDestroyed) {
        this.authBusy = false;
        this.busyStrategy = '';
      }
    }
  }

  private startClerkWebPoll(): void {
    this.stopClerkWebPoll();
    this.clerkPollTimer = setInterval(() => {
      if (this.isDestroyed || !this.showWebAuth || this.store.cloudAccount.isSignedIn) {
        this.stopClerkWebPoll();
        return;
      }
      this.probeWebAuthSession(false);
    }, 1500);
  }

  private stopClerkWebPoll(): void {
    if (this.clerkPollTimer !== -1) {
      clearInterval(this.clerkPollTimer);
      this.clerkPollTimer = -1;
    }
  }

  private async probeWebAuthSession(manualTrigger: boolean): Promise<void> {
    if (this.isDestroyed || this.capturingSession || this.store.cloudAccount.isSignedIn) return;
    this.capturingSession = true;
    try {
      // Layer 1: Native CookieManager inspection on clerk.t3.codes
      try {
        const clerkCookies = webview.WebCookieManager.fetchCookieSync(T3_CLERK_FAPI_BASE);
        if (clerkCookies && clerkCookies.indexOf('__client=') >= 0) {
          if (await this.store.captureAccountFromWebCookie(clerkCookies)) {
            this.stopClerkWebPoll();
            this.showWebAuth = false;
            return;
          }
        }
      } catch (_e) {}

      // Layer 2: JS probe via window.Clerk
      if (this.webControllerAttached) {
        const probeJs =
          `(async function(){try{var c=window.Clerk;if(c&&c.loaded&&c.session&&c.user){` +
          `var jwt="";try{jwt=await c.session.getToken({template:"${T3_CLERK_JWT_TEMPLATE}"})||"";}catch(e){try{jwt=await c.session.getToken()||"";}catch(e2){}}` +
          `var u=c.user;var email=(u.primaryEmailAddress&&u.primaryEmailAddress.emailAddress)||"";` +
          `var name=((u.firstName||"")+" "+(u.lastName||"")).trim()||u.username||email;` +
          `return JSON.stringify({userId:u.id||"",email:email,displayName:name,avatarUrl:u.imageUrl||"",sessionId:c.session.id||"",relayJwt:jwt});` +
          `}return "";}catch(err){return "";}})()`;
        try {
          const raw = await this.webController.runJavaScript(probeJs);
          if (this.handleClerkProbeResult(raw)) {
            this.showWebAuth = false;
            return;
          }
        } catch (_e) {}
      }

      if (manualTrigger) {
        this.store.showToast(
          I18n.text('尚未检测到已完成的登录会话，请先在网页内完成授权', 'No signed-in session yet — finish sign-in in the page first')
        );
      }
    } finally {
      this.capturingSession = false;
    }
  }

  private handleClerkProbeResult(raw: string): boolean {
    if (!raw || raw.length < 4 || raw === '""' || raw === 'null') return false;
    let decoded = raw;
    try {
      const first = JSON.parse(raw) as Object;
      if (typeof first === 'string') decoded = first;
    } catch (_e) {}
    try {
      const obj = JSON.parse(decoded) as Record<string, Object>;
      const userId = typeof obj['userId'] === 'string' ? (obj['userId'] as string) : '';
      const relayJwt = typeof obj['relayJwt'] === 'string' ? (obj['relayJwt'] as string) : '';
      if (userId.length === 0 || relayJwt.length === 0) return false;
      this.stopClerkWebPoll();
      const acct = new CloudAccountState();
      acct.isSignedIn = true;
      acct.userId = userId;
      acct.email = typeof obj['email'] === 'string' ? (obj['email'] as string) : '';
      acct.displayName = typeof obj['displayName'] === 'string' ? (obj['displayName'] as string) : acct.email;
      acct.avatarUrl = typeof obj['avatarUrl'] === 'string' ? (obj['avatarUrl'] as string) : '';
      acct.sessionId = typeof obj['sessionId'] === 'string' ? (obj['sessionId'] as string) : '';
      acct.relayJwt = relayJwt;
      acct.relayUrl = T3_DEFAULT_RELAY_URL;
      // Preserve __client cookie token if present so ensureFreshRelayJwt can renew after 60s expiry
      try {
        const cookies = webview.WebCookieManager.fetchCookieSync(T3_CLERK_FAPI_BASE);
        if (cookies) {
          const parts = cookies.split(';');
          for (let i = 0; i < parts.length; i++) {
            const p = parts[i].trim();
            if (p.startsWith('__client=')) {
              acct.clerkClientToken = p.substring('__client='.length).trim();
              break;
            }
          }
        }
      } catch (_e) {}
      this.store.completeCloudSignIn(acct);
      return true;
    } catch (_e) {
      return false;
    }
  }

  private async submitNativeEmail(): Promise<void> {
    if (this.emailInput.trim().length === 0 || this.authBusy) return;
    this.authBusy = true;
    this.authError = '';
    this.highlightedStrategies = [];
    try {
      const res = await this.store.startCloudEmailSignIn(this.emailInput);
      if (this.isDestroyed) return;
      if (res.errorMessage.length > 0) {
        this.authError = res.errorMessage;
        return;
      }
      if (!res.supportsPassword && !res.supportsEmailCode) {
        this.highlightedStrategies = res.supportedOAuthStrategies.slice();
        const names: string[] = [];
        for (let i = 0; i < res.supportedOAuthStrategies.length; i++) {
          const n = this.providerDisplayName(res.supportedOAuthStrategies[i]);
          if (n.length > 0) {
            names.push(n);
          }
        }
        const providerHint = names.length > 0 ? names.join(' / ') : I18n.text('上方第三方账号', 'a provider above');
        this.authError = I18n.text(
          `该邮箱绑定了第三方登录，请直接点击 ${providerHint} 继续`,
          `This email uses social sign-in — continue with ${providerHint} above`
        );
        return;
      }
      this.pendingSignInId = res.signInId;
      this.pendingClientToken = res.clientToken;
      this.pendingEmailAddrId = res.emailAddressId;
      MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
        this.signInStep = res.supportsPassword ? 'password' : 'code';
      });
      if (!res.supportsPassword) {
        this.store.showToast(I18n.text('验证码已发送至邮箱', 'Verification code sent to email'));
      }
    } finally {
      if (!this.isDestroyed) this.authBusy = false;
    }
  }

  private async submitNativeSecret(): Promise<void> {
    if (this.secretInput.trim().length === 0 || this.authBusy) return;
    this.authBusy = true;
    this.authError = '';
    try {
      const strategy = this.signInStep === 'password' ? 'password' : 'email_code';
      const err = await this.store.verifyCloudSignInFactor(
        this.pendingSignInId,
        strategy,
        this.secretInput,
        this.pendingClientToken
      );
      if (this.isDestroyed) return;
      if (err.length > 0) {
        this.authError = err;
      } else {
        this.resetEmailStep();
      }
    } finally {
      if (!this.isDestroyed) this.authBusy = false;
    }
  }

  private resetEmailStep(): void {
    MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
      this.secretInput = '';
      this.authError = '';
      this.signInStep = 'email';
    });
  }

  private avatarInitials(): string {
    const name = this.store.cloudAccount.displayName || this.store.cloudAccount.email || 'T3';
    return name.substring(0, 2).toUpperCase();
  }

  private relayStatusColor(rec: RelayEnvironmentRecord): string {
    if (rec.discoveredLanUrl.length > 0 || rec.onlineStatus === 'online') {
      return ThemeTokens.successText(this.store.isDark);
    }
    if (rec.onlineStatus === 'checking') return ThemeTokens.warningText(this.store.isDark);
    return ThemeTokens.textTertiary(this.store.isDark);
  }

  private relayStatusBadge(rec: RelayEnvironmentRecord): string {
    if (rec.discoveredLanUrl.length > 0) return I18n.text('局域网', 'LAN');
    if (rec.onlineStatus === 'online') return I18n.text('在线', 'Online');
    if (rec.onlineStatus === 'checking') return I18n.text('检测中', 'Checking');
    return I18n.text('离线', 'Offline');
  }

  private relayStatusBadgeBg(rec: RelayEnvironmentRecord): string {
    if (rec.discoveredLanUrl.length > 0 || rec.onlineStatus === 'online') {
      return ThemeTokens.successBg(this.store.isDark);
    }
    if (rec.onlineStatus === 'checking') return ThemeTokens.warningBg(this.store.isDark);
    return ThemeTokens.groupedCardBg(this.store.isDark);
  }

  private relaySubtitle(rec: RelayEnvironmentRecord): string {
    if (rec.discoveredLanUrl.length > 0) {
      return rec.discoveredLanUrl.replace(/^https?:\/\//i, '');
    }
    if (rec.providerKind === 'manual' && rec.httpBaseUrl.length > 0) {
      return rec.httpBaseUrl.replace(/^https?:\/\//i, '');
    }
    if (rec.onlineStatus === 'online') {
      return rec.osName.length > 0 ? `T3 Connect · ${rec.osName}` : I18n.text('T3 Connect 云端就绪', 'Ready via T3 Connect');
    }
    if (rec.onlineStatus === 'checking') {
      return I18n.text('正在检测连通性…', 'Checking reachability…');
    }
    if (rec.offlineReason === 'tunnel_released') {
      return I18n.text('云端隧道未开启 · 可改用局域网直连', 'Cloud tunnel off · Use LAN Direct');
    }
    return I18n.text('云端暂离线 · 局域网内可直接连接', 'Offline via cloud · Connect on LAN');
  }

  private suggestedLanUrl(rec: RelayEnvironmentRecord): string {
    if (rec.discoveredLanUrl.length > 0) return rec.discoveredLanUrl;
    if (this.store.localDeviceIp.length > 0) {
      const prefix = this.store.localDeviceIp.split('.').slice(0, 3).join('.');
      if (prefix.length > 0) return `http://${prefix}.`;
    }
    return '';
  }

  private async resendOrSwitchToEmailCode(): Promise<void> {
    if (this.authBusy || this.pendingSignInId.length === 0 || this.pendingEmailAddrId.length === 0) {
      return;
    }
    this.authBusy = true;
    this.authError = '';
    this.secretInput = '';
    this.signInStep = 'code';
    try {
      const prep = await this.store.sendCloudEmailOtp(
        this.pendingSignInId,
        this.pendingEmailAddrId,
        this.pendingClientToken
      );
      if (this.isDestroyed) return;
      if (prep.clientToken.length > 0) {
        this.pendingClientToken = prep.clientToken;
      }
      if (!prep.ok && prep.errorMessage.length > 0) {
        this.authError = prep.errorMessage;
      }
    } finally {
      if (!this.isDestroyed) this.authBusy = false;
    }
  }

  @Builder
  private sectionLabel(text: string) {
    Text(text)
      .fontSize(12)
      .fontWeight(600)
      .fontColor(ThemeTokens.textTertiary(this.store.isDark))
      .padding({ left: 6 })
      .width('100%')
  }

  @Builder
  private oauthProviderTile(opt: OAuthProviderOption) {
    Row({ space: 9 }) {
      if (this.busyStrategy === opt.strategy) {
        LoadingProgress()
          .width(17)
          .height(17)
          .color(ThemeTokens.textPrimary(this.store.isDark))
      } else if (opt.monochrome) {
        Image(opt.icon)
          .width(18)
          .height(18)
          .objectFit(ImageFit.Contain)
          .fillColor(ThemeTokens.textPrimary(this.store.isDark))
      } else {
        Image(opt.icon)
          .width(18)
          .height(18)
          .objectFit(ImageFit.Contain)
      }
      Text(opt.label)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(
          this.isStrategyHighlighted(opt.strategy)
            ? ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
            : ThemeTokens.textPrimary(this.store.isDark)
        )
        .maxLines(1)
    }
    .layoutWeight(1)
    .height(48)
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .borderRadius(14)
    .backgroundColor(
      this.isStrategyHighlighted(opt.strategy)
        ? ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent)
        : ThemeTokens.cardBg(this.store.isDark)
    )
    .border({
      width: this.isStrategyHighlighted(opt.strategy) ? 1.0 : 0.65,
      color: this.isStrategyHighlighted(opt.strategy)
        ? ThemeTokens.accentBorderColor(this.store.isDark, this.store.settings.accent)
        : ThemeTokens.borderColor(this.store.isDark)
    })
    .shadow(
      this.store.isDark
        ? { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 }
        : { radius: 8, color: '#0A000000', offsetX: 0, offsetY: 2 }
    )
    .opacity(this.authBusy && this.busyStrategy !== opt.strategy ? 0.55 : 1)
    .enabled(!this.authBusy)
    .onClick(() => this.launchOAuthProvider(opt.strategy))
  }

  @Builder
  private webOAuthContent() {
    Column({ space: 10 }) {
      // Single unified compact browser toolbar (no duplicate back button!)
      Row({ space: 6 }) {
        Row() {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(14)
            .fontColor([ThemeTokens.textPrimary(this.store.isDark)])
        }
        .width(32)
        .height(32)
        .borderRadius(99)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
        .onClick(() => {
          try {
            if (this.webControllerAttached && this.webController.accessBackward()) {
              this.webController.backward();
              return;
            }
          } catch (_e) {}
          this.exitWebAuth();
        })

        Row() {
          SymbolGlyph($r('sys.symbol.arrow_clockwise'))
            .fontSize(13)
            .fontColor([ThemeTokens.textSecondary(this.store.isDark)])
        }
        .width(32)
        .height(32)
        .borderRadius(99)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
        .onClick(() => {
          this.webLoading = true;
          try {
            this.webController.refresh();
          } catch (_e) {}
        })

        Row({ space: 5 }) {
          if (this.webLoading) {
            LoadingProgress()
              .width(12)
              .height(12)
              .color(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
          } else {
            SymbolGlyph($r('sys.symbol.lock_fill'))
              .fontSize(11)
              .fontColor([ThemeTokens.successText(this.store.isDark)])
          }
          Text(this.currentWebHost)
            .fontSize(12)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .layoutWeight(1)
        .height(32)
        .padding({ left: 10, right: 10 })
        .borderRadius(99)
        .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))

        Text(I18n.text('同步', 'Sync'))
          .fontSize(12)
          .fontWeight(600)
          .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .borderRadius(99)
          .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))
          .onClick(() => this.probeWebAuthSession(true))

        Text(I18n.text('浏览器', 'Browser'))
          .fontSize(12)
          .fontColor(ThemeTokens.textSecondary(this.store.isDark))
          .padding({ left: 9, right: 9, top: 6, bottom: 6 })
          .borderRadius(99)
          .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
          .onClick(() => this.store.openExternalUrl(this.webUrl))
      }
      .width('100%')

      Stack({ alignContent: Alignment.Center }) {
        Web({ src: this.webUrl, controller: this.webController })
          .width('100%')
          .height('100%')
          .borderRadius(16)
          .javaScriptAccess(true)
          .domStorageAccess(true)
          .databaseAccess(true)
          .multiWindowAccess(true)
          .mixedMode(MixedMode.None)
          .onControllerAttached(() => {
            this.webControllerAttached = true;
            try {
              webview.WebCookieManager.putAcceptCookieEnabled(true);
              webview.WebCookieManager.putAcceptThirdPartyCookieEnabled(true);
            } catch (_e) {}
          })
          .onWindowNew((event) => {
            if (this.isDestroyed || event.isAlert) {
              event.handler.setWebController(null);
              return;
            }
            if (this.popupDialogController !== null) {
              try {
                this.popupDialogController.close();
              } catch (_e) {}
              this.popupDialogController = null;
            }
            const popupCtrl = new webview.WebviewController();
            this.popupDialogController = new CustomDialogController({
              builder: OAuthPopupWebDialog({
                webController: popupCtrl,
                isDark: this.store.isDark,
                onPopupClosed: () => {
                  this.popupDialogController = null;
                  if (!this.isDestroyed) this.probeWebAuthSession(false);
                },
                onOAuthCallback: (cbUrl: string) => {
                  this.popupDialogController = null;
                  this.handleInterceptedOAuthCallback(cbUrl);
                }
              }),
              autoCancel: false,
              customStyle: true
            });
            this.popupDialogController.open();
            event.handler.setWebController(popupCtrl);
          })
          .onLoadIntercept((event) => {
            const reqUrl = event.data.getRequestUrl();
            if (this.isOAuthCallbackUrl(reqUrl)) {
              this.handleInterceptedOAuthCallback(reqUrl);
              return true;
            }
            return false;
          })
          .onPageBegin((event) => {
            this.webLoading = true;
            if (event && event.url) this.currentWebHost = this.extractHost(event.url);
          })
          .onPageEnd((event) => {
            this.webLoading = false;
            if (event && event.url) this.currentWebHost = this.extractHost(event.url);
            this.probeWebAuthSession(false);
            this.startClerkWebPoll();
          })

        if (this.completingOAuthUi) {
          Column({ space: 10 }) {
            LoadingProgress()
              .width(24)
              .height(24)
              .color(ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent))
            Text(I18n.text('正在验证授权并登录…', 'Finishing secure sign-in…'))
              .fontSize(13.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(ThemeTokens.textPrimary(this.store.isDark))
          }
          .padding({ left: 22, right: 22, top: 18, bottom: 18 })
          .borderRadius(18)
          .backgroundEffect(ThemeTokens.glassPill(this.store.isDark))
          .border({ width: 0.7, color: ThemeTokens.borderColor(this.store.isDark) })
          .shadow({ radius: 20, color: '#38000000', offsetX: 0, offsetY: 6 })
        }
      }
      .layoutWeight(1)
      .width('100%')
      .borderRadius(16)
      .clip(true)
      .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
    }
    .layoutWeight(1)
    .width('100%')
  }

  @Builder
  private signedOutContent() {
    if (this.showWebAuth) {
      this.webOAuthContent()
    } else {
      Scroll() {
        Column({ space: 18 }) {
          // 1. Unified Molly T3 Brand Identity Header (uses the real layered app icon, no duplicate title!)
          Column({ space: 10 }) {
            Stack() {
              Image($r('app.media.background'))
                .width(56)
                .height(56)
                .objectFit(ImageFit.Cover)
              Image($r('app.media.foreground'))
                .width(56)
                .height(56)
                .objectFit(ImageFit.Cover)
            }
            .width(56)
            .height(56)
            .borderRadius(16)
            .clip(true)
            .border({ width: 0.7, color: ThemeTokens.borderColor(this.store.isDark) })
            .shadow({ radius: 14, color: this.store.isDark ? '#44000000' : '#16000000', offsetX: 0, offsetY: 5 })

            Column({ space: 4 }) {
              Text(I18n.text('登录 T3 Code', 'Sign in to T3 Code'))
                .fontSize(21)
                .fontWeight(FontWeight.Bold)
                .fontColor(ThemeTokens.textPrimary(this.store.isDark))

              Text(
                I18n.text(
                  '同步已绑定主机，离开局域网自动通过 T3 Connect 接力连接',
                  'Sync linked hosts and stay connected off-LAN via T3 Connect'
                )
              )
                .fontSize(12.5)
                .lineHeight(18)
                .textAlign(TextAlign.Center)
                .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                .constraintSize({ maxWidth: 310 })
            }
            .alignItems(HorizontalAlign.Center)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
          .padding({ top: 4, bottom: 2 })

          // 2. One-Tap OAuth Channels (2x2 Grid with Authentic Brand Vector Icons)
          Column({ space: 9 }) {
            Row({ space: 9 }) {
              this.oauthProviderTile(OAUTH_PROVIDERS[0])
              this.oauthProviderTile(OAUTH_PROVIDERS[1])
            }
            .width('100%')
            Row({ space: 9 }) {
              this.oauthProviderTile(OAUTH_PROVIDERS[2])
              this.oauthProviderTile(OAUTH_PROVIDERS[3])
            }
            .width('100%')
          }
          .width('100%')

          // Subtle editorial divider
          Row({ space: 12 }) {
            Divider().layoutWeight(1).strokeWidth(0.5).color(ThemeTokens.borderColor(this.store.isDark))
            Text(I18n.text('或使用邮箱登录', 'or continue with email'))
              .fontSize(11.5)
              .fontColor(ThemeTokens.textTertiary(this.store.isDark))
            Divider().layoutWeight(1).strokeWidth(0.5).color(ThemeTokens.borderColor(this.store.isDark))
          }
          .width('100%')
          .padding({ left: 4, right: 4 })

          // 3. Streamlined Editorial Email / Password / OTP Inset Card
          Column({ space: 11 }) {
            if (this.signInStep === 'email') {
              Row({ space: 9 }) {
                SymbolGlyph($r('sys.symbol.envelope'))
                  .fontSize(15)
                  .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
                TextInput({
                  text: this.emailInput,
                  placeholder: I18n.text('输入邮箱地址', 'name@example.com')
                })
                  .layoutWeight(1)
                  .height(44)
                  .fontSize(14.5)
                  .type(InputType.Email)
                  .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                  .placeholderColor(ThemeTokens.placeholderColor(this.store.isDark))
                  .backgroundColor(Color.Transparent)
                  .padding({ left: 0, right: 0 })
                  .onChange((val: string) => {
                    this.emailInput = val;
                    if (this.authError.length > 0) this.authError = '';
                    if (this.highlightedStrategies.length > 0) this.highlightedStrategies = [];
                  })
                  .onSubmit(() => this.submitNativeEmail())

                if (this.emailInput.length > 0) {
                  Row() {
                    SymbolGlyph($r('sys.symbol.xmark'))
                      .fontSize(10.5)
                      .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
                  }
                  .width(22)
                  .height(22)
                  .borderRadius(99)
                  .justifyContent(FlexAlign.Center)
                  .backgroundColor(ThemeTokens.surfaceControlBg(this.store.isDark))
                  .onClick(() => {
                    this.emailInput = '';
                    this.authError = '';
                    this.highlightedStrategies = [];
                  })
                }
              }
              .width('100%')
              .height(46)
              .padding({ left: 13, right: 11 })
              .borderRadius(13)
              .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
              .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
            } else {
              // Locked-in email chip with quick "Change" action
              Row({ space: 8 }) {
                SymbolGlyph($r('sys.symbol.envelope'))
                  .fontSize(14)
                  .fontColor([ThemeTokens.textSecondary(this.store.isDark)])
                Text(this.emailInput.trim())
                  .fontSize(13.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                Text(I18n.text('更换', 'Change'))
                  .fontSize(12.5)
                  .fontWeight(600)
                  .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
                  .onClick(() => this.resetEmailStep())
              }
              .width('100%')
              .padding({ left: 13, right: 13, top: 10, bottom: 10 })
              .borderRadius(12)
              .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))

              Row({ space: 9 }) {
                SymbolGlyph(this.signInStep === 'password' ? $r('sys.symbol.lock') : $r('sys.symbol.checkmark_shield'))
                  .fontSize(15)
                  .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
                TextInput({
                  text: this.secretInput,
                  placeholder: this.signInStep === 'password'
                    ? I18n.text('输入账号密码', 'Enter password')
                    : I18n.text('输入 6 位邮箱验证码', 'Enter 6-digit email code')
                })
                  .layoutWeight(1)
                  .height(44)
                  .fontSize(14.5)
                  .type(this.signInStep === 'password' ? InputType.Password : InputType.Number)
                  .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                  .placeholderColor(ThemeTokens.placeholderColor(this.store.isDark))
                  .backgroundColor(Color.Transparent)
                  .padding({ left: 0, right: 0 })
                  .onChange((val: string) => {
                    this.secretInput = val;
                    if (this.authError.length > 0) this.authError = '';
                  })
                  .onSubmit(() => this.submitNativeSecret())
              }
              .width('100%')
              .height(46)
              .padding({ left: 13, right: 11 })
              .borderRadius(13)
              .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
              .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })

              if (this.pendingEmailAddrId.length > 0) {
                Row() {
                  Text(
                    this.signInStep === 'password'
                      ? I18n.text('改用邮箱验证码登录', 'Use email code instead')
                      : I18n.text('重新发送验证码', 'Resend verification code')
                  )
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
                    .onClick(() => {
                      this.resendOrSwitchToEmailCode();
                    })
                }
                .width('100%')
                .padding({ left: 4 })
              }
            }

            if (this.authError.length > 0) {
              Row({ space: 7 }) {
                SymbolGlyph($r('sys.symbol.exclamationmark_circle_fill'))
                  .fontSize(13.5)
                  .fontColor([ThemeTokens.dangerText(this.store.isDark)])
                  .margin({ top: 1 })
                Text(this.authError)
                  .fontSize(12)
                  .lineHeight(17)
                  .fontColor(ThemeTokens.dangerText(this.store.isDark))
                  .layoutWeight(1)
              }
              .width('100%')
              .alignItems(VerticalAlign.Top)
              .padding({ left: 11, right: 11, top: 9, bottom: 9 })
              .borderRadius(11)
              .backgroundColor(ThemeTokens.dangerBg(this.store.isDark))
            }

            Button() {
              Row({ space: 8 }) {
                if (this.authBusy && this.busyStrategy.length === 0) {
                  LoadingProgress()
                    .width(16)
                    .height(16)
                    .color(ThemeTokens.prominentActionFg(this.store.isDark))
                }
                Text(
                  this.authBusy && this.busyStrategy.length === 0
                    ? I18n.text('正在验证…', 'Verifying…')
                    : this.signInStep === 'email'
                      ? I18n.text('使用邮箱继续', 'Continue with Email')
                      : I18n.text('确认登录', 'Sign In')
                )
                  .fontSize(14.5)
                  .fontWeight(600)
                  .fontColor(ThemeTokens.prominentActionFg(this.store.isDark))
              }
            }
            .width('100%')
            .height(45)
            .backgroundColor(ThemeTokens.prominentActionBg(this.store.isDark))
            .borderRadius(13)
            .enabled(!this.authBusy && (this.signInStep === 'email' ? this.emailInput.trim().length > 0 : this.secretInput.trim().length > 0))
            .opacity(
              !this.authBusy && (this.signInStep === 'email' ? this.emailInput.trim().length > 0 : this.secretInput.trim().length > 0)
                ? 1
                : 0.48
            )
            .onClick(() => {
              if (this.signInStep === 'email') {
                this.submitNativeEmail();
              } else {
                this.submitNativeSecret();
              }
            })
          }
          .width('100%')
          .padding(14)
          .borderRadius(18)
          .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
          .border({ width: 0.65, color: ThemeTokens.borderSubtle(this.store.isDark) })
          .shadow(
            this.store.isDark
              ? { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 }
              : { radius: 10, color: '#0A000000', offsetX: 0, offsetY: 2 }
          )

          // 4. Quiet Secondary Embedded Web Fallback (for 2FA / Passkey / edge cases)
          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.worldclock'))
              .fontSize(13)
              .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
            Text(I18n.text('需要 Passkey 或二次验证？改用内置网页登录', 'Need Passkey or 2FA? Use embedded web'))
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(ThemeTokens.textSecondary(this.store.isDark))
          }
          .padding({ left: 13, right: 13, top: 8, bottom: 8 })
          .borderRadius(999)
          .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
          .onClick(() => this.openWebOAuthUrl(T3_WEB_APP_URL, ''))
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
        .padding({ bottom: 16 })
      }
      .align(Alignment.TopStart)
      .layoutWeight(1)
      .scrollBar(BarState.Off)
    }
  }

  @Builder
  private signedInContent() {
    Scroll() {
      Column({ space: 16 }) {
        // 1. Editorial Account Profile Card
        Row({ space: 12 }) {
          if (this.store.cloudAccount.avatarUrl.length > 0) {
            Image(this.store.cloudAccount.avatarUrl)
              .width(44)
              .height(44)
              .borderRadius(99)
              .objectFit(ImageFit.Cover)
              .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
          } else {
            Row() {
              Text(this.avatarInitials())
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor(ThemeTokens.prominentActionFg(this.store.isDark))
            }
            .width(44)
            .height(44)
            .borderRadius(99)
            .justifyContent(FlexAlign.Center)
            .backgroundColor(ThemeTokens.prominentActionBg(this.store.isDark))
          }

          Column({ space: 3 }) {
            Row({ space: 6 }) {
              Text(this.store.cloudAccount.displayName || 'T3 User')
                .fontSize(15.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text('T3 Connect')
                .fontSize(10.5)
                .fontWeight(600)
                .fontColor(ThemeTokens.successText(this.store.isDark))
                .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
                .borderRadius(99)
                .backgroundColor(ThemeTokens.successBg(this.store.isDark))
            }
            Text(
              this.store.cloudAccount.lastSyncedAt.length > 0
                ? `${this.store.cloudAccount.email || this.store.cloudAccount.userId} · ${I18n.text('已同步', 'Synced')} ${this.store.cloudAccount.lastSyncedAt}`
                : (this.store.cloudAccount.email || this.store.cloudAccount.userId)
            )
              .fontSize(12)
              .fontColor(ThemeTokens.textSecondary(this.store.isDark))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Row() {
            if (this.store.isCloudSyncing) {
              LoadingProgress()
                .width(15)
                .height(15)
                .color(ThemeTokens.textPrimary(this.store.isDark))
            } else {
              SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                .fontSize(14)
                .fontColor([ThemeTokens.textSecondary(this.store.isDark)])
            }
          }
          .width(34)
          .height(34)
          .borderRadius(99)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
          .enabled(!this.store.isCloudSyncing)
          .onClick(() => this.store.refreshCloudRelayState())
        }
        .width('100%')
        .padding(14)
        .borderRadius(16)
        .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
        .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })

        // 2. Pending Host Requests (only appears when there are pending items)
        if (this.store.relayHostRequests.length > 0) {
          Column({ space: 6 }) {
            this.sectionLabel(I18n.text('待审批主机请求', 'PENDING APPROVALS'))
            Column({ space: 8 }) {
              ForEach(this.store.relayHostRequests, (req: RelayHostRequestItem) => {
                Column({ space: 10 }) {
                  Row({ space: 8 }) {
                    SymbolGlyph($r('sys.symbol.pc'))
                      .fontSize(16)
                      .fontColor([ThemeTokens.warningText(this.store.isDark)])
                    Text(req.hostLabel)
                      .fontSize(14)
                      .fontWeight(600)
                      .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                      .layoutWeight(1)
                    if (req.hostOs.length > 0) {
                      Text(req.hostOs)
                        .fontSize(11.5)
                        .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                    }
                  }
                  .width('100%')

                  Row({ space: 8 }) {
                    Button(I18n.text('拒绝', 'Reject'))
                      .layoutWeight(1)
                      .height(34)
                      .fontSize(12.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(ThemeTokens.dangerText(this.store.isDark))
                      .backgroundColor(ThemeTokens.dangerBg(this.store.isDark))
                      .borderRadius(10)
                      .onClick(() => this.store.decideRelayHostRequest(req, false))
                    Button(I18n.text('批准加入', 'Approve'))
                      .layoutWeight(1)
                      .height(34)
                      .fontSize(12.5)
                      .fontWeight(600)
                      .fontColor(ThemeTokens.prominentActionFg(this.store.isDark))
                      .backgroundColor(ThemeTokens.prominentActionBg(this.store.isDark))
                      .borderRadius(10)
                      .onClick(() => this.store.decideRelayHostRequest(req, true))
                  }
                  .width('100%')
                }
                .width('100%')
                .padding(12)
                .borderRadius(14)
                .backgroundColor(ThemeTokens.warningBg(this.store.isDark))
                .border({ width: 0.7, color: ThemeTokens.warningBorder(this.store.isDark) })
              }, (req: RelayHostRequestItem) => req.requestId)
            }
            .width('100%')
          }
          .width('100%')
        }

        // 3. Registered T3 Connect Servers (Grouped Inset List matching ConnectionsSheet)
        Column({ space: 6 }) {
          Row() {
            Text(I18n.text('已绑定的云端主机', 'REGISTERED SERVERS'))
              .fontSize(12)
              .fontWeight(600)
              .fontColor(ThemeTokens.textTertiary(this.store.isDark))
              .layoutWeight(1)

            Row({ space: 4 }) {
              if (this.store.isScanningLan) {
                LoadingProgress()
                  .width(11)
                  .height(11)
                  .color(ThemeTokens.textSecondary(this.store.isDark))
              } else {
                SymbolGlyph($r('sys.symbol.wifi'))
                  .fontSize(11.5)
                  .fontColor([ThemeTokens.textSecondary(this.store.isDark)])
              }
              Text(this.store.isScanningLan ? I18n.text('扫描中', 'Scanning') : I18n.text('扫描局域网', 'Scan LAN'))
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            }
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .borderRadius(99)
            .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
            .onClick(() => this.store.scanLanHosts(false))
          }
          .width('100%')
          .padding({ left: 6, right: 2 })

          if (this.store.relayEnvironments.length === 0) {
            Column({ space: 6 }) {
              Text(I18n.text('暂无已绑定的 T3 Connect 主机', 'No linked T3 Connect servers yet'))
                .fontSize(13.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(ThemeTokens.textPrimary(this.store.isDark))
              Text(
                I18n.text(
                  '在电脑端登录同一账号并开启 T3 Connect，或点上方「扫描局域网」直连本地主机。',
                  'Sign in on desktop and enable T3 Connect, or tap Scan LAN above for local Wi-Fi.'
                )
              )
                .fontSize(12)
                .textAlign(TextAlign.Center)
                .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            }
            .width('100%')
            .padding(18)
            .borderRadius(16)
            .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
            .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
          } else {
            Column({ space: 0 }) {
              ForEach(this.store.relayEnvironments, (rec: RelayEnvironmentRecord, idx: number) => {
                Column({ space: 8 }) {
                  if (idx > 0) {
                    Divider()
                      .strokeWidth(0.5)
                      .color(ThemeTokens.borderSubtle(this.store.isDark))
                      .margin({ left: 56 })
                  }

                  Column({ space: 8 }) {
                    Row({ space: 11 }) {
                      // Device badge + live status dot (same visual grammar as ConnectionsSheet)
                      Stack({ alignContent: Alignment.BottomEnd }) {
                        Row() {
                          SymbolGlyph($r('sys.symbol.pc'))
                            .fontSize(17)
                            .fontColor([ThemeTokens.textPrimary(this.store.isDark)])
                        }
                        .width(36)
                        .height(36)
                        .borderRadius(10)
                        .justifyContent(FlexAlign.Center)
                        .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))

                        Row()
                          .width(9)
                          .height(9)
                          .borderRadius(99)
                          .backgroundColor(this.relayStatusColor(rec))
                          .border({ width: 1.5, color: ThemeTokens.cardBg(this.store.isDark) })
                      }
                      .width(36)
                      .height(36)

                      Column({ space: 3 }) {
                        Row({ space: 6 }) {
                          Text(rec.label)
                            .fontSize(14.5)
                            .fontWeight(600)
                            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .layoutWeight(1)

                          Text(this.relayStatusBadge(rec))
                            .fontSize(10.5)
                            .fontWeight(600)
                            .fontColor(this.relayStatusColor(rec))
                            .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
                            .borderRadius(99)
                            .backgroundColor(this.relayStatusBadgeBg(rec))
                        }
                        .width('100%')

                        Text(this.relaySubtitle(rec))
                          .fontSize(11.5)
                          .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .width('100%')
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)

                      Button() {
                        Row({ space: 5 }) {
                          if (this.store.connectingRelayEnvId === rec.environmentId) {
                            LoadingProgress()
                              .width(12)
                              .height(12)
                              .color(ThemeTokens.prominentActionFg(this.store.isDark))
                          }
                          Text(
                            this.store.connectingRelayEnvId === rec.environmentId
                              ? I18n.text('连接中', 'Linking')
                              : rec.discoveredLanUrl.length > 0
                                ? I18n.text('直连', 'LAN')
                                : I18n.text('连接', 'Connect')
                          )
                            .fontSize(12)
                            .fontWeight(600)
                            .fontColor(ThemeTokens.prominentActionFg(this.store.isDark))
                        }
                      }
                      .height(30)
                      .padding({ left: 12, right: 12 })
                      .backgroundColor(ThemeTokens.prominentActionBg(this.store.isDark))
                      .borderRadius(99)
                      .enabled(this.store.connectingRelayEnvId.length === 0)
                      .onClick(() => this.store.connectToRelayEnvironment(rec))
                    }
                    .width('100%')

                    // Subtle inline actions row
                    Row({ space: 12 }) {
                      Text(
                        this.expandedLanEnvId === rec.environmentId
                          ? I18n.text('收起自定义地址', 'Hide custom IP')
                          : I18n.text('自定义局域网 IP', 'Custom LAN IP')
                      )
                        .fontSize(12)
                        .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                        .onClick(() => {
                          MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
                            if (this.expandedLanEnvId === rec.environmentId) {
                              this.expandedLanEnvId = '';
                            } else {
                              this.expandedLanEnvId = rec.environmentId;
                              this.manualLanInput = this.suggestedLanUrl(rec);
                            }
                          });
                        })

                      Blank()

                      if (this.confirmUnlinkEnvId === rec.environmentId) {
                        Row({ space: 10 }) {
                          Text(I18n.text('取消', 'Cancel'))
                            .fontSize(12)
                            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                            .onClick(() => {
                              this.confirmUnlinkEnvId = '';
                            })
                          Text(I18n.text('确认解绑', 'Confirm unlink'))
                            .fontSize(12)
                            .fontWeight(600)
                            .fontColor(ThemeTokens.dangerText(this.store.isDark))
                            .onClick(() => {
                              this.confirmUnlinkEnvId = '';
                              this.store.deregisterRelayEnvironment(rec);
                            })
                        }
                      } else {
                        Text(I18n.text('解绑', 'Unlink'))
                          .fontSize(12)
                          .fontColor(ThemeTokens.dangerText(this.store.isDark))
                          .onClick(() => {
                            this.confirmUnlinkEnvId = rec.environmentId;
                          })
                      }
                    }
                    .width('100%')
                    .padding({ left: 47 })

                    if (this.expandedLanEnvId === rec.environmentId) {
                      Row({ space: 8 }) {
                        TextInput({
                          text: this.manualLanInput,
                          placeholder: 'http://192.168.x.x:3773'
                        })
                          .layoutWeight(1)
                          .height(36)
                          .fontSize(12.5)
                          .fontFamily('monospace')
                          .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                          .placeholderColor(ThemeTokens.placeholderColor(this.store.isDark))
                          .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
                          .borderRadius(10)
                          .onChange((val: string) => {
                            this.manualLanInput = val;
                          })

                        Button(I18n.text('直连', 'Go'))
                          .height(36)
                          .fontSize(12.5)
                          .fontWeight(600)
                          .fontColor(ThemeTokens.prominentActionFg(this.store.isDark))
                          .backgroundColor(ThemeTokens.prominentActionBg(this.store.isDark))
                          .borderRadius(10)
                          .enabled(this.store.connectingRelayEnvId.length === 0)
                          .onClick(() => {
                            const raw = this.manualLanInput.trim();
                            if (raw.length === 0 || raw.endsWith('.')) {
                              this.store.showToast(I18n.text('请输入完整的局域网地址，例如 192.168.1.100:3773', 'Enter a complete LAN address, e.g. 192.168.1.100:3773'), true);
                              return;
                            }
                            this.store.connectToRelayEnvironment(rec, raw);
                          })
                      }
                      .width('100%')
                      .padding({ left: 47 })
                    }
                  }
                  .width('100%')
                  .padding({ left: 12, right: 12, top: 11, bottom: 11 })
                }
              }, (rec: RelayEnvironmentRecord) => rec.environmentId)
            }
            .width('100%')
            .borderRadius(16)
            .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
            .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
          }
        }
        .width('100%')

        // 4. Linked Services & Quick Connections Entry (Grouped Inset Card)
        Column({ space: 6 }) {
          this.sectionLabel(I18n.text('关联服务', 'LINKED SERVICES'))
          Column({ space: 0 }) {
            Row({ space: 11 }) {
              Row() {
                SymbolGlyph($r('sys.symbol.message'))
                  .fontSize(16)
                  .fontColor([ThemeTokens.textSecondary(this.store.isDark)])
              }
              .width(34)
              .height(34)
              .borderRadius(10)
              .justifyContent(FlexAlign.Center)
              .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))

              Column({ space: 2 }) {
                Text('T3 Chat')
                  .fontSize(14)
                  .fontWeight(600)
                  .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                Text(
                  this.store.cloudAccount.t3ChatLinked
                    ? `${I18n.text('已关联', 'Linked')} · ${this.store.cloudAccount.t3ChatEmail}`
                    : I18n.text('未关联 T3 Chat 账号', 'Not linked')
                )
                  .fontSize(11.5)
                  .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 11, bottom: 11 })

            Divider()
              .strokeWidth(0.5)
              .color(ThemeTokens.borderSubtle(this.store.isDark))
              .margin({ left: 57 })

            Row({ space: 11 }) {
              Row() {
                SymbolGlyph($r('sys.symbol.link'))
                  .fontSize(16)
                  .fontColor([ThemeTokens.textSecondary(this.store.isDark)])
              }
              .width(34)
              .height(34)
              .borderRadius(10)
              .justifyContent(FlexAlign.Center)
              .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))

              Column({ space: 2 }) {
                Text(I18n.text('主机与连接', 'Environments'))
                  .fontSize(14)
                  .fontWeight(600)
                  .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                Text(
                  I18n.text(
                    `管理已保存的 ${this.store.environments.length} 台主机与本地局域网路由`,
                    `Manage ${this.store.environments.length} saved host(s) & LAN routes`
                  )
                )
                  .fontSize(11.5)
                  .fontColor(ThemeTokens.textSecondary(this.store.isDark))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(13)
                .fontColor([ThemeTokens.textTertiary(this.store.isDark)])
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 11, bottom: 11 })
            .onClick(() => {
              this.closeSheet();
              this.store.showConnectionsSheet = true;
            })
          }
          .width('100%')
          .borderRadius(16)
          .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
          .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
        }
        .width('100%')

        // 5. Sign Out (Destructive action with explicit 2-step confirmation)
        if (this.confirmSignOut) {
          Column({ space: 10 }) {
            Text(
              I18n.text(
                '确认退出 T3 账号？将移除通过 T3 Connect 同步的云端连接，本地局域网配对不受影响。',
                'Sign out of T3 Account? Cloud T3 Connect hosts will be removed while local LAN pairings stay intact.'
              )
            )
              .fontSize(12.5)
              .lineHeight(18)
              .fontColor(ThemeTokens.dangerText(this.store.isDark))
              .width('100%')
            Row({ space: 8 }) {
              Button(I18n.text('取消', 'Cancel'))
                .layoutWeight(1)
                .height(38)
                .fontSize(13)
                .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
                .borderRadius(10)
                .onClick(() => {
                  MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
                    this.confirmSignOut = false;
                  });
                })
              Button(I18n.text('确认退出', 'Sign Out'))
                .layoutWeight(1)
                .height(38)
                .fontSize(13)
                .fontWeight(600)
                .fontColor('#FFFFFF')
                .backgroundColor(ThemeTokens.dangerText(this.store.isDark))
                .borderRadius(10)
                .onClick(() => {
                  this.confirmSignOut = false;
                  this.store.signOutCloudAccount();
                })
            }
            .width('100%')
          }
          .width('100%')
          .padding(12)
          .borderRadius(16)
          .backgroundColor(ThemeTokens.dangerBg(this.store.isDark))
          .border({ width: 0.7, color: ThemeTokens.dangerText(this.store.isDark) })
        } else {
          Button(I18n.text('退出 T3 账号', 'Sign Out'))
            .width('100%')
            .height(42)
            .fontSize(14)
            .fontWeight(600)
            .fontColor(ThemeTokens.dangerText(this.store.isDark))
            .backgroundColor(ThemeTokens.dangerBg(this.store.isDark))
            .borderRadius(14)
            .onClick(() => {
              MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
                this.confirmDeleteAccount = false;
                this.confirmSignOut = true;
              });
            })
        }

        // 6. Permanent Account Deletion (AppGallery 7.6 & GDPR Art. 17 right to erasure)
        if (this.confirmDeleteAccount) {
          Column({ space: 10 }) {
            Text(
              I18n.text(
                '永久注销并删除 T3 账号？此操作不可撤销，将永久删除您在 T3 Cloud（Clerk）的账号身份与云端中继绑定，并清除本机全部云端令牌与缓存（本地局域网直连配对不受影响）。',
                'Permanently delete your T3 Account? This action cannot be undone. Your T3 Cloud identity and relay bindings will be permanently erased and local cloud tokens cleared (local LAN pairings remain unaffected).'
              )
            )
              .fontSize(12.5)
              .lineHeight(18)
              .fontColor(ThemeTokens.dangerText(this.store.isDark))
              .width('100%')
            Row({ space: 8 }) {
              Button(I18n.text('取消', 'Cancel'))
                .layoutWeight(1)
                .height(38)
                .fontSize(13)
                .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
                .borderRadius(10)
                .enabled(!this.deletingAccount)
                .onClick(() => {
                  MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
                    this.confirmDeleteAccount = false;
                  });
                })
              Button(
                this.deletingAccount
                  ? I18n.text('正在注销…', 'Deleting…')
                  : I18n.text('永久删除账号', 'Delete Forever')
              )
                .layoutWeight(1)
                .height(38)
                .fontSize(13)
                .fontWeight(600)
                .fontColor('#FFFFFF')
                .backgroundColor(ThemeTokens.dangerText(this.store.isDark))
                .borderRadius(10)
                .enabled(!this.deletingAccount)
                .onClick(() => {
                  this.deletingAccount = true;
                  this.store.deleteCloudAccount().finally(() => {
                    if (!this.isDestroyed) {
                      this.deletingAccount = false;
                      this.confirmDeleteAccount = false;
                    }
                  });
                })
            }
            .width('100%')
          }
          .width('100%')
          .padding(12)
          .borderRadius(16)
          .backgroundColor(ThemeTokens.dangerBg(this.store.isDark))
          .border({ width: 0.7, color: ThemeTokens.dangerText(this.store.isDark) })
        } else {
          Button(I18n.text('注销并永久删除账号', 'Delete T3 Account'))
            .width('100%')
            .height(36)
            .fontSize(12.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(ThemeTokens.textTertiary(this.store.isDark))
            .backgroundColor(Color.Transparent)
            .borderRadius(12)
            .onClick(() => {
              MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
                this.confirmSignOut = false;
                this.confirmDeleteAccount = true;
              });
            })
        }
      }
      .width('100%')
      .padding({ bottom: 14 })
    }
    .align(Alignment.TopStart)
    .layoutWeight(1)
    .scrollBar(BarState.Off)
  }

  build() {
    Column({ space: 12 }) {
      // Top grabber handle on phone bottom-sheet layout (matches ConnectionsSheet)
      if (!this.isWideLayout()) {
        Row()
          .width(36)
          .height(4)
          .borderRadius(99)
          .backgroundColor(ThemeTokens.borderColor(this.store.isDark))
          .margin({ top: -4, bottom: -2 })
      }

      // Minimal Editorial Header:
      // - Signed-in / Web-auth: clean title + subtitle + close button (NO duplicate back button!)
      // - Signed-out default: quiet single close button so the centered brand hero owns the top cleanly
      if (this.store.cloudAccount.isSignedIn || this.showWebAuth) {
        Row({ space: 10 }) {
          Column({ space: 2 }) {
            Text(
              this.store.cloudAccount.isSignedIn
                ? I18n.text('T3 账号', 'T3 Account')
                : (this.webAuthProviderLabel.length > 0
                    ? I18n.text(`${this.webAuthProviderLabel} 授权登录`, `${this.webAuthProviderLabel} Sign In`)
                    : I18n.text('网页授权登录', 'Web Sign In'))
            )
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor(ThemeTokens.textPrimary(this.store.isDark))

            Text(
              this.store.cloudAccount.isSignedIn
                ? I18n.text('云端主机同步与 T3 Connect 自动回退', 'Synced hosts & T3 Connect fallback')
                : I18n.text('完成授权后将自动返回应用', 'Returns automatically after authorization')
            )
              .fontSize(11.5)
              .fontColor(ThemeTokens.textSecondary(this.store.isDark))
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Row() {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(14)
              .fontColor([ThemeTokens.textSecondary(this.store.isDark)])
          }
          .width(30)
          .height(30)
          .borderRadius(99)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
          .onClick(() => this.closeSheet())
        }
        .width('100%')
      } else {
        Row() {
          Blank()
          Row() {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(14)
              .fontColor([ThemeTokens.textSecondary(this.store.isDark)])
          }
          .width(30)
          .height(30)
          .borderRadius(99)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
          .onClick(() => this.closeSheet())
        }
        .width('100%')
        .margin({ bottom: -10 })
      }

      if (this.store.cloudAccount.isSignedIn) {
        this.signedInContent()
      } else {
        this.signedOutContent()
      }
    }
    .width('100%')
    .height(this.isWideLayout() ? '84%' : (this.showWebAuth ? '88%' : '82%'))
    .constraintSize({ maxWidth: this.isWideLayout() ? 520 : 680 })
    .padding({
      left: 16,
      right: 16,
      top: 14,
      bottom: this.isWideLayout() ? 16 : Math.max(14, this.insets.navBarVp + 6)
    })
    .borderRadius(
      this.isWideLayout()
        ? 24
        : { topLeft: 26, topRight: 26, bottomLeft: 0, bottomRight: 0 }
    )
    .backgroundColor(ThemeTokens.drawerBg(this.store.isDark))
    .border({
      width: this.isWideLayout() ? 0.7 : { top: 0.7 },
      color: ThemeTokens.borderColor(this.store.isDark)
    })
    .shadow({ radius: 28, color: '#38000000', offsetX: 0, offsetY: -4 })
  }
}
