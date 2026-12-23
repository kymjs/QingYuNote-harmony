import fs from '@ohos.file.fs'
import http from '@ohos.net.http'
import { Note, NoteStateBlock } from '../common/model/Note'
import { NOTE_TYPE_FLOWCHART } from '../common/model/FlowchartGraph'
import { PlazaShareDetail } from '../common/model/PlazaShare'
import { IdUtils } from '../common/utils/IdUtils'
import { NoteStateCodec } from '../common/utils/NoteStateCodec'
import { FileService } from './FileService'
import { NoteApiClient } from './NoteApiClient'
import { NoteContentEncryptionService } from './NoteContentEncryptionService'
import { NoteRepository } from './NoteRepository'
import { PreferencesService } from './PreferencesService'
import { AppContextHolder } from './AppContextHolder'
import { CryptoService } from './CryptoService'
import { collectShareCardCdnImageUrls } from '../common/utils/NoteWebShareCardUrl'

export class PlazaPublishResult {
  shareUrl: string = ''
  error: string = ''
  cardImageUrls: string[] = []
}

export class PlazaRepostResult {
  note: Note | null = null
  error: string = ''
}

export class PlazaService {
  private static instance: PlazaService = new PlazaService()

  static getInstance(): PlazaService {
    return PlazaService.instance
  }

  async publishNote(noteId: string, syncUpdate: boolean = false): Promise<PlazaPublishResult> {
    const result = new PlazaPublishResult()
    const note = await NoteRepository.getInstance().getNote(noteId)
    if (note === null) {
      result.error = '笔记不存在'
      return result
    }
    // readParsedNote 只解密 content / title，rawContent 仍是磁盘密文。
    if (NoteContentEncryptionService.looksLikeNoteCipher(note.title) ||
      NoteContentEncryptionService.looksLikeNoteCipher(note.content)) {
      result.error = '分享失败'
      return result
    }
    const savedRsa = note.rsa
    note.rsa = 0
    const rawMd = NoteStateCodec.serializeNoteFile(note)
    note.rsa = savedRsa
    let visible = NoteStateCodec.stripStateBlock(rawMd)
    const assets: Array<Record<string, string>> = []
    const filesDir = FileService.getInstance().getFilesDirPath()
    const refs = NoteStateCodec.extractImageRefs(rawMd)
    const client = NoteApiClient.getInstance()
    for (let i = 0; i < refs.length; i++) {
      const ref = refs[i]
      const localPath = `${filesDir}/${ref}`
      if (!fs.accessSync(localPath)) {
        continue
      }
      const url = await client.uploadShareAsset(localPath)
      if (url.length === 0) {
        result.error = '图片上传失败'
        return result
      }
      const asset: Record<string, string> = { 'id': `${i}`, 'url': url }
      assets.push(asset)
      visible = visible.split(`](${ref})`).join(`](${url})`)
    }
    let audioUrl = ''
    const audioId = (note.audioId ?? '').trim()
    if (audioId.length > 0) {
      const audioPath = `${filesDir}/audio/${audioId}`
      if (fs.accessSync(audioPath)) {
        audioUrl = await client.uploadShareAsset(audioPath)
        if (audioUrl.length === 0) {
          result.error = '音频上传失败'
          return result
        }
        const audioAsset: Record<string, string> = { 'id': 'audio', 'url': audioUrl }
        assets.push(audioAsset)
      }
    }
    let rawForPayload = rawMd
    const imageUrls: string[] = []
    for (let j = 0; j < assets.length; j++) {
      const url = `${assets[j]['url'] ?? ''}`
      if (this.looksLikeImage(url)) {
        imageUrls.push(url)
      }
    }
    for (let i = 0; i < refs.length && i < imageUrls.length; i++) {
      rawForPayload = rawForPayload.split(refs[i]).join(imageUrls[i])
    }
    // content_md 与 payload.raw_md 各自受服务端 512KB 限制，不可把两份拼在一起判定。
    if (visible.length > 512 * 1024 || rawForPayload.length > 512 * 1024) {
      result.error = '分享内容过大'
      return result
    }
    const payload: Record<string, Object> = {
      'raw_md': rawForPayload,
      'tags': note.tags,
      'type': note.type_,
      'is_todo': note.isTodo,
      'todo_due': note.todoDue,
      'todo_completed': note.todoCompleted,
      'start_time': note.startTime,
      'end_time': note.endTime,
      'audio_id': note.audioId,
      'audio_url': audioUrl,
      'voice_summary': note.voiceSummary,
      'voice_segments_json': note.voiceSegmentsJson,
      'flowchart_ext': note.flowchartExt
    }
    const created = await client.createNoteWebShare(
      note.id,
      note.title,
      visible,
      this.plainShareText(visible),
      assets,
      note.type_ > 0 ? note.type_ : 1,
      JSON.stringify(payload),
      syncUpdate
    )
    if (created.shareUrl.length === 0) {
      result.error = created.error.length > 0 ? created.error : '分享失败'
      return result
    }
    result.shareUrl = created.shareUrl
    const assetUrls: string[] = []
    for (let i = 0; i < assets.length; i++) {
      assetUrls.push(`${assets[i]['url'] ?? ''}`.trim())
    }
    result.cardImageUrls = collectShareCardCdnImageUrls(assetUrls, visible)
    await this.writeShareFingerprint(note.id, await this.shareFingerprint(note))
    return result
  }

