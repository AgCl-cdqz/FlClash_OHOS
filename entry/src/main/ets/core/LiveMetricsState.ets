/**
 * Observable live metrics container decoupled from root Index @State.
 * High-frequency 1s/3s updates (uptime, traffic speed, RSS, connections) mutate this
 * @Observed instance so only leaf @ObjectLink metric cards re-render.
 */
@Observed
export class LiveMetrics {
  upSpeed: string = '0 B/s';
  downSpeed: string = '0 B/s';
  totalUp: string = '0 B';
  totalDown: string = '0 B';
  speedHistory: number[] = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
  intranetIp: string = 'Detecting...';
  memoryRss: string = '--';
  openConnections: number = 0;
  udpFlows: number = 0;
  uptimeText: string = '00:00:00';
  exitIpText: string = 'Tap to check';
  exitDelayMs: number = 0;
  probingService: boolean = false;

  resetRuntime(): void {
    this.upSpeed = '0 B/s';
    this.downSpeed = '0 B/s';
    this.memoryRss = '--';
    this.openConnections = 0;
    this.udpFlows = 0;
    this.uptimeText = '00:00:00';
    this.exitIpText = 'Tap to check';
    this.exitDelayMs = 0;
    this.probingService = false;
    this.speedHistory = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
  }
}

/**
 * Single-level wrapper so @State/@Link holds the outer reference while nested
 * mutations on `metrics` only trigger leaf @ObjectLink components (ArkUI V1 nested-object rule).
 */
export class LiveMetricsHolder {
  metrics: LiveMetrics = new LiveMetrics();
}
