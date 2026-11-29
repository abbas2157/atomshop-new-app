import 'package:flutter/material.dart';

import '../../data/atom_reviews.dart';
import '../../design/atom_text.dart';
import '../../design/atom_tokens.dart';
import '../../utils/atom_format.dart';
import '../../widgets/atom_button.dart';
import '../../widgets/atom_proof_image.dart';
import '../../widgets/atom_stars.dart';
import '../../widgets/atom_states.dart';
import '../../widgets/atom_surfaces.dart';

/// The cards and blocks the three review screens are built from.

/// The state of a written review. The words are the server's
/// (`status_label`); only the colour is decided here.
class ReviewStatusChip extends StatelessWidget {
  const ReviewStatusChip({super.key, required this.review});

  final MyReview review;

  @override
  Widget build(BuildContext context) {
    final tone = switch (review.status) {
      ReviewStatus.pending => AtomTone.amber,
      ReviewStatus.published => AtomTone.green,
      ReviewStatus.hidden => AtomTone.neutral,
    };
    return AtomBadge(review.statusLabel, tone: tone);
  }
}

/// Thumbnails of the files on a review. Pictures open full screen; a
/// document (a PDF) is shown as a tile — there is nothing to open it with
/// that would not mean keeping a copy on the phone, and these files are not
/// public.
class ReviewProofStrip extends StatelessWidget {
  const ReviewProofStrip({super.key, required this.files, this.size = 64});

  final List<ReviewFile> files;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (files.isEmpty) return const SizedBox.shrink();
    final images = files.where((f) => f.isImage).toList(growable: false);

    return Wrap(
      spacing: AtomSpace.xs,
      runSpacing: AtomSpace.xs,
      children: [
        for (final file in files)
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox.square(
              dimension: size,
              child: file.isImage
                  ? Semantics(
                      button: true,
                      label: 'Open photo ${images.indexOf(file) + 1} of ${images.length}',
                      excludeSemantics: true,
                      child: Material(
                        color: AtomColors.surface,
                        child: InkWell(
                          onTap: () => showAtomProofViewer(context, images, images.indexOf(file)),
                          child: AtomProofImage(url: file.url),
                        ),
                      ),
                    )
                  : const AtomProofDocument(label: 'File'),
            ),
          ),
      ],
    );
  }
}

/// Full-screen proof pictures, swipeable and zoomable.
Future<void> showAtomProofViewer(BuildContext context, List<ReviewFile> images, int index) {
  if (images.isEmpty) return Future.value();
  return Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => _ProofViewer(images: images, initial: index.clamp(0, images.length - 1)),
    ),
  );
}

class _ProofViewer extends StatefulWidget {
  const _ProofViewer({required this.images, required this.initial});

  final List<ReviewFile> images;
  final int initial;

  @override
  State<_ProofViewer> createState() => _ProofViewerState();
}

class _ProofViewerState extends State<_ProofViewer> {
  late final PageController _controller = PageController(initialPage: widget.initial);
  late int _index = widget.initial;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.images.length;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            PageView.builder(
              controller: _controller,
              itemCount: total,
              onPageChanged: (i) => setState(() => _index = i),
              itemBuilder: (_, i) => InteractiveViewer(
                maxScale: 4,
                child: AtomProofImage(
                  url: widget.images[i].url,
                  fit: BoxFit.contain,
                  semanticLabel: 'Photo ${i + 1} of $total',
                ),
              ),
            ),
            Positioned(
              top: AtomSpace.xs,
              left: AtomSpace.xs,
              child: IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.close_rounded, color: AtomColors.white),
                tooltip: 'Close',
                iconSize: 26,
              ),
            ),
            if (total > 1)
              Positioned(
                bottom: AtomSpace.md,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(AtomRadius.pill)),
                    child: Text('${_index + 1} of $total', style: AtomText.small.copyWith(color: AtomColors.white)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The business's answer, indented under the review it answers.
class ReviewReply extends StatelessWidget {
  const ReviewReply({super.key, required this.reply, required this.from});

  final String reply;

  /// The business that answered, for the line above the words.
  final String from;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: AtomSpace.sm, left: AtomSpace.md),
      padding: const EdgeInsets.fromLTRB(AtomSpace.sm, AtomSpace.xs, AtomSpace.xs, AtomSpace.xs),
      decoration: const BoxDecoration(border: Border(left: BorderSide(color: AtomColors.line2, width: 3))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.reply_rounded, size: 13, color: AtomColors.muted),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  from.isEmpty ? 'Reply' : 'Reply from $from',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AtomText.small.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(reply, style: AtomText.body.copyWith(fontSize: 13)),
        ],
      ),
    );
  }
}

/// One open target on a completed order: what it is, which order, and the
/// way in to the form.
class PendingTargetCard extends StatelessWidget {
  const PendingTargetCard({super.key, required this.order, required this.target, required this.onWrite});

