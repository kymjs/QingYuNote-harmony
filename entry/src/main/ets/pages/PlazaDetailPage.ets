import { common } from '@kit.AbilityKit'
import { promptAction, SymbolGlyphModifier } from '@kit.ArkUI'
import { NOTE_TYPE_FLOWCHART } from '../common/model/FlowchartGraph'
import { PlazaShareDetail, formatPlazaSharedAt, plazaDetailFromJson } from '../common/model/PlazaShare'
import { MarkdownUtils } from '../common/utils/MarkdownUtils'
import { NoteImageGalleryUtils } from '../common/utils/NoteImageGalleryUtils'
import { NoteStateCodec } from '../common/utils/NoteStateCodec'
import { ensureAiMembershipAccess } from '../common/utils/AiMembershipGateNavigation'
import { navigateToFlowchart } from '../common/utils/FlowchartNavigation'
import { navigateToNoteEdit } from '../common/utils/NoteEditNavigation'
import { shareHyperlink } from '../common/utils/NoteEditShareHelper'
import { collectShareCardCdnImageUrlsFromAssetsJson } from '../common/utils/NoteWebShareCardUrl'
import { CachedNetworkImage } from '../components/CachedNetworkImage'
import { AppContextHolder } from '../services/AppContextHolder'
import { LocaleService } from '../services/LocaleService'
import { NoteApiClient } from '../services/NoteApiClient'
import { PlazaService } from '../services/PlazaService'
import { AudioPlaybackService } from '../services/AudioPlaybackService'
import { NoteEditMarkdownBlocksView } from './NoteEditMarkdownBlocksView'

@Entry
@Component
struct PlazaDetailPage {
  @State userId: number = 0
  @State noteId: string = ''
  @State loading: boolean = true
  @State errorText: string = ''
  @State detail: PlazaShareDetail | null = null
  @State visibleMd: string = ''
  @State audioUrl: string = ''
  @State voiceSummary: string = ''
  @State playing: boolean = false
  @State filesDirCache: string = ''

  aboutToAppear(): void {
    const params = this.getUIContext().getRouter().getParams() as Record<string, Object>
    this.userId = Number(params?.userId ?? 0)
    this.noteId = `${params?.noteId ?? ''}`
    try {
      this.filesDirCache = AppContextHolder.getContext().filesDir
    } catch (_e) {
      this.filesDirCache = ''
    }
    void this.load()
  }

  aboutToDisappear(): void {
    void AudioPlaybackService.getInstance().stopPlayback()
  }

  private async load(): Promise<void> {
    this.loading = true
    this.errorText = ''
    const obj = await NoteApiClient.getInstance().getPlazaShareDetailJson(this.userId, this.noteId)
    this.loading = false
    if (obj === null) {
      this.errorText = LocaleService.loc('分享不存在或已下架', 'Share not found or taken down', '共有が存在しないか非公開です')
      return
    }
    const detail = plazaDetailFromJson(obj as Record<string, Object>)
    if (detail.noteType === NOTE_TYPE_FLOWCHART) {
      await this.getUIContext().getRouter().replaceUrl({
        url: 'pages/PlazaFlowchartPage',
        params: { userId: detail.userId, noteId: detail.noteId }
      })
      return
    }
    if (detail.isAudioShare()) {
      await this.getUIContext().getRouter().replaceUrl({
        url: 'pages/PlazaVoiceDetailPage',
        params: { userId: detail.userId, noteId: detail.noteId }
      })
      return
    }
    this.detail = detail
    this.visibleMd = NoteStateCodec.stripStateBlock(detail.contentMd)
    try {
      const payload = JSON.parse(detail.payloadJson) as Record<string, Object>
      this.audioUrl = `${payload['audio_url'] ?? ''}`.trim()
      this.voiceSummary = `${payload['voice_summary'] ?? ''}`.trim()
    } catch (_e) {
      this.audioUrl = ''
      this.voiceSummary = ''
    }
  }

  private openShareImageGallery(tappedSrc: string): void {
    const sources = NoteImageGalleryUtils.collectImageSources(MarkdownUtils.parseBlocks(this.visibleMd))
    const trimmed = tappedSrc.trim()
    const gallerySources = sources.length > 0 ? sources : (trimmed.length > 0 ? [trimmed] : [])
    if (gallerySources.length === 0) {
      return
    }
    const initialIndex = trimmed.length > 0 ? gallerySources.indexOf(trimmed) : 0
    try {
      this.getUIContext().getRouter().pushUrl({
        url: 'pages/NoteImageGallery',
        params: {
          imagesJson: JSON.stringify(gallerySources),
          initialIndex: initialIndex >= 0 ? initialIndex : 0,
          filesDir: this.filesDirCache
        }
      })
    } catch (_e) {
    }
  }

  private async togglePlay(): Promise<void> {
    if (this.audioUrl.length === 0) {
      return
    }
    if (this.playing) {
      await AudioPlaybackService.getInstance().pause()
      this.playing = false
      return
    }
    const local = await PlazaService.getInstance().downloadPreviewAudio(this.audioUrl)
    await AudioPlaybackService.getInstance().load(local)
    await AudioPlaybackService.getInstance().play()
    this.playing = true
  }

