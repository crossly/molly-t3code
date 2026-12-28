import { util } from '@kit.ArkTS';
import { http, webSocket } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AuthTokenScheme } from '../model/T3Models';
import { DpopSigner } from './DpopSigner';
import { PairingParser } from './PairingParser';

const DOMAIN = 0x0003;
const TAG = 'T3RpcClient';

export const ORCHESTRATION_PROTOCOL_VERSION = 2;

export interface TokenExchangeResult {
  accessToken: string;
  tokenType: AuthTokenScheme;
  expiresIn: number;
  approvalPending?: boolean;
}

export interface RpcCallbacks {
  onConnected: (latencyMs: number) => void;
  onDisconnected: (reason: string) => void;
  onStreamChunk: (requestId: string, values: Object[]) => void;
  onStreamExit?: (requestId: string, reason: string) => void;
  onDiagnostic: (level: 'info' | 'warn' | 'error', category: string, message: string) => void;
  onAuthRejected?: () => void;
}

interface PendingRpcRequest {
  resolve: (value: Object | null) => void;
  reject: (err: Error) => void;
  timerId: number;
}

interface HttpResponseData {
  statusCode: number;
  body: string;
}

/**
 * Native HarmonyOS WebSocket + HTTP RPC client wire-compatible with pingdotgg/t3code Server (Protocol v2).
 * Supports both Bearer (LAN/Tailscale pairing) and RFC 9449 ES256 DPoP (T3 Connect / bound pairing):
 * - OAuth2 Token Exchange (/oauth/token) with optional DPoP proof header
 * - Short-lived WebSocket ticket issuance (/api/auth/websocket-ticket/rpc with /api/auth/websocket-ticket fallback)
 * - DPoP WebSocket upgrade query proof (`?wsTicket=...&dpop=...` with ath=sha256(wsTicket))
 * - Authenticated HTTP snapshot endpoints (/api/orchestration/shell, /api/orchestration/threads/:id)
 * - Effect RPC JSON WebSocket framing (Request / Ping / Pong / Ack / Interrupt / Chunk / Exit)
 */
export class T3RpcClient {
  private httpBaseUrl: string = '';
  private accessToken: string = '';
  private tokenType: AuthTokenScheme = 'Bearer';
  private dpopSigner: DpopSigner;
  private ws: webSocket.WebSocket | null = null;
  private connected: boolean = false;
  private connecting: boolean = false;
  private destroyed: boolean = false;
  private connectSeq: number = 0;
  private nextRequestId: number = 1;
  private pending: Map<string, PendingRpcRequest> = new Map();
  private activeStreams: Set<string> = new Set();
  private pingTimer: number = -1;
  private fgProbeTimer: number = -1;
  private connectWatchdogTimer: number = -1;
  private reconnectTimer: number = -1;
  private reconnectAttempts: number = 0;
  private lastInboundAt: number = 0;
  private connectStartedAt: number = 0;
  private lastSendFailProbeAt: number = 0;
  private callbacks: RpcCallbacks;

  constructor(callbacks: RpcCallbacks, dpopSigner: DpopSigner) {
    this.callbacks = callbacks;
    this.dpopSigner = dpopSigner;
  }

  isConnected(): boolean {
    return this.connected;
  }

  getBaseUrl(): string {
    return this.httpBaseUrl;
  }

