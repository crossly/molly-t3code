/**
 * HarmonyOS port of T3 Code Mobile pairing URL & QR payload parser.
 * Supports:
 * - https://host/#token=<code>
 * - http://192.168.1.100:3773/#token=<code>
 * - https://host/?token=<code>
 * - t3code://connections/new?pairingUrl=<encoded>
 * - molly-t3://pair?pairingUrl=<encoded>
 */

export interface ParsedPairingResult {
  host: string;
  code: string;
}

export class PairingParser {
  static isIpLiteral(rawHost: string): boolean {
    const clean = rawHost.replace(/^https?:\/\//i, '').split('/')[0];
    if (clean.startsWith('[')) {
      // Bracketed IPv6 literal e.g. [::1]:3773 or [fe80::1]
      const endBracket = clean.indexOf(']');
      const v6 = endBracket > 1 ? clean.substring(1, endBracket) : '';
      return v6.indexOf(':') >= 0;
    }
    const colonCount = clean.split(':').length - 1;
    if (colonCount >= 2) {
      // Unbracketed IPv6 literal e.g. ::1 or fe80::1
      return /^[0-9a-fA-F:]+$/.test(clean);
    }
    const hostOnly = clean.indexOf(':') >= 0
      ? clean.substring(0, clean.indexOf(':'))
      : clean;
    if (hostOnly === 'localhost') {
      return true;
    }
    const octets = hostOnly.split('.');
    if (octets.length !== 4) {
      return false;
    }
    for (let i = 0; i < 4; i++) {
      const part = octets[i];
      if (!/^\d{1,3}$/.test(part)) {
        return false;
      }
      const num = Number(part);
      if (num < 0 || num > 255) {
        return false;
      }
    }
    return true;
  }

  static normalizeHostUrl(rawHost: string): string {
    const trimmed = rawHost.trim().replace(/\/+$/, '');
    if (trimmed.length === 0) {
      return '';
    }
    if (/^https?:\/\//i.test(trimmed)) {
      return trimmed;
    }
    const scheme = PairingParser.isIpLiteral(trimmed) ? 'http' : 'https';
    return `${scheme}://${trimmed}`;
  }

  private static safeDecode(raw: string): string {
    try {
      return decodeURIComponent(raw);
    } catch (_e) {
      return raw;
    }
  }

  static extractQueryParam(queryStr: string, key: string): string {
    const clean = queryStr.startsWith('?') || queryStr.startsWith('#') ? queryStr.substring(1) : queryStr;
    if (clean.length === 0) {
      return '';
    }
    const pairs = clean.split('&');
    for (let i = 0; i < pairs.length; i++) {
      const eqIdx = pairs[i].indexOf('=');
      if (eqIdx < 0) {
        continue;
      }
      const k = PairingParser.safeDecode(pairs[i].substring(0, eqIdx));
      if (k === key) {
        return PairingParser.safeDecode(pairs[i].substring(eqIdx + 1));
      }
    }
    return '';
  }

  static extractPairingUrlFromDeepLink(rawPayload: string): string {
    const trimmed = rawPayload.trim();
    if (trimmed.length === 0) {
      return '';
    }
    const lower = trimmed.toLowerCase();
    if (
      lower.startsWith('t3code://') ||
      lower.startsWith('t3code-dev://') ||
      lower.startsWith('t3code-preview://') ||
      lower.startsWith('molly-t3://')
    ) {
      const qIdx = trimmed.indexOf('?');
      if (qIdx >= 0) {
        const nested = PairingParser.extractQueryParam(trimmed.substring(qIdx), 'pairingUrl');
        if (nested.length > 0) {
          return nested;
        }
      }
    }
    return trimmed;
  }

  static parsePairingUrl(rawInput: string): ParsedPairingResult {
    const unwrapped = PairingParser.extractPairingUrlFromDeepLink(rawInput);
    if (unwrapped.length === 0) {
      return { host: '', code: '' };
    }

    let working = unwrapped;
    let hashToken = '';
    const hashIdx = working.indexOf('#');
    if (hashIdx >= 0) {
      hashToken = PairingParser.extractQueryParam(working.substring(hashIdx), 'token');
      working = working.substring(0, hashIdx);
    }

    let queryToken = '';
    const qIdx = working.indexOf('?');
    if (qIdx >= 0) {
      queryToken = PairingParser.extractQueryParam(working.substring(qIdx), 'token');
      const hostedHost = PairingParser.extractQueryParam(working.substring(qIdx), 'host');
      if (hostedHost.length > 0 && (hashToken.length > 0 || queryToken.length > 0)) {
        return {
          host: PairingParser.normalizeHostUrl(hostedHost),
          code: hashToken.length > 0 ? hashToken : queryToken
        };
      }
      working = working.substring(0, qIdx);
    }

    const code = hashToken.length > 0 ? hashToken : queryToken;
    const host = PairingParser.normalizeHostUrl(working);
    return { host, code };
  }

  static toWebSocketBaseUrl(httpBaseUrl: string): string {
    const clean = PairingParser.normalizeHostUrl(httpBaseUrl);
    if (clean.toLowerCase().startsWith('https://')) {
      return 'wss://' + clean.substring(8);
    }
    if (clean.toLowerCase().startsWith('http://')) {
      return 'ws://' + clean.substring(7);
    }
    return `wss://${clean}`;
  }
}
