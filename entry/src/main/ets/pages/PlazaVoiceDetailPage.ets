import { common } from '@kit.AbilityKit'
import { pasteboard } from '@kit.BasicServicesKit'
import { promptAction, SymbolGlyphModifier } from '@kit.ArkUI'
import { NOTE_TYPE_FLOWCHART } from '../common/model/FlowchartGraph'
import { PlazaShareDetail, formatPlazaSharedAt, plazaDetailFromJson } from '../common/model/PlazaShare'
import { AudioWaveEnvelope } from '../common/utils/AudioWaveEnvelope'
import { MarkdownUtils } from '../common/utils/MarkdownUtils'
import { NoteImageGalleryUtils } from '../common/utils/NoteImageGalleryUtils'
import { NoteStateCodec } from '../common/utils/NoteStateCodec'
import { ensureAiMembershipAccess } from '../common/utils/AiMembershipGateNavigation'
import { navigateToFlowchart } from '../common/utils/FlowchartNavigation'
import { navigateToNoteEdit } from '../common/utils/NoteEditNavigation'
import { shareHyperlink } from '../common/utils/NoteEditShareHelper'
import { collectShareCardCdnImageUrlsFromAssetsJson } from '../common/utils/NoteWebShareCardUrl'
import { resolvePlazaVoiceSegments } from '../common/utils/PlazaVoiceSegments'
import { VoiceSegmentSplitter, VoiceTranscriptSegment } from '../common/utils/VoiceSegmentSplitter'
import { CachedNetworkImage } from '../components/CachedNetworkImage'
import { VoiceNoteImageCarousel } from '../components/VoiceNoteImageCarousel'
import { AppContextHolder } from '../services/AppContextHolder'
import { AudioPlaybackService } from '../services/AudioPlaybackService'
import { LocaleService } from '../services/LocaleService'
import { NoteApiClient } from '../services/NoteApiClient'
import { PlazaService } from '../services/PlazaService'
import { NoteEditMarkdownBlocksView } from './NoteEditMarkdownBlocksView'

interface TranscriptRowAnchor {
  x: number
  y: number
  width: number
  height: number
}

@Entry
@Component
struct PlazaVoiceDetailPage {
  @State userId: number = 0
  @State noteId: string = ''
  @State loading: boolean = true
  @State errorText: string = ''
  @State detail: PlazaShareDetail | null = null
  @State content: string = ''
  @State summary: string = ''
  @State segmentsJson: string = ''
  @State renderSegs: VoiceTranscriptSegment[] = []
  @State audioUrl: string = ''
  @State filesDirCache: string = ''
  @State audioLoading: boolean = true
  @State audioFailed: boolean = false
  @State playing: boolean = false
  @State playbackCompleted: boolean = false
  @State positionMs: number = 0
  @State durationMs: number = 0
  @State waveBars: number[] = []
  @State waveVisualTick: number = 0
  @State contentTabIndex: number = 0
  /** 外层 Scroll 视口高；TabBar 高；吸顶后 Swiper = viewport - tabBar。 */
  @State scrollViewportH: number = 0
  @State tabBarH: number = 48
  @State stickyHeaderH: number = 0
  /** 笔记标题块高度，用于顶栏标题滚动淡入。 */
  @State titleBlockH: number = 48
  /** 顶栏标题透明度：0 展示分享人信息，1 展示笔记标题。 */
  @State toolbarTitleOpacity: number = 0
  @State coverImages: string[] = []
  @State coverBlockH: number = 0
  @State transcriptMenuVisible: boolean = false
  @State transcriptMenuIndex: number = -1
  @State transcriptMenuX: number = 0
  @State transcriptMenuY: number = 0
  @State pageWidth: number = 0
  @State pageHeight: number = 0
  @State previewImage: string = ''
  @State busy: boolean = false

  private playbackService: AudioPlaybackService = AudioPlaybackService.getInstance()
  private parsedEnvelope: number[] = []
  private waveEnvelope: number[] = []
  private wavePhase: number = 0
  private waveTimer: number = -1
  private transcriptRowAnchors: Map<number, TranscriptRowAnchor> = new Map()
  private swiperController: SwiperController = new SwiperController()
  private outerScroller: Scroller = new Scroller()
  private lastOuterOffsetY: number = 0