  /**
   * Exchange a one-time pairing credential or relay-minted DPoP bootstrap credential at POST /oauth/token.
   */
  async exchangePairingToken(
    httpBaseUrl: string,
    pairingCode: string,
    useDpop: boolean = false
  ): Promise<TokenExchangeResult> {
    const base = PairingParser.normalizeHostUrl(httpBaseUrl);
    const url = `${base}/oauth/token`;
    const body =
      'grant_type=' + encodeURIComponent('urn:ietf:params:oauth:grant-type:token-exchange') +
      '&subject_token=' + encodeURIComponent(pairingCode) +
      '&subject_token_type=' + encodeURIComponent('urn:t3:params:oauth:token-type:environment-bootstrap') +
      '&requested_token_type=' + encodeURIComponent('urn:ietf:params:oauth:token-type:access_token') +
      '&client_label=' + encodeURIComponent('Molly T3Code (HarmonyOS)') +
      '&client_device_type=mobile' +
      '&client_os=HarmonyOS';

    const headers: Record<string, string> = {
      'Content-Type': 'application/x-www-form-urlencoded',
      'Accept': 'application/json'
    };
    if (useDpop) {
      headers['DPoP'] = await this.dpopSigner.createProof('POST', url);
    }

    let resp = await this.httpRequest(url, http.RequestMethod.POST, body, headers);

    // Check for T3 Code's 1-tap host device approval flow (HTTP 403 connect_approval_pending)
    if (resp.statusCode === 403) {
      const parsed403 = this.parseJsonObject(resp.body);
      const errCode = this.readString(parsed403, 'code');
      const errTag = this.readString(parsed403, '_tag');
      if (
        errCode === 'connect_approval_pending' ||
        errTag === 'EnvironmentConnectApprovalPendingError' ||
        resp.body.indexOf('connect_approval_pending') >= 0
      ) {
        return {
          accessToken: '',
          tokenType: 'DPoP',
          expiresIn: 0,
          approvalPending: true
        };
      }
    }

    // If a server doesn't expect DPoP on a regular pairing code, retry without DPoP header
    if (useDpop && (resp.statusCode === 400 || resp.statusCode === 401)) {
      const plainHeaders: Record<string, string> = {
        'Content-Type': 'application/x-www-form-urlencoded',
        'Accept': 'application/json'
      };
      const retryResp = await this.httpRequest(url, http.RequestMethod.POST, body, plainHeaders);
      if (retryResp.statusCode >= 200 && retryResp.statusCode < 300) {
        resp = retryResp;
      }
    }

    if (resp.statusCode >= 200 && resp.statusCode < 300) {
      const parsed = this.parseJsonObject(resp.body);
      const token = this.readString(parsed, 'access_token');
      const rawType = this.readString(parsed, 'token_type');
      const scheme: AuthTokenScheme = rawType.toLowerCase() === 'dpop' ? 'DPoP' : 'Bearer';
      if (token.length > 0) {
        return {
          accessToken: token,
          tokenType: scheme,
          expiresIn: this.readNumber(parsed, 'expires_in'),
          approvalPending: false
        };
      }
    }

    // Fallback: some local/dev servers accept the credential directly as a bearer token (or require no auth on LAN)
    const sessionOk = await this.verifySession(base, pairingCode, 'Bearer');
    if (sessionOk) {
      return {
        accessToken: pairingCode,
        tokenType: 'Bearer',
        expiresIn: 0
      };
    }

    const parsedErr = this.parseJsonObject(resp.body);
    const errDetail = this.readString(parsedErr, 'error_description') ||
      this.readString(parsedErr, 'message') ||
      this.readString(parsedErr, 'error') ||
      `HTTP ${resp.statusCode}`;
    throw new Error(`Token exchange failed (${errDetail})`);
  }

  /**
   * Renew an existing DPoP or Bearer access token at POST /oauth/token before expiry.
   */
  async renewAccessToken(
    httpBaseUrl: string,
    currentToken: string,
    tokenType: AuthTokenScheme
  ): Promise<TokenExchangeResult | null> {
    if (currentToken.length === 0) {
      return null;
    }
    const base = PairingParser.normalizeHostUrl(httpBaseUrl);
    const url = `${base}/oauth/token`;
    const body =
      'grant_type=' + encodeURIComponent('urn:ietf:params:oauth:grant-type:token-exchange') +
      '&subject_token=' + encodeURIComponent(currentToken) +
      '&subject_token_type=' + encodeURIComponent('urn:ietf:params:oauth:token-type:access_token') +
      '&requested_token_type=' + encodeURIComponent('urn:ietf:params:oauth:token-type:access_token') +
      '&client_label=' + encodeURIComponent('Molly T3Code (HarmonyOS)') +
      '&client_device_type=mobile' +
      '&client_os=HarmonyOS';

    const headers: Record<string, string> = {
      'Content-Type': 'application/x-www-form-urlencoded',
      'Accept': 'application/json'
    };
    if (tokenType === 'DPoP') {
      headers['DPoP'] = await this.dpopSigner.createProof('POST', url);
    }

    const resp = await this.httpRequest(url, http.RequestMethod.POST, body, headers);
    if (resp.statusCode >= 200 && resp.statusCode < 300) {
      const parsed = this.parseJsonObject(resp.body);
      const token = this.readString(parsed, 'access_token');
      const rawType = this.readString(parsed, 'token_type');
      const scheme: AuthTokenScheme = rawType.toLowerCase() === 'dpop' ? 'DPoP' : 'Bearer';
      if (token.length > 0) {
        return {
          accessToken: token,
          tokenType: scheme,
          expiresIn: this.readNumber(parsed, 'expires_in'),
          approvalPending: false
        };
      }
    }
    return null;
  }

