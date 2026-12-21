import { PlazaShareItem, plazaItemFromJson } from '../common/model/PlazaShare'
import { CachedNetworkImage } from '../components/CachedNetworkImage'
import { LocaleService } from '../services/LocaleService'
import { NoteApiClient } from '../services/NoteApiClient'

@Entry
@Component
struct PlazaListPage {
  @State loading: boolean = true
  @State errorText: string = ''
  @State items: PlazaShareItem[] = []

  aboutToAppear(): void {
    void this.load()
  }

  private async load(): Promise<void> {
    this.loading = true
    this.errorText = ''
    const obj = await NoteApiClient.getInstance().listPlazaSharesJson()
    this.loading = false
    if (obj === null) {
      this.errorText = LocaleService.loc('加载失败', 'Load failed', '読み込みに失敗しました')
      return
    }
    const rec = obj as Record<string, Object>
    const raw = rec['shares']
    const next: PlazaShareItem[] = []
    if (Array.isArray(raw)) {
      for (let i = 0; i < raw.length; i++) {
        next.push(plazaItemFromJson(raw[i] as Record<string, Object>))
      }
    }
    this.items = next
  }

  build() {
    Column() {
      Row() {
        Text(LocaleService.loc('笔记广场', 'Notes plaza', 'ノート広場'))
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.primary_text'))
      }
      .width('100%')
      .padding(16)

      if (this.loading && this.items.length === 0) {
        LoadingProgress().width(36).height(36).margin({ top: 80 })
      } else if (this.errorText.length > 0 && this.items.length === 0) {
        Column({ space: 12 }) {
          Text(this.errorText).fontColor($r('app.color.secondary_text'))
          Button(LocaleService.loc('重试', 'Retry', '再試行'))
            .onClick(() => {
              void this.load()
            })
        }
        .margin({ top: 80 })
      } else if (this.items.length === 0) {
        Text(LocaleService.loc('暂无分享', 'No shares yet', '共有はまだありません'))
          .fontColor($r('app.color.secondary_text'))
          .margin({ top: 80 })
      } else {
        Refresh({ refreshing: this.loading }) {
          List() {
            ForEach(this.items, (item: PlazaShareItem) => {
              ListItem() {
                Row({ space: 10 }) {
                  if (item.authorAvatarUrl.length > 0) {
                    CachedNetworkImage({
                      url: item.authorAvatarUrl,
                      imageWidth: 40,
                      imageHeight: 40,
                      imageBorderRadius: 20,
                      objectFit: ImageFit.Cover
                    })
                  }
                  Column({ space: 4 }) {
                    Text(item.title.length > 0 ? item.title : LocaleService.loc('无标题', 'Untitled', '無題'))
                      .fontSize(15)
                      .fontWeight(FontWeight.Medium)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(`${item.authorName}  ${item.excerpt}`)
                      .fontSize(12)
                      .fontColor($r('app.color.secondary_text'))
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                  if (item.thumbnailUrl.length > 0) {
                    CachedNetworkImage({
                      url: item.thumbnailUrl,
                      imageWidth: 52,
                      imageHeight: 40,
                      imageBorderRadius: 8,
                      objectFit: ImageFit.Cover
                    })
                  }
                }
                .width('100%')
                .padding({ left: 16, right: 16, top: 10, bottom: 10 })
                .onClick(() => {
                  void this.getUIContext().getRouter().pushUrl({
                    url: 'pages/PlazaDetailPage',
                    params: { userId: item.userId, noteId: item.noteId }
                  })
                })
              }
            }, (item: PlazaShareItem) => `${item.userId}-${item.noteId}`)
          }
          .width('100%')
          .layoutWeight(1)
        }
        .onRefreshing(() => {
          void this.load()
        })
        .layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.app_background'))
  }
}
