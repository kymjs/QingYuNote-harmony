import { SyncConstants } from '../constants/SyncConstants'

const IMAGE_DIR = 'qingyu-note-image'
const AUDIO_DIR = 'audio'
const HISTORY_DIR = 'qingyu-note-history'
const NOTES_DIR = 'notes'

/** 图片、音频、历史、流程图边车不跟着笔记目录走，正文引用保持指向这些固定目录。 */
export class NoteAssetPaths {
  static canonicalizeContent(content: string): string {
    return NoteAssetPaths.replaceHtmlImages(
      NoteAssetPaths.replaceMarkdownImages(content)
    )
  }

  static canonicalizeImageRefs(refs: string[]): string[] {
    const next: string[] = []
    for (let i = 0; i < refs.length; i++) {
      const canonical = NoteAssetPaths.canonicalAssetUrl(refs[i])
      next.push(canonical !== null ? canonical : refs[i])
    }
    return next
  }

  static canonicalizeAudioId(audioId: string): string {
    const trimmed = audioId.trim()
    if (trimmed.length === 0) {
      return trimmed
    }
    const canonical = NoteAssetPaths.canonicalAssetUrl(trimmed)
    const prefix = `${AUDIO_DIR}/`
    if (canonical !== null && canonical.startsWith(prefix)) {
      return canonical.substring(prefix.length)
    }
    return trimmed
  }

  static canonicalAssetUrl(raw: string): string | null {
    const trimmed = raw.trim()
    if (trimmed.length === 0 || NoteAssetPaths.isRemote(trimmed)) {
      return null
    }
    const segments = NoteAssetPaths.segments(trimmed)
    if (segments.length === 0) {
      return null
    }
    const imageAt = NoteAssetPaths.lastIndexOf(segments, IMAGE_DIR)
    if (imageAt >= 0 && imageAt < segments.length - 1) {
      return `${IMAGE_DIR}/${segments[segments.length - 1]}`
    }
    const audioAt = NoteAssetPaths.lastIndexOf(segments, AUDIO_DIR)
    if (audioAt >= 0 && audioAt < segments.length - 1) {
      return `${AUDIO_DIR}/${segments[segments.length - 1]}`
    }
    const historyAt = NoteAssetPaths.lastIndexOf(segments, HISTORY_DIR)
    if (historyAt >= 0 && historyAt < segments.length - 1) {
      return segments.slice(historyAt).join('/')
    }
    const fileName = segments[segments.length - 1]
    if (segments.length > 1 && fileName.toLowerCase().endsWith('.qy')) {
      return `${NOTES_DIR}/${fileName}`
    }
    return null
  }

  static isReservedAssetDirectory(name: string): boolean {
    return name === IMAGE_DIR || name === AUDIO_DIR || name === HISTORY_DIR ||
      name === SyncConstants.noteHistoryDirName
  }

  private static replaceMarkdownImages(content: string): string {
    const pattern = /!\[([^\]]*)\]\(([^)\s]+)/g
    let result = ''
    let last = 0
    let match = pattern.exec(content)
    while (match !== null) {
      const url = match[2]
      const canonical = NoteAssetPaths.canonicalAssetUrl(url)
      const start = match.index
      result += content.substring(last, start)
      if (canonical !== null && canonical !== url) {
        result += `![${match[1]}](${canonical}`
      } else {
        result += match[0]
      }
      last = start + match[0].length
      match = pattern.exec(content)
    }
    result += content.substring(last)
    return result
  }

  private static replaceHtmlImages(content: string): string {
    const pattern = /(<img\b[^>]*\bsrc\s*=\s*["'])([^"']+)(["'])/ig
    let result = ''
    let last = 0
    let match = pattern.exec(content)
    while (match !== null) {
      const url = match[2]
      const canonical = NoteAssetPaths.canonicalAssetUrl(url)
      const start = match.index
      result += content.substring(last, start)
      if (canonical !== null && canonical !== url) {
        result += `${match[1]}${canonical}${match[3]}`
      } else {
        result += match[0]
      }
      last = start + match[0].length
      match = pattern.exec(content)
    }
    result += content.substring(last)
    return result
  }

  private static isRemote(value: string): boolean {
    const lower = value.toLowerCase()
    return lower.startsWith('http://') || lower.startsWith('https://') || lower.startsWith('data:')
  }

  private static segments(raw: string): string[] {
    let value = raw.split('?')[0].split('#')[0]
    if (value.startsWith('file://')) {
      value = decodeURI(value.substring('file://'.length))
    }
    const parts = value.split(/[\\/]/)
    const kept: string[] = []
    for (let i = 0; i < parts.length; i++) {
      if (parts[i].length === 0 || parts[i] === '.' || parts[i] === '..') {
        continue
      }
      kept.push(parts[i])
    }
    return kept
  }

  private static lastIndexOf(segments: string[], name: string): number {
    for (let i = segments.length - 1; i >= 0; i--) {
      if (segments[i] === name) {
        return i
      }
    }
    return -1
  }
}
