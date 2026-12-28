import { curves } from '@kit.ArkUI';
import { ProxyGroupInfo } from '../core/ConcordTypes';
import { getProxyCardHeight } from '../core/DashboardConfig';
import {
  CARD_CLICK_EFFECT,
  ICON_BTN_CLICK_EFFECT,
  PRESS_BG_COLOR,
  PRESS_TRANSITION_ANIM,
  resolveAccentColor,
  resolveAccentPressedTint,
  resolveAccentTint,
  tr,
} from '../core/Formatters';

@Component
export struct ProxiesTabView {
  @Link groups: ProxyGroupInfo[];
  @Link selectedGroupName: string;
  @Link nodeTypeMap: Record<string, string>;
  @Link delayMap: Record<string, number>;
  @Link proxySearchOpen: boolean;
  @Link proxySearchQuery: string;
  @Prop isConnected: boolean = false;
  @Prop batchTestingDelay: boolean = false;
  @Prop proxyColumns: number = 2;
  @Prop proxyCardHeightMode: string = 'standard';
  @Prop appLanguage: string = 'zh';
  @Prop appThemeColor: string = 'system';

  onBatchTestDelay: () => void = () => {};
  onTestNodeDelay: (nodeName: string) => void = () => {};
  onSelectProxyNode: (groupName: string, nodeName: string) => void = () => {};
  onUpdateProxiesStyle: (cols: number, mode: string) => void = () => {};

  @State showProxiesStyleSheet: boolean = false;
  private proxiesScroller: Scroller = new Scroller();

  private t(zh: string, en: string): string {
    return tr(this.appLanguage, zh, en);
  }

  private accentColor(): ResourceColor {
    return resolveAccentColor(this.appThemeColor);
  }

