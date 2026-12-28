import { fileIo as fs } from '@kit.CoreFileKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { util } from '@kit.ArkTS';
import { ProfileItem, VpnSessionInfo } from './ConcordTypes';

const DOMAIN = 0xFF00;
const TAG = 'ProfileStore';

const DEFAULT_FALLBACK_YAML = `mixed-port: 7890
allow-lan: false
mode: rule
log-level: info
ipv6: false
dns:
  enable: true
  enhanced-mode: fake-ip
  fake-ip-range: 198.18.0.1/16
  nameserver:
    - 223.5.5.5
    - 119.29.29.29
proxies: []
proxy-groups:
  - name: PROXY
    type: select
    proxies:
      - DIRECT
rules:
  - MATCH,PROXY
`;

export interface SubscriptionUsage {
  upload?: number;
  download?: number;
  total?: number;
  expire?: number;
}

interface FetchedSubscription {
  body: string;
  usage: SubscriptionUsage;
  suggestedName: string;
}

export function parseSubscriptionUserInfo(headerVal: string): SubscriptionUsage {
  const out: SubscriptionUsage = {};
  if (headerVal.length === 0) {
    return out;
  }
  const parts = headerVal.split(';');
  for (let i = 0; i < parts.length; i++) {
    const kv = parts[i].trim().split('=');
    if (kv.length === 2) {
      const k = kv[0].trim().toLowerCase();
      const v = Number(kv[1].trim());
      if (!isNaN(v) && v >= 0) {
        if (k === 'upload') {
          out.upload = v;
        } else if (k === 'download') {
          out.download = v;
        } else if (k === 'total') {
          out.total = v;
        } else if (k === 'expire') {
          out.expire = v;
        }
      }
    }
  }
  return out;
}

function extractHeaderIgnoreCase(headers: Object | undefined, targetKey: string): string {
  if (headers === undefined) {
    return '';
  }
  const rec = headers as Record<string, Object>;
  const keys = Object.keys(rec);
  const lower = targetKey.toLowerCase();
  for (let i = 0; i < keys.length; i++) {
    if (keys[i].toLowerCase() === lower) {
      const val = rec[keys[i]];
      return val !== undefined ? String(val) : '';
    }
  }
  return '';
}

function parseFilenameFromDisposition(disposition: string): string {
  if (disposition.length === 0) {
    return '';
  }
  const utf8Match = /filename\*=UTF-8''([^;\s]+)/i.exec(disposition);
  if (utf8Match !== null && utf8Match.length > 1) {
    try {
      return decodeURIComponent(utf8Match[1]);
    } catch (_e) {
      return utf8Match[1];
    }
  }
  const plainMatch = /filename="?([^";\r\n]+)"?/i.exec(disposition);
  if (plainMatch !== null && plainMatch.length > 1) {
    return plainMatch[1].trim();
  }
  return '';
}

export function generateHexToken32(): string {
  const hex = '0123456789abcdef';
  if (canIUse('SystemCapability.Security.CryptoFramework.Rand')) {
    try {
      const rand = cryptoFramework.createRandom();
      const blob = rand.generateRandomSync(16);
      const bytes = blob.data;
      let out = '';
      for (let i = 0; i < bytes.length; i++) {
        const b = bytes[i];
        out += hex.charAt((b >> 4) & 0x0F) + hex.charAt(b & 0x0F);
      }
      if (out.length === 32) {
        return out;
      }
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'CSPRNG fallback triggered: %{public}s', JSON.stringify(err));
    }
  }
  let fallback = '';
  for (let i = 0; i < 32; i++) {
    fallback += hex.charAt(Math.floor(Math.random() * 16));
  }
  return fallback;
}

export function ensureDir(dirPath: string): void {
  try {
    if (!fs.accessSync(dirPath)) {
      fs.mkdirSync(dirPath, true);
    }
  } catch (_err) {
    try {
      fs.mkdirSync(dirPath, true);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'mkdirSync(%{public}s) warn: %{public}s', dirPath, JSON.stringify(e));
    }
  }
}