  async syncPublishedNotesAfterQingyuSync(): Promise<void> {
    const intent = await PreferencesService.getInstance().getQingyuCloudSyncIntent()
    if (intent !== 'qingyu') {
      return
    }
    const ids = await NoteApiClient.getInstance().listMySharedNoteIds()
    if (ids.length === 0) {
      return
    }
    const notes = await NoteRepository.getInstance().listNotes()
    const local = new Map<string, Note>()
    for (const n of notes) {
      local.set(n.id, n)
    }
    const fingerprints = await this.readShareFingerprints()
    for (const id of ids) {
      const note = local.get(id)
      if (note === undefined) {
        await NoteApiClient.getInstance().unpublishNoteShare(id)
        fingerprints.delete(id)
        continue
      }
      const fp = await this.shareFingerprint(note)
      if (fingerprints.get(id) === fp) {
        continue
      }
      const published = await this.publishNote(id, true)
      if (published.error.length === 0) {
        fingerprints.set(id, fp)
      }
    }
    await this.writeShareFingerprints(fingerprints)
  }

  private fingerprintPath(): string {
    return `${FileService.getInstance().getFilesDirPath()}/plaza_share_sync_fp.json`
  }

  private async shareFingerprint(note: Note): Promise<string> {
    const raw = [
      note.title,
      note.content,
      `${note.type_}`,
      note.audioId,
      note.voiceSummary,
      note.voiceSegmentsJson,
      note.flowchartExt,
      note.tags.join(','),
      note.imageRefs.join(','),
      `${note.isTodo}`,
      `${note.todoDue}`,
      `${note.todoCompleted}`,
      `${note.startTime}`,
      `${note.endTime}`
    ].join('\n')
    return await CryptoService.getInstance().sha256Hex(raw)
  }

  private async readShareFingerprints(): Promise<Map<string, string>> {
    const out = new Map<string, string>()
    const path = this.fingerprintPath()
    try {
      if (!fs.accessSync(path)) {
        return out
      }
      const parsed = JSON.parse(await fs.readText(path, { encoding: 'utf-8' })) as Record<string, string>
      const keys = Object.keys(parsed)
      for (let i = 0; i < keys.length; i++) {
        const key = keys[i]
        out.set(key, `${parsed[key] ?? ''}`)
      }
    } catch (_) {
    }
    return out
  }

  private async writeShareFingerprint(noteId: string, fingerprint: string): Promise<void> {
    const all = await this.readShareFingerprints()
    all.set(noteId, fingerprint)
    await this.writeShareFingerprints(all)
  }

