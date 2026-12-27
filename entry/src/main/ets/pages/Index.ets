import { common, Want } from '@kit.AbilityKit';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { vpnExtension } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import concord from 'libconcord_napi.so';
import { ConcordRpcClient } from '../core/ConcordRpcClient';
import {
  DelayTestResult,
  ProfileItem,
  ProxyGroupInfo,
  ProxyGroupsResult,
  TrafficSample,
  VpnSessionInfo,
} from '../core/ConcordTypes';
import { ProfileStore, generateHexToken32 } from '../core/ProfileStore';
import { BackgroundKeepAlive } from '../service/BackgroundKeepAlive';

const DOMAIN = 0xFF00;
const TAG = 'IndexPage';

function formatBytes(bytes: number): string {
  if (bytes < 1024) {
    return `${bytes} B`;
  }
  if (bytes < 1024 * 1024) {
    return `${(bytes / 1024).toFixed(1)} KB`;
  }
  if (bytes < 1024 * 1024 * 1024) {
    return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
  }
  return `${(bytes / (1024 * 1024 * 1024)).toFixed(2)} GB`;
}

@Entry
@Component
struct Index {
  @State currentTab: number = 0;
  @State statusText: string = 'Disconnected';
  @State isConnected: boolean = false;
  @State isVpnMode: boolean = false;
  @State keepAliveOn: boolean = false;
  @State proxyMode: string = 'rule';

  @State upSpeed: string = '0 B/s';
  @State downSpeed: string = '0 B/s';
  @State totalUp: string = '0 B';
  @State totalDown: string = '0 B';

  @State profiles: ProfileItem[] = [];
  @State activeProfileId: string = '';
  @State subUrlInput: string = '';
  @State subNameInput: string = '';
  @State importingSub: boolean = false;

  @State groups: ProxyGroupInfo[] = [];
  @State selectedGroupName: string = '';
  @State delayMap: Record<string, number> = {};

  @State logs: string[] = [];

  private store: ProfileStore | undefined = undefined;
  private rpc: ConcordRpcClient = new ConcordRpcClient();
  private keepAlive: BackgroundKeepAlive = new BackgroundKeepAlive();
  private vpnObserver: vpnExtension.VpnObserver | undefined = undefined;

