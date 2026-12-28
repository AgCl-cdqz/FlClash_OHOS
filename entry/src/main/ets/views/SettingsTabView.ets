import { SymbolGlyphModifier } from '@kit.ArkUI';
import { THEME_COLOR_PRESETS, ThemeColorPreset } from '../core/DashboardConfig';
import {
  formatColorModeLabel,
  PRESS_BG_COLOR,
  PRESS_TRANSITION_ANIM,
  resolveAccentColor,
  resolveAccentPressedTint,
  resolveAccentTint,
  tr,
} from '../core/Formatters';

@Component
export struct SettingsTabView {
  settingsPathStack: NavPathStack = new NavPathStack();
  @Link activeSettingsRoute: string;
  @Link isSettingsSplit: boolean;
  @Link logs: string[];
  @Prop appLanguage: string = 'zh';
  @Prop appColorMode: string = 'system';
  @Prop appThemeColor: string = 'system';
  @Prop autoStartVpn: boolean = false;
  @Prop keepAliveOn: boolean = false;
  @Prop autoKeepAlive: boolean = false;

  onSetLanguage: (lang: string) => void = () => {};
  onSetColorMode: (mode: string) => void = () => {};
  onSetThemeColor: (colorId: string) => void = () => {};
  onSetAutoStartVpn: (enabled: boolean) => void = () => {};
  onToggleKeepAlive: (enabled: boolean) => void = () => {};
  onSetAutoKeepAlive: (enabled: boolean) => void = () => {};
  onClearLogs: () => void = () => {};

  private t(zh: string, en: string): string {
    return tr(this.appLanguage, zh, en);
  }

  private accentColor(): ResourceColor {
    return resolveAccentColor(this.appThemeColor);
  }

  private accentTint(): ResourceColor {
    return resolveAccentTint(this.appThemeColor);
  }

  private openSettingsRoute(route: string): void {
    this.activeSettingsRoute = route;
    if (this.settingsPathStack.size() > 0) {
      this.settingsPathStack.replacePathByName(route, null, !this.isSettingsSplit);
    } else {
      this.settingsPathStack.pushPathByName(route, null, !this.isSettingsSplit);
    }
  }

