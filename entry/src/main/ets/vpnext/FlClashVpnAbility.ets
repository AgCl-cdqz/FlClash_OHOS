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

  onCreate(want: Want): void {
    hilog.info(DOMAIN, TAG, 'FlClashVpnAbility onCreate');
    this.startTunnel(want).catch((err: Error) => {
      hilog.error(DOMAIN, TAG, 'startTunnel failed: %{public}s', err.message);
    });
  }

  private async collectSystemDns(): Promise<string[]> {
    try {
      const netHandle = await connection.getDefaultNet();
      if (netHandle.netId === 0) {
        return ['223.5.5.5', '119.29.29.29'];
      }
      const props = await connection.getConnectionProperties(netHandle);
      const servers: string[] = [];
      if (props.dnses !== undefined) {
        for (let i = 0; i < props.dnses.length; i++) {
          const addr = props.dnses[i].address;
          if (addr !== undefined && addr.length > 0 && addr.indexOf(':') < 0) {
            servers.push(addr);
          }
        }
      }
      return servers.length > 0 ? servers : ['223.5.5.5', '119.29.29.29'];
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'collectSystemDns failed: %{public}s', JSON.stringify(err));
      return ['223.5.5.5', '119.29.29.29'];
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
    hilog.info(DOMAIN, TAG, 'System DNS: %{public}s', JSON.stringify(systemDns));

    // 2. Start Concord Rust core in this extension process.
    const rc = concord.startCore();
    if (rc !== 0) {
      throw new Error(`concord.startCore() failed with code ${rc}`);
    }

    // 3. Protect extension process sockets from routing back into VPN.
    this.vpnConnection = vpnExtension.createVpnConnection(this.context);
    if (deviceInfo.sdkApiVersion >= 22) {
      await this.vpnConnection.protectProcessNet();
    }
    const hostRc = concord.setPlatformHostProcessProtected();
    if (hostRc !== 0) {
      throw new Error(`concord.setPlatformHostProcessProtected() failed with code ${hostRc}`);
    }

    // 4. Start Unix domain socket JSON-RPC server for EntryAbility UI.
    const listenRc = concord.listen(socketPath, token);
    hilog.info(DOMAIN, TAG, 'concord.listen(%{public}s) => %{public}d', socketPath, listenRc);

    // 5. Open local in-process RPC session to bootstrap Core + Config + TUN + Engine.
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
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, 'FlClashVpnAbility onDestroy');
    if (this.rpc !== undefined) {
      this.rpc.callRaw('tun.stop', '{}', 2000).catch(() => {});
      this.rpc.callRaw('engine.stop', '{}', 2000).catch(() => {});
      this.rpc.close();
      this.rpc = undefined;
    }
    concord.listenStop();
    concord.clearPlatformHost();
    this.vpnConnection?.destroy().catch((err: Error) => {
      hilog.error(DOMAIN, TAG, 'vpnConnection.destroy failed: %{public}s', err.message);
    });
    this.vpnConnection = undefined;
  }
}
