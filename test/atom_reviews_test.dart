import 'package:atompro/data/atom_http.dart';
import 'package:atompro/data/atom_models.dart';
import 'package:atompro/data/atom_product_detail.dart';
import 'package:atompro/data/atom_reviews.dart';
import 'package:atompro/data/atom_sellers.dart';
import 'package:atompro/design/atom_theme.dart';
import 'package:atompro/screens/reviews/atom_review_form_screen.dart';
import 'package:atompro/screens/reviews/atom_review_widgets.dart';
import 'package:atompro/screens/reviews/atom_reviews_screen.dart';
import 'package:atompro/state/atom_reviews_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Reviews (docs/reviews-api.md, docs/reviews-build-prompt.md).
///
/// The three things these tests hold the app to: every form is built from
/// the server's `rules`, a sent review is never called live, and a
/// reviewer's name is only ever the short one the server sends.
void main() {
  // The example answer from docs/reviews-api.md §1.
  Map<String, dynamic> pendingJson({Map<String, dynamic>? rules}) => {
        'waiting': 2,
        'orders': [
          {
            'order_type': 'Custom',
            'order_id': 2379,
            'title': 'Galaxy A36 128GB',
            'kind': 'cash',
            'completed_at': '2026-11-20',
            'window_closed': false,
            'targets': [
              {'type': 'seller', 'id': 488, 'name': 'Ali Mobiles', 'review': null, 'can_write': true},
              {
                'type': 'product',
                'id': 169,
                'name': 'Galaxy A36',
                'review': {'uuid': 'r-1', 'status': 'pending'},
                'can_write': false,
              },
              {'type': 'brand', 'id': 12, 'name': 'Samsung', 'review': null, 'can_write': true},
            ],
          },
        ],
        'rules': rules ??
            {
              'enabled': true,
              'comment_required': false,
              'comment_min': 0,
              'comment_max': 1000,
              'files_max': 4,
              'file_mb': 4,
              'file_types': ['jpg', 'jpeg', 'png', 'webp', 'pdf'],
              'moderated': true,
            },
      };

  Map<String, dynamic> myReviewJson({String status = 'pending', String? label}) => {
        'uuid': 'rev-1',
        'target_type': 'seller',
        'target_id': 488,
        'target_name': 'Ali Mobiles',
        'order_type': 'Custom',
        'order_id': 2379,
        'rating': 5,
        'comment': 'Very helpful, delivered the same day.',
        'status': status,
        'status_label': label ?? 'Waiting to be shown',
        'can_edit': true,
        'files': [
          {'uuid': 'f-1', 'url': 'https://atomshop.pk/api/reviews/file/f-1', 'kind': 'image'},
        ],
        'reply': null,
        'created_at': '2026-11-29',
      };

  // ── What the server says can be reviewed ──────────────────────────────

  group('pending', () {
    test('reads the orders, the targets and which are still open', () {
      final data = PendingReviews.fromJson(pendingJson());
      expect(data.waiting, 2);
      expect(data.orders, hasLength(1));

      final order = data.orders.single;
      expect(order.orderType, 'Custom');
      expect(order.orderId, 2379);
      expect(order.title, 'Galaxy A36 128GB');
      expect(order.kind, 'cash');
      expect(order.windowClosed, isFalse);
      expect(order.targets, hasLength(3));

      // can_write is the server's answer; the app never works it out.
      expect(order.open.map((t) => t.type), [ReviewTargetType.seller, ReviewTargetType.brand]);

      final product = order.targets[1];
      expect(product.canWrite, isFalse);
      expect(product.reviewed, isTrue);
      expect(product.status, ReviewStatus.pending);
    });

    test('each target says which it is, in the words the app should use', () {
      expect(ReviewTargetType.seller.line, 'The seller who served you');
      expect(ReviewTargetType.product.line, 'The product you bought');
      expect(ReviewTargetType.brand.line, 'The brand');
    });

    test('an unknown target type is dropped rather than guessed', () {
      final order = PendingOrder.fromJson({
        'order_id': 1,
        'targets': [
          {'type': 'courier', 'id': 5, 'name': 'Someone', 'can_write': true},
          {'type': 'seller', 'id': 6, 'name': 'Ali Mobiles', 'can_write': true},
        ],
      });
      expect(order.targets.map((t) => t.type), [ReviewTargetType.seller]);
    });

    test('matches the order a review_invite push names', () {
      final order = PendingReviews.fromJson(pendingJson()).orders.single;
      expect(order.matches(2379, 'Custom'), isTrue);
      expect(order.matches(2379, 'custom'), isTrue);
      // No type on the push: the id is enough.
      expect(order.matches(2379, ''), isTrue);
      expect(order.matches(2380, 'Custom'), isFalse);
      expect(order.matches(null, 'Custom'), isFalse);
    });
  });

  // ── The rules every form is built from ────────────────────────────────

  group('rules', () {
    test('are read as the admin set them', () {
      final rules = PendingReviews.fromJson(pendingJson()).rules;
      expect(rules.enabled, isTrue);
      expect(rules.commentRequired, isFalse);
      expect(rules.commentMax, 1000);
      expect(rules.filesMax, 4);
      expect(rules.fileMb, 4);
      expect(rules.fileTypes, ['jpg', 'jpeg', 'png', 'webp', 'pdf']);
      expect(rules.moderated, isTrue);
      expect(rules.allowsFiles, isTrue);
      expect(rules.fileBytes, 4 * 1024 * 1024);
      expect(rules.imageTypes, ['jpg', 'jpeg', 'png', 'webp']);
      expect(rules.documentTypes, ['pdf']);
      expect(rules.fileHint, 'JPG, JPEG, PNG, WEBP or PDF, up to 4 MB each');
    });

    test('a server that changes them needs no app release', () {
      final raised = PendingReviews.fromJson(pendingJson(rules: {
        'enabled': true,
        'comment_required': true,
        'comment_min': 20,
        'comment_max': 4000,
        'files_max': 8,
        'file_mb': 12,
        'file_types': ['png'],
        'moderated': false,
      })).rules;
      expect(raised.commentRequired, isTrue);
      expect(raised.commentMin, 20);
      expect(raised.commentMax, 4000);
      expect(raised.filesMax, 8);
      expect(raised.fileBytes, 12 * 1024 * 1024);
      expect(raised.documentTypes, isEmpty);
      expect(raised.moderated, isFalse);
    });

    test('a missing block invents no limits of its own', () {
      const none = ReviewRules();
      expect(none.enabled, isTrue);
      // 0 means "the server named no limit", not "zero characters".
      expect(none.commentMax, 0);
      expect(none.commentMin, 0);
      expect(none.fileBytes, isNull);
      // No files_max means no proof section at all.
      expect(none.allowsFiles, isFalse);
      expect(ReviewRules.fromJson(null).enabled, isTrue);
      expect(ReviewRules.fromJson(const {'enabled': false}).enabled, isFalse);
    });
  });

  // ── Reviews they have written ─────────────────────────────────────────

  group('my reviews', () {
    test('reads a review and keeps the server\'s own words for its state', () {
      final review = MyReview.fromJson(myReviewJson(status: 'hidden', label: 'Not shown'));
      expect(review.uuid, 'rev-1');
      expect(review.targetType, ReviewTargetType.seller);
      expect(review.targetName, 'Ali Mobiles');
      expect(review.rating, 5);
      expect(review.status, ReviewStatus.hidden);
      expect(review.statusLabel, 'Not shown');
      expect(review.canEdit, isTrue);
      expect(review.files.single.isImage, isTrue);
      expect(review.hasReply, isFalse);
    });

    test('falls back to our own words only when the server sends none', () {
      final review = MyReview.fromJson(myReviewJson(label: ''));
      expect(review.statusLabel, 'Waiting to be shown');
      expect(MyReview.fromJson(myReviewJson(status: 'published', label: '')).statusLabel, 'Showing');
    });

    test('an unknown status is treated as waiting, never as showing', () {
      expect(ReviewStatus.parse('something_new'), ReviewStatus.pending);
      expect(ReviewStatus.parse(null), ReviewStatus.pending);
    });

    test('reads a page, and a bare list', () {
      final page = MyReviewsPage.fromJson({
        'reviews': [myReviewJson(), myReviewJson()],
        'pagination': {'page': 1, 'per_page': 2, 'total': 5, 'last_page': 3},
      });
      expect(page.reviews, hasLength(2));
      expect(page.pagination.total, 5);
      expect(page.pagination.hasMore, isTrue);
      expect(page.pagination.nextPage, 2);

      final bare = MyReviewsPage.fromJson([myReviewJson()]);
      expect(bare.reviews, hasLength(1));
      expect(bare.pagination.hasMore, isFalse);
    });
  });

  // ── What everyone sees ────────────────────────────────────────────────

  group('public reviews', () {
    final json = {
      'summary': {
        'count': 23,
        'average': 4.3,
        'stars': {'5': 14, '4': 5, '3': 2, '2': 1, '1': 1},
      },
      'reviews': [
        {
          'uuid': 'p-1',
          'rating': 5,
          'comment': 'Exactly as described.',
          'name': 'Ahmed K.',
          'verified_buyer': true,
          'files': [
            {'url': 'https://atomshop.pk/api/reviews/file/p-1', 'kind': 'image'},
          ],
          'reply': 'Thank you!',
          'created_at': '2026-11-20',
        },
      ],
      'pagination': {'page': 1, 'per_page': 10, 'total': 23, 'last_page': 3},
    };

    test('reads the summary, the reviews and the pagination', () {
      final page = PublicReviewsPage.fromJson(json);
      expect(page.summary.count, 23);
      expect(page.summary.average, 4.3);
      expect(page.summary.averageLabel, '4.3');
      expect(page.summary.starCount(5), 14);
      expect(page.summary.starCount(1), 1);
      expect(page.summary.isEmpty, isFalse);

      final review = page.reviews.single;
      expect(review.rating, 5);
      expect(review.verifiedBuyer, isTrue);
      expect(review.hasReply, isTrue);
      expect(review.files.single.isImage, isTrue);

      // `page`, not `current_page`, on these endpoints.
      expect(page.pagination.currentPage, 1);
      expect(page.pagination.hasMore, isTrue);
    });

    test('the name arrives already shortened and is used exactly as sent', () {
      expect(PublicReviewsPage.fromJson(json).reviews.single.name, 'Ahmed K.');
    });

    test('a count of 0 is empty, whatever the reason', () {
      // Nothing published, or reviews switched off: the same to the app.
      final page = PublicReviewsPage.fromJson({
        'summary': {'count': 0, 'average': 0, 'stars': <String, int>{}},
        'reviews': <Object>[],
      });
      expect(page.summary.isEmpty, isTrue);
      expect(const ReviewSummary.empty().isEmpty, isTrue);
    });
  });

  // ── Refusals ──────────────────────────────────────────────────────────

  group('refusals', () {
    ReviewRefusal refusal(String reason) => ReviewRefusal.of(
          AtomApiException('You have already reviewed this.', statusCode: 422, data: {'reason': reason}),
        );

    test('each reason is read off data.reason', () {
      expect(refusal('already'), ReviewRefusal.already);
      expect(refusal('window'), ReviewRefusal.window);
      expect(refusal('not_completed'), ReviewRefusal.notCompleted);
      expect(refusal('off'), ReviewRefusal.off);
      expect(refusal('kind_off'), ReviewRefusal.kindOff);
      expect(refusal('not_yours'), ReviewRefusal.notYours);
      expect(refusal('no_target'), ReviewRefusal.noTarget);
      expect(refusal('brand_not_cash'), ReviewRefusal.brandNotCash);
      expect(refusal('not_catalogue'), ReviewRefusal.notCatalogue);
    });

    test('an unfamiliar reason, or no refusal at all, is unknown', () {
      expect(refusal('something_new'), ReviewRefusal.unknown);
      expect(ReviewRefusal.of(Exception('offline')), ReviewRefusal.unknown);
      expect(ReviewRefusal.of(const AtomApiException('No connection')), ReviewRefusal.unknown);
    });

    test('they are grouped by what the screen must do', () {
      expect(refusal('already').needsRefresh, isTrue);
      expect(refusal('window').needsRefresh, isTrue);
      expect(refusal('not_completed').needsRefresh, isTrue);
      expect(refusal('off').isPaused, isTrue);
      expect(refusal('kind_off').isPaused, isTrue);
      for (final reason in ['not_yours', 'no_target', 'brand_not_cash', 'not_catalogue']) {
        expect(refusal(reason).shouldNotHappen, isTrue, reason: reason);
      }
      expect(refusal('already').shouldNotHappen, isFalse);
    });
  });

  // ── Ratings already on cards ──────────────────────────────────────────

  group('ratings on cards', () {
    test('a product card carries its own rating', () {
      final card = ProductCard.fromJson(const {'id': 1, 'title': 'Galaxy A36', 'rating': 4.5, 'rating_count': 12});
      expect(card.rating, 4.5);
      expect(card.ratingCount, 12);
      expect(card.hasRating, isTrue);

      final none = ProductCard.fromJson(const {'id': 2, 'title': 'No reviews yet'});
      expect(none.hasRating, isFalse);
    });

    test('a seller card carries its own rating', () {
      final seller = Seller.fromJson(const {'id': 7, 'name': 'Ali Mobiles', 'rating': '4.8', 'rating_count': 31});
      expect(seller.rating, 4.8);
      expect(seller.ratingCount, 31);
      expect(seller.hasRating, isTrue);
      expect(Seller.fromJson(const {'id': 8, 'name': 'New seller'}).hasRating, isFalse);
    });

    test('the product page reads its reviews block', () {
      final product = ProductDetail.fromJson(const {
        'id': 169,
        'title': 'Galaxy A36',
        'reviews': {
          'count': 7,
          'average': 4.1,
          'stars': {'5': 4, '4': 2, '3': 1},
        },
      });
      expect(product.reviews.count, 7);
      expect(product.reviews.average, 4.1);
      expect(product.reviews.starCount(5), 4);

      final none = ProductDetail.fromJson(const {'id': 170, 'title': 'Galaxy A17'});
      expect(none.reviews.isEmpty, isTrue);
    });
  });

  // ── Screens ───────────────────────────────────────────────────────────

  Widget host(Widget child) => ProviderScope(child: MaterialApp(theme: AtomTheme.light(), home: child));

  testWidgets('a product with no reviews shows no review section at all', (tester) async {
    await tester.pumpWidget(host(const Scaffold(
      body: ReviewsSection(summary: ReviewSummary.empty(), type: ReviewTargetType.product, id: 1, name: 'Galaxy A36'),
    )));
    expect(find.text('Reviews'), findsNothing);
    expect(find.textContaining('0'), findsNothing);

    await tester.pumpWidget(host(const Scaffold(
      body: ReviewsSection(
        summary: ReviewSummary(count: 23, average: 4.3, stars: {5: 23}),
        type: ReviewTargetType.product,
        id: 1,
        name: 'Galaxy A36',
      ),
    )));
    expect(find.text('Reviews'), findsOneWidget);
    expect(find.text('4.3'), findsOneWidget);
    expect(find.text('23 reviews'), findsOneWidget);
  });

  testWidgets('a status chip shows the words the server sent', (tester) async {
    await tester.pumpWidget(host(Scaffold(
      body: Column(
        children: [
          ReviewStatusChip(review: MyReview.fromJson(myReviewJson())),
          ReviewStatusChip(review: MyReview.fromJson(myReviewJson(status: 'published', label: 'Showing'))),
          ReviewStatusChip(review: MyReview.fromJson(myReviewJson(status: 'hidden', label: 'Not shown'))),
        ],
      ),
    )));
    expect(find.text('Waiting to be shown'), findsOneWidget);
    expect(find.text('Showing'), findsOneWidget);
    expect(find.text('Not shown'), findsOneWidget);
  });

  testWidgets('a public review shows the short name and never builds a longer one', (tester) async {
    final review = PublicReview.fromJson(const {
      'uuid': 'p-1',
      'rating': 5,
      'comment': 'Exactly as described.',
      'name': 'Ahmed K.',
      'verified_buyer': true,
      'reply': 'Thank you!',
      'created_at': '2026-11-20',
    });
    await tester.pumpWidget(host(Scaffold(body: PublicReviewTile(review: review, businessName: 'Ali Mobiles'))));
    expect(find.text('Ahmed K.'), findsOneWidget);
    expect(find.text('Verified buyer'), findsOneWidget);
    expect(find.text('Exactly as described.'), findsOneWidget);
    expect(find.text('Reply from Ali Mobiles'), findsOneWidget);
  });

  // ── The form, built from the rules ────────────────────────────────────

  /// The form scrolls: "Add proof" and the notes under it sit below the
  /// fold on a test-sized screen.
  Future<void> scrollDown(WidgetTester tester) async {
    await tester.drag(find.byType(ListView).first, const Offset(0, -500));
    await tester.pump();
  }

  Future<void> scrollUp(WidgetTester tester) async {
    await tester.drag(find.byType(ListView).first, const Offset(0, 500));
    await tester.pump();
  }

  Future<void> pumpForm(WidgetTester tester, Map<String, dynamic> rules, {AtomReviewsApi? api}) async {
    final data = PendingReviews.fromJson(pendingJson(rules: rules));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        // The form reads its rules from the server, so the test serves them.
        pendingReviewsProvider.overrideWith((ref) async => data),
        if (api != null) atomReviewsApiProvider.overrideWithValue(api),
      ],
      child: MaterialApp(
        theme: AtomTheme.light(),
        home: AtomReviewFormScreen.write(order: data.orders.single, target: data.orders.single.open.first),
      ),
    ));
    await tester.pump();
    await tester.pump();
  }

  testWidgets('the form is built from the rules, not from anything hard-coded', (tester) async {
    await pumpForm(tester, const {
      'enabled': true,
      'comment_required': false,
      'comment_min': 0,
      'comment_max': 1000,
      'files_max': 4,
      'file_mb': 4,
      'file_types': ['jpg', 'png', 'pdf'],
      'moderated': true,
    });
    expect(find.text('Ali Mobiles'), findsWidgets);
    expect(find.text('The seller who served you'), findsOneWidget);
    expect(find.text('0 / 1000'), findsOneWidget);
    expect(find.textContaining('phone number, CNIC or address'), findsOneWidget);

    await scrollDown(tester);
    expect(find.text('Add proof'), findsOneWidget);
    expect(find.textContaining('Up to 4 files'), findsOneWidget);
    expect(find.textContaining('JPG, PNG or PDF, up to 4 MB each'), findsOneWidget);
    // PDF is allowed, so the file picker is offered as well as the camera.
    expect(find.text('Choose a file'), findsOneWidget);
    expect(find.text('Atomshop checks every review before it goes up.'), findsOneWidget);
    expect(find.textContaining('Ahmed K.'), findsOneWidget);
  });

  testWidgets('the same form follows different rules without a code change', (tester) async {
    await pumpForm(tester, const {
      'enabled': true,
      'comment_required': true,
      'comment_min': 30,
      'comment_max': 250,
      'files_max': 0,
      'file_mb': 0,
      'file_types': <String>[],
      'moderated': false,
    });
    // The new limits, and no proof section at all.
    expect(find.text('0 / 250'), findsOneWidget);
    expect(find.text('At least 30 characters'), findsOneWidget);
    await scrollDown(tester);
    expect(find.text('Add proof'), findsNothing);
    expect(find.text('Choose a file'), findsNothing);
    // Moderation is a setting, so its line goes when it is switched off.
    expect(find.text('Atomshop checks every review before it goes up.'), findsNothing);
    await scrollUp(tester);

    // The counter follows what they type.
    await tester.enterText(find.byType(TextFormField), 'Good seller');
    await tester.pump();
    expect(find.text('11 / 250'), findsOneWidget);
    expect(find.text('At least 30 characters'), findsOneWidget);
  });

  testWidgets('images only, when the server allows no documents', (tester) async {
    await pumpForm(tester, const {
      'enabled': true,
      'files_max': 2,
      'file_mb': 3,
      'file_types': ['jpg', 'png'],
      'moderated': true,
    });
    await scrollDown(tester);
    expect(find.text('Take a photo'), findsOneWidget);
    expect(find.text('From gallery'), findsOneWidget);
    expect(find.text('Choose a file'), findsNothing);
    expect(find.textContaining('Up to 2 files'), findsOneWidget);
  });

  testWidgets('a sent review is never called live: the screen reads its status', (tester) async {
    final api = _FakeReviewsApi(MyReview.fromJson(myReviewJson()));
    await pumpForm(tester, const {'enabled': true, 'files_max': 0, 'comment_max': 1000}, api: api);

    // Rate it, then send.
    await tester.tap(find.byIcon(Icons.star_outline_rounded).at(4));
    await tester.pump();
    await tester.tap(find.text('Send review'));
    await tester.pumpAndSettle();

    expect(api.written, isTrue);
    expect(find.text('Thank you for your review'), findsOneWidget);
    // The server said `pending`, so that is what the screen says.
    expect(find.text('Waiting to be shown'), findsOneWidget);
    expect(find.textContaining('Atomshop checks every review'), findsOneWidget);
    expect(find.textContaining('live'), findsNothing);
    expect(find.textContaining('published'), findsNothing);
  });

  testWidgets('a review the server did publish is the only one said to be showing', (tester) async {
    final api = _FakeReviewsApi(MyReview.fromJson(myReviewJson(status: 'published', label: 'Showing')));
    await pumpForm(tester, const {'enabled': true, 'files_max': 0, 'comment_max': 1000}, api: api);

    await tester.tap(find.byIcon(Icons.star_outline_rounded).at(4));
    await tester.pump();
    await tester.tap(find.text('Send review'));
    await tester.pumpAndSettle();

    expect(find.text('Showing'), findsOneWidget);
    expect(find.textContaining('It is on the Ali Mobiles page now.'), findsOneWidget);
  });

  testWidgets('sending without a rating asks for one instead of guessing', (tester) async {
    final api = _FakeReviewsApi(MyReview.fromJson(myReviewJson()));
    await pumpForm(tester, const {'enabled': true, 'files_max': 0}, api: api);

    await tester.tap(find.text('Send review'));
    await tester.pump();
    expect(api.written, isFalse);
    expect(find.text('Please choose a rating first.'), findsOneWidget);
  });
}

/// Stands in for the server on the form tests. Extends rather than
/// implements, because [AtomReviewsApi] keeps its http client private.
class _FakeReviewsApi extends AtomReviewsApi {
  _FakeReviewsApi(this.answer) : super(AtomHttp());

  final MyReview answer;
  bool written = false;

  @override
  Future<MyReview> write({
    required String orderType,
    required int orderId,
    required ReviewTargetType targetType,
    required int targetId,
    required int rating,
    String comment = '',
    List<String> files = const [],
  }) async {
    written = true;
    return answer;
  }

  @override
  Future<MyReview> edit({required String uuid, required int rating, String comment = '', List<String> files = const []}) async {
    written = true;
    return answer;
  }
}
