import { fileIo as fs } from '@kit.CoreFileKit';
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

export function generateHexToken32(): string {
  const chars = '0123456789abcdef';
  let out = '';
  for (let i = 0; i < 32; i++) {
    out += chars.charAt(Math.floor(Math.random() * 16));
  }
  return out;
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
  const file = fs.openSync(filePath, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY);
  try {
    fs.writeSync(file.fd, content);
  } finally {
    fs.closeSync(file);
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
    if (list.length > 0 && fs.accessSync(list[0].filePath)) {
      return list[0];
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

  saveRawYamlProfile(name: string, yamlText: string, url: string = ''): ProfileItem {
    const id = `p_${Date.now()}`;
    const filePath = `${this.profilesDir}/${id}.yaml`;
    writeTextFile(filePath, yamlText);
    const item: ProfileItem = {
      id: id,
      name: name.trim().length > 0 ? name.trim() : id,
      url: url,
      filePath: filePath,
      updatedAt: Date.now(),
    };
    const list = this.loadProfiles();
    list.unshift(item);
    this.saveProfiles(list);
    return item;
  }

  async importFromUrl(url: string, name: string): Promise<ProfileItem> {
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
      return this.saveRawYamlProfile(name.length > 0 ? name : 'Subscription', body, url);
    } finally {
      client.destroy();
    }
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
