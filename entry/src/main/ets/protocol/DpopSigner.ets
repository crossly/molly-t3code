import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0003;
const TAG = 'DpopSigner';

export interface DpopPublicJwk {
  kty: string;
  crv: string;
  x: string;
  y: string;
}

export interface PersistedDpopKeyPair {
  pubBase64: string;
  priBase64: string;
}

/**
 * Native HarmonyOS RFC 9449 ES256 DPoP signer backed by @kit.CryptoArchitectureKit (ECC256 / P-256).
 * Matches @t3tools/client-runtime/relay/dpopProof.ts:
 * - Generates & persists a P-256 keypair so the device's RFC 7638 JWK thumbprint stays stable
 * - Produces ES256 dpop+jwt proofs with raw 64-byte IEEE P1363 (r || s) signatures
 * - Computes SHA-256 base64url `ath` access-token hashes when binding to DPoP tokens or WS tickets
 */
export class DpopSigner {
  private keyPair: cryptoFramework.KeyPair | null = null;
  private publicJwk: DpopPublicJwk | null = null;
  private cachedThumbprint: string = '';
  private loadKeyFn: (() => PersistedDpopKeyPair | null) | null = null;
  private saveKeyFn: ((pair: PersistedDpopKeyPair) => void) | null = null;
  private initPromise: Promise<void> | null = null;
  private base64Helper: util.Base64Helper = new util.Base64Helper();
  private textEncoder: util.TextEncoder = new util.TextEncoder();

  configureStorage(
    loadKey: () => PersistedDpopKeyPair | null,
    saveKey: (pair: PersistedDpopKeyPair) => void
  ): void {
    this.loadKeyFn = loadKey;
    this.saveKeyFn = saveKey;
  }

  async ensureInitialized(): Promise<void> {
    if (this.keyPair !== null && this.publicJwk !== null && this.cachedThumbprint.length > 0) {
      return;
    }
    if (this.initPromise !== null) {
      return await this.initPromise;
    }
    const run = this.doInitialize();
    this.initPromise = run;
    try {
      await run;
    } finally {
      if (this.initPromise === run) {
        this.initPromise = null;
      }
    }
  }

  private async doInitialize(): Promise<void> {
    if (this.keyPair !== null && this.publicJwk !== null && this.cachedThumbprint.length > 0) {
      return;
    }
    const generator = cryptoFramework.createAsyKeyGenerator('ECC256');
    let pair: cryptoFramework.KeyPair | null = null;

    if (this.loadKeyFn !== null) {
      const saved = this.loadKeyFn();
      if (saved !== null && saved.pubBase64.length > 0 && saved.priBase64.length > 0) {
        try {
          const pubBytes = this.base64Helper.decodeSync(saved.pubBase64);
          const priBytes = this.base64Helper.decodeSync(saved.priBase64);
          pair = await generator.convertKey({ data: pubBytes }, { data: priBytes });
        } catch (err) {
          hilog.warn(DOMAIN, TAG, 'Failed to restore persisted DPoP key, regenerating: %{public}s', String(err));
          pair = null;
        }
      }
    }

    if (pair === null) {
      pair = await generator.generateKeyPair();
      if (this.saveKeyFn !== null) {
        try {
          const pubEncoded = pair.pubKey.getEncoded();
          const priEncoded = pair.priKey.getEncoded();
          this.saveKeyFn({
            pubBase64: this.base64Helper.encodeToStringSync(pubEncoded.data),
            priBase64: this.base64Helper.encodeToStringSync(priEncoded.data)
          });
        } catch (err) {
          hilog.warn(DOMAIN, TAG, 'Failed to persist DPoP keypair: %{public}s', String(err));
        }
      }
    }

    const rawX = pair.pubKey.getAsyKeySpec(cryptoFramework.AsyKeySpecItem.ECC_PK_X_BN);
    const rawY = pair.pubKey.getAsyKeySpec(cryptoFramework.AsyKeySpecItem.ECC_PK_Y_BN);
    const xBytes = this.bigIntToFixed32Bytes(rawX);
    const yBytes = this.bigIntToFixed32Bytes(rawY);

    const jwk: DpopPublicJwk = {
      kty: 'EC',
      crv: 'P-256',
      x: this.toBase64Url(xBytes),
      y: this.toBase64Url(yBytes)
    };

    // RFC 7638 canonical JSON order: crv, kty, x, y
    const canonicalJwk = `{"crv":"${jwk.crv}","kty":"${jwk.kty}","x":"${jwk.x}","y":"${jwk.y}"}`;
    this.cachedThumbprint = await this.sha256Base64Url(canonicalJwk);
    this.keyPair = pair;
    this.publicJwk = jwk;
    hilog.info(DOMAIN, TAG, 'DPoP P-256 signer ready, jkt=%{public}s', this.cachedThumbprint.substring(0, 12));
  }

