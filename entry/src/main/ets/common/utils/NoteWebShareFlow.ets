import { PlazaService } from '../../services/PlazaService'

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
  const result = await PlazaService.getInstance().publishNote(id, false)
  return result.shareUrl
}
