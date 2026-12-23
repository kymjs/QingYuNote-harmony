import { common } from '@kit.AbilityKit'
import { promptAction, SymbolGlyphModifier } from '@kit.ArkUI'
import { NOTE_TYPE_FLOWCHART } from '../common/model/FlowchartGraph'
import { PlazaShareDetail, formatPlazaSharedAt, plazaDetailFromJson } from '../common/model/PlazaShare'
import { NoteStateCodec } from '../common/utils/NoteStateCodec'
import { ensureAiMembershipAccess } from '../common/utils/AiMembershipGateNavigation'
import { navigateToFlowchart } from '../common/utils/FlowchartNavigation'
import { navigateToNoteEdit } from '../common/utils/NoteEditNavigation'
import { shareHyperlink } from '../common/utils/NoteEditShareHelper'
import { collectShareCardCdnImageUrlsFromAssetsJson } from '../common/utils/NoteWebShareCardUrl'
import { CachedNetworkImage } from '../components/CachedNetworkImage'
import { MermaidPreview } from '../components/MermaidPreview'
import { LocaleService } from '../services/LocaleService'
import { NoteApiClient } from '../services/NoteApiClient'
import { PlazaService } from '../services/PlazaService'

@Entry
@Component
struct PlazaFlowchartPage {
  @State userId: number = 0
  @State noteId: string = ''
  @State detail: PlazaShareDetail | null = null
  @State mermaidSource: string = ''
  @State busy: boolean = false

  aboutToAppear(): void {
    const params = this.getUIContext().getRouter().getParams() as Record<string, Object>
    this.userId = Number(params?.userId ?? 0)
    this.noteId = `${params?.noteId ?? ''}`
    void this.load()
  }

  private async load(): Promise<void> {
    const obj = await NoteApiClient.getInstance().getPlazaShareDetailJson(this.userId, this.noteId)
    if (obj === null) {
      return
    }
    const detail = plazaDetailFromJson(obj as Record<string, Object>)
    this.detail = detail
    const visible = NoteStateCodec.stripStateBlock(detail.contentMd)
    const start = visible.indexOf('```mermaid')
    if (start >= 0) {
      const bodyStart = visible.indexOf('\n', start)
      const end = visible.indexOf('```', bodyStart + 1)
      this.mermaidSource = bodyStart >= 0 && end > bodyStart ? visible.substring(bodyStart + 1, end).trim() : visible
    } else {
      this.mermaidSource = visible
    }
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
    this.busy = true
    const result = await PlazaService.getInstance().repostToLocal(detail)
    this.busy = false
    if (result.error.length > 0 || result.note === null) {
      promptAction.showToast({
        message: result.error.length > 0 ? result.error : LocaleService.loc('转存失败，请重试', 'Save failed, please retry', '保存に失敗しました')
      })
      return
    }
    if (result.note.type_ === NOTE_TYPE_FLOWCHART) {
      await navigateToFlowchart(this.getUIContext(), { noteId: result.note.id })
    } else {
      await navigateToNoteEdit(this.getUIContext(), { noteId: result.note.id })
    }
  }

  build() {
    Column() {
      Row() {
        Text(this.detail !== null && this.detail.title.length > 0 ? this.detail.title :
          LocaleService.loc('笔记广场', 'Notes plaza', 'ノート広場'))
          .layoutWeight(1)
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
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

      if (this.detail !== null) {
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
        .padding({ left: 16, right: 16 })
      }

      MermaidPreview({ source: this.mermaidSource, interactive: true })
        .layoutWeight(1)
        .width('100%')
    }
    .width('100%')
    .height('100%')
  }
}
