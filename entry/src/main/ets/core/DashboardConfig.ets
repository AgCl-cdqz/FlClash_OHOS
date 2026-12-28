import { fileIo as fs } from '@kit.CoreFileKit';
import { readTextFile, writeTextFile } from './ProfileStore';

export interface DashboardWidgetMeta {
  id: string;
  title: string;
  titleZh: string;
  description: string;
  descriptionZh: string;
  wide: boolean;
  removable: boolean;
}

export const ALL_DASHBOARD_WIDGETS: DashboardWidgetMeta[] = [
  {
    id: 'status',
    title: 'Status',
    titleZh: '状态',
    description: 'Core connection state, active outbound, uptime and start/stop control',
    descriptionZh: '内核连接状态、当前出站、运行时长与启停控制',
    wide: true,
    removable: false,
  },
  {
    id: 'networkSpeed',
    title: 'Network Speed',
    titleZh: '网络速度',
    description: 'Real-time upload and download throughput with activity chart',
    descriptionZh: '实时上传与下载速率及波形图',
    wide: true,
    removable: true,
  },
  {
    id: 'outboundMode',
    title: 'Outbound Mode',
    titleZh: '出站模式',
    description: 'Quickly switch between Rule, Global, and Direct routing modes',
    descriptionZh: '快速切换规则、全局、直连路由模式',
    wide: false,
    removable: true,
  },
  {
    id: 'vpnButton',
    title: 'VPN',
    titleZh: 'VPN',
    description: 'Standalone quick VPN tunnel switch card',
    descriptionZh: '独立 VPN 隧道快捷开关',
    wide: false,
    removable: true,
  },
  {
    id: 'networkTakeover',
    title: 'Network Takeover',
    titleZh: '网络接管',
    description: 'Current TUN virtual NIC and DNS takeover parameters',
    descriptionZh: '当前 TUN 虚拟网卡与代理接管状态',
    wide: false,
    removable: true,
  },
  {
    id: 'serviceStatus',
    title: 'Service Status',
    titleZh: '服务状态',
    description: 'Probe current outbound exit IP and proxy connectivity latency',
    descriptionZh: '探测当前出口 IP 与代理连通性延迟',
    wide: false,
    removable: true,
  },
  {
    id: 'trafficUsage',
    title: 'Traffic Usage',
    titleZh: '流量统计',
    description: 'Cumulative upload and download volume for current session',
    descriptionZh: '当前会话累计上传与下载流量',
    wide: false,
    removable: true,
  },
  {
    id: 'intranetIp',
    title: 'Intranet IP',
    titleZh: '内网 IP',
    description: 'Local LAN IPv4 address of the active physical network',
    descriptionZh: '当前物理网卡的局域网 IPv4 地址',
    wide: false,
    removable: true,
  },
  {
    id: 'memoryInfo',
    title: 'Memory Info',
    titleZh: '内存信息',
    description: 'Current Concord Rust core RSS memory footprint',
    descriptionZh: '当前 Concord Rust 内核内存占用',
    wide: false,
    removable: true,
  },
  {
    id: 'profiles',
    title: 'Profile',
    titleZh: '配置',
    description: 'Active Clash configuration profile with quick jump to Profiles',
    descriptionZh: '当前激活的配置文件，点击直达配置页',
    wide: false,
    removable: true,
  },
  {
    id: 'proxyGroups',
    title: 'Proxy Group',
    titleZh: '策略组',
    description: 'Primary proxy group and selected node with quick jump to Proxies',
    descriptionZh: '主策略组与当前选中节点，点击直达代理页',
    wide: false,
    removable: true,
  },
  {
    id: 'connectionStats',
    title: 'Connections',
    titleZh: '连接统计',
    description: 'Live open TCP connections and UDP flows count',
    descriptionZh: '实时活跃 TCP 连接与 UDP 会话数',
    wide: false,
    removable: true,
  },
];

export const DEFAULT_DASHBOARD_WIDGET_IDS: string[] = [
  'status',
  'networkSpeed',
  'outboundMode',
  'trafficUsage',
  'intranetIp',
  'memoryInfo',
  'profiles',
  'proxyGroups',
];

export function getWidgetMeta(id: string): DashboardWidgetMeta | undefined {
  for (let i = 0; i < ALL_DASHBOARD_WIDGETS.length; i++) {
    if (ALL_DASHBOARD_WIDGETS[i].id === id) {
      return ALL_DASHBOARD_WIDGETS[i];
    }
  }
  return undefined;
}

export class DashboardStore {
  private layoutPath: string;

  constructor(filesDir: string) {
    this.layoutPath = `${filesDir}/dashboard_widgets.json`;
  }

  loadWidgets(): string[] {
    try {
      if (!fs.accessSync(this.layoutPath)) {
        return DEFAULT_DASHBOARD_WIDGET_IDS.slice();
      }
      const raw = readTextFile(this.layoutPath);
      const parsed = JSON.parse(raw) as string[];
      if (!Array.isArray(parsed) || parsed.length === 0) {
        return DEFAULT_DASHBOARD_WIDGET_IDS.slice();
      }
      const valid: string[] = [];
      for (let i = 0; i < parsed.length; i++) {
        const id = parsed[i];
        if (getWidgetMeta(id) !== undefined && valid.indexOf(id) < 0) {
          valid.push(id);
        }
      }
      if (valid.indexOf('status') < 0) {
        valid.unshift('status');
      }
      return valid;
    } catch (_err) {
      return DEFAULT_DASHBOARD_WIDGET_IDS.slice();
    }
  }