export function writeTextFile(filePath: string, content: string): void {
  try {
    const file = fs.openSync(filePath, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY);
    try {
      fs.writeSync(file.fd, content);
    } finally {
      fs.closeSync(file);
    }
  } catch (err) {
    hilog.error(DOMAIN, TAG, 'writeTextFile(%{public}s) failed: %{public}s', filePath, JSON.stringify(err));
  }
}

export function readTextFile(filePath: string): string {
  const stat = fs.statSync(filePath);
  const file = fs.openSync(filePath, fs.OpenMode.READ_ONLY);
  try {
    const buf = new ArrayBuffer(stat.size);
    fs.readSync(file.fd, buf);
    const decoder = util.TextDecoder.create('utf-8');
    return decoder.decodeToString(new Uint8Array(buf));
  } finally {
    fs.closeSync(file);
  }
}

export function readTextFromUri(uri: string): string {
  const file = fs.openSync(uri, fs.OpenMode.READ_ONLY);
  try {
    const chunkSize = 65536;
    const chunks: Uint8Array[] = [];
    let totalLen = 0;
    while (true) {
      const buf = new ArrayBuffer(chunkSize);
      const readLen = fs.readSync(file.fd, buf);
      if (readLen <= 0) {
        break;
      }
      chunks.push(new Uint8Array(buf, 0, readLen));
      totalLen += readLen;
    }
    const combined = new Uint8Array(totalLen);
    let offset = 0;
    for (let i = 0; i < chunks.length; i++) {
      combined.set(chunks[i], offset);
      offset += chunks[i].length;
    }
    const decoder = util.TextDecoder.create('utf-8');
    return decoder.decodeToString(combined);
  } finally {
    fs.closeSync(file);
  }
}

export class ProfileStore {
  private filesDir: string;
  private profilesDir: string;
  private indexPath: string;
  private sessionPath: string;

  constructor(filesDir: string) {
    this.filesDir = filesDir;
    this.profilesDir = `${filesDir}/profiles`;
    this.indexPath = `${filesDir}/profiles_index.json`;
    this.sessionPath = `${filesDir}/vpn_session.json`;
    ensureDir(this.profilesDir);
    ensureDir(`${filesDir}/concord`);
  }

  getConcordHomeDir(): string {
    return `${this.filesDir}/concord`;
  }

  getDefaultSocketPath(): string {
    return `${this.filesDir}/concord.sock`;
  }

  ensureDefaultProfile(): ProfileItem {
    const list = this.loadProfiles();
    try {
      if (list.length > 0 && fs.accessSync(list[0].filePath)) {
        return list[0];
      }
    } catch (_e) {
      // Fall through to recreate default profile
    }
    const defaultPath = `${this.profilesDir}/default.yaml`;
    writeTextFile(defaultPath, DEFAULT_FALLBACK_YAML);
    const item: ProfileItem = {
      id: 'default',
      name: 'Built-in Fallback',
      url: '',
      filePath: defaultPath,
      updatedAt: Date.now(),
    };
    this.saveProfiles([item]);
    return item;
  }

  loadProfiles(): ProfileItem[] {
    try {
      if (!fs.accessSync(this.indexPath)) {
        return [];
      }
      const raw = readTextFile(this.indexPath);
      return JSON.parse(raw) as ProfileItem[];
    } catch (_err) {
      return [];
    }
  }

  saveProfiles(items: ProfileItem[]): void {
    writeTextFile(this.indexPath, JSON.stringify(items));
  }

  saveRawYamlProfile(
    name: string,
    yamlText: string,
    url: string = '',
    usage?: SubscriptionUsage,
  ): ProfileItem {
    const id = `p_${Date.now()}`;
    const filePath = `${this.profilesDir}/${id}.yaml`;
    writeTextFile(filePath, yamlText);
    const item: ProfileItem = {
      id: id,
      name: name.trim().length > 0 ? name.trim() : id,
      url: url,
      filePath: filePath,
      updatedAt: Date.now(),
      upload: usage?.upload,
      download: usage?.download,
      total: usage?.total,
      expire: usage?.expire,
    };
    const list = this.loadProfiles();
    list.unshift(item);
    this.saveProfiles(list);
    return item;
  }

