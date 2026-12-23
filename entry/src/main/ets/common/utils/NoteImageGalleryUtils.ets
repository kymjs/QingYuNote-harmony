import type { MarkdownBlock } from './MarkdownUtils'
import { MarkdownUtils } from './MarkdownUtils'

export class NoteImageGalleryUtils {
  /** 按文档顺序收集 Markdown 图片块 `language`（src）。 */
  static collectImageSources(blocks: MarkdownBlock[]): string[] {
    const sources: string[] = []
    for (const block of blocks) {
      if (block.type === 'image') {
        const src = block.language.trim()
        if (src.length > 0) {
          sources.push(src)
        }
      }
    }
    return sources
  }

  static uniqueImageSources(sources: string[]): string[] {
    const seen: Set<string> = new Set()
    const out: string[] = []
    for (const raw of sources) {
      const src = raw.trim()
      if (src.length === 0 || seen.has(src)) {
        continue
      }
      seen.add(src)
      out.push(src)
    }
    return out
  }

  static looksLikeAudioAssetUrl(url: string): boolean {
    const lower = url.toLowerCase()
    return lower.endsWith('.mp3') ||
      lower.endsWith('.wav') ||
      lower.endsWith('.m4a') ||
      lower.endsWith('.aac') ||
      lower.indexOf('.mp3?') >= 0 ||
      lower.indexOf('.wav?') >= 0 ||
      lower.indexOf('.m4a?') >= 0
  }

  /** 语音笔记封面图：正文 Markdown 图 + imageRefs。 */
  static collectVoiceNoteImageSources(content: string, imageRefs: string[]): string[] {
    const fromMd = NoteImageGalleryUtils.collectImageSources(MarkdownUtils.parseBlocks(content))
    const merged: string[] = []
    for (const src of fromMd) {
      merged.push(src)
    }
    for (const ref of imageRefs) {
      merged.push(ref)
    }
    return NoteImageGalleryUtils.uniqueImageSources(merged)
  }

  /** 广场语音笔记封面图：分享附件图 + 正文 Markdown 图。 */
  static collectPlazaVoiceImageSources(contentMd: string, assetsJson: string): string[] {
    const fromAssets: string[] = []
    try {
      const parsed = JSON.parse(assetsJson) as Array<Record<string, Object>>
      for (const asset of parsed) {
        const url = `${asset['url'] ?? ''}`.trim()
        if (url.length === 0 || NoteImageGalleryUtils.looksLikeAudioAssetUrl(url)) {
          continue
        }
        fromAssets.push(url)
      }
    } catch (_e) {
    }
    const fromMd = NoteImageGalleryUtils.collectImageSources(MarkdownUtils.parseBlocks(contentMd))
    const merged: string[] = []
    for (const src of fromAssets) {
      merged.push(src)
    }
    for (const src of fromMd) {
      merged.push(src)
    }
    return NoteImageGalleryUtils.uniqueImageSources(merged)
  }
}
