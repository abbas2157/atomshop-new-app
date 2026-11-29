import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/atom_reviews.dart';
import 'atom_cache.dart';
import 'atom_session.dart';

/// Reviews data for the screens. Signed-in providers watch the session, so
/// signing out drops what belonged to the previous person.

/// What the customer can still review, plus the [ReviewRules] every form is
/// built from. Also the source of the account menu's badge.
final pendingReviewsProvider = FutureProvider.autoDispose<PendingReviews>((ref) {
  ref.watch(atomSignedInProvider);
  ref.cacheFor(AtomCacheTime.list);
  return ref.watch(atomReviewsApiProvider).pending();
});

/// First page of the reviews they have written.
final myReviewsProvider = FutureProvider.autoDispose<MyReviewsPage>((ref) {
  ref.watch(atomSignedInProvider);
  ref.cacheFor(AtomCacheTime.list);
  return ref.watch(atomReviewsApiProvider).mine();
});

/// How many targets are waiting, for the badge. 0 while it loads, when it
/// fails, and when reviews are switched off — a badge is never guessed.
final reviewsWaitingProvider = Provider.autoDispose<int>((ref) {
  final pending = ref.watch(pendingReviewsProvider).value;
  if (pending == null || !pending.rules.enabled) return 0;
  return pending.waiting;
});

/// Whether to show the "My reviews" entry point at all. Shown while the
/// first load is in flight (so the menu does not jump), hidden only when
/// the server says reviews are switched off.
final reviewsEnabledProvider = Provider.autoDispose<bool>((ref) {
  final pending = ref.watch(pendingReviewsProvider).value;
  return pending == null || pending.rules.enabled;
});

/// A brand's rating for the brand header, keyed by slug (§6 of the API
/// doc). Null when the lookup fails: the header then shows no stars rather
/// than a wrong or empty rating.
final brandRatingProvider = FutureProvider.autoDispose.family<ReviewSummary?, String>((ref, slug) async {
  ref.cacheFor(AtomCacheTime.catalogue);
  if (slug.trim().isEmpty) return null;
  try {
    return await ref.watch(atomReviewsApiProvider).brandRating(slug);
  } catch (_) {
    return null;
  }
});

/// Reloads both lists after writing, changing, or finding out that a card
/// was out of date.
void refreshReviews(WidgetRef ref) => ref
  ..invalidate(pendingReviewsProvider)
  ..invalidate(myReviewsProvider);
