import { common, Want } from '@kit.AbilityKit';
import { SymbolGlyphModifier } from '@kit.ArkUI';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { picker } from '@kit.CoreFileKit';
import { connection, vpnExtension } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import { HdsTabs } from '@kit.UIDesignKit';
import concord from 'libconcord_napi.so';
import { ConcordRpcClient } from '../core/ConcordRpcClient';
import {
  CoreStatsResult,
  DelayTestResult,
  OutboundIpResult,
  ProfileItem,
  ProxyGroupInfo,
  ProxyGroupsResult,
  TrafficSample,
  VpnSessionInfo,
} from '../core/ConcordTypes';
import {
  ALL_DASHBOARD_WIDGETS,
  AppSettingsStore,
  DEFAULT_DASHBOARD_WIDGET_IDS,
  DEFAULT_PROXIES_STYLE,
  DashboardStore,
  DashboardWidgetMeta,
  ProxiesStyleStore,
  getProxyCardHeight,
  getWidgetMeta,
} from '../core/DashboardConfig';
import { ProfileStore, generateHexToken32 } from '../core/ProfileStore';
import { BackgroundKeepAlive } from '../service/BackgroundKeepAlive';

const DOMAIN = 0xFF00;
const TAG = 'IndexPage';

function formatBytes(bytes: number): string {
  const tb = 1024 * 1024 * 1024 * 1024;
  const gb = 1024 * 1024 * 1024;
  const mb = 1024 * 1024;
  const kb = 1024;
  const trim = (v: number): string => {
    const s = v.toFixed(1);
    return s.endsWith('.0') ? s.slice(0, -2) : s;
  };
  if (bytes >= tb) {
    return `${trim(bytes / tb)} TB`;
  }
  if (bytes >= gb) {
    return `${trim(bytes / gb)} GB`;
  }
  if (bytes >= mb) {
    return `${trim(bytes / mb)} MB`;
  }
  if (bytes >= kb) {
    return `${trim(bytes / kb)} KB`;
  }
  return `${bytes} B`;
}

function formatProfileUsage(item: ProfileItem): string {
  if (item.total === undefined || item.total <= 0) {
    return '- / -';
  }
  const used = (item.upload ?? 0) + (item.download ?? 0);
  return `${formatBytes(used)} / ${formatBytes(item.total)}`;
}

function formatRelativeTime(updatedAt: number, isZh: boolean): string {
  if (updatedAt <= 0) {
    return '';
  }
  const diffSec = Math.max(0, Math.floor((Date.now() - updatedAt) / 1000));
  if (diffSec < 60) {
    return isZh ? '刚刚' : 'Just now';
  }
  const diffMin = Math.floor(diffSec / 60);
  if (diffMin < 60) {
    return isZh ? `${diffMin}分钟前` : `${diffMin}m ago`;
  }
  const diffHour = Math.floor(diffMin / 60);
  if (diffHour < 24) {
    return isZh ? `${diffHour}小时前` : `${diffHour}h ago`;
  }
  const diffDay = Math.floor(diffHour / 24);
  if (diffDay < 30) {
    return isZh ? `${diffDay}天前` : `${diffDay}d ago`;
  }
  const d = new Date(updatedAt);
  const m = d.getMonth() + 1;
  const day = d.getDate();
  return `${d.getFullYear()}-${m < 10 ? '0' + m : m}-${day < 10 ? '0' + day : day}`;
}

function formatUptime(seconds: number): string {
  const h = Math.floor(seconds / 3600);
  const m = Math.floor((seconds % 3600) / 60);
  const s = seconds % 60;
  const hh = h < 10 ? `0${h}` : `${h}`;
  const mm = m < 10 ? `0${m}` : `${m}`;
  const ss = s < 10 ? `0${s}` : `${s}`;
  return `${hh}:${mm}:${ss}`;
}

@Entry
@Component
struct Index {
  @State currentTab: number = 0;
  @State statusText: string = 'Disconnected';
  @State isConnected: boolean = false;
  @State isVpnMode: boolean = false;
  @State keepAliveOn: boolean = false;
  @State autoKeepAlive: boolean = false;
  @State proxyMode: string = 'rule';

  // Dashboard customization state
  @State editingDashboard: boolean = false;
  @State showAddWidgetSheet: boolean = false;
  @State dashboardWidgets: string[] = DEFAULT_DASHBOARD_WIDGET_IDS.slice();

  // Dashboard live metrics
  @State upSpeed: string = '0 B/s';
  @State downSpeed: string = '0 B/s';
  @State totalUp: string = '0 B';
  @State totalDown: string = '0 B';
  @State speedHistory: number[] = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
  @State intranetIp: string = 'Detecting...';
  @State memoryRss: string = '--';
  @State openConnections: number = 0;
  @State udpFlows: number = 0;
  @State uptimeText: string = '00:00:00';
  @State exitIpText: string = 'Tap to check';
  @State exitDelayMs: number = 0;
  @State probingService: boolean = false;

  // Profiles & Proxies state
  @State profiles: ProfileItem[] = [];
  @State activeProfileId: string = '';
  @State subUrlInput: string = '';
  @State subNameInput: string = '';
  @State importingSub: boolean = false;
  @State updatingAllProfiles: boolean = false;
  @State showProfileAddPopup: boolean = false;
  @State profileAddPopupMode: string = 'menu'; // 'menu' | 'link'
  @State showProfileSheet: boolean = false;
  @State profileSheetMode: string = ''; // 'link' | 'edit'
  @State editingProfileId: string = '';
  @State editProfileName: string = '';
  @State editProfileUrl: string = '';

  @State groups: ProxyGroupInfo[] = [];
  @State selectedGroupName: string = '';
  @State nodeTypeMap: Record<string, string> = {};
  @State delayMap: Record<string, number> = {};
  @State proxySearchOpen: boolean = false;
  @State proxySearchQuery: string = '';
  @State showProxiesStyleSheet: boolean = false;
  @State proxyColumns: number = DEFAULT_PROXIES_STYLE.columns;
  @State proxyCardHeightMode: string = DEFAULT_PROXIES_STYLE.cardHeightMode;
  @State batchTestingDelay: boolean = false;

  @State logs: string[] = [];
  @State appLanguage: string = 'zh';
  @State settingsSubPage: string = ''; // '' | 'language' | 'appearance' | 'background' | 'logs'

  private store: ProfileStore | undefined = undefined;
  private dashboardStore: DashboardStore | undefined = undefined;
  private proxiesStyleStore: ProxiesStyleStore | undefined = undefined;
  private appSettingsStore: AppSettingsStore | undefined = undefined;
  private proxiesScroller: Scroller = new Scroller();
  private rpc: ConcordRpcClient = new ConcordRpcClient();
  private keepAlive: BackgroundKeepAlive = new BackgroundKeepAlive();
  private vpnObserver: vpnExtension.VpnObserver | undefined = undefined;
  private statsTimerId: number = -1;
  private uptimeTimerId: number = -1;
  private connectedSinceMs: number = 0;

  aboutToAppear(): void {
    const context = this.getHostContext();
    if (context !== undefined) {
      this.store = new ProfileStore(context.filesDir);
      this.dashboardStore = new DashboardStore(context.filesDir);
      this.proxiesStyleStore = new ProxiesStyleStore(context.filesDir);
      this.appSettingsStore = new AppSettingsStore(context.filesDir);
      this.dashboardWidgets = this.dashboardStore.loadWidgets();
      const pStyle = this.proxiesStyleStore.load();
      this.proxyColumns = pStyle.columns;
      this.proxyCardHeightMode = pStyle.cardHeightMode;
      const appSettings = this.appSettingsStore.load();
      this.appLanguage = appSettings.language;
      this.autoKeepAlive = appSettings.autoKeepAlive;
      const def = this.store.ensureDefaultProfile();
      this.profiles = this.store.loadProfiles();
      this.activeProfileId = this.profiles.length > 0 ? this.profiles[0].id : def.id;
      if (this.autoKeepAlive) {
        this.toggleKeepAlive(true);
      }
    }

    if (deviceInfo.sdkApiVersion >= 26) {
      try {
        this.vpnObserver = vpnExtension.createVpnObserver();
        this.vpnObserver.onAuthorizationResult((granted: boolean) => {
          this.appendLog(`VPN authorization result: ${granted}`);
          if (!granted) {
            this.statusText = 'VPN Denied';
          }
        });
      } catch (err) {
        const e = err as BusinessError;
        hilog.warn(DOMAIN, TAG, 'createVpnObserver failed: %{public}d %{public}s', e.code, e.message);
      }
    }

    this.refreshIntranetIp();
    this.tryReconnectExistingVpn();
  }

  onBackPress(): boolean {
    if (this.currentTab === 3 && this.settingsSubPage.length > 0) {
      this.settingsSubPage = '';
      return true;
    }
    if (this.currentTab === 0 && this.editingDashboard) {
      this.editingDashboard = false;
      this.showAddWidgetSheet = false;
      return true;
    }
    if (this.currentTab === 1 && this.proxySearchOpen) {
      this.proxySearchOpen = false;
      this.proxySearchQuery = '';
      return true;
    }
    return false;
  }

  aboutToDisappear(): void {
    this.stopMetricTimers();
    this.rpc.close();
    if (this.vpnObserver !== undefined && deviceInfo.sdkApiVersion >= 26) {
      try {
        this.vpnObserver.offAuthorizationResult();
      } catch (_err) {
        // Ignore teardown errors
      }
      this.vpnObserver = undefined;
    }
  }

  private getHostContext(): common.UIAbilityContext | undefined {
    try {
      return this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    } catch (_err) {
      return undefined;
    }
  }

  private getBundleName(): string {
    const context = this.getHostContext();
    if (context !== undefined && context.applicationInfo !== undefined && context.applicationInfo.name.length > 0) {
      return context.applicationInfo.name;
    }
    return 'io.flclash.ohos';
  }