  private async writeShareFingerprints(fingerprints: Map<string, string>): Promise<void> {
    const rec: Record<string, string> = {}
    fingerprints.forEach((value: string, key: string) => {
      rec[key] = value
    })
    const path = this.fingerprintPath()
    try {
      const file = fs.openSync(path, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC)
      try {
        await fs.write(file.fd, JSON.stringify(rec), { encoding: 'utf-8' })
      } finally {
        fs.closeSync(file)
      }
    } catch (_) {
    }
  }

  async repostToLocal(detail: PlazaShareDetail): Promise<PlazaRepostResult> {
    const out = new PlazaRepostResult()
    let payload: Record<string, Object> = {}
    try {
      payload = JSON.parse(detail.payloadJson) as Record<string, Object>
    } catch (_e) {
      payload = {}
    }
    const raw = `${payload['raw_md'] ?? ''}`.trim()
    const source = raw.length > 0 ? raw : detail.contentMd
    if (source.trim().length === 0) {
      out.error = '转存失败'
      return out
    }
    const parsed = NoteStateCodec.parseNoteFile(source, detail.noteId)
    const newId = IdUtils.uuid()
    const now = Date.now()
    let content = parsed.content
    const filesDir = FileService.getInstance().getFilesDirPath()
    const imageDir = `${filesDir}/qingyu-note-image`
    if (!fs.accessSync(imageDir)) {
      fs.mkdirSync(imageDir, true)
    }
    let assets: Array<Record<string, Object>> = []
    try {
      assets = JSON.parse(detail.assetsJson) as Array<Record<string, Object>>
    } catch (_e) {
      assets = []
    }
    try {
      let imageIndex = 0
      for (let i = 0; i < assets.length; i++) {
        const url = `${assets[i]['url'] ?? ''}`.trim()
        if (url.length === 0 || !this.looksLikeImage(url)) {
          continue
        }
        const ext = this.extOf(url, '.jpg')
        const dest = `${imageDir}/${newId}_${imageIndex}${ext}`
        await this.downloadTo(url, dest)
        const rel = `qingyu-note-image/${newId}_${imageIndex}${ext}`
        content = content.split(url).join(rel)
        imageIndex++
      }
      let audioId = ''
      const audioUrl = `${payload['audio_url'] ?? ''}`.trim()
      if (audioUrl.length > 0) {
        const audioDir = `${filesDir}/audio`
        if (!fs.accessSync(audioDir)) {
          fs.mkdirSync(audioDir, true)
        }
        const ext = this.extOf(audioUrl, '.wav')
        audioId = `${newId}${ext}`
        await this.downloadTo(audioUrl, `${audioDir}/${audioId}`)
      }
      parsed.state.id = newId
      parsed.state.createdAt = now
      parsed.state.updatedAt = now
      parsed.state.rsa = 0
      if (detail.title.length > 0) {
        parsed.state.title = detail.title
      }
      if (audioId.length > 0) {
        parsed.state.audioId = audioId
      }
      const note = this.noteFromParsed(parsed.state, content, newId, now)
      await FileService.getInstance().writeNoteFile(note)
      NoteRepository.getInstance().invalidateCachesForIdentityChange()
      const recorded = await NoteApiClient.getInstance().repostPlazaShareJson(
        detail.userId,
        detail.noteId,
        newId
      )
      if (recorded === null) {
        await NoteRepository.getInstance().deleteNote(newId, Date.now())
        out.error = '转存失败，请重试'
        return out
      }
      out.note = note
      return out
    } catch (_e) {
      out.error = '转存失败，请重试'
      return out
    }
  }

  async downloadPreviewAudio(url: string, cacheKey: string = ''): Promise<string> {
    const ctx = AppContextHolder.getContext()
    const dir = `${ctx.cacheDir}/plaza_audio_preview`
    if (!fs.accessSync(dir)) {
      fs.mkdirSync(dir, true)
    }
    const key = cacheKey.trim().length > 0
      ? cacheKey.trim().replace(/[^A-Za-z0-9_-]/g, '_')
      : `${url.length}_${url.substring(Math.max(0, url.length - 24)).replace(/[^A-Za-z0-9_-]/g, '_')}`
    const dest = `${dir}/preview_${key}${this.extOf(url, '.wav')}`
    if (fs.accessSync(dest) && fs.statSync(dest).size > 0) {
      return dest
    }
    await this.downloadTo(url, dest)
    return dest
  }

