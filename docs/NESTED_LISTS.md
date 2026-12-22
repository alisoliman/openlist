# Nested lists

Put one list inside another to keep a larger project together. Each nested list has its own tasks, notes, icon, colour and settings.

## Create and move nested lists

On the Mac, open a list's **…** menu, or right-click it in the sidebar or **Lists**, and choose **New Child List**. Choose **Move List…** to put an existing list inside another or back at the top level.

On iPhone and iPad, open a list's **⋯** menu and choose **New list inside**. To move a list, choose **Icon & colour**, then **Move**.

Nested lists appear on their parent's page. On the Mac they also sit under it in the sidebar. The Mac's **Lists** page shows only top-level lists.

Moving a list keeps its contents, appearance and [links](LOCAL_LINKS.md). A list can't go inside itself, a list it contains, or an archived list. The Inbox can't be nested or hold other lists.

Only top-level lists can be pinned to the Mac sidebar or placed in a section. Nested lists follow their parent.

## Show only tasks

On the Mac, **Show Tasks Only** hides notes and headings without changing them. The choice stays on that Mac.

## Archive

Archiving a list also puts its nested lists out of use. Their tasks leave Today, planning, reminders, badges and widgets. Unarchiving it brings them back, except any you archived separately.

On the Mac, a nested list you archived on its own folds under **Archived** on its parent's page.

## Trash

Moving a list to Trash takes its nested lists, tasks, notes and files with it as one item. Restoring that item brings everything back. A nested list you deleted earlier stays a separate item.

If the parent is gone or still in Trash when you restore a nested list, the list returns at the top level. Erasing an item from Trash can't be undone.

## Duplicate and export

- **Duplicate** on the Mac copies a list with everything nested in it, including archived lists. Items already in Trash aren't copied. A copy of a nested list goes beside the original.
- **Export as Markdown…** on the Mac writes a folder with one linked file per list and their shared files. A list without nested lists becomes one Markdown file, with an assets folder if needed.
- A [library backup](LIBRARY_BACKUP.md) keeps the whole arrangement, including Trash.

## For contributors

`TaskList.parentListID` is the only record of ownership. Tasks belong to a list through `listID`. Indentation, sections, pins and links never imply ownership. `ListHierarchy` holds the rules, `Store+Trash` retention, `Store+Copies` copying and `MarkdownExporter` export.

Keep these true:

- Records can sync in any order. A missing parent shows the list at the top level and keeps the reference, so a later arrival reconnects it.
- An imported cycle is broken the same way each time, for display only. Never erase ownership to repair it.
- Lists and lines that arrive under a parent in Trash leave active screens at once and join its Trash item.
- Missing or erased parents never cause new records to be erased.
- Copies get new list, line and file IDs, and their history belongs to the copy.

Changing stored fields also needs the [iCloud schema step](RELEASING.md#icloud-schema).

```sh
./Tools/run-nested-list-checks.sh
./Tools/run-nested-list-migration-checks.sh
```
