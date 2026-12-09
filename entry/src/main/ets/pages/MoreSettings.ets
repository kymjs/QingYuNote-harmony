import { AppContextHolder } from '../services/AppContextHolder'
import { LocaleService, APP_LOCALE_REVISION_KEY } from '../services/LocaleService'
import { PreferencesService } from '../services/PreferencesService'
import { NoteApiClient, ProfileBody } from '../services/NoteApiClient'
import { PageCloseGuard } from '../common/utils/PageCloseGuard'
import { Logger } from '../common/utils/Logger'
import { SyncConstants } from '../common/constants/SyncConstants'
import {
  NoteSettingsChangedEventPayload
} from '../services/NoteSettingsService'
import {
  enforceNoteEncryptionEnabledIfNonMember,
  isQingyuMemberProfile
} from '../common/utils/NoteEncryptionMembership'

@Entry
@Component
struct MoreSettings {
  @StorageProp(APP_LOCALE_REVISION_KEY) @Watch('onLocaleChanged') localeRevision: number = 0
  @State noteEncryptionEnabled: boolean = true
  @State isMember: boolean = false
  @State ready: boolean = false
  @State busy: boolean = false
  private closeGuard = new PageCloseGuard()
  private onNoteSettingsChanged = (_payload: NoteSettingsChangedEventPayload): void => {
    void this.reloadEncryption()
  }

  aboutToAppear(): void {
    const hub = AppContextHolder.tryGetContext()?.eventHub
    if (hub) {
      try {
        hub.on(SyncConstants.noteSettingsChangedEvent, this.onNoteSettingsChanged)
      } catch (error) {
        Logger.warn('MoreSettings', `on noteSettingsChanged failed: ${JSON.stringify(error)}`)
      }
    }
    void this.load()
  }

  aboutToDisappear(): void {
    const hub = AppContextHolder.tryGetContext()?.eventHub
    if (hub) {
      try {
        hub.off(SyncConstants.noteSettingsChangedEvent, this.onNoteSettingsChanged)
      } catch (_) {
      }
    }
  }

  private handleToolbarBack(): void {
    this.closeGuard.runBack(() => {
      this.getUIContext().getRouter().back()
    }, 'MoreSettings')
  }

  onBackPress(): boolean {
    this.handleToolbarBack()
    return true
  }

  onLocaleChanged(): void {
    // 标题走 LocaleService.loc，revision 变化时重建文案。
  }

  private async ensureLoggedInOrRedirect(): Promise<boolean> {
    const prefs = PreferencesService.getInstance()
    const ctx = AppContextHolder.tryGetContext()
    if (ctx) {
      await prefs.init(ctx)
    }
    if (await prefs.isUserLoggedIn()) {
      return true
    }
    await prefs.clearLoginSession()
    try {
      await this.getUIContext().getRouter().replaceUrl({ url: 'pages/Login' })
    } catch (err) {
      Logger.warn('MoreSettings', `replace Login failed: ${JSON.stringify(err)}`)
    }
    return false
  }

  private async resolveProfile(): Promise<ProfileBody | null> {
    let profile: ProfileBody | null = null
    try {
      const cached = await PreferencesService.getInstance().getCachedUserProfile()
      if (cached !== null) {
        profile = cached as ProfileBody
      }
    } catch (_) {
    }
    try {
      const remote = await NoteApiClient.getInstance().fetchProfile()
      if (remote !== null) {
        profile = remote
      }
    } catch (_) {
    }
    return profile
  }

  private async load(): Promise<void> {
    if (!(await this.ensureLoggedInOrRedirect())) {
      return
    }
    const profile = await this.resolveProfile()
    await enforceNoteEncryptionEnabledIfNonMember(profile, false)
    const encryption = await PreferencesService.getInstance().getNoteEncryptionEnabled()
    this.isMember = isQingyuMemberProfile(profile)
    this.noteEncryptionEnabled = encryption
    this.ready = true
  }

  private async reloadEncryption(): Promise<void> {
    if (this.busy) {
      return
    }
    const encryption = await PreferencesService.getInstance().getNoteEncryptionEnabled()
    this.noteEncryptionEnabled = encryption
  }

  private async setEncryption(value: boolean): Promise<void> {
    if (this.busy || !this.ready || !this.isMember) {
      return
    }
    if (!(await this.ensureLoggedInOrRedirect())) {
      return
    }
    const previous = this.noteEncryptionEnabled
    this.noteEncryptionEnabled = value
    this.busy = true
    try {
      await PreferencesService.getInstance().setNoteEncryptionEnabled(value)
      if (!(await PreferencesService.getInstance().isUserLoggedIn())) {
        try {
          await this.getUIContext().getRouter().replaceUrl({ url: 'pages/Login' })
        } catch (err) {
          Logger.warn('MoreSettings', `post-policy Login redirect failed: ${JSON.stringify(err)}`)
        }
        return
      }
    } catch (error) {
      this.noteEncryptionEnabled = previous
      Logger.warn('MoreSettings', `setEncryption failed: ${JSON.stringify(error)}`)
    } finally {
      this.busy = false
    }
  }

  @Builder
  private encryptionRow() {
    Row() {
      Text(LocaleService.loc('开启笔记加密', 'Encrypt notes', 'ノートを暗号化する'))
        .fontSize($r('app.float.body_font_size'))
        .fontColor($r('app.color.primary_text'))
        .layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: this.noteEncryptionEnabled })
        .selectedColor($r('app.color.accent'))
        .enabled(this.ready && !this.busy)
        .onChange((isOn: boolean) => {
          if (isOn === this.noteEncryptionEnabled) {
            return
          }
          void this.setEncryption(isOn)
        })
    }
    .width('100%')
    .padding({
      left: 20,
      right: 16,
      top: 14,
      bottom: 14
    })
    .justifyContent(FlexAlign.SpaceBetween)
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Column() {
      Row() {
        Row() {
          SymbolGlyph($r('sys.symbol.arrow_left'))
            .fontSize(18)
            .fontColor([$r('app.color.primary_text')])
        }
        .height('100%')
        .padding({
          left: $r('app.float.toolbar_icon_button_padding_h'),
          right: $r('app.float.toolbar_icon_button_padding_h')
        })
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .backgroundColor($r('app.color.surface_muted'))
        .borderRadius($r('app.float.pill_radius'))
        .onClick(() => {
          this.handleToolbarBack()
        })

        Row() {
          Text(LocaleService.loc('更多设置', 'More settings', 'その他の設定'))
            .fontSize($r('app.float.title_font_size'))
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.primary_text'))
            .textAlign(TextAlign.Center)
        }
        .layoutWeight(1)
        .height('100%')
        .alignItems(VerticalAlign.Center)
        .justifyContent(FlexAlign.Start)
      }
      .width('100%')
      .height($r('app.float.toolbar_height'))
      .alignItems(VerticalAlign.Center)

      Scroll() {
        Column() {
          if (this.isMember) {
            Column({ space: 0 }) {
              this.encryptionRow()
            }
            .width('100%')
            .backgroundColor($r('app.color.card_background'))
            .borderRadius($r('app.float.card_radius'))
            .border({ width: 1, color: $r('app.color.card_border') })
            .shadow({
              radius: 20,
              color: $r('app.color.shadow_color'),
              offsetX: 0,
              offsetY: 4
            })
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
      .scrollBar(BarState.Off)
      .width('100%')
      .layoutWeight(1)
      .padding({ bottom: 15, top: 5 })
      .align(Alignment.TopStart)
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({
      left: 16,
      right: 16
    })
    .backgroundColor($r('app.color.app_background'))
  }
}
