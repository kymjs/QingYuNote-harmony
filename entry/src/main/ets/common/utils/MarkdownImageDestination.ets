import { NoteAssetPaths } from './NoteAssetPaths'

/** 清洗 Markdown 图片括号内 destination：去 `<>`、title、首尾空白。 */
export function sanitizeMarkdownImageDestination(raw: string): string {
  let value = raw.trim()
  if (value.length === 0) {
    return ''
  }
  if (value.startsWith('<') && value.endsWith('>') && value.length >= 2) {
    value = value.substring(1, value.length - 1).trim()
  }
  const titleMatch = value.match(/^(.*?)(?:\s+("[^"]*"|'[^']*'))\s*$/)
  if (titleMatch !== null && titleMatch[1] !== undefined) {
    value = titleMatch[1].trim()
  }
  return value.trim()
}

/** 将清洗后的 destination 规范为可解析形态（网络 scheme 小写、本地 canonicalize）。 */
export function normalizeMarkdownImageDestination(raw: string): string {
  const sanitized = sanitizeMarkdownImageDestination(raw)
  if (sanitized.length === 0) {
    return ''
  }
  const lower = sanitized.toLowerCase()
  if (lower.startsWith('https://')) {
    return `https://${sanitized.substring(8)}`
  }
  if (lower.startsWith('http://')) {
    return `http://${sanitized.substring(7)}`
  }
  if (lower.startsWith('data:') || lower.startsWith('file://')) {
    return sanitized
  }
  const withoutQuery = sanitized.split('?')[0].split('#')[0].trim()
  const canonical = NoteAssetPaths.canonicalAssetUrl(withoutQuery)
  return canonical !== null ? canonical : withoutQuery
}
