import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/anki/database/note_dao.dart';
import 'package:stroom/anki/models/card.dart' as model;
import 'package:stroom/anki/models/deck.dart';
import 'package:stroom/anki/models/note.dart';
import 'package:stroom/anki/providers/anki_actions.dart';
import 'package:stroom/anki/providers/anki_provider.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/anki_page.dart';

class _StubAnkiActions extends AnkiActions {
  _StubAnkiActions(super.ref, this.cards);

  final List<model.Card?> cards;

  @override
  Future<model.Card?> getNextCard(int did) async =>
      cards.isEmpty ? null : cards.removeAt(0);

  @override
  Future<void> answerCard(int cardId, int rating, {int duration = 0}) async {}
}

class _DelayedAnswerAnkiActions extends AnkiActions {
  _DelayedAnswerAnkiActions(super.ref, this.cards);

  final List<model.Card?> cards;
  int failNextCardLoads = 0;
  final answerCompletions = <Completer<void>>[];
  final ratings = <int>[];
  final submittedAnswers = <(int cardId, int rating)>[];
  final savedRatings = <(int cardId, int rating)>[];
  Completer<model.Card?>? pendingCardLoad;
  int getNextCardCalls = 0;

  @override
  Future<model.Card?> getNextCard(int did) async {
    getNextCardCalls++;
    final pending = pendingCardLoad;
    if (pending != null) {
      pendingCardLoad = null;
      return pending.future;
    }
    if (failNextCardLoads > 0) {
      failNextCardLoads--;
      throw StateError('next card unavailable');
    }
    return cards.removeAt(0);
  }

  @override
  Future<void> answerCard(int cardId, int rating, {int duration = 0}) {
    ratings.add(rating);
    submittedAnswers.add((cardId, rating));
    final completion = Completer<void>();
    answerCompletions.add(completion);
    return completion.future;
  }

  void persistFirstAnswerThenFail() {
    savedRatings.add(submittedAnswers.first);
    answerCompletions.first.completeError(StateError('answer response lost'));
  }

  void failLastAnswerWithoutSaving(model.Card currentCard) {
    cards.insert(0, currentCard);
    answerCompletions.last.completeError(StateError('answer was not saved'));
  }
}

class _InitialLoadAnkiActions extends AnkiActions {
  _InitialLoadAnkiActions(super.ref, this.loads);

  final List<Future<model.Card?> Function()> loads;
  int getNextCardCalls = 0;

  @override
  Future<model.Card?> getNextCard(int did) {
    getNextCardCalls++;
    return loads.removeAt(0)();
  }
}

class _StubNoteDao implements NoteDao {
  _StubNoteDao(this.notes);

  final Map<int, Note> notes;

