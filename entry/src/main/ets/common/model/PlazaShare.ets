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
  return detail
}
