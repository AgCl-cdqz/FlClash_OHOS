import { curves } from '@kit.ArkUI';
import {
  ALL_DASHBOARD_WIDGETS,
  DashboardWidgetMeta,
  getWidgetMeta,
} from '../core/DashboardConfig';
import {
  CARD_CLICK_EFFECT,
  formatExitIp,
  formatIntranetIp,
  formatProxyModeLabel,
  formatStatusText,
  ICON_BTN_CLICK_EFFECT,
  PRESS_BG_COLOR,
  PRESS_TRANSITION_ANIM,
  resolveAccentColor,
  resolveAccentTint,
  tr,
} from '../core/Formatters';
import { LiveMetrics, LiveMetricsHolder } from '../core/LiveMetricsState';

@Component
struct StatusSubtitleView {
  @ObjectLink metrics: LiveMetrics;
  @Prop isConnected: boolean = false;
  @Prop connectedPrefix: string = '';
  @Prop disconnectedText: string = '';

  build() {
    Text(this.isConnected
      ? `${this.connectedPrefix}  ·  ${this.metrics.uptimeText}`
      : this.disconnectedText)
      .fontSize(13)
      .fontColor($r('sys.color.font_secondary'))
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
  }
}

@Component
struct NetworkSpeedBodyView {
  @ObjectLink metrics: LiveMetrics;
  @Prop appLanguage: string = 'zh';
  @Prop appThemeColor: string = 'system';

  private getMaxSpeedSample(): number {
    const list = this.metrics.speedHistory;
    let maxVal = 1024;
    for (let i = 0; i < list.length; i++) {
      if (list[i] > maxVal) {
        maxVal = list[i];
      }
    }
    return maxVal;
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 16 }) {
        Column({ space: 2 }) {
          Text(tr(this.appLanguage, '↑ 上传', '↑ Upload'))
            .fontSize(12)
            .fontColor($r('sys.color.font_secondary'))
          Text(this.metrics.upSpeed)
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('sys.color.font_primary'))
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Column({ space: 2 }) {
          Text(tr(this.appLanguage, '↓ 下载', '↓ Download'))
            .fontSize(12)
            .fontColor($r('sys.color.font_secondary'))
          Text(this.metrics.downSpeed)
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(resolveAccentColor(this.appThemeColor))
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')

      Row({ space: 3 }) {
        ForEach(this.metrics.speedHistory, (val: number, idx: number) => {
          Column()
            .layoutWeight(1)
            .height(Math.max(4, Math.min(36, Math.round((val / this.getMaxSpeedSample()) * 36))))
            .backgroundColor(val > 0 ? resolveAccentColor(this.appThemeColor) : $r('sys.color.comp_background_tertiary'))
            .borderRadius(3)
        }, (val: number, idx: number) => `${idx}_${val}`)
      }
      .width('100%')
      .height(40)
      .alignItems(VerticalAlign.Bottom)
    }
    .width('100%')
  }
}

@Component
struct TrafficUsageBodyView {
  @ObjectLink metrics: LiveMetrics;
  @Prop appLanguage: string = 'zh';

  build() {
    Row({ space: 12 }) {
      Column({ space: 2 }) {
        Text(tr(this.appLanguage, '总上传', 'Total Up'))
          .fontSize(11)
          .fontColor($r('sys.color.font_secondary'))
        Text(this.metrics.totalUp)
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('sys.color.font_primary'))
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Column({ space: 2 }) {
        Text(tr(this.appLanguage, '总下载', 'Total Down'))
          .fontSize(11)
          .fontColor($r('sys.color.font_secondary'))
        Text(this.metrics.totalDown)
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('sys.color.font_primary'))
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
  }
}

@Component
struct IntranetIpBodyView {
  @ObjectLink metrics: LiveMetrics;
  @Prop appLanguage: string = 'zh';

  build() {
    Text(formatIntranetIp(this.metrics.intranetIp, this.appLanguage))
      .fontSize(17)
      .fontWeight(FontWeight.Bold)
      .fontFamily('monospace')
      .fontColor($r('sys.color.font_primary'))
  }
}

@Component
struct MemoryInfoBodyView {
  @ObjectLink metrics: LiveMetrics;

