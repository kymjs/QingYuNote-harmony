import { describe, it, expect } from '@ohos/hypium'
import {
  SHARE_CARD_FALLBACK_CDN_URL,
  collectShareCardCdnImageUrls,
  rewriteShareCardImageUrl
} from '../main/ets/common/utils/NoteWebShareCardUrl'

export default function noteWebShareCardUrlTest() {
  describe('NoteWebShareCardUrl', () => {
    it('should rewrite legacy share cdn to cdn2', 0, () => {
      expect(rewriteShareCardImageUrl('http://cdn.kymjs.com:8843/note-share/a.jpg'))
        .assertEqual('https://cdn2.kymjs.com/note-share/a.jpg')
      expect(rewriteShareCardImageUrl('https://cdn.kymjs.com:8843/note-share/b.png'))
        .assertEqual('https://cdn2.kymjs.com/note-share/b.png')
    })

    it('should prefer asset images then markdown images on cdn2', 0, () => {
      const got = collectShareCardCdnImageUrls(
        ['http://cdn.kymjs.com:8843/note-share/cover.jpg', 'https://cdn2.kymjs.com/note-share/a.mp3'],
        '前文\n\n![图](https://cdn2.kymjs.com/note-share/body.jpg)\n'
      )
      expect(got.length).assertEqual(2)
      expect(got[0]).assertEqual('https://cdn2.kymjs.com/note-share/cover.jpg')
      expect(got[1]).assertEqual('https://cdn2.kymjs.com/note-share/body.jpg')
    })

    it('should ignore non-cdn2 images and keep fallback url on cdn2', 0, () => {
      const got = collectShareCardCdnImageUrls(
        ['https://example.com/a.jpg'],
        '没有可用配图'
      )
      expect(got.length).assertEqual(0)
      expect(SHARE_CARD_FALLBACK_CDN_URL)
        .assertEqual('https://cdn2.kymjs.com/qiniu/icons/icon_shared_app.jpg')
    })
  })
}
