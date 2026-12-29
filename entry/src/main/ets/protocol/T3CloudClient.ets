import { http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { I18n } from '../common/I18n';
import {
  CloudAccountState,
  RelayEnvironmentRecord,
  RelayHostRequestItem
} from '../model/T3Models';
import { DpopSigner } from './DpopSigner';

const DOMAIN = 0x0003;
const TAG = 'T3CloudClient';

export const T3_CLERK_FAPI_BASE = 'https://clerk.t3.codes';
export const T3_CLERK_JWT_TEMPLATE = 't3-relay';
export const T3_DEFAULT_RELAY_URL = 'https://relay.t3.codes';
export const T3_WEB_APP_URL = 'https://app.t3.codes';
export const T3_OAUTH_CALLBACK_URL = 'com.t3tools.t3code://callback';

export type OAuthStrategy = 'oauth_apple' | 'oauth_github' | 'oauth_google' | 'oauth_microsoft';

export interface ClerkSignInStepResult {
  signInId: string;
  status: string;
  clientToken: string;
  supportsPassword: boolean;
  supportsEmailCode: boolean;
  emailAddressId: string;
  supportedOAuthStrategies: OAuthStrategy[];
  account: CloudAccountState | null;
  errorMessage: string;
}

export interface EmailOtpPrepareResult {
  ok: boolean;
  clientToken: string;
  errorMessage: string;
}

export interface OAuthStartResult {
  ok: boolean;
  redirectUrl: string;
  signInId: string;
  clientToken: string;
  errorMessage: string;
}

export interface RelayEnvironmentStatusResult {
  ok: boolean;
  status: 'online' | 'offline';
  httpBaseUrl: string;
  wsBaseUrl: string;
  providerKind: string;
  serverVersion: string;
  osName: string;
  offlineReason: string;
  errorMessage: string;
}

export interface CloudConnectResult {
  ok: boolean;
  httpBaseUrl: string;
  wsBaseUrl: string;
  providerKind: string;
  credential: string;
  expiresAt: string;
  offlineReason: string;
  errorMessage: string;
}

export interface DeleteAccountResult {
  ok: boolean;
  requiresBrowserReauth: boolean;
  errorMessage: string;
}

interface HttpResult {
  statusCode: number;
  body: string;
  authHeader: string;
}

interface CachedDpopToken {
  relayUrl: string;
  scopeKey: string;
  accessToken: string;
  expiresAtMs: number;
}

/**
 * Native HarmonyOS client for T3 Account (Clerk Frontend API @ clerk.t3.codes)
 * and T3 Connect Managed Relay (relay.t3.codes) with full RFC 9449 ES256 DPoP auth.
 */
export class T3CloudClient {
  private dpopTokenCache: CachedDpopToken | null = null;

  clearDpopCache(): void {
    this.dpopTokenCache = null;
  }

  /**
   * Step 1 of native email sign-in against Clerk Frontend API.
   * Automatically prepares an email verification code if passwordless email_code is supported.
   */
  async startEmailSignIn(email: string): Promise<ClerkSignInStepResult> {
    const body = `identifier=${encodeURIComponent(email.trim())}`;
    const res = await this.request(
      `${T3_CLERK_FAPI_BASE}/v1/client/sign_ins?_is_native=true`,
      http.RequestMethod.POST,
      body,
      {
        'Content-Type': 'application/x-www-form-urlencoded',
        'Accept': 'application/json',
        'x-mobile': '1'
      }
    );
    const json = this.parseJson(res.body);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      return this.errorStep(this.extractClerkError(json, `HTTP ${res.statusCode}`));
    }
    const respObj = this.obj(json, 'response');
    const signInId = this.str(respObj, 'id');
    const status = this.str(respObj, 'status');
    const clientToken = res.authHeader;

    let supportsPassword = false;
    let supportsEmailCode = false;
    let emailAddressId = '';
    const supportedOAuthStrategies: OAuthStrategy[] = [];
    const factors = respObj['supported_first_factors'];
    if (Array.isArray(factors)) {
      const list = factors as Object[];
      for (let i = 0; i < list.length; i++) {
        const f = list[i] as Record<string, Object>;
        const strategy = this.str(f, 'strategy');
        if (strategy === 'password') {
          supportsPassword = true;
        } else if (strategy === 'email_code') {
          supportsEmailCode = true;
          emailAddressId = this.str(f, 'email_address_id');
        } else if (
          strategy === 'oauth_apple' ||
          strategy === 'oauth_github' ||
          strategy === 'oauth_google' ||
          strategy === 'oauth_microsoft'
        ) {
          supportedOAuthStrategies.push(strategy as OAuthStrategy);
        }
      }
    }

    let nextClientToken = clientToken;
    if (supportsEmailCode && !supportsPassword && signInId.length > 0 && emailAddressId.length > 0) {
      const prep = await this.prepareEmailCode(signInId, emailAddressId, nextClientToken);
      if (prep.clientToken.length > 0) {
        nextClientToken = prep.clientToken;
      }
      if (!prep.ok && prep.errorMessage.length > 0) {
        return this.errorStep(prep.errorMessage);
      }
    }

    return {
      signInId,
      status,
      clientToken: nextClientToken,
      supportsPassword,
      supportsEmailCode,
      emailAddressId,
      supportedOAuthStrategies,
      account: null,
      errorMessage: ''
    };
  }

  /**
   * Initiate a native Clerk OAuth sign-in (Apple / GitHub / Google / Microsoft) using `_is_native=true`
   * + `x-mobile: 1` and the registered `com.t3tools.t3code://callback` redirect URI.
   * Returns the direct provider authorization URL (appleid.apple.com / github.com / accounts.google.com / login.microsoftonline.com).
   */
  async startOAuthSignIn(strategy: OAuthStrategy): Promise<OAuthStartResult> {
    const candidates: string[] = [
      T3_OAUTH_CALLBACK_URL,
      'com.t3tools.t3code://oauth-callback',
      't3code://app/'
    ];
    let lastErr = '';
    for (let i = 0; i < candidates.length; i++) {
      const redirectUrl = candidates[i];
      const body =
        `strategy=${encodeURIComponent(strategy)}` +
        `&redirect_url=${encodeURIComponent(redirectUrl)}` +
        `&action_complete_redirect_url=${encodeURIComponent(redirectUrl)}`;
      const res = await this.request(
        `${T3_CLERK_FAPI_BASE}/v1/client/sign_ins?_is_native=true`,
        http.RequestMethod.POST,
        body,
        {
          'Content-Type': 'application/x-www-form-urlencoded',
          'Accept': 'application/json',
          'x-mobile': '1'
        }
      );
      const json = this.parseJson(res.body);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        const respObj = this.obj(json, 'response');
        const target = Object.keys(respObj).length > 0 ? respObj : json;
        const firstVerif = this.obj(target, 'first_factor_verification');
        const externalUrl = this.str(firstVerif, 'external_verification_redirect_url');
        if (externalUrl.length > 0) {
          hilog.info(DOMAIN, TAG, 'Clerk OAuth %{public}s ready via %{public}s', strategy, redirectUrl);
          return {
            ok: true,
            redirectUrl: externalUrl,
            signInId: this.str(target, 'id'),
            clientToken: res.authHeader,
            errorMessage: ''
          };
        }
      }
      lastErr = this.extractClerkError(json, `HTTP ${res.statusCode}`);
      if (lastErr.toLowerCase().indexOf('redirect') < 0) {
        break;
      }
    }
    return {
      ok: false,
      redirectUrl: T3_WEB_APP_URL,
      signInId: '',
      clientToken: '',
      errorMessage: lastErr
    };
  }

  /**
   * Complete a native Clerk OAuth callback (`com.t3tools.t3code://callback?rotating_token_nonce=...&created_session_id=...`).
   * Uses Clerk's native reload flow (`GET /v1/client/sign_ins/{signInId}?_is_native=true&rotating_token_nonce=...`)
   * so the existing client session is preserved instead of overwritten by a fresh empty sign-in attempt.
   */
  async completeOAuthCallback(
    callbackUrl: string,
    initialClientToken: string,
    signInId: string = '',
    webCookieHeader: string = ''
  ): Promise<CloudAccountState | null> {
    let clientToken = initialClientToken.trim();
    const params = this.parseQueryParams(callbackUrl);
    const cbError = (params.get('error') ?? params.get('error_code') ?? '').trim();
    const cbErrorDesc = (params.get('error_description') ?? '').trim();
    if (cbError.length > 0) {
      const lowerErr = cbError.toLowerCase();
      if (lowerErr === 'access_denied' || lowerErr === 'user_cancelled_authorize' || lowerErr.indexOf('cancel') >= 0) {
        throw new Error(I18n.text('已取消第三方账号授权', 'Authorization was cancelled'));
      }
      throw new Error(
        cbErrorDesc.length > 0
          ? cbErrorDesc
          : I18n.text(`第三方授权失败：${cbError}`, `OAuth error: ${cbError}`)
      );
    }
    const rotatingNonce = params.get('rotating_token_nonce') ?? '';
    let createdSessionId = params.get('created_session_id') ?? '';

    const makeHeaders = (hasBody: boolean): Record<string, string> => {
      const h: Record<string, string> = {
        'Accept': 'application/json',
        'x-mobile': '1'
      };
      if (hasBody) {
        h['Content-Type'] = 'application/x-www-form-urlencoded';
      }
      if (clientToken.length > 0) {
        h['Authorization'] = clientToken;
      }
      return h;
    };

    let clientObj: Record<string, Object> = {};
    let signInObj: Record<string, Object> = {};

    // Step 1: Exchange single-use rotating_token_nonce via native SignIn reload (or Client reload if signInId missing)
    if (rotatingNonce.length > 0) {
      let reloadedOk = false;
      if (signInId.trim().length > 0) {
        const reloadRes = await this.request(
          `${T3_CLERK_FAPI_BASE}/v1/client/sign_ins/${encodeURIComponent(signInId.trim())}?_is_native=true&rotating_token_nonce=${encodeURIComponent(rotatingNonce)}`,
          http.RequestMethod.GET,
          '',
          makeHeaders(false)
        );
        hilog.info(DOMAIN, TAG, 'Clerk OAuth sign_in reload status=%{public}d hasAuth=%{public}s', reloadRes.statusCode, String(reloadRes.authHeader.length > 0));
        if (reloadRes.statusCode >= 200 && reloadRes.statusCode < 300) {
          reloadedOk = true;
          if (reloadRes.authHeader.length > 0) {
            clientToken = reloadRes.authHeader;
          }
          const rJson = this.parseJson(reloadRes.body);
          const rResp = this.obj(rJson, 'response');
          if (Object.keys(rResp).length > 0) {
            signInObj = rResp;
            if (createdSessionId.length === 0) {
              createdSessionId = this.str(rResp, 'created_session_id');
            }
          }
          const rClient = this.obj(rJson, 'client');
          if (Object.keys(rClient).length > 0) {
            clientObj = rClient;
          }
        }
      }

      if (!reloadedOk) {
        const clientReloadRes = await this.request(
          `${T3_CLERK_FAPI_BASE}/v1/client?_is_native=true&rotating_token_nonce=${encodeURIComponent(rotatingNonce)}`,
          http.RequestMethod.GET,
          '',
          makeHeaders(false)
        );
        hilog.info(DOMAIN, TAG, 'Clerk OAuth client reload status=%{public}d hasAuth=%{public}s', clientReloadRes.statusCode, String(clientReloadRes.authHeader.length > 0));
        if (clientReloadRes.statusCode >= 200 && clientReloadRes.statusCode < 300) {
          const cJson = this.parseJson(clientReloadRes.body);
          const cResp = this.obj(cJson, 'response');
          const cTarget = Object.keys(cResp).length > 0 ? cResp : cJson;
          const cSessions = cTarget['sessions'];
          const cSignIn = this.obj(cTarget, 'sign_in');
          const hasState = (Array.isArray(cSessions) && cSessions.length > 0) || Object.keys(cSignIn).length > 0;
          if (hasState && clientReloadRes.authHeader.length > 0) {
            clientToken = clientReloadRes.authHeader;
          }
          if (hasState) {
            clientObj = cTarget;
            if (Object.keys(cSignIn).length > 0) {
              signInObj = cSignIn;
              if (createdSessionId.length === 0) {
                createdSessionId = this.str(cSignIn, 'created_session_id');
              }
            }
          }
        }
      }
    }

    const fetchClient = async (): Promise<Record<string, Object>> => {
      const res = await this.request(
        `${T3_CLERK_FAPI_BASE}/v1/client?_is_native=true`,
        http.RequestMethod.GET,
        '',
        makeHeaders(false)
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        const json = this.parseJson(res.body);
        const respObj = this.obj(json, 'response');
        const target = Object.keys(respObj).length > 0 ? respObj : json;
        const tSessions = target['sessions'];
        if (res.authHeader.length > 0 && (clientToken.length === 0 || (Array.isArray(tSessions) && tSessions.length > 0))) {
          clientToken = res.authHeader;
        }
        return target;
      }
      return {};
    };

    if (Object.keys(clientObj).length === 0) {
      clientObj = await fetchClient();
    }
    let sessions = clientObj['sessions'];
    if (createdSessionId.length === 0) {
      const nestedSignIn = this.obj(clientObj, 'sign_in');
      if (Object.keys(nestedSignIn).length > 0) {
        signInObj = nestedSignIn;
        createdSessionId = this.str(nestedSignIn, 'created_session_id');
      }
    }

    if ((!Array.isArray(sessions) || sessions.length === 0) && createdSessionId.length > 0) {
      const touchRes = await this.request(
        `${T3_CLERK_FAPI_BASE}/v1/client/sessions/${encodeURIComponent(createdSessionId)}/touch?_is_native=true`,
        http.RequestMethod.POST,
        '',
        makeHeaders(false)
      );
      if (touchRes.statusCode >= 200 && touchRes.statusCode < 300 && touchRes.authHeader.length > 0) {
        clientToken = touchRes.authHeader;
      }
      clientObj = await fetchClient();
      sessions = clientObj['sessions'];
    }

    if (!Array.isArray(sessions) || sessions.length === 0) {
      // Handle OAuth transfer to sign-up for a brand-new account (when first_factor_verification is transferable)
      const firstVerif = this.obj(signInObj, 'first_factor_verification');
      const verifStatus = this.str(firstVerif, 'status');
      hilog.info(DOMAIN, TAG, 'Clerk OAuth no session yet, signInStatus=%{public}s verifStatus=%{public}s', this.str(signInObj, 'status'), verifStatus);
      const transferRes = await this.request(
        `${T3_CLERK_FAPI_BASE}/v1/client/sign_ups?_is_native=true`,
        http.RequestMethod.POST,
        'transfer=true',
        makeHeaders(true)
      );
      if (transferRes.statusCode >= 200 && transferRes.statusCode < 300) {
        if (transferRes.authHeader.length > 0) {
          clientToken = transferRes.authHeader;
        }
        const tJson = this.parseJson(transferRes.body);
        const tClient = this.obj(tJson, 'client');
        if (Object.keys(tClient).length > 0) {
          clientObj = tClient;
        } else {
          clientObj = await fetchClient();
        }
      }
    }

    const account = await this.buildAccountFromClerkClient(clientObj, clientToken);
    if (account.userId.length > 0 || account.sessionId.length > 0) {
      return account;
    }

    // Fallback: if Clerk established the session inside ArkWeb cookies, extract it directly
    if (webCookieHeader.trim().length > 0 && webCookieHeader.indexOf('__client=') >= 0) {
      const cookieAcct = await this.fetchAccountFromClerkCookie(webCookieHeader);
      if (cookieAcct !== null) {
        return cookieAcct;
      }
    }

    const finalSignInStatus = this.str(signInObj, 'status');
    if (finalSignInStatus === 'needs_second_factor') {
      throw new Error(
        I18n.text('该账号开启了二次验证，请点击「在内置网页中登录」完成验证', '2FA required — please finish sign-in via the embedded web page')
      );
    }
    if (finalSignInStatus === 'needs_new_password' || finalSignInStatus === 'missing_requirements') {
      throw new Error(
        I18n.text('账号需要补充安全信息，请使用「在内置网页中登录」完成', 'Additional verification required — please use embedded web sign-in')
      );
    }
    return null;
  }

  private parseQueryParams(url: string): Map<string, string> {
    const out = new Map<string, string>();
    const qIdx = url.indexOf('?');
    if (qIdx < 0) {
      return out;
    }
    const hIdx = url.indexOf('#', qIdx);
    const query = hIdx >= 0 ? url.substring(qIdx + 1, hIdx) : url.substring(qIdx + 1);
    const parts = query.split('&');
    for (let i = 0; i < parts.length; i++) {
      const part = parts[i];
      if (part.length === 0) {
        continue;
      }
      const eq = part.indexOf('=');
      const rawK = eq >= 0 ? part.substring(0, eq) : part;
      const rawV = eq >= 0 ? part.substring(eq + 1) : '';
      try {
        out.set(decodeURIComponent(rawK), decodeURIComponent(rawV.replace(/\+/g, ' ')));
      } catch (_e) {
        out.set(rawK, rawV);
      }
    }
    return out;
  }

  async prepareEmailCode(signInId: string, emailAddressId: string, clientToken: string): Promise<EmailOtpPrepareResult> {
    const headers: Record<string, string> = {
      'Content-Type': 'application/x-www-form-urlencoded',
      'Accept': 'application/json',
      'x-mobile': '1'
    };
    if (clientToken.length > 0) {
      headers['Authorization'] = clientToken;
    }
    const body = `strategy=email_code&email_address_id=${encodeURIComponent(emailAddressId)}`;
    const res = await this.request(
      `${T3_CLERK_FAPI_BASE}/v1/client/sign_ins/${encodeURIComponent(signInId)}/prepare_first_factor?_is_native=true`,
      http.RequestMethod.POST,
      body,
      headers
    );
    const ok = res.statusCode >= 200 && res.statusCode < 300;
    const nextToken = ok && res.authHeader.length > 0 ? res.authHeader : clientToken;
    const errorMessage = ok
      ? ''
      : this.extractClerkError(this.parseJson(res.body), I18n.text(`发送验证码失败（HTTP ${res.statusCode}）`, `Failed to send code (HTTP ${res.statusCode})`));
    return { ok, clientToken: nextToken, errorMessage };
  }

  async attemptFirstFactor(
    signInId: string,
    strategy: 'password' | 'email_code',
    secret: string,
    clientToken: string
  ): Promise<ClerkSignInStepResult> {
    const headers: Record<string, string> = {
      'Content-Type': 'application/x-www-form-urlencoded',
      'Accept': 'application/json',
      'x-mobile': '1'
    };
    if (clientToken.length > 0) {
      headers['Authorization'] = clientToken;
    }
    const field = strategy === 'password' ? 'password' : 'code';
    const body = `strategy=${strategy}&${field}=${encodeURIComponent(secret.trim())}`;
    const res = await this.request(
      `${T3_CLERK_FAPI_BASE}/v1/client/sign_ins/${encodeURIComponent(signInId)}/attempt_first_factor?_is_native=true`,
      http.RequestMethod.POST,
      body,
      headers
    );
    const json = this.parseJson(res.body);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      return this.errorStep(this.extractClerkError(json, I18n.text(`验证失败（HTTP ${res.statusCode}）`, `Verification failed (HTTP ${res.statusCode})`)));
    }
    const nextToken = res.authHeader.length > 0 ? res.authHeader : clientToken;
    const respObj = this.obj(json, 'response');
    const clientObj = this.obj(json, 'client');
    const status = this.str(respObj, 'status');
    if (status === 'complete') {
      const account = await this.buildAccountFromClerkClient(clientObj, nextToken);
      return {
        signInId,
        status,
        clientToken: nextToken,
        supportsPassword: false,
        supportsEmailCode: false,
        emailAddressId: '',
        supportedOAuthStrategies: [],
        account,
        errorMessage: ''
      };
    }
    return {
      signInId,
      status,
      clientToken: nextToken,
      supportsPassword: false,
      supportsEmailCode: true,
      emailAddressId: '',
      supportedOAuthStrategies: [],
      account: null,
      errorMessage: status === 'needs_second_factor'
        ? I18n.text('账号开启了二次验证，请改用下方「在内置网页中登录」完成验证', '2FA required — please complete sign-in via the embedded web page')
        : I18n.text(`需要进一步验证（${status}），请尝试内置网页登录`, `Additional step required (${status}) — try embedded web sign-in`)
    };
  }

  /**
   * Read an active Clerk session directly using the `__client` cookie extracted from ArkWeb's CookieManager.
   * This works even when app.t3.codes does not expose `window.Clerk` on `window`.
   */
  async fetchAccountFromClerkCookie(cookieHeader: string): Promise<CloudAccountState | null> {
    const clean = cookieHeader.trim();
    if (clean.length === 0) {
      return null;
    }
    const headers: Record<string, string> = {
      'Accept': 'application/json',
      'Cookie': clean
    };
    // Also extract __client JWT value if present to pass as Authorization for session token minting
    const clientCookieToken = this.extractCookieValue(clean, '__client');
    const res = await this.request(
      `${T3_CLERK_FAPI_BASE}/v1/client?_clerk_js_version=5`,
      http.RequestMethod.GET,
      '',
      headers
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      return null;
    }
    const json = this.parseJson(res.body);
    const clientObj = this.obj(json, 'response');
    const sessions = clientObj['sessions'];
    if (!Array.isArray(sessions) || sessions.length === 0) {
      return null;
    }
    const tokenForMint = res.authHeader.length > 0 ? res.authHeader : clientCookieToken;
    const account = await this.buildAccountFromClerkClient(clientObj, tokenForMint, clean);
    if (account.userId.length === 0 && account.sessionId.length === 0) {
      return null;
    }
    return account;
  }

  async mintRelayJwt(sessionId: string, clientToken: string, cookieHeader: string = ''): Promise<string> {
    if (sessionId.length === 0) {
      return '';
    }
    if (clientToken.length === 0 && cookieHeader.length === 0) {
      return '';
    }
    const headers: Record<string, string> = {
      'Accept': 'application/json',
      'x-mobile': '1'
    };
    if (clientToken.length > 0) {
      headers['Authorization'] = clientToken;
    }
    if (cookieHeader.length > 0) {
      headers['Cookie'] = cookieHeader;
    } else if (clientToken.startsWith('eyJ')) {
      headers['Cookie'] = `__client=${clientToken}`;
    }
    const res = await this.request(
      `${T3_CLERK_FAPI_BASE}/v1/client/sessions/${encodeURIComponent(sessionId)}/tokens/${T3_CLERK_JWT_TEMPLATE}?_is_native=true`,
      http.RequestMethod.POST,
      '',
      headers
    );
    if (res.statusCode >= 200 && res.statusCode < 300) {
      const json = this.parseJson(res.body);
      return this.str(json, 'jwt');
    }
    return '';
  }

  private async buildAccountFromClerkClient(
    clientObj: Record<string, Object>,
    clientToken: string,
    cookieHeader: string = ''
  ): Promise<CloudAccountState> {
    const account = new CloudAccountState();
    account.isSignedIn = true;
    account.clerkClientToken = clientToken;
    account.relayUrl = T3_DEFAULT_RELAY_URL;

    const sessionId = this.str(clientObj, 'last_active_session_id');
    account.sessionId = sessionId;

    const sessions = clientObj['sessions'];
    if (Array.isArray(sessions) && sessions.length > 0) {
      let picked = sessions[0] as Record<string, Object>;
      if (sessionId.length > 0) {
        for (let i = 0; i < sessions.length; i++) {
          const cand = sessions[i] as Record<string, Object>;
          if (this.str(cand, 'id') === sessionId) {
            picked = cand;
            break;
          }
        }
      }
      if (account.sessionId.length === 0) {
        account.sessionId = this.str(picked, 'id');
      }
      const userObj = this.obj(picked, 'user');
      account.userId = this.str(userObj, 'id');
      const first = this.str(userObj, 'first_name');
      const last = this.str(userObj, 'last_name');
      account.displayName = `${first} ${last}`.trim();
      account.avatarUrl = this.str(userObj, 'image_url');
      const emails = userObj['email_addresses'];
      if (Array.isArray(emails) && emails.length > 0) {
        const emObj = emails[0] as Record<string, Object>;
        account.email = this.str(emObj, 'email_address');
      }
      if (account.displayName.length === 0) {
        account.displayName = account.email || 'T3 User';
      }
    }

    if (account.sessionId.length > 0) {
      account.relayJwt = await this.mintRelayJwt(account.sessionId, clientToken, cookieHeader);
    }
    return account;
  }

  // --- RFC 9449 DPoP Exchange for relay.t3.codes ---

  async obtainRelayDpopAccessToken(
    relayUrl: string,
    clerkJwt: string,
    scopes: string[],
    signer: DpopSigner,
    forceRefresh: boolean = false
  ): Promise<string> {
    const base = relayUrl.replace(/\/+$/, '');
    const scopeStr = scopes.join(' ');
    if (
      !forceRefresh &&
      this.dpopTokenCache !== null &&
      this.dpopTokenCache.relayUrl === base &&
      this.dpopTokenCache.scopeKey === scopeStr &&
      this.dpopTokenCache.expiresAtMs > Date.now() + 10000
    ) {
      return this.dpopTokenCache.accessToken;
    }

    const tokenUrl = `${base}/v1/client/dpop-token`;
    const proof = await signer.createProof('POST', tokenUrl);
    const body =
      'grant_type=' + encodeURIComponent('urn:ietf:params:oauth:grant-type:token-exchange') +
      '&subject_token=' + encodeURIComponent(clerkJwt) +
      '&subject_token_type=' + encodeURIComponent('urn:ietf:params:oauth:token-type:jwt') +
      '&requested_token_type=' + encodeURIComponent('urn:ietf:params:oauth:token-type:access_token') +
      '&resource=' + encodeURIComponent(base) +
      '&scope=' + encodeURIComponent(scopeStr) +
      '&client_id=t3-mobile';

    const res = await this.request(tokenUrl, http.RequestMethod.POST, body, {
      'Content-Type': 'application/x-www-form-urlencoded',
      'Accept': 'application/json',
      'DPoP': proof
    });

    if (res.statusCode < 200 || res.statusCode >= 300) {
      const detail = this.extractRelayError(this.parseJson(res.body), `HTTP ${res.statusCode}`);
      throw new Error(`Relay DPoP token exchange failed: ${detail}`);
    }
    const json = this.parseJson(res.body);
    const token = this.str(json, 'access_token');
    if (token.length === 0) {
      throw new Error('Relay DPoP exchange returned empty access_token');
    }
    const expiresIn = typeof json['expires_in'] === 'number' ? (json['expires_in'] as number) : 300;
    this.dpopTokenCache = {
      relayUrl: base,
      scopeKey: scopeStr,
      accessToken: token,
      expiresAtMs: Date.now() + expiresIn * 1000
    };
    return token;
  }

  // --- T3 Connect Managed Relay API (https://relay.t3.codes) ---

  async listRelayEnvironments(relayUrl: string, relayJwt: string): Promise<RelayEnvironmentRecord[]> {
    const base = relayUrl.replace(/\/+$/, '');
    const res = await this.request(`${base}/v1/environments`, http.RequestMethod.GET, '', {
      'Authorization': `Bearer ${relayJwt}`,
      'Accept': 'application/json'
    });
    if (res.statusCode < 200 || res.statusCode >= 300) {
      const detail = this.extractRelayError(this.parseJson(res.body), `HTTP ${res.statusCode}`);
      throw new Error(`Relay environments failed: ${detail}`);
    }
    const json = this.parseJson(res.body);
    const list = json['environments'];
    const out: RelayEnvironmentRecord[] = [];
    if (Array.isArray(list)) {
      const arr = list as Object[];
      for (let i = 0; i < arr.length; i++) {
        const item = arr[i] as Record<string, Object>;
        const ep = this.obj(item, 'endpoint');
        const rec = new RelayEnvironmentRecord();
        rec.environmentId = this.str(item, 'environmentId');
        rec.label = this.str(item, 'label') || rec.environmentId;
        rec.providerKind = this.str(ep, 'providerKind') || 'cloudflare_tunnel';
        // Official RelayManagedEndpoint schema uses httpBaseUrl + wsBaseUrl
        rec.httpBaseUrl = this.str(ep, 'httpBaseUrl') || this.str(ep, 'url') || this.str(ep, 'hostname');
        rec.wsBaseUrl = this.str(ep, 'wsBaseUrl');
        rec.endpointUrl = rec.httpBaseUrl;
        rec.linkedAt = this.str(item, 'linkedAt');
        out.push(rec);
      }
    }
    return out;
  }

  async getEnvironmentStatus(
    relayUrl: string,
    relayJwt: string,
    environmentId: string,
    signer: DpopSigner
  ): Promise<RelayEnvironmentStatusResult> {
    const base = relayUrl.replace(/\/+$/, '');
    const url = `${base}/v1/environments/${encodeURIComponent(environmentId)}/status`;
    const scopes = ['environment:status', 'environment:connect'];
    try {
      const dpopAccessToken = await this.obtainRelayDpopAccessToken(base, relayJwt, scopes, signer);
      const proof = await signer.createProof('POST', url, dpopAccessToken);
      const res = await this.request(url, http.RequestMethod.POST, '{}', {
        'Authorization': `DPoP ${dpopAccessToken}`,
        'DPoP': proof,
        'Content-Type': 'application/json',
        'Accept': 'application/json'
      });
      const json = this.parseJson(res.body);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        const ep = this.obj(json, 'endpoint');
        const desc = this.obj(json, 'descriptor');
        const plat = this.obj(desc, 'platform');
        const statusVal = this.str(json, 'status') === 'online' ? 'online' : 'offline';
        return {
          ok: true,
          status: statusVal,
          httpBaseUrl: this.str(ep, 'httpBaseUrl'),
          wsBaseUrl: this.str(ep, 'wsBaseUrl'),
          providerKind: this.str(ep, 'providerKind'),
          serverVersion: this.str(desc, 'serverVersion'),
          osName: this.str(plat, 'os'),
          offlineReason: this.str(json, 'offlineReason'),
          errorMessage: this.str(json, 'error')
        };
      }
      return {
        ok: false,
        status: 'offline',
        httpBaseUrl: '',
        wsBaseUrl: '',
        providerKind: '',
        serverVersion: '',
        osName: '',
        offlineReason: '',
        errorMessage: this.extractRelayError(json, `HTTP ${res.statusCode}`)
      };
    } catch (err) {
      return {
        ok: false,
        status: 'offline',
        httpBaseUrl: '',
        wsBaseUrl: '',
        providerKind: '',
        serverVersion: '',
        osName: '',
        offlineReason: '',
        errorMessage: err instanceof Error ? err.message : String(err)
      };
    }
  }

  async connectRelayEnvironment(
    relayUrl: string,
    relayJwt: string,
    environmentId: string,
    signer: DpopSigner
  ): Promise<CloudConnectResult> {
    const base = relayUrl.replace(/\/+$/, '');
    const url = `${base}/v1/environments/${encodeURIComponent(environmentId)}/connect`;
    const scopes = ['environment:connect', 'environment:status'];
    try {
      const thumbprint = await signer.getThumbprint();
      let dpopAccessToken = await this.obtainRelayDpopAccessToken(base, relayJwt, scopes, signer);
      let proof = await signer.createProof('POST', url, dpopAccessToken);

      const reqBodyObj: Record<string, string> = {};
      reqBodyObj['clientKeyThumbprint'] = thumbprint;
      reqBodyObj['clientProofKeyThumbprint'] = thumbprint;
      const reqBody = JSON.stringify(reqBodyObj);

      let res = await this.request(url, http.RequestMethod.POST, reqBody, {
        'Authorization': `DPoP ${dpopAccessToken}`,
        'DPoP': proof,
        'Content-Type': 'application/json',
        'Accept': 'application/json'
      });

      // Retry once if cached DPoP token was rejected
      if (res.statusCode === 401) {
        dpopAccessToken = await this.obtainRelayDpopAccessToken(base, relayJwt, scopes, signer, true);
        proof = await signer.createProof('POST', url, dpopAccessToken);
        res = await this.request(url, http.RequestMethod.POST, reqBody, {
          'Authorization': `DPoP ${dpopAccessToken}`,
          'DPoP': proof,
          'Content-Type': 'application/json',
          'Accept': 'application/json'
        });
      }

      const json = this.parseJson(res.body);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        const ep = this.obj(json, 'endpoint');
        const httpBaseUrl = this.str(ep, 'httpBaseUrl') || this.str(json, 'httpBaseUrl');
        const wsBaseUrl = this.str(ep, 'wsBaseUrl') || this.str(json, 'wsBaseUrl');
        const providerKind = this.str(ep, 'providerKind') || 'cloudflare_tunnel';
        const credential = this.str(json, 'credential') || this.str(json, 'accessToken');
        const expiresAt = this.str(json, 'expiresAt');
        hilog.info(DOMAIN, TAG, 'Relay connect succeeded for %{private}s -> %{private}s (%{public}s)', environmentId, httpBaseUrl, providerKind);
        return {
          ok: httpBaseUrl.length > 0 && credential.length > 0,
          httpBaseUrl,
          wsBaseUrl,
          providerKind,
          credential,
          expiresAt,
          offlineReason: '',
          errorMessage: httpBaseUrl.length === 0 ? 'Missing endpoint.httpBaseUrl in relay response' : ''
        };
      }

      const offlineReason = this.str(json, 'offlineReason') || this.str(json, 'reason');
      const errMsg = this.extractRelayError(json, `HTTP ${res.statusCode}`);
      hilog.warn(DOMAIN, TAG, 'Relay connect failed (%{public}d): %{private}s', res.statusCode, errMsg);
      return {
        ok: false,
        httpBaseUrl: '',
        wsBaseUrl: '',
        providerKind: '',
        credential: '',
        expiresAt: '',
        offlineReason,
        errorMessage: errMsg
      };
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      return {
        ok: false,
        httpBaseUrl: '',
        wsBaseUrl: '',
        providerKind: '',
        credential: '',
        expiresAt: '',
        offlineReason: '',
        errorMessage: msg
      };
    }
  }

  /**
   * Permanently delete the signed-in T3 Account via Clerk Frontend API (`DELETE /v1/me?_is_native=true`).
   * If Clerk enforces recent-session reverification (401/403), signals `requiresBrowserReauth = true`
   * so the UI can guide the user to complete verification in the system browser.
   */
  async deleteAccount(clientToken: string): Promise<DeleteAccountResult> {
    if (clientToken.trim().length === 0) {
      return {
        ok: false,
        requiresBrowserReauth: true,
        errorMessage: I18n.text(
          '当前会话缺少账号凭证，请在网页端完成身份确认后删除账号',
          'Missing account session credential — please verify in browser to delete your account'
        )
      };
    }
    try {
      const res = await this.request(
        `${T3_CLERK_FAPI_BASE}/v1/me?_is_native=true`,
        http.RequestMethod.DELETE,
        '',
        {
          'Authorization': clientToken.trim(),
          'Accept': 'application/json',
          'x-mobile': '1'
        }
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        hilog.info(DOMAIN, TAG, 'Clerk account deleted successfully');
        return { ok: true, requiresBrowserReauth: false, errorMessage: '' };
      }
      const json = this.parseJson(res.body);
      const errMsg = this.extractClerkError(json, `HTTP ${res.statusCode}`);
      const needsReauth =
        res.statusCode === 401 ||
        res.statusCode === 403 ||
        errMsg.toLowerCase().indexOf('reverification') >= 0 ||
        errMsg.toLowerCase().indexOf('verification') >= 0;
      hilog.warn(DOMAIN, TAG, 'Clerk account deletion rejected (%{public}d, reauth=%{public}s)', res.statusCode, String(needsReauth));
      return {
        ok: false,
        requiresBrowserReauth: needsReauth,
        errorMessage: errMsg
      };
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      return {
        ok: false,
        requiresBrowserReauth: false,
        errorMessage: msg
      };
    }
  }

  async listHostRequests(relayUrl: string, relayJwt: string): Promise<RelayHostRequestItem[]> {
    const base = relayUrl.replace(/\/+$/, '');
    const res = await this.request(`${base}/v1/client/host-requests`, http.RequestMethod.GET, '', {
      'Authorization': `Bearer ${relayJwt}`,
      'Accept': 'application/json'
    });
    if (res.statusCode < 200 || res.statusCode >= 300) {
      return [];
    }
    const json = this.parseJson(res.body);
    const list = json['requests'] ?? json['hostRequests'];
    const out: RelayHostRequestItem[] = [];
    if (Array.isArray(list)) {
      const arr = list as Object[];
      for (let i = 0; i < arr.length; i++) {
        const item = arr[i] as Record<string, Object>;
        const req = new RelayHostRequestItem();
        req.requestId = this.str(item, 'requestId') || this.str(item, 'id');
        req.hostLabel = this.str(item, 'label') || this.str(item, 'hostLabel') || 'Remote Host';
        req.hostOs = this.str(item, 'os') || this.str(item, 'platform');
        req.hostKeyThumbprint = this.str(item, 'hostKeyThumbprint');
        req.status = this.str(item, 'status') || 'pending';
        req.requestedAt = this.str(item, 'createdAt') || this.str(item, 'requestedAt');
        out.push(req);
      }
    }
    return out;
  }

  async decideHostRequest(
    relayUrl: string,
    relayJwt: string,
    requestId: string,
    approve: boolean,
    hostKeyThumbprint: string
  ): Promise<boolean> {
    const base = relayUrl.replace(/\/+$/, '');
    const action = approve ? 'approve' : 'reject';
    const bodyObj: Record<string, string> = {};
    if (approve) {
      bodyObj['hostKeyThumbprint'] = hostKeyThumbprint;
    }
    const body = JSON.stringify(bodyObj);
    const res = await this.request(
      `${base}/v1/client/host-requests/${encodeURIComponent(requestId)}/${action}`,
      http.RequestMethod.POST,
      body,
      {
        'Authorization': `Bearer ${relayJwt}`,
        'Content-Type': 'application/json',
        'Accept': 'application/json'
      }
    );
    return res.statusCode >= 200 && res.statusCode < 300;
  }

  async unlinkRelayEnvironment(relayUrl: string, relayJwt: string, environmentId: string): Promise<boolean> {
    const base = relayUrl.replace(/\/+$/, '');
    const res = await this.request(
      `${base}/v1/client/environment-links/${encodeURIComponent(environmentId)}`,
      http.RequestMethod.DELETE,
      '',
      {
        'Authorization': `Bearer ${relayJwt}`,
        'Accept': 'application/json'
      }
    );
    return res.statusCode >= 200 && res.statusCode < 300;
  }

  async fetchT3ChatLink(relayUrl: string, relayJwt: string): Promise<string> {
    const base = relayUrl.replace(/\/+$/, '');
    const res = await this.request(`${base}/v1/client/t3chat-link`, http.RequestMethod.GET, '', {
      'Authorization': `Bearer ${relayJwt}`,
      'Accept': 'application/json'
    });
    if (res.statusCode >= 200 && res.statusCode < 300) {
      const json = this.parseJson(res.body);
      const linkObj = this.obj(json, 'link');
      const email = this.str(linkObj, 'email');
      if (email.length > 0) {
        const plan = this.str(linkObj, 'plan');
        return plan.length > 0 ? `${email} (${plan})` : email;
      }
      if (json['linked'] === true) {
        return this.str(json, 'email') || 'Connected';
      }
    }
    return '';
  }

  private errorStep(message: string): ClerkSignInStepResult {
    return {
      signInId: '',
      status: 'error',
      clientToken: '',
      supportsPassword: false,
      supportsEmailCode: false,
      emailAddressId: '',
      supportedOAuthStrategies: [],
      account: null,
      errorMessage: message
    };
  }

  private extractClerkError(json: Record<string, Object>, fallback: string): string {
    const errs = json['errors'];
    if (Array.isArray(errs) && errs.length > 0) {
      const first = errs[0] as Record<string, Object>;
      const msg = this.str(first, 'long_message') || this.str(first, 'message');
      if (msg.length > 0) {
        return msg;
      }
    }
    return fallback;
  }

  private extractRelayError(json: Record<string, Object>, fallback: string): string {
    const msg = this.str(json, 'message') || this.str(json, 'error') || this.str(json, 'reason');
    if (msg.length > 0) {
      return msg;
    }
    return fallback;
  }

  private extractCookieValue(cookieStr: string, name: string): string {
    const parts = cookieStr.split(';');
    const prefix = `${name}=`;
    for (let i = 0; i < parts.length; i++) {
      const item = parts[i].trim();
      if (item.startsWith(prefix)) {
        return item.substring(prefix.length).trim();
      }
    }
    return '';
  }

  private async request(
    url: string,
    method: http.RequestMethod,
    body: string,
    headers: Record<string, string>
  ): Promise<HttpResult> {
    const client = http.createHttp();
    try {
      const options: http.HttpRequestOptions = {
        method,
        header: headers,
        connectTimeout: 12000,
        readTimeout: 15000,
        expectDataType: http.HttpDataType.STRING
      };
      if (body.length > 0 && method !== http.RequestMethod.GET) {
        options.extraData = body;
      }
      const res = await client.request(url, options);
      let authHeader = '';
      if (res.header !== undefined && typeof res.header === 'object') {
        const hMap = res.header as Record<string, Object>;
        const headerKeys = Object.keys(hMap);
        for (let i = 0; i < headerKeys.length; i++) {
          if (headerKeys[i].toLowerCase() === 'authorization') {
            const rawAuth = hMap[headerKeys[i]];
            if (typeof rawAuth === 'string') {
              authHeader = rawAuth;
            } else if (Array.isArray(rawAuth) && rawAuth.length > 0 && typeof rawAuth[0] === 'string') {
              authHeader = rawAuth[0] as string;
            }
            break;
          }
        }
      }
      return {
        statusCode: res.responseCode,
        body: typeof res.result === 'string' ? res.result : '',
        authHeader
      };
    } catch (err) {
      const errMsg = err instanceof Error ? err.message : String(err);
      const errItem: Record<string, string> = {};
      errItem['message'] = errMsg;
      const errRoot: Record<string, Object> = {};
      errRoot['errors'] = [errItem];
      return {
        statusCode: 0,
        body: JSON.stringify(errRoot),
        authHeader: ''
      };
    } finally {
      client.destroy();
    }
  }

  private parseJson(text: string): Record<string, Object> {
    try {
      const parsed = JSON.parse(text) as Record<string, Object>;
      if (parsed !== null && typeof parsed === 'object') {
        return parsed;
      }
    } catch (_e) {}
    return {};
  }

  private obj(parent: Record<string, Object>, key: string): Record<string, Object> {
    const val = parent[key];
    if (val !== null && val !== undefined && typeof val === 'object') {
      return val as Record<string, Object>;
    }
    return {};
  }

  private str(parent: Record<string, Object>, key: string): string {
    const val = parent[key];
    return typeof val === 'string' ? val : '';
  }
}
