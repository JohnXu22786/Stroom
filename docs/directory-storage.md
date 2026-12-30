# Directory storage

After unified cutover, user files have two physical directory roots:
`files` holds the picture, video, text, and TTS-audio libraries, and
`attachments` holds chat attachments. `pictures`, `videos`, `texts`, and
`tts_audio` are logical typed views over `files`; before cutover, those four
names remain separate legacy physical roots for startup migration. A file's
root-relative path, including its extension, is its identity. Listing scans
the directory; there is no runtime manifest database, content-hash address,
deduplication, or persistent file index. Legacy records are read only by the
startup cutover and backup import converters.

## Contract

Use `DirectoryStore.native(root, documentsPath: documents.path)` with the
trusted application documents directory, or `DirectoryStore.web(root)`. Each
instance is scoped to one library root. Keep the root and relative path
together in references. Use actual filenames including extensions, with
slash-separated components. Names starting with `.stroom-tmp-` are reserved
for unpublished writes.

- `list()` scans the root. `list('notes')` returns immediate children, each
  with a root-relative `path` and `isFolder`. Empty directories persist.
- Create parents first with `createFolder(path)`. That method,
  `write(path, bytes)` and `copy(source, destination)` return the actual path.
  A collision adds ` (2)`, ` (3)`, etc. before the final file extension.
  Folder names stay whole.
- `read(path)` returns bytes. `write(path, bytes, replace: true)` replaces only
  an existing exact file. `nativePath(path)` resolves an existing regular file
  for a player or exporter and returns null on Web. Resolve again after a move.
- `move(source, destination)` also handles renaming. Surface
  `DirectoryConflict` to the user for an occupied destination. `delete(path)`
  removes a subtree. Confirm destructive actions in the calling UI.
- Invalid paths raise `ArgumentError`. Missing or unexpected entries raise
  `StateError`. I/O failures propagate.

On disk, a write stages bytes beside the destination and renames after
flushing. App operations serialize within one Dart isolate. A scan observes
external edits on the next call. Links are excluded and paths are checked
component by component. The documents directory is app-controlled. These
checks cannot guard against another process swapping directories during a call
or after a native path has been returned.

Web uses the IndexedDB database `stroom_directories`. Keys are `root/path` for
bytes and `root/path/` for directory markers. A transaction covers name
selection and mutation, including subtree operations. No new storage
permission is required.

## Library adapter

The media and text library facades produce transient UI records from directory
entries. In legacy directory mode, each facade reads its own root. After unified
cutover, `pictures`, `videos`, `texts`, and `tts_audio` are logical aliases for
the shared `files` root on both native and Web. Web DirectoryStore keys use
`files/<relative-path>`, while a Web task output resolved through a typed
library can retain an alias such as `texts/<relative-path>`. DirectoryMode
resolves either prefix to the shared root. On canonical `files` move events,
`TaskReferences` updates task paths while preserving a typed prefix where the
task uses one. Text edits are also published under the canonical root and apply
the existing content/version update to text-task references. `attachments`
stays separate. Records keep exact root-relative IDs and storage paths. For new
producers, call the facade's `library.save(folder, name, format, bytes)` and
keep the returned record.
Resolve its ID again for native playback or Web export. Renames, moves, and
deletes use the canonical root and publish file path changes to task references;
a null target means deletion. Match the whole path or a
slash-delimited subtree.

The `.mov`, `.flv`, `.avi`, `.mpeg`, and `.mpg` extensions can hold audio or
video, so they do not select a typed root from the suffix alone. Native
directory-backed lists and projected actions use a bounded local content probe
to classify confirmed audio-only files into the audio view; an unknown or
unavailable probe keeps the extension-based video classification. Native open
uses the same probe and video fallback. Web skips native probing and routes
these ambiguous containers to the browser video viewer.

For audio, optional source text for `lessons/one.wav` lives in
`lessons/one.wav.txt` as UTF-8. The audio library reserves `.txt` for these
companions. Scans skip their contents. Read the latest text on playback or
regeneration. They move and copy with the audio, including during folder
operations. Backups preserve companions. Both time fields use modification
time because portable creation time is unavailable. IndexedDB stores a browser
File at each library file key, so size and modification time are available
without reading media bytes.

## Startup cutover and legacy conversion

Startup performs the cutover after legacy data-format migration and before
opening the application. The native flow reads every indexed payload first,
preserves unindexed files, stages and verifies complete sibling trees,
snapshots persisted references, rewrites exact path fields, then renames each
root and writes a completion marker. An interrupted native attempt restores
the prior roots and references before startup reads them again. The old trees
remain in a private recovery directory after success.

Web stages in a separate IndexedDB database and leaves the legacy database in
place as a recovery source. It writes each target idempotently and stores the
completion marker last. If startup fails before the marker, the next attempt
can repeat publication. After cutover, Web reads and writes by `root/path`
keys in `stroom_directories`; trailing-slash keys represent empty folders.

Backups walk the active trees, preserve empty folders, companions and files
without legacy records, and restore through DirectoryStore. Version 3 archives
store paths and directory entries directly and do not synthesize hash IDs or
record indexes. Legacy hash-era imports convert indexed media and attachment
entries through the deterministic path planner and rewrite selected task and
conversation path fields. Legacy orphan cleanup rules do not apply after
cutover.

The migration is fail-closed: missing indexed content or an unsafe path blocks
startup with the existing localized startup failure state. Native disk-space
preflight uses the existing free-space utility and known payload sizes;
platforms that cannot report capacity proceed and retain originals on write
failure. Web quota failures leave the legacy database intact and the completion
marker unset. Migration progress uses the existing startup progress surface.
The native recovery copy is retained for manual recovery and is not
automatically pruned. The data-format v2 sentinel makes older versions refuse a
directory installation.

## Chat attachments

Attachment cutover happens only after conversation, draft and task references
have been converted. Give each copy its own destination, including edits.
Reserve a distinct, unoccupied path for each missing original so a new import
cannot revive it. Store the exact returned `attachments/...` path and preserve
the original display name separately. Never parse a suffix to resolve a
reference. A message checksum verifies manual repairs. The sender checks it
before trusting an unrecognized video container or a document whose detected
signature conflicts with its declared MIME type.

PDFs require a PDF header. For other documents, an absent signature is normal
for formats such as Office archives. Preserve their declared type when reading
edits from disk. If the file changes format and the new format has no
recognized signature, the user must reattach it under the new name to update
its type.

Directory mode reads the current source on send. Images compress on demand and
large native PDFs upload again because external replacements can preserve both
name and size. Web attachments use IndexedDB Blobs for bounded reads.

## Refresh, previews and task references

Directory scans are the source of the list shown by each tab. Startup
integrity validation scans each canonical library root once: unified mode scans
`files` and `attachments`, while legacy mode scans `pictures`, `videos`,
`texts`, `tts_audio`, and `attachments` independently. If a root cannot be
read, startup reports validation as unavailable and can be retried after access
is restored; it does not treat the scan failure as proven corruption. An
external rename is discovered at refresh. If the old path no longer exists,
reselect the file in the affected draft or task. A new selection records byte
length and modification time. A replacement preserving both values cannot be
distinguished reliably. Image and video thumbnails live in bounded memory
caches keyed by path and version. No thumbnail files are created on disk.
The audio list reads up to 4 KiB of each WAV header to derive duration for
PCM and floating-point recordings. The Web gallery reads browser-supported
video metadata from the stored Blob. Unknown durations are omitted.

Select both task history and the corresponding media when moving a workflow
to another installation. Restore updates versions only for selected libraries.
A local file in a deselected library is never assumed to be the original
output solely because the paths match.