  saveWidgets(ids: string[]): void {
    try {
      writeTextFile(this.layoutPath, JSON.stringify(ids));
    } catch (_err) {
      // Ignore storage write failure
    }
  }
}

export interface ProxiesStyleConfig {
  columns: number;
  cardHeightMode: string; // 'compact' | 'standard' | 'loose'
}

export const DEFAULT_PROXIES_STYLE: ProxiesStyleConfig = {
  columns: 2,
  cardHeightMode: 'standard',
};

export function getProxyCardHeight(mode: string): number {
  if (mode === 'compact') {
    return 64;
  }
  if (mode === 'loose') {
    return 104;
  }
  return 84;
}

export class ProxiesStyleStore {
  private stylePath: string;

  constructor(filesDir: string) {
    this.stylePath = `${filesDir}/proxies_style.json`;
  }

  load(): ProxiesStyleConfig {
    try {
      if (!fs.accessSync(this.stylePath)) {
        return {
          columns: DEFAULT_PROXIES_STYLE.columns,
          cardHeightMode: DEFAULT_PROXIES_STYLE.cardHeightMode,
        };
      }
      const parsed = JSON.parse(readTextFile(this.stylePath)) as ProxiesStyleConfig;
      const cols = parsed.columns === 1 ? 1 : 2;
      const mode = (parsed.cardHeightMode === 'compact' || parsed.cardHeightMode === 'loose')
        ? parsed.cardHeightMode
        : 'standard';
      return { columns: cols, cardHeightMode: mode };
    } catch (_err) {
      return {
        columns: DEFAULT_PROXIES_STYLE.columns,
        cardHeightMode: DEFAULT_PROXIES_STYLE.cardHeightMode,
      };
    }
  }

  save(cfg: ProxiesStyleConfig): void {
    try {
      writeTextFile(this.stylePath, JSON.stringify(cfg));
    } catch (_err) {
      // Ignore storage write failure
    }
  }
}

export interface ThemeColorPreset {
  id: string;
  nameZh: string;
  nameEn: string;
  hex: string; // empty string => follow HarmonyOS system accent color
}

export const THEME_COLOR_PRESETS: ThemeColorPreset[] = [
  { id: 'system', nameZh: '系统默认', nameEn: 'System Default', hex: '' },
  { id: 'blue', nameZh: '鸿蒙蓝', nameEn: 'Harmony Blue', hex: '#0A59F7' },
  { id: 'emerald', nameZh: '翡翠绿', nameEn: 'Emerald', hex: '#00A870' },
  { id: 'purple', nameZh: '靛紫', nameEn: 'Indigo', hex: '#6E56CF' },
  { id: 'orange', nameZh: '琥珀橙', nameEn: 'Amber Orange', hex: '#E8632B' },
  { id: 'rose', nameZh: '绯红', nameEn: 'Rose', hex: '#E5486A' },
  { id: 'teal', nameZh: '青碧', nameEn: 'Teal', hex: '#0891B2' },
];

export function getThemeColorPreset(id: string): ThemeColorPreset {
  for (let i = 0; i < THEME_COLOR_PRESETS.length; i++) {
    if (THEME_COLOR_PRESETS[i].id === id) {
      return THEME_COLOR_PRESETS[i];
    }
  }
  return THEME_COLOR_PRESETS[0];
}

export interface AppSettingsConfig {
  language: string; // 'zh' | 'en'
  autoStartVpn: boolean;
  autoKeepAlive: boolean;
  colorMode: string; // 'system' | 'light' | 'dark'
  themeColor: string; // 'system' | 'blue' | 'emerald' | 'purple' | 'orange' | 'rose' | 'teal'
  activeProfileId: string;
}

export class AppSettingsStore {
  private settingsPath: string;

  constructor(filesDir: string) {
    this.settingsPath = `${filesDir}/app_settings.json`;
  }

  load(): AppSettingsConfig {
    try {
      if (!fs.accessSync(this.settingsPath)) {
        return {
          language: 'zh',
          autoStartVpn: false,
          autoKeepAlive: false,
          colorMode: 'system',
          themeColor: 'system',
          activeProfileId: '',
        };
      }
      const parsed = JSON.parse(readTextFile(this.settingsPath)) as AppSettingsConfig;
      const colorMode = (parsed.colorMode === 'light' || parsed.colorMode === 'dark')
        ? parsed.colorMode : 'system';
      const themeColor = getThemeColorPreset(parsed.themeColor ?? 'system').id;
      return {
        language: parsed.language === 'en' ? 'en' : 'zh',
        autoStartVpn: parsed.autoStartVpn === true,
        autoKeepAlive: parsed.autoKeepAlive === true,
        colorMode: colorMode,
        themeColor: themeColor,
        activeProfileId: typeof parsed.activeProfileId === 'string' ? parsed.activeProfileId : '',
      };
    } catch (_err) {
      return {
        language: 'zh',
        autoStartVpn: false,
        autoKeepAlive: false,
        colorMode: 'system',
        themeColor: 'system',
        activeProfileId: '',
      };
    }
  }

  save(cfg: AppSettingsConfig): void {
    try {
      writeTextFile(this.settingsPath, JSON.stringify(cfg));
    } catch (_err) {
      // Ignore storage write failure
    }
  }
}
