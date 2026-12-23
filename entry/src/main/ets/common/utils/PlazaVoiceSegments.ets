import { VoiceSegmentSplitter, VoiceTranscriptSegment } from './VoiceSegmentSplitter'

/** 广场音频笔记分段：优先用分享快照里的时间轴，缺失时按语音时长拆分。 */
export function resolvePlazaVoiceSegments(
  content: string,
  segmentsJson: string,
  durationMs: number
): VoiceTranscriptSegment[] {
  const stored = VoiceSegmentSplitter.decodeJson(segmentsJson)
  if (stored.length > 0) {
    return stored
  }
  const cleaned = content.replace(/\r\n/g, '\n').trim()
  if (cleaned.length === 0) {
    return []
  }
  if (durationMs > VoiceSegmentSplitter.minDurationMsForSlices) {
    const split = VoiceSegmentSplitter.split(cleaned, durationMs)
    if (split.length > 0) {
      return split
    }
  }
  const parts = cleaned
    .split(/\n\s*\n|\n/)
    .map((part: string) => part.trim())
    .filter((part: string) => part.length > 0)
  if (parts.length === 0) {
    return [{ startMs: 0, text: cleaned }]
  }
  const out: VoiceTranscriptSegment[] = []
  for (let i = 0; i < parts.length; i++) {
    out.push({ startMs: i === 0 ? 0 : 1, text: parts[i] })
  }
  return out
}