  importFromUri(uri: string): ProfileItem {
    const content = readTextFromUri(uri);
    if (content.trim().length === 0) {
      throw new Error('Selected file is empty');
    }
    const segments = uri.split('/');
    let rawName = segments.length > 0 ? segments[segments.length - 1] : 'Imported File';
    try {
      rawName = decodeURIComponent(rawName);
    } catch (_e) {
      // Keep raw name
    }
    rawName = rawName.replace(/\.(yaml|yml|txt)$/i, '');
    return this.saveRawYamlProfile(rawName, content, '');
  }

  private async fetchSubscription(url: string): Promise<FetchedSubscription> {
    const client = http.createHttp();
    try {
      const resp = await client.request(url, {
        method: http.RequestMethod.GET,
        connectTimeout: 15000,
        readTimeout: 30000,
        header: {
          'User-Agent': 'FlClash/0.9.7 clash.meta',
        },
        expectDataType: http.HttpDataType.STRING,
      });
      if (resp.responseCode < 200 || resp.responseCode >= 300) {
        throw new Error(`HTTP ${resp.responseCode}`);
      }
      const body = typeof resp.result === 'string' ? resp.result : String(resp.result);
      if (body.trim().length === 0) {
        throw new Error('Empty subscription response');
      }
      const userInfoHeader = extractHeaderIgnoreCase(resp.header, 'subscription-userinfo');
      const dispHeader = extractHeaderIgnoreCase(resp.header, 'content-disposition');
      return {
        body: body,
        usage: parseSubscriptionUserInfo(userInfoHeader),
        suggestedName: parseFilenameFromDisposition(dispHeader),
      };
    } finally {
      client.destroy();
    }
  }

  async importFromUrl(url: string, name: string): Promise<ProfileItem> {
    const fetched = await this.fetchSubscription(url);
    const finalName = name.trim().length > 0
      ? name.trim()
      : (fetched.suggestedName.length > 0 ? fetched.suggestedName : 'Subscription');
    return this.saveRawYamlProfile(finalName, fetched.body, url, fetched.usage);
  }

  async updateProfile(id: string): Promise<ProfileItem | undefined> {
    const list = this.loadProfiles();
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === id) {
        if (list[i].url.trim().length === 0) {
          return undefined;
        }
        const fetched = await this.fetchSubscription(list[i].url);
        writeTextFile(list[i].filePath, fetched.body);
        list[i].updatedAt = Date.now();
        if (fetched.usage.total !== undefined) {
          list[i].upload = fetched.usage.upload;
          list[i].download = fetched.usage.download;
          list[i].total = fetched.usage.total;
          list[i].expire = fetched.usage.expire;
        }
        this.saveProfiles(list);
        return list[i];
      }
    }
    return undefined;
  }

  editProfile(id: string, newName: string, newUrl: string): ProfileItem | undefined {
    const list = this.loadProfiles();
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === id) {
        if (newName.trim().length > 0) {
          list[i].name = newName.trim();
        }
        list[i].url = newUrl.trim();
        this.saveProfiles(list);
        return list[i];
      }
    }
    return undefined;
  }

  deleteProfile(id: string): ProfileItem[] {
    const list = this.loadProfiles();
    const kept: ProfileItem[] = [];
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === id) {
        try {
          if (fs.accessSync(list[i].filePath)) {
            fs.unlinkSync(list[i].filePath);
          }
        } catch (_e) {
          // Ignore file removal errors
        }
      } else {
        kept.push(list[i]);
      }
    }
    this.saveProfiles(kept);
    return kept;
  }

  writeSessionInfo(info: VpnSessionInfo): void {
    writeTextFile(this.sessionPath, JSON.stringify(info));
  }

  readSessionInfo(): VpnSessionInfo | undefined {
    try {
      if (!fs.accessSync(this.sessionPath)) {
        return undefined;
      }
      return JSON.parse(readTextFile(this.sessionPath)) as VpnSessionInfo;
    } catch (_err) {
      return undefined;
    }
  }
}
