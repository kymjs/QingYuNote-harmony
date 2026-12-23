/** 网页分享卡片兜底图，与 Flutter / 微信卡片同一张 CDN 图。 */
export const SHARE_CARD_FALLBACK_CDN_URL: string =
  'https://cdn2.kymjs.com/qiniu/icons/icon_shared_app.jpg'

const PUBLIC_SHARE_CDN_HOST: string = 'cdn2.kymjs.com'
const PUBLIC_SHARE_CDN_BASE: string = 'https://cdn2.kymjs.com/note-share'
const LEGACY_SHARE_CDN_HOST: string = 'cdn.kymjs.com:8843/note-share'

/**
 * 把分享配图地址改写到 cdn2。
 * 旧地址 `cdn.kymjs.com:8843/note-share` 与 http 都会升到 `https://cdn2.kymjs.com/note-share`。
 */
export function rewriteShareCardImageUrl(raw: string): string {
  let u = (raw ?? '').trim()
  if (u.length === 0) {
    return ''
  }
  if (u.startsWith('http://')) {
    u = 'https://' + u.substring('http://'.length)
  }
  const httpsLegacy = 'https://' + LEGACY_SHARE_CDN_HOST
  if (u === httpsLegacy) {
    return PUBLIC_SHARE_CDN_BASE
  }
  if (u.startsWith(httpsLegacy + '/') || u.startsWith(httpsLegacy + '?') || u.startsWith(httpsLegacy + '#')) {
    return PUBLIC_SHARE_CDN_BASE + u.substring(httpsLegacy.length)
  }
  return u
}

export function isCdn2ShareImageUrl(raw: string): boolean {
  const u = rewriteShareCardImageUrl(raw)
  if (!u.startsWith('https://' + PUBLIC_SHARE_CDN_HOST + '/')) {
    return false
  }
  return shareUrlLooksLikeImage(u)
}

/**
 * 收集分享卡片候选图：先 assets，再正文 Markdown 图。
 * 只保留改写后落在 cdn2.kymjs.com 的图片地址。
 */
export function collectShareCardCdnImageUrls(assetUrls: string[], contentMd: string): string[] {
  const seen: Record<string, boolean> = {}
  const out: string[] = []
  const add = (raw: string): void => {
    const rewritten = rewriteShareCardImageUrl(raw)
    if (!isCdn2ShareImageUrl(rewritten)) {
      return
    }
    if (seen[rewritten] === true) {
      return
    }
    seen[rewritten] = true
    out.push(rewritten)
  }
  for (let i = 0; i < assetUrls.length; i++) {
    add(assetUrls[i])
  }
  const md = contentMd ?? ''
  let rest = md
  while (true) {
    const found = firstMarkdownImageUrl(rest)
    if (found.length === 0) {
      break
    }
    add(found)
    const idx = rest.indexOf(found)
    if (idx < 0) {
      break
    }
    rest = rest.substring(idx + found.length)
  }
  return out
}

export function collectShareCardCdnImageUrlsFromAssetsJson(assetsJson: string, contentMd: string): string[] {
  return collectShareCardCdnImageUrls(assetUrlsFromJson(assetsJson), contentMd)
}

export function parseSharePageIds(shareUrl: string): string[] {
  const trimmed = (shareUrl ?? '').trim()
  const empty: string[] = []
  if (trimmed.length === 0) {
    return empty
  }
  const marker = '/share/'
  const idx = trimmed.indexOf(marker)
  if (idx < 0) {
    return empty
  }
  let rest = trimmed.substring(idx + marker.length)
  const queryIdx = rest.indexOf('?')
  const hashIdx = rest.indexOf('#')
  let cut = -1
  if (queryIdx >= 0) {
    cut = queryIdx
  }
  if (hashIdx >= 0 && (cut < 0 || hashIdx < cut)) {
    cut = hashIdx
  }
  if (cut >= 0) {
    rest = rest.substring(0, cut)
  }
  while (rest.endsWith('/')) {
    rest = rest.substring(0, rest.length - 1)
  }
  const parts = rest.split('/')
  if (parts.length < 2) {
    return empty
  }
  const userId = parts[0].trim()
  const noteId = parts[1].trim()
  if (userId.length === 0 || noteId.length === 0 || !/^\d+$/.test(userId)) {
    return empty
  }
  const ids: string[] = [userId, noteId]
  return ids
}

function assetUrlsFromJson(assetsJson: string): string[] {
  const out: string[] = []
  const raw = (assetsJson ?? '').trim()
  if (raw.length === 0) {
    return out
  }
  try {
    const parsed = JSON.parse(raw) as Object
    if (!Array.isArray(parsed)) {
      return out
    }
    const arr = parsed as Array<Record<string, Object>>
    for (let i = 0; i < arr.length; i++) {
      const item = arr[i]
      if (item === undefined || item === null) {
        continue
      }
      const url = `${item['url'] ?? ''}`.trim()
      if (url.length > 0) {
        out.push(url)
      }
    }
  } catch (_) {
  }
  return out
}

function firstMarkdownImageUrl(md: string): string {
  const start = md.indexOf('![')
  if (start < 0) {
    return ''
  }
  const rest = md.substring(start)
  const marker = rest.indexOf('](')
  if (marker < 0) {
    return ''
  }
  const after = rest.substring(marker + 2)
  const end = after.indexOf(')')
  if (end < 0) {
    return ''
  }
  return after.substring(0, end).trim()
}

function shareUrlLooksLikeImage(url: string): boolean {
  const u = url.toLowerCase()
  if (u.length === 0) {
    return false
  }
  if (u.indexOf('.wav') >= 0 || u.indexOf('.mp3') >= 0 || u.indexOf('.m4a') >= 0 || u.indexOf('.aac') >= 0) {
    return false
  }
  return u.startsWith('https://') || u.startsWith('http://')
}
