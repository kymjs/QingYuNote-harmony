import fs from '@ohos.file.fs'
import { PlazaShareItem, plazaItemFromJson } from '../common/model/PlazaShare'
import { AppContextHolder } from './AppContextHolder'
import { NoteApiClient } from './NoteApiClient'
import { PreferencesService } from './PreferencesService'

const CACHE_FILE = 'plaza_list_cache.json'

export class PlazaListCache {
  private static instance: PlazaListCache = new PlazaListCache()
  private memory: PlazaShareItem[] | null = null
  private inflight: Promise<PlazaShareItem[] | null> | null = null

  static getInstance(): PlazaListCache {
    return PlazaListCache.instance
  }

  private cachePath(): string {
    const ctx = AppContextHolder.tryGetContext()
    if (!ctx) {
      return ''
    }
    return `${ctx.cacheDir}/${CACHE_FILE}`
  }

  async read(): Promise<PlazaShareItem[]> {
    if (this.memory !== null) {
      return this.memory.slice()
    }
    const path = this.cachePath()
    if (path.length === 0) {
      return []
    }
    try {
      if (!fs.accessSync(path)) {
        this.memory = []
        return []
      }
      const raw = await fs.readText(path, { encoding: 'utf-8' })
      const parsed = JSON.parse(raw) as Record<string, Object>
      const shares = parsed['shares']
      const out: PlazaShareItem[] = []
      if (Array.isArray(shares)) {
        for (let i = 0; i < shares.length; i++) {
          out.push(plazaItemFromJson(shares[i] as Record<string, Object>))
        }
      }
      this.memory = out
      return out.slice()
    } catch (_) {
      this.memory = []
      return []
    }
  }

  async write(items: PlazaShareItem[]): Promise<void> {
    this.memory = items.slice()
    const path = this.cachePath()
    if (path.length === 0) {
      return
    }
    const shares: Array<Record<string, Object>> = []
    for (let i = 0; i < items.length; i++) {
      const item = items[i]
      const rec: Record<string, Object> = {
        'user_id': item.userId,
        'note_id': item.noteId,
        'title': item.title,
        'excerpt': item.excerpt,
        'thumbnail_url': item.thumbnailUrl,
        'author_name': item.authorName,
        'author_avatar_url': item.authorAvatarUrl,
        'shared_at': item.sharedAt,
        'note_type': item.noteType,
        'view_count': item.viewCount
      }
      shares.push(rec)
    }
    try {
      const file = fs.openSync(path, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC)
      try {
        await fs.write(file.fd, JSON.stringify({ shares: shares }), { encoding: 'utf-8' })
      } finally {
        fs.closeSync(file)
      }
    } catch (_) {
    }
  }

  refreshFromNetwork(): Promise<PlazaShareItem[] | null> {
    if (this.inflight !== null) {
      return this.inflight
    }
    const started = this.refreshFromNetworkInner()
    this.inflight = started
    return started.then((value: PlazaShareItem[] | null) => {
      this.inflight = null
      return value
    }).catch((_err: Object) => {
      this.inflight = null
      return null
    })
  }

  private async refreshFromNetworkInner(): Promise<PlazaShareItem[] | null> {
    const obj = await NoteApiClient.getInstance().listPlazaSharesJson()
    if (obj === null) {
      return null
    }
    const rec = obj as Record<string, Object>
    const raw = rec['shares']
    const next: PlazaShareItem[] = []
    if (Array.isArray(raw)) {
      for (let i = 0; i < raw.length; i++) {
        next.push(plazaItemFromJson(raw[i] as Record<string, Object>))
      }
    }
    await this.write(next)
    return next.slice()
  }

  async prefetch(): Promise<void> {
    try {
      const tok = await PreferencesService.getInstance().getNoteApiAccessToken()
      if (tok === null || tok.length === 0) {
        return
      }
      await this.read()
      await this.refreshFromNetwork()
    } catch (_) {
    }
  }
}