  private swiperContentHeight(): number {
    const tabH = this.tabBarH > 0 ? this.tabBarH : 48
    const h = this.scrollViewportH - tabH
    return h > 120 ? h : 280
  }

  private transcriptListHeight(): number {
    return this.scrollViewportH > 120 ? this.scrollViewportH : 280
  }

  private noteTitleText(): string {
    return this.detail !== null ? this.detail.title.trim() : ''
  }

  /** sticky 顶 padding 8 之后标题开始滑出；按标题高度线性映射透明度。 */
  private updateToolbarTitleOpacity(scrollY: number): void {
    if (this.noteTitleText().length === 0) {
      if (this.toolbarTitleOpacity !== 0) {
        this.toolbarTitleOpacity = 0
      }
      return
    }
    const fadeStart = 8 + this.coverBlockH
    const h = Math.max(1, this.titleBlockH)
    let opacity = (scrollY - fadeStart) / h
    if (opacity < 0) {
      opacity = 0
    } else if (opacity > 1) {
      opacity = 1
    }
    if (Math.abs(opacity - this.toolbarTitleOpacity) < 0.01) {
      return
    }
    this.toolbarTitleOpacity = opacity
  }

  private onOuterScroll(): void {
    const y = this.outerScroller.currentOffset().yOffset
    this.lastOuterOffsetY = y
    this.updateToolbarTitleOpacity(y)
  }

