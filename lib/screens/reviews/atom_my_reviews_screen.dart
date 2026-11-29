import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/atom_http.dart';
import '../../data/atom_reviews.dart';
import '../../data/atom_sellers.dart' show AtomPagination;
import '../../design/atom_text.dart';
import '../../design/atom_tokens.dart';
import '../../responsive/atom_responsive.dart';
import '../../shell/atom_nav.dart';
import '../../state/atom_reviews_providers.dart';
import '../../utils/atom_format.dart';
import '../../widgets/atom_button.dart';
import '../../widgets/atom_page.dart';
import '../../widgets/atom_states.dart';
import '../../widgets/atom_surfaces.dart';
import 'atom_review_form_screen.dart';
import 'atom_review_widgets.dart';

/// "My reviews": what is still open to review, and what they have written
/// (`GET api/account/reviews/pending`, `GET api/account/reviews`).
///
/// A review push opens this screen: [orderId] / [orderType] scroll to the
/// order that was completed, [reviewUuid] rings the review that was shown
/// or answered.
class AtomMyReviewsScreen extends ConsumerStatefulWidget {
  const AtomMyReviewsScreen({super.key, this.orderId, this.orderType = '', this.reviewUuid = ''});

  final int? orderId;
  final String orderType;
  final String reviewUuid;

  @override
  ConsumerState<AtomMyReviewsScreen> createState() => _AtomMyReviewsScreenState();
}

class _AtomMyReviewsScreenState extends ConsumerState<AtomMyReviewsScreen> {
  /// Pages after the first, which the provider owns.
  final List<MyReview> _more = [];
  AtomPagination? _pagination;
  bool _loadingMore = false;

  /// Set once, so the screen does not jump again on every rebuild.
  bool _scrolled = false;

  /// Frames still allowed for the card the push named to appear. Without a
  /// limit a push naming something that is not in the list (an order that
  /// has since closed) would schedule a frame forever.
  int _scrollTries = 60;
  final _targetKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (widget.orderId != null || widget.reviewUuid.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToPush());
    }
  }

  /// Brings the order or review the push named into view, once its card has
  /// been laid out.
  void _scrollToPush() {
    if (!mounted || _scrolled) return;
    final context = _targetKey.currentContext;
    if (context == null) {
      // The lists may still be loading; try again after the next frame,
      // and give up rather than wait for a card that will never come.
      if (_scrollTries-- > 0) WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToPush());
      return;
    }
    _scrolled = true;
    Scrollable.ensureVisible(context, duration: const Duration(milliseconds: 300), alignment: 0.1);
  }

  Future<void> _refresh() async {
    setState(() {
      _more.clear();
      _pagination = null;
    });
    refreshReviews(ref);
    await Future.wait([
      ref.read(pendingReviewsProvider.future).then<void>((_) {}, onError: (_) {}),
      ref.read(myReviewsProvider.future).then<void>((_) {}, onError: (_) {}),
    ]);
  }

  Future<void> _loadMore(AtomPagination from) async {
    final next = (_pagination ?? from).nextPage;
    if (_loadingMore || next == null) return;
    setState(() => _loadingMore = true);
    try {
      final page = await ref.read(atomReviewsApiProvider).mine(page: next);
      if (!mounted) return;
      setState(() {
        _more.addAll(page.reviews);
        _pagination = page.pagination;
        _loadingMore = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(atomMessage(error))));
    }
  }

  Future<void> _write(PendingOrder order, ReviewTarget target) async {
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(builder: (_) => AtomReviewFormScreen.write(order: order, target: target)),
    );
    if (mounted) await _refresh();
  }

  Future<void> _edit(MyReview review) async {
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(builder: (_) => AtomReviewFormScreen.edit(review: review)),
    );
    if (mounted) await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final pending = ref.watch(pendingReviewsProvider);
    final mine = ref.watch(myReviewsProvider);
    final gutter = context.atomGutter;

    final first = mine.value?.reviews ?? const <MyReview>[];
    final written = [...first, ..._more];
    final pagination = _pagination ?? mine.value?.pagination;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: AtomPageWidth(
          child: Column(
            children: [
              const AtomTopBar(title: 'My reviews'),
              Expanded(
                child: RefreshIndicator(
                  color: AtomColors.primary,
                  onRefresh: _refresh,
                  child: CustomScrollView(
                    slivers: [
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(gutter, AtomSpace.xs, gutter, 0),
                        sliver: SliverToBoxAdapter(
                          child: AtomAsync<PendingReviews>(
                            value: pending,
                            compactError: true,
                            onRetry: () => ref.invalidate(pendingReviewsProvider),
                            loading: const ReviewListSkeleton(rows: 1),
                            data: (data) => _Waiting(
                              data: data,
                              pushOrderId: widget.orderId,
                              pushOrderType: widget.orderType,
                              targetKey: _targetKey,
                              onWrite: _write,
                            ),
                          ),
                        ),
                      ),
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(gutter, AtomSpace.lg, gutter, 0),
                        sliver: SliverToBoxAdapter(
                          child: Row(
                            children: [
                              Expanded(child: Text('What you have written', style: AtomText.heading)),
                              if (written.isNotEmpty) Text('${pagination?.total ?? written.length}', style: AtomText.small),
                            ],
                          ),
                        ),
                      ),
                      if (mine.isLoading && written.isEmpty)
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(gutter, AtomSpace.sm, gutter, 0),
                          sliver: const SliverToBoxAdapter(child: ReviewListSkeleton()),
                        )
                      else if (mine.hasError && written.isEmpty)
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(gutter, AtomSpace.sm, gutter, 0),
                          sliver: SliverToBoxAdapter(
                            child: AtomErrorState(error: mine.error, onRetry: () => ref.invalidate(myReviewsProvider)),
                          ),
                        )
                      else if (written.isEmpty)
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(gutter, AtomSpace.md, gutter, 0),
                          sliver: const SliverToBoxAdapter(
                            child: AtomEmptyState(
                              icon: Icons.rate_review_outlined,
                              title: 'Nothing here yet',
                              message: 'You have not written a review yet. Once an order is completed it appears here.',
                            ),
                          ),
                        )
                      else
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(gutter, AtomSpace.sm, gutter, 0),
                          sliver: SliverList.builder(
                            itemCount: written.length,
                            itemBuilder: (context, i) {
                              final review = written[i];
                              final highlighted = widget.reviewUuid.isNotEmpty && review.uuid == widget.reviewUuid;
                              return Padding(
                                key: highlighted ? _targetKey : null,
                                padding: const EdgeInsets.only(bottom: AtomSpace.sm),
                                child: WrittenReviewCard(
                                  review: review,
                                  highlight: highlighted,
                                  onEdit: review.canEdit ? () => _edit(review) : null,
                                  onHiddenTap: () => showAtomHiddenReviewHelp(context, onContact: () => AtomNav.contact(context)),
                                ),
                              );
                            },
                          ),
                        ),
                      if (pagination?.hasMore == true)
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(gutter, AtomSpace.xs, gutter, 0),
                          sliver: SliverToBoxAdapter(
                            child: AtomButton(
                              label: 'Show more',
                              icon: Icons.expand_more_rounded,
                              variant: AtomButtonVariant.secondary,
                              size: AtomButtonSize.medium,
                              expand: true,
                              loading: _loadingMore,
                              onPressed: _loadingMore ? null : () => _loadMore(pagination!),
                            ),
                          ),
                        ),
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

