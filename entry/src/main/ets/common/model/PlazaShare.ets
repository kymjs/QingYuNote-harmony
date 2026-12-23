export class PlazaShareItem {
  userId: number = 0
  noteId: string = ''
  title: string = ''
  excerpt: string = ''
  thumbnailUrl: string = ''
  authorName: string = ''
  authorAvatarUrl: string = ''
  sharedAt: string = ''
  noteType: number = 1
  viewCount: number = 0
}

export class PlazaShareDetail {
  userId: number = 0
  noteId: string = ''
  title: string = ''
  contentMd: string = ''
  authorName: string = ''
  authorAvatarUrl: string = ''
  sharedAt: string = ''
  noteType: number = 1
  viewCount: number = 0
  isAuthor: boolean = false
  reposted: boolean = false
  payloadJson: string = '{}'
  assetsJson: string = '[]'
  shareUrl: string = ''

  payloadField(key: string): string {
    try {
      const payload = JSON.parse(this.payloadJson) as Record<string, Object>
      return `${payload[key] ?? ''}`.trim()
    } catch (_e) {
      return ''
    }
  }

  isAudioShare(): boolean {
    return this.payloadField('audio_url').length > 0 || this.payloadField('audio_id').length > 0
  }

  authorShareUrl(): string {
    const fromServer = (this.shareUrl ?? '').trim()
    if (fromServer.length > 0) {
      return fromServer
    }
    if (this.userId <= 0 || this.noteId.trim().length === 0) {
      return ''
    }
    return `https://note.kymjs.com/share/${this.userId}/${this.noteId.trim()}`
  }
}

export function plazaItemFromJson(raw: Record<string, Object>): PlazaShareItem {
  const item = new PlazaShareItem()
  item.userId = Number(raw['user_id'] ?? 0)
  item.noteId = `${raw['note_id'] ?? ''}`.trim()
  item.title = `${raw['title'] ?? ''}`.trim()
  item.excerpt = `${raw['excerpt'] ?? ''}`.trim()
  item.thumbnailUrl = `${raw['thumbnail_url'] ?? ''}`.trim()
  item.authorName = `${raw['author_name'] ?? ''}`.trim()
  item.authorAvatarUrl = `${raw['author_avatar_url'] ?? ''}`.trim()
  item.sharedAt = `${raw['shared_at'] ?? ''}`.trim()
  item.noteType = Number(raw['note_type'] ?? 1)
  item.viewCount = Number(raw['view_count'] ?? 0)
  return item
}

/** 广场详情顶栏时间：`yyyy-MM-dd HH:mm:ss`（本地时区）。 */
export function formatPlazaSharedAt(raw: string): string {
  const text = (raw ?? '').trim()
  if (text.length === 0) {
    return ''
  }
  const parsed = new Date(text)
  if (Number.isNaN(parsed.getTime())) {
    return text
  }
  const two = (n: number): string => n.toString().padStart(2, '0')
  return `${parsed.getFullYear()}-${two(parsed.getMonth() + 1)}-${two(parsed.getDate())} ` +
    `${two(parsed.getHours())}:${two(parsed.getMinutes())}:${two(parsed.getSeconds())}`
}

export function plazaDetailFromJson(raw: Record<string, Object>): PlazaShareDetail {
  const detail = new PlazaShareDetail()
  detail.userId = Number(raw['user_id'] ?? 0)
  detail.noteId = `${raw['note_id'] ?? ''}`.trim()
  detail.title = `${raw['title'] ?? ''}`.trim()
  detail.contentMd = `${raw['content_md'] ?? ''}`
  detail.authorName = `${raw['author_name'] ?? ''}`.trim()
  detail.authorAvatarUrl = `${raw['author_avatar_url'] ?? ''}`.trim()
  detail.sharedAt = `${raw['shared_at'] ?? ''}`.trim()
  detail.noteType = Number(raw['note_type'] ?? 1)
  detail.viewCount = Number(raw['view_count'] ?? 0)
  detail.isAuthor = raw['is_author'] === true
  detail.reposted = raw['reposted'] === true
  const payload = raw['payload']
  detail.payloadJson = payload === undefined || payload === null ? '{}' : JSON.stringify(payload)
  const assets = raw['assets']
  detail.assetsJson = assets === undefined || assets === null ? '[]' : JSON.stringify(assets)
  detail.shareUrl = `${raw['share_url'] ?? ''}`.trim()
  return detail
}
