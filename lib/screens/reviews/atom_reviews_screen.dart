import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/atom_reviews.dart';
import '../../data/atom_sellers.dart' show AtomPagination;
import '../../design/atom_text.dart';
import '../../design/atom_tokens.dart';
import '../../responsive/atom_responsive.dart';
import '../../widgets/atom_page.dart';
import '../../widgets/atom_stars.dart';
import '../../widgets/atom_states.dart';
import '../../widgets/atom_surfaces.dart';
import 'atom_review_widgets.dart';

/// Everyone's reviews of one seller, brand or product
/// (`GET api/reviews/{type}/{id}` — public, no token).
///
/// The summary is the server's: the average shown here is the one the buyer
/// and the business both see, never one the app worked out.
class AtomReviewsScreen extends ConsumerStatefulWidget {
  const AtomReviewsScreen({super.key, required this.type, required this.id, required this.name});

  final ReviewTargetType type;
  final int id;

  /// Whose reviews these are, for the top bar and the reply lines.
  final String name;

  @override
  ConsumerState<AtomReviewsScreen> createState() => _AtomReviewsScreenState();
}

class _AtomReviewsScreenState extends ConsumerState<AtomReviewsScreen> {
  final _scroll = ScrollController();

  final List<PublicReview> _reviews = [];
  ReviewSummary? _summary;
  AtomPagination? _pagination;
  bool _loading = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _load(reset: true);
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  /// Next page as the list nears its end.
  void _onScroll() {
    if (!_scroll.hasClients) return;
    if (_scroll.position.extentAfter < 500) _load();
  }

  Future<void> _load({bool reset = false}) async {
    if (!reset && (_loading || _pagination?.hasMore != true)) return;
    final page = reset ? 1 : (_pagination?.nextPage ?? 1);
    setState(() {
      _loading = true;
      if (reset) {
        _error = null;
        _reviews.clear();
        _pagination = null;
      }
    });
    try {
      final result = await ref.read(atomReviewsApiProvider).public(widget.type, widget.id, page: page);
      if (!mounted) return;
      setState(() {
        _summary = result.summary;
        _reviews.addAll(result.reviews);
        _pagination = result.pagination;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final gutter = context.atomGutter;
    final summary = _summary;
    final error = _error;
    final firstLoad = summary == null && _reviews.isEmpty;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: AtomPageWidth(
          child: Column(
            children: [
              AtomTopBar(title: 'Reviews', subtitle: widget.name.isEmpty ? null : widget.name),
              Expanded(
                child: RefreshIndicator(
                  color: AtomColors.primary,
                  onRefresh: () => _load(reset: true),
                  child: CustomScrollView(
                    controller: _scroll,
                    slivers: [
                      if (firstLoad && _loading)
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(gutter, AtomSpace.sm, gutter, 0),
                          sliver: const SliverToBoxAdapter(child: ReviewListSkeleton()),
                        )
                      else if (firstLoad && error != null)
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(gutter, AtomSpace.lg, gutter, 0),
                          sliver: SliverToBoxAdapter(child: AtomErrorState(error: error, onRetry: () => _load(reset: true))),
                        )
                      // Nothing published, or Atomshop has reviews switched
                      // off. Either way the app shows nothing at all: no
                      // empty block and no "0 reviews".
                      else if (summary != null && summary.isEmpty)
                        const SliverToBoxAdapter(child: SizedBox.shrink())
                      else ...[
                        if (summary != null)
                          SliverPadding(
                            padding: EdgeInsets.fromLTRB(gutter, AtomSpace.sm, gutter, 0),
                            sliver: SliverToBoxAdapter(
                              child: AtomCard(child: AtomRatingSummary(summary: summary)),
                            ),
                          ),
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(gutter, AtomSpace.xs, gutter, 0),
                          sliver: SliverList.separated(
                            itemCount: _reviews.length,
                            separatorBuilder: (_, _) => const Divider(height: 1, color: AtomColors.line),
                            itemBuilder: (context, i) => PublicReviewTile(review: _reviews[i], businessName: widget.name),
                          ),
                        ),
                        if (_loading && _reviews.isNotEmpty)
                          const SliverToBoxAdapter(
                            child: Padding(
                              padding: EdgeInsets.all(AtomSpace.md),
                              child: Center(child: SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2))),
                            ),
                          ),
                        if (error != null && _reviews.isNotEmpty)
                          SliverPadding(
                            padding: EdgeInsets.fromLTRB(gutter, AtomSpace.sm, gutter, 0),
                            sliver: SliverToBoxAdapter(
                              child: Text(
                                'More reviews could not be loaded. Pull down to try again.',
                                style: AtomText.small.copyWith(color: AtomColors.body),
                              ),
                            ),
                          ),
                      ],
                      const SliverToBoxAdapter(child: SizedBox(height: AtomSpace.xl)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The reviews block on a product or seller screen: the summary and the way
/// in to the full list.
///
/// **Shows nothing at all when the count is 0** — a product nobody has
/// reviewed looks like a product without a review section.
class ReviewsSection extends StatelessWidget {
  const ReviewsSection({
    super.key,
    required this.summary,
    required this.type,
    required this.id,
    required this.name,
  });

  /// The count and average that came with the product or the card — this
  /// section never calls `api/reviews/*` itself.
  final ReviewSummary summary;
  final ReviewTargetType type;
  final int id;
  final String name;

  @override
  Widget build(BuildContext context) {
    if (summary.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AtomSectionHeader(
          title: 'Reviews',
          actionLabel: 'See all',
          onAction: () => openAtomReviews(context, type: type, id: id, name: name),
        ),
        const SizedBox(height: AtomSpace.xs),
        AtomCard(
          onTap: () => openAtomReviews(context, type: type, id: id, name: name),
          child: AtomRatingSummary(summary: summary),
        ),
      ],
    );
  }
}

/// Opens the full list. Called only when the customer asks for the reviews,
/// never to put stars on a card.
Future<void> openAtomReviews(BuildContext context, {required ReviewTargetType type, required int id, required String name}) =>
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(builder: (_) => AtomReviewsScreen(type: type, id: id, name: name)),
    );