  build() {
    Text(this.metrics.memoryRss)
      .fontSize(17)
      .fontWeight(FontWeight.Bold)
      .fontColor($r('sys.color.font_primary'))
  }
}

@Component
struct ConnectionStatsBodyView {
  @ObjectLink metrics: LiveMetrics;

  build() {
    Text(`${this.metrics.openConnections} TCP · ${this.metrics.udpFlows} UDP`)
      .fontSize(15)
      .fontWeight(FontWeight.Bold)
      .fontColor($r('sys.color.font_primary'))
  }
}

@Component
struct ServiceStatusBodyView {
  @ObjectLink metrics: LiveMetrics;
  @Prop appLanguage: string = 'zh';

  build() {
    Column({ space: 4 }) {
      Text(formatExitIp(this.metrics.exitIpText, this.appLanguage))
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontFamily('monospace')
        .fontColor(this.metrics.exitDelayMs > 0 ? '#0A8A3C' : $r('sys.color.font_primary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      if (this.metrics.exitDelayMs > 0) {
        Text(`${this.metrics.exitDelayMs} ms`)
          .fontSize(11)
          .fontColor($r('sys.color.font_secondary'))
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }
}

@Component
export struct DashboardTabView {
  @Link liveMetricsHolder: LiveMetricsHolder;
  @Link dashboardWidgets: string[];
  @Link dashboardLayoutOptions: GridLayoutOptions;
  @Link editingDashboard: boolean;
  @Link showAddWidgetSheet: boolean;
  @Prop isConnected: boolean = false;
  @Prop isVpnMode: boolean = false;
  @Prop statusText: string = 'Disconnected';
  @Prop proxyMode: string = 'rule';
  @Prop activeProfileName: string = '';
  @Prop primaryGroupNow: string = '';
  @Prop appLanguage: string = 'zh';
  @Prop appThemeColor: string = 'system';

  onStartVpn: () => void = () => {};
  onStopVpn: () => void = () => {};
  onSwitchMode: (mode: string) => void = () => {};
  onRefreshIntranetIp: () => void = () => {};
  onProbeServiceStatus: () => void = () => {};
  onNavigateTab: (tabIndex: number) => void = () => {};
  onRemoveWidget: (id: string) => void = () => {};
  onAddWidget: (id: string) => void = () => {};
  onReorderWidgetInMemory: (fromIndex: number, toIndex: number) => void = () => {};
  onSaveWidgetOrder: () => void = () => {};
  onResetWidgets: () => void = () => {};

  @State draggedWidgetId: string = '';
  @State draggedCardWidth: number = 320;

  private dashboardScroller: Scroller = new Scroller();
  private widgetWidths: Record<string, number> = {};
  private lastDragSwapMs: number = 0;

  private t(zh: string, en: string): string {
    return tr(this.appLanguage, zh, en);
  }

  private accentColor(): ResourceColor {
    return resolveAccentColor(this.appThemeColor);
  }

  private accentTint(): ResourceColor {
    return resolveAccentTint(this.appThemeColor);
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

  @Builder
  CardEditControls(widgetId: string) {
    if (this.editingDashboard && (getWidgetMeta(widgetId)?.removable ?? true)) {
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.xmark'))
          .fontSize(12)
          .fontColor(['#DC2626'])
      }
      .width(24)
      .height(24)
      .backgroundColor('#1FDC2626')
      .clickEffect(ICON_BTN_CLICK_EFFECT)
      .onClick(() => {
        this.onRemoveWidget(widgetId);
      })
    } else {
      // Reserve exact 24vp height in normal mode so toggling edit mode never changes card height.
      Column()
        .width(0)
        .height(24)
    }
  }

  @Builder
  DashboardDragPreview() {
    Column() {
      this.RenderDashboardWidget(this.draggedWidgetId)
    }
    .width(this.draggedCardWidth)
    .backgroundColor(Color.Transparent)
    .borderRadius(16)
    .clip(true)
  }

  @Builder
  StatusWidgetCard() {
    Row({ space: 12 }) {
      Column({ space: 4 }) {
        Row({ space: 8 }) {
          Column()
            .width(10)
            .height(10)
            .borderRadius(5)
            .backgroundColor(this.isConnected ? '#0A8A3C' : $r('sys.color.font_secondary'))
          Text(formatStatusText(this.statusText, this.appLanguage))
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.isConnected ? '#0A8A3C' : $r('sys.color.font_primary'))
        }
        StatusSubtitleView({
          metrics: this.liveMetricsHolder.metrics,
          isConnected: this.isConnected,
          connectedPrefix: this.primaryGroupNow.length > 0
            ? this.primaryGroupNow
            : formatProxyModeLabel(this.proxyMode, this.appLanguage),
          disconnectedText: `${this.t('配置', 'Profile')}: ${this.activeProfileName.length > 0
            ? this.activeProfileName : this.t('无', 'None')}`,
        })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Button(this.isConnected ? this.t('停止 VPN', 'Stop VPN') : this.t('启动 VPN', 'Start VPN'))
        .height(36)
        .padding({ left: 18, right: 18 })
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .backgroundColor(this.isConnected ? '#DC2626' : this.accentColor())
        .fontColor('#FFFFFF')
        .onClick(() => {
          if (this.editingDashboard) {
            return;
          }
          if (this.isConnected) {
            this.onStopVpn();
          } else {
            this.onStartVpn();
          }
        })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding(16)
    .backgroundColor($r('sys.color.comp_background_primary'))
    .borderRadius(16)
    .border({
      width: 1,
      color: this.editingDashboard ? $r('sys.color.comp_divider') : Color.Transparent,
      style: BorderStyle.Dashed,
    })
  }

  @Builder
  NetworkSpeedWidgetCard() {
    Column({ space: 10 }) {
      Row() {
        Text(this.t('网络速度', 'Network Speed'))
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('sys.color.font_secondary'))
          .layoutWeight(1)
        this.CardEditControls('networkSpeed')
      }
      .width('100%')

      NetworkSpeedBodyView({
        metrics: this.liveMetricsHolder.metrics,
        appLanguage: this.appLanguage,
        appThemeColor: this.appThemeColor,
      })
    }
    .width('100%')
    .padding(16)
    .backgroundColor($r('sys.color.comp_background_primary'))
    .borderRadius(16)
    .border({
      width: 1,
      color: this.editingDashboard ? $r('sys.color.comp_divider') : Color.Transparent,
      style: BorderStyle.Dashed,
    })
  }

  @Builder
  OutboundModeWidgetCard() {
    Column({ space: 10 }) {
      Row() {
        Text(this.t('出站模式', 'Outbound Mode'))
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('sys.color.font_secondary'))
          .layoutWeight(1)
        this.CardEditControls('outboundMode')
      }
      .width('100%')

      Row({ space: 6 }) {
        ForEach(['rule', 'global', 'direct'], (mode: string) => {
          Button(formatProxyModeLabel(mode, this.appLanguage))
            .layoutWeight(1)
            .height(34)
            .fontSize(12)
            .backgroundColor(this.proxyMode === mode ? this.accentColor() : $r('sys.color.comp_background_tertiary'))
            .fontColor(this.proxyMode === mode ? '#FFFFFF' : $r('sys.color.font_primary'))
            .onClick(() => {
              if (!this.editingDashboard) {
                this.onSwitchMode(mode);
              }
            })
        }, (mode: string) => `${mode}_${this.proxyMode === mode}_${this.appLanguage}_${this.appThemeColor}`)
      }
      .width('100%')
    }
    .width('100%')
    .padding(14)
    .backgroundColor($r('sys.color.comp_background_primary'))
    .borderRadius(16)
    .border({
      width: 1,
      color: this.editingDashboard ? $r('sys.color.comp_divider') : Color.Transparent,
      style: BorderStyle.Dashed,
    })
  }

  @Builder
  TrafficUsageWidgetCard() {
    Column({ space: 8 }) {
      Row() {
        Text(this.t('流量统计', 'Traffic Usage'))
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('sys.color.font_secondary'))
          .layoutWeight(1)
        this.CardEditControls('trafficUsage')
      }
      .width('100%')

      TrafficUsageBodyView({
        metrics: this.liveMetricsHolder.metrics,
        appLanguage: this.appLanguage,
      })
    }
    .width('100%')
    .padding(14)
    .backgroundColor($r('sys.color.comp_background_primary'))
    .borderRadius(16)
    .border({
      width: 1,
      color: this.editingDashboard ? $r('sys.color.comp_divider') : Color.Transparent,
      style: BorderStyle.Dashed,
    })
  }

  @Builder
  IntranetIpWidgetCard() {
    Column({ space: 8 }) {
      Row() {
        Text(this.t('内网 IP', 'Intranet IP'))
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('sys.color.font_secondary'))
          .layoutWeight(1)
        this.CardEditControls('intranetIp')
      }
      .width('100%')

      IntranetIpBodyView({
        metrics: this.liveMetricsHolder.metrics,
        appLanguage: this.appLanguage,
      })
    }
    .width('100%')
    .padding(14)
    .borderRadius(16)
    .alignItems(HorizontalAlign.Start)
    .border({
      width: 1,
      color: this.editingDashboard ? $r('sys.color.comp_divider') : Color.Transparent,
      style: BorderStyle.Dashed,
    })
    .stateStyles({
      normal: { .backgroundColor($r('sys.color.comp_background_primary')) },
      pressed: {
        .backgroundColor(this.editingDashboard
          ? $r('sys.color.comp_background_primary') : PRESS_BG_COLOR)
      },
    })
    .animation(PRESS_TRANSITION_ANIM)
    .clickEffect(this.editingDashboard ? null : CARD_CLICK_EFFECT)
    .onClick(() => {
      if (!this.editingDashboard) {
        this.onRefreshIntranetIp();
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
          .fontColor($r('sys.color.font_secondary'))
          .layoutWeight(1)
        this.CardEditControls('memoryInfo')
      }
      .width('100%')

      MemoryInfoBodyView({
        metrics: this.liveMetricsHolder.metrics,
      })
    }
    .width('100%')
    .padding(14)
    .backgroundColor($r('sys.color.comp_background_primary'))
    .borderRadius(16)
    .alignItems(HorizontalAlign.Start)
    .border({
      width: 1,
      color: this.editingDashboard ? $r('sys.color.comp_divider') : Color.Transparent,
      style: BorderStyle.Dashed,
    })
  }

  @Builder
  ProfilesWidgetCard() {
    Column({ space: 8 }) {
      Row() {
        Text(this.t('配置', 'Profile'))
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('sys.color.font_secondary'))
          .layoutWeight(1)
        this.CardEditControls('profiles')
      }
      .width('100%')

      Text(this.activeProfileName.length > 0 ? this.activeProfileName : this.t('无', 'None'))
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('sys.color.font_primary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .padding(14)
    .borderRadius(16)
    .alignItems(HorizontalAlign.Start)
    .border({
      width: 1,
      color: this.editingDashboard ? $r('sys.color.comp_divider') : Color.Transparent,
      style: BorderStyle.Dashed,
    })
    .stateStyles({
      normal: { .backgroundColor($r('sys.color.comp_background_primary')) },
      pressed: {
        .backgroundColor(this.editingDashboard
          ? $r('sys.color.comp_background_primary') : PRESS_BG_COLOR)
      },
    })
    .animation(PRESS_TRANSITION_ANIM)
    .clickEffect(this.editingDashboard ? null : CARD_CLICK_EFFECT)
    .onClick(() => {
      if (!this.editingDashboard) {
        this.onNavigateTab(2);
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
          .fontColor($r('sys.color.font_secondary'))
          .layoutWeight(1)
        this.CardEditControls('proxyGroups')
      }
      .width('100%')

      Text(this.primaryGroupNow.length > 0
        ? this.primaryGroupNow
        : (this.isConnected ? this.t('自动', 'Auto') : '--'))
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.accentColor())
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .padding(14)
    .borderRadius(16)
    .alignItems(HorizontalAlign.Start)
    .border({
      width: 1,
      color: this.editingDashboard ? $r('sys.color.comp_divider') : Color.Transparent,
      style: BorderStyle.Dashed,
    })
    .stateStyles({
      normal: { .backgroundColor($r('sys.color.comp_background_primary')) },
      pressed: {
        .backgroundColor(this.editingDashboard
          ? $r('sys.color.comp_background_primary') : PRESS_BG_COLOR)
      },
    })
    .animation(PRESS_TRANSITION_ANIM)
    .clickEffect(this.editingDashboard ? null : CARD_CLICK_EFFECT)
    .onClick(() => {
      if (!this.editingDashboard) {
        this.onNavigateTab(1);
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
          .fontColor($r('sys.color.font_secondary'))
          .layoutWeight(1)
        this.CardEditControls('connectionStats')
      }
      .width('100%')

      ConnectionStatsBodyView({
        metrics: this.liveMetricsHolder.metrics,
      })
    }
    .width('100%')
    .padding(14)
    .backgroundColor($r('sys.color.comp_background_primary'))
    .borderRadius(16)
    .alignItems(HorizontalAlign.Start)
    .border({
      width: 1,
      color: this.editingDashboard ? $r('sys.color.comp_divider') : Color.Transparent,
      style: BorderStyle.Dashed,
    })
  }

  @Builder
  VpnButtonWidgetCard() {
    Column({ space: 6 }) {
      Row() {
        Text('VPN')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('sys.color.font_secondary'))
          .layoutWeight(1)
        this.CardEditControls('vpnButton')
      }
      .width('100%')

      Row() {
        Text(this.isConnected && this.isVpnMode ? this.t('已开启', 'Active') : this.t('已停止', 'Stopped'))
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.isConnected && this.isVpnMode ? '#0A8A3C' : $r('sys.color.font_secondary'))
          .layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.isConnected && this.isVpnMode })
          .enabled(!this.editingDashboard)
          .onChange((isOn: boolean) => {
            if (isOn && !this.isConnected) {
              this.onStartVpn();
            } else if (!isOn && this.isConnected && this.isVpnMode) {
              this.onStopVpn();
            }
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding(14)
    .backgroundColor($r('sys.color.comp_background_primary'))
    .borderRadius(16)
    .border({
      width: 1,
      color: this.editingDashboard ? $r('sys.color.comp_divider') : Color.Transparent,
      style: BorderStyle.Dashed,
    })
  }

  @Builder
  NetworkTakeoverWidgetCard() {
    Column({ space: 8 }) {
      Row() {
        Text(this.t('网络接管', 'Network Takeover'))
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('sys.color.font_secondary'))
          .layoutWeight(1)
        this.CardEditControls('networkTakeover')
      }
      .width('100%')

      Text(this.isConnected
        ? (this.isVpnMode ? 'TUN 172.19.0.1/30' : this.t('本地代理 :7890', 'Local Proxy :7890'))
        : this.t('未启用', 'Inactive'))
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.isConnected ? this.accentColor() : $r('sys.color.font_secondary'))
    }
    .width('100%')
    .padding(14)
    .backgroundColor($r('sys.color.comp_background_primary'))
    .borderRadius(16)
    .alignItems(HorizontalAlign.Start)
    .border({
      width: 1,
      color: this.editingDashboard ? $r('sys.color.comp_divider') : Color.Transparent,
      style: BorderStyle.Dashed,
    })
  }

  @Builder
  ServiceStatusWidgetCard() {
    Column({ space: 6 }) {
      Row() {
        Text(this.t('服务状态', 'Service Status'))
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('sys.color.font_secondary'))
          .layoutWeight(1)
        this.CardEditControls('serviceStatus')
      }
      .width('100%')

      ServiceStatusBodyView({
        metrics: this.liveMetricsHolder.metrics,
        appLanguage: this.appLanguage,
      })
    }
    .width('100%')
    .padding(14)
    .borderRadius(16)
    .alignItems(HorizontalAlign.Start)
    .border({
      width: 1,
      color: this.editingDashboard ? $r('sys.color.comp_divider') : Color.Transparent,
      style: BorderStyle.Dashed,
    })
    .stateStyles({
      normal: { .backgroundColor($r('sys.color.comp_background_primary')) },
      pressed: {
        .backgroundColor(this.editingDashboard
          ? $r('sys.color.comp_background_primary') : PRESS_BG_COLOR)
      },
    })
    .animation(PRESS_TRANSITION_ANIM)
    .clickEffect(this.editingDashboard ? null : CARD_CLICK_EFFECT)
    .onClick(() => {
      if (!this.editingDashboard) {
        this.onProbeServiceStatus();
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
  AddWidgetPopupContent() {
    Column({ space: 10 }) {
      Text(this.t('添加仪表盘模块', 'Add Dashboard Module'))
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('sys.color.font_primary'))
        .width('100%')

      if (this.getAvailableWidgetsToAdd().length === 0) {
        Text(this.t('所有可用模块均已添加到仪表盘。', 'All available modules are already on the Dashboard.'))
          .fontSize(13)
          .fontColor($r('sys.color.font_secondary'))
          .padding({ top: 10, bottom: 10 })
      } else {
        List({ space: 6 }) {
          ForEach(this.getAvailableWidgetsToAdd(), (meta: DashboardWidgetMeta) => {
            ListItem() {
              Row({ space: 10 }) {
                Column({ space: 2 }) {
                  Text(this.t(meta.titleZh, meta.title))
                    .fontSize(14)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('sys.color.font_primary'))
                  Text(this.t(meta.descriptionZh, meta.description))
                    .fontSize(11)
                    .fontColor($r('sys.color.font_secondary'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Button({ type: ButtonType.Circle }) {
                  SymbolGlyph($r('sys.symbol.plus'))
                    .fontSize(14)
                    .fontColor([this.accentColor()])
                }
                .width(28)
                .height(28)
                .backgroundColor(this.accentTint())
                .clickEffect(ICON_BTN_CLICK_EFFECT)
                .onClick(() => {
                  this.onAddWidget(meta.id);
                })
              }
              .width('100%')
              .padding({ left: 10, right: 10, top: 8, bottom: 8 })
              .backgroundColor($r('sys.color.comp_background_tertiary'))
              .borderRadius(12)
            }
          }, (meta: DashboardWidgetMeta) => `${meta.id}_${this.appLanguage}`)
        }
        .width('100%')
        .constraintSize({ maxHeight: 280 })
      }
    }
    .padding(14)
    .width(280)
  }

  build() {
    Column() {
      Row({ space: 8 }) {
        Text(this.t('仪表盘', 'Dashboard'))
          .fontSize(24)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('sys.color.font_primary'))
          .layoutWeight(1)

        if (this.editingDashboard) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.plus'))
              .fontSize(18)
              .fontColor([this.accentColor()])
          }
          .width(36)
          .height(36)
          .backgroundColor(this.accentTint())
          .clickEffect(ICON_BTN_CLICK_EFFECT)
          .onClick(() => {
            this.showAddWidgetSheet = !this.showAddWidgetSheet;
          })
          .bindPopup(this.showAddWidgetSheet, {
            builder: this.AddWidgetPopupContent,
            placement: Placement.BottomRight,
            enableArrow: true,
            autoCancel: true,
            radius: 16,
            onStateChange: (e) => {
              if (!e.isVisible) {
                this.showAddWidgetSheet = false;
              }
            },
          })

          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.arrow_clockwise'))
              .fontSize(18)
              .fontColor([$r('sys.color.font_primary')])
          }
          .width(36)
          .height(36)
          .backgroundColor($r('sys.color.comp_background_primary'))
          .clickEffect(ICON_BTN_CLICK_EFFECT)
          .onClick(() => {
            this.onResetWidgets();
          })

          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(18)
              .fontColor(['#FFFFFF'])
          }
          .width(36)
          .height(36)
          .backgroundColor(this.accentColor())
          .clickEffect(ICON_BTN_CLICK_EFFECT)
          .onClick(() => {
            this.getUIContext().animateTo({ curve: curves.springMotion(0.32, 0.88) }, () => {
              this.editingDashboard = false;
              this.showAddWidgetSheet = false;
            });
          })
        } else {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.square_and_pencil'))
              .fontSize(18)
              .fontColor([$r('sys.color.font_primary')])
          }
          .width(36)
          .height(36)
          .backgroundColor($r('sys.color.comp_background_primary'))
          .clickEffect(ICON_BTN_CLICK_EFFECT)
          .onClick(() => {
            this.getUIContext().animateTo({ curve: curves.springMotion(0.32, 0.88) }, () => {
              this.editingDashboard = true;
            });
          })
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 14, bottom: 10 })

      if (this.editingDashboard) {
        Text(this.t('长按并拖动卡片以调整顺序', 'Long-press and drag cards to reorder'))
          .fontSize(12)
          .fontColor($r('sys.color.font_secondary'))
          .width('100%')
          .padding({ left: 18, right: 16, bottom: 8 })
          .transition(TransitionEffect.OPACITY
            .combine(TransitionEffect.translate({ y: -6 }))
            .animation({ curve: curves.springMotion(0.30, 0.88) }))
      }

      Grid(this.dashboardScroller, this.dashboardLayoutOptions) {
        ForEach(this.dashboardWidgets, (widgetId: string) => {
          GridItem() {
            this.RenderDashboardWidget(widgetId)
          }
          .opacity(this.draggedWidgetId === widgetId ? 0.22 : 1)
          .onAreaChange((_oldVal: Area, newVal: Area) => {
            const w = Number(newVal.width);
            if (w > 0) {
              this.widgetWidths[widgetId] = w;
            }
          })
        }, (widgetId: string) => widgetId)
      }
      .columnsTemplate('1fr 1fr')
      .columnsGap(12)
      .rowsGap(12)
      .padding({ left: 16, right: 16, bottom: 88 })
      .layoutWeight(1)
      .width('100%')
      .editMode(this.editingDashboard)
      .supportAnimation(false)
      .onItemDragStart((_event: ItemDragInfo, itemIndex: number) => {
        if (itemIndex >= 0 && itemIndex < this.dashboardWidgets.length) {
          const id = this.dashboardWidgets[itemIndex];
          this.draggedWidgetId = id;
          this.draggedCardWidth = this.widgetWidths[id] ?? 320;
          this.lastDragSwapMs = 0;
        }
        return this.DashboardDragPreview();
      })
      .onItemDragMove((_event: ItemDragInfo, _itemIndex: number, insertIndex: number) => {
        if (this.draggedWidgetId.length === 0 || insertIndex < 0 || insertIndex >= this.dashboardWidgets.length) {
          return;
        }
        const now = Date.now();
        if (now - this.lastDragSwapMs < 180) {
          return;
        }
        const fromIdx = this.dashboardWidgets.indexOf(this.draggedWidgetId);
        if (fromIdx < 0 || fromIdx === insertIndex) {
          return;
        }
        this.lastDragSwapMs = now;
        this.getUIContext().animateTo({ curve: curves.springMotion(0.30, 0.88) }, () => {
          this.onReorderWidgetInMemory(fromIdx, insertIndex);
        });
      })
      .onItemDrop((_event: ItemDragInfo, _itemIndex: number, insertIndex: number, isSuccess: boolean) => {
        if (isSuccess && this.draggedWidgetId.length > 0 && insertIndex >= 0 &&
          insertIndex < this.dashboardWidgets.length) {
          const fromIdx = this.dashboardWidgets.indexOf(this.draggedWidgetId);
          if (fromIdx >= 0 && fromIdx !== insertIndex) {
            this.getUIContext().animateTo({ curve: curves.springMotion(0.30, 0.88) }, () => {
              this.onReorderWidgetInMemory(fromIdx, insertIndex);
            });
          }
        }
        this.onSaveWidgetOrder();
        this.draggedWidgetId = '';
      })
    }
    .width('100%')
    .height('100%')
  }
}