/// "Waiting for your review" — one card per open target. The server decides
/// what is open (`can_write`); the app never works the rule out itself.
class _Waiting extends StatelessWidget {
  const _Waiting({
    required this.data,
    required this.pushOrderId,
    required this.pushOrderType,
    required this.targetKey,
    required this.onWrite,
  });

  final PendingReviews data;
  final int? pushOrderId;
  final String pushOrderType;

  /// Attached to the order a push named, so the screen can scroll to it.
  final GlobalKey targetKey;
  final void Function(PendingOrder order, ReviewTarget target) onWrite;

  @override
  Widget build(BuildContext context) {
    // Reviews switched off: no section, and no explanation to write.
    if (!data.rules.enabled) return const SizedBox.shrink();

    final orders = data.openOrders;
    if (orders.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text('Waiting for your review', style: AtomText.heading)),
            AtomBadge('${data.waiting}', tone: AtomTone.amber),
          ],
        ),
        const SizedBox(height: AtomSpace.xs),
        for (final order in orders) ...[
          Padding(
            key: order.matches(pushOrderId, pushOrderType) ? targetKey : null,
            padding: const EdgeInsets.only(top: AtomSpace.xs),
            child: Row(
              children: [
                const Icon(Icons.check_circle_outline_rounded, size: 14, color: AtomColors.green),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Completed ${AtomFormat.date(order.completedAt)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AtomText.small,
                  ),
                ),
              ],
            ),
          ),
          for (final target in order.open)
            Padding(
              padding: const EdgeInsets.only(top: AtomSpace.xs),
              child: PendingTargetCard(order: order, target: target, onWrite: () => onWrite(order, target)),
            ),
          const SizedBox(height: AtomSpace.xs),
        ],
      ],
    );
  }
}