  @Builder
  SettingsLanguageSubPage() {
    Column({ space: 10 }) {
      Column() {
        Row() {
          Text('简体中文')
            .fontSize(15)
            .fontWeight(this.appLanguage === 'zh' ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.appLanguage === 'zh' ? this.accentColor() : $r('sys.color.font_primary'))
            .layoutWeight(1)
          if (this.appLanguage === 'zh') {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(16)
              .fontColor([this.accentColor()])
          }
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 15, bottom: 15 })
        .stateStyles({
          normal: { .backgroundColor(Color.Transparent) },
          pressed: { .backgroundColor(PRESS_BG_COLOR) },
        })
        .animation(PRESS_TRANSITION_ANIM)
        .onClick(() => {
          this.onSetLanguage('zh');
        })

        Divider()
          .strokeWidth('1px')
          .color($r('sys.color.comp_divider'))
          .margin({ left: 16, right: 16 })

        Row() {
          Text('English')
            .fontSize(15)
            .fontWeight(this.appLanguage === 'en' ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.appLanguage === 'en' ? this.accentColor() : $r('sys.color.font_primary'))
            .layoutWeight(1)
          if (this.appLanguage === 'en') {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(16)
              .fontColor([this.accentColor()])
          }
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 15, bottom: 15 })
        .stateStyles({
          normal: { .backgroundColor(Color.Transparent) },
          pressed: { .backgroundColor(PRESS_BG_COLOR) },
        })
        .animation(PRESS_TRANSITION_ANIM)
        .onClick(() => {
          this.onSetLanguage('en');
        })
      }
      .margin({ left: 16, right: 16, top: 8 })
      .backgroundColor($r('sys.color.comp_background_primary'))
      .borderRadius(20)
      .clip(true)
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  SettingsAppearanceSubPage() {
    Scroll() {
      Column({ space: 14 }) {
        Column({ space: 6 }) {
          Text(this.t('深色模式', 'Color Mode'))
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('sys.color.font_secondary'))
            .padding({ left: 20, right: 16 })
            .width('100%')

          Column() {
            ForEach(['system', 'light', 'dark'], (mode: string, idx: number) => {
              if (idx > 0) {
                Divider()
                  .strokeWidth('1px')
                  .color($r('sys.color.comp_divider'))
                  .margin({ left: 16, right: 16 })
              }
              Row() {
                Text(formatColorModeLabel(mode, this.appLanguage))
                  .fontSize(15)
                  .fontWeight(this.appColorMode === mode ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.appColorMode === mode ? this.accentColor() : $r('sys.color.font_primary'))
                  .layoutWeight(1)
                if (this.appColorMode === mode) {
                  SymbolGlyph($r('sys.symbol.checkmark'))
                    .fontSize(16)
                    .fontColor([this.accentColor()])
                }
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 15, bottom: 15 })
              .stateStyles({
                normal: { .backgroundColor(Color.Transparent) },
                pressed: { .backgroundColor(PRESS_BG_COLOR) },
              })
              .animation(PRESS_TRANSITION_ANIM)
              .onClick(() => {
                this.onSetColorMode(mode);
              })
            }, (mode: string) => mode)
          }
          .margin({ left: 16, right: 16 })
          .backgroundColor($r('sys.color.comp_background_primary'))
          .borderRadius(20)
          .clip(true)
        }
        .width('100%')

        Column({ space: 6 }) {
          Text(this.t('主题色', 'Theme Color'))
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('sys.color.font_secondary'))
            .padding({ left: 20, right: 16 })
            .width('100%')

          Column() {
            ForEach(THEME_COLOR_PRESETS, (preset: ThemeColorPreset, idx: number) => {
              if (idx > 0) {
                Divider()
                  .strokeWidth('1px')
                  .color($r('sys.color.comp_divider'))
                  .margin({ left: 48, right: 16 })
              }
              Row({ space: 12 }) {
                Column()
                  .width(20)
                  .height(20)
                  .borderRadius(10)
                  .backgroundColor(preset.hex.length > 0 ? preset.hex : $r('sys.color.font_emphasize'))
                  .border({
                    width: this.appThemeColor === preset.id ? 2 : 0,
                    color: $r('sys.color.comp_background_primary'),
                  })
                Text(this.t(preset.nameZh, preset.nameEn))
                  .fontSize(15)
                  .fontWeight(this.appThemeColor === preset.id ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.appThemeColor === preset.id ? this.accentColor() : $r('sys.color.font_primary'))
                  .layoutWeight(1)
                if (this.appThemeColor === preset.id) {
                  SymbolGlyph($r('sys.symbol.checkmark'))
                    .fontSize(16)
                    .fontColor([this.accentColor()])
                }
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 14, bottom: 14 })
              .stateStyles({
                normal: { .backgroundColor(Color.Transparent) },
                pressed: { .backgroundColor(PRESS_BG_COLOR) },
              })
              .animation(PRESS_TRANSITION_ANIM)
              .onClick(() => {
                this.onSetThemeColor(preset.id);
              })
            }, (preset: ThemeColorPreset) => preset.id)
          }
          .margin({ left: 16, right: 16 })
          .backgroundColor($r('sys.color.comp_background_primary'))
          .borderRadius(20)
          .clip(true)
        }
        .width('100%')
      }
      .padding({ top: 8, bottom: 88 })
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .align(Alignment.Top)
  }

  @Builder
  SettingsGeneralSubPage() {
    Column({ space: 10 }) {
      Column() {
        Row() {
          Column({ space: 4 }) {
            Text(this.t('自动启动 VPN', 'Auto-start VPN'))
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('sys.color.font_primary'))
            Text(this.t('打开应用时自动启动 VPN 连接', 'Automatically start VPN on app launch'))
              .fontSize(12)
              .fontColor($r('sys.color.font_secondary'))
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Toggle({ type: ToggleType.Switch, isOn: this.autoStartVpn })
            .onChange((isOn: boolean) => {
              this.onSetAutoStartVpn(isOn);
            })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 14, bottom: 14 })

        Divider()
          .strokeWidth('1px')
          .color($r('sys.color.comp_divider'))
          .margin({ left: 16, right: 16 })

        Row() {
          Column({ space: 4 }) {
            Text(this.t('后台长时保活', 'Background Keep-Alive'))
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('sys.color.font_primary'))
            Text(this.t('启用 DATA_TRANSFER 长时任务以减少系统后台查杀', 'Keep app alive via DATA_TRANSFER continuous task'))
              .fontSize(12)
              .fontColor($r('sys.color.font_secondary'))
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Toggle({ type: ToggleType.Switch, isOn: this.keepAliveOn })
            .onChange((isOn: boolean) => {
              this.onToggleKeepAlive(isOn);
            })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 14, bottom: 14 })

        Divider()
          .strokeWidth('1px')
          .color($r('sys.color.comp_divider'))
          .margin({ left: 16, right: 16 })

        Row() {
          Column({ space: 4 }) {
            Text(this.t('自动开启后台保活', 'Auto-start Keep-Alive'))
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('sys.color.font_primary'))
            Text(this.t('启动应用时自动开启后台长时保活任务', 'Automatically start background keep-alive on app launch'))
              .fontSize(12)
              .fontColor($r('sys.color.font_secondary'))
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Toggle({ type: ToggleType.Switch, isOn: this.autoKeepAlive })
            .onChange((isOn: boolean) => {
              this.onSetAutoKeepAlive(isOn);
            })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 14, bottom: 14 })
      }
      .margin({ left: 16, right: 16, top: 8 })
      .backgroundColor($r('sys.color.comp_background_primary'))
      .borderRadius(20)
      .clip(true)
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  SettingsLogsSubPage() {
    Column({ space: 8 }) {
      List({ space: 4 }) {
        ForEach(this.logs, (line: string, idx: number) => {
          ListItem() {
            Text(line)
              .fontSize(12)
              .fontFamily('monospace')
              .fontColor($r('sys.color.font_primary'))
              .width('100%')
          }
        }, (line: string, idx: number) => `${idx}_${line}`)
      }
      .layoutWeight(1)
      .width('100%')
      .padding(12)
      .margin({ left: 16, right: 16, top: 8, bottom: 88 })
      .backgroundColor($r('sys.color.comp_background_primary'))
      .borderRadius(16)
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  SettingsNavDestination(name: string) {
    if (name === 'language') {
      NavDestination() {
        this.SettingsLanguageSubPage()
      }
      .title(this.appLanguage === 'zh' ? '语言' : 'Language')
      .hideBackButton(this.isSettingsSplit)
      .backgroundColor($r('sys.color.background_secondary'))
      .onShown(() => {
        this.activeSettingsRoute = 'language';
      })
      .onBackPressed(() => {
        if (!this.isSettingsSplit) {
          this.settingsPathStack.pop(true);
          this.activeSettingsRoute = '';
          return true;
        }
        return false;
      })
    } else if (name === 'general') {
      NavDestination() {
        this.SettingsGeneralSubPage()
      }
      .title(this.appLanguage === 'zh' ? '通用' : 'General')
      .hideBackButton(this.isSettingsSplit)
      .backgroundColor($r('sys.color.background_secondary'))
      .onShown(() => {
        this.activeSettingsRoute = 'general';
      })
      .onBackPressed(() => {
        if (!this.isSettingsSplit) {
          this.settingsPathStack.pop(true);
          this.activeSettingsRoute = '';
          return true;
        }
        return false;
      })
    } else if (name === 'appearance') {
      NavDestination() {
        this.SettingsAppearanceSubPage()
      }
      .title(this.appLanguage === 'zh' ? '外观' : 'Appearance')
      .hideBackButton(this.isSettingsSplit)
      .backgroundColor($r('sys.color.background_secondary'))
      .onShown(() => {
        this.activeSettingsRoute = 'appearance';
      })
      .onBackPressed(() => {
        if (!this.isSettingsSplit) {
          this.settingsPathStack.pop(true);
          this.activeSettingsRoute = '';
          return true;
        }
        return false;
      })
    } else if (name === 'logs') {
      NavDestination() {
        this.SettingsLogsSubPage()
      }
      .title(this.appLanguage === 'zh' ? '日志' : 'Logs')
      .hideBackButton(this.isSettingsSplit)
      .backgroundColor($r('sys.color.background_secondary'))
      .menus([
        {
          value: this.appLanguage === 'zh' ? '清空' : 'Clear',
          symbolIcon: new SymbolGlyphModifier($r('sys.symbol.trash')),
          action: () => {
            this.onClearLogs();
          },
        },
      ])
      .onShown(() => {
        this.activeSettingsRoute = 'logs';
      })
      .onBackPressed(() => {
        if (!this.isSettingsSplit) {
          this.settingsPathStack.pop(true);
          this.activeSettingsRoute = '';
          return true;
        }
        return false;
      })
    }
  }

  @Builder
  SettingsRootRow(route: string, icon: Resource, zhLabel: string, enLabel: string) {
    Row({ space: 12 }) {
      SymbolGlyph(icon)
        .fontSize(20)
        .fontColor([this.accentColor()])
      Text(this.t(zhLabel, enLabel))
        .fontSize(15)
        .fontWeight(this.isSettingsSplit && this.activeSettingsRoute === route
          ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.isSettingsSplit && this.activeSettingsRoute === route
          ? this.accentColor() : $r('sys.color.font_primary'))
        .layoutWeight(1)
      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(16)
        .fontColor([$r('sys.color.font_secondary')])
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ left: 16, right: 16, top: 16, bottom: 16 })
    .stateStyles({
      normal: {
        .backgroundColor(this.isSettingsSplit && this.activeSettingsRoute === route
          ? this.accentTint() : Color.Transparent)
      },
      pressed: {
        .backgroundColor(this.isSettingsSplit && this.activeSettingsRoute === route
          ? resolveAccentPressedTint(this.appThemeColor) : PRESS_BG_COLOR)
      },
    })
    .animation(PRESS_TRANSITION_ANIM)
    .onClick(() => {
      this.openSettingsRoute(route);
    })
  }

  build() {
    Navigation(this.settingsPathStack) {
      Column({ space: 10 }) {
        Row() {
          Text(this.t('设置', 'Settings'))
            .fontSize(24)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('sys.color.font_primary'))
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
          Column() {
            Column() {
              this.SettingsRootRow('language', $r('sys.symbol.translate'), '语言', 'Language')
              Divider()
                .strokeWidth('1px')
                .color($r('sys.color.comp_divider'))
                .margin({ left: 48, right: 16 })

              this.SettingsRootRow('general', $r('sys.symbol.slider_horizontal_2'), '通用', 'General')
              Divider()
                .strokeWidth('1px')
                .color($r('sys.color.comp_divider'))
                .margin({ left: 48, right: 16 })

              this.SettingsRootRow('appearance', $r('sys.symbol.paintpalette'), '外观', 'Appearance')
              Divider()
                .strokeWidth('1px')
                .color($r('sys.color.comp_divider'))
                .margin({ left: 48, right: 16 })

              this.SettingsRootRow('logs', $r('sys.symbol.doc_text'), '日志', 'Logs')
            }
            .width('100%')
            .backgroundColor($r('sys.color.comp_background_primary'))
            .borderRadius(20)
            .clip(true)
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
    .mode(NavigationMode.Auto)
    .navBarWidth('38%')
    .navBarWidthRange(['280vp', '400vp'])
    .hideTitleBar(true)
    .backgroundColor($r('sys.color.background_secondary'))
    .navDestination(this.SettingsNavDestination)
    .onNavigationModeChange((mode: NavigationMode) => {
      const split = (mode === NavigationMode.Split);
      this.isSettingsSplit = split;
      if (split && this.settingsPathStack.size() === 0) {
        this.settingsPathStack.pushPathByName('language', null, false);
        this.activeSettingsRoute = 'language';
      }
    })
    .width('100%')
    .height('100%')
  }
}