  private openCoverImageGallery(index: number): void {
    if (this.coverImages.length === 0) {
      return
    }
    try {
      this.getUIContext().getRouter().pushUrl({
        url: 'pages/NoteImageGallery',
        params: {
          imagesJson: JSON.stringify(this.coverImages),
          initialIndex: index >= 0 ? index : 0,
          filesDir: this.filesDirCache
        }
      })
    } catch (_e) {
    }
  }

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
    this.clearWaveTimer()
    void this.playbackService.stopPlayback()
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
    this.detail = detail
    this.content = NoteStateCodec.stripStateBlock(detail.contentMd).trim()
    this.coverImages = NoteImageGalleryUtils.collectPlazaVoiceImageSources(
      this.content,
      detail.assetsJson
    )
    if (this.coverImages.length === 0) {
      this.coverBlockH = 0
    }
    this.summary = detail.payloadField('voice_summary')
    this.segmentsJson = detail.payloadField('voice_segments_json')
    this.audioUrl = detail.payloadField('audio_url')
    this.refreshSegments()
    await this.initPlayer()
  }

  private refreshSegments(): void {
    this.renderSegs = resolvePlazaVoiceSegments(this.content, this.segmentsJson, this.durationMs)
  }

  private storedSegments(): VoiceTranscriptSegment[] {
    return VoiceSegmentSplitter.decodeJson(this.segmentsJson)
  }

  private showTimestamps(): boolean {
    return this.storedSegments().length > 0 ||
      (this.durationMs > VoiceSegmentSplitter.minDurationMsForSlices && this.renderSegs.length > 1)
  }

  private async initPlayer(): Promise<void> {
    if (this.audioUrl.length === 0) {
      this.audioLoading = false
      this.audioFailed = true
      return
    }
    this.audioLoading = true
    this.audioFailed = false
    this.playbackCompleted = false
    this.playing = false
    this.positionMs = 0
    this.parsedEnvelope = []
    this.waveEnvelope = []
    this.waveBars = []
    this.clearWaveTimer()
    this.playbackService.setCallbacks(
      (position: number, duration: number): void => {
        this.positionMs = position
        if (duration !== this.durationMs) {
          this.durationMs = duration
          this.refreshSegments()
        }
        this.applyEnvelopeForCurrentDuration()
      },
      (isPlaying: boolean, completed: boolean): void => {
        this.playing = isPlaying
        this.playbackCompleted = completed
        if (completed && this.durationMs > 0) {
          this.positionMs = this.durationMs
        }
        if (isPlaying) {
          this.startWaveTimer()
        } else {
          this.clearWaveTimer()
          this.syncWaveBars()
        }
      }
    )
    try {
      const local = await PlazaService.getInstance().downloadPreviewAudio(
        this.audioUrl,
        `${this.userId}_${this.noteId}`
      )
      await this.playbackService.load(local)
      const parsed = AudioWaveEnvelope.extractFromFile(local)
      this.parsedEnvelope = parsed !== null ? parsed : []
      this.durationMs = this.playbackService.getDurationMs()
      this.refreshSegments()
      this.waveEnvelope = this.displayEnvelopeForDuration(
        this.parsedEnvelope.length > 0 ? this.parsedEnvelope : null,
        this.durationMs
      )
      this.syncWaveBars()
      this.audioLoading = false
      this.audioFailed = false
    } catch (_e) {
      this.audioLoading = false
      this.audioFailed = true
    }
  }

  private displayEnvelopeForDuration(parsed: number[] | null, durationMs: number): number[] {
    if (parsed === null || parsed.length === 0) {
      return []
    }
    if (durationMs > 60 * 1000) {
      return []
    }
    return parsed
  }

  private applyEnvelopeForCurrentDuration(): void {
    if (this.parsedEnvelope.length === 0) {
      return
    }
    const next = this.displayEnvelopeForDuration(this.parsedEnvelope, this.durationMs)
    if (next.length === this.waveEnvelope.length) {
      return
    }
    this.waveEnvelope = next
    this.syncWaveBars()
    if (this.playing) {
      if (this.waveEnvelope.length === 0) {
        this.startWaveTimer()
      } else {
        this.clearWaveTimer()
      }
    }
  }

  private clearWaveTimer(): void {
    if (this.waveTimer >= 0) {
      clearInterval(this.waveTimer)
      this.waveTimer = -1
    }
  }

  private startWaveTimer(): void {
    this.clearWaveTimer()
    if (this.waveEnvelope.length > 0) {
      return
    }
    this.waveTimer = setInterval((): void => {
      if (this.playing && this.waveEnvelope.length === 0) {
        this.wavePhase = this.wavePhase + 0.05
        this.syncWaveBars()
      }
    }, 50)
  }

  private syncWaveBars(): void {
    this.waveBars = this.waveAmplitudes()
    this.waveVisualTick = this.waveVisualTick + 1
  }

  private waveNoise(x: number, y: number): number {
    const v = Math.sin(x * 12.9898 + y * 78.233) * 43758.5453
    return v - Math.floor(v)
  }

  private waveAmplitudes(): number[] {
    if (this.waveEnvelope.length > 0) {
      return this.waveEnvelope
    }
    const count = AudioWaveEnvelope.barCount
    const result: number[] = []
    const t = this.wavePhase
    for (let i = 0; i < count; i++) {
      const base = Math.min(0.95, Math.max(0.12, 0.22 + this.waveNoise(i * 1.7, 0.37) * 0.7))
      if (!this.playing) {
        result.push(base)
      } else {
        const wobble =
          0.10 * Math.sin(t * Math.PI * 2 * 3.0 + i * 0.45) +
          0.05 * Math.sin(t * Math.PI * 2 * 1.5 + i * 1.1)
        result.push(Math.min(1.0, Math.max(0.12, base + wobble)))
      }
    }
    return result
  }

  private playbackProgress(): number {
    if (this.playbackCompleted) {
      return 1.0
    }
    if (this.durationMs <= 0) {
      return 0.0
    }
    return Math.min(1.0, Math.max(0.0, this.positionMs / this.durationMs))
  }

  private formatClock(ms: number): string {
    const totalSec = Math.max(0, Math.floor(ms / 1000))
    const m = Math.floor(totalSec / 60).toString().padStart(2, '0')
    const s = (totalSec % 60).toString().padStart(2, '0')
    return `${m}:${s}`
  }

  private playerTimeLabel(): string {
    if (this.shouldHighlightActiveSegment()) {
      return `${this.formatClock(this.positionMs)} / ${this.formatClock(this.durationMs)}`
    }
    return this.formatClock(this.durationMs)
  }

  private shouldHighlightActiveSegment(): boolean {
    return !this.playbackCompleted && (this.playing || this.positionMs > 0)
  }

  private activeSegmentIndex(): number {
    const segs = this.renderSegs
    if (segs.length === 0) {
      return -1
    }
    let active = 0
    for (let i = 0; i < segs.length; i++) {
      if (segs[i].startMs <= this.positionMs) {
        active = i
      } else {
        break
      }
    }
    return active
  }

  private highlightedSegmentIndex(): number {
    if (!this.shouldHighlightActiveSegment()) {
      return -1
    }
    return this.activeSegmentIndex()
  }

  private togglePlay(): void {
    if (this.audioLoading || this.audioFailed) {
      return
    }
    if (!this.playing && this.playbackCompleted) {
      this.playbackCompleted = false
      this.positionMs = 0
      void this.playbackService.seekTo(0).then((): void => {
        this.playing = true
        void this.playbackService.play().catch((): void => {
          this.playing = false
        })
      })
      return
    }
    const targetPlaying = !this.playing
    this.playing = targetPlaying
    void this.playbackService.setPlaying(targetPlaying).catch((): void => {
      this.playing = !targetPlaying
    })
  }

  private playFromSegment(segment: VoiceTranscriptSegment): void {
    this.closeTranscriptMenu()
    if (this.audioLoading || this.audioFailed) {
      return
    }
    void this.playbackService.seekTo(segment.startMs).then((): void => {
      this.playbackCompleted = false
      this.playing = true
      void this.playbackService.play()
    })
  }

  private closeTranscriptMenu(): void {
    this.transcriptMenuVisible = false
    this.transcriptMenuIndex = -1
  }

  private transcriptMenuTarget(): VoiceTranscriptSegment | null {
    if (!this.transcriptMenuVisible || this.transcriptMenuIndex < 0) {
      return null
    }
    const segs = this.renderSegs
    if (this.transcriptMenuIndex >= segs.length) {
      return null
    }
    return segs[this.transcriptMenuIndex]
  }

  private showTranscriptMenu(index: number): void {
    const menuWidth = 200
    const menuHeight = 62
    const anchor = this.transcriptRowAnchors.get(index)
    const fallbackX = Math.max(12, (this.pageWidth - menuWidth) / 2)
    const fallbackY = Math.max(72, this.pageHeight * 0.24)
    this.transcriptMenuIndex = index
    this.transcriptMenuVisible = true
    this.transcriptMenuX = anchor
      ? Math.max(12, Math.min(anchor.x + (anchor.width - menuWidth) / 2, this.pageWidth - menuWidth - 12))
      : fallbackX
    this.transcriptMenuY = anchor
      ? Math.max(12, Math.min(anchor.y - menuHeight - 16, this.pageHeight - menuHeight - 18))
      : fallbackY
  }

  private recordTranscriptRowAnchor(index: number, area: Area): void {
    const width = Number.parseFloat(`${area.width}`)
    const height = Number.parseFloat(`${area.height}`)
    if (width <= 0 || height <= 0) {
      return
    }
    const globalX = Number.parseFloat(`${area.globalPosition?.x ?? Number.NaN}`)
    const globalY = Number.parseFloat(`${area.globalPosition?.y ?? Number.NaN}`)
    const localX = Number.parseFloat(`${area.position?.x ?? 0}`) || 0
    const localY = Number.parseFloat(`${area.position?.y ?? 0}`) || 0
    const anchor: TranscriptRowAnchor = {
      x: Number.isFinite(globalX) ? globalX : 16 + localX,
      y: Number.isFinite(globalY) ? globalY : localY,
      width: width,
      height: height
    }
    this.transcriptRowAnchors.set(index, anchor)
  }

  private async copyTranscriptSegment(text: string): Promise<void> {
    const trimmed = text.trim()
    if (trimmed.length === 0) {
      return
    }
    try {
      const pasteData = pasteboard.createPlainTextData(trimmed)
      const systemPasteboard = pasteboard.getSystemPasteboard()
      await systemPasteboard.setData(pasteData)
      promptAction.showToast({
        message: LocaleService.loc('已复制', 'Copied', 'コピーしました')
      })
    } catch (_e) {
      promptAction.showToast({
        message: LocaleService.loc('复制失败', 'Copy failed', 'コピーに失敗しました')
      })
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
    if (detail === null || detail.isAuthor || this.busy) {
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
        message: result.error.length > 0 ? result.error :
          LocaleService.loc('转存失败，请重试', 'Save failed, please retry', '保存に失敗しました')
      })
      return
    }
    detail.reposted = true
    this.detail = detail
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

  @Builder
  private buildPlayer() {
    if (this.audioLoading) {
      Row() {
        LoadingProgress()
          .width(24)
          .height(24)
      }
      .width('100%')
      .padding({ top: 20, bottom: 20 })
      .justifyContent(FlexAlign.Center)
    } else if (this.audioFailed) {
      Row({ space: 12 }) {
        Text(LocaleService.loc('音频加载失败', 'Failed to load audio', '音声の読み込みに失敗しました'))
          .fontSize(14)
          .fontColor($r('app.color.secondary_text'))
          .layoutWeight(1)
        Button(LocaleService.loc('重试', 'Retry', '再試行'))
          .type(ButtonType.Normal)
          .fontSize(13)
          .height(32)
          .backgroundColor(Color.Transparent)
          .fontColor($r('app.color.primary_text'))
          .border({ width: 1, color: $r('app.color.divider') })
          .borderRadius(8)
          .onClick((): void => {
            void this.initPlayer()
          })
      }
      .width('100%')
      .padding({ top: 12, bottom: 12 })
    } else {
      Row() {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph(this.playing ? $r('sys.symbol.pause') : $r('sys.symbol.play'))
            .fontSize(22)
            .fontColor([Color.White])
            .margin({ left: this.playing ? 0 : 2 })
        }
        .width(40)
        .height(40)
        .backgroundColor($r('app.color.accent'))
        .onClick((): void => {
          this.togglePlay()
        })

        Blank().width(10)

        Row({ space: 2 }) {
          ForEach(this.waveBars, (amp: number, index: number) => {
            Column()
              .width(3)
              .height(Math.max(6, amp * 32))
              .backgroundColor(((index + 0.5) / 48.0) <= this.playbackProgress()
                ? $r('app.color.accent')
                : '#FFD1D5DB')
              .borderRadius(2)
          }, (_: number, index: number) => `wave_bar_${index}_${this.waveVisualTick}`)
        }
        .layoutWeight(1)
        .height(32)
        .justifyContent(FlexAlign.SpaceBetween)
        .alignItems(VerticalAlign.Center)

        Blank().width(10)

        Text(this.playerTimeLabel())
          .fontSize(13)
          .fontColor($r('app.color.secondary_text'))
      }
      .width('100%')
      .padding({
        left: 12,
        right: 12,
        top: 10,
        bottom: 10
      })
      .backgroundColor($r('app.color.voice_player_bar'))
      .border({ width: 1, color: $r('app.color.voice_player_bar_border') })
      .borderRadius(14)
      .margin({ top: 16 })
      .alignItems(VerticalAlign.Center)
    }
  }

  @Builder
  private buildSegmentItem(segment: VoiceTranscriptSegment, index: number) {
    Row() {
      if (this.showTimestamps()) {
        Text(this.formatClock(segment.startMs))
          .fontSize(12)
          .fontColor($r('app.color.secondary_text'))
          .width(48)
      }
      Column() {
        NoteEditMarkdownBlocksView({
          blocks: MarkdownUtils.parseBlocks(segment.text),
          filesDirCache: this.filesDirCache,
          forceAccentText: this.highlightedSegmentIndex() === index,
          onLinkToast: (href: string): void => {
            promptAction.showToast({ message: href })
          },
          onCheckboxToggle: (_lineIndex: number, _checked: boolean): void => {
          },
          onImageTap: (src: string): void => {
            this.previewImage = src
          }
        })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ top: 8, bottom: 8 })
    .onAreaChange((_: Area, area: Area): void => {
      this.recordTranscriptRowAnchor(index, area)
    })
    .priorityGesture(
      LongPressGesture({ repeat: false, duration: 450 })
        .onAction((): void => {
          this.showTranscriptMenu(index)
        })
    )
  }

  @Builder
  private buildAuthorInfo() {
    Row({ space: 10 }) {
      if (this.detail !== null && this.detail.authorAvatarUrl.length > 0) {
        CachedNetworkImage({
          url: this.detail.authorAvatarUrl,
          imageWidth: 36,
          imageHeight: 36,
          imageBorderRadius: 18,
          objectFit: ImageFit.Cover
        })
      }
      Column() {
        Text(this.detail !== null ? this.detail.authorName : '')
          .fontWeight(FontWeight.Medium)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.detail !== null ?
          `${formatPlazaSharedAt(this.detail.sharedAt)}  ·  ${LocaleService.loc('阅读', 'Views', '閲覧')} ${this.detail.viewCount}` :
          '')
          .fontSize(12)
          .fontColor($r('app.color.secondary_text'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
  }

  @Builder
  private buildStickyHeaderBlock() {
    Column() {
      if (this.coverImages.length > 0) {
        Column() {
          VoiceNoteImageCarousel({
            sources: this.coverImages,
            filesDir: this.filesDirCache,
            onImageTap: (index: number): void => {
              this.openCoverImageGallery(index)
            }
          })
        }
        .width('100%')
        .onAreaChange((_: Area, area: Area) => {
          const h = Number.parseFloat(`${area.height}`) || 0
          if (h > 0 && Math.abs(h - this.coverBlockH) >= 1) {
            this.coverBlockH = h
            this.updateToolbarTitleOpacity(this.lastOuterOffsetY)
          }
        })
      }
      if (this.noteTitleText().length > 0) {
        Text(this.noteTitleText())
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .width('100%')
          .onAreaChange((_oldArea: Area, area: Area): void => {
            const h = Number.parseFloat(`${area.height}`) || 48
            this.titleBlockH = h
            this.updateToolbarTitleOpacity(this.lastOuterOffsetY)
          })
      }

      this.buildPlayer()

      Row() {
        Text(`${LocaleService.loc('分享', 'Share', '共有')}: ${this.detail !== null ? formatPlazaSharedAt(this.detail.sharedAt) : ''}`)
          .fontSize(12)
          .fontColor($r('app.color.secondary_text'))
          .layoutWeight(1)
        Text(`${LocaleService.loc('时长', 'Duration', '長さ')} ${this.formatClock(this.durationMs)}`)
          .fontSize(12)
          .fontColor($r('app.color.secondary_text'))
      }
      .width('100%')
      .padding({ top: 10, bottom: 4 })
    }
    .width('100%')
    .padding({ top: 8 })
    .alignItems(HorizontalAlign.Start)
    .onAreaChange((_: Area, area: Area) => {
      const h = Number.parseFloat(`${area.height}`) || 0
      if (h > 0 && Math.abs(h - this.stickyHeaderH) >= 1) {
        this.stickyHeaderH = h
      }
    })
  }

  @Builder
  private buildTabBar() {
    Row() {
      Column() {
        Text(LocaleService.loc('音频内容', 'Audio content', '音声内容'))
          .fontSize(15)
          .fontWeight(this.contentTabIndex === 0 ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.contentTabIndex === 0 ? $r('app.color.accent') : $r('app.color.secondary_text'))
        Divider()
          .strokeWidth(this.contentTabIndex === 0 ? 2 : 0)
          .color($r('app.color.accent'))
          .margin({ top: 8 })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Center)
      .onClick((): void => {
        this.contentTabIndex = 0
        this.swiperController.changeIndex(0, true)
      })

      Column() {
        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.wand_and_stars'))
            .fontSize(14)
            .fontColor([$r('app.color.accent')])
          Text(LocaleService.loc('摘要', 'Summary', '要約'))
            .fontSize(15)
            .fontWeight(this.contentTabIndex === 1 ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.contentTabIndex === 1 ? $r('app.color.accent') : $r('app.color.secondary_text'))
        }
        Divider()
          .strokeWidth(this.contentTabIndex === 1 ? 2 : 0)
          .color($r('app.color.accent'))
          .margin({ top: 8 })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Center)
      .onClick((): void => {
        this.contentTabIndex = 1
        this.swiperController.changeIndex(1, true)
      })
    }
    .width('100%')
    .padding({ top: 4 })
    .backgroundColor($r('app.color.app_background'))
    .onAreaChange((_: Area, area: Area) => {
      const h = Number.parseFloat(`${area.height}`) || 0
      if (h > 0 && Math.abs(h - this.tabBarH) >= 1) {
        this.tabBarH = h
      }
    })
  }

  @Builder
  private buildTranscriptList() {
    List() {
      if (this.renderSegs.length === 0) {
        ListItem() {
          Text(this.content.length > 0 ? this.content :
            LocaleService.loc('暂无转写内容', 'No transcript yet', '文字起こしはまだありません'))
            .fontSize(15)
            .fontColor($r('app.color.primary_text'))
            .margin({ top: 16 })
        }
      } else {
        ForEach(this.renderSegs, (segment: VoiceTranscriptSegment, index: number) => {
          ListItem() {
            this.buildSegmentItem(segment, index)
          }
        }, (segment: VoiceTranscriptSegment, index: number) =>
          `seg_${index}_${segment.startMs}_${this.highlightedSegmentIndex() === index ? 1 : 0}`)
      }
      ListItem() {
        Column()
          .width('100%')
          .height(120)
      }
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .nestedScroll({
      scrollForward: NestedScrollMode.PARENT_FIRST,
      scrollBackward: NestedScrollMode.SELF_FIRST
    })
  }

  @Builder
  private buildTranscriptOnlyList() {
    List() {
      if (this.renderSegs.length === 0) {
        ListItem() {
          Text(this.content.length > 0 ? this.content :
            LocaleService.loc('暂无转写内容', 'No transcript yet', '文字起こしはまだありません'))
            .fontSize(15)
            .fontColor($r('app.color.primary_text'))
            .margin({ top: 16 })
        }
      } else {
        ForEach(this.renderSegs, (segment: VoiceTranscriptSegment, index: number) => {
          ListItem() {
            this.buildSegmentItem(segment, index)
          }
        }, (segment: VoiceTranscriptSegment, index: number) =>
          `seg_${index}_${segment.startMs}_${this.highlightedSegmentIndex() === index ? 1 : 0}`)
      }
      ListItem() {
        Column()
          .width('100%')
          .height(120)
      }
    }
    .width('100%')
    .height(this.transcriptListHeight())
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .nestedScroll({
      scrollForward: NestedScrollMode.PARENT_FIRST,
      scrollBackward: NestedScrollMode.SELF_FIRST
    })
  }

  @Builder
  private buildSummaryList() {
    List() {
      ListItem() {
        NoteEditMarkdownBlocksView({
          blocks: MarkdownUtils.parseBlocks(this.summary),
          filesDirCache: this.filesDirCache,
          onLinkToast: (href: string): void => {
            promptAction.showToast({ message: href })
          },
          onCheckboxToggle: (_lineIndex: number, _checked: boolean): void => {
          },
          onImageTap: (src: string): void => {
            this.previewImage = src
          }
        })
      }
      ListItem() {
        Column()
          .width('100%')
          .height(120)
      }
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .nestedScroll({
      scrollForward: NestedScrollMode.PARENT_FIRST,
      scrollBackward: NestedScrollMode.SELF_FIRST
    })
  }

  @Builder
  private buildTabbedContent() {
    // TabBar 自然高 + Swiper 固定高(viewport-tabBar)；头部滚尽后仅 Tab 吸顶。
    Column() {
      this.buildTabBar()
      Swiper(this.swiperController) {
        this.buildTranscriptList()
        this.buildSummaryList()
      }
      .index(this.contentTabIndex)
      .indicator(false)
      .loop(false)
      .width('100%')
      .height(this.swiperContentHeight())
      .onChange((index: number): void => {
        this.contentTabIndex = index
      })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private buildTranscriptMenuOverlay() {
    if (this.transcriptMenuVisible && this.transcriptMenuIndex >= 0) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#00000000')
        .onClick((): void => {
          this.closeTranscriptMenu()
        })
        .zIndex(1000)

      if (this.transcriptMenuTarget() !== null) {
        Column() {
          Row() {
            Text(LocaleService.loc('复制', 'Copy', 'コピー'))
              .fontSize(16)
              .fontColor(Color.White)
              .layoutWeight(1)
              .textAlign(TextAlign.Center)
              .padding({ top: 18, bottom: 18 })
              .onClick((): void => {
                const text = this.transcriptMenuTarget()?.text ?? ''
                this.closeTranscriptMenu()
                void this.copyTranscriptSegment(text)
              })
            Column()
              .width(1)
              .height(22)
              .backgroundColor('#29FFFFFF')
            Text(LocaleService.loc('听当前', 'Listen', 'ここを聴く'))
              .fontSize(16)
              .fontColor(Color.White)
              .layoutWeight(1)
              .textAlign(TextAlign.Center)
              .padding({ top: 18, bottom: 18 })
              .onClick((): void => {
                const target = this.transcriptMenuTarget()
                this.closeTranscriptMenu()
                if (target !== null) {
                  this.playFromSegment(target)
                }
              })
          }
          .width(200)
          .backgroundColor('#FF2B2B2D')
          .borderRadius(20)
          .border({ width: 1, color: '#10FFFFFF' })

          Column()
            .width(12)
            .height(12)
            .backgroundColor('#FF2B2B2D')
            .rotate({ angle: 45 })
            .margin({ top: -6 })
        }
        .position({ x: this.transcriptMenuX, y: this.transcriptMenuY })
        .zIndex(1001)
      }
    }
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column() {
        Row() {
          Stack({ alignContent: Alignment.Start }) {
            if (this.detail !== null) {
              Column() {
                this.buildAuthorInfo()
              }
              .width('100%')
              .opacity(1 - this.toolbarTitleOpacity)
            } else {
              Text(LocaleService.loc('笔记广场', 'Notes plaza', 'ノート広場'))
                .fontSize(18)
                .fontWeight(FontWeight.Bold)
                .maxLines(1)
            }
            if (this.noteTitleText().length > 0) {
              Text(this.noteTitleText())
                .fontSize(18)
                .fontWeight(FontWeight.Bold)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
                .opacity(this.toolbarTitleOpacity)
            }
          }
          .layoutWeight(1)
          .alignContent(Alignment.Start)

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
          // 外层 Scroll 滚完 header(含 meta) 后 Tab 吸顶；Swiper 高=viewport-tabBar。
          Scroll(this.outerScroller) {
            Column() {
              this.buildStickyHeaderBlock()
              if (this.summary.length > 0) {
                this.buildTabbedContent()
              } else {
                this.buildTranscriptOnlyList()
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .justifyContent(FlexAlign.Start)
          }
          .align(Alignment.TopStart)
          .layoutWeight(1)
          .width('100%')
          .padding({ left: 16, right: 16 })
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .onAreaChange((_: Area, area: Area) => {
            const h = Number.parseFloat(`${area.height}`) || 0
            if (h > 0 && Math.abs(h - this.scrollViewportH) >= 1) {
              this.scrollViewportH = h
            }
          })
          .onDidScroll((_scrollOffset: number, _scrollState: ScrollState): void => {
            this.onOuterScroll()
          })
          .onScrollStop((): void => {
            this.onOuterScroll()
          })
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor($r('app.color.app_background'))
      .onAreaChange((_: Area, area: Area): void => {
        this.pageWidth = Number.parseFloat(`${area.width}`) || 0
        this.pageHeight = Number.parseFloat(`${area.height}`) || 0
      })

      this.buildTranscriptMenuOverlay()

      if (this.previewImage.length > 0) {
        Column() {
          CachedNetworkImage({
            url: this.previewImage,
            imageWidth: 320,
            imageHeight: 420,
            objectFit: ImageFit.Contain
          })
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .backgroundColor('#CC000000')
        .onClick(() => {
          this.previewImage = ''
        })
      }
    }
    .width('100%')
    .height('100%')
  }
}
