# Unified files browser rollout seam

`FilesPage` hosts `UnifiedFilesBrowserPage` inside the existing Files navigation
surface. The unified page owns the directory tree, location and breadcrumbs,
category filters, search, list/grid display, selection preview, preferences, and
the single `listenForLibraryRefresh` subscription for the `files` root. It reads
and mutates the ordinary filesystem through `DirectoryMode.store('files')`.
On compact layouts, selecting a file opens its bounded preview in a modal sheet;
the same preview content is used in the wide side panel.

The existing typed pages remain mounted in `FilesPage` and are reachable through
the unified page's back action. This keeps their editors, import flows, and
specialized media actions available during the migration. The next action stage
should extend the unified toolbar's one create entry and move copy/move actions
onto the top panel, reusing the existing destination-folder picker behavior.
The media-tools stage should add its tool entry at the same page-level action
scope. Both stages should keep the unified page as the owner of navigation and
refresh, and should not add a second root refresh listener.

Stage 04c owns replacing the current create-folder callback with the single
creation and import menu. Stage 05 owns media-specific actions, duration probing
and thumbnail options. Until those land, the original gallery and audio pages
remain available. List and grid show the size and modification time supplied
by the directory snapshot without opening media players to probe every row.

On first use the browser preserves a reordered legacy tab sequence between All
and Other. The unchanged legacy order uses the new default category sequence.
If legacy views disagree, the first explicitly saved list or grid choice in
legacy tab order wins. Audio has no saved mode. Saved unified choices take
precedence and the browser leaves legacy preferences intact.
