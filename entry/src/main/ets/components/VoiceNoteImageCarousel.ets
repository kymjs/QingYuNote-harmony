import { fileUri } from '@kit.CoreFileKit'
import { CachedNetworkImage } from './CachedNetworkImage'
import { ImageCacheService } from '../services/ImageCacheService'
import { AppContextHolder } from '../services/AppContextHolder'
import { normalizeMarkdownImageDestination } from '../common/utils/MarkdownImageDestination'

@Component
export struct VoiceNoteImageCarousel {
  @Prop sources: string[] = []
  @Prop filesDir: string = ''
  @Prop carouselHeight: number = 220
  onImageTap: (index: number) => void = (_index: number) => {
  }
  @State currentIndex: number = 0
  private swiperController: SwiperController = new SwiperController()

  private resolveLocalAbsPath(src: string): string {
    const normalized = normalizeMarkdownImageDestination(src)
    if (normalized.length === 0) {
      return ''
    }
    const lower = normalized.toLowerCase()
    if (lower.startsWith('http://') || lower.startsWith('https://') || lower.startsWith('data:')) {
      return normalized
    }
    if (normalized.startsWith('/')) {
      return normalized
    }
    let base = this.filesDir
    if (base.length === 0) {
      try {
        base = AppContextHolder.getContext().filesDir
      } catch (_e) {
        base = ''
      }
    }
    return base.length > 0 ? `${base}/${normalized}` : normalized
  }

  private resolveImageSrc(src: string): string {
    const normalized = normalizeMarkdownImageDestination(src)
    if (normalized.length === 0) {
      return ''
    }
    const lower = normalized.toLowerCase()
    if (lower.startsWith('http://') || lower.startsWith('https://') || lower.startsWith('data:')) {
      return normalized
    }
    const abs = this.resolveLocalAbsPath(normalized)
    return abs.length > 0 ? fileUri.getUriFromPath(abs) : ''
  }

  build() {
    Column() {
      if (this.sources.length > 0) {
        Stack({ alignContent: Alignment.Bottom }) {
          Swiper(this.swiperController) {
            ForEach(this.sources, (src: string, index: number) => {
              Stack() {
                if (ImageCacheService.isNetworkImageUrl(src)) {
                  CachedNetworkImage({
                    url: src,
                    imageWidth: '100%',
                    imageHeight: this.carouselHeight,
                    objectFit: ImageFit.Cover
                  })
                } else {
                  Image(this.resolveImageSrc(src))
                    .width('100%')
                    .height(this.carouselHeight)
                    .objectFit(ImageFit.Cover)
                }
              }
              .width('100%')
              .height(this.carouselHeight)
              .onClick((): void => {
                this.onImageTap(index)
              })
            }, (src: string, index: number) => `voice_cover_${index}_${src}`)
          }
          .index(this.currentIndex)
          .indicator(false)
          .loop(false)
          .width('100%')
          .height(this.carouselHeight)
          .onChange((index: number): void => {
            this.currentIndex = index
          })

          if (this.sources.length > 1) {
            Row({ space: 6 }) {
              ForEach(this.sources, (_src: string, index: number) => {
                Column()
                  .width(this.currentIndex === index ? 14 : 6)
                  .height(6)
                  .borderRadius(99)
                  .backgroundColor(this.currentIndex === index ? Color.White : '#8CFFFFFF')
              }, (_src: string, index: number) => `voice_cover_dot_${index}_${this.currentIndex === index ? 1 : 0}`)
            }
            .margin({ bottom: 10 })
          }
        }
        .width('100%')
        .height(this.carouselHeight)
        .borderRadius(12)
        .clip(true)
        .margin({ bottom: 12 })
      }
    }
    .width('100%')
  }
}
