import { common, ConfigurationConstant, Want } from '@kit.AbilityKit';
import { curves, SymbolGlyphModifier } from '@kit.ArkUI';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { picker } from '@kit.CoreFileKit';
import { connection, vpnExtension } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import { HdsTabs } from '@kit.UIDesignKit';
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
  AppSettingsStore,
  DashboardStore,
  DEFAULT_DASHBOARD_WIDGET_IDS,
  DEFAULT_PROXIES_STYLE,
  getWidgetMeta,
  ProxiesStyleStore,
} from '../core/DashboardConfig';
import {
  buildAppCustomTheme,
  extractUrlFromQrText,
  formatBytes,
  formatUptime,
  resolveAccentColor,
  tr,
} from '../core/Formatters';
import { LiveMetrics, LiveMetricsHolder } from '../core/LiveMetricsState';
import { ProfileStore, generateHexToken32 } from '../core/ProfileStore';
import { BackgroundKeepAlive } from '../service/BackgroundKeepAlive';
import { DashboardTabView } from '../views/DashboardTabView';
import { ProfilesTabView } from '../views/ProfilesTabView';
import { ProxiesTabView } from '../views/ProxiesTabView';
import { SettingsTabView } from '../views/SettingsTabView';

const DOMAIN = 0xFF00;
const TAG = 'IndexPage';

@Entry
@Component
struct Index {
  @State currentTab: number = 0;
  @State statusText: string = 'Disconnected';
  @State isConnected: boolean = false;
  @State isVpnMode: boolean = false;
  @State keepAliveOn: boolean = false;
  @State autoStartVpn: boolean = false;
  @State autoKeepAlive: boolean = false;
  @State proxyMode: string = 'rule';

  // Dashboard layout state
  @State editingDashboard: boolean = false;
  @State showAddWidgetSheet: boolean = false;
  @State dashboardWidgets: string[] = DEFAULT_DASHBOARD_WIDGET_IDS.slice();
  @State dashboardLayoutOptions: GridLayoutOptions = { regularSize: [1, 1], irregularIndexes: [0, 1] };

  // Profiles & Proxies state
  @State profiles: ProfileItem[] = [];
  @State activeProfileId: string = '';
  @State importingSub: boolean = false;
  @State updatingAllProfiles: boolean = false;

  @State groups: ProxyGroupInfo[] = [];
  @State selectedGroupName: string = '';
  @State nodeTypeMap: Record<string, string> = {};
  @State delayMap: Record<string, number> = {};
  @State proxySearchOpen: boolean = false;
  @State proxySearchQuery: string = '';
  @State proxyColumns: number = DEFAULT_PROXIES_STYLE.columns;
  @State proxyCardHeightMode: string = DEFAULT_PROXIES_STYLE.cardHeightMode;
  @State batchTestingDelay: boolean = false;

  // Settings & logs state
  @State logs: string[] = [];
  @State appLanguage: string = 'zh';
  @State appColorMode: string = 'system';
  @State appThemeColor: string = 'system';
  @State activeSettingsRoute: string = '';
  @State isSettingsSplit: boolean = false;

  // Observable live metrics nested in @State holder: mutations on .metrics only re-render leaf @ObjectLink cards.
  @State liveMetricsHolder: LiveMetricsHolder = new LiveMetricsHolder();
  private settingsPathStack: NavPathStack = new NavPathStack();
  private store: ProfileStore | undefined = undefined;
  private dashboardStore: DashboardStore | undefined = undefined;
  private proxiesStyleStore: ProxiesStyleStore | undefined = undefined;
  private appSettingsStore: AppSettingsStore | undefined = undefined;
  private rpc: ConcordRpcClient = new ConcordRpcClient();
  private keepAlive: BackgroundKeepAlive = new BackgroundKeepAlive();
  private vpnObserver: vpnExtension.VpnObserver | undefined = undefined;
  private statsTimerId: number = -1;
  private uptimeTimerId: number = -1;
  private colorModeTimerId: number = -1;
  private connectedSinceMs: number = 0;
  private startingVpn: boolean = false;