  async getThumbprint(): Promise<string> {
    await this.ensureInitialized();
    return this.cachedThumbprint;
  }

  async createProof(method: string, url: string, accessToken: string = ''): Promise<string> {
    await this.ensureInitialized();
    if (this.keyPair === null || this.publicJwk === null) {
      throw new Error('DPoP signer not initialized');
    }

    const htu = DpopSigner.normalizeHtu(url);
    if (htu.length === 0) {
      throw new Error(`Invalid DPoP URL: ${url}`);
    }

    const headerObj: Record<string, Object> = {};
    headerObj['typ'] = 'dpop+jwt';
    headerObj['alg'] = 'ES256';
    const jwkObj: Record<string, string> = {};
    jwkObj['kty'] = this.publicJwk.kty;
    jwkObj['crv'] = this.publicJwk.crv;
    jwkObj['x'] = this.publicJwk.x;
    jwkObj['y'] = this.publicJwk.y;
    headerObj['jwk'] = jwkObj;

    const payloadObj: Record<string, Object> = {};
    payloadObj['htm'] = method.toUpperCase();
    payloadObj['htu'] = htu;
    payloadObj['jti'] = this.randomUuidV4();
    payloadObj['iat'] = Math.floor(Date.now() / 1000);
    if (accessToken.length > 0) {
      payloadObj['ath'] = await this.sha256Base64Url(accessToken);
    }

    const headerB64 = this.toBase64Url(this.utf8Bytes(JSON.stringify(headerObj)));
    const payloadB64 = this.toBase64Url(this.utf8Bytes(JSON.stringify(payloadObj)));
    const signingInput = `${headerB64}.${payloadB64}`;

    const signer = cryptoFramework.createSign('ECC256|SHA256');
    await signer.init(this.keyPair.priKey);
    const derSig = await signer.sign({ data: this.utf8Bytes(signingInput) });
    const rawSig = this.derToRawEs256(derSig.data);
    return `${signingInput}.${this.toBase64Url(rawSig)}`;
  }

  /**
   * Short 8-char verification code (XXXX-XXXX) matching `connectDeviceVerificationCode`
   * in `@t3tools/contracts/auth`, shown on both this device and the host approval dialog.
   */
  static connectDeviceVerificationCode(proofKeyThumbprint: string): string {
    const b64Alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';
    const codeAlphabet = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
    let code = '';
    const slice = proofKeyThumbprint.substring(0, 8);
    for (let i = 0; i < slice.length; i++) {
      const idx = b64Alphabet.indexOf(slice.charAt(i));
      const value = idx >= 0 ? idx : 0;
      code += codeAlphabet.charAt(value % codeAlphabet.length);
    }
    while (code.length < 8) {
      code += '2';
    }
    return `${code.substring(0, 4)}-${code.substring(4, 8)}`;
  }

