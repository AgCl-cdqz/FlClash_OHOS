import { curves, SymbolGlyphModifier } from '@kit.ArkUI';
import { ProfileItem } from '../core/ConcordTypes';
import {
  CARD_CLICK_EFFECT,
  formatProfileUsage,
  formatRelativeTime,
  ICON_BTN_CLICK_EFFECT,
  PRESS_BG_COLOR,
  PRESS_TRANSITION_ANIM,
  resolveAccentColor,
  resolveAccentPressedTint,
  resolveAccentTint,
  tr,
} from '../core/Formatters';

@Component
export struct ProfilesTabView {
  @Link profiles: ProfileItem[];
  @Prop activeProfileId: string = '';
  @Prop importingSub: boolean = false;
  @Prop updatingAllProfiles: boolean = false;
  @Prop appLanguage: string = 'zh';
  @Prop appThemeColor: string = 'system';

  onImportUrl: (url: string, name: string) => Promise<boolean> = async () => false;
  onScanQr: () => void = () => {};
  onPickFile: () => void = () => {};
  onUpdateAllProfiles: () => void = () => {};
  onUpdateSingleProfile: (item: ProfileItem) => void = () => {};
  onSaveEditedProfile: (id: string, name: string, url: string) => void = () => {};
  onDeleteProfile: (item: ProfileItem) => void = () => {};
  onApplyProfileLive: (item: ProfileItem) => void = () => {};

  @State subUrlInput: string = '';
  @State subNameInput: string = '';
  @State showProfileAddPopup: boolean = false;
  @State profileAddPopupMode: string = 'menu'; // 'menu' | 'link'
  @State showProfileSheet: boolean = false;
  @State editingProfileId: string = '';
  @State editProfileName: string = '';
  @State editProfileUrl: string = '';

  private t(zh: string, en: string): string {
    return tr(this.appLanguage, zh, en);
  }

  private accentColor(): ResourceColor {
    return resolveAccentColor(this.appThemeColor);
  }

  private accentTint(): ResourceColor {
    return resolveAccentTint(this.appThemeColor);
  }

  private openEditProfile(item: ProfileItem): void {
    this.editingProfileId = item.id;
    this.editProfileName = item.name;
    this.editProfileUrl = item.url;
    this.showProfileSheet = true;
  }

  private async submitUrlImport(): Promise<void> {
    const url = this.subUrlInput.trim();
    const name = this.subNameInput.trim();
    if (url.length === 0) {
      return;
    }
    const ok = await this.onImportUrl(url, name);
    if (ok) {
      this.subUrlInput = '';
      this.subNameInput = '';
      this.showProfileAddPopup = false;
      this.profileAddPopupMode = 'menu';
    }
  }

