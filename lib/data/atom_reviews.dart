import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../utils/atom_format.dart';
import 'atom_http.dart';
import 'atom_models.dart';
import 'atom_sellers.dart' show AtomPagination;

/// Reviews a customer writes, and the reviews shown on a seller, brand or
/// product (`api/account/reviews*`, `api/reviews/{type}/{id}`;
/// docs/reviews-api.md).
///
/// Two things this layer holds the app to:
///
/// * **Every limit comes from [ReviewRules]**, which the server sends with
///   the pending list. They are admin settings and change without an app
///   release, so nothing here carries a comment length or a file count.
/// * **A sent review is not public.** [MyReview.status] decides what the
///   app says; Atomshop reads every review first.

int _int(Object? v, [int fallback = 0]) => AtomFormat.parseAmount(v) ?? fallback;
String _str(Object? v) => v == null ? '' : v.toString();
Map<String, dynamic> _map(Object? v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
bool _bool(Object? v, {bool fallback = false}) => v is bool ? v : (v == null ? fallback : v == 1 || v == '1' || v == 'true');

double _double(Object? v) {
  if (v is num) return v.toDouble();
  return double.tryParse(_str(v)) ?? 0;
}

DateTime? _date(Object? v) => DateTime.tryParse(_str(v));

List<Object?> _rawList(Object? v) => v is List ? v : const [];

/// What is being reviewed.
enum ReviewTargetType {
  seller('seller', 'The seller who served you', 'Seller'),
  product('product', 'The product you bought', 'Product'),
  brand('brand', 'The brand', 'Brand');

  const ReviewTargetType(this.apiName, this.line, this.label);

  /// `seller`, `product` or `brand` — what the API sends and expects.
  final String apiName;

  /// The line under the name on a card, in the words the app should use.
  final String line;

  /// One word, for a chip on a written review.
  final String label;

  static ReviewTargetType? parse(Object? v) {
    final name = _str(v).trim().toLowerCase();
    for (final t in values) {
      if (t.apiName == name) return t;
    }
    return null;
  }
}

/// Where a written review has got to. The words shown come from
/// [MyReview.statusLabel] (the server's), never from here.
enum ReviewStatus {
  pending('Waiting to be shown'),
  published('Showing'),
  hidden('Not shown');

  const ReviewStatus(this.fallbackLabel);

  /// Used only when the server sends no `status_label`.
  final String fallbackLabel;

  static ReviewStatus parse(Object? v) => switch (_str(v).trim().toLowerCase()) {
        'published' => published,
        'hidden' => hidden,
        _ => pending,
      };
}

/// The admin settings every form is built from. Never hard-code any of
/// these: a server that starts allowing 2000 characters or 8 files has to
/// work without an app release.
class ReviewRules {
  const ReviewRules({
    this.enabled = true,
    this.commentRequired = false,
    this.commentMin = 0,
    this.commentMax = 0,
    this.filesMax = 0,
    this.fileMb = 0,
    this.fileTypes = const [],
    this.moderated = true,
  });

  /// Reviews are switched on at all. False hides the entry point.
  final bool enabled;
  final bool commentRequired;
  final int commentMin;

  /// 0 means the server sent no limit: the app does not invent one.
  final int commentMax;

  /// 0 (or missing) means no proof files: hide "Add proof" altogether.
  final int filesMax;

  /// Megabytes per file; 0 means the server sent no limit.
  final int fileMb;

  /// Lower-case extensions, e.g. `[jpg, jpeg, png, webp, pdf]`. Empty means
  /// the server named none.
  final List<String> fileTypes;

  /// Atomshop reads reviews before they are shown. Drives the quiet line on
  /// the form — it is a setting, not a fact about the app.
  final bool moderated;

  bool get allowsFiles => filesMax > 0;

  /// Bytes a single file may be, or null when the server set no limit.
  int? get fileBytes => fileMb > 0 ? fileMb * 1024 * 1024 : null;

  /// The image extensions the server allows, lower case, without the dot.
  List<String> get imageTypes => fileTypes.where(_isImage).toList(growable: false);

  /// Everything else the server allows (`pdf`…).
  List<String> get documentTypes => fileTypes.where((t) => !_isImage(t)).toList(growable: false);

  static bool _isImage(String type) => const ['jpg', 'jpeg', 'png', 'webp', 'gif', 'heic', 'heif', 'bmp'].contains(type);

  /// "JPG, PNG or PDF, up to 4 MB each" — built from the rules, so it can
  /// never promise something the server refuses.
  String get fileHint {
    final types = fileTypes.map((t) => t.toUpperCase()).toList(growable: false);
    final names = switch (types.length) {
      0 => '',
      1 => types.first,
      _ => '${types.take(types.length - 1).join(', ')} or ${types.last}',
    };
    return [if (names.isNotEmpty) names, if (fileMb > 0) 'up to $fileMb MB each'].join(', ');
  }

  factory ReviewRules.fromJson(Object? v) {
    final j = _map(v);
    return ReviewRules(
      enabled: _bool(j['enabled'], fallback: true),
      commentRequired: _bool(j['comment_required']),
      commentMin: _int(j['comment_min']),
      commentMax: _int(j['comment_max']),
      filesMax: _int(j['files_max']),
      fileMb: _int(j['file_mb']),
      fileTypes: [
        for (final t in _rawList(j['file_types'])) _str(t).trim().toLowerCase().replaceAll('.', ''),
      ].where((t) => t.isNotEmpty).toList(growable: false),
      moderated: _bool(j['moderated'], fallback: true),
    );
  }
}

/// A file attached to a review. [url] is an authenticated `GET` that streams
/// the file — nothing is on a public bucket, so it is never cached to disk.
class ReviewFile {
  const ReviewFile({required this.uuid, required this.url, required this.kind});

  final String uuid;
  final String url;

  /// `image` for a photo; anything else is a document (a PDF).
  final String kind;

  bool get isImage => kind.trim().toLowerCase() == 'image';

  factory ReviewFile.fromJson(Object? v) {
    final j = _map(v);
    return ReviewFile(uuid: _str(j['uuid']), url: _str(j['url']), kind: _str(j['kind']));
  }
}

/// One thing a customer may still review on an order.
class ReviewTarget {
  const ReviewTarget({
    required this.type,
    required this.id,
    required this.name,
    required this.canWrite,
    this.reviewUuid = '',
    this.status,
  });

  final ReviewTargetType type;
  final int id;

  /// The business or product name.
  final String name;

  /// Already false when they have reviewed this target or the window has
  /// closed. The app never works this out for itself.
  final bool canWrite;

  /// The review they already wrote about this target, if any.
  final String reviewUuid;
  final ReviewStatus? status;

  bool get reviewed => reviewUuid.isNotEmpty;

  static ReviewTarget? fromJson(Object? v) {
    final j = _map(v);
    final type = ReviewTargetType.parse(j['type']);
    if (type == null) return null;
    final review = _map(j['review']);
    return ReviewTarget(
      type: type,
      id: _int(j['id']),
      name: _str(j['name']),
      canWrite: _bool(j['can_write']),
      reviewUuid: _str(review['uuid']),
      status: review.isEmpty ? null : ReviewStatus.parse(review['status']),
    );
  }
}

/// A completed order with the targets it opens up.
class PendingOrder {
  const PendingOrder({
    required this.orderType,
    required this.orderId,
    required this.title,
    required this.kind,
    required this.completedAt,
    required this.windowClosed,
    required this.targets,
  });

  /// `Normal` or `Custom`, sent straight back when writing.
  final String orderType;
  final int orderId;

  /// What was bought, e.g. "Galaxy A36 128GB".
  final String title;

  /// How it was paid, e.g. `cash`. The brand target only appears on a cash
  /// order — the server decides that, not the app.
  final String kind;
  final DateTime? completedAt;
  final bool windowClosed;
  final List<ReviewTarget> targets;

  /// The targets still worth a "Write a review" button.
  List<ReviewTarget> get open => targets.where((t) => t.canWrite).toList(growable: false);

  /// Matches the `order_id` / `order_type` a review push carries.
  bool matches(int? id, String? type) =>
      id != null && id == orderId && (type == null || type.isEmpty || type.toLowerCase() == orderType.toLowerCase());

  factory PendingOrder.fromJson(Map<String, dynamic> j) => PendingOrder(
        orderType: _str(j['order_type']),
        orderId: _int(j['order_id']),
        title: _str(j['title']),
        kind: _str(j['kind']),
        completedAt: _date(j['completed_at']),
        windowClosed: _bool(j['window_closed']),
        targets: [for (final t in _rawList(j['targets'])) ?ReviewTarget.fromJson(t)],
      );
}

/// `GET api/account/reviews/pending`.
class PendingReviews {
  const PendingReviews({required this.waiting, required this.orders, required this.rules});

  const PendingReviews.none() : waiting = 0, orders = const [], rules = const ReviewRules();

  /// How many targets are still open — the badge on the account menu.
  final int waiting;
  final List<PendingOrder> orders;
  final ReviewRules rules;

  /// Orders with at least one target still open.
  List<PendingOrder> get openOrders => orders.where((o) => o.open.isNotEmpty).toList(growable: false);

  factory PendingReviews.fromJson(Object? data) {
    final j = _map(data);
    return PendingReviews(
      waiting: _int(j['waiting']),
      orders: atomList(j['orders']).map(PendingOrder.fromJson).toList(growable: false),
      rules: ReviewRules.fromJson(j['rules']),
    );
  }
}

/// A review the customer has written (`GET api/account/reviews`).
class MyReview {
  const MyReview({
    required this.uuid,
    required this.targetType,
    required this.targetId,
    required this.targetName,
    required this.orderType,
    required this.orderId,
    required this.rating,
    required this.comment,
    required this.status,
    required this.statusLabel,
    required this.canEdit,
    required this.files,
    required this.reply,
    required this.createdAt,
  });

  final String uuid;
  final ReviewTargetType? targetType;
  final int targetId;
  final String targetName;
  final String orderType;
  final int orderId;
  final int rating;
  final String comment;
  final ReviewStatus status;

  /// The words to show, as the server sent them, so the chip never
  /// contradicts what the server calls this review.
  final String statusLabel;
  final bool canEdit;
  final List<ReviewFile> files;

  /// What the seller or brand answered, or empty.
  final String reply;
  final DateTime? createdAt;

  bool get hasReply => reply.trim().isNotEmpty;

  factory MyReview.fromJson(Map<String, dynamic> j) {
    final status = ReviewStatus.parse(j['status']);
    final label = _str(j['status_label']).trim();
    return MyReview(
      uuid: _str(j['uuid']),
      targetType: ReviewTargetType.parse(j['target_type']),
      targetId: _int(j['target_id']),
      targetName: _str(j['target_name']),
      orderType: _str(j['order_type']),
      orderId: _int(j['order_id']),
      rating: _int(j['rating']),
      comment: _str(j['comment']),
      status: status,
      statusLabel: label.isEmpty ? status.fallbackLabel : label,
      canEdit: _bool(j['can_edit'], fallback: true),
      files: [for (final f in _rawList(j['files'])) ReviewFile.fromJson(f)],
      reply: _str(j['reply']),
      createdAt: _date(j['created_at']),
    );
  }
}

class MyReviewsPage {
  const MyReviewsPage(this.reviews, this.pagination);

  final List<MyReview> reviews;
  final AtomPagination pagination;

  factory MyReviewsPage.fromJson(Object? data) {
    // Either `{reviews: [...], pagination: {...}}` or a bare list.
    if (data is List) {
      final rows = atomList(data).map(MyReview.fromJson).toList(growable: false);
      return MyReviewsPage(rows, AtomPagination.single(rows.length));
    }
    final j = _map(data);
    final rows = atomList(j['reviews'] ?? j['data']).map(MyReview.fromJson).toList(growable: false);
    return MyReviewsPage(rows, atomReviewPagination(j['pagination'], rows.length));
  }
}

/// A review as anyone sees it on a seller, brand or product.
class PublicReview {
  const PublicReview({
    required this.uuid,
    required this.rating,
    required this.comment,
    required this.name,
    required this.verifiedBuyer,
    required this.files,
    required this.reply,
    required this.createdAt,
  });

  final String uuid;
  final int rating;
  final String comment;

  /// Already shortened by the server ("Ahmed K."). There is no full name
  /// anywhere, by design — never try to build one.
  final String name;
  final bool verifiedBuyer;
  final List<ReviewFile> files;

  /// The business's answer, shown indented under the review.
  final String reply;
  final DateTime? createdAt;

  bool get hasReply => reply.trim().isNotEmpty;

  factory PublicReview.fromJson(Map<String, dynamic> j) => PublicReview(
        uuid: _str(j['uuid']),
        rating: _int(j['rating']),
        comment: _str(j['comment']),
        name: _str(j['name']),
        verifiedBuyer: _bool(j['verified_buyer']),
        files: [for (final f in _rawList(j['files'])) ReviewFile.fromJson(f)],
        reply: _str(j['reply']),
        createdAt: _date(j['created_at']),
      );
}

/// The average, the count and the five-bar spread — all worked out by the
/// server. The app never calculates a rating of its own: this is the figure
/// the buyer and the business both see.
class ReviewSummary {
  const ReviewSummary({required this.count, required this.average, required this.stars});

  const ReviewSummary.empty()
      : count = 0,
        average = 0,
        stars = const {};

  final int count;
  final double average;

  /// Stars 1–5 mapped to how many reviews gave them.
  final Map<int, int> stars;

  /// Nothing published, or Atomshop has reviews switched off. The app shows
  /// nothing either way, so it does not need to tell them apart.
  bool get isEmpty => count <= 0;

  int starCount(int star) => stars[star] ?? 0;

  /// "4.3"
  String get averageLabel => average.toStringAsFixed(1);

  factory ReviewSummary.fromJson(Object? v) {
    final j = _map(v);
    final stars = _map(j['stars']);
    return ReviewSummary(
      count: _int(j['count']),
      average: _double(j['average']),
      stars: {for (var star = 1; star <= 5; star++) star: _int(stars['$star'])},
    );
  }
}

/// `GET api/reviews/{type}/{id}`.
class PublicReviewsPage {
  const PublicReviewsPage(this.summary, this.reviews, this.pagination);

  final ReviewSummary summary;
  final List<PublicReview> reviews;
  final AtomPagination pagination;

  factory PublicReviewsPage.fromJson(Object? data) {
    final j = _map(data);
    final rows = atomList(j['reviews']).map(PublicReview.fromJson).toList(growable: false);
    return PublicReviewsPage(ReviewSummary.fromJson(j['summary']), rows, atomReviewPagination(j['pagination'], rows.length));
  }
}

/// The reviews endpoints page with `{page, per_page, total, last_page}`
/// where the rest of the API sends `current_page`.
AtomPagination atomReviewPagination(Object? v, int fallbackCount) {
  final j = _map(v);
  if (j.isEmpty) return AtomPagination.single(fallbackCount);
  return AtomPagination.fromJson({
    'current_page': j['current_page'] ?? j['page'],
    'last_page': j['last_page'],
    'per_page': j['per_page'],
    'total': j['total'],
    if (j['has_more'] != null) 'has_more': j['has_more'],
  }, fallbackCount: fallbackCount);
}

/// Why the server refused a review. The customer reads the server's
/// `message`; this only decides what the screen does next.
enum ReviewRefusal {
  /// They have already reviewed this target — refresh the list.
  already('already'),

  /// The time to review has passed — remove the card.
  window('window'),

  /// The order is not finished — refresh.
  notCompleted('not_completed'),

  /// Reviews are paused — hide the entry point.
  off('off'),
  kindOff('kind_off'),

  // The four below cannot happen from a card the list gave us: logged, not
  // explained away.
  notYours('not_yours'),
  noTarget('no_target'),
  brandNotCash('brand_not_cash'),
  notCatalogue('not_catalogue'),

  /// Something else, or not a refusal at all.
  unknown('');

  const ReviewRefusal(this.apiName);

  final String apiName;

  /// Reviews are switched off, for everyone or for this kind of target.
  bool get isPaused => this == off || this == kindOff;

  /// The pending list is out of date: reload it.
  bool get needsRefresh => this == already || this == window || this == notCompleted;

  /// Should not happen from a card the list gave us — log it.
  bool get shouldNotHappen => this == notYours || this == noTarget || this == brandNotCash || this == notCatalogue;

  /// Reads `data.reason` off a 422 from the reviews endpoints.
  static ReviewRefusal of(Object? error) {
    if (error is! AtomApiException) return unknown;
    final reason = _str(error.data['reason']).trim().toLowerCase();
    for (final r in values) {
      if (r != unknown && r.apiName == reason) return r;
    }
    return unknown;
  }
}

class AtomReviewsApi {
  const AtomReviewsApi(this._http);

  final AtomHttp _http;

  /// What the customer can review, and the rules every form is built from.
  Future<PendingReviews> pending() async => PendingReviews.fromJson(await _http.get('account/reviews/pending'));

  /// What they have written already.
  Future<MyReviewsPage> mine({int page = 1, int perPage = 20}) async =>
      MyReviewsPage.fromJson(await _http.get('account/reviews', query: {'page': page, 'per_page': perPage}));

  /// One target per request. To rate the seller and the product, send two.
  Future<MyReview> write({
    required String orderType,
    required int orderId,
    required ReviewTargetType targetType,
    required int targetId,
    required int rating,
    String comment = '',
    List<String> files = const [],
  }) =>
      _submit('account/reviews', {
        'order_type': orderType,
        'order_id': orderId,
        'target_type': targetType.apiName,
        'target_id': targetId,
        'rating': rating,
        if (comment.trim().isNotEmpty) 'comment': comment.trim(),
      }, files);

  /// Change one. Files sent here are **added**, not replaced, and a review
  /// that was showing goes back to waiting.
  Future<MyReview> edit({required String uuid, required int rating, String comment = '', List<String> files = const []}) => _submit(
        'account/reviews/$uuid',
        {
          'rating': rating,
          if (comment.trim().isNotEmpty) 'comment': comment.trim(),
        },
        files,
      );

  Future<MyReview> _submit(String path, Map<String, dynamic> fields, List<String> files) async {
    final data = files.isEmpty ? await _http.post(path, fields) : await _http.postFiles(path, fields, {'files[]': files});
    return MyReview.fromJson(_map(data));
  }

  /// A seller's, brand's or product's reviews. Public — no token.
  Future<PublicReviewsPage> public(ReviewTargetType type, int id, {int page = 1, int perPage = 10}) async =>
      PublicReviewsPage.fromJson(await _http.get('reviews/${type.apiName}/$id', query: {'page': page, 'per_page': perPage}));

  /// The brand's rating off `api/app/brands/{slug}`, which already carries
  /// it (docs/reviews-api.md §6). Seller and product cards get theirs with
  /// the card, so only the brand header needs a lookup — and it is still
  /// not the reviews endpoint, which is for when the reviews are opened.
  /// There is no spread here: only the average and the count.
  Future<ReviewSummary> brandRating(String slug) async {
    final j = _map(await _http.get('app/brands/$slug'));
    return ReviewSummary(count: _int(j['rating_count']), average: _double(j['rating']), stars: const {});
  }
}

final atomReviewsApiProvider = Provider<AtomReviewsApi>((ref) => AtomReviewsApi(ref.watch(atomHttpProvider)));
