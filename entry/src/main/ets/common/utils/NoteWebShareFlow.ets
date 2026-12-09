import { pasteboard } from '@kit.BasicServicesKit'
import { NoteApiClient } from '../../services/NoteApiClient'
import { FileService } from '../../services/FileService'
import { Logger } from './Logger'

/** 将会员笔记快照上传为网页分享，成功返回 share_url。 */
export async function createWebShareLink(
  noteId: string,
  title: string,
  bodyMd: string
): Promise<string> {
  const id = (noteId ?? '').trim()
  if (id.length === 0) {
    return ''
  }
  let contentMd = bodyMd ?? ''
  const assets: Array<Record<string, string>> = []
  const re = /!\[[^\]]*\]\((qingyu-note-image\/[^)]+)\)/g
  const refs: string[] = []
  let m = re.exec(contentMd)
  while (m) {
    const ref = m[1]
    if (ref && refs.indexOf(ref) < 0) {
      refs.push(ref)
    }
    m = re.exec(contentMd)
  }
  // 图片在 filesDir/qingyu-note-image/…，与 SyncService 落盘一致。
  const filesDir = FileService.getInstance().getFilesDirPath()
  const client = NoteApiClient.getInstance()
  for (let i = 0; i < refs.length; i++) {
    const ref = refs[i]
    const localPath = `${filesDir}/${ref}`
    const url = await client.uploadShareAsset(localPath)
    if (url.length === 0) {
      continue
    }
    assets.push({ id: `${i}`, url: url })
    contentMd = contentMd.split(`](${ref})`).join(`](${url})`)
  }
  return await client.createNoteWebShare(id, title, contentMd, assets)
}

export async function copyTextToClipboard(text: string): Promise<boolean> {
  try {
    const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text)
    const board = pasteboard.getSystemPasteboard()
    await board.setData(data)
    return true
  } catch (e) {
    Logger.warn('NoteWebShareFlow', `clipboard failed: ${JSON.stringify(e)}`)
    return false
  }
}
