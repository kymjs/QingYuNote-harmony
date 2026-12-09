import { NoteSettingsDocument } from '../common/model/NoteSettingsDocument'
import { NoteSettingsService } from './NoteSettingsService'
import { PreferencesService } from './PreferencesService'
import { WebDAVClient } from './WebDAVClient'
import { Logger } from '../common/utils/Logger'
import { enforceNoteEncryptionEnabledIfNonMember } from '../common/utils/NoteEncryptionMembership'

/** 笔记设置 WebDAV 同步（与 Flutter `NoteSettingsRemoteSync` 对齐）。 */
export class NoteSettingsRemoteSync {
  private static instance: NoteSettingsRemoteSync = new NoteSettingsRemoteSync()

  static getInstance(): NoteSettingsRemoteSync {
    return NoteSettingsRemoteSync.instance
  }

  private async canSync(): Promise<boolean> {
    if (!(await PreferencesService.getInstance().canRunCloudSync())) {
      return false
    }
    if (await PreferencesService.getInstance().isAuthInvalid()) {
      return false
    }
    try {
      await WebDAVClient.getInstance().requireConfig()
      return true
    } catch (_) {
      return false
    }
  }

  private async payloadForUpload(doc: NoteSettingsDocument): Promise<NoteSettingsDocument> {
    if (doc.updatedAt > NoteSettingsDocument.pristineUpdatedAt) {
      return doc
    }
    const stamped = new NoteSettingsDocument(
      Date.now(),
      doc.quickActionBarEnabled,
      doc.folderModeEnabled,
      doc.version,
      doc.locallyModified,
      doc.appLockEnabled,
      doc.appLockPasswordEnc,
      doc.noteEncryptionEnabled,
      doc.notesTabFolderFileView
    )
    await NoteSettingsService.getInstance().applyRemoteDocument(stamped)
    return stamped
  }

  async pushIfPossible(doc: NoteSettingsDocument): Promise<void> {
    if (!(await this.canSync())) {
      return
    }
    try {
      const payload = await this.payloadForUpload(doc)
      await WebDAVClient.getInstance().uploadNoteSettingsDocument(payload)
    } catch (error) {
      Logger.warn('NoteSettingsRemoteSync',
        `push failed: ${JSON.stringify(error)}`)
    }
  }

  async syncWithRemote(): Promise<void> {
    try {
      if (!(await this.canSync())) {
        return
      }
      const local = await NoteSettingsService.getInstance().exportDocument()
      let remote: NoteSettingsDocument | null = null
      try {
        remote = await WebDAVClient.getInstance().fetchNoteSettingsDocument()
      } catch (error) {
        Logger.warn('NoteSettingsRemoteSync',
          `fetch failed: ${JSON.stringify(error)}`)
        return
      }
      if (remote === null) {
        await this.pushIfPossible(local)
        return
      }
      if (!local.locallyModified &&
        remote.updatedAt > NoteSettingsDocument.pristineUpdatedAt) {
        await NoteSettingsService.getInstance().applyRemoteDocument(remote)
        return
      }
      if (remote.updatedAt > local.updatedAt) {
        await NoteSettingsService.getInstance().applyRemoteDocument(remote)
        return
      }
      if (local.updatedAt > remote.updatedAt) {
        await this.pushIfPossible(local)
        return
      }
      if (local.contentEquals(remote)) {
        return
      }
      await NoteSettingsService.getInstance().applyRemoteDocument(remote)
    } finally {
      // 非会员不得关闭加密：远端同步后立刻纠正。
      await enforceNoteEncryptionEnabledIfNonMember(null, false)
    }
  }
}
