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

## Library adapter

With `DirectoryMode.enabled` (default off), the four library facades produce
transient UI records. Their IDs and storage paths are exact root-relative paths.
Do not use the legacy hash or the generated ID of an unsaved record. For new
producers call the facade's `library.save(folder, name, format, bytes)` and keep
the **returned** record. Resolve its ID again for native playback or Web export.
Use `DirectoryMode.onChange(root, from, to)` to update downstream references.
A null target means deletion. Match the whole path or a slash-delimited subtree.

For audio the optional source text of `lessons/one.wav` lives in
`lessons/one.wav.txt` as UTF-8. The audio library reserves .txt for these
companions. Scans skip the contents of these files. Read the latest text on
playback or regeneration. They move and copy alongside the audio, including within empty
and nested folder operations. Keep these ordinary files during backup.
Both time fields use the modification time because a portable creation time
is unavailable. IndexedDB stores a browser File at each library file key,
so size and modification time are available without reading media bytes.

## Active cutover

Startup runs one cutover after legacy data-format migration and before opening
the application. The native flow reads every indexed payload first, preserves
unindexed files, stages and verifies complete sibling trees, snapshots persisted
references, rewrites exact path fields, then renames each root and writes a
completion marker. An interrupted native attempt restores the prior roots and
references before startup reads them again. The old trees remain in a private
recovery directory after success.

Web stages in a separate IndexedDB database and leaves the legacy database in
place. It writes each target idempotently and stores the completion marker last.
If startup fails before the marker, the next attempt can repeat publication.

Backups walk the active trees, preserve empty folders, companions and unindexed
files, and restore through DirectoryStore. Legacy hash-era imports convert
indexed media and attachment entries through the same deterministic path planner
and rewrite selected task and conversation path fields. Directory-mode cleanup
does not apply legacy manifest orphan rules.

The migration is fail-closed: missing indexed content or an unsafe path blocks
startup with the existing localized startup failure state. Native disk-space
preflight uses the existing free-space utility and the known payload sizes;
platforms that cannot report capacity proceed and still retain their originals
on write failure. Web quota failures leave the legacy database intact and the
completion marker unset. Migration progress uses the existing startup progress
surface. The native recovery copy is retained for manual recovery and is not
automatically pruned. The data-format v2 sentinel makes older versions refuse a
directory-mode installation.

## Chat attachment cutover

Keep `AttachmentStorage.directoryMode` off until conversation, draft and task
references have been converted. Give each copy its own destination, including
edits. Reserve a distinct, unoccupied path for each missing original so a new
import cannot revive it. Store the exact returned `attachments/...` path and
preserve the original display name separately. Never parse a suffix to resolve a
reference. The checksum in a message verifies manual repairs. The sender also
checks it before trusting an unrecognized video container or a document whose
detected signature conflicts with its declared MIME type.

PDFs require a PDF header. For other documents, an absent signature is normal
for formats such as Office archives. Preserve their declared type when reading
edits from disk. If the file changes format and the new format has no recognized
signature, the user must reattach it under the new name to update its type.

Directory mode reads the current source on send. Images compress on demand and
large native PDFs upload again because external replacements can preserve both
the name and size. Web attachments use IndexedDB Blobs for bounded reads.