  private accentTint(): ResourceColor {
    return resolveAccentTint(this.appThemeColor);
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

  @Builder
  ProxiesStyleSheetContent() {
    Column({ space: 14 }) {
      Text(this.t('代理样式', 'Proxies Style'))
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('sys.color.font_primary'))
        .width('100%')

      Column({ space: 6 }) {
        Text(this.t('布局', 'Layout'))
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('sys.color.font_secondary'))
        Row({ space: 8 }) {
          Button(this.t('单栏', '1 Col'))
            .layoutWeight(1)
            .height(34)
            .fontSize(12)
            .backgroundColor(this.proxyColumns === 1 ? this.accentColor() : $r('sys.color.comp_background_tertiary'))
            .fontColor(this.proxyColumns === 1 ? '#FFFFFF' : $r('sys.color.font_primary'))
            .onClick(() => {
              this.onUpdateProxiesStyle(1, this.proxyCardHeightMode);
            })
          Button(this.t('双栏', '2 Cols'))
            .layoutWeight(1)
            .height(34)
            .fontSize(12)
            .backgroundColor(this.proxyColumns === 2 ? this.accentColor() : $r('sys.color.comp_background_tertiary'))
            .fontColor(this.proxyColumns === 2 ? '#FFFFFF' : $r('sys.color.font_primary'))
            .onClick(() => {
              this.onUpdateProxiesStyle(2, this.proxyCardHeightMode);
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
          .fontColor($r('sys.color.font_secondary'))
        Row({ space: 6 }) {
          ForEach(['compact', 'standard', 'loose'], (mode: string) => {
            Button(mode === 'compact'
              ? this.t('紧凑', 'Compact')
              : (mode === 'loose' ? this.t('宽松', 'Loose') : this.t('标准', 'Standard')))
              .layoutWeight(1)
              .height(34)
              .fontSize(12)
              .padding({ left: 4, right: 4 })
              .backgroundColor(this.proxyCardHeightMode === mode ? this.accentColor() : $r('sys.color.comp_background_tertiary'))
              .fontColor(this.proxyCardHeightMode === mode ? '#FFFFFF' : $r('sys.color.font_primary'))
              .onClick(() => {
                this.onUpdateProxiesStyle(this.proxyColumns, mode);
              })
          }, (mode: string) => `${mode}_${this.proxyCardHeightMode === mode}_${this.appLanguage}_${this.appThemeColor}`)
        }
        .width('100%')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .padding(14)
    .width(260)
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text(this.t('代理', 'Proxies'))
          .fontSize(24)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('sys.color.font_primary'))
          .layoutWeight(1)

        // 1. Search icon
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph(this.proxySearchOpen ? $r('sys.symbol.xmark') : $r('sys.symbol.magnifyingglass'))
            .fontSize(18)
            .fontColor([this.proxySearchOpen ? this.accentColor() : $r('sys.color.font_primary')])
            .symbolEffect(new ReplaceSymbolEffect(EffectScope.WHOLE), this.proxySearchOpen)
        }
        .width(36)
        .height(36)
        .backgroundColor(this.proxySearchOpen ? this.accentTint() : $r('sys.color.comp_background_primary'))
        .clickEffect(ICON_BTN_CLICK_EFFECT)
        .onClick(() => {
          this.getUIContext().animateTo({ curve: curves.springMotion(0.30, 0.88) }, () => {
            this.proxySearchOpen = !this.proxySearchOpen;
            if (!this.proxySearchOpen) {
              this.proxySearchQuery = '';
            }
          });
        })

        // 2. Batch delay test
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.bolt_fill'))
            .fontSize(18)
            .fontColor([this.batchTestingDelay ? this.accentColor() : $r('sys.color.font_primary')])
        }
        .width(36)
        .height(36)
        .backgroundColor(this.batchTestingDelay ? this.accentTint() : $r('sys.color.comp_background_primary'))
        .enabled(this.isConnected && !this.batchTestingDelay)
        .clickEffect(ICON_BTN_CLICK_EFFECT)
        .onClick(() => {
          this.onBatchTestDelay();
        })

        // 3. Locate current node
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.scope'))
            .fontSize(18)
            .fontColor([$r('sys.color.font_primary')])
        }
        .width(36)
        .height(36)
        .backgroundColor($r('sys.color.comp_background_primary'))
        .enabled(this.isConnected)
        .clickEffect(ICON_BTN_CLICK_EFFECT)
        .onClick(() => {
          this.locateCurrentNode();
        })

        // 4. Customize style popup
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.slider_horizontal_2'))
            .fontSize(18)
            .fontColor([this.showProxiesStyleSheet ? this.accentColor() : $r('sys.color.font_primary')])
        }
        .width(36)
        .height(36)
        .backgroundColor(this.showProxiesStyleSheet ? this.accentTint() : $r('sys.color.comp_background_primary'))
        .clickEffect(ICON_BTN_CLICK_EFFECT)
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
          .backgroundColor($r('sys.color.comp_background_primary'))
          .borderRadius(12)
          .transition(TransitionEffect.OPACITY
            .combine(TransitionEffect.translate({ y: -8 }))
            .animation({ curve: curves.springMotion(0.30, 0.88) }))
          .onChange((val: string) => {
            this.proxySearchQuery = val;
          })
      }

      if (this.groups.length === 0) {
        Text(this.isConnected
          ? this.t('当前配置无可用策略组', 'No proxy groups in active profile')
          : this.t('请先启动 VPN', 'Start VPN first'))
          .fontSize(14)
          .fontColor($r('sys.color.font_secondary'))
          .margin({ top: 32 })
      } else {
        Scroll() {
          Row({ space: 8 }) {
            ForEach(this.groups, (group: ProxyGroupInfo) => {
              Button(group.name)
                .height(34)
                .fontSize(13)
                .backgroundColor(this.selectedGroupName === group.name
                  ? this.accentColor()
                  : $r('sys.color.comp_background_primary'))
                .fontColor(this.selectedGroupName === group.name ? '#FFFFFF' : $r('sys.color.font_primary'))
                .onClick(() => {
                  this.selectedGroupName = group.name;
                })
            }, (group: ProxyGroupInfo) => `${group.name}_${this.selectedGroupName === group.name}_${this.appThemeColor}`)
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
                Text(nodeName)
                  .fontSize(14)
                  .fontWeight(this.getSelectedGroup()?.now === nodeName ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.getSelectedGroup()?.now === nodeName
                    ? this.accentColor()
                    : $r('sys.color.font_primary'))
                  .maxLines(this.proxyCardHeightMode === 'compact' ? 1 : 2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')

                Blank()

                Row() {
                  Text(this.nodeTypeMap[nodeName] ?? '')
                    .fontSize(12)
                    .fontColor($r('sys.color.font_secondary'))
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
                        ? $r('sys.color.font_secondary')
                        : (this.delayMap[nodeName] > 0
                          ? (this.delayMap[nodeName] < 200 ? '#0A8A3C' : (this.delayMap[nodeName] < 500 ? '#D97706' : '#DC2626'))
                          : '#DC2626'))
                      .onClick(() => {
                        this.onTestNodeDelay(nodeName);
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
                color: this.accentColor(),
              })
              .stateStyles({
                normal: {
                  .backgroundColor(this.getSelectedGroup()?.now === nodeName
                    ? this.accentTint()
                    : $r('sys.color.comp_background_primary'))
                },
                pressed: {
                  .backgroundColor(this.getSelectedGroup()?.now === nodeName
                    ? resolveAccentPressedTint(this.appThemeColor)
                    : PRESS_BG_COLOR)
                },
              })
              .animation(PRESS_TRANSITION_ANIM)
              .clickEffect(CARD_CLICK_EFFECT)
              .onClick(() => {
                const grp = this.getSelectedGroup();
                if (grp !== undefined) {
                  this.onSelectProxyNode(grp.name, nodeName);
                }
              })
            }
          }, (nodeName: string) => `${this.selectedGroupName}_${nodeName}`)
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
}
