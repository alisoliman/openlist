# Library backup and restore

A library backup is a complete copy of Openlist you can restore on a Mac: lists, tasks, notes, files, labels, Trash, calendar records and history. Openlist for Mac also takes one for you each day.

**Backups are not encrypted.** They can include private notes, files and the history of things you've since deleted. Keep them somewhere private. Deleting something in Openlist doesn't remove it from backups you already have.

## Back up your library

On the Mac, open **Settings › Data and sync** and choose **Back Up Library…**. Pick a new name and place. Openlist checks the backup before it finishes and never replaces an existing file.

The backup holds what is on this Mac at that moment. If iCloud is still downloading, wait for it to finish first. A backup stops with an error if a file or list it needs hasn't arrived.

## Daily snapshots

**Back up library**, on the same page, is set to **Daily** by default. Openlist takes one snapshot on each day it runs and keeps the newest 14. Open its menu and choose **Show Snapshots in Finder** to see them, or **Off** to stop.

Snapshots are on the same Mac as your library. Copy one to another disk to protect against losing the Mac.

## Restore a backup

1. Choose **Restore Backup…** and select an `.openlistbackup` file.
2. Check the preview. Nothing has changed yet.
3. Choose **Restore and Quit**.
4. Open Openlist again to finish.

The restored library replaces the one shown on this Mac. The two aren't merged. The restored copy is local and doesn't sync with iCloud. Your original library is kept, along with a backup made just before the switch.

Your week start, date reading, completed-task setting, hours and estimates come back with the library. Appearance, shortcuts, permissions, connected calendars, assistant connections and sync settings stay as they are on this Mac. Work that was running when the backup was made is paused at its last recorded time. Past reminders don't fire again.

If a save problem stops Openlist from quitting, choose **Quit Openlist** to try again or **Cancel Pending Restore** to keep your current library.

## Return to your original library

Choose **Return to Original Library…**, then open Openlist again after it quits. Your original library and preferences return, with iCloud as it was. Changes made in the restored copy aren't added, but the copy is kept.

**Show Recovery Files** opens the folder with your original library's recovery backups and restored copies. Openlist never cleans it up. Don't delete the restored copy you're using.

## Limits

A backup can hold up to one million records, 64 MB of text and other data, and 256 MB of files, with no file over 128 MB. Larger libraries can't be backed up this way.

There is no backup encryption, cloud destination, import from other apps or merging.

## iPhone and iPad

Openlist for iPhone and iPad doesn't make or restore library backups. With iCloud on, your library syncs to your Mac, where the daily snapshot includes it. iCloud sync alone isn't a backup, because deletions sync too. Without iCloud, use **Settings › Export as Markdown** to keep a readable copy of your text.

## Backup or Markdown export

Use a backup to rebuild Openlist. Use a Markdown export to read your lists elsewhere. An export can't restore your library, and it leaves out history.

## For contributors

An `.openlistbackup` package holds `manifest.json`, `library.json` and `Media/<digest>`. The current format is 7, and formats 1 to 7 can be read. `LibraryBackup.swift` has the version and validation, `LibraryBackupRecords.swift` the records, `LibraryBackupPackage.swift` the files, and `LibraryRestoreStorage.swift` the restore.

When you add a model or stored field, update the records, the version rules, `BackupSnapshotReader`'s list of older schemas and its checks. Schema-coverage checks fail on an omitted field. Optional edit stamps read as unknown when absent.

Keep these true:

- A backup covers every stored field of all nine models. It never copies a live SQLite file or changes the source.
- Export reads a pinned query generation. Missing media stops it rather than falling back to newer cached bytes. Only records that never stored bytes may read a legacy file.
- File names from a package are never used as paths. Reading rejects symbolic links and path traversal, and checks sizes and SHA-256 digests.
- Links that two devices left broken for good are written as the app shows them: a line whose parent is gone goes to the top of its list, a loop is opened at one line, and a deleted section or label is left out. The library isn't changed.
- In a package, missing live references, duplicate IDs and cycles between lines are rejected. History may outlive its subject. An unresolved parent list is allowed.
- Restoring builds a separate local store that keeps the backup's library and item IDs, so [local links](LOCAL_LINKS.md) still work.
- The next launch checks the staged store before opening any container, writes the recovery backup, then changes one selection record atomically. Interrupting it leaves either the old or the new library complete.
- A missing or unreadable selected store is never replaced by an empty one.
- Opening an older closed library migrates a private copy, never the original. An unknown schema is refused.
- A pending restore prepared by another format version must be cancelled and chosen again.
- Reminders and widgets are rebuilt from the selected library. This can safely run again after an interruption.

`LibraryRecovery`, beside the original store, holds `Backups` and `Generations`. Snapshots are in `Openlist/Backups` in the app's Application Support folder. Only files named as snapshots are pruned.

```sh
./Tools/run-library-backup-checks.sh
./Tools/run-application-quit-checks.sh
```

Check the file chooser, preview, quit and relaunch by hand. The checks don't use a real iCloud account. Apple's notes on [copying a store](https://developer.apple.com/documentation/technotes/tn3163-understanding-the-synchronization-of-nspersistentcloudkitcontainer) and [SwiftData history](https://developer.apple.com/videos/play/wwdc2023/10189/?time=376) explain the copy step.
