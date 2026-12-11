import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../models/chat_message.dart';
import 'chat/chat_types.dart';
import '../providers/conversation_provider.dart';

import '../widgets/constrained_text.dart';

// ============================================================================
// Data classes for search results
// ============================================================================

/// A match found within a single message.
class SearchResultMatch {
  final ChatMessage message;
  final int matchStart;
  final int matchEnd;

  const SearchResultMatch({
    required this.message,
    required this.matchStart,
    required this.matchEnd,
  });

  String get messageId => message.id;
}

/// A conversation that contains one or more matches.
class SearchResult {
  final Conversation conversation;
  final List<SearchResultMatch> matches;

  const SearchResult({required this.conversation, required this.matches});

  int get matchCount => matches.length;
}

// ============================================================================
// Message Search Page
// ============================================================================

/// Full-screen page for searching message content across all conversations.
///
/// Returns the selected conversation, message, and query when a result is
/// selected via [Navigator.pop].
class MessageSearchPage extends ConsumerStatefulWidget {
  const MessageSearchPage({super.key});

  @override
  ConsumerState<MessageSearchPage> createState() => _MessageSearchPageState();

  // --------------------------------------------------------------------------
  // Static helpers (also used by tests)
  // --------------------------------------------------------------------------

  /// Search message content across all [conversations] for [query].
  /// Returns results sorted by match count descending.
  static List<SearchResult> searchMessageContents(
    List<Conversation> conversations,
    String query,
  ) {
    if (query.trim().isEmpty) return [];

    final lowerQuery = query.toLowerCase().trim();
    final results = <SearchResult>[];

    for (final conv in conversations) {
      final matches = <SearchResultMatch>[];
      for (final msg in conv.messages) {
        for (final (matchStart, matchEnd) in caseInsensitiveMatchOffsets(
          msg.content,
          lowerQuery,
        )) {
          matches.add(
            SearchResultMatch(
              message: msg,
              matchStart: matchStart,
              matchEnd: matchEnd,
            ),
          );
        }
      }
      if (matches.isNotEmpty) {
        results.add(SearchResult(conversation: conv, matches: matches));
      }
    }

    // Sort by match count descending, then by conversation title
    results.sort((a, b) {
      final cmp = b.matchCount.compareTo(a.matchCount);
      if (cmp != 0) return cmp;
      return a.conversation.title.compareTo(b.conversation.title);
    });

    return results;
  }

  /// Extract a snippet of text around the match for display.
  /// Returns at most ~87 characters with the match in the center.
  static String getSnippet(String text, int matchStart, int matchEnd) {
    const contextChars = 40;
    final textLen = text.length;

    int snippetStart = matchStart - contextChars;
    int snippetEnd = matchEnd + contextChars;

    if (snippetStart < 0) snippetStart = 0;
    if (snippetEnd > textLen) snippetEnd = textLen;

    String snippet = text.substring(snippetStart, snippetEnd);

    if (snippetStart > 0) snippet = '…$snippet';
    if (snippetEnd < textLen) snippet = '$snippet…';

    return snippet;
  }
}

