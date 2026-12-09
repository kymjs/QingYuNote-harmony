import { NoteApiClient, ProfileBody } from '../../services/NoteApiClient'
import { PreferencesService } from '../../services/PreferencesService'
import { AppContextHolder } from '../../services/AppContextHolder'
import { Logger } from './Logger'

/** 与 Flutter `isQingyuMember` / AI 会员闸门一致。 */
export function isQingyuMemberProfile(profile: ProfileBody | null): boolean {
  if (profile === null) {
    return false
  }
  if (profile.membership_is_lifetime === true) {
    return true
  }
  const level = (profile.membership_level ?? '').trim()
  return level === 'active' || level === 'lifetime'
}

/**
 * 非轻羽云会员不得关闭笔记加密：检测到非会员且本地为关时立刻写回开启，
 * 经 PreferencesService.setNoteEncryptionEnabled 触发全量加解密与远端推送。
 *
 * profile 为空时先读缓存；fetchRemoteIfNeeded 为 true 时再尝试拉远端。
 * 仍无可用资料时不做判定。
 */
export async function enforceNoteEncryptionEnabledIfNonMember(
  profile: ProfileBody | null = null,
  fetchRemoteIfNeeded: boolean = true
): Promise<void> {
  const prefs = PreferencesService.getInstance()
  const ctx = AppContextHolder.tryGetContext()
  if (ctx) {
    await prefs.init(ctx)
  }

  let resolved: ProfileBody | null = profile
  if (resolved === null) {
    try {
      const cached = await prefs.getCachedUserProfile()
      if (cached !== null) {
        resolved = cached as ProfileBody
      }
    } catch (_) {
    }
  }
  if (resolved === null && fetchRemoteIfNeeded) {
    try {
      if (await prefs.isUserLoggedIn() && !(await prefs.isGuestMode())) {
        const remote = await NoteApiClient.getInstance().fetchProfile()
        if (remote !== null) {
          resolved = remote
        }
      }
    } catch (error) {
      Logger.warn('NoteEncryptionMembership',
        `fetchProfile failed: ${JSON.stringify(error)}`)
    }
  }
  if (resolved === null) {
    return
  }
  if (isQingyuMemberProfile(resolved)) {
    return
  }
  const enabled = await prefs.getNoteEncryptionEnabled()
  if (enabled) {
    return
  }
  try {
    await prefs.setNoteEncryptionEnabled(true)
  } catch (error) {
    Logger.warn('NoteEncryptionMembership',
      `force enable encryption failed: ${JSON.stringify(error)}`)
  }
}