  aboutToAppear(): void {
    const context = this.getHostContext();
    if (context !== undefined) {
      this.store = new ProfileStore(context.filesDir);
      this.dashboardStore = new DashboardStore(context.filesDir);
      this.proxiesStyleStore = new ProxiesStyleStore(context.filesDir);
      this.appSettingsStore = new AppSettingsStore(context.filesDir);
      this.dashboardWidgets = this.dashboardStore.loadWidgets();
      this.dashboardLayoutOptions = this.buildDashboardLayoutOptions(this.dashboardWidgets);
      const pStyle = this.proxiesStyleStore.load();
      this.proxyColumns = pStyle.columns;
      this.proxyCardHeightMode = pStyle.cardHeightMode;
      const appSettings = this.appSettingsStore.load();
      this.appLanguage = appSettings.language;
      this.autoStartVpn = appSettings.autoStartVpn;
      this.autoKeepAlive = appSettings.autoKeepAlive;
      this.appColorMode = appSettings.colorMode;
      this.appThemeColor = appSettings.themeColor;
      this.applySystemColorMode(this.appColorMode);
      const def = this.store.ensureDefaultProfile();
      this.profiles = this.store.loadProfiles();
      const savedActiveId = appSettings.activeProfileId;
      const hasSaved = savedActiveId.length > 0 &&
        this.profiles.findIndex((p: ProfileItem) => p.id === savedActiveId) >= 0;
      this.activeProfileId = hasSaved ? savedActiveId : (this.profiles.length > 0 ? this.profiles[0].id : def.id);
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
    this.bootstrapConnection();
  }

  private async bootstrapConnection(): Promise<void> {
    await this.tryReconnectExistingVpn();
    if (this.autoStartVpn && !this.isConnected) {
      await this.startVpn();
    }
  }

  onBackPress(): boolean {
    if (this.currentTab === 3 && !this.isSettingsSplit && this.settingsPathStack.size() > 0) {
      this.settingsPathStack.pop(true);
      this.activeSettingsRoute = '';
      return true;
    } else if (this.currentTab === 0 && this.editingDashboard) {
      this.getUIContext().animateTo({ curve: curves.springMotion(0.32, 0.88) }, () => {
        this.editingDashboard = false;
        this.showAddWidgetSheet = false;
      });
      return true;
    } else if (this.currentTab === 1 && this.proxySearchOpen) {
      this.getUIContext().animateTo({ curve: curves.springMotion(0.30, 0.88) }, () => {
        this.proxySearchOpen = false;
        this.proxySearchQuery = '';
      });
      return true;
    }
    return false;
  }

  aboutToDisappear(): void {
    this.stopMetricTimers();
    if (this.colorModeTimerId >= 0) {
      clearTimeout(this.colorModeTimerId);
      this.colorModeTimerId = -1;
    }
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

  private persistAppSettings(): void {
    this.appSettingsStore?.save({
      language: this.appLanguage,
      autoStartVpn: this.autoStartVpn,
      autoKeepAlive: this.autoKeepAlive,
      colorMode: this.appColorMode,
      themeColor: this.appThemeColor,
      activeProfileId: this.activeProfileId,
    });
  }

  private setAppLanguage(lang: string): void {
    this.appLanguage = lang;
    this.persistAppSettings();
  }

  private setAutoStartVpn(enabled: boolean): void {
    this.autoStartVpn = enabled;
    this.persistAppSettings();
  }

  private setAutoKeepAlive(enabled: boolean): void {
    this.autoKeepAlive = enabled;
    this.persistAppSettings();
    if (enabled && !this.keepAliveOn) {
      this.toggleKeepAlive(true);
    }
  }

  private applySystemColorMode(mode: string): void {
    const context = this.getHostContext();
    if (context === undefined) {
      return;
    }
    try {
      const appCtx = context.getApplicationContext();
      if (mode === 'dark') {
        appCtx.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
      } else if (mode === 'light') {
        appCtx.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT);
      } else {
        appCtx.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
      }
    } catch (err) {
      const e = err as BusinessError;
      hilog.warn(DOMAIN, TAG, 'setColorMode failed: %{public}d %{public}s', e.code, e.message);
    }
  }

  private setAppColorMode(mode: string): void {
    const changed = this.appColorMode !== mode;
    this.appColorMode = mode;
    this.persistAppSettings();
    if (!changed) {
      return;
    }
    if (this.colorModeTimerId >= 0) {
      clearTimeout(this.colorModeTimerId);
    }
    // Let the row's pressed highlight & fade-out register before system Light/Dark reload resets animations.
    this.colorModeTimerId = setTimeout(() => {
      this.colorModeTimerId = -1;
      this.applySystemColorMode(mode);
    }, 120);
  }

  private setAppThemeColor(colorId: string): void {
    this.appThemeColor = colorId;
    this.persistAppSettings();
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
      this.liveMetricsHolder.metrics.intranetIp = foundIp.length > 0 ? foundIp : 'Unavailable';
    } catch (_err) {
      this.liveMetricsHolder.metrics.intranetIp = 'Unavailable';
    }
  }