class _MessageSearchPageState extends ConsumerState<MessageSearchPage> {
  final TextEditingController _searchController = TextEditingController();
  final MaterialStatesController _searchHintStates = MaterialStatesController();
  List<SearchResult> _results = [];
  String _query = '';
  String? _searchError;
  bool _isSearching = false;
  int _searchGeneration = 0;
  Timer? _searchDebounce;
  Future<List<Conversation>>? _searchLoad;

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _searchHintStates.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    final query = value.trim();
    final generation = ++_searchGeneration;
    setState(() {
      _query = query;
      _results = [];
      _searchError = null;
      _isSearching = query.isNotEmpty;
    });
    _searchDebounce?.cancel();
    if (query.isEmpty) {
      setState(() => _isSearching = false);
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 250), () {
      unawaited(_searchRepository(query, generation));
    });
  }

  Future<List<Conversation>> _loadSearchConversations() {
    final activeLoad = _searchLoad;
    if (activeLoad != null) return activeLoad;

    final load = ref
        .read(conversationsProvider.notifier)
        .loadConversationsForSearch();
    _searchLoad = load;
    return load.whenComplete(() {
      if (identical(_searchLoad, load)) _searchLoad = null;
    });
  }

  Future<void> _searchRepository(String query, int generation) async {
    if (query.trim().isEmpty) return;
    try {
      final conversations = await _loadSearchConversations();
      if (!mounted || generation != _searchGeneration || _query != query)
        return;
      setState(() {
        _results = MessageSearchPage.searchMessageContents(
          conversations,
          query,
        );
        _isSearching = false;
      });
    } catch (_) {
      if (!mounted || generation != _searchGeneration || _query != query)
        return;
      setState(() {
        _searchError = '搜索失败，请稍后重试';
        _isSearching = false;
      });
    }
  }

  void _retrySearch() {
    final query = _query.trim();
    if (query.isEmpty) return;

    final generation = ++_searchGeneration;
    setState(() {
      _searchError = null;
      _results = [];
      _isSearching = true;
    });
    unawaited(_searchRepository(query, generation));
  }

  void _onResultTapped(SearchResult result) {
    Navigator.of(context).pop({
      'conversationId': result.conversation.id,
      'messageId': result.matches.first.messageId,
      'query': _query.trim(),
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final localizations = AppLocalizations.of(context)!;

    return Scaffold(
      appBar: AppBar(
        title: ConstrainedText(
          localizations.messageSearchTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: Column(
        children: [
          // ── Search input ──
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: cs.surface,
              border: Border(
                bottom: BorderSide(color: cs.outlineVariant, width: 0.5),
              ),
            ),
            child: Semantics(
              hint: localizations.messageSearchHint,
              child: TextField(
                controller: _searchController,
                statesController: _searchHintStates,
                autofocus: true,
                onChanged: _onSearchChanged,
                decoration: InputDecoration(
                  hint: ExcludeSemantics(
                    child: ConstrainedInputHint(
                      localizations.messageSearchHint,
                      statesController: _searchHintStates,
                    ),
                  ),
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () {
                            _searchController.clear();
                            _onSearchChanged('');
                          },
                        )
                      : null,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ),
          ),

          // ── Results or empty state ──
          Expanded(
            child: _query.trim().isEmpty
                ? _buildInitialState(cs)
                : _searchError != null
                ? _buildSearchErrorState(cs)
                : _isSearching
                ? const Center(child: CircularProgressIndicator())
                : _results.isEmpty
                ? _buildEmptyState(cs)
                : _buildResultsList(cs),
          ),
        ],
      ),
    );
  }

  Widget _buildInitialState(ColorScheme cs) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.manage_search,
            size: 48,
            color: cs.onSurfaceVariant.withValues(alpha: 0.4),
          ),
          const SizedBox(height: 12),
          Text(
            AppLocalizations.of(context)!.messageSearchInitialState,
            style: TextStyle(color: cs.onSurfaceVariant, fontSize: 14),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchErrorState(ColorScheme cs) {
    final localizations = AppLocalizations.of(context)!;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_searchError!, style: TextStyle(color: cs.error)),
          const SizedBox(height: 8),
          Tooltip(
            message: localizations.chatSearchRetry,
            child: TextButton.icon(
              onPressed: _retrySearch,
              icon: const Icon(Icons.refresh),
              label: Text(localizations.chatSearchRetry),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(ColorScheme cs) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.search_off,
            size: 48,
            color: cs.onSurfaceVariant.withValues(alpha: 0.4),
          ),
          const SizedBox(height: 12),
          Text(
            AppLocalizations.of(context)!.messageSearchEmptyState,
            style: TextStyle(color: cs.onSurfaceVariant, fontSize: 14),
          ),
        ],
      ),
    );
  }

  Widget _buildResultsList(ColorScheme cs) {
    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: _results.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final result = _results[index];
        return _buildResultTile(result, cs);
      },
    );
  }

  Widget _buildResultTile(SearchResult result, ColorScheme cs) {
    final conv = result.conversation;
    final localizations = AppLocalizations.of(context)!;
    final title = conv.title.isEmpty
        ? localizations.messageSearchNewConversation
        : conv.title;

    // Build a preview of the first match
    const contextChars = 40;
    final firstMatch = result.matches.first;
    final snippetStart = (firstMatch.matchStart - contextChars).clamp(
      0,
      firstMatch.message.content.length,
    );
    final snippet = MessageSearchPage.getSnippet(
      firstMatch.message.content,
      firstMatch.matchStart,
      firstMatch.matchEnd,
    );

    return InkWell(
      onTap: () => _onResultTapped(result),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Header: conversation title + match count ──
            Row(
              children: [
                if (conv.isPinned)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Icon(Icons.push_pin, size: 14, color: cs.primary),
                  ),
                Expanded(
                  child: ConstrainedText(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: cs.primaryContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    localizations.messageSearchMatchCount(result.matchCount),
                    style: TextStyle(
                      fontSize: 11,
                      color: cs.onPrimaryContainer,
                    ),
                  ),
                ),
              ],
            ),

            // ── Snippet ──
            const SizedBox(height: 6),
            _buildHighlightedSnippet(snippet, snippetStart, firstMatch, cs),

            // ── Timestamp ──
            const SizedBox(height: 4),
            Text(
              _formatDate(conv.updatedAt),
              style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHighlightedSnippet(
    String snippet,
    int snippetStart,
    SearchResultMatch match,
    ColorScheme cs,
  ) {
    // Compute match position relative to snippet start
    final relativeStart =
        match.matchStart - snippetStart + (snippetStart > 0 ? 1 : 0);
    final queryLen = match.matchEnd - match.matchStart;

    if (relativeStart < 0 || relativeStart + queryLen > snippet.length) {
      return ConstrainedText(
        snippet,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
      );
    }

    final spans = <TextSpan>[];
    if (relativeStart > 0) {
      spans.add(TextSpan(text: snippet.substring(0, relativeStart)));
    }
    spans.add(
      TextSpan(
        text: snippet.substring(relativeStart, relativeStart + queryLen),
        style: TextStyle(
          backgroundColor: Colors.yellow,
          color: Colors.black87,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
    if (relativeStart + queryLen < snippet.length) {
      spans.add(TextSpan(text: snippet.substring(relativeStart + queryLen)));
    }

    return ConstrainedText(
      snippet,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      useNaturalWidthLayout: true,
      style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
      highlightedText: TextSpan(children: spans),
    );
  }

  String _formatDate(DateTime date) {
    final y = date.year.toString();
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    final h = date.hour.toString().padLeft(2, '0');
    final min = date.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $h:$min';
  }
}
