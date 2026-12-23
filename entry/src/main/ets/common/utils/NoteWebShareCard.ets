import fs from '@ohos.file.fs'
import http from '@ohos.net.http'
import { image } from '@kit.ImageKit'
import { fileUri } from '@kit.CoreFileKit'
import { common } from '@kit.AbilityKit'
import { Logger } from './Logger'
import { NoteApiConstants } from '../constants/NoteApiConstants'
import { ImageCacheService } from '../../services/ImageCacheService'
import {
  SHARE_CARD_FALLBACK_CDN_URL,
  collectShareCardCdnImageUrls,
  collectShareCardCdnImageUrlsFromAssetsJson,
  parseSharePageIds
} from './NoteWebShareCardUrl'

const FALLBACK_RAW_FILE: string = 'icon_shared_app.jpg'
const FALLBACK_CACHE_NAME: string = 'web_share_card_fallback.jpg'
const SHARE_JSON_TIMEOUT_MS: number = 4000
const WECHAT_THUMB_MAX_BYTES: number = 32 * 1024
const WECHAT_THUMB_SIDE_PX: number = 300

/** 系统分享面板用 thumbnailUri；微信鸿蒙版链接卡片要 32KB 以内的 thumbnail 字节。 */
export class WebShareCardThumb {
  uri: string = ''
  thumbnail: Uint8Array = new Uint8Array(0)
}

/**
 * 准备网页分享卡片缩略图。
 * 优先使用笔记在 cdn2.kymjs.com 上的配图；没有图或无法展示时，回退 CDN 兜底图。
 */
export async function prepareWebShareCardThumb(
  context: common.UIAbilityContext,
  shareUrl: string,
  imageUrls: string[] = []
): Promise<WebShareCardThumb> {
  const out = new WebShareCardThumb()
  const localPath = await resolveWebShareCardLocalPath(context, shareUrl, imageUrls)
  if (localPath.length === 0) {
    return out
  }
  out.uri = fileUri.getUriFromPath(localPath)
  out.thumbnail = await packWeChatShareThumbBytes(localPath)
  return out
}

async function resolveWebShareCardLocalPath(
  context: common.UIAbilityContext,
  shareUrl: string,
  imageUrls: string[]
): Promise<string> {
  let candidates = collectShareCardCdnImageUrls(imageUrls, '')
  if (candidates.length === 0) {
    candidates = await fetchShareCardCdnImageUrls(shareUrl)
  }
  for (let i = 0; i < candidates.length; i++) {
    const local = await cacheDecodableCdnImage(candidates[i])
    if (local.length > 0) {
      return local
    }
  }
  const fallbackCdn = await cacheDecodableCdnImage(SHARE_CARD_FALLBACK_CDN_URL)
  if (fallbackCdn.length > 0) {
    return fallbackCdn
  }
  const fallbackLocal = await ensureFallbackShareCardPath(context)
  if (fallbackLocal.length > 0 && await canDecodeShareCardImage(fallbackLocal)) {
    return fallbackLocal
  }
  return ''
}

async function fetchShareCardCdnImageUrls(shareUrl: string): Promise<string[]> {
  const ids = parseSharePageIds(shareUrl)
  const empty: string[] = []
  if (ids.length < 2) {
    return empty
  }
  const base = NoteApiConstants.baseUrl.replace(/\/+$/, '')
  const req = http.createHttp()
  try {
    const response = await req.request(
      `${base}/api/v1/public/shares/${ids[0]}/${ids[1]}`,
      {
        method: http.RequestMethod.GET,
        header: { 'Accept': 'application/json' },
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: SHARE_JSON_TIMEOUT_MS,
        readTimeout: SHARE_JSON_TIMEOUT_MS
      }
    )
    if (response.responseCode < 200 || response.responseCode >= 300) {
      return empty
    }
    const text = `${response.result ?? ''}`
    const parsed = JSON.parse(text) as Record<string, Object>
    const assets = parsed['assets']
    const assetsJson = assets === undefined || assets === null ? '[]' : JSON.stringify(assets)
    const contentMd = `${parsed['content_md'] ?? ''}`
    return collectShareCardCdnImageUrlsFromAssetsJson(assetsJson, contentMd)
  } catch (error) {
    Logger.warn('NoteWebShareCard', `fetch share images failed: ${JSON.stringify(error)}`)
    return empty
  } finally {
    req.destroy()
  }
}

async function cacheDecodableCdnImage(url: string): Promise<string> {
  if (!ImageCacheService.isNetworkImageUrl(url)) {
    return ''
  }
  try {
    const path = await ImageCacheService.getInstance().resolve(url)
    if (await canDecodeShareCardImage(path)) {
      return path
    }
  } catch (error) {
    Logger.warn('NoteWebShareCard', `cdn image unavailable ${url}: ${JSON.stringify(error)}`)
  }
  return ''
}