  private buildMoreMenuItems(): Array<MenuElement> {
    return [
      {
        value: LocaleService.loc('转存到笔记', 'Save to notes', 'ノートに保存'),
        symbolIcon: new SymbolGlyphModifier($r('sys.symbol.doc_text')),
        action: (): void => {
          void this.repost()
        }
      },
      {
        value: LocaleService.loc('分享', 'Share', '共有'),
        symbolIcon: new SymbolGlyphModifier($r('sys.symbol.share')),
        action: (): void => {
          void this.shareAuthorLink()
        }
      }
    ]
  }

  private async shareAuthorLink(): Promise<void> {
    const detail = this.detail
    if (detail === null) {
      return
    }
    const url = detail.authorShareUrl()
    if (url.length === 0) {
      promptAction.showToast({
        message: LocaleService.loc('分享失败', 'Share failed', '共有に失敗しました')
      })
      return
    }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext
    const ok = await shareHyperlink(
      context,
      url,
      detail.title,
      collectShareCardCdnImageUrlsFromAssetsJson(detail.assetsJson, detail.contentMd)
    )
    if (!ok) {
      promptAction.showToast({
        message: LocaleService.loc('分享失败', 'Share failed', '共有に失敗しました')
      })
    }
  }

  private async repost(): Promise<void> {
    const detail = this.detail
    if (detail === null || detail.isAuthor) {
      return
    }
    if (detail.reposted) {
      promptAction.showToast({ message: LocaleService.loc('已经转存过', 'Already saved', 'すでに保存済みです') })
      return
    }
    if (!(await ensureAiMembershipAccess(this.getUIContext()))) {
      return
    }
    const result = await PlazaService.getInstance().repostToLocal(detail)
    if (result.error.length > 0 || result.note === null) {
      promptAction.showToast({
        message: result.error.length > 0 ? result.error :
          LocaleService.loc('转存失败，请重试', 'Save failed, please retry', '保存に失敗しました')
      })
      return
    }
    if (result.note.audioId.trim().length > 0) {
      await this.getUIContext().getRouter().pushUrl({
        url: 'pages/VoiceNoteDetail',
        params: { noteId: result.note.id }
      })
    } else if (result.note.type_ === NOTE_TYPE_FLOWCHART) {
      await navigateToFlowchart(this.getUIContext(), { noteId: result.note.id })
    } else {
      await navigateToNoteEdit(this.getUIContext(), { noteId: result.note.id })
    }
  }

  build() {
    Stack() {
      Column() {
        Row() {
          Text(this.detail !== null && this.detail.title.length > 0 ? this.detail.title :
            LocaleService.loc('笔记广场', 'Notes plaza', 'ノート広場'))
            .layoutWeight(1)
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .maxLines(1)
          if (this.detail !== null && this.detail.isAuthor) {
            SymbolGlyph($r('sys.symbol.share'))
              .fontSize(20)
              .fontColor([$r('app.color.primary_text')])
              .onClick(() => {
                void this.shareAuthorLink()
              })
          } else if (this.detail !== null) {
            SymbolGlyph($r('sys.symbol.more'))
              .fontSize(20)
              .fontColor([$r('app.color.primary_text')])
              .bindMenu(this.buildMoreMenuItems())
          }
        }
        .width('100%')
        .padding(16)

        if (this.loading) {
          LoadingProgress().width(36).height(36).margin({ top: 80 })
        } else if (this.errorText.length > 0) {
          Text(this.errorText).margin({ top: 80 }).fontColor($r('app.color.secondary_text'))
        } else if (this.detail !== null) {
          Scroll() {
            Column({ space: 12 }) {
              Row({ space: 10 }) {
                if (this.detail.authorAvatarUrl.length > 0) {
                  CachedNetworkImage({
                    url: this.detail.authorAvatarUrl,
                    imageWidth: 36,
                    imageHeight: 36,
                    imageBorderRadius: 18,
                    objectFit: ImageFit.Cover
                  })
                }
                Column() {
                  Text(this.detail.authorName).fontWeight(FontWeight.Medium)
                  Text(`${formatPlazaSharedAt(this.detail.sharedAt)}  ·  ${LocaleService.loc('阅读', 'Views', '閲覧')} ${this.detail.viewCount}`)
                    .fontSize(12)
                    .fontColor($r('app.color.secondary_text'))
                }
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')

              if (this.audioUrl.length > 0) {
                Button(this.playing ?
                  LocaleService.loc('暂停', 'Pause', '一時停止') :
                  LocaleService.loc('播放', 'Play', '再生'))
                  .onClick(() => {
                    void this.togglePlay()
                  })
                if (this.voiceSummary.length > 0) {
                  Text(this.voiceSummary).fontSize(14)
                }
              }

              if (this.visibleMd.trim().length > 0) {
                NoteEditMarkdownBlocksView({
                  blocks: MarkdownUtils.parseBlocks(this.visibleMd),
                  filesDirCache: this.filesDirCache,
                  onLinkToast: (href: string): void => {
                    promptAction.showToast({ message: href })
                  },
                  onCheckboxToggle: (_lineIndex: number, _checked: boolean): void => {
                  },
                  onImageTap: (src: string): void => {
                    this.openShareImageGallery(src)
                  }
                })
              }
            }
            .padding(16)
            .alignItems(HorizontalAlign.Start)
          }
          .layoutWeight(1)
        }
      }
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.app_background'))
  }
}