  private startMetricTimers(): void {
    this.stopMetricTimers();
    this.connectedSinceMs = Date.now();
    this.liveMetricsHolder.metrics.uptimeText = '00:00:00';
    this.uptimeTimerId = setInterval(() => {
      const sec = Math.max(0, Math.floor((Date.now() - this.connectedSinceMs) / 1000));
      this.liveMetricsHolder.metrics.uptimeText = formatUptime(sec);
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
      const m: LiveMetrics = this.liveMetricsHolder.metrics;
      if (stats.rss !== undefined && stats.rss > 0) {
        m.memoryRss = formatBytes(stats.rss);
      }
      if (stats.connections !== undefined) {
        m.openConnections = stats.connections.open ?? 0;
        m.udpFlows = stats.connections.udpFlows ?? 0;
      }
    } catch (_err) {
      // Ignore transient poll errors
    }
  }

  private async probeServiceStatus(): Promise<void> {
    const m: LiveMetrics = this.liveMetricsHolder.metrics;
    if (!this.isConnected || m.probingService) {
      return;
    }
    m.probingService = true;
    m.exitIpText = 'Checking...';
    try {
      const proxyName = this.getPrimaryGroup()?.name ?? 'GLOBAL';
      const params = `{"proxy":${JSON.stringify(proxyName)},"urls":["https://api.ip.sb/ip","https://ipinfo.io/ip"],"timeout":6000}`;
      const resStr = await this.rpc.callRaw('probe.outboundIp', params, 9000);
      const res = JSON.parse(resStr) as OutboundIpResult;
      if (res.error !== undefined && res.error.length > 0) {
        m.exitIpText = 'Probe failed';
        m.exitDelayMs = 0;
        this.appendLog(`probe.outboundIp ERR: ${res.error}`);
      } else {
        const ip = (res.body ?? '').trim();
        m.exitIpText = ip.length > 0 ? ip : 'OK';
        m.exitDelayMs = res.delay ?? 0;
        this.appendLog(`Exit IP: ${m.exitIpText} (${m.exitDelayMs} ms)`);
      }
    } catch (err) {
      m.exitIpText = 'Probe failed';
      m.exitDelayMs = 0;
      this.appendLog(`probe.outboundIp ERR: ${(err as Error).message}`);
    } finally {
      m.probingService = false;
    }
  }

  private async tryReconnectExistingVpn(): Promise<void> {
    if (this.store === undefined) {
      return;
    }
    const info = this.store.readSessionInfo();
    if (info === undefined) {
      return;
    }
    const ok = await this.rpc.connectIpc(info.socketPath, info.token, () => {
      this.handleDisconnected();
    });
    if (ok) {
      this.isConnected = true;
      this.isVpnMode = true;
      this.statusText = 'VPN Connected';
      this.appendLog('Reconnected to running VPN extension via IPC');
      await this.onRpcConnected();
    }
  }

  private handleDisconnected(): void {
    this.stopMetricTimers();
    this.isConnected = false;
    this.isVpnMode = false;
    this.statusText = 'Disconnected';
    this.liveMetricsHolder.metrics.resetRuntime();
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
          const m: LiveMetrics = this.liveMetricsHolder.metrics;
          m.upSpeed = `${formatBytes(up)}/s`;
          m.downSpeed = `${formatBytes(down)}/s`;
          m.totalUp = formatBytes(sample.totalUp ?? 0);
          m.totalDown = formatBytes(sample.totalDown ?? 0);
          const nextHist = m.speedHistory.slice(1);
          nextHist.push(up + down);
          m.speedHistory = nextHist;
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
      const ok = await this.rpc.connectIpc(info.socketPath, info.token, () => {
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
    if (this.store === undefined || this.startingVpn || this.isConnected) {
      return;
    }
    this.startingVpn = true;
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
    } finally {
      this.startingVpn = false;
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
    const curMap = this.delayMap;
    const keys = Object.keys(curMap);
    for (let i = 0; i < keys.length; i++) {
      next[keys[i]] = curMap[keys[i]];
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
    const initial: Record<string, number> = {};
    const curMap = this.delayMap;
    const existingKeys = Object.keys(curMap);
    for (let i = 0; i < existingKeys.length; i++) {
      initial[existingKeys[i]] = curMap[existingKeys[i]];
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

  private updateProxiesStyle(cols: number, mode: string): void {
    this.proxyColumns = cols;
    this.proxyCardHeightMode = mode;
    this.proxiesStyleStore?.save({ columns: cols, cardHeightMode: mode });
  }

  private async importSubscriptionFromUrl(url: string, name: string): Promise<boolean> {
    if (this.store === undefined || url.trim().length === 0) {
      return false;
    }
    this.importingSub = true;
    try {
      const item = await this.store.importFromUrl(url.trim(), name.trim());
      this.profiles = this.store.loadProfiles();
      this.activeProfileId = item.id;
      this.persistAppSettings();
      this.appendLog(`Imported profile: ${item.name}`);
      if (this.isConnected) {
        await this.applyProfileLive(item);
      }
      return true;
    } catch (err) {
      this.appendLog(`Import ERR: ${(err as Error).message}`);
      return false;
    } finally {
      this.importingSub = false;
    }
  }

  private async scanQrCodeToImport(): Promise<void> {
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
      const url = extractUrlFromQrText(raw);
      if (url.length > 0) {
        await this.importSubscriptionFromUrl(url, '');
      } else if (raw.length > 0) {
        this.appendLog('QR code does not contain a valid subscription URL');
      }
    } catch (err) {
      const e = err as BusinessError;
      this.appendLog(`QR scan ERR: code=${e.code} msg=${e.message}`);
    }
  }

  private async pickFileToImport(): Promise<void> {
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
      this.persistAppSettings();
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

  private saveEditedProfile(id: string, name: string, url: string): void {
    if (this.store === undefined || id.length === 0) {
      return;
    }
    this.store.editProfile(id, name, url);
    this.profiles = this.store.loadProfiles();
    this.appendLog(`Saved profile: ${name}`);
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
      this.persistAppSettings();
      if (this.isConnected) {
        this.applyProfileLive(def);
      }
    } else {
      this.profiles = remaining;
      if (this.activeProfileId === item.id) {
        this.activeProfileId = remaining[0].id;
        this.persistAppSettings();
        if (this.isConnected) {
          this.applyProfileLive(remaining[0]);
        }
      }
    }
    this.appendLog(`Deleted profile: ${item.name}`);
  }

  private async applyProfileLive(item: ProfileItem): Promise<void> {
    this.activeProfileId = item.id;
    this.persistAppSettings();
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

  // Dashboard layout management
  private buildDashboardLayoutOptions(widgets: string[]): GridLayoutOptions {
    const irregular: number[] = [];
    for (let i = 0; i < widgets.length; i++) {
      if (getWidgetMeta(widgets[i])?.wide ?? false) {
        irregular.push(i);
      }
    }
    return {
      regularSize: [1, 1],
      irregularIndexes: irregular,
    };
  }

  private persistDashboardWidgets(next: string[]): void {
    this.dashboardWidgets = next;
    this.dashboardLayoutOptions = this.buildDashboardLayoutOptions(next);
    this.dashboardStore?.saveWidgets(next);
  }

  private removeDashboardWidget(id: string): void {
    const meta = getWidgetMeta(id);
    if (meta === undefined || !meta.removable) {
      return;
    }
    const next = this.dashboardWidgets.filter((item: string) => item !== id);
    this.getUIContext().animateTo({ curve: curves.springMotion(0.32, 0.88) }, () => {
      this.persistDashboardWidgets(next);
    });
  }

  private addDashboardWidget(id: string): void {
    if (this.dashboardWidgets.indexOf(id) >= 0) {
      return;
    }
    const next = this.dashboardWidgets.slice();
    next.push(id);
    this.persistDashboardWidgets(next);
  }

  private reorderDashboardWidgetInMemory(fromIndex: number, toIndex: number): void {
    if (fromIndex < 0 || fromIndex >= this.dashboardWidgets.length) {
      return;
    }
    const clampedTo = Math.max(0, Math.min(toIndex, this.dashboardWidgets.length - 1));
    if (fromIndex === clampedTo) {
      return;
    }
    const next = this.dashboardWidgets.slice();
    const moved = next.splice(fromIndex, 1)[0];
    next.splice(clampedTo, 0, moved);
    this.dashboardWidgets = next;
    this.dashboardLayoutOptions = this.buildDashboardLayoutOptions(next);
  }

  private saveDashboardWidgetsOrder(): void {
    this.dashboardStore?.saveWidgets(this.dashboardWidgets);
  }

  private resetDashboardWidgets(): void {
    this.persistDashboardWidgets(DEFAULT_DASHBOARD_WIDGET_IDS.slice());
  }

  private makeTabBarStyle(normalIcon: Resource, selectedIcon: Resource, title: string): BottomTabBarStyle {
    const accent = resolveAccentColor(this.appThemeColor);
    const symbol: TabBarSymbol = {
      normal: new SymbolGlyphModifier(normalIcon).fontColor([$r('sys.color.font_secondary')]).fontSize(22),
      selected: new SymbolGlyphModifier(selectedIcon).fontColor([accent]).fontSize(22),
    };
    return BottomTabBarStyle.of(symbol, title)
      .labelStyle({
        selectedColor: accent,
        unselectedColor: $r('sys.color.font_secondary'),
        font: { size: 10, weight: FontWeight.Medium },
      });
  }

  build() {
    WithTheme({ theme: buildAppCustomTheme(this.appThemeColor) }) {
      HdsTabs({ barPosition: BarPosition.End, index: this.currentTab }) {
        TabContent() {
          DashboardTabView({
            liveMetricsHolder: $liveMetricsHolder,
            dashboardWidgets: $dashboardWidgets,
            dashboardLayoutOptions: $dashboardLayoutOptions,
            editingDashboard: $editingDashboard,
            showAddWidgetSheet: $showAddWidgetSheet,
            isConnected: this.isConnected,
            isVpnMode: this.isVpnMode,
            statusText: this.statusText,
            proxyMode: this.proxyMode,
            activeProfileName: this.getActiveProfile()?.name ?? '',
            primaryGroupNow: this.getPrimaryGroup()?.now ?? '',
            appLanguage: this.appLanguage,
            appThemeColor: this.appThemeColor,
            onStartVpn: () => {
              this.startVpn();
            },
            onStopVpn: () => {
              this.stopVpn();
            },
            onSwitchMode: (mode: string) => {
              this.switchMode(mode);
            },
            onRefreshIntranetIp: () => {
              this.refreshIntranetIp();
            },
            onProbeServiceStatus: () => {
              this.probeServiceStatus();
            },
            onNavigateTab: (tabIndex: number) => {
              this.currentTab = tabIndex;
            },
            onRemoveWidget: (id: string) => {
              this.removeDashboardWidget(id);
            },
            onAddWidget: (id: string) => {
              this.addDashboardWidget(id);
            },
            onReorderWidgetInMemory: (fromIdx: number, toIdx: number) => {
              this.reorderDashboardWidgetInMemory(fromIdx, toIdx);
            },
            onSaveWidgetOrder: () => {
              this.saveDashboardWidgetsOrder();
            },
            onResetWidgets: () => {
              this.resetDashboardWidgets();
            },
          })
        }
        .tabBar(this.makeTabBarStyle(
          $r('sys.symbol.house'),
          $r('sys.symbol.house_fill'),
          tr(this.appLanguage, '仪表盘', 'Dashboard'),
        ))

        TabContent() {
          ProxiesTabView({
            groups: $groups,
            selectedGroupName: $selectedGroupName,
            nodeTypeMap: $nodeTypeMap,
            delayMap: $delayMap,
            proxySearchOpen: $proxySearchOpen,
            proxySearchQuery: $proxySearchQuery,
            isConnected: this.isConnected,
            batchTestingDelay: this.batchTestingDelay,
            proxyColumns: this.proxyColumns,
            proxyCardHeightMode: this.proxyCardHeightMode,
            appLanguage: this.appLanguage,
            appThemeColor: this.appThemeColor,
            onBatchTestDelay: () => {
              this.batchTestAllNodesDelay();
            },
            onTestNodeDelay: (nodeName: string) => {
              this.testNodeDelay(nodeName);
            },
            onSelectProxyNode: (groupName: string, nodeName: string) => {
              this.selectProxyNode(groupName, nodeName);
            },
            onUpdateProxiesStyle: (cols: number, mode: string) => {
              this.updateProxiesStyle(cols, mode);
            },
          })
        }
        .tabBar(this.makeTabBarStyle(
          $r('sys.symbol.paperplane'),
          $r('sys.symbol.paperplane_fill'),
          tr(this.appLanguage, '代理', 'Proxies'),
        ))

        TabContent() {
          ProfilesTabView({
            profiles: $profiles,
            activeProfileId: this.activeProfileId,
            importingSub: this.importingSub,
            updatingAllProfiles: this.updatingAllProfiles,
            appLanguage: this.appLanguage,
            appThemeColor: this.appThemeColor,
            onImportUrl: (url: string, name: string): Promise<boolean> => {
              return this.importSubscriptionFromUrl(url, name);
            },
            onScanQr: () => {
              this.scanQrCodeToImport();
            },
            onPickFile: () => {
              this.pickFileToImport();
            },
            onUpdateAllProfiles: () => {
              this.updateAllProfiles();
            },
            onUpdateSingleProfile: (item: ProfileItem) => {
              this.updateSingleProfile(item);
            },
            onSaveEditedProfile: (id: string, name: string, url: string) => {
              this.saveEditedProfile(id, name, url);
            },
            onDeleteProfile: (item: ProfileItem) => {
              this.deleteProfileItem(item);
            },
            onApplyProfileLive: (item: ProfileItem) => {
              this.applyProfileLive(item);
            },
          })
        }
        .tabBar(this.makeTabBarStyle(
          $r('sys.symbol.doc_plaintext'),
          $r('sys.symbol.doc_plaintext_fill'),
          tr(this.appLanguage, '配置', 'Profile'),
        ))

        TabContent() {
          SettingsTabView({
            settingsPathStack: this.settingsPathStack,
            activeSettingsRoute: $activeSettingsRoute,
            isSettingsSplit: $isSettingsSplit,
            logs: $logs,
            appLanguage: this.appLanguage,
            appColorMode: this.appColorMode,
            appThemeColor: this.appThemeColor,
            autoStartVpn: this.autoStartVpn,
            keepAliveOn: this.keepAliveOn,
            autoKeepAlive: this.autoKeepAlive,
            onSetLanguage: (lang: string) => {
              this.setAppLanguage(lang);
            },
            onSetColorMode: (mode: string) => {
              this.setAppColorMode(mode);
            },
            onSetThemeColor: (colorId: string) => {
              this.setAppThemeColor(colorId);
            },
            onSetAutoStartVpn: (enabled: boolean) => {
              this.setAutoStartVpn(enabled);
            },
            onToggleKeepAlive: (enabled: boolean) => {
              this.toggleKeepAlive(enabled);
            },
            onSetAutoKeepAlive: (enabled: boolean) => {
              this.setAutoKeepAlive(enabled);
            },
            onClearLogs: () => {
              this.logs = [];
            },
          })
        }
        .tabBar(this.makeTabBarStyle(
          $r('sys.symbol.gearshape'),
          $r('sys.symbol.gearshape_fill'),
          tr(this.appLanguage, '设置', 'Settings'),
        ))
      }
      .backgroundColor($r('sys.color.background_secondary'))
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
        if (index === 1 && this.isConnected && this.groups.length === 0) {
          this.refreshGroups();
        }
      })
      .width('100%')
      .height('100%')
    }
  }
}