  async verifySession(
    httpBaseUrl: string,
    token: string,
    tokenType: AuthTokenScheme = 'Bearer'
  ): Promise<boolean> {
    const base = PairingParser.normalizeHostUrl(httpBaseUrl);
    const url = `${base}/api/auth/session`;
    try {
      const headers = await this.buildAuthHeaders('GET', url, token, tokenType, true);
      const resp = await this.httpRequest(url, http.RequestMethod.GET, '', headers);
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        const parsed = this.parseJsonObject(resp.body);
        if (parsed['authenticated'] === false) {
          return false;
        }
        return true;
      }
      return false;
    } catch (_e) {
      return false;
    }
  }

  private async buildAuthHeaders(
    method: string,
    url: string,
    token: string,
    tokenType: AuthTokenScheme,
    includeProtocolHeader: boolean
  ): Promise<Record<string, string>> {
    const headers: Record<string, string> = {
      'Accept': 'application/json'
    };
    if (includeProtocolHeader) {
      headers['x-t3-orchestration-protocol'] = String(ORCHESTRATION_PROTOCOL_VERSION);
    }
    if (token.length > 0) {
      if (tokenType === 'DPoP') {
        headers['Authorization'] = `DPoP ${token}`;
        headers['DPoP'] = await this.dpopSigner.createProof(method, url, token);
      } else {
        headers['Authorization'] = `Bearer ${token}`;
      }
    }
    return headers;
  }

  async issueWebSocketTicket(
    httpBaseUrl: string,
    token: string,
    tokenType: AuthTokenScheme
  ): Promise<string> {
    const base = PairingParser.normalizeHostUrl(httpBaseUrl);
    const rpcTicketUrl = `${base}/api/auth/websocket-ticket/rpc`;
    const headers = await this.buildAuthHeaders('POST', rpcTicketUrl, token, tokenType, false);
    headers['Content-Type'] = 'application/json';

    let resp = await this.httpRequest(rpcTicketUrl, http.RequestMethod.POST, '{}', headers);
    if (resp.statusCode === 404) {
      // Fallback for older servers without /:use route; DPoP proof must sign the fallback path!
      const fallbackUrl = `${base}/api/auth/websocket-ticket`;
      const fallbackHeaders = await this.buildAuthHeaders('POST', fallbackUrl, token, tokenType, false);
      fallbackHeaders['Content-Type'] = 'application/json';
      resp = await this.httpRequest(fallbackUrl, http.RequestMethod.POST, '{}', fallbackHeaders);
    }
    if (resp.statusCode >= 200 && resp.statusCode < 300) {
      const parsed = this.parseJsonObject(resp.body);
      return this.readString(parsed, 'ticket') || this.readString(parsed, 'wsTicket');
    }
    if (resp.statusCode === 401 || resp.statusCode === 403) {
      this.callbacks.onDiagnostic('warn', 'auth', `WS ticket rejected (HTTP ${resp.statusCode}): ${resp.body.substring(0, 120)}`);
      if (this.callbacks.onAuthRejected !== undefined) {
        this.callbacks.onAuthRejected();
      }
      throw new Error(`AUTH_REJECTED_${resp.statusCode}`);
    }
    return '';
  }

  async fetchShellSnapshotHttp(): Promise<Record<string, Object> | null> {
    if (this.httpBaseUrl.length === 0) {
      return null;
    }
    const url = `${this.httpBaseUrl}/api/orchestration/shell?omitIdleSubagents=true`;
    const headers = await this.buildAuthHeaders('GET', url, this.accessToken, this.tokenType, true);
    const resp = await this.httpRequestStream(url, headers, 45000);
    if (resp.statusCode >= 200 && resp.statusCode < 300) {
      return this.parseJsonObjectStrict(resp.body);
    }
    return null;
  }

  async uploadBinaryToUrl(fullUrl: string, bytes: ArrayBuffer, mimeType: string): Promise<number> {
    const client = http.createHttp();
    try {
      const headers: Record<string, string> = {
        'Content-Type': mimeType || 'application/octet-stream',
        'Content-Length': String(bytes.byteLength)
      };
      const res = await client.request(fullUrl, {
        method: http.RequestMethod.POST,
        header: headers,
        extraData: bytes,
        connectTimeout: 20000,
        readTimeout: 60000
      });
      return res.responseCode;
    } finally {
      client.destroy();
    }
  }

  async downloadBinaryFromUrl(fullUrl: string): Promise<ArrayBuffer | null> {
    const client = http.createHttp();
    try {
      const headers: Record<string, string> = {
        'Accept': 'image/*,*/*;q=0.8'
      };
      // P0-5 fix: enforce strict Origin boundary before attaching host Authorization / DPoP headers
      const isSameOrigin = this.httpBaseUrl.length > 0 && (
        fullUrl === this.httpBaseUrl ||
        fullUrl.startsWith(`${this.httpBaseUrl}/`) ||
        fullUrl.startsWith(`${this.httpBaseUrl}?`)
      );
      if (isSameOrigin && this.accessToken.length > 0) {
        if (this.tokenType === 'DPoP') {
          headers['Authorization'] = `DPoP ${this.accessToken}`;
          headers['DPoP'] = await this.dpopSigner.createProof('GET', fullUrl, this.accessToken);
        } else {
          headers['Authorization'] = `Bearer ${this.accessToken}`;
        }
      }
      const res = await client.request(fullUrl, {
        method: http.RequestMethod.GET,
        header: headers,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        connectTimeout: 12000,
        readTimeout: 25000
      });
      if (res.responseCode >= 200 && res.responseCode < 300 && res.result instanceof ArrayBuffer) {
        return res.result as ArrayBuffer;
      }
      return null;
    } catch (_e) {
      return null;
    } finally {
      client.destroy();
    }
  }

  async fetchThreadSnapshotHttp(
    threadId: string,
    onProgress?: (receivedBytes: number, totalBytes: number) => void
  ): Promise<Record<string, Object> | null> {
    if (this.httpBaseUrl.length === 0 || threadId.length === 0) {
      return null;
    }
    const url = `${this.httpBaseUrl}/api/orchestration/threads/${encodeURIComponent(threadId)}`;
    const headers = await this.buildAuthHeaders('GET', url, this.accessToken, this.tokenType, true);
    const resp = await this.httpRequestStream(url, headers, 90000, onProgress);
    if (resp.statusCode >= 200 && resp.statusCode < 300) {
      return this.parseJsonObjectStrict(resp.body);
    }
    throw new Error(`HTTP ${resp.statusCode}`);
  }

  /**
   * Protocol v2 bounded thread window fetch (`GET /api/orchestration/threads/:id/bounded?pruneOffWindowMessages=1`).
   * Downloads ONLY the recent turn window (~150-400KB instead of 10-15MB full history) in plain standard projection format
   * for sub-100ms cold-open & <5ms disk persistence, transparently falling back to full snapshot on older servers (404/405/501).
   */
  async fetchThreadBoundedSnapshotHttp(
    threadId: string,
    onProgress?: (receivedBytes: number, totalBytes: number) => void
  ): Promise<Record<string, Object> | null> {
    if (this.httpBaseUrl.length === 0 || threadId.length === 0) {
      return null;
    }
    const url = `${this.httpBaseUrl}/api/orchestration/threads/${encodeURIComponent(threadId)}/bounded?pruneOffWindowMessages=1`;
    const headers = await this.buildAuthHeaders('GET', url, this.accessToken, this.tokenType, true);
    const resp = await this.httpRequestStream(url, headers, 60000, onProgress);
    if (resp.statusCode >= 200 && resp.statusCode < 300) {
      const parsed = this.parseJsonObjectStrict(resp.body);
      if (parsed !== null && parsed['projection'] !== undefined) {
        return parsed;
      }
    }
    if (resp.statusCode === 404 || resp.statusCode === 405 || resp.statusCode === 501) {
      return this.fetchThreadSnapshotHttp(threadId, onProgress);
    }
    throw new Error(`HTTP ${resp.statusCode}`);
  }

  async connect(
    httpBaseUrl: string,
    accessToken: string,
    tokenType: AuthTokenScheme = 'Bearer'
  ): Promise<void> {
    this.disconnect();
    this.destroyed = false;
    const seq = ++this.connectSeq;
    const baseUrl = PairingParser.normalizeHostUrl(httpBaseUrl);
    this.httpBaseUrl = baseUrl;
    this.accessToken = accessToken;
    this.tokenType = tokenType;
    this.reconnectAttempts = 0;
    await this.openSocketInternal(seq, baseUrl, accessToken, tokenType);
  }

  private async openSocketInternal(
    seq: number,
    baseUrl: string,
    accessToken: string,
    tokenType: AuthTokenScheme
  ): Promise<void> {
    if (this.destroyed || seq !== this.connectSeq || baseUrl.length === 0) {
      return;
    }
    this.connecting = true;
    this.connectStartedAt = Date.now();
    let ticket = '';
    try {
      ticket = await this.issueWebSocketTicket(baseUrl, accessToken, tokenType);
    } catch (e) {
      if (this.destroyed || seq !== this.connectSeq) {
        return;
      }
      const msg = String(e);
      if (msg.indexOf('AUTH_REJECTED_') >= 0) {
        this.handleSocketDrop('auth_rejected', seq);
        return;
      }
      this.callbacks.onDiagnostic('warn', 'auth', `WS ticket fallback: ${msg}`);
    }

    if (this.destroyed || seq !== this.connectSeq || this.connected) {
      return;
    }

    const wsBase = PairingParser.toWebSocketBaseUrl(baseUrl);
    const wsPathUrl = `${wsBase}/ws`;
    const params: string[] = [
      `orchestrationProtocol=${ORCHESTRATION_PROTOCOL_VERSION}`,
      'clientCapabilities=settingsSecretReferences,httpUsageLimitSources',
      'clientSurface=mobile',
      'clientOs=HarmonyOS'
    ];
    if (ticket.length > 0) {
      params.push(`wsTicket=${encodeURIComponent(ticket)}`);
      if (tokenType === 'DPoP') {
        // RFC 9449 DPoP WS upgrade proof: GET https(or http)://host/ws with ath = sha256(wsTicket)
        const httpWsUrl = `${baseUrl}/ws`;
        try {
          const upgradeProof = await this.dpopSigner.createProof('GET', httpWsUrl, ticket);
          if (this.destroyed || seq !== this.connectSeq) {
            return;
          }
          params.push(`dpop=${encodeURIComponent(upgradeProof)}`);
        } catch (err) {
          this.callbacks.onDiagnostic('error', 'dpop', `WS upgrade DPoP proof failed: ${String(err)}`);
        }
      }
    }
    if (this.destroyed || seq !== this.connectSeq || this.connected) {
      return;
    }
    const wsUrl = `${wsPathUrl}?${params.join('&')}`;

    this.closeSocketOnly();
    this.clearConnectWatchdog();
    const socket = webSocket.createWebSocket();
    this.ws = socket;

    // Handshake timeout watchdog: HarmonyOS socket.connect() can hang 60-120s on a 5G/VPN blackhole
    // without emitting open/error/close. Force-cycle after 10s so exponential reconnect keeps moving!
    this.connectWatchdogTimer = setTimeout(() => {
      this.connectWatchdogTimer = -1;
      if (this.ws !== socket || this.connected || this.destroyed || seq !== this.connectSeq) {
        return;
      }
      this.callbacks.onDiagnostic('warn', 'ws', 'WS handshake timed out (10s), cycling socket');
      this.closeSocketOnly();
      this.handleSocketDrop('connect_timeout', seq);
    }, 10000);

    socket.on('open', () => {
      if (this.ws !== socket || this.destroyed || seq !== this.connectSeq) {
        return;
      }
      this.clearConnectWatchdog();
      this.connecting = false;
      this.connected = true;
      this.reconnectAttempts = 0;
      this.lastInboundAt = Date.now();
      const latency = Math.max(1, Date.now() - this.connectStartedAt);
      this.callbacks.onDiagnostic('info', 'ws', `Connected (${tokenType}) to ${baseUrl} (${latency}ms)`);
      this.startHeartbeat(seq);
      this.callbacks.onConnected(latency);
    });

    socket.on('message', (_err, value: string | ArrayBuffer) => {
      if (this.ws !== socket || this.destroyed || seq !== this.connectSeq) {
        return;
      }
      this.lastInboundAt = Date.now();
      if (this.fgProbeTimer !== -1) {
        clearTimeout(this.fgProbeTimer);
        this.fgProbeTimer = -1;
      }
      if (typeof value === 'string') {
        this.handleInboundFrame(value);
      }
    });

    socket.on('close', (_err, value) => {
      if (this.ws !== socket || seq !== this.connectSeq) {
        return;
      }
      const reason = value ? `${value.code} ${value.reason}` : 'closed';
      this.handleSocketDrop(reason, seq);
    });

    socket.on('error', (err) => {
      if (this.ws !== socket || seq !== this.connectSeq) {
        return;
      }
      this.callbacks.onDiagnostic('error', 'ws', `Socket error: ${JSON.stringify(err)}`);
      this.handleSocketDrop('socket_error', seq);
    });

    const connectHeaders: Record<string, string> = {};
    if (accessToken.length > 0 && ticket.length === 0 && tokenType === 'Bearer') {
      connectHeaders['Authorization'] = `Bearer ${accessToken}`;
    }

    try {
      await socket.connect(wsUrl, { header: connectHeaders });
    } catch (err) {
      if (this.ws !== socket || seq !== this.connectSeq) {
        return;
      }
      this.callbacks.onDiagnostic('error', 'ws', `Connect failed: ${String(err)}`);
      this.handleSocketDrop('connect_failed', seq);
    }
  }

  private clearConnectWatchdog(): void {
    if (this.connectWatchdogTimer !== -1) {
      clearTimeout(this.connectWatchdogTimer);
      this.connectWatchdogTimer = -1;
    }
  }

  private handleSocketDrop(reason: string, seq: number): void {
    if (seq !== this.connectSeq) {
      return;
    }
    this.clearConnectWatchdog();
    this.closeSocketOnly();
    const wasConnected = this.connected;
    this.connected = false;
    this.connecting = false;
    this.stopHeartbeat();
    this.rejectAllPending(new Error(`Disconnected: ${reason}`));
    this.activeStreams.clear();
    if (wasConnected || this.reconnectAttempts === 0) {
      this.callbacks.onDisconnected(reason);
    }
    // P1-3 fix: never spin an infinite reconnect storm on 401/403 auth_rejected;
    // wait for explicit token recovery or user re-pairing.
    if (reason !== 'auth_rejected' && !this.destroyed && seq === this.connectSeq && this.httpBaseUrl.length > 0) {
      this.scheduleReconnect(seq);
    }
  }

  pauseForBackground(): void {
    this.clearConnectWatchdog();
    this.connecting = false;
    this.stopHeartbeat();
    if (this.reconnectTimer !== -1) {
      clearTimeout(this.reconnectTimer);
      this.reconnectTimer = -1;
    }
  }

  private scheduleReconnect(seq: number): void {
    if (this.reconnectTimer !== -1 || this.destroyed || seq !== this.connectSeq) {
      return;
    }
    this.reconnectAttempts++;
    const delayMs = Math.min(10000, 300 * Math.pow(2, Math.min(5, this.reconnectAttempts - 1)));
    this.callbacks.onDiagnostic('info', 'ws', `Reconnecting in ${delayMs}ms (attempt ${this.reconnectAttempts})`);
    this.reconnectTimer = setTimeout(() => {
      this.reconnectTimer = -1;
      if (!this.destroyed && seq === this.connectSeq && !this.connected && !this.connecting) {
        const nextSeq = ++this.connectSeq;
        this.openSocketInternal(nextSeq, this.httpBaseUrl, this.accessToken, this.tokenType).catch((_e: Error) => {});
      }
    }, delayMs);
  }

  /**
   * Called on HarmonyOS foreground resume or network path recovery:
   * - If disconnected with a pending backoff timer, reconnect immediately (0ms), NEVER interrupting an active in-flight handshake.
   * - If seemingly connected (and idle >= 1s), send an immediate Ping with a 2.2s watchdog to detect
   *   sockets silently frozen/reaped by the OS or 5G/VPN handoff.
   */
  verifyAliveOrReconnect(): void {
    if (this.destroyed || this.httpBaseUrl.length === 0) {
      return;
    }
    if (!this.connected || this.ws === null) {
      if (this.connecting && Date.now() - this.connectStartedAt < 10000) {
        return;
      }
      if (this.reconnectTimer !== -1) {
        clearTimeout(this.reconnectTimer);
        this.reconnectTimer = -1;
      }
      this.reconnectAttempts = 0;
      const nextSeq = ++this.connectSeq;
      this.openSocketInternal(nextSeq, this.httpBaseUrl, this.accessToken, this.tokenType).catch((_e: Error) => {});
      return;
    }
    if (Date.now() - this.lastInboundAt < 1000) {
      if (this.pingTimer === -1) {
        this.startHeartbeat(this.connectSeq);
      }
      return;
    }
    const seq = this.connectSeq;
    const probeSentAt = Date.now();
    this.startHeartbeat(seq);
    this.sendRaw('{"_tag":"Ping"}');
    if (this.fgProbeTimer !== -1) {
      clearTimeout(this.fgProbeTimer);
    }
    this.fgProbeTimer = setTimeout(() => {
      this.fgProbeTimer = -1;
      if (!this.connected || seq !== this.connectSeq || this.destroyed) {
        return;
      }
      if (this.lastInboundAt < probeSentAt) {
        this.callbacks.onDiagnostic('warn', 'ws', 'Foreground probe timed out (2.2s), cycling stale socket');
        this.closeSocketOnly();
        this.reconnectAttempts = 0;
        this.handleSocketDrop('foreground_stale', seq);
      }
    }, 2200);
  }

  private startHeartbeat(seq: number): void {
    this.stopHeartbeat();
    this.pingTimer = setInterval(() => {
      if (!this.connected || this.ws === null || seq !== this.connectSeq) {
        return;
      }
      const silentMs = Date.now() - this.lastInboundAt;
      if (silentMs > 12000) {
        this.callbacks.onDiagnostic('warn', 'ws', 'Ping timeout (12s silence), cycling socket');
        this.closeSocketOnly();
        this.handleSocketDrop('ping_timeout', seq);
        return;
      }
      this.sendRaw('{"_tag":"Ping"}');
    }, 4000);
  }

  private stopHeartbeat(): void {
    if (this.pingTimer !== -1) {
      clearInterval(this.pingTimer);
      this.pingTimer = -1;
    }
    if (this.fgProbeTimer !== -1) {
      clearTimeout(this.fgProbeTimer);
      this.fgProbeTimer = -1;
    }
  }

  callRpc(tag: string, payload: Object, timeoutMs: number = 15000): Promise<Object | null> {
    if (!this.connected || this.ws === null) {
      return Promise.reject(new Error('Not connected to T3 server'));
    }
    const id = String(this.nextRequestId++);
    const frameObj: Record<string, Object> = {};
    frameObj['_tag'] = 'Request';
    frameObj['id'] = id;
    frameObj['tag'] = tag;
    frameObj['payload'] = payload;
    frameObj['headers'] = [];
    const frame = JSON.stringify(frameObj);
    return new Promise<Object | null>((resolve, reject) => {
      const timerId = setTimeout(() => {
        if (this.pending.has(id)) {
          this.pending.delete(id);
          reject(new Error(`RPC timeout: ${tag}`));
        }
      }, timeoutMs);
      this.pending.set(id, { resolve, reject, timerId });
      this.sendRaw(frame);
    });
  }

  subscribeStream(tag: string, payload: Object): string {
    if (!this.connected || this.ws === null) {
      return '';
    }
    const id = String(this.nextRequestId++);
    this.activeStreams.add(id);
    const frameObj: Record<string, Object> = {};
    frameObj['_tag'] = 'Request';
    frameObj['id'] = id;
    frameObj['tag'] = tag;
    frameObj['payload'] = payload;
    frameObj['headers'] = [];
    this.sendRaw(JSON.stringify(frameObj));
    return id;
  }

  unsubscribeStream(requestId: string): void {
    if (requestId.length === 0 || !this.activeStreams.has(requestId)) {
      return;
    }
    this.activeStreams.delete(requestId);
    this.sendRaw(JSON.stringify({ _tag: 'Interrupt', requestId: requestId }));
  }

  private handleInboundFrame(raw: string): void {
    let parsed: Object | null = null;
    try {
      parsed = JSON.parse(raw) as Object;
    } catch (_e) {
      return;
    }
    if (parsed === null || typeof parsed !== 'object') {
      return;
    }
    if (Array.isArray(parsed)) {
      const list = parsed as Object[];
      for (let i = 0; i < list.length; i++) {
        this.processSingleFrame(list[i] as Record<string, Object>);
      }
      return;
    }
    this.processSingleFrame(parsed as Record<string, Object>);
  }

  private processSingleFrame(frame: Record<string, Object>): void {
    const tag = this.readString(frame, '_tag');
    if (tag === 'Pong') {
      return;
    }
    if (tag === 'Ping') {
      this.sendRaw('{"_tag":"Pong"}');
      return;
    }
    const requestId = this.readString(frame, 'requestId');
    if (tag === 'Chunk') {
      const valuesObj = frame['values'];
      const values: Object[] = Array.isArray(valuesObj) ? (valuesObj as Object[]) : [];
      if (this.activeStreams.has(requestId)) {
        this.sendRaw(JSON.stringify({ _tag: 'Ack', requestId: requestId }));
        this.callbacks.onStreamChunk(requestId, values);
      }
      return;
    }
    if (tag === 'Exit') {
      const wasActiveStream = this.activeStreams.delete(requestId);
      const pendingReq = this.pending.get(requestId);
      if (pendingReq !== undefined) {
        clearTimeout(pendingReq.timerId);
        this.pending.delete(requestId);
        const exitObj = frame['exit'] as Record<string, Object> | undefined;
        if (exitObj !== undefined && this.readString(exitObj, '_tag') === 'Success') {
          pendingReq.resolve(exitObj['value'] !== undefined ? exitObj['value'] : null);
        } else {
          pendingReq.reject(new Error(JSON.stringify(exitObj ?? frame)));
        }
      } else if (wasActiveStream && this.callbacks.onStreamExit !== undefined) {
        const exitObj = frame['exit'] as Record<string, Object> | undefined;
        const exitTag = exitObj !== undefined ? this.readString(exitObj, '_tag') : 'Exit';
        this.callbacks.onStreamExit(requestId, exitTag || 'Exit');
      }
    }
  }

  private sendRaw(payload: string): void {
    if (this.ws === null) {
      return;
    }
    const seq = this.connectSeq;
    this.ws.send(payload).catch((err: Error) => {
      hilog.warn(DOMAIN, TAG, 'WS send failed: %{public}s', err.message);
      const now = Date.now();
      if (this.connected && !this.destroyed && seq === this.connectSeq && now - this.lastSendFailProbeAt >= 2000) {
        this.lastSendFailProbeAt = now;
        this.callbacks.onDiagnostic('warn', 'ws', `WS send failed (${err.message}), verifying socket liveness`);
        this.verifyAliveOrReconnect();
      }
    });
  }

  private closeSocketOnly(): void {
    if (this.ws !== null) {
      const target = this.ws;
      this.ws = null;
      try {
        target.off('open');
        target.off('message');
        target.off('close');
        target.off('error');
      } catch (_e) {}
      try {
        target.close().catch((_e: Error) => {});
      } catch (_e) {}
    }
  }

  private rejectAllPending(err: Error): void {
    this.pending.forEach((req: PendingRpcRequest) => {
      clearTimeout(req.timerId);
      req.reject(err);
    });
    this.pending.clear();
  }

  disconnect(): void {
    this.destroyed = true;
    this.connectSeq++;
    this.connected = false;
    this.connecting = false;
    this.clearConnectWatchdog();
    this.stopHeartbeat();
    if (this.reconnectTimer !== -1) {
      clearTimeout(this.reconnectTimer);
      this.reconnectTimer = -1;
    }
    this.closeSocketOnly();
    this.rejectAllPending(new Error('Disconnected'));
    this.activeStreams.clear();
  }

  /**
   * Unlimited-size streaming HTTP GET via HarmonyOS `requestInStream`.
   * Completely bypasses the default 5 MB `http.request()` response cap (supports 5MB–100MB+ threads
   * across ALL HarmonyOS API versions 12–26) and reports live download progress over Tailscale/Relay.
   */
  private async httpRequestStream(
    url: string,
    headers: Record<string, string>,
    readTimeoutMs: number = 90000,
    onProgress?: (receivedBytes: number, totalBytes: number) => void
  ): Promise<HttpResponseData> {
    const client = http.createHttp();
    const decoder = util.TextDecoder.create('utf-8', { ignoreBOM: true });
    const textChunks: string[] = [];
    let totalReceivedBytes = 0;
    let lastProgressReportMs = 0;

    client.on('dataReceive', (data: ArrayBuffer) => {
      if (data.byteLength <= 0) {
        return;
      }
      totalReceivedBytes += data.byteLength;
      try {
        const chunkStr = decoder.decodeToString(new Uint8Array(data), { stream: true });
        if (chunkStr.length > 0) {
          textChunks.push(chunkStr);
        }
      } catch (_e) {}
      if (onProgress !== undefined) {
        const now = Date.now();
        if (now - lastProgressReportMs >= 140) {
          lastProgressReportMs = now;
          onProgress(totalReceivedBytes, 0);
        }
      }
    });

    if (onProgress !== undefined) {
      client.on('dataReceiveProgress', (info: http.DataReceiveProgressInfo) => {
        const now = Date.now();
        if (now - lastProgressReportMs >= 140) {
          lastProgressReportMs = now;
          const recv = info.receiveSize > 0 ? info.receiveSize : totalReceivedBytes;
          const tot = info.totalSize > 0 ? info.totalSize : 0;
          onProgress(recv, tot);
        }
      });
    }

    try {
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        header: headers,
        connectTimeout: 15000,
        readTimeout: readTimeoutMs,
        maxLimit: 100 * 1024 * 1024
      };
      const statusCode = await client.requestInStream(url, options);
      try {
        const tail = decoder.decodeToString(new Uint8Array(0), { stream: false });
        if (tail.length > 0) {
          textChunks.push(tail);
        }
      } catch (_e) {}
      if (onProgress !== undefined && totalReceivedBytes > 0) {
        onProgress(totalReceivedBytes, totalReceivedBytes);
      }
      return {
        statusCode,
        body: textChunks.join('')
      };
    } finally {
      try {
        client.off('dataReceive');
        client.off('dataReceiveProgress');
      } catch (_e) {}
      client.destroy();
    }
  }

  private async httpRequest(
    url: string,
    method: http.RequestMethod,
    body: string,
    headers: Record<string, string>
  ): Promise<HttpResponseData> {
    const client = http.createHttp();
    try {
      const options: http.HttpRequestOptions = {
        method: method,
        header: headers,
        connectTimeout: 12000,
        readTimeout: 30000,
        maxLimit: 50 * 1024 * 1024,
        expectDataType: http.HttpDataType.STRING
      };
      if (body.length > 0 && method !== http.RequestMethod.GET) {
        options.extraData = body;
      }
      const res = await client.request(url, options);
      return {
        statusCode: res.responseCode,
        body: typeof res.result === 'string' ? res.result : ''
      };
    } finally {
      client.destroy();
    }
  }

  private parseJsonObjectStrict(text: string): Record<string, Object> | null {
    const trimmed = text.trim();
    if (trimmed.length === 0) {
      return null;
    }
    try {
      const obj = JSON.parse(trimmed) as Object;
      if (obj !== null && typeof obj === 'object' && !Array.isArray(obj)) {
        const rec = obj as Record<string, Object>;
        if (Object.keys(rec).length > 0) {
          return rec;
        }
      }
    } catch (_e) {}
    return null;
  }

  private parseJsonObject(text: string): Record<string, Object> {
    try {
      const obj = JSON.parse(text) as Record<string, Object>;
      if (obj !== null && typeof obj === 'object') {
        return obj;
      }
    } catch (_e) {}
    return {};
  }

  private readString(obj: Record<string, Object>, key: string): string {
    const val = obj[key];
    return typeof val === 'string' ? val : '';
  }

  private readNumber(obj: Record<string, Object>, key: string): number {
    const val = obj[key];
    return typeof val === 'number' ? val : 0;
  }
}