  private noteFromParsed(state: NoteStateBlock, content: string, id: string, now: number): Note {
    return {
      id: id,
      title: state.title,
      content: content,
      tags: [...state.tags],
      summary: '',
      localModified: now,
      remoteModified: 0,
      deleted: false,
      deletedAt: 0,
      lastOperationAt: now,
      syncStatus: 'pending',
      filePath: FileService.getInstance().getNotePath(id),
      createdAt: now,
      updatedAt: now,
      parentId: '',
      isConflict: 0,
      latitude: 0,
      longitude: 0,
      altitude: 0,
      author: '',
      sourceUrl: state.sourceUrl,
      isFavorite: 0,
      isTodo: state.isTodo,
      todoDue: state.todoDue,
      todoCompleted: state.todoCompleted,
      todoPriority: state.todoPriority,
      todoStatus: state.todoStatus,
      todoReminderMinutes: state.todoReminderMinutes,
      startTime: state.startTime,
      endTime: state.endTime,
      source: state.source,
      order: 0,
      userData: '',
      rsa: 0,
      imageRefs: [...state.imageRefs],
      audioId: state.audioId,
      deletedTime: 0,
      type_: state.type_ === 0 ? (state.audioId.length > 0 ? 1 : 1) : state.type_,
      extractStatus: state.extractStatus,
      extractJobId: state.extractJobId,
      extractError: state.extractError,
      extractedAt: state.extractedAt,
      extractProgress: state.extractProgress,
      voiceSummary: state.voiceSummary,
      voiceSegmentsJson: state.voiceSegmentsJson,
      voiceTranscribeStatus: state.voiceTranscribeStatus,
      flowchartExt: state.flowchartExt
    }
  }

  private async downloadTo(url: string, destPath: string): Promise<void> {
    const req = http.createHttp()
    try {
      const resp = await req.request(url, {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        connectTimeout: 30000,
        readTimeout: 60000
      })
      if (resp.responseCode < 200 || resp.responseCode >= 300) {
        throw new Error('download_failed')
      }
      const buf = resp.result as ArrayBuffer
      const file = fs.openSync(destPath, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC)
      try {
        fs.writeSync(file.fd, buf)
      } finally {
        fs.closeSync(file)
      }
    } finally {
      req.destroy()
    }
  }

  private looksLikeImage(url: string): boolean {
    const lower = url.toLowerCase()
    return lower.indexOf('.jpg') >= 0 ||
      lower.indexOf('.jpeg') >= 0 ||
      lower.indexOf('.png') >= 0 ||
      lower.indexOf('.gif') >= 0 ||
      lower.indexOf('.webp') >= 0
  }

  /** 去掉常见 Markdown 标记，供微信卡片描述 / 广场摘要使用。 */
  private plainShareText(md: string): string {
    let s = md.replace(/```/g, ' ')
      .replace(/#/g, ' ')
      .replace(/\*/g, ' ')
      .replace(/_/g, ' ')
      .replace(/!\[[^\]]*\]\([^)]*\)/g, ' ')
      .replace(/\[[^\]]*\]\([^)]*\)/g, ' ')
    const parts = s.split(/\s+/)
    const kept: string[] = []
    for (let i = 0; i < parts.length; i++) {
      if (parts[i].length > 0) {
        kept.push(parts[i])
      }
    }
    s = kept.join(' ')
    if (s.length > 4000) {
      s = s.substring(0, 4000)
    }
    return s
  }

  private extOf(url: string, fallback: string): string {
    const clean = url.split('?')[0]
    const idx = clean.lastIndexOf('.')
    if (idx < 0) {
      return fallback
    }
    return clean.substring(idx)
  }
}

export { NOTE_TYPE_FLOWCHART }