  @override
  Future<Note?> get(int id) async => notes[id];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'initial study load shows progress until the first card resolves',
    (tester) async {
      final firstLoad = Completer<model.Card?>();
      late _InitialLoadAnkiActions actions;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ankiDeckByIdProvider.overrideWith(
              (ref, deckId) async => Deck(id: deckId, name: 'Español'),
            ),
            ankiActionsProvider.overrideWith((ref) {
              actions = _InitialLoadAnkiActions(ref, [() => firstLoad.future]);
              return actions;
            }),
          ],
          child: MaterialApp(
            locale: const Locale('es'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const AnkiStudyPage(deckId: 1),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      final noCardsLabel = AppLocalizations.of(
        tester.element(find.byType(Scaffold)),
      )!
          .ankiNoCardsToStudy;
      expect(find.text(noCardsLabel), findsNothing);
      expect(actions.getNextCardCalls, 1);

      firstLoad.complete(model.Card(note_id: 1, deck_id: 1));
      await tester.pumpAndSettle();
      expect(find.text('Mostrar respuesta'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    },
  );

  testWidgets('initial card-load failure can be retried successfully', (
    tester,
  ) async {
    final card = model.Card(note_id: 1, deck_id: 1);
    late _InitialLoadAnkiActions actions;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ankiDeckByIdProvider.overrideWith(
            (ref, deckId) async => Deck(id: deckId, name: 'Español'),
          ),
          ankiActionsProvider.overrideWith((ref) {
            actions = _InitialLoadAnkiActions(ref, [
              () async => throw StateError('database unavailable'),
              () async => card,
            ]);
            return actions;
          }),
        ],
        child: MaterialApp(
          locale: const Locale('es'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const AnkiStudyPage(deckId: 1),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final noCardsLabel = AppLocalizations.of(
      tester.element(find.byType(Scaffold)),
    )!
        .ankiNoCardsToStudy;
    expect(find.text(noCardsLabel), findsNothing);
    expect(find.textContaining('database unavailable'), findsOneWidget);
    final retryLabel = AppLocalizations.of(
      tester.element(find.byType(Scaffold)),
    )!
        .actionRetry;
    expect(find.text(retryLabel), findsOneWidget);
    await tester.tap(find.text(retryLabel));
    await tester.pumpAndSettle();

    expect(find.text('Mostrar respuesta'), findsOneWidget);
    expect(actions.getNextCardCalls, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('retry feedback action does not load a covered study page', (
    tester,
  ) async {
    final firstCard = model.Card(id: 10, note_id: 1, deck_id: 1);
    final nextCard = model.Card(id: 11, note_id: 2, deck_id: 1);
    late _DelayedAnswerAnkiActions actions;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ankiDeckByIdProvider.overrideWith(
            (ref, deckId) async => Deck(id: deckId, name: 'Español'),
          ),
          ankiActionsProvider.overrideWith((ref) {
            actions = _DelayedAnswerAnkiActions(ref, [firstCard, nextCard]);
            return actions;
          }),
          ankiNoteDaoProvider.overrideWith(
            (ref) async => _StubNoteDao({
              1: Note(id: 1, notetype_id: 1, fields: ['Primera', 'Uno']),
              2: Note(id: 2, notetype_id: 1, fields: ['Siguiente', 'Dos']),
            }),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('es'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const AnkiStudyPage(deckId: 1),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(actions.getNextCardCalls, 1);

    await tester.tap(find.text('Mostrar respuesta'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bien'));
    await tester.pump();
    expect(actions.answerCompletions, hasLength(1));

    actions.failNextCardLoads = 1;
    Navigator.of(tester.element(find.byType(Scaffold))).push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Other page')),
      ),
    );
    await tester.pumpAndSettle();

    actions.answerCompletions.last.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    final retryLabel = AppLocalizations.of(
      tester.element(find.text('Other page')),
    )!
        .actionRetry;
    expect(find.text(retryLabel), findsOneWidget);

    await tester.tap(find.text(retryLabel));
    await tester.pumpAndSettle();

    expect(actions.getNextCardCalls, 2);
    expect(find.text('Other page'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  Future<void> showStudyPage(
    WidgetTester tester, {
    required double textScale,
    List<model.Card?> cards = const [],
  }) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ankiDeckByIdProvider.overrideWith(
            (ref, deckId) async => Deck(id: deckId, name: 'Español'),
          ),
          ankiActionsProvider.overrideWith(
            (ref) => _StubAnkiActions(ref, [...cards]),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('es'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const AnkiStudyPage(deckId: 1),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('successful initial load with no cards shows completion state', (
    tester,
  ) async {
    await showStudyPage(tester, textScale: 1);

    expect(
      find.text(
        AppLocalizations.of(tester.element(find.byType(Scaffold)))!
            .ankiNoCardsToStudy,
      ),
      findsOneWidget,
    );
    expect(find.text('Mostrar respuesta'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty study fits at 320x640 with normal text scale', (
    tester,
  ) async {
    await showStudyPage(tester, textScale: 1);

    final backButton = find.widgetWithText(FilledButton, 'Atrás');
    expect(backButton, findsOneWidget);
    expect(tester.getRect(backButton).bottom, lessThanOrEqualTo(640));
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty study scrolls to its back action at 1.8x text scale', (
    tester,
  ) async {
    await showStudyPage(tester, textScale: 1.8);

    final backButton = find.widgetWithText(FilledButton, 'Atrás');
    expect(backButton, findsOneWidget);
    await tester.ensureVisible(backButton);
    await tester.pumpAndSettle();
    expect(tester.getRect(backButton).bottom, lessThanOrEqualTo(640));
    await tester.tap(backButton);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('populated study still reveals the answer at 1.8x scale', (
    tester,
  ) async {
    await showStudyPage(
      tester,
      textScale: 1.8,
      cards: [model.Card(note_id: 1, deck_id: 1)],
    );

    expect(find.text('Mostrar respuesta'), findsOneWidget);
    await tester.tap(find.text('Mostrar respuesta'));
    await tester.pumpAndSettle();
    expect(find.text('De nuevo'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('only one rating is saved while an answer is pending', (
    tester,
  ) async {
    final firstCard = model.Card(id: 10, note_id: 1, deck_id: 1);
    final nextCard = model.Card(id: 11, note_id: 2, deck_id: 1);
    final finalCard = model.Card(id: 12, note_id: 3, deck_id: 1);
    late _DelayedAnswerAnkiActions actions;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ankiDeckByIdProvider.overrideWith(
            (ref, deckId) async => Deck(id: deckId, name: 'Español'),
          ),
          ankiActionsProvider.overrideWith((ref) {
            actions = _DelayedAnswerAnkiActions(ref, [
              firstCard,
              nextCard,
              finalCard,
            ]);
            return actions;
          }),
          ankiNoteDaoProvider.overrideWith(
            (ref) async => _StubNoteDao({
              1: Note(id: 1, notetype_id: 1, fields: ['Primera', 'Uno']),
              2: Note(id: 2, notetype_id: 1, fields: ['Siguiente', 'Dos']),
              3: Note(id: 3, notetype_id: 1, fields: ['Última', 'Tres']),
            }),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('es'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const AnkiStudyPage(deckId: 1),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mostrar respuesta'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('De nuevo'));
    await tester.pump();
    await tester.tap(find.text('Duro'), warnIfMissed: false);
    await tester.pump();

    expect(actions.ratings, [1]);
    expect(actions.getNextCardCalls, 1);

    actions.persistFirstAnswerThenFail();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(actions.ratings, [1]);
    expect(actions.savedRatings, [(10, 1)]);
    expect(actions.getNextCardCalls, 2);
    expect(find.text('Siguiente'), findsOneWidget);
    expect(find.text('Mostrar respuesta'), findsOneWidget);

    actions.failNextCardLoads = 1;
    await tester.tap(find.text('Mostrar respuesta'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bien'));
    actions.answerCompletions.last.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Siguiente'), findsOneWidget);
    expect(actions.ratings, [1, 3]);
    expect(find.byType(SnackBar), findsNothing);
    final retryLabel = AppLocalizations.of(
      tester.element(find.byType(Scaffold)),
    )!
        .actionRetry;
    await tester.pumpAndSettle();
    final retryButton = find.text(retryLabel);
    expect(retryButton, findsOneWidget);
    final retryRect = tester.getRect(retryButton);
    final feedbackRect = tester.getRect(
      find.byKey(const ValueKey('island-feedback-surface')),
    );
    expect(retryRect.left, greaterThanOrEqualTo(feedbackRect.left));
    expect(retryRect.right, lessThanOrEqualTo(feedbackRect.right));
    expect(retryRect.top, greaterThanOrEqualTo(feedbackRect.top));
    expect(retryRect.bottom, lessThanOrEqualTo(feedbackRect.bottom));
    final pendingLoad = Completer<model.Card?>();
    actions.pendingCardLoad = pendingLoad;
    await tester.tap(retryButton);
    await tester.pump(const Duration(milliseconds: 500));
    expect(actions.getNextCardCalls, 4);
    pendingLoad.complete(finalCard);
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Última'), findsOneWidget);
    expect(actions.getNextCardCalls, 4);
    expect(
      find.text(AppLocalizations.of(tester.element(find.byType(Scaffold)))!
          .statusCompleted),
      findsOneWidget,
    );

    await tester.tap(find.text('Mostrar respuesta'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fácil'));
    actions.failLastAnswerWithoutSaving(finalCard);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(actions.submittedAnswers.where((answer) => answer.$1 == 12), [
      (12, 4),
    ]);
    expect(find.text('Última'), findsOneWidget);
    expect(
      find.text(
        AppLocalizations.of(tester.element(find.byType(Scaffold)))!
            .errorOperationFailed,
      ),
      findsOneWidget,
    );
    final ratingButtons = tester.widgetList<ElevatedButton>(
      find.byType(ElevatedButton),
    );
    expect(ratingButtons.every((button) => button.onPressed == null), isTrue);
    expect(
        find.text(AppLocalizations.of(
          tester.element(find.byType(Scaffold)),
        )!
            .ankiBack),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
