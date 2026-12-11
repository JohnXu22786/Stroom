import 'package:flutter/material.dart' hide Card;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/anki_provider.dart';
import '../providers/anki_actions.dart';
import '../models/card.dart';
import '../models/note.dart';
import '../models/deck.dart';
import '../../l10n/app_localizations.dart';

import '../../widgets/constrained_text.dart';

/// Simple card browser / search page.
class AnkiCardBrowser extends ConsumerStatefulWidget {
  final int? deckId; // null = all decks
  const AnkiCardBrowser({super.key, this.deckId});

  @override
  ConsumerState<AnkiCardBrowser> createState() => _AnkiCardBrowserState();
}

class _AnkiCardBrowserState extends ConsumerState<AnkiCardBrowser> {
  final _searchCtl = TextEditingController();
  List<Card> _allCards = [];
  List<Card> _filtered = [];
  Map<int, Note>? _searchableNotes;
  Future<Map<int, Note>?>? _searchableNotesLoading;
  int _searchGeneration = 0;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final cardDao = ref.read(ankiCardDaoProvider).value;
    if (cardDao == null) return;
    List<Card> cards;
    if (widget.deckId != null) {
      cards = await cardDao.listByDeck(widget.deckId!);
    } else {
      cards = await cardDao.all();
    }
    if (mounted) {
      final query = _searchCtl.text;
      setState(() {
        _allCards = cards;
        _filtered = query.trim().isEmpty ? cards : [];
        _loaded = true;
      });
      if (query.trim().isNotEmpty) _search(query);
    }
  }

  void _search(String q) {
    final query = q.trim().toLowerCase();
    final generation = ++_searchGeneration;
    if (query.isEmpty) {
      setState(() => _filtered = _allCards);
      return;
    }
    _applySearch(query, generation);
  }

  Future<void> _applySearch(String query, int generation) async {
    final notes = await _loadSearchableNotes();
    if (!mounted || generation != _searchGeneration) return;

    setState(() {
      _filtered = _allCards.where((c) {
        if (c.id.toString().contains(query)) return true;
        return notes?[c.note_id]?.fields.any(
              (field) => field.toLowerCase().contains(query),
            ) ??
            false;
      }).toList();
    });
  }

  Future<Map<int, Note>?> _loadSearchableNotes() async {
    final cachedNotes = _searchableNotes;
    if (cachedNotes != null) return cachedNotes;
    final loading = _searchableNotesLoading;
    if (loading != null) {
      try {
        return await loading;
      } catch (_) {
        return null;
      }
    }

    final request = _fetchSearchableNotes();
    _searchableNotesLoading = request;
    try {
      return await request;
    } finally {
      if (identical(_searchableNotesLoading, request)) {
        _searchableNotesLoading = null;
      }
    }
  }

  Future<Map<int, Note>?> _fetchSearchableNotes() async {
    try {
      final noteDao = await ref.read(ankiNoteDaoProvider.future);
      final notes = await noteDao.all();
      final byId = {for (final note in notes) note.id: note};
      _searchableNotes = byId;
      return byId;
    } catch (_) {
      return null;
    }
  }

  Future<Note?> _loadNote(int nid) async {
    final noteDao = ref.read(ankiNoteDaoProvider).value;
    if (noteDao == null) return null;
    return noteDao.get(nid);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: ConstrainedText(
          l10n.ankiBrowseCardsTooltip,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        centerTitle: true,
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: _searchCtl,
              decoration: InputDecoration(
                hintText: l10n.ankiBrowserSearchHint,
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                suffixIcon: _searchCtl.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchCtl.clear();
                          _search('');
                        },
                      )
                    : null,
              ),
              onChanged: _search,
            ),
          ),
          Expanded(
            child: !_loaded
                ? const Center(child: CircularProgressIndicator())
                : _filtered.isEmpty
                    ? Center(
                        child: Text(
                          l10n.ankiBrowserEmpty,
                          style: TextStyle(color: cs.onSurfaceVariant),
                        ),
                      )
                    : ListView.builder(
                        itemCount: _filtered.length,
                        itemBuilder: (ctx, i) {
                          final card = _filtered[i];
                          return FutureBuilder<Note?>(
                            future: _loadNote(card.note_id),
                            builder: (ctx, snap) {
                              final note = snap.data;
                              final front = note?.fields.isNotEmpty == true
                                  ? note!.fields[0]
                                  : l10n.ankiNoCardContent;
                              return ListTile(
                                leading: _queueIcon(card.queue.value),
                                title: ConstrainedText(
                                  front,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  'ivl=${card.interval}d  factor=${(card.ease_factor / 10).round()}%  reps=${card.reps}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                                trailing: IconButton(
                                  icon: Icon(Icons.delete_outline,
                                      color: cs.error),
                                  onPressed: () {
                                    ref
                                        .read(ankiActionsProvider)
                                        .removeNote(card.note_id);
                                    _load();
                                  },
                                ),
                              );
                            },
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }

  Widget _queueIcon(int queue) {
    switch (queue) {
      case 0:
        return const Icon(Icons.fiber_new, color: Colors.blue, size: 20);
      case 1:
      case 3:
        return const Icon(Icons.timelapse, color: Colors.orange, size: 20);
      case 2:
        return const Icon(Icons.replay, color: Colors.green, size: 20);
      default:
        return const Icon(Icons.block, color: Colors.grey, size: 20);
    }
  }

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }
}