  private getActiveProfile(): ProfileItem | undefined {
    const list = this.profiles;
    const activeId = this.activeProfileId;
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === activeId) {
        return list[i];
      }
    }
    return list.length > 0 ? list[0] : undefined;
  }

  private getPrimaryGroup(): ProxyGroupInfo | undefined {
    const list = this.groups;
    for (let i = 0; i < list.length; i++) {
      if (list[i].name !== 'GLOBAL') {
        return list[i];
      }
    }
    return list.length > 0 ? list[0] : undefined;
  }

  private t(zh: string, en: string): string {
    return this.appLanguage === 'zh' ? zh : en;
  }

  private setAppLanguage(lang: string): void {
    this.appLanguage = lang;
    this.appSettingsStore?.save({
      language: lang,
      autoKeepAlive: this.autoKeepAlive,
    });
  }

  private setAutoKeepAlive(enabled: boolean): void {
    this.autoKeepAlive = enabled;
    this.appSettingsStore?.save({
      language: this.appLanguage,
      autoKeepAlive: enabled,
    });
    if (enabled && !this.keepAliveOn) {
      this.toggleKeepAlive(true);
    }
  }

  private appendLog(line: string): void {
    hilog.info(DOMAIN, TAG, '%{public}s', line);
    const ts = new Date().toTimeString().slice(0, 8);
    this.logs = [`[${ts}] ${line}`, ...this.logs].slice(0, 80);
  }

  private async refreshIntranetIp(): Promise<void> {
    try {
      const nets = await connection.getAllNets();
      let foundIp = '';
      for (let i = 0; i < nets.length; i++) {
        const net = nets[i];
        try {
          const props = await connection.getConnectionProperties(net);
          if (props.interfaceName !== undefined && props.interfaceName.indexOf('vpn') >= 0) {
            continue;
          }
          if (props.linkAddresses !== undefined) {
            for (let j = 0; j < props.linkAddresses.length; j++) {
              const addr = props.linkAddresses[j].address.address;
              if (addr.length > 0 && addr.indexOf(':') < 0 && addr !== '127.0.0.1' && addr !== '172.19.0.1') {
                foundIp = addr;
                break;
              }
            }
          }
        } catch (_e) {
          // Skip unavailable net handle
        }
        if (foundIp.length > 0) {
          break;
        }
      }
      this.intranetIp = foundIp.length > 0 ? foundIp : 'Unavailable';
    } catch (_err) {
      this.intranetIp = 'Unavailable';
    }
  }

  private startMetricTimers(): void {
    this.stopMetricTimers();
    this.connectedSinceMs = Date.now();
    this.uptimeText = '00:00:00';
    this.uptimeTimerId = setInterval(() => {
      const sec = Math.max(0, Math.floor((Date.now() - this.connectedSinceMs) / 1000));
      this.uptimeText = formatUptime(sec);
    }, 1000);

    this.pollCoreStats();
    this.statsTimerId = setInterval(() => {
      this.pollCoreStats();
    }, 3000);
  }

  private stopMetricTimers(): void {
    if (this.statsTimerId >= 0) {
      clearInterval(this.statsTimerId);
      this.statsTimerId = -1;
    }
    if (this.uptimeTimerId >= 0) {
      clearInterval(this.uptimeTimerId);
      this.uptimeTimerId = -1;
    }
  }

  private async pollCoreStats(): Promise<void> {
    if (!this.isConnected) {
      return;
    }
    try {
      const resStr = await this.rpc.callRaw('core.stats', '{"view":"detail"}', 4000);
      const stats = JSON.parse(resStr) as CoreStatsResult;
      if (stats.rss !== undefined && stats.rss > 0) {
        this.memoryRss = formatBytes(stats.rss);
      }
      if (stats.connections !== undefined) {
        this.openConnections = stats.connections.open ?? 0;
        this.udpFlows = stats.connections.udpFlows ?? 0;
      }
    } catch (_err) {
      // Ignore transient poll errors
    }
  }

  private async probeServiceStatus(): Promise<void> {
    if (!this.isConnected || this.probingService) {
      return;
    }
    this.probingService = true;
    this.exitIpText = 'Checking...';
    try {
      const proxyName = this.getPrimaryGroup()?.name ?? 'GLOBAL';
      const params = `{"proxy":${JSON.stringify(proxyName)},"urls":["https://api.ip.sb/ip","https://ipinfo.io/ip"],"timeout":6000}`;
      const resStr = await this.rpc.callRaw('probe.outboundIp', params, 9000);
      const res = JSON.parse(resStr) as OutboundIpResult;
      if (res.error !== undefined && res.error.length > 0) {
        this.exitIpText = 'Probe failed';
        this.exitDelayMs = 0;
        this.appendLog(`probe.outboundIp ERR: ${res.error}`);
      } else {
        const ip = (res.body ?? '').trim();
        this.exitIpText = ip.length > 0 ? ip : 'OK';
        this.exitDelayMs = res.delay ?? 0;
        this.appendLog(`Exit IP: ${this.exitIpText} (${this.exitDelayMs} ms)`);
      }
    } catch (err) {
      this.exitIpText = 'Probe failed';
      this.exitDelayMs = 0;
      this.appendLog(`probe.outboundIp ERR: ${(err as Error).message}`);
    } finally {
      this.probingService = false;
    }
  }

  private tryReconnectExistingVpn(): void {
    if (this.store === undefined) {
      return;
    }
    const info = this.store.readSessionInfo();
    if (info === undefined) {
      return;
    }
    const ok = this.rpc.connectIpc(info.socketPath, info.token, () => {
      this.handleDisconnected();
    });
    if (ok) {
      this.isConnected = true;
      this.isVpnMode = true;
      this.statusText = 'VPN Connected';
      this.appendLog('Reconnected to running VPN extension via IPC');
      this.onRpcConnected();
    }
  }

  private handleDisconnected(): void {
    this.stopMetricTimers();
    this.isConnected = false;
    this.isVpnMode = false;
    this.statusText = 'Disconnected';
    this.upSpeed = '0 B/s';
    this.downSpeed = '0 B/s';
    this.memoryRss = '--';
    this.openConnections = 0;
    this.udpFlows = 0;
    this.uptimeText = '00:00:00';
    this.exitIpText = 'Tap to check';
    this.exitDelayMs = 0;
    this.speedHistory = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
    this.appendLog('Core RPC disconnected');
  }

  private async onRpcConnected(): Promise<void> {
    this.startMetricTimers();
    try {
      const helloRes = await this.rpc.callRaw(
        'core.hello',
        '{"protocol":{"min":1,"max":1},"client":{"name":"flclash-ohos-ui","version":"0.1.0"}}',
      );
      this.appendLog(`core.hello OK (${helloRes.length} bytes)`);
      await this.refreshGroups();
      await this.rpc.watch('traffic.watch', '{"intervalMs":1000,"onlyProxy":false}', (evJson: string) => {
        try {
          const sample = JSON.parse(evJson) as TrafficSample;
          const up = sample.up ?? 0;
          const down = sample.down ?? 0;
          this.upSpeed = `${formatBytes(up)}/s`;
          this.downSpeed = `${formatBytes(down)}/s`;
          this.totalUp = formatBytes(sample.totalUp ?? 0);
          this.totalDown = formatBytes(sample.totalDown ?? 0);
          const nextHist = this.speedHistory.slice(1);
          nextHist.push(up + down);
          this.speedHistory = nextHist;
        } catch (_e) {
          // Ignore malformed sample
        }
      });
    } catch (err) {
      this.appendLog(`onRpcConnected ERR: ${(err as Error).message}`);
    }
  }

  private async waitForIpcConnect(info: VpnSessionInfo): Promise<boolean> {
    for (let attempt = 0; attempt < 25; attempt++) {
      const ok = this.rpc.connectIpc(info.socketPath, info.token, () => {
        this.handleDisconnected();
      });
      if (ok) {
        return true;
      }
      await new Promise<void>((resolve) => {
        setTimeout(() => resolve(), 250);
      });
    }
    return false;
  }

  private async startVpn(): Promise<void> {
    if (this.store === undefined) {
      return;
    }
    const active = this.getActiveProfile() ?? this.store.ensureDefaultProfile();
    const session: VpnSessionInfo = {
      socketPath: this.store.getDefaultSocketPath(),
      token: generateHexToken32(),
      profilePath: active.filePath,
      homeDir: this.store.getConcordHomeDir(),
    };
    this.store.writeSessionInfo(session);

    this.statusText = 'Starting VPN...';
    this.appendLog(`Starting VPN with profile: ${active.name}`);
    try {
      const want: Want = {
        deviceId: '',
        bundleName: this.getBundleName(),
        moduleName: 'entry',
        abilityName: 'FlClashVpnAbility',
        parameters: {
          'socketPath': session.socketPath,
          'token': session.token,
          'profilePath': session.profilePath,
        },
      };
      await vpnExtension.startVpnExtensionAbility(want);
      this.appendLog('startVpnExtensionAbility resolved, dialing IPC...');
      const connected = await this.waitForIpcConnect(session);
      if (connected) {
        this.isConnected = true;
        this.isVpnMode = true;
        this.statusText = 'VPN Connected';
        this.appendLog('IPC connected to FlClashVpnAbility');
        await this.onRpcConnected();
      } else {
        this.statusText = 'VPN Started (IPC timeout)';
        this.appendLog('IPC dial timed out after startVpnExtensionAbility');
      }
    } catch (err) {
      const e = err as BusinessError;
      this.statusText = `VPN Start Failed (${e.code})`;
      this.appendLog(`startVpn ERR: code=${e.code} msg=${e.message}`);
    }
  }

  private async stopVpn(): Promise<void> {
    this.rpc.close();
    if (this.isVpnMode) {
      try {
        const want: Want = {
          deviceId: '',
          bundleName: this.getBundleName(),
          moduleName: 'entry',
          abilityName: 'FlClashVpnAbility',
        };
        await vpnExtension.stopVpnExtensionAbility(want);
        this.appendLog('stopVpnExtensionAbility OK');
      } catch (err) {
        const e = err as BusinessError;
        this.appendLog(`stopVpn ERR: code=${e.code} msg=${e.message}`);
      }
    }
    this.handleDisconnected();
  }

  private async startLocalProxyMode(): Promise<void> {
    if (this.store === undefined) {
      return;
    }
    this.statusText = 'Starting Local Core...';
    const rc = concord.startCore();
    if (rc !== 0) {
      this.statusText = `startCore failed (${rc})`;
      this.appendLog(this.statusText);
      return;
    }
    concord.setPlatformHostProcessProtected();
    if (!this.rpc.attachLocal()) {
      this.statusText = 'attachLocal failed';
      return;
    }
    try {
      const active = this.getActiveProfile() ?? this.store.ensureDefaultProfile();
      await this.rpc.callRaw(
        'core.hello',
        '{"protocol":{"min":1,"max":1},"client":{"name":"flclash-ohos-local","version":"0.1.0"}}',
      );
      await this.rpc.callRaw('core.init', `{"home":${JSON.stringify(this.store.getConcordHomeDir())}}`);
      const applyParams = `{"source":{"whole":{"path":${JSON.stringify(active.filePath)},"selection":{}}}}`;
      await this.rpc.callRaw('config.apply', applyParams, 30000);
      await this.rpc.callRaw('engine.start', '{}');
      this.isConnected = true;
      this.isVpnMode = false;
      this.statusText = 'Local Proxy (:7890)';
      this.appendLog(`Local core running with profile: ${active.name}`);
      await this.onRpcConnected();
    } catch (err) {
      this.statusText = 'Local Core Failed';
      this.appendLog(`startLocalProxyMode ERR: ${(err as Error).message}`);
    }
  }

  private async switchMode(mode: string): Promise<void> {
    this.proxyMode = mode;
    if (!this.isConnected) {
      return;
    }
    try {
      await this.rpc.callRaw('config.patch', `{"mode":${JSON.stringify(mode)}}`);
      this.appendLog(`Switched mode => ${mode}`);
    } catch (err) {
      this.appendLog(`config.patch mode ERR: ${(err as Error).message}`);
    }
  }

  private async refreshGroups(): Promise<void> {
    if (!this.isConnected) {
      return;
    }
    try {
      const resStr = await this.rpc.callRaw('proxy.groups', '{}');
      const data = JSON.parse(resStr) as ProxyGroupsResult;
      const visible: ProxyGroupInfo[] = [];
      const typeMap: Record<string, string> = {
        'DIRECT': 'Direct',
        'REJECT': 'Reject',
        'REJECT-DROP': 'RejectDrop',
        'PASS': 'Pass',
      };
      if (data.nodes !== undefined) {
        for (let i = 0; i < data.nodes.length; i++) {
          const n = data.nodes[i];
          typeMap[n.name] = n.type;
        }
      }
      for (let i = 0; i < data.groups.length; i++) {
        const g = data.groups[i];
        typeMap[g.name] = g.type;
        if (!g.hidden) {
          visible.push(g);
        }
      }
      this.nodeTypeMap = typeMap;
      this.groups = visible;
      if (visible.length > 0 && (this.selectedGroupName.length === 0 ||
        visible.findIndex((g: ProxyGroupInfo) => g.name === this.selectedGroupName) < 0)) {
        this.selectedGroupName = visible[0].name;
      }
      this.appendLog(`Loaded ${visible.length} proxy groups`);
    } catch (err) {
      this.appendLog(`proxy.groups ERR: ${(err as Error).message}`);
    }
  }

  private async selectProxyNode(groupName: string, nodeName: string): Promise<void> {
    if (!this.isConnected) {
      return;
    }
    try {
      await this.rpc.callRaw(
        'proxy.select',
        `{"group":${JSON.stringify(groupName)},"proxy":${JSON.stringify(nodeName)}}`,
      );
      this.appendLog(`Selected ${groupName} => ${nodeName}`);
      await this.refreshGroups();
    } catch (err) {
      this.appendLog(`proxy.select ERR: ${(err as Error).message}`);
    }
  }

  private setDelayEntry(nodeName: string, value: number): void {
    const next: Record<string, number> = {};
    const keys = Object.keys(this.delayMap);
    for (let i = 0; i < keys.length; i++) {
      next[keys[i]] = this.delayMap[keys[i]];
    }
    next[nodeName] = value;
    this.delayMap = next;
  }

  private async testNodeDelay(nodeName: string): Promise<void> {
    if (!this.isConnected) {
      return;
    }
    this.setDelayEntry(nodeName, -999);
    try {
      const resStr = await this.rpc.callRaw(
        'delay.test',
        `{"proxy":${JSON.stringify(nodeName)},"url":"https://www.gstatic.com/generate_204","timeout":5000}`,
        8000,
      );
      const parsed = JSON.parse(resStr) as DelayTestResult;
      const delayVal = parsed.value ?? -2;
      this.setDelayEntry(nodeName, delayVal);
      const label = delayVal > 0 ? `${delayVal} ms` : (delayVal === -1 ? 'Timeout' : 'Failed');
      this.appendLog(`Delay ${nodeName}: ${label}`);
    } catch (err) {
      this.setDelayEntry(nodeName, -2);
      this.appendLog(`delay.test(${nodeName}) ERR: ${(err as Error).message}`);
    }
  }

  private async batchTestAllNodesDelay(): Promise<void> {
    if (!this.isConnected || this.batchTestingDelay) {
      return;
    }
    const allNodes: string[] = [];
    const seen: Record<string, boolean> = {};
    const grpList = this.groups;
    for (let i = 0; i < grpList.length; i++) {
      const members = grpList[i].all ?? [];
      for (let j = 0; j < members.length; j++) {
        const name = members[j];
        if (!seen[name] && name !== 'DIRECT' && name !== 'REJECT' && name !== 'REJECT-DROP') {
          seen[name] = true;
          allNodes.push(name);
        }
      }
    }
    if (allNodes.length === 0) {
      return;
    }

    this.batchTestingDelay = true;
    // Mark all target nodes as testing (-999 => "-- ms") immediately.
    const initial: Record<string, number> = {};
    const existingKeys = Object.keys(this.delayMap);
    for (let i = 0; i < existingKeys.length; i++) {
      initial[existingKeys[i]] = this.delayMap[existingKeys[i]];
    }
    for (let i = 0; i < allNodes.length; i++) {
      initial[allNodes[i]] = -999;
    }
    this.delayMap = initial;
    this.appendLog(`Batch testing delay for ${allNodes.length} nodes...`);

    let cursor = 0;
    const concurrency = Math.min(8, allNodes.length);
    const runWorker = async (): Promise<void> => {
      while (cursor < allNodes.length && this.isConnected) {
        const idx = cursor++;
        const name = allNodes[idx];
        try {
          const resStr = await this.rpc.callRaw(
            'delay.test',
            `{"proxy":${JSON.stringify(name)},"url":"https://www.gstatic.com/generate_204","timeout":5000}`,
            8000,
          );
          const parsed = JSON.parse(resStr) as DelayTestResult;
          this.setDelayEntry(name, parsed.value ?? -2);
        } catch (_err) {
          this.setDelayEntry(name, -2);
        }
      }
    };

    const workers: Promise<void>[] = [];
    for (let w = 0; w < concurrency; w++) {
      workers.push(runWorker());
    }
    await Promise.all(workers);
    this.batchTestingDelay = false;
    this.appendLog(`Batch delay test completed (${allNodes.length} nodes)`);
  }

  private getFilteredGroupNodes(): string[] {
    const grp = this.getSelectedGroup();
    if (grp === undefined || grp.all === undefined) {
      return [];
    }
    const q = this.proxySearchQuery.trim().toLowerCase();
    if (q.length === 0) {
      return grp.all;
    }
    const out: string[] = [];
    for (let i = 0; i < grp.all.length; i++) {
      if (grp.all[i].toLowerCase().indexOf(q) >= 0) {
        out.push(grp.all[i]);
      }
    }
    return out;
  }

  private locateCurrentNode(): void {
    const grp = this.getSelectedGroup();
    if (grp === undefined || grp.now === undefined) {
      return;
    }
    const nodes = this.getFilteredGroupNodes();
    const idx = nodes.indexOf(grp.now);
    if (idx >= 0) {
      this.proxiesScroller.scrollToIndex(idx, true, ScrollAlign.CENTER);
    }
  }

  private updateProxiesStyle(cols: number, mode: string): void {
    this.proxyColumns = cols;
    this.proxyCardHeightMode = mode;
    this.proxiesStyleStore?.save({ columns: cols, cardHeightMode: mode });
  }

  private async importSubscription(): Promise<void> {
    if (this.store === undefined || this.subUrlInput.trim().length === 0) {
      return;
    }
    this.importingSub = true;
    try {
      const item = await this.store.importFromUrl(this.subUrlInput.trim(), this.subNameInput.trim());
      this.profiles = this.store.loadProfiles();
      this.activeProfileId = item.id;
      this.subUrlInput = '';
      this.subNameInput = '';
      this.showProfileAddPopup = false;
      this.profileAddPopupMode = 'menu';
      this.showProfileSheet = false;
      this.appendLog(`Imported profile: ${item.name}`);
      if (this.isConnected) {
        await this.applyProfileLive(item);
      }
    } catch (err) {
      this.appendLog(`Import ERR: ${(err as Error).message}`);
    } finally {
      this.importingSub = false;
    }
  }

  private extractUrlFromQrText(raw: string): string {
    const trimmed = raw.trim();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    // Support clash://install-config?url=...
    const match = /[?&]url=([^&]+)/i.exec(trimmed);
    if (match !== null && match.length > 1) {
      try {
        return decodeURIComponent(match[1]);
      } catch (_e) {
        return match[1];
      }
    }
    return '';
  }

  private async scanQrCodeToImport(): Promise<void> {
    this.showProfileAddPopup = false;
    const context = this.getHostContext();
    if (context === undefined) {
      return;
    }
    if (!canIUse('SystemCapability.Multimedia.Scan.ScanBarcode')) {
      this.appendLog('QR scanner is not supported on this device');
      return;
    }
    try {
      const options: scanBarcode.ScanOptions = {
        scanTypes: [scanCore.ScanType.QR_CODE],
        enableMultiMode: false,
        enableAlbum: true,
      };
      const res: scanBarcode.ScanResult = await new Promise<scanBarcode.ScanResult>((resolve, reject) => {
        scanBarcode.startScanForResult(context, options, (err: BusinessError, result: scanBarcode.ScanResult) => {
          if (err) {
            reject(err);
          } else {
            resolve(result);
          }
        });
      });
      const raw = res.originalValue ?? '';
      const url = this.extractUrlFromQrText(raw);
      if (url.length > 0) {
        this.subUrlInput = url;
        this.subNameInput = '';
        await this.importSubscription();
      } else if (raw.length > 0) {
        this.appendLog(`QR code does not contain a valid subscription URL`);
      }
    } catch (err) {
      const e = err as BusinessError;
      this.appendLog(`QR scan ERR: code=${e.code} msg=${e.message}`);
    }
  }

  private async pickFileToImport(): Promise<void> {
    this.showProfileAddPopup = false;
    const context = this.getHostContext();
    if (context === undefined || this.store === undefined) {
      return;
    }
    try {
      const docPicker = new picker.DocumentViewPicker(context);
      const selectOptions = new picker.DocumentSelectOptions();
      selectOptions.maxSelectNumber = 1;
      selectOptions.fileSuffixFilters = ['.yaml', '.yml', '.txt'];
      const uris = await docPicker.select(selectOptions);
      if (uris.length === 0) {
        return;
      }
      const item = this.store.importFromUri(uris[0]);
      this.profiles = this.store.loadProfiles();
      this.activeProfileId = item.id;
      this.appendLog(`Imported file profile: ${item.name}`);
      if (this.isConnected) {
        await this.applyProfileLive(item);
      }
    } catch (err) {
      const e = err as BusinessError;
      this.appendLog(`File import ERR: code=${e.code} msg=${e.message}`);
    }
  }

  private async updateSingleProfile(item: ProfileItem): Promise<void> {
    if (this.store === undefined || item.url.trim().length === 0) {
      return;
    }
    this.appendLog(`Updating profile: ${item.name}...`);
    try {
      const updated = await this.store.updateProfile(item.id);
      this.profiles = this.store.loadProfiles();
      if (updated !== undefined) {
        this.appendLog(`Updated profile: ${updated.name}`);
        if (this.isConnected && this.activeProfileId === updated.id) {
          await this.applyProfileLive(updated);
        }
      }
    } catch (err) {
      this.appendLog(`Update(${item.name}) ERR: ${(err as Error).message}`);
    }
  }

  private async updateAllProfiles(): Promise<void> {
    if (this.store === undefined || this.updatingAllProfiles) {
      return;
    }
    this.updatingAllProfiles = true;
    const list = this.profiles.slice();
    const currentActiveId = this.activeProfileId;
    let activeUpdated: ProfileItem | undefined = undefined;
    try {
      for (let i = 0; i < list.length; i++) {
        if (list[i].url.trim().length > 0) {
          try {
            const res = await this.store.updateProfile(list[i].id);
            if (res !== undefined && res.id === currentActiveId) {
              activeUpdated = res;
            }
          } catch (err) {
            this.appendLog(`Update(${list[i].name}) ERR: ${(err as Error).message}`);
          }
        }
      }
      this.profiles = this.store.loadProfiles();
      if (activeUpdated !== undefined && this.isConnected) {
        await this.applyProfileLive(activeUpdated);
      }
      this.appendLog('All subscription profiles refreshed');
    } finally {
      this.updatingAllProfiles = false;
    }
  }

  private openEditProfile(item: ProfileItem): void {
    this.editingProfileId = item.id;
    this.editProfileName = item.name;
    this.editProfileUrl = item.url;
    this.profileSheetMode = 'edit';
    this.showProfileSheet = true;
  }

  private saveEditedProfile(): void {
    if (this.store === undefined || this.editingProfileId.length === 0) {
      return;
    }
    this.store.editProfile(this.editingProfileId, this.editProfileName, this.editProfileUrl);
    this.profiles = this.store.loadProfiles();
    this.showProfileSheet = false;
    this.appendLog(`Saved profile: ${this.editProfileName}`);
  }

  private deleteProfileItem(item: ProfileItem): void {
    if (this.store === undefined) {
      return;
    }
    const remaining = this.store.deleteProfile(item.id);
    if (remaining.length === 0) {
      const def = this.store.ensureDefaultProfile();
      this.profiles = this.store.loadProfiles();
      this.activeProfileId = def.id;
    } else {
      this.profiles = remaining;
      if (this.activeProfileId === item.id) {
        this.activeProfileId = remaining[0].id;
        if (this.isConnected) {
          this.applyProfileLive(remaining[0]);
        }
      }
    }
    this.appendLog(`Deleted profile: ${item.name}`);
  }

  private async applyProfileLive(item: ProfileItem): Promise<void> {
    this.activeProfileId = item.id;
    if (!this.isConnected) {
      this.appendLog(`Active profile set: ${item.name}`);
      return;
    }
    try {
      const applyParams = `{"source":{"whole":{"path":${JSON.stringify(item.filePath)},"selection":{}}}}`;
      await this.rpc.callRaw('config.apply', applyParams, 30000);
      this.appendLog(`Applied profile live: ${item.name}`);
      await this.refreshGroups();
    } catch (err) {
      this.appendLog(`config.apply ERR: ${(err as Error).message}`);
    }
  }

  private async toggleKeepAlive(enabled: boolean): Promise<void> {
    const context = this.getHostContext();
    if (context === undefined) {
      return;
    }
    if (enabled) {
      const ok = await this.keepAlive.start(context);
      this.keepAliveOn = ok;
      this.appendLog(ok ? 'Background Keep-Alive ON' : 'Background Keep-Alive failed');
    } else {
      await this.keepAlive.stop(context);
      this.keepAliveOn = false;
      this.appendLog('Background Keep-Alive OFF');
    }
  }

  // Dashboard customization helpers
  private persistDashboardWidgets(next: string[]): void {
    this.dashboardWidgets = next;
    this.dashboardStore?.saveWidgets(next);
  }

  private removeDashboardWidget(id: string): void {
    const meta = getWidgetMeta(id);
    if (meta === undefined || !meta.removable) {
      return;
    }
    const next = this.dashboardWidgets.filter((item: string) => item !== id);
    this.persistDashboardWidgets(next);
  }

  private addDashboardWidget(id: string): void {
    if (this.dashboardWidgets.indexOf(id) >= 0) {
      return;
    }
    const next = this.dashboardWidgets.slice();
    next.push(id);
    this.persistDashboardWidgets(next);
  }

  private moveDashboardWidget(id: string, delta: number): void {
    const list = this.dashboardWidgets.slice();
    const idx = list.indexOf(id);
    const target = idx + delta;
    if (idx < 0 || target < 0 || target >= list.length) {
      return;
    }
    const tmp = list[idx];
    list[idx] = list[target];
    list[target] = tmp;
    this.persistDashboardWidgets(list);
  }

  private resetDashboardWidgets(): void {
    this.persistDashboardWidgets(DEFAULT_DASHBOARD_WIDGET_IDS.slice());
  }

  private getAvailableWidgetsToAdd(): DashboardWidgetMeta[] {
    const current = this.dashboardWidgets;
    const out: DashboardWidgetMeta[] = [];
    for (let i = 0; i < ALL_DASHBOARD_WIDGETS.length; i++) {
      if (current.indexOf(ALL_DASHBOARD_WIDGETS[i].id) < 0) {
        out.push(ALL_DASHBOARD_WIDGETS[i]);
      }
    }
    return out;
  }

  private getMaxSpeedSample(): number {
    const list = this.speedHistory;
    let maxVal = 1024;
    for (let i = 0; i < list.length; i++) {
      if (list[i] > maxVal) {
        maxVal = list[i];
      }
    }
    return maxVal;
  }

  private getSelectedGroup(): ProxyGroupInfo | undefined {
    const list = this.groups;
    const selected = this.selectedGroupName;
    for (let i = 0; i < list.length; i++) {
      if (list[i].name === selected) {
        return list[i];
      }
    }
    return list.length > 0 ? list[0] : undefined;
  }

  @Builder
  CardEditControls(widgetId: string) {
    if (this.editingDashboard) {
      Row({ space: 6 }) {
        Button('↑')
          .height(26)
          .width(30)
          .padding(0)
          .fontSize(12)
          .backgroundColor('#E5E7EB')
          .fontColor('#1F2937')
          .onClick(() => {
            this.moveDashboardWidget(widgetId, -1);
          })
        Button('↓')
          .height(26)
          .width(30)
          .padding(0)
          .fontSize(12)
          .backgroundColor('#E5E7EB')
          .fontColor('#1F2937')
          .onClick(() => {
            this.moveDashboardWidget(widgetId, 1);
          })
        if (getWidgetMeta(widgetId)?.removable ?? true) {
          Button('×')
            .height(26)
            .width(30)
            .padding(0)
            .fontSize(14)
            .backgroundColor('#FEE2E2')
            .fontColor('#DC2626')
            .onClick(() => {
              this.removeDashboardWidget(widgetId);
            })
        }
      }
    }
  }

  private displayStatusText(): string {
    if (this.statusText === 'Disconnected') {
      return this.t('未连接', 'Disconnected');
    }
    if (this.statusText === 'VPN Connected') {
      return this.t('VPN 已连接', 'VPN Connected');
    }
    if (this.statusText === 'Starting VPN...') {
      return this.t('正在启动 VPN...', 'Starting VPN...');
    }
    if (this.statusText === 'VPN Denied') {
      return this.t('VPN 授权被拒绝', 'VPN Denied');
    }
    if (this.statusText === 'Starting Local Core...') {
      return this.t('正在启动本地内核...', 'Starting Local Core...');
    }
    if (this.statusText === 'Local Proxy (:7890)') {
      return this.t('本地代理 (:7890)', 'Local Proxy (:7890)');
    }
    return this.statusText;
  }

  private displayIntranetIp(): string {
    if (this.intranetIp === 'Detecting...') {
      return this.t('检测中...', 'Detecting...');
    }
    if (this.intranetIp === 'Unavailable') {
      return this.t('不可用', 'Unavailable');
    }
    return this.intranetIp;
  }

  private displayExitIp(): string {
    if (this.exitIpText === 'Tap to check') {
      return this.t('点击检测', 'Tap to check');
    }
    if (this.exitIpText === 'Checking...') {
      return this.t('检测中...', 'Checking...');
    }
    if (this.exitIpText === 'Probe failed') {
      return this.t('检测失败', 'Probe failed');
    }
    return this.exitIpText;
  }

  private modeLabel(mode: string): string {
    if (mode === 'rule') {
      return this.t('规则', 'RULE');
    }
    if (mode === 'global') {
      return this.t('全局', 'GLOBAL');
    }
    return this.t('直连', 'DIRECT');
  }

  @Builder
  StatusWidgetCard() {
    Column({ space: 12 }) {
      Row() {
        Column({ space: 3 }) {
          Row({ space: 8 }) {
            Column()
              .width(10)
              .height(10)
              .borderRadius(5)
              .backgroundColor(this.isConnected ? '#0A8A3C' : '#9CA3AF')
            Text(this.displayStatusText())
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.isConnected ? '#0A8A3C' : '#111827')
          }
          Text(this.isConnected
            ? `${this.getPrimaryGroup()?.now ?? this.modeLabel(this.proxyMode)}  ·  ${this.uptimeText}`
            : `${this.t('配置', 'Profile')}: ${this.getActiveProfile()?.name ?? this.t('无', 'None')}`)
            .fontSize(13)
            .fontColor('#666666')
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        this.CardEditControls('status')
      }
      .width('100%')

      if (!this.editingDashboard) {
        Row({ space: 10 }) {
          if (!this.isConnected) {
            Button(this.t('启动 VPN', 'Start VPN'))
              .layoutWeight(1)
              .backgroundColor('#0A59F7')
              .onClick(() => {
                this.startVpn();
              })
            Button(this.t('本地代理', 'Local Proxy'))
              .layoutWeight(1)
              .backgroundColor('#4B5563')
              .onClick(() => {
                this.startLocalProxyMode();
              })
          } else {
            Button(this.isVpnMode ? this.t('停止 VPN', 'Stop VPN') : this.t('停止本地内核', 'Stop Local Core'))
              .layoutWeight(1)
              .backgroundColor('#DC2626')
              .onClick(() => {
                this.stopVpn();
              })
          }
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding(16)
    .backgroundColor('#F4F6FA')
    .borderRadius(16)
    .border({
      width: this.editingDashboard ? 1.5 : 0,
      color: '#0A59F7',
    })
  }

  @Builder
  NetworkSpeedWidgetCard() {
    Column({ space: 10 }) {
      Row() {
        Text(this.t('网络速度', 'Network Speed'))
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor('#4B5563')
          .layoutWeight(1)
        this.CardEditControls('networkSpeed')
      }
      .width('100%')

      Row({ space: 16 }) {
        Column({ space: 2 }) {
          Text(this.t('↑ 上传', '↑ Upload'))
            .fontSize(12)
            .fontColor('#666666')
          Text(this.upSpeed)
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor('#111827')
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Column({ space: 2 }) {
          Text(this.t('↓ 下载', '↓ Download'))
            .fontSize(12)
            .fontColor('#666666')
          Text(this.downSpeed)
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor('#0A59F7')
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')

      // Lightweight live throughput sparkline bars
      Row({ space: 3 }) {
        ForEach(this.speedHistory, (val: number, idx: number) => {
          Column()
            .layoutWeight(1)
            .height(Math.max(4, Math.min(36, Math.round((val / this.getMaxSpeedSample()) * 36))))
            .backgroundColor(val > 0 ? '#0A59F7' : '#D1D5DB')
            .borderRadius(3)
        }, (val: number, idx: number) => `${idx}_${val}`)
      }
      .width('100%')
      .height(40)
      .alignItems(VerticalAlign.Bottom)
    }
    .width('100%')
    .padding(16)
    .backgroundColor('#F4F6FA')
    .borderRadius(16)
    .border({
      width: this.editingDashboard ? 1.5 : 0,
      color: '#0A59F7',
    })
  }

  @Builder
  OutboundModeWidgetCard() {
    Column({ space: 10 }) {
      Row() {
        Text(this.t('出站模式', 'Outbound Mode'))
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor('#4B5563')
          .layoutWeight(1)
        this.CardEditControls('outboundMode')
      }
      .width('100%')

      Row({ space: 6 }) {
        ForEach(['rule', 'global', 'direct'], (mode: string) => {
          Button(this.modeLabel(mode))
            .layoutWeight(1)
            .height(34)
            .fontSize(12)
            .backgroundColor(this.proxyMode === mode ? '#0A59F7' : '#E5E7EB')
            .fontColor(this.proxyMode === mode ? '#FFFFFF' : '#1F2937')
            .onClick(() => {
              if (!this.editingDashboard) {
                this.switchMode(mode);
              }
            })
        }, (mode: string) => `${mode}_${this.proxyMode === mode}_${this.appLanguage}`)
      }
      .width('100%')
    }
    .width('100%')
    .padding(14)
    .backgroundColor('#F4F6FA')
    .borderRadius(16)
    .border({
      width: this.editingDashboard ? 1.5 : 0,
      color: '#0A59F7',
    })
  }

  @Builder
  TrafficUsageWidgetCard() {
    Column({ space: 8 }) {
      Row() {
        Text(this.t('流量统计', 'Traffic Usage'))
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor('#4B5563')
          .layoutWeight(1)
        this.CardEditControls('trafficUsage')
      }
      .width('100%')

      Row({ space: 12 }) {
        Column({ space: 2 }) {
          Text(this.t('总上传', 'Total Up'))
            .fontSize(11)
            .fontColor('#666666')
          Text(this.totalUp)
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Column({ space: 2 }) {
          Text(this.t('总下载', 'Total Down'))
            .fontSize(11)
            .fontColor('#666666')
          Text(this.totalDown)
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
    }
    .width('100%')
    .padding(14)
    .backgroundColor('#F4F6FA')
    .borderRadius(16)
    .border({
      width: this.editingDashboard ? 1.5 : 0,
      color: '#0A59F7',
    })
  }

  @Builder
  IntranetIpWidgetCard() {
    Column({ space: 8 }) {
      Row() {
        Text(this.t('内网 IP', 'Intranet IP'))
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor('#4B5563')
          .layoutWeight(1)
        this.CardEditControls('intranetIp')
      }
      .width('100%')

      Text(this.displayIntranetIp())
        .fontSize(17)
        .fontWeight(FontWeight.Bold)
        .fontFamily('monospace')
        .fontColor('#111827')
    }
    .width('100%')
    .padding(14)
    .backgroundColor('#F4F6FA')
    .borderRadius(16)
    .alignItems(HorizontalAlign.Start)
    .border({
      width: this.editingDashboard ? 1.5 : 0,
      color: '#0A59F7',
    })
    .onClick(() => {
      if (!this.editingDashboard) {
        this.refreshIntranetIp();
      }
    })
  }

  @Builder
  MemoryInfoWidgetCard() {
    Column({ space: 8 }) {
      Row() {
        Text(this.t('内存信息', 'Memory Info'))
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor('#4B5563')
          .layoutWeight(1)
        this.CardEditControls('memoryInfo')
      }
      .width('100%')

      Text(this.memoryRss)
        .fontSize(17)
        .fontWeight(FontWeight.Bold)
        .fontColor('#111827')
    }
    .width('100%')
    .padding(14)
    .backgroundColor('#F4F6FA')
    .borderRadius(16)
    .alignItems(HorizontalAlign.Start)
    .border({
      width: this.editingDashboard ? 1.5 : 0,
      color: '#0A59F7',
    })
  }

  @Builder
  ProfilesWidgetCard() {
    Column({ space: 8 }) {
      Row() {
        Text(this.t('配置', 'Profile'))
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor('#4B5563')
          .layoutWeight(1)
        this.CardEditControls('profiles')
      }
      .width('100%')

      Text(this.getActiveProfile()?.name ?? this.t('无', 'None'))
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .fontColor('#111827')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .padding(14)
    .backgroundColor('#F4F6FA')
    .borderRadius(16)
    .alignItems(HorizontalAlign.Start)
    .border({
      width: this.editingDashboard ? 1.5 : 0,
      color: '#0A59F7',
    })
    .onClick(() => {
      if (!this.editingDashboard) {
        this.currentTab = 2;
      }
    })
  }

  @Builder
  ProxyGroupsWidgetCard() {
    Column({ space: 8 }) {
      Row() {
        Text(this.t('策略组', 'Proxy Group'))
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor('#4B5563')
          .layoutWeight(1)
        this.CardEditControls('proxyGroups')
      }
      .width('100%')

      Text(this.getPrimaryGroup()?.now ?? (this.isConnected ? this.t('自动', 'Auto') : '--'))
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .fontColor('#0A59F7')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .padding(14)
    .backgroundColor('#F4F6FA')
    .borderRadius(16)
    .alignItems(HorizontalAlign.Start)
    .border({
      width: this.editingDashboard ? 1.5 : 0,
      color: '#0A59F7',
    })
    .onClick(() => {
      if (!this.editingDashboard) {
        this.currentTab = 1;
      }
    })
  }

  @Builder
  ConnectionStatsWidgetCard() {
    Column({ space: 8 }) {
      Row() {
        Text(this.t('连接统计', 'Connections'))
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor('#4B5563')
          .layoutWeight(1)
        this.CardEditControls('connectionStats')
      }
      .width('100%')

      Text(`${this.openConnections} TCP · ${this.udpFlows} UDP`)
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor('#111827')
    }
    .width('100%')
    .padding(14)
    .backgroundColor('#F4F6FA')
    .borderRadius(16)
    .alignItems(HorizontalAlign.Start)
    .border({
      width: this.editingDashboard ? 1.5 : 0,
      color: '#0A59F7',
    })
  }

  @Builder
  KeepAliveWidgetCard() {
    Column({ space: 6 }) {
      Row() {
        Text('Keep-Alive')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor('#4B5563')
          .layoutWeight(1)
        this.CardEditControls('keepAlive')
      }
      .width('100%')

      Row() {
        Text(this.keepAliveOn ? 'Running' : 'Off')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.keepAliveOn ? '#0A8A3C' : '#666666')
          .layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.keepAliveOn })
          .enabled(!this.editingDashboard)
          .onChange((isOn: boolean) => {
            this.toggleKeepAlive(isOn);
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding(14)
    .backgroundColor('#F4F6FA')
    .borderRadius(16)
    .border({
      width: this.editingDashboard ? 1.5 : 0,
      color: '#0A59F7',
    })
  }

  @Builder
  VpnButtonWidgetCard() {
    Column({ space: 6 }) {
      Row() {
        Text('VPN')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor('#4B5563')
          .layoutWeight(1)
        this.CardEditControls('vpnButton')
      }
      .width('100%')

      Row() {
        Text(this.isConnected && this.isVpnMode ? this.t('已开启', 'Active') : this.t('已停止', 'Stopped'))
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.isConnected && this.isVpnMode ? '#0A8A3C' : '#666666')
          .layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.isConnected && this.isVpnMode })
          .enabled(!this.editingDashboard)
          .onChange((isOn: boolean) => {
            if (isOn && !this.isConnected) {
              this.startVpn();
            } else if (!isOn && this.isConnected && this.isVpnMode) {
              this.stopVpn();
            }
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding(14)
    .backgroundColor('#F4F6FA')
    .borderRadius(16)
    .border({
      width: this.editingDashboard ? 1.5 : 0,
      color: '#0A59F7',
    })
  }

  @Builder
  NetworkTakeoverWidgetCard() {
    Column({ space: 8 }) {
      Row() {
        Text(this.t('网络接管', 'Network Takeover'))
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor('#4B5563')
          .layoutWeight(1)
        this.CardEditControls('networkTakeover')
      }
      .width('100%')

      Text(this.isConnected
        ? (this.isVpnMode ? 'TUN 172.19.0.1/30' : this.t('本地代理 :7890', 'Local Proxy :7890'))
        : this.t('未启用', 'Inactive'))
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.isConnected ? '#0A59F7' : '#666666')
    }
    .width('100%')
    .padding(14)
    .backgroundColor('#F4F6FA')
    .borderRadius(16)
    .alignItems(HorizontalAlign.Start)
    .border({
      width: this.editingDashboard ? 1.5 : 0,
      color: '#0A59F7',
    })
  }

  @Builder
  ServiceStatusWidgetCard() {
    Column({ space: 6 }) {
      Row() {
        Text(this.t('服务状态', 'Service Status'))
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor('#4B5563')
          .layoutWeight(1)
        this.CardEditControls('serviceStatus')
      }
      .width('100%')

      Text(this.displayExitIp())
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontFamily('monospace')
        .fontColor(this.exitDelayMs > 0 ? '#0A8A3C' : '#111827')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      if (this.exitDelayMs > 0) {
        Text(`${this.exitDelayMs} ms`)
          .fontSize(11)
          .fontColor('#666666')
      }
    }
    .width('100%')
    .padding(14)
    .backgroundColor('#F4F6FA')
    .borderRadius(16)
    .alignItems(HorizontalAlign.Start)
    .border({
      width: this.editingDashboard ? 1.5 : 0,
      color: '#0A59F7',
    })
    .onClick(() => {
      if (!this.editingDashboard) {
        this.probeServiceStatus();
      }
    })
  }

  @Builder
  RenderDashboardWidget(widgetId: string) {
    if (widgetId === 'status') {
      this.StatusWidgetCard()
    } else if (widgetId === 'networkSpeed') {
      this.NetworkSpeedWidgetCard()
    } else if (widgetId === 'outboundMode') {
      this.OutboundModeWidgetCard()
    } else if (widgetId === 'vpnButton') {
      this.VpnButtonWidgetCard()
    } else if (widgetId === 'networkTakeover') {
      this.NetworkTakeoverWidgetCard()
    } else if (widgetId === 'serviceStatus') {
      this.ServiceStatusWidgetCard()
    } else if (widgetId === 'trafficUsage') {
      this.TrafficUsageWidgetCard()
    } else if (widgetId === 'intranetIp') {
      this.IntranetIpWidgetCard()
    } else if (widgetId === 'memoryInfo') {
      this.MemoryInfoWidgetCard()
    } else if (widgetId === 'profiles') {
      this.ProfilesWidgetCard()
    } else if (widgetId === 'proxyGroups') {
      this.ProxyGroupsWidgetCard()
    } else if (widgetId === 'connectionStats') {
      this.ConnectionStatsWidgetCard()
    }
  }

  @Builder
  AddWidgetSheetContent() {
    Column({ space: 12 }) {
      Row() {
        Text(this.t('添加仪表盘模块', 'Add Dashboard Module'))
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .layoutWeight(1)
        Button(this.t('关闭', 'Close'))
          .height(32)
          .backgroundColor('#E5E7EB')
          .fontColor('#1F2937')
          .onClick(() => {
            this.showAddWidgetSheet = false;
          })
      }
      .width('100%')

      if (this.getAvailableWidgetsToAdd().length === 0) {
        Text(this.t('所有可用模块均已添加到仪表盘。', 'All available modules are already on the Dashboard.'))
          .fontSize(14)
          .fontColor('#666666')
          .margin({ top: 20, bottom: 20 })
      } else {
        List({ space: 8 }) {
          ForEach(this.getAvailableWidgetsToAdd(), (meta: DashboardWidgetMeta) => {
            ListItem() {
              Row() {
                Column({ space: 3 }) {
                  Text(this.t(meta.titleZh, meta.title))
                    .fontSize(15)
                    .fontWeight(FontWeight.Medium)
                  Text(this.t(meta.descriptionZh, meta.description))
                    .fontSize(12)
                    .fontColor('#666666')
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Button(this.t('+ 添加', '+ Add'))
                  .height(30)
                  .fontSize(12)
                  .backgroundColor('#0A59F7')
                  .onClick(() => {
                    this.addDashboardWidget(meta.id);
                  })
              }
              .width('100%')
              .padding(12)
              .backgroundColor('#F4F6FA')
              .borderRadius(12)
            }
          }, (meta: DashboardWidgetMeta) => `${meta.id}_${this.appLanguage}`)
        }
        .width('100%')
        .layoutWeight(1)
      }
    }
    .padding(16)
    .width('100%')
    .height('100%')
  }

  @Builder
  DashboardTab() {
    Column() {
      // Top header: Left = Dashboard title, Right = Customize / Edit actions
      Row({ space: 8 }) {
        Text(this.t('仪表盘', 'Dashboard'))
          .fontSize(24)
          .fontWeight(FontWeight.Bold)
          .fontColor('#111827')
          .layoutWeight(1)

        if (this.editingDashboard) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.plus'))
              .fontSize(18)
              .fontColor(['#0A59F7'])
          }
          .width(36)
          .height(36)
          .backgroundColor('#EBF2FF')
          .onClick(() => {
            this.showAddWidgetSheet = true;
          })

          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.arrow_clockwise'))
              .fontSize(18)
              .fontColor(['#1F2937'])
          }
          .width(36)
          .height(36)
          .backgroundColor('#F4F6FA')
          .onClick(() => {
            this.resetDashboardWidgets();
          })

          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(18)
              .fontColor(['#FFFFFF'])
          }
          .width(36)
          .height(36)
          .backgroundColor('#0A59F7')
          .onClick(() => {
            this.editingDashboard = false;
            this.showAddWidgetSheet = false;
          })
        } else {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.square_and_pencil'))
              .fontSize(18)
              .fontColor(['#1F2937'])
          }
          .width(36)
          .height(36)
          .backgroundColor('#F4F6FA')
          .onClick(() => {
            this.editingDashboard = true;
          })
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 14, bottom: 10 })

      Scroll() {
        GridRow({
          columns: { sm: 2, md: 4, lg: 4 },
          gutter: { x: 12, y: 12 },
        }) {
          ForEach(this.dashboardWidgets, (widgetId: string) => {
            GridCol({
              span: {
                sm: (getWidgetMeta(widgetId)?.wide ?? false) ? 2 : 1,
                md: (getWidgetMeta(widgetId)?.wide ?? false) ? 4 : 2,
                lg: (getWidgetMeta(widgetId)?.wide ?? false) ? 4 : 2,
              },
            }) {
              this.RenderDashboardWidget(widgetId)
            }
          }, (widgetId: string) => `${widgetId}_${this.editingDashboard}_${this.dashboardWidgets.indexOf(widgetId)}`)
        }
        .padding({ left: 16, right: 16, bottom: 88 })
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
    .bindSheet($$this.showAddWidgetSheet, this.AddWidgetSheetContent(), {
      height: SheetSize.MEDIUM,
      showClose: false,
      dragBar: true,
    })
  }

  @Builder
  ProxiesStyleSheetContent() {
    Column({ space: 14 }) {
      Text(this.t('代理样式', 'Proxies Style'))
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor('#111827')
        .width('100%')

      Column({ space: 6 }) {
        Text(this.t('布局', 'Layout'))
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor('#6B7280')
        Row({ space: 8 }) {
          Button(this.t('单栏', '1 Col'))
            .layoutWeight(1)
            .height(34)
            .fontSize(12)
            .backgroundColor(this.proxyColumns === 1 ? '#0A59F7' : '#E5E7EB')
            .fontColor(this.proxyColumns === 1 ? '#FFFFFF' : '#1F2937')
            .onClick(() => {
              this.updateProxiesStyle(1, this.proxyCardHeightMode);
            })
          Button(this.t('双栏', '2 Cols'))
            .layoutWeight(1)
            .height(34)
            .fontSize(12)
            .backgroundColor(this.proxyColumns === 2 ? '#0A59F7' : '#E5E7EB')
            .fontColor(this.proxyColumns === 2 ? '#FFFFFF' : '#1F2937')
            .onClick(() => {
              this.updateProxiesStyle(2, this.proxyCardHeightMode);
            })
        }
        .width('100%')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      Column({ space: 6 }) {
        Text(this.t('尺寸', 'Size'))
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor('#6B7280')
        Row({ space: 6 }) {
          ForEach(['compact', 'standard', 'loose'], (mode: string) => {
            Button(mode === 'compact'
              ? this.t('紧凑', 'Compact')
              : (mode === 'loose' ? this.t('宽松', 'Loose') : this.t('标准', 'Standard')))
              .layoutWeight(1)
              .height(34)
              .fontSize(12)
              .padding({ left: 4, right: 4 })
              .backgroundColor(this.proxyCardHeightMode === mode ? '#0A59F7' : '#E5E7EB')
              .fontColor(this.proxyCardHeightMode === mode ? '#FFFFFF' : '#1F2937')
              .onClick(() => {
                this.updateProxiesStyle(this.proxyColumns, mode);
              })
          }, (mode: string) => `${mode}_${this.proxyCardHeightMode === mode}_${this.appLanguage}`)
        }
        .width('100%')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .padding(14)
    .width(260)
  }

  @Builder
  ProxiesTab() {
    Column({ space: 10 }) {
      // Top header: Left = Proxies title, Right = 4 icon-only FlClash toolbar buttons
      Row({ space: 8 }) {
        Text(this.t('代理', 'Proxies'))
          .fontSize(24)
          .fontWeight(FontWeight.Bold)
          .fontColor('#111827')
          .layoutWeight(1)

        // 1. Search icon
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph(this.proxySearchOpen ? $r('sys.symbol.xmark') : $r('sys.symbol.magnifyingglass'))
            .fontSize(18)
            .fontColor([this.proxySearchOpen ? '#0A59F7' : '#1F2937'])
        }
        .width(36)
        .height(36)
        .backgroundColor(this.proxySearchOpen ? '#EBF2FF' : '#F4F6FA')
        .onClick(() => {
          this.proxySearchOpen = !this.proxySearchOpen;
          if (!this.proxySearchOpen) {
            this.proxySearchQuery = '';
          }
        })

        // 2. Batch delay test (lightning bolt icon)
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.bolt_fill'))
            .fontSize(18)
            .fontColor([this.batchTestingDelay ? '#0A59F7' : '#1F2937'])
        }
        .width(36)
        .height(36)
        .backgroundColor(this.batchTestingDelay ? '#EBF2FF' : '#F4F6FA')
        .enabled(this.isConnected && !this.batchTestingDelay)
        .onClick(() => {
          this.batchTestAllNodesDelay();
        })

        // 3. Locate current node (target/scope icon)
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.scope'))
            .fontSize(18)
            .fontColor(['#1F2937'])
        }
        .width(36)
        .height(36)
        .backgroundColor('#F4F6FA')
        .enabled(this.isConnected)
        .onClick(() => {
          this.locateCurrentNode();
        })

        // 4. Customize style (sliders icon) with top-right anchored popup
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.slider_horizontal_2'))
            .fontSize(18)
            .fontColor([this.showProxiesStyleSheet ? '#0A59F7' : '#1F2937'])
        }
        .width(36)
        .height(36)
        .backgroundColor(this.showProxiesStyleSheet ? '#EBF2FF' : '#F4F6FA')
        .onClick(() => {
          this.showProxiesStyleSheet = !this.showProxiesStyleSheet;
        })
        .bindPopup(this.showProxiesStyleSheet, {
          builder: this.ProxiesStyleSheetContent,
          placement: Placement.BottomRight,
          enableArrow: true,
          autoCancel: true,
          radius: 16,
          onStateChange: (e) => {
            if (!e.isVisible) {
              this.showProxiesStyleSheet = false;
            }
          },
        })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 14, bottom: 2 })

      if (this.proxySearchOpen) {
        TextInput({ placeholder: this.t('按名称搜索节点...', 'Search nodes by name...'), text: this.proxySearchQuery })
          .height(38)
          .margin({ left: 16, right: 16 })
          .backgroundColor('#F4F6FA')
          .borderRadius(12)
          .onChange((val: string) => {
            this.proxySearchQuery = val;
          })
      }

      if (this.groups.length === 0) {
        Text(this.isConnected
          ? this.t('当前配置无可用策略组', 'No proxy groups in active profile')
          : this.t('请先启动 VPN 或本地代理', 'Start VPN or Local Proxy first'))
          .fontSize(14)
          .fontColor('#666666')
          .margin({ top: 32 })
      } else {
        Scroll() {
          Row({ space: 8 }) {
            ForEach(this.groups, (group: ProxyGroupInfo) => {
              Button(group.name)
                .height(34)
                .fontSize(13)
                .backgroundColor(this.selectedGroupName === group.name ? '#0A59F7' : '#F4F6FA')
                .fontColor(this.selectedGroupName === group.name ? '#FFFFFF' : '#1F2937')
                .onClick(() => {
                  this.selectedGroupName = group.name;
                })
            }, (group: ProxyGroupInfo) => `${group.name}_${this.selectedGroupName === group.name}`)
          }
          .padding({ left: 16, right: 16 })
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')

        Grid(this.proxiesScroller) {
          ForEach(this.getFilteredGroupNodes(), (nodeName: string) => {
            GridItem() {
              Column() {
                // Row 1: Node name
                Text(nodeName)
                  .fontSize(14)
                  .fontWeight(this.getSelectedGroup()?.now === nodeName ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.getSelectedGroup()?.now === nodeName ? '#0A59F7' : '#111827')
                  .maxLines(this.proxyCardHeightMode === 'compact' ? 1 : 2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')

                Blank()

                // Row 2: Left = protocol type, Right = delay (hidden if untested, "-- ms" while testing)
                Row() {
                  Text(this.nodeTypeMap[nodeName] ?? '')
                    .fontSize(12)
                    .fontColor('#6B7280')
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)

                  if (this.delayMap[nodeName] !== undefined) {
                    Text(this.delayMap[nodeName] === -999
                      ? '-- ms'
                      : (this.delayMap[nodeName] > 0
                        ? `${this.delayMap[nodeName]} ms`
                        : (this.delayMap[nodeName] === -1 ? this.t('超时', 'Timeout') : this.t('失败', 'Failed'))))
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.delayMap[nodeName] === -999
                        ? '#9CA3AF'
                        : (this.delayMap[nodeName] > 0
                          ? (this.delayMap[nodeName] < 200 ? '#0A8A3C' : (this.delayMap[nodeName] < 500 ? '#D97706' : '#DC2626'))
                          : '#DC2626'))
                      .onClick(() => {
                        this.testNodeDelay(nodeName);
                      })
                  }
                }
                .width('100%')
              }
              .width('100%')
              .height(getProxyCardHeight(this.proxyCardHeightMode))
              .padding({ left: 12, right: 12, top: 10, bottom: 10 })
              .borderRadius(14)
              .border({
                width: this.getSelectedGroup()?.now === nodeName ? 1.5 : 0,
                color: '#0A59F7',
              })
              .stateStyles({
                normal: {
                  .backgroundColor(this.getSelectedGroup()?.now === nodeName ? '#EBF2FF' : '#F4F6FA')
                },
                pressed: {
                  .backgroundColor(this.getSelectedGroup()?.now === nodeName ? '#D6E4FF' : '#E5E7EB')
                },
              })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
              .onClick(() => {
                const grp = this.getSelectedGroup();
                if (grp !== undefined) {
                  this.selectProxyNode(grp.name, nodeName);
                }
              })
            }
          }, (nodeName: string) =>
            `${this.selectedGroupName}_${nodeName}_${this.getSelectedGroup()?.now === nodeName}_${this.delayMap[nodeName] ?? -888}_${this.proxyCardHeightMode}_${this.nodeTypeMap[nodeName] ?? ''}`)
        }
        .columnsTemplate(this.proxyColumns === 1 ? '1fr' : '1fr 1fr')
        .columnsGap(8)
        .rowsGap(8)
        .padding({ left: 16, right: 16, bottom: 88 })
        .layoutWeight(1)
        .width('100%')
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  ProfileAddPopupContent() {
    if (this.profileAddPopupMode === 'link') {
      Column({ space: 10 }) {
        Row() {
          Text(this.t('链接导入', 'Import URL'))
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor('#111827')
            .layoutWeight(1)
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(14)
              .fontColor(['#4B5563'])
          }
          .width(28)
          .height(28)
          .backgroundColor('#F4F6FA')
          .onClick(() => {
            this.profileAddPopupMode = 'menu';
          })
        }
        .width('100%')

        TextInput({ placeholder: this.t('配置名称（可选）', 'Profile name (optional)'), text: this.subNameInput })
          .height(38)
          .fontSize(13)
          .backgroundColor('#F4F6FA')
          .borderRadius(10)
          .onChange((val: string) => {
            this.subNameInput = val;
          })

        TextInput({ placeholder: 'https://example.com/clash.yaml', text: this.subUrlInput })
          .height(38)
          .fontSize(13)
          .backgroundColor('#F4F6FA')
          .borderRadius(10)
          .onChange((val: string) => {
            this.subUrlInput = val;
          })

        Button(this.importingSub ? this.t('正在导入...', 'Importing...') : this.t('导入配置', 'Import'))
          .enabled(!this.importingSub && this.subUrlInput.trim().length > 0)
          .width('100%')
          .height(36)
          .fontSize(13)
          .backgroundColor('#0A59F7')
          .onClick(() => {
            this.importSubscription();
          })
      }
      .padding(14)
      .width(280)
    } else {
      Column({ space: 4 }) {
        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.qrcode'))
            .fontSize(18)
            .fontColor(['#1F2937'])
          Text(this.t('二维码导入', 'QR Code'))
            .fontSize(14)
            .fontColor('#111827')
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .borderRadius(10)
        .onClick(() => {
          this.scanQrCodeToImport();
        })

        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.doc'))
            .fontSize(18)
            .fontColor(['#1F2937'])
          Text(this.t('文件导入', 'File'))
            .fontSize(14)
            .fontColor('#111827')
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .borderRadius(10)
        .onClick(() => {
          this.pickFileToImport();
        })

        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.link'))
            .fontSize(18)
            .fontColor(['#1F2937'])
          Text(this.t('链接导入', 'URL'))
            .fontSize(14)
            .fontColor('#111827')
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .borderRadius(10)
        .onClick(() => {
          this.profileAddPopupMode = 'link';
        })
      }
      .padding(6)
      .width(168)
    }
  }

  @Builder
  ProfileContextMenu(item: ProfileItem) {
    Menu() {
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.square_and_pencil')).fontColor(['#1F2937']),
        content: this.t('编辑', 'Edit'),
      })
        .onClick(() => {
          this.openEditProfile(item);
        })

      if (item.url.trim().length > 0) {
        MenuItem({
          symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.arrow_clockwise')).fontColor(['#1F2937']),
          content: this.t('更新', 'Update'),
        })
          .onClick(() => {
            this.updateSingleProfile(item);
          })
      }

      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.trash')).fontColor(['#DC2626']),
        content: this.t('删除', 'Delete'),
      })
        .contentFontColor('#DC2626')
        .onClick(() => {
          this.deleteProfileItem(item);
        })
    }
  }

  @Builder
  ProfileSheetContent() {
    if (this.profileSheetMode === 'link') {
      Column({ space: 12 }) {
        Row() {
          Text(this.t('链接导入', 'Import URL'))
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .layoutWeight(1)
          Button(this.t('取消', 'Cancel'))
            .height(32)
            .backgroundColor('#E5E7EB')
            .fontColor('#1F2937')
            .onClick(() => {
              this.showProfileSheet = false;
            })
        }
        .width('100%')

        TextInput({ placeholder: this.t('配置名称（可选）', 'Profile name (optional)'), text: this.subNameInput })
          .backgroundColor('#F4F6FA')
          .borderRadius(12)
          .onChange((val: string) => {
            this.subNameInput = val;
          })
        TextInput({ placeholder: 'https://example.com/clash.yaml', text: this.subUrlInput })
          .backgroundColor('#F4F6FA')
          .borderRadius(12)
          .onChange((val: string) => {
            this.subUrlInput = val;
          })
        Button(this.importingSub ? this.t('正在导入...', 'Importing...') : this.t('导入配置', 'Import'))
          .enabled(!this.importingSub && this.subUrlInput.trim().length > 0)
          .width('100%')
          .backgroundColor('#0A59F7')
          .onClick(() => {
            this.importSubscription();
          })
      }
      .padding(16)
      .width('100%')
    } else {
      Column({ space: 12 }) {
        Row() {
          Text(this.t('编辑配置', 'Edit Profile'))
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .layoutWeight(1)
          Button(this.t('取消', 'Cancel'))
            .height(32)
            .backgroundColor('#E5E7EB')
            .fontColor('#1F2937')
            .onClick(() => {
              this.showProfileSheet = false;
            })
        }
        .width('100%')

        TextInput({ placeholder: this.t('配置名称', 'Profile name'), text: this.editProfileName })
          .backgroundColor('#F4F6FA')
          .borderRadius(12)
          .onChange((val: string) => {
            this.editProfileName = val;
          })
        if (this.editProfileUrl.length > 0) {
          TextInput({ placeholder: this.t('订阅链接', 'Subscription URL'), text: this.editProfileUrl })
            .backgroundColor('#F4F6FA')
            .borderRadius(12)
            .onChange((val: string) => {
              this.editProfileUrl = val;
            })
        }
        Button(this.t('保存', 'Save'))
          .width('100%')
          .backgroundColor('#0A59F7')
          .onClick(() => {
            this.saveEditedProfile();
          })
      }
      .padding(16)
      .width('100%')
    }
  }

  @Builder
  ProfilesTab() {
    Column({ space: 10 }) {
      // Top header: Left = Profile title, Right = Refresh All + Add (+) icon buttons
      Row({ space: 8 }) {
        Text(this.t('配置', 'Profile'))
          .fontSize(24)
          .fontWeight(FontWeight.Bold)
          .fontColor('#111827')
          .layoutWeight(1)

        // 1. Refresh all subscriptions
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.arrow_clockwise'))
            .fontSize(18)
            .fontColor([this.updatingAllProfiles ? '#0A59F7' : '#1F2937'])
        }
        .width(36)
        .height(36)
        .backgroundColor(this.updatingAllProfiles ? '#EBF2FF' : '#F4F6FA')
        .enabled(!this.updatingAllProfiles)
        .onClick(() => {
          this.updateAllProfiles();
        })

        // 2. Add profile (+) with top-right anchored popup
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.plus'))
            .fontSize(18)
            .fontColor([this.showProfileAddPopup ? '#0A59F7' : '#1F2937'])
        }
        .width(36)
        .height(36)
        .backgroundColor(this.showProfileAddPopup ? '#EBF2FF' : '#F4F6FA')
        .onClick(() => {
          if (!this.showProfileAddPopup) {
            this.profileAddPopupMode = 'menu';
          }
          this.showProfileAddPopup = !this.showProfileAddPopup;
        })
        .bindPopup(this.showProfileAddPopup, {
          builder: this.ProfileAddPopupContent,
          placement: Placement.BottomRight,
          enableArrow: true,
          autoCancel: true,
          radius: 16,
          onStateChange: (e) => {
            if (!e.isVisible) {
              this.showProfileAddPopup = false;
              this.profileAddPopupMode = 'menu';
            }
          },
        })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 14, bottom: 2 })

      List({ space: 10 }) {
        ForEach(this.profiles, (item: ProfileItem) => {
          ListItem() {
            Row({ space: 10 }) {
              Column({ space: 4 }) {
                Text(item.name)
                  .fontSize(15)
                  .fontWeight(this.activeProfileId === item.id ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.activeProfileId === item.id ? '#0A59F7' : '#111827')
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(formatProfileUsage(item))
                  .fontSize(12)
                  .fontColor('#6B7280')
                  .maxLines(1)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Row({ space: 6 }) {
                if (this.activeProfileId === item.id) {
                  SymbolGlyph($r('sys.symbol.checkmark'))
                    .fontSize(16)
                    .fontColor(['#0A59F7'])
                }
                Text(formatRelativeTime(item.updatedAt, this.appLanguage === 'zh'))
                  .fontSize(12)
                  .fontColor('#6B7280')
              }
              .alignItems(VerticalAlign.Center)
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 14, bottom: 14 })
            .borderRadius(16)
            .border({
              width: this.activeProfileId === item.id ? 1.5 : 0,
              color: '#0A59F7',
            })
            .stateStyles({
              normal: {
                .backgroundColor(this.activeProfileId === item.id ? '#EBF2FF' : '#F4F6FA')
              },
              pressed: {
                .backgroundColor(this.activeProfileId === item.id ? '#D6E4FF' : '#E5E7EB')
              },
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
            .onClick(() => {
              this.applyProfileLive(item);
            })
            .bindContextMenu(this.ProfileContextMenu(item), ResponseType.LongPress, {
              preview: MenuPreviewMode.NONE,
            })
          }
        }, (item: ProfileItem) =>
          `${item.id}_${item.name}_${item.updatedAt}_${item.total ?? -1}_${item.upload ?? -1}_${item.download ?? -1}_${this.activeProfileId === item.id}`)
      }
      .padding({ left: 16, right: 16, bottom: 88 })
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .bindSheet($$this.showProfileSheet, this.ProfileSheetContent(), {
      height: SheetSize.FIT_CONTENT,
      showClose: false,
      dragBar: true,
    })
  }

  @Builder
  SettingsSubHeader(zh: string, en: string) {
    Row({ space: 10 }) {
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.chevron_left'))
          .fontSize(18)
          .fontColor(['#1F2937'])
      }
      .width(36)
      .height(36)
      .backgroundColor('#F4F6FA')
      .onClick(() => {
        this.settingsSubPage = '';
      })

      Text(this.appLanguage === 'zh' ? zh : en)
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor('#111827')
        .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 14, bottom: 8 })
  }

  @Builder
  SettingsLanguageSubPage() {
    Column({ space: 10 }) {
      this.SettingsSubHeader('语言', 'Language')

      Column({ space: 10 }) {
        Row() {
          Text('简体中文')
            .fontSize(15)
            .fontWeight(this.appLanguage === 'zh' ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.appLanguage === 'zh' ? '#0A59F7' : '#111827')
            .layoutWeight(1)
          if (this.appLanguage === 'zh') {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(16)
              .fontColor(['#0A59F7'])
          }
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 14, bottom: 14 })
        .borderRadius(16)
        .border({
          width: this.appLanguage === 'zh' ? 1.5 : 0,
          color: '#0A59F7',
        })
        .stateStyles({
          normal: { .backgroundColor(this.appLanguage === 'zh' ? '#EBF2FF' : '#F4F6FA') },
          pressed: { .backgroundColor(this.appLanguage === 'zh' ? '#D6E4FF' : '#E5E7EB') },
        })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
        .onClick(() => {
          this.setAppLanguage('zh');
        })

        Row() {
          Text('English')
            .fontSize(15)
            .fontWeight(this.appLanguage === 'en' ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.appLanguage === 'en' ? '#0A59F7' : '#111827')
            .layoutWeight(1)
          if (this.appLanguage === 'en') {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(16)
              .fontColor(['#0A59F7'])
          }
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 14, bottom: 14 })
        .borderRadius(16)
        .border({
          width: this.appLanguage === 'en' ? 1.5 : 0,
          color: '#0A59F7',
        })
        .stateStyles({
          normal: { .backgroundColor(this.appLanguage === 'en' ? '#EBF2FF' : '#F4F6FA') },
          pressed: { .backgroundColor(this.appLanguage === 'en' ? '#D6E4FF' : '#E5E7EB') },
        })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
        .onClick(() => {
          this.setAppLanguage('en');
        })
      }
      .padding({ left: 16, right: 16 })
      .width('100%')
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  SettingsAppearanceSubPage() {
    Column({ space: 10 }) {
      this.SettingsSubHeader('外观', 'Appearance')

      Column({ space: 8 }) {
        Text(this.t('外观设置暂未开放，后续补充主题与配色选项。', 'Appearance settings will be added in a future update.'))
          .fontSize(14)
          .fontColor('#6B7280')
      }
      .width('100%')
      .padding(20)
      .margin({ left: 16, right: 16 })
      .backgroundColor('#F4F6FA')
      .borderRadius(16)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  SettingsBackgroundSubPage() {
    Column({ space: 10 }) {
      this.SettingsSubHeader('后台运行', 'Background Running')

      Column({ space: 12 }) {
        Row() {
          Column({ space: 4 }) {
            Text(this.t('后台长时保活', 'Background Keep-Alive'))
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor('#111827')
            Text(this.t('启用 DATA_TRANSFER 长时任务以减少系统后台查杀', 'Keep app alive via DATA_TRANSFER continuous task'))
              .fontSize(12)
              .fontColor('#6B7280')
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Toggle({ type: ToggleType.Switch, isOn: this.keepAliveOn })
            .onChange((isOn: boolean) => {
              this.toggleKeepAlive(isOn);
            })
        }
        .width('100%')
        .padding(16)
        .backgroundColor('#F4F6FA')
        .borderRadius(16)

        Row() {
          Column({ space: 4 }) {
            Text(this.t('自动开启后台保活', 'Auto-start Keep-Alive'))
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor('#111827')
            Text(this.t('启动应用时自动开启后台长时保活任务', 'Automatically start background keep-alive on app launch'))
              .fontSize(12)
              .fontColor('#6B7280')
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Toggle({ type: ToggleType.Switch, isOn: this.autoKeepAlive })
            .onChange((isOn: boolean) => {
              this.setAutoKeepAlive(isOn);
            })
        }
        .width('100%')
        .padding(16)
        .backgroundColor('#F4F6FA')
        .borderRadius(16)
      }
      .padding({ left: 16, right: 16 })
      .width('100%')
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  SettingsLogsSubPage() {
    Column({ space: 8 }) {
      Row({ space: 10 }) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(18)
            .fontColor(['#1F2937'])
        }
        .width(36)
        .height(36)
        .backgroundColor('#F4F6FA')
        .onClick(() => {
          this.settingsSubPage = '';
        })

        Text(this.t('日志', 'Logs'))
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor('#111827')
          .layoutWeight(1)

        Button(this.t('清空', 'Clear'))
          .height(32)
          .fontSize(13)
          .backgroundColor('#F4F6FA')
          .fontColor('#1F2937')
          .onClick(() => {
            this.logs = [];
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 14, bottom: 4 })

      List({ space: 4 }) {
        ForEach(this.logs, (line: string, idx: number) => {
          ListItem() {
            Text(line)
              .fontSize(12)
              .fontFamily('monospace')
              .width('100%')
          }
        }, (line: string, idx: number) => `${idx}_${line}`)
      }
      .layoutWeight(1)
      .width('100%')
      .padding(12)
      .margin({ left: 16, right: 16, bottom: 16 })
      .backgroundColor('#F4F6FA')
      .borderRadius(14)
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  SettingsTab() {
    if (this.settingsSubPage === 'language') {
      this.SettingsLanguageSubPage()
    } else if (this.settingsSubPage === 'appearance') {
      this.SettingsAppearanceSubPage()
    } else if (this.settingsSubPage === 'background') {
      this.SettingsBackgroundSubPage()
    } else if (this.settingsSubPage === 'logs') {
      this.SettingsLogsSubPage()
    } else {
      Column({ space: 10 }) {
        Row() {
          Text(this.t('设置', 'Settings'))
            .fontSize(24)
            .fontWeight(FontWeight.Bold)
            .fontColor('#111827')
            .layoutWeight(1)
          // Match the 36vp circular icon buttons on Dashboard/Proxies/Profile for pixel-exact baseline alignment.
          Column()
            .width(0)
            .height(36)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ left: 16, right: 16, top: 14, bottom: 2 })

        Scroll() {
          Column({ space: 10 }) {
            // 1. Language
            Row({ space: 12 }) {
              SymbolGlyph($r('sys.symbol.translate'))
                .fontSize(20)
                .fontColor(['#0A59F7'])
              Column({ space: 2 }) {
                Text(this.t('语言', 'Language'))
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#111827')
                Text(this.appLanguage === 'zh' ? '简体中文' : 'English')
                  .fontSize(12)
                  .fontColor('#6B7280')
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(16)
                .fontColor(['#9CA3AF'])
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 14, bottom: 14 })
            .borderRadius(16)
            .stateStyles({
              normal: { .backgroundColor('#F4F6FA') },
              pressed: { .backgroundColor('#E5E7EB') },
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
            .onClick(() => {
              this.settingsSubPage = 'language';
            })

            // 2. Appearance
            Row({ space: 12 }) {
              SymbolGlyph($r('sys.symbol.paintpalette'))
                .fontSize(20)
                .fontColor(['#0A59F7'])
              Column({ space: 2 }) {
                Text(this.t('外观', 'Appearance'))
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#111827')
                Text(this.t('主题与界面样式', 'Theme & display style'))
                  .fontSize(12)
                  .fontColor('#6B7280')
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(16)
                .fontColor(['#9CA3AF'])
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 14, bottom: 14 })
            .borderRadius(16)
            .stateStyles({
              normal: { .backgroundColor('#F4F6FA') },
              pressed: { .backgroundColor('#E5E7EB') },
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
            .onClick(() => {
              this.settingsSubPage = 'appearance';
            })

            // 3. Background Running
            Row({ space: 12 }) {
              SymbolGlyph($r('sys.symbol.bolt_shield'))
                .fontSize(20)
                .fontColor(['#0A59F7'])
              Column({ space: 2 }) {
                Text(this.t('后台运行', 'Background Running'))
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#111827')
                Text(this.keepAliveOn ? this.t('已开启保活', 'Keep-Alive active') : this.t('未开启', 'Off'))
                  .fontSize(12)
                  .fontColor(this.keepAliveOn ? '#0A8A3C' : '#6B7280')
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(16)
                .fontColor(['#9CA3AF'])
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 14, bottom: 14 })
            .borderRadius(16)
            .stateStyles({
              normal: { .backgroundColor('#F4F6FA') },
              pressed: { .backgroundColor('#E5E7EB') },
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
            .onClick(() => {
              this.settingsSubPage = 'background';
            })

            // 4. Logs
            Row({ space: 12 }) {
              SymbolGlyph($r('sys.symbol.doc_text'))
                .fontSize(20)
                .fontColor(['#0A59F7'])
              Column({ space: 2 }) {
                Text(this.t('日志', 'Logs'))
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#111827')
                Text(this.t(`已记录 ${this.logs.length} 条运行日志`, `${this.logs.length} runtime entries`))
                  .fontSize(12)
                  .fontColor('#6B7280')
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(16)
                .fontColor(['#9CA3AF'])
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 14, bottom: 14 })
            .borderRadius(16)
            .stateStyles({
              normal: { .backgroundColor('#F4F6FA') },
              pressed: { .backgroundColor('#E5E7EB') },
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
            .onClick(() => {
              this.settingsSubPage = 'logs';
            })
          }
          .padding({ left: 16, right: 16, bottom: 88 })
        }
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.Top)
      }
      .width('100%')
      .height('100%')
    }
  }

  private makeTabBarStyle(normalIcon: Resource, selectedIcon: Resource, title: string): BottomTabBarStyle {
    const symbol: TabBarSymbol = {
      normal: new SymbolGlyphModifier(normalIcon).fontColor(['#4B5563']).fontSize(22),
      selected: new SymbolGlyphModifier(selectedIcon).fontColor(['#0A59F7']).fontSize(22),
    };
    return BottomTabBarStyle.of(symbol, title)
      .labelStyle({
        selectedColor: '#0A59F7',
        unselectedColor: '#4B5563',
        font: { size: 10, weight: FontWeight.Medium },
      });
  }

  build() {
    HdsTabs({ barPosition: BarPosition.End, index: this.currentTab }) {
      TabContent() {
        this.DashboardTab()
      }
      .tabBar(this.makeTabBarStyle(
        $r('sys.symbol.house'),
        $r('sys.symbol.house_fill'),
        this.t('仪表盘', 'Dashboard'),
      ))

      TabContent() {
        this.ProxiesTab()
      }
      .tabBar(this.makeTabBarStyle(
        $r('sys.symbol.paperplane'),
        $r('sys.symbol.paperplane_fill'),
        this.t('代理', 'Proxies'),
      ))

      TabContent() {
        this.ProfilesTab()
      }
      .tabBar(this.makeTabBarStyle(
        $r('sys.symbol.doc_plaintext'),
        $r('sys.symbol.doc_plaintext_fill'),
        this.t('配置', 'Profile'),
      ))

      TabContent() {
        this.SettingsTab()
      }
      .tabBar(this.makeTabBarStyle(
        $r('sys.symbol.gearshape'),
        $r('sys.symbol.gearshape_fill'),
        this.t('设置', 'Settings'),
      ))
    }
    .barOverlap(true)
    .barFloatingStyle(deviceInfo.sdkApiVersion >= 23 ? {
      barWidth: {
        smallWidth: 268,
        mediumWidth: 288,
        largeWidth: 308,
      },
      barBottomMargin: 14,
    } : undefined)
    .onChange((index: number) => {
      this.currentTab = index;
      if (index !== 3) {
        this.settingsSubPage = '';
      }
    })
    .width('100%')
    .height('100%')
  }
}
