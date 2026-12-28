export interface ProxyNodeInfo {
  name: string;
  type: string;
  provider?: string;
}

export interface ProxyGroupInfo {
  name: string;
  type: string;
  now?: string;
  all?: string[];
  hidden?: boolean;
}

export interface ProxyGroupsResult {
  order: string[];
  groups: ProxyGroupInfo[];
  nodes: ProxyNodeInfo[];
}

export interface TrafficSample {
  up: number;
  down: number;
  totalUp: number;
  totalDown: number;
}

export interface CoreConnectionStats {
  open?: number;
  udpFlows?: number;
  natSlots?: number;
}

export interface CoreStatsResult {
  rss?: number;
  connections?: CoreConnectionStats;
}

export interface DelayTestResult {
  name: string;
  url: string;
  value: number;
}

export interface ProfileItem {
  id: string;
  name: string;
  url: string;
  filePath: string;
  updatedAt: number;
  upload?: number;
  download?: number;
  total?: number;
  expire?: number;
}

export interface VpnSessionInfo {
  socketPath: string;
  token: string;
  profilePath: string;
  homeDir: string;
}

export interface RpcErrorObj {
  code?: number;
  message?: string;
}

export interface RpcEnvelope {
  jsonrpc?: string;
  id?: number;
  method?: string;
  result?: object;
  error?: RpcErrorObj;
  params?: object;
}

export interface OutboundIpResult {
  url?: string;
  body?: string;
  delay?: number;
  error?: string;
}

export interface WatchEventParams {
  sub?: number;
  data?: object[];
  resync?: boolean;
  dropped?: number;
}