  final PendingOrder order;
  final ReviewTarget target;
  final VoidCallback onWrite;

  @override
  Widget build(BuildContext context) {
    final icon = switch (target.type) {
      ReviewTargetType.seller => Icons.storefront_outlined,
      ReviewTargetType.product => Icons.smartphone_outlined,
      ReviewTargetType.brand => Icons.verified_outlined,
    };

    return AtomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(color: AtomColors.primarySoft, borderRadius: BorderRadius.circular(12)),
                child: Icon(icon, size: 19, color: AtomColors.primary),
              ),
              const SizedBox(width: AtomSpace.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(target.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: AtomText.subheading),
                    Text(target.type.line, style: AtomText.small),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AtomSpace.xs),
          Row(
            children: [
              const Icon(Icons.inventory_2_outlined, size: 14, color: AtomColors.muted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(order.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AtomText.small.copyWith(color: AtomColors.body)),
              ),
            ],
          ),
          const SizedBox(height: AtomSpace.sm),
          AtomButton(
            label: 'Write a review',
            icon: Icons.rate_review_outlined,
            size: AtomButtonSize.medium,
            expand: true,
            onPressed: onWrite,
          ),
        ],
      ),
    );
  }
}

/// A review the customer has written.
class WrittenReviewCard extends StatelessWidget {
  const WrittenReviewCard({
    super.key,
    required this.review,
    required this.onEdit,
    required this.onHiddenTap,
    this.highlight = false,
  });

  final MyReview review;

  /// Null when the server says this one can no longer be changed.
  final VoidCallback? onEdit;

  /// A hidden review gets no explanation beyond the chip. This offers
  /// "Contact support", and nothing more.
  final VoidCallback onHiddenTap;

  /// Ringed, because a push brought them straight to this review.
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final edit = onEdit;
    return AtomCard(
      borderColor: highlight ? AtomColors.primary : AtomColors.line,
      color: highlight ? AtomColors.primarySoft : AtomColors.white,
      onTap: review.status == ReviewStatus.hidden ? onHiddenTap : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(review.targetName, maxLines: 2, overflow: TextOverflow.ellipsis, style: AtomText.subheading),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        AtomStars(value: review.rating.toDouble(), size: 15),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            [if (review.targetType != null) review.targetType!.label, AtomFormat.date(review.createdAt)].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AtomText.small,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AtomSpace.xs),
              ReviewStatusChip(review: review),
            ],
          ),
          if (review.comment.trim().isNotEmpty) ...[
            const SizedBox(height: AtomSpace.xs),
            Text(review.comment, style: AtomText.body),
          ],
          if (review.files.isNotEmpty) ...[
            const SizedBox(height: AtomSpace.sm),
            ReviewProofStrip(files: review.files),
          ],
          if (review.hasReply) ReviewReply(reply: review.reply, from: review.targetName),
          if (edit != null) ...[
            const SizedBox(height: AtomSpace.sm),
            Align(
              alignment: Alignment.centerLeft,
              child: AtomButton(
                label: 'Change it',
                icon: Icons.edit_outlined,
                size: AtomButtonSize.small,
                variant: AtomButtonVariant.secondary,
                onPressed: edit,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// One review on a seller, brand or product page.
class PublicReviewTile extends StatelessWidget {
  const PublicReviewTile({super.key, required this.review, required this.businessName});

  final PublicReview review;

  /// Whose page this is, for the line above a reply.
  final String businessName;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AtomSpace.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AtomStars(value: review.rating.toDouble(), size: 15),
              const SizedBox(width: AtomSpace.xs),
              Flexible(
                // Already shortened by the server. There is no full name.
                child: Text(review.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AtomText.label.copyWith(fontSize: 13)),
              ),
              if (review.verifiedBuyer) ...[
                const SizedBox(width: 6),
                const AtomBadge('Verified buyer', tone: AtomTone.green, icon: Icons.verified_rounded),
              ],
            ],
          ),
          const SizedBox(height: 2),
          Text(AtomFormat.date(review.createdAt), style: AtomText.small.copyWith(fontSize: 11)),
          if (review.comment.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(review.comment, style: AtomText.body),
          ],
          if (review.files.isNotEmpty) ...[
            const SizedBox(height: AtomSpace.xs),
            ReviewProofStrip(files: review.files, size: 56),
          ],
          if (review.hasReply) ReviewReply(reply: review.reply, from: businessName),
        ],
      ),
    );
  }
}

/// Loading placeholder shaped like a list of reviews.
class ReviewListSkeleton extends StatelessWidget {
  const ReviewListSkeleton({super.key, this.rows = 3});

  final int rows;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < rows; i++)
          const Padding(
            padding: EdgeInsets.only(bottom: AtomSpace.sm),
            child: AtomCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AtomSkeleton(width: 140, height: 15),
                  SizedBox(height: 8),
                  AtomSkeleton(width: 100, height: 12),
                  SizedBox(height: 10),
                  AtomSkeleton(height: 12),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