  @Builder
  ProfileAddPopupContent() {
    if (this.profileAddPopupMode === 'link') {
      Column({ space: 10 }) {
        Row() {
          Text(this.t('链接导入', 'Import URL'))
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('sys.color.font_primary'))
            .layoutWeight(1)
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(14)
              .fontColor([$r('sys.color.font_primary')])
          }
          .width(28)
          .height(28)
          .backgroundColor($r('sys.color.comp_background_tertiary'))
          .onClick(() => {
            this.getUIContext().animateTo({ curve: curves.springMotion(0.32, 0.86) }, () => {
              this.profileAddPopupMode = 'menu';
            });
          })
        }
        .width('100%')

        TextInput({ placeholder: this.t('配置名称（可选）', 'Profile name (optional)'), text: this.subNameInput })
          .height(38)
          .fontSize(13)
          .backgroundColor($r('sys.color.comp_background_tertiary'))
          .borderRadius(10)
          .onChange((val: string) => {
            this.subNameInput = val;
          })

        TextInput({ placeholder: 'https://example.com/clash.yaml', text: this.subUrlInput })
          .height(38)
          .fontSize(13)
          .backgroundColor($r('sys.color.comp_background_tertiary'))
          .borderRadius(10)
          .onChange((val: string) => {
            this.subUrlInput = val;
          })

        Button(this.importingSub ? this.t('正在导入...', 'Importing...') : this.t('导入配置', 'Import'))
          .enabled(!this.importingSub && this.subUrlInput.trim().length > 0)
          .width('100%')
          .height(36)
          .fontSize(13)
          .backgroundColor(this.accentColor())
          .onClick(() => {
            this.submitUrlImport();
          })
      }
      .padding(14)
      .width(280)
      .transition(TransitionEffect.OPACITY
        .combine(TransitionEffect.scale({ x: 0.96, y: 0.96 }))
        .animation({ curve: curves.springMotion(0.32, 0.86) }))
    } else {
      Column({ space: 4 }) {
        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.qrcode'))
            .fontSize(18)
            .fontColor([$r('sys.color.font_primary')])
          Text(this.t('二维码导入', 'QR Code'))
            .fontSize(14)
            .fontColor($r('sys.color.font_primary'))
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .borderRadius(10)
        .stateStyles({
          normal: { .backgroundColor(Color.Transparent) },
          pressed: { .backgroundColor(PRESS_BG_COLOR) },
        })
        .animation(PRESS_TRANSITION_ANIM)
        .onClick(() => {
          this.showProfileAddPopup = false;
          this.onScanQr();
        })

        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.doc'))
            .fontSize(18)
            .fontColor([$r('sys.color.font_primary')])
          Text(this.t('文件导入', 'File'))
            .fontSize(14)
            .fontColor($r('sys.color.font_primary'))
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .borderRadius(10)
        .stateStyles({
          normal: { .backgroundColor(Color.Transparent) },
          pressed: { .backgroundColor(PRESS_BG_COLOR) },
        })
        .animation(PRESS_TRANSITION_ANIM)
        .onClick(() => {
          this.showProfileAddPopup = false;
          this.onPickFile();
        })

        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.link'))
            .fontSize(18)
            .fontColor([$r('sys.color.font_primary')])
          Text(this.t('链接导入', 'URL'))
            .fontSize(14)
            .fontColor($r('sys.color.font_primary'))
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .borderRadius(10)
        .stateStyles({
          normal: { .backgroundColor(Color.Transparent) },
          pressed: { .backgroundColor(PRESS_BG_COLOR) },
        })
        .animation(PRESS_TRANSITION_ANIM)
        .onClick(() => {
          this.getUIContext().animateTo({ curve: curves.springMotion(0.32, 0.86) }, () => {
            this.profileAddPopupMode = 'link';
          });
        })
      }
      .padding(6)
      .width(168)
      .transition(TransitionEffect.OPACITY
        .combine(TransitionEffect.scale({ x: 0.96, y: 0.96 }))
        .animation({ curve: curves.springMotion(0.32, 0.86) }))
    }
  }

  @Builder
  ProfileContextMenu(item: ProfileItem) {
    Menu() {
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.square_and_pencil')).fontColor([$r('sys.color.font_primary')]),
        content: this.t('编辑', 'Edit'),
      })
        .onClick(() => {
          this.openEditProfile(item);
        })

      if (item.url.trim().length > 0) {
        MenuItem({
          symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.arrow_clockwise')).fontColor([$r('sys.color.font_primary')]),
          content: this.t('更新', 'Update'),
        })
          .onClick(() => {
            this.onUpdateSingleProfile(item);
          })
      }

      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.trash')).fontColor(['#DC2626']),
        content: this.t('删除', 'Delete'),
      })
        .contentFontColor('#DC2626')
        .onClick(() => {
          this.onDeleteProfile(item);
        })
    }
  }

  @Builder
  ProfileSheetContent() {
    Column({ space: 12 }) {
      Row() {
        Text(this.t('编辑配置', 'Edit Profile'))
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('sys.color.font_primary'))
          .layoutWeight(1)
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(16)
            .fontColor([$r('sys.color.font_primary')])
        }
        .width(34)
        .height(34)
        .backgroundColor($r('sys.color.comp_background_tertiary'))
        .onClick(() => {
          this.showProfileSheet = false;
        })
      }
      .width('100%')

      TextInput({ placeholder: this.t('配置名称', 'Profile name'), text: this.editProfileName })
        .backgroundColor($r('sys.color.comp_background_tertiary'))
        .borderRadius(12)
        .onChange((val: string) => {
          this.editProfileName = val;
        })
      if (this.editProfileUrl.length > 0) {
        TextInput({ placeholder: this.t('订阅链接', 'Subscription URL'), text: this.editProfileUrl })
          .backgroundColor($r('sys.color.comp_background_tertiary'))
          .borderRadius(12)
          .onChange((val: string) => {
            this.editProfileUrl = val;
          })
      }
      Button(this.t('保存', 'Save'))
        .width('100%')
        .backgroundColor(this.accentColor())
        .onClick(() => {
          if (this.editingProfileId.length > 0) {
            this.onSaveEditedProfile(this.editingProfileId, this.editProfileName, this.editProfileUrl);
            this.showProfileSheet = false;
          }
        })
    }
    .padding(16)
    .width('100%')
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text(this.t('配置', 'Profile'))
          .fontSize(24)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('sys.color.font_primary'))
          .layoutWeight(1)

        // 1. Refresh all subscriptions
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.arrow_clockwise'))
            .fontSize(18)
            .fontColor([this.updatingAllProfiles ? this.accentColor() : $r('sys.color.font_primary')])
        }
        .width(36)
        .height(36)
        .backgroundColor(this.updatingAllProfiles ? this.accentTint() : $r('sys.color.comp_background_primary'))
        .enabled(!this.updatingAllProfiles)
        .clickEffect(ICON_BTN_CLICK_EFFECT)
        .onClick(() => {
          this.onUpdateAllProfiles();
        })

        // 2. Add profile (+)
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.plus'))
            .fontSize(18)
            .fontColor([this.showProfileAddPopup ? this.accentColor() : $r('sys.color.font_primary')])
        }
        .width(36)
        .height(36)
        .backgroundColor(this.showProfileAddPopup ? this.accentTint() : $r('sys.color.comp_background_primary'))
        .clickEffect(ICON_BTN_CLICK_EFFECT)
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
                  .fontColor(this.activeProfileId === item.id
                    ? this.accentColor()
                    : $r('sys.color.font_primary'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(formatProfileUsage(item))
                  .fontSize(12)
                  .fontColor($r('sys.color.font_secondary'))
                  .maxLines(1)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Row({ space: 6 }) {
                if (this.activeProfileId === item.id) {
                  SymbolGlyph($r('sys.symbol.checkmark'))
                    .fontSize(16)
                    .fontColor([this.accentColor()])
                }
                Text(formatRelativeTime(item.updatedAt, this.appLanguage === 'zh'))
                  .fontSize(12)
                  .fontColor($r('sys.color.font_secondary'))
              }
              .alignItems(VerticalAlign.Center)
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 14, bottom: 14 })
            .borderRadius(16)
            .border({
              width: this.activeProfileId === item.id ? 1.5 : 0,
              color: this.accentColor(),
            })
            .stateStyles({
              normal: {
                .backgroundColor(this.activeProfileId === item.id
                  ? this.accentTint()
                  : $r('sys.color.comp_background_primary'))
              },
              pressed: {
                .backgroundColor(this.activeProfileId === item.id
                  ? resolveAccentPressedTint(this.appThemeColor)
                  : PRESS_BG_COLOR)
              },
            })
            .animation(PRESS_TRANSITION_ANIM)
            .clickEffect(CARD_CLICK_EFFECT)
            .onClick(() => {
              this.onApplyProfileLive(item);
            })
            .bindContextMenu(this.ProfileContextMenu(item), ResponseType.LongPress, {
              preview: MenuPreviewMode.NONE,
            })
          }
        }, (item: ProfileItem) =>
          `${item.id}_${item.name}_${item.updatedAt}_${item.total ?? -1}_${item.upload ?? -1}_${item.download ?? -1}`)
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
}
