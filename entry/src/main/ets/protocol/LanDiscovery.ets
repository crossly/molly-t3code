import { connection, http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { PairingParser } from './PairingParser';

const DOMAIN = 0x0003;
const TAG = 'LanDiscovery';

export const DEFAULT_T3_PORT = 3773;

export interface DiscoveredLanHost {
  environmentId: string;
  label: string;
  httpBaseUrl: string;
  serverVersion: string;
  osName: string;
  machineKind: string;
  latencyMs: number;
}

/**
 * Discovers T3 Code servers on the local Wi-Fi / LAN subnet by probing
 * the official unauthenticated `GET /.well-known/t3/environment` descriptor endpoint.
 */
export class LanDiscovery {
  /**
   * Read the device's current active IPv4 address (e.g., "192.168.1.102").
   */
  static getDeviceIpv4(): string {
    try {
      const netHandle = connection.getDefaultNetSync();
      if (netHandle === null || netHandle === undefined || netHandle.netId <= 0) {
        return '';
      }
      // Only treat active Wi-Fi or Ethernet interfaces as local LAN (avoid scanning 5G/LTE carrier CGNAT subnets)
      const caps = connection.getNetCapabilitiesSync(netHandle);
      const bearers = caps?.bearerTypes;
      let isLanBearer = false;
      if (Array.isArray(bearers)) {
        for (let i = 0; i < bearers.length; i++) {
          if (
            bearers[i] === connection.NetBearType.BEARER_WIFI ||
            bearers[i] === connection.NetBearType.BEARER_ETHERNET
          ) {
            isLanBearer = true;
            break;
          }
        }
      }
      if (!isLanBearer) {
        return '';
      }
      const props = connection.getConnectionPropertiesSync(netHandle);
      if (props !== null && props !== undefined && Array.isArray(props.linkAddresses)) {
        for (let i = 0; i < props.linkAddresses.length; i++) {
          const addr = props.linkAddresses[i].address?.address ?? '';
          if (LanDiscovery.isPrivateIpv4(addr)) {
            return addr;
          }
        }
      }
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'getDeviceIpv4 failed: %{public}s', String(err));
    }
    return '';
  }

  static isPrivateIpv4(ip: string): boolean {
    if (!/^\d{1,3}(\.\d{1,3}){3}$/.test(ip)) {
      return false;
    }
    if (ip.startsWith('192.168.') || ip.startsWith('10.')) {
      return true;
    }
    if (ip.startsWith('172.')) {
      const parts = ip.split('.');
      const second = parseInt(parts[1], 10);
      return second >= 16 && second <= 31;
    }
    return false;
  }

  /**
   * Probe a single candidate URL (`http://192.168.1.100:3773`) for a live T3 Code server descriptor.
   */
  static async probeHost(rawUrl: string, timeoutMs: number = 1400): Promise<DiscoveredLanHost | null> {
    const base = PairingParser.normalizeHostUrl(rawUrl);
    if (base.length === 0) {
      return null;
    }
    const started = Date.now();
    const client = http.createHttp();
    try {
      const res = await client.request(`${base}/.well-known/t3/environment`, {
        method: http.RequestMethod.GET,
        header: { 'Accept': 'application/json' },
        connectTimeout: timeoutMs,
        readTimeout: timeoutMs,
        expectDataType: http.HttpDataType.STRING
      });
      if (res.responseCode >= 200 && res.responseCode < 300 && typeof res.result === 'string') {
        const parsed = JSON.parse(res.result) as Record<string, Object>;
        const envId = typeof parsed['environmentId'] === 'string' ? (parsed['environmentId'] as string) : '';
        const label = typeof parsed['label'] === 'string' ? (parsed['label'] as string) : '';
        if (envId.length > 0 || label.length > 0) {
          const platform = parsed['platform'] as Record<string, Object> | undefined;
          const osName = platform && typeof platform['os'] === 'string' ? (platform['os'] as string) : '';
          const machine = platform && typeof platform['machine'] === 'string' ? (platform['machine'] as string) : '';
          const version = typeof parsed['serverVersion'] === 'string' ? (parsed['serverVersion'] as string) : '';
          return {
            environmentId: envId,
            label: label || base.replace(/^https?:\/\//i, ''),
            httpBaseUrl: base,
            serverVersion: version,
            osName,
            machineKind: machine,
            latencyMs: Math.max(1, Date.now() - started)
          };
        }
      }
    } catch (_e) {
      // Unreachable or not a T3 server
    } finally {
      client.destroy();
    }
    return null;
  }

  /**
   * Scan known candidate URLs + the phone's active Wi-Fi /24 subnet on port 3773.
   */
  static async scanLan(
    knownUrls: string[] = [],
    port: number = DEFAULT_T3_PORT,
    onFound?: (host: DiscoveredLanHost) => void,
    shouldAbort?: () => boolean
  ): Promise<DiscoveredLanHost[]> {
    const seen = new Set<string>();
    const found: DiscoveredLanHost[] = [];
    const seenEnvIds = new Set<string>();
    const isAborted = (): boolean => shouldAbort !== undefined && shouldAbort();

    const recordHit = (hit: DiscoveredLanHost | null): void => {
      if (hit === null || isAborted()) {
        return;
      }
      const dedupeKey = hit.environmentId.length > 0 ? `${hit.environmentId}@${hit.httpBaseUrl}` : hit.httpBaseUrl;
      if (seenEnvIds.has(dedupeKey)) {
        return;
      }
      seenEnvIds.add(dedupeKey);
      found.push(hit);
      if (onFound !== undefined) {
        onFound(hit);
      }
    };

    // 1. Fast-path known URLs + emulator host loopback first
    const priorityCandidates: string[] = [];
    for (let i = 0; i < knownUrls.length; i++) {
      const norm = PairingParser.normalizeHostUrl(knownUrls[i]);
      if (norm.length > 0 && !seen.has(norm)) {
        seen.add(norm);
        priorityCandidates.push(norm);
      }
    }
    const loopbackCandidates = [
      `http://127.0.0.1:${port}`,
      `http://10.0.2.2:${port}`
    ];
    for (let i = 0; i < loopbackCandidates.length; i++) {
      if (!seen.has(loopbackCandidates[i])) {
        seen.add(loopbackCandidates[i]);
        priorityCandidates.push(loopbackCandidates[i]);
      }
    }

    if (isAborted()) {
      return found;
    }

    if (priorityCandidates.length > 0) {
      const priorityResults = await Promise.all(
        priorityCandidates.map((u: string) => LanDiscovery.probeHost(u, 1100))
      );
      for (let i = 0; i < priorityResults.length; i++) {
        recordHit(priorityResults[i]);
      }
    }

    if (isAborted()) {
      return found;
    }

    // 2. Scan active Wi-Fi /24 subnet in bounded parallel waves
    const myIp = LanDiscovery.getDeviceIpv4();
    if (myIp.length > 0) {
      const parts = myIp.split('.');
      if (parts.length === 4) {
        const prefix = `${parts[0]}.${parts[1]}.${parts[2]}`;
        const selfOctet = parseInt(parts[3], 10);
        hilog.info(DOMAIN, TAG, 'Scanning LAN subnet %{private}s.1-254:%{public}d (self=%{private}s)', prefix, port, myIp);

        const subnetUrls: string[] = [];
        for (let octet = 1; octet <= 254; octet++) {
          if (octet === selfOctet) {
            continue;
          }
          const url = `http://${prefix}.${octet}:${port}`;
          if (!seen.has(url)) {
            seen.add(url);
            subnetUrls.push(url);
          }
        }

        const BATCH_SIZE = 32;
        for (let start = 0; start < subnetUrls.length; start += BATCH_SIZE) {
          if (isAborted()) {
            hilog.info(DOMAIN, TAG, 'LAN scan aborted cleanly');
            return found;
          }
          const slice = subnetUrls.slice(start, Math.min(subnetUrls.length, start + BATCH_SIZE));
          const hits = await Promise.all(slice.map((u: string) => LanDiscovery.probeHost(u, 750)));
          if (isAborted()) {
            hilog.info(DOMAIN, TAG, 'LAN scan aborted cleanly');
            return found;
          }
          for (let j = 0; j < hits.length; j++) {
            recordHit(hits[j]);
          }
        }
      }
    }

    hilog.info(DOMAIN, TAG, 'LAN scan finished: found %{public}d T3 server(s)', found.length);
    return found;
  }
}