  /**
   * Normalize URL to RFC 9449 `htu` (scheme + lowercase host + port if non-default + pathname, no query/fragment).
   */
  static normalizeHtu(rawUrl: string): string {
    const trimmed = rawUrl.trim();
    const match = /^(https?):\/\/([^/?#]+)([^?#]*)/i.exec(trimmed);
    if (!match) {
      return '';
    }
    const scheme = match[1].toLowerCase();
    let authority = match[2].toLowerCase();
    if (scheme === 'http' && authority.endsWith(':80')) {
      authority = authority.substring(0, authority.length - 3);
    } else if (scheme === 'https' && authority.endsWith(':443')) {
      authority = authority.substring(0, authority.length - 4);
    }
    const pathname = match[3].length > 0 ? match[3] : '/';
    return `${scheme}://${authority}${pathname}`;
  }

  private async sha256Base64Url(text: string): Promise<string> {
    const md = cryptoFramework.createMd('SHA256');
    await md.update({ data: this.utf8Bytes(text) });
    const digest = await md.digest();
    return this.toBase64Url(digest.data);
  }

  private utf8Bytes(text: string): Uint8Array {
    return this.textEncoder.encodeInto(text);
  }

  private toBase64Url(bytes: Uint8Array): string {
    const b64 = this.base64Helper.encodeToStringSync(bytes);
    return b64.replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '');
  }

  private bigIntToFixed32Bytes(val: bigint | string | number): Uint8Array {
    let hex = '';
    if (typeof val === 'bigint') {
      hex = val.toString(16);
    } else if (typeof val === 'number') {
      hex = Math.floor(val).toString(16);
    } else {
      hex = String(val).replace(/^0x/i, '');
    }
    if (hex.length > 64) {
      hex = hex.substring(hex.length - 64);
    }
    while (hex.length < 64) {
      hex = '0' + hex;
    }
    const out = new Uint8Array(32);
    for (let i = 0; i < 32; i++) {
      out[i] = parseInt(hex.substring(i * 2, i * 2 + 2), 16);
    }
    return out;
  }

  /**
   * Convert ASN.1 DER encoded ECDSA signature (SEQUENCE { INTEGER r, INTEGER s })
   * to fixed 64-byte raw IEEE P1363 format (r || s) required by JWS ES256.
   */
  private derToRawEs256(der: Uint8Array): Uint8Array {
    if (der.length === 64 && der[0] !== 0x30) {
      return der;
    }
    if (der.length < 8 || der[0] !== 0x30) {
      throw new Error(`Unexpected ECDSA signature format (len=${der.length})`);
    }
    let offset = 2;
    if ((der[1] & 0x80) !== 0) {
      const lenBytes = der[1] & 0x7f;
      offset = 2 + lenBytes;
    }
    if (der[offset] !== 0x02) {
      throw new Error('Invalid DER ECDSA signature: missing INTEGER r');
    }
    const rLen = der[offset + 1];
    const rStart = offset + 2;
    const rSlice = der.subarray(rStart, rStart + rLen);
    offset = rStart + rLen;

    if (der[offset] !== 0x02) {
      throw new Error('Invalid DER ECDSA signature: missing INTEGER s');
    }
    const sLen = der[offset + 1];
    const sStart = offset + 2;
    const sSlice = der.subarray(sStart, sStart + sLen);

    const raw = new Uint8Array(64);
    this.copyCoordinateTo32(rSlice, raw, 0);
    this.copyCoordinateTo32(sSlice, raw, 32);
    return raw;
  }

  private copyCoordinateTo32(src: Uint8Array, dst: Uint8Array, dstOffset: number): void {
    let start = 0;
    while (start < src.length && src[start] === 0 && (src.length - start) > 32) {
      start++;
    }
    const trimmed = src.subarray(start);
    const len = Math.min(32, trimmed.length);
    const srcOffset = trimmed.length - len;
    const pad = 32 - len;
    for (let i = 0; i < len; i++) {
      dst[dstOffset + pad + i] = trimmed[srcOffset + i];
    }
  }

  private randomUuidV4(): string {
    try {
      const rand = cryptoFramework.createRandom();
      const bytes = rand.generateRandomSync(16).data;
      bytes[6] = (bytes[6] & 0x0f) | 0x40;
      bytes[8] = (bytes[8] & 0x3f) | 0x80;
      const hex: string[] = [];
      for (let i = 0; i < 16; i++) {
        hex.push(bytes[i].toString(16).padStart(2, '0'));
      }
      return `${hex[0]}${hex[1]}${hex[2]}${hex[3]}-${hex[4]}${hex[5]}-${hex[6]}${hex[7]}-${hex[8]}${hex[9]}-${hex[10]}${hex[11]}${hex[12]}${hex[13]}${hex[14]}${hex[15]}`;
    } catch (_e) {
      const part = (): string => Math.floor(Math.random() * 0x10000).toString(16).padStart(4, '0');
      return `${part()}${part()}-${part()}-4${part().substring(1)}-a${part().substring(1)}-${part()}${part()}${part()}`;
    }
  }
}