async function ensureFallbackShareCardPath(context: common.UIAbilityContext): Promise<string> {
  const dest = `${context.cacheDir}/${FALLBACK_CACHE_NAME}`
  try {
    if (fs.accessSync(dest)) {
      const stat = fs.statSync(dest)
      if (stat.size > 0) {
        return dest
      }
    }
  } catch (_) {
  }
  try {
    const buf = await context.resourceManager.getRawFileContent(FALLBACK_RAW_FILE)
    const bytes = new Uint8Array(buf)
    if (bytes.byteLength <= 0) {
      return ''
    }
    const outBuf = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength)
    const file = fs.openSync(dest, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC)
    try {
      fs.writeSync(file.fd, outBuf)
    } finally {
      fs.closeSync(file)
    }
    return dest
  } catch (error) {
    Logger.warn('NoteWebShareCard', `write fallback card failed: ${JSON.stringify(error)}`)
    return ''
  }
}

async function packWeChatShareThumbBytes(path: string): Promise<Uint8Array> {
  const empty = new Uint8Array(0)
  if (path.length === 0) {
    return empty
  }
  let src: image.ImageSource | null = null
  let pm: image.PixelMap | null = null
  try {
    try {
      src = image.createImageSource(path)
    } catch (_) {
      src = image.createImageSource(`file://${path}`)
    }
    if (src === null) {
      return empty
    }
    pm = await src.createPixelMap({
      desiredDynamicRange: image.DecodingDynamicRange.SDR,
      desiredPixelFormat: image.PixelMapFormat.RGBA_8888
    })
    const info = pm.getImageInfoSync()
    const width = info.size.width
    const height = info.size.height
    if (width <= 0 || height <= 0) {
      return empty
    }
    const side = Math.min(width, height)
    if (width !== height) {
      await pm.crop({
        x: Math.floor((width - side) / 2),
        y: Math.floor((height - side) / 2),
        size: { width: side, height: side }
      })
    }
    if (side > WECHAT_THUMB_SIDE_PX) {
      const scale = WECHAT_THUMB_SIDE_PX / side
      await pm.scale(scale, scale)
    }
    const packer = image.createImagePacker()
    const qualities: number[] = [82, 72, 62, 52, 40, 30]
    let packed = empty
    for (let i = 0; i < qualities.length; i++) {
      const buf = await packer.packToData(pm, {
        format: 'image/jpeg',
        quality: qualities[i],
        desiredDynamicRange: image.PackingDynamicRange.SDR
      })
      packed = new Uint8Array(buf)
      if (packed.byteLength > 0 && packed.byteLength <= WECHAT_THUMB_MAX_BYTES) {
        return packed
      }
    }
    if (packed.byteLength > WECHAT_THUMB_MAX_BYTES) {
      await pm.scale(0.7, 0.7)
      const buf = await packer.packToData(pm, {
        format: 'image/jpeg',
        quality: 30,
        desiredDynamicRange: image.PackingDynamicRange.SDR
      })
      packed = new Uint8Array(buf)
    }
    if (packed.byteLength > 0 && packed.byteLength <= WECHAT_THUMB_MAX_BYTES) {
      return packed
    }
    return empty
  } catch (error) {
    Logger.warn('NoteWebShareCard', `pack wechat thumb failed: ${JSON.stringify(error)}`)
    return empty
  } finally {
    if (pm !== null) {
      try {
        await pm.release()
      } catch (_) {
      }
    }
    if (src !== null) {
      try {
        await src.release()
      } catch (_) {
      }
    }
  }
}

async function canDecodeShareCardImage(path: string): Promise<boolean> {
  if (path.length === 0) {
    return false
  }
  try {
    if (!fs.accessSync(path)) {
      return false
    }
  } catch (_) {
    return false
  }
  let src: image.ImageSource | null = null
  try {
    try {
      src = image.createImageSource(path)
    } catch (_) {
      src = image.createImageSource(`file://${path}`)
    }
    if (src === null) {
      return false
    }
    const pm = await src.createPixelMap({
      desiredDynamicRange: image.DecodingDynamicRange.SDR,
      desiredPixelFormat: image.PixelMapFormat.RGBA_8888
    })
    const info = pm.getImageInfoSync()
    await pm.release()
    const w = info.size.width
    const h = info.size.height
    return w > 0 && h > 0
  } catch (error) {
    Logger.warn('NoteWebShareCard', `decode card failed: ${JSON.stringify(error)}`)
    return false
  } finally {
    if (src !== null) {
      try {
        await src.release()
      } catch (_) {
      }
    }
  }
}
