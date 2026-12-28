import { VpnExtensionAbility, connection, vpnExtension } from '@kit.NetworkKit';
import { Want } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import concord from 'libconcord_napi.so';
import { ConcordRpcClient } from '../core/ConcordRpcClient';
import { ProfileStore, generateHexToken32 } from '../core/ProfileStore';

const DOMAIN = 0xFF00;
const TAG = 'FlClashVpnAbility';

export default class FlClashVpnAbility extends VpnExtensionAbility {
  private vpnConnection: vpnExtension.VpnConnection | undefined = undefined;
  private rpc: ConcordRpcClient | undefined = undefined;
  private netConn: connection.NetConnection | undefined = undefined;
  private lastDnsKey: string = '';
  private destroyed: boolean = false;

  onCreate(want: Want): void {
    this.destroyed = false;
    hilog.info(DOMAIN, TAG, 'FlClashVpnAbility onCreate');
    this.startTunnel(want).catch((err: Error) => {
      hilog.error(DOMAIN, TAG, 'startTunnel failed: %{public}s', err.message);
    });
  }

  private async collectSystemDns(): Promise<string[]> {
    try {
      const nets = await connection.getAllNets();
      const servers: string[] = [];
      for (let i = 0; i < nets.length; i++) {
        const net = nets[i];
        if (net.netId === 0) {
          continue;
        }
        try {
          const props = await connection.getConnectionProperties(net);
          if (props.interfaceName !== undefined && props.interfaceName.indexOf('vpn') >= 0) {
            continue;
          }
          if (props.dnses !== undefined) {
            for (let j = 0; j < props.dnses.length; j++) {
              const addr = props.dnses[j].address;
              if (addr !== undefined && addr.length > 0 && addr.indexOf(':') < 0 &&
                addr !== '172.19.0.2' && servers.indexOf(addr) < 0) {
                servers.push(addr);
              }
            }
          }
        } catch (_e) {
          // Skip unavailable net handle
        }
      }
      return servers.length > 0 ? servers : ['223.5.5.5', '119.29.29.29'];
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'collectSystemDns failed: %{public}s', JSON.stringify(err));
      return ['223.5.5.5', '119.29.29.29'];
    }
  }

  private startNetworkMonitor(): void {
    if (this.netConn !== undefined || this.destroyed) {
      return;
    }
    try {
      const nc = connection.createNetConnection();
      const handleNetChange = (): void => {
        if (this.destroyed || this.rpc === undefined) {
          return;
        }
        this.collectSystemDns().then((servers: string[]) => {
          if (this.destroyed || this.rpc === undefined) {
            return;
          }
          const key = servers.join(',');
          if (key === this.lastDnsKey) {
            return;
          }
          this.lastDnsKey = key;
          hilog.info(DOMAIN, TAG, 'Physical network changed, updating DNS: %{public}s', key);
          this.rpc.callRaw(
            'network.update',
            `{"dnsServers":${JSON.stringify(servers)},"interfaceChanged":true}`,
            5000,
          ).catch((err: Error) => {
            hilog.warn(DOMAIN, TAG, 'network.update failed: %{public}s', err.message);
          });
        }).catch(() => {});
      };

      nc.on('netAvailable', () => {
        handleNetChange();
      });
      nc.on('netConnectionPropertiesChange', (info: connection.NetConnectionPropertyInfo) => {
        const iface = info.connectionProperties?.interfaceName ?? '';
        if (iface.indexOf('vpn') < 0) {
          handleNetChange();
        }
      });
      nc.register((err) => {
        if (err) {
          hilog.warn(DOMAIN, TAG, 'NetConnection register failed: %{public}s', JSON.stringify(err));
        }
      });
      this.netConn = nc;
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'startNetworkMonitor failed: %{public}s', JSON.stringify(err));
    }
  }

  private async startTunnel(want: Want): Promise<void> {
    const store = new ProfileStore(this.context.filesDir);
    const savedSession = store.readSessionInfo();
    const defaultProfile = store.ensureDefaultProfile();

    const socketPath = (want.parameters?.['socketPath'] as string | undefined) ??
      savedSession?.socketPath ?? store.getDefaultSocketPath();
    const token = (want.parameters?.['token'] as string | undefined) ??
      savedSession?.token ?? generateHexToken32();
    const profilePath = (want.parameters?.['profilePath'] as string | undefined) ??
      savedSession?.profilePath ?? defaultProfile.filePath;
    const homeDir = savedSession?.homeDir ?? store.getConcordHomeDir();

    // Persist active session parameters so EntryAbility can always reconnect.
    store.writeSessionInfo({
      socketPath: socketPath,
      token: token,
      profilePath: profilePath,
      homeDir: homeDir,
    });

    // 1. Collect physical network DNS BEFORE creating TUN interface.
    const systemDns = await this.collectSystemDns();
    this.lastDnsKey = systemDns.join(',');
    hilog.info(DOMAIN, TAG, 'System DNS: %{public}s', JSON.stringify(systemDns));

    if (deviceInfo.sdkApiVersion < 22) {
      throw new Error(`protectProcessNet requires API 22+ (current API ${deviceInfo.sdkApiVersion})`);
    }

    // 2. Start Concord Rust core in this extension process.
    const rc = concord.startCore();
    if (rc !== 0) {
      throw new Error(`concord.startCore() failed with code ${rc}`);
    }

    // 3. Protect extension process sockets from routing back into VPN.
    this.vpnConnection = vpnExtension.createVpnConnection(this.context);
    await this.vpnConnection.protectProcessNet();
    const hostRc = concord.setPlatformHostProcessProtected();
    if (hostRc !== 0) {
      throw new Error(`concord.setPlatformHostProcessProtected() failed with code ${hostRc}`);
    }

    // 4. Open local in-process RPC session to bootstrap Core + Config + TUN + Engine.
    const rpc = new ConcordRpcClient();
    if (!rpc.attachLocal()) {
      throw new Error('Failed to open local concord session');
    }
    this.rpc = rpc;

    await rpc.callRaw('core.hello', '{"protocol":{"min":1,"max":1},"client":{"name":"flclash-ohos-vpn","version":"0.1.0"}}');
    await rpc.callRaw('core.init', `{"home":${JSON.stringify(homeDir)}}`);
    await rpc.callRaw('network.update', `{"dnsServers":${JSON.stringify(systemDns)},"interfaceChanged":true}`);

    const applyParams = `{"source":{"whole":{"path":${JSON.stringify(profilePath)},"selection":{}}}}`;
    const applyRes = await rpc.callRaw('config.apply', applyParams, 30000);
    hilog.info(DOMAIN, TAG, 'config.apply => %{public}s', applyRes);

    // 6. Create TUN vNIC and hand fd to Concord.
    const vpnConfig: vpnExtension.VpnConfig = {
      addresses: [
        {
          address: {
            address: '172.19.0.1',
            family: 1,
          },
          prefixLength: 30,
        },
      ],
      routes: [
        {
          interface: '',
          destination: {
            address: {
              address: '0.0.0.0',
              family: 1,
            },
            prefixLength: 0,
          },
          gateway: {
            address: '172.19.0.2',
            family: 1,
          },
          hasGateway: true,
          isDefaultRoute: true,
        },
      ],
      dnsAddresses: ['172.19.0.2'],
      mtu: 1500,
      isIPv4Accepted: true,
      isIPv6Accepted: false,
      isBlocking: false,
    };

    let tunFd = -1;
    try {
      tunFd = await this.vpnConnection.create(vpnConfig);
    } catch (err) {
      throw new Error(`vpnConnection.create failed: ${JSON.stringify(err)}`);
    }
    hilog.info(DOMAIN, TAG, 'VPN created with tunFd=%{public}d', tunFd);

    const tunHandleStr = concord.adoptFd(tunFd);
    const tunHandle = Number(tunHandleStr);
    if (tunHandle <= 0) {
      throw new Error(`concord.adoptFd failed: ${tunHandleStr}`);
    }
    hilog.info(DOMAIN, TAG, 'concord.adoptFd => handle=%{public}s', tunHandleStr);

    const tunStartParams = `{"source":{"kind":"inherited","handle":${tunHandle}},"mtu":1500,"address":["172.19.0.1/30"],"dns":["172.19.0.2"]}`;
    await rpc.callRaw('tun.start', tunStartParams);
    hilog.info(DOMAIN, TAG, 'tun.start OK');

    await rpc.callRaw('engine.start', '{}');
    hilog.info(DOMAIN, TAG, 'engine.start OK — full proxy tunnel active');
    if (this.destroyed) {
      this.teardown().catch(() => {});
      return;
    }

    // 6. Expose Unix domain socket JSON-RPC server ONLY after config.apply + TUN + engine are ready,
    // so UI clients never dial IPC and query proxy.groups before config.apply completes.
    const listenRc = concord.listen(socketPath, token);
    hilog.info(DOMAIN, TAG, 'concord.listen(%{public}s) => %{public}d', socketPath, listenRc);
    this.startNetworkMonitor();
  }

  private async teardown(): Promise<void> {
    if (this.netConn !== undefined) {
      const nc = this.netConn;
      this.netConn = undefined;
      nc.unregister(() => {});
    }
    const activeRpc = this.rpc;
    this.rpc = undefined;
    if (activeRpc !== undefined) {
      try {
        await Promise.all([
          activeRpc.callRaw('tun.stop', '{}', 1500).catch(() => ''),
          activeRpc.callRaw('engine.stop', '{}', 1500).catch(() => ''),
        ]);
      } finally {
        activeRpc.close();
      }
    }
    concord.listenStop();
    concord.clearPlatformHost();
    const conn = this.vpnConnection;
    this.vpnConnection = undefined;
    if (conn !== undefined) {
      await conn.destroy().catch((err: Error) => {
        hilog.error(DOMAIN, TAG, 'vpnConnection.destroy failed: %{public}s', err.message);
      });
    }
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, 'FlClashVpnAbility onDestroy');
    this.destroyed = true;
    this.teardown().catch((err: Error) => {
      hilog.error(DOMAIN, TAG, 'teardown failed: %{public}s', err.message);
    });
  }
}
