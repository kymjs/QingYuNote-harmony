import { PlazaPublishResult, PlazaService } from '../../services/PlazaService'

/** 将会员笔记快照上传为网页分享。 */
export async function createWebShareLink(
  noteId: string,
  title: string,
  bodyMd: string
): Promise<PlazaPublishResult> {
  const result = new PlazaPublishResult()
  const id = (noteId ?? '').trim()
  if (id.length === 0) {
    result.error = '笔记不存在'
    return result
  }
  return await PlazaService.getInstance().publishNote(id, false)
}
