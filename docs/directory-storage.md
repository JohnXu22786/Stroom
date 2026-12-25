# Directory storage rollout

Work targets `next-filesys-rebuild` only. The first step adds an isolated store.
Existing installations continue using their current readers and writers until
the migration and all callers are ready. Do not point this store at live legacy
data or enable dual writes.

## Contract

Use `DirectoryStore.native(root, documentsPath: documents.path)` with the
trusted application documents directory, or `DirectoryStore.web(root)`.
Each instance is scoped to one of `pictures`, `videos`, `texts`, `tts_audio`
and `attachments`. Keep the root and relative path together in references.
Use actual filenames including extensions, with slash-separated components.
Names starting with `.stroom-tmp-` are reserved for unpublished writes.
There is no content ID, deduplication table or persistent directory cache.

- `list()` scans the root. `list('notes')` returns its immediate children,
  each with a root-relative `path` and `isFolder`. Empty directories persist.
- Create parents first with `createFolder(path)`. That method, `write(path, bytes)`
  and `copy(source, destination)` return the actual path. A collision adds
  ` (2)`, ` (3)`, etc. before the final file extension. Folder names stay whole.
- `read(path)` returns bytes. `write(path, bytes, replace: true)` replaces only
  an existing exact file. `nativePath(path)` resolves an existing regular file
  for a player or exporter and returns null on Web. Resolve again after a move.
- `move(source, destination)` also handles renaming. Surface `DirectoryConflict`
  to the user for an occupied destination. `delete(path)` removes a subtree.
  Confirm destructive actions with the user in the calling UI.
- Invalid paths raise `ArgumentError`. Missing or unexpected entries raise
  `StateError`. I/O and database failures propagate.

On disk a write stages bytes beside the destination and renames after flushing.
App operations serialize within one Dart isolate. Route mutations through that
isolate. A scan observes external edits on the next call. Links are excluded
and paths are checked component by component. The documents directory is
app-controlled. These checks cannot guard against another process swapping
directories during a call or after a native path has been returned.

Web uses a separate IndexedDB database `stroom_directories`. Keys are
`root/path` for bytes and `root/path/` for directory markers. A single
transaction covers name selection and mutation, including subtree operations.
No new storage permission is required.

## Cutover plan

1. Stage the legacy conversion at startup before any library opens. Show progress,
   preserve empty folders and independent duplicate files, and keep a temporary
   old-to-new reference map for rewriting consumers. Verify counts and contents
   before committing. Support retries after interruption and restart after success.
2. Switch the media and text libraries, TTS, attachments and chat references
   together. Update previews, editors, playback, sharing, import and export.
   Repair references on rename, move and deletion. Invalidate affected caches.
3. Update backup, restore, transfer and cleanup to walk directories directly.
   Keep unrelated business databases, integrity checks and permission boundaries.
   Test old backups, interrupted restores, new installations and upgrades on
   native and Web before removing legacy manifests, hash locks and migration debris.
