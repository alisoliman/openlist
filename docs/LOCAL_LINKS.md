# Links to tasks and lists

Copy a link to a task or list and paste it in a note, a document or another app. The link still works after you rename or move the item.

## Copy a link

On the Mac, choose **Copy Link** in a task's or list's menu, or use the link button at the top of a list. For the selected task, choose **Task › Copy Link**.

On iPhone and iPad, choose **Copy link** in a task's menu. Lists don't offer it there.

## Open a link

A task link opens the task's details. A list link opens the list. On the Mac, a task opens over its list with its row in focus. If the row is inside a fold, the fold stays closed and the details still open.

In a Mac task note, click a link to open it, or ⌘-click while writing. A link alone on its line appears as a bookmark.

Archived items still open and stay archived. A link to something in Trash explains that it's unavailable, then works again if you restore the item. Following a link never restores or changes anything.

A duplicate gets its own link. The old link still opens the original.

## Where links work

A link works on the device and in the library where you copied it. It isn't a way to share: it holds no content, gives nobody access and contacts no server.

- A link copied on one Mac doesn't open on another, even when both sync through iCloud.
- With iCloud on, iPhone and iPad can open links from your other devices once the item has synced.
- Links keep working after you [restore a backup](LIBRARY_BACKUP.md) of the same library. Links from a different library don't open.

A link contains only random IDs. It has no task names, file paths or passwords.

## For contributors

```text
openlist://v1/<library-uuid>/task/<task-uuid>
openlist://v1/<library-uuid>/list/<list-uuid>
```

Openlist Dev uses `openlist-dev://`. Each edition opens only its own links. `LocalLink` builds and reads them. `LocalLinkNavigation` opens them on the Mac and `PhoneLinkRouter` on iPhone and iPad.

Keep these true:

- Generated IDs are lowercase. IDs and schemes are read in either case.
- Only `v1`, `task` and `list` are accepted. Reject credentials, ports, queries (even an empty `?`), fragments, percent-encoded parts, extra path parts and unknown versions.
- A task link to a line that is no longer a task fails with an explanation.
- Links wait until the library and window are ready, then open once each.
- The library ID is the SQLite store's `NSStoreUUIDKey`, read through Core Data. If it can't be read, links fail and content stays available. Never substitute a new ID.
- A backup keeps the library and item IDs. A new library needs its own. So would any future way to duplicate a library as an independent one.
- A literal copy of the database keeps its ID and counts as the same library. See Apple's [NSStoreUUIDKey](https://developer.apple.com/documentation/coredata/nsstoreuuidkey).

```sh
./Tools/run-local-links-checks.sh
```