  aboutToAppear(): void {
    const context = this.getHostContext();
    if (context !== undefined) {
      this.store = new ProfileStore(context.filesDir);
      const def = this.store.ensureDefaultProfile();
      this.profiles = this.store.loadProfiles();
      this.activeProfileId = this.profiles.length > 0 ? this.profiles[0].id : def.id;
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

    // Try reconnecting to an already running VPN extension session if present.
    this.tryReconnectExistingVpn();
  }

  aboutToDisappear(): void {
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

  private appendLog(line: string): void {
    hilog.info(DOMAIN, TAG, '%{public}s', line);
    const ts = new Date().toTimeString().slice(0, 8);
    this.logs = [`[${ts}] ${line}`, ...this.logs].slice(0, 80);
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
      this.statusText = 'VPN Connected (IPC)';
      this.appendLog('Reconnected to running VPN extension via IPC');
      this.onRpcConnected();
    }
  }

  private handleDisconnected(): void {
    this.isConnected = false;
    this.isVpnMode = false;
    this.statusText = 'Disconnected';
    this.upSpeed = '0 B/s';
    this.downSpeed = '0 B/s';
    this.appendLog('Core RPC disconnected');
  }

  private async onRpcConnected(): Promise<void> {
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
          this.upSpeed = `${formatBytes(sample.up ?? 0)}/s`;
          this.downSpeed = `${formatBytes(sample.down ?? 0)}/s`;
          this.totalUp = formatBytes(sample.totalUp ?? 0);
          this.totalDown = formatBytes(sample.totalDown ?? 0);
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
        this.statusText = 'VPN Connected (IPC)';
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
      this.statusText = 'Local Proxy Active (:7890)';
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
      for (let i = 0; i < data.groups.length; i++) {
        const g = data.groups[i];
        if (!g.hidden) {
          visible.push(g);
        }
      }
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

  private async testNodeDelay(nodeName: string): Promise<void> {
    if (!this.isConnected) {
      return;
    }
    try {
      const resStr = await this.rpc.callRaw(
        'delay.test',
        `{"proxy":${JSON.stringify(nodeName)},"url":"https://www.gstatic.com/generate_204","timeout":5000}`,
        8000,
      );
      const parsed = JSON.parse(resStr) as DelayTestResult;
      const delayVal = parsed.value ?? -2;
      const next: Record<string, number> = {};
      const keys = Object.keys(this.delayMap);
      for (let i = 0; i < keys.length; i++) {
        next[keys[i]] = this.delayMap[keys[i]];
      }
      next[nodeName] = delayVal;
      this.delayMap = next;
      const label = delayVal > 0 ? `${delayVal} ms` : (delayVal === -1 ? 'Timeout' : 'Failed');
      this.appendLog(`Delay ${nodeName}: ${label}`);
    } catch (err) {
      this.appendLog(`delay.test(${nodeName}) ERR: ${(err as Error).message}`);
    }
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
  DashboardTab() {
    Scroll() {
      Column({ space: 14 }) {
        Column({ space: 8 }) {
          Text('FlClash OHOS')
            .fontSize(24)
            .fontWeight(FontWeight.Bold)
          Text(this.statusText)
            .fontSize(15)
            .fontColor(this.isConnected ? '#0A8A3C' : '#0A59F7')
          Text(`Profile: ${this.getActiveProfile()?.name ?? 'None'}`)
            .fontSize(13)
            .fontColor('#666666')
        }
        .width('100%')
        .padding(16)
        .backgroundColor('#F4F6FA')
        .borderRadius(16)
        .alignItems(HorizontalAlign.Start)

        Row({ space: 10 }) {
          if (!this.isConnected) {
            Button('Start VPN')
              .layoutWeight(1)
              .onClick(() => {
                this.startVpn();
              })
            Button('Local Proxy')
              .layoutWeight(1)
              .backgroundColor('#4B5563')
              .onClick(() => {
                this.startLocalProxyMode();
              })
          } else {
            Button(this.isVpnMode ? 'Stop VPN' : 'Stop Local Core')
              .layoutWeight(1)
              .backgroundColor('#DC2626')
              .onClick(() => {
                this.stopVpn();
              })
          }
        }
        .width('100%')

        Row({ space: 12 }) {
          Column({ space: 4 }) {
            Text('Upload')
              .fontSize(12)
              .fontColor('#666666')
            Text(this.upSpeed)
              .fontSize(18)
              .fontWeight(FontWeight.Medium)
            Text(`Total: ${this.totalUp}`)
              .fontSize(11)
              .fontColor('#888888')
          }
          .layoutWeight(1)
          .padding(14)
          .backgroundColor('#F4F6FA')
          .borderRadius(14)
          .alignItems(HorizontalAlign.Start)

          Column({ space: 4 }) {
            Text('Download')
              .fontSize(12)
              .fontColor('#666666')
            Text(this.downSpeed)
              .fontSize(18)
              .fontWeight(FontWeight.Medium)
            Text(`Total: ${this.totalDown}`)
              .fontSize(11)
              .fontColor('#888888')
          }
          .layoutWeight(1)
          .padding(14)
          .backgroundColor('#F4F6FA')
          .borderRadius(14)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')

        Column({ space: 8 }) {
          Text('Outbound Mode')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
          Row({ space: 8 }) {
            ForEach(['rule', 'global', 'direct'], (mode: string) => {
              Button(mode.toUpperCase())
                .layoutWeight(1)
                .backgroundColor(this.proxyMode === mode ? '#0A59F7' : '#E5E7EB')
                .fontColor(this.proxyMode === mode ? '#FFFFFF' : '#1F2937')
                .onClick(() => {
                  this.switchMode(mode);
                })
            }, (mode: string) => `${mode}_${this.proxyMode === mode}`)
          }
          .width('100%')
        }
        .width('100%')
        .padding(14)
        .backgroundColor('#F4F6FA')
        .borderRadius(14)
        .alignItems(HorizontalAlign.Start)

        Row() {
          Column({ space: 2 }) {
            Text('Background Keep-Alive')
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
            Text('Continuous DATA_TRANSFER task (ClashBox style)')
              .fontSize(12)
              .fontColor('#666666')
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Toggle({ type: ToggleType.Switch, isOn: this.keepAliveOn })
            .onChange((isOn: boolean) => {
              this.toggleKeepAlive(isOn);
            })
        }
        .width('100%')
        .padding(14)
        .backgroundColor('#F4F6FA')
        .borderRadius(14)
      }
      .padding(16)
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  ProxiesTab() {
    Column({ space: 10 }) {
      Row() {
        Text('Proxy Groups')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .layoutWeight(1)
        Button('Refresh')
          .height(34)
          .onClick(() => {
            this.refreshGroups();
          })
      }
      .width('100%')

      if (this.groups.length === 0) {
        Text(this.isConnected ? 'No proxy groups in active profile' : 'Start VPN or Local Proxy first')
          .fontSize(14)
          .fontColor('#666666')
          .margin({ top: 32 })
      } else {
        Scroll() {
          Row({ space: 8 }) {
            ForEach(this.groups, (group: ProxyGroupInfo) => {
              Button(`${group.name}${group.now ? ' (' + group.now + ')' : ''}`)
                .height(36)
                .backgroundColor(this.selectedGroupName === group.name ? '#0A59F7' : '#E5E7EB')
                .fontColor(this.selectedGroupName === group.name ? '#FFFFFF' : '#1F2937')
                .onClick(() => {
                  this.selectedGroupName = group.name;
                })
            }, (group: ProxyGroupInfo) => `${group.name}_${group.now ?? ''}_${this.selectedGroupName === group.name}`)
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .width('100%')

        List({ space: 8 }) {
          ForEach(this.getSelectedGroup()?.all ?? [], (nodeName: string) => {
            ListItem() {
              Row() {
                Column({ space: 2 }) {
                  Text(nodeName)
                    .fontSize(15)
                    .fontWeight(this.getSelectedGroup()?.now === nodeName ? FontWeight.Bold : FontWeight.Normal)
                    .fontColor(this.getSelectedGroup()?.now === nodeName ? '#0A59F7' : '#111827')
                  if (this.delayMap[nodeName] !== undefined) {
                    Text(this.delayMap[nodeName] > 0
                      ? `${this.delayMap[nodeName]} ms`
                      : (this.delayMap[nodeName] === -1 ? 'Timeout' : 'Failed'))
                      .fontSize(12)
                      .fontColor(this.delayMap[nodeName] > 0
                        ? (this.delayMap[nodeName] < 200 ? '#0A8A3C' : '#D97706')
                        : '#DC2626')
                  }
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Button('Ping')
                  .height(30)
                  .fontSize(12)
                  .backgroundColor('#E5E7EB')
                  .fontColor('#111827')
                  .onClick(() => {
                    this.testNodeDelay(nodeName);
                  })
              }
              .width('100%')
              .padding(12)
              .backgroundColor(this.getSelectedGroup()?.now === nodeName ? '#EBF2FF' : '#F4F6FA')
              .borderRadius(12)
              .onClick(() => {
                const grp = this.getSelectedGroup();
                if (grp !== undefined) {
                  this.selectProxyNode(grp.name, nodeName);
                }
              })
            }
          }, (nodeName: string) => `${this.selectedGroupName}_${nodeName}_${this.getSelectedGroup()?.now === nodeName}_${this.delayMap[nodeName] ?? -1}`)
        }
        .layoutWeight(1)
        .width('100%')
      }
    }
    .padding(16)
    .width('100%')
    .height('100%')
  }

  @Builder
  ProfilesTab() {
    Column({ space: 12 }) {
      Column({ space: 8 }) {
        Text('Import Subscription URL')
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
        TextInput({ placeholder: 'Profile name (optional)', text: this.subNameInput })
          .onChange((val: string) => {
            this.subNameInput = val;
          })
        TextInput({ placeholder: 'https://example.com/clash.yaml', text: this.subUrlInput })
          .onChange((val: string) => {
            this.subUrlInput = val;
          })
        Button(this.importingSub ? 'Downloading...' : 'Import & Apply')
          .enabled(!this.importingSub)
          .width('100%')
          .onClick(() => {
            this.importSubscription();
          })
      }
      .width('100%')
      .padding(14)
      .backgroundColor('#F4F6FA')
      .borderRadius(14)
      .alignItems(HorizontalAlign.Start)

      List({ space: 8 }) {
        ForEach(this.profiles, (item: ProfileItem) => {
          ListItem() {
            Row() {
              Column({ space: 2 }) {
                Text(item.name)
                  .fontSize(15)
                  .fontWeight(this.activeProfileId === item.id ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(this.activeProfileId === item.id ? '#0A59F7' : '#111827')
                Text(item.url.length > 0 ? item.url : item.filePath)
                  .fontSize(11)
                  .fontColor('#666666')
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              if (this.activeProfileId === item.id) {
                Text('ACTIVE')
                  .fontSize(11)
                  .fontColor('#0A8A3C')
                  .fontWeight(FontWeight.Bold)
              }
            }
            .width('100%')
            .padding(12)
            .backgroundColor(this.activeProfileId === item.id ? '#EBF2FF' : '#F4F6FA')
            .borderRadius(12)
            .onClick(() => {
              this.applyProfileLive(item);
            })
          }
        }, (item: ProfileItem) => `${item.id}_${item.updatedAt}_${this.activeProfileId === item.id}`)
      }
      .layoutWeight(1)
      .width('100%')
    }
    .padding(16)
    .width('100%')
    .height('100%')
  }

  @Builder
  LogsTab() {
    Column({ space: 8 }) {
      Row() {
        Text('Runtime Logs')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .layoutWeight(1)
        Button('Clear')
          .height(32)
          .onClick(() => {
            this.logs = [];
          })
      }
      .width('100%')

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
      .padding(10)
      .backgroundColor('#F4F6FA')
      .borderRadius(12)
    }
    .padding(16)
    .width('100%')
    .height('100%')
  }

  build() {
    Tabs({ barPosition: BarPosition.End, index: this.currentTab }) {
      TabContent() {
        this.DashboardTab()
      }
      .tabBar('Dashboard')

      TabContent() {
        this.ProxiesTab()
      }
      .tabBar('Proxies')

      TabContent() {
        this.ProfilesTab()
      }
      .tabBar('Profiles')

      TabContent() {
        this.LogsTab()
      }
      .tabBar('Logs')
    }
    .onChange((index: number) => {
      this.currentTab = index;
    })
    .width('100%')
    .height('100%')
  }
}
