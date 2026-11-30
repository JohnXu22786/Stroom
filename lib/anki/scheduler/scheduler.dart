import '../database/col_dao.dart';
import '../database/card_dao.dart';
import '../models/card.dart';
import '../models/revlog.dart';
import 'sm2_scheduler.dart';

/// High-level scheduler that coordinates the review workflow using DAOs.
///
/// Uses [SM2Scheduler] for algorithm and [ColDao] / [CardDao] for persistence.
class AnkiScheduler {
  final SM2Scheduler _sm2;

  AnkiScheduler({SM2Scheduler? sm2}) : _sm2 = sm2 ?? SM2Scheduler();

  /// Gets the next card to study in a deck (learning → review → new).
  Future<Card?> getNextCard(ColDao col, CardDao cards, int did) async {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await col.load();
    final today = col.dayOrdinalAt(now);
    final limits = await col.dailyLimits(did);
    final hasReviewCapacity =
        col.reviewStudiedToday(did, today) < limits.reviews;
    final hasNewCapacity = col.newStudiedToday(did, today) < limits.newCards;

    // 1. Learning cards (time-sensitive)
    final learn = await cards.listByQueue(did, 1);
    for (final c in learn) {
      if (c.isDue(now)) return c;
    }
    final dayLearn = await cards.listByQueue(did, 3);
    for (final c in dayLearn) {
      if (c.isDue(now, dayOrdinal: today)) return c;
    }

    // 2. Review cards
    if (hasReviewCapacity) {
      final review = await cards.listByQueue(did, 2);
      for (final c in review) {
        if (c.isDue(now, dayOrdinal: today)) return c;
      }
    }

    // 3. New cards
    if (hasNewCapacity) {
      final newCards = await cards.listByQueue(did, 0);
      if (newCards.isNotEmpty) return newCards.first;
    }

    return null;
  }

  /// Answers a card and persists the result.
  Future<void> answerCard(
    ColDao col,
    CardDao cards,
    int cid,
    int rating, {
    int reviewDuration = 0,
  }) async {
    await col.load();
    final now = DateTime.now();
    final nowMs = now.millisecondsSinceEpoch;
    final nowSec = nowMs ~/ 1000;
    final today = col.dayOrdinalAt(nowSec);
    final card = await cards.get(cid);
    if (card == null) return;

    final reviewKind = switch (card.ctype) {
      CardType.new_ || CardType.learn => RevlogReviewKind.learning,
      CardType.relearn => RevlogReviewKind.relearning,
      CardType.review => RevlogReviewKind.review,
    };
    final lastIvl = card.interval;
    final wasNew = card.queue.value == 0;
    final wasReview = card.queue.value == 2;
    final wasLearning = card.queue.value == 1 || card.queue.value == 3;
    final deck = col.getDeck(card.deck_id);
    final priorDailyStats = deck == null
        ? null
        : (
            deck.common.lastDayStudied,
            deck.common.lastDayNewStudied,
            deck.common.lastDayReviewStudied,
            deck.common.newStudied,
            deck.common.reviewStudied,
            deck.common.learningStudied,
            deck.common.millisecondsStudied,
            deck.mtimeSecs,
            deck.usn,
            col.modified,
          );

    switch (card.queue.value) {
      case 0: // new
        _sm2.scheduleLearning(card, nowMs);
        card.answerLearning(nowMs,
            dayOrdinal: today,
            steps: _sm2.learningSteps,
            answerIdx: (rating - 1).clamp(0, 3),
            graduatingIvl: _sm2.graduatingInterval,
            easyIvl: _sm2.easyInterval);
        break;
      case 1: // learning
        card.answerLearning(nowMs,
            dayOrdinal: today,
            steps: _sm2.learningSteps,
            answerIdx: (rating - 1).clamp(0, 3),
            graduatingIvl: _sm2.graduatingInterval,
            easyIvl: _sm2.easyInterval);
        break;
      case 2: // review
      case 3: // day learning
        card.answerReview(nowMs,
            dayOrdinal: today,
            rating: rating,
            hardMult: _sm2.hardMultiplier,
            lapseMult: _sm2.lapseIntervalMultiplier,
            relearnSteps: _sm2.learningSteps.length,
            relearnMin:
                _sm2.learningSteps.isNotEmpty ? _sm2.learningSteps[0] : 1);
        break;
      default:
        return; // suspended / buried
    }

    card.mtime = nowSec;
    try {
      await col.transaction((txn) async {
        await cards.update(card, executor: txn);

        // Log the review with the card update in the same transaction.
        await col.revlog.insert(
          RevlogEntry(
            cid: cid,
            button_chosen: rating,
            interval: card.interval,
            last_interval: lastIvl,
            ease_factor: card.ease_factor,
            taken_millis: reviewDuration,
            review_kind: reviewKind,
          ),
          executor: txn,
        );

        col.recordDailyStudy(
          card.deck_id,
          today,
          newCard: wasNew,
          reviewCard: wasReview,
          learningCard: wasLearning,
        );
        await col.save(executor: txn);
      });
    } catch (_) {
      if (deck != null && priorDailyStats != null) {
        deck.common
          ..lastDayStudied = priorDailyStats.$1
          ..lastDayNewStudied = priorDailyStats.$2
          ..lastDayReviewStudied = priorDailyStats.$3
          ..newStudied = priorDailyStats.$4
          ..reviewStudied = priorDailyStats.$5
          ..learningStudied = priorDailyStats.$6
          ..millisecondsStudied = priorDailyStats.$7;
        deck
          ..mtimeSecs = priorDailyStats.$8
          ..usn = priorDailyStats.$9;
        col.modified = priorDailyStats.$10;
      }
      rethrow;
    }
  }

  Future<int> countDue(ColDao col, CardDao cardDao, int did) async {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await col.load();
    return cardDao.countDue(did, now, dayOrdinal: col.dayOrdinalAt(now));
  }
}
