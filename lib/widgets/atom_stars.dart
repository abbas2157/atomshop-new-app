import 'package:flutter/material.dart';

import '../data/atom_reviews.dart';
import '../design/atom_text.dart';
import '../design/atom_tokens.dart';
import 'atom_focus_ring.dart';

/// Stars, everywhere they appear. Every figure drawn here comes from the
/// server: the app never averages ratings itself.

/// What each rating means, in words. A colour alone is not a rating, so the
/// chosen value is always spelled out beside the stars.
const atomRatingWords = <int, String>{
  1: 'Poor',
  2: 'Not great',
  3: 'Okay',
  4: 'Good',
  5: 'Excellent',
};

String atomRatingWord(int rating) => atomRatingWords[rating] ?? '';

/// A read-only row of stars for [value] (halves are drawn), with an
/// optional "4.3 (23)" beside it.
class AtomStars extends StatelessWidget {
  const AtomStars({
    super.key,
    required this.value,
    this.size = 16,
    this.count,
    this.showValue = false,
    this.color = AtomColors.amber,
    this.emptyColor = AtomColors.line2,
    this.labelColor,
  });

  /// The server's average, 0–5.
  final double value;
  final double size;

  /// How many reviews, shown in brackets when given.
  final int? count;

  /// Put "4.3" before the stars.
  final bool showValue;
  final Color color;
  final Color emptyColor;
  final Color? labelColor;

  @override
  Widget build(BuildContext context) {
    final rounded = (value * 2).round() / 2;
    final reviews = count;
    final label = [
      '${value.toStringAsFixed(1)} out of 5',
      if (reviews != null) '$reviews ${reviews == 1 ? 'review' : 'reviews'}',
    ].join(', ');
    final text = labelColor ?? AtomColors.body;

    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showValue) ...[
            Text(value.toStringAsFixed(1), style: AtomText.label.copyWith(fontSize: size - 2, color: text)),
            const SizedBox(width: 4),
          ],
          for (var star = 1; star <= 5; star++)
            Icon(
              rounded >= star
                  ? Icons.star_rounded
                  : (rounded >= star - 0.5 ? Icons.star_half_rounded : Icons.star_outline_rounded),
              size: size,
              color: rounded >= star - 0.5 ? color : emptyColor,
            ),
          if (reviews != null) ...[
            const SizedBox(width: 4),
            Text('($reviews)', style: AtomText.small.copyWith(fontSize: size - 4, color: text)),
          ],
        ],
      ),
    );
  }
}

/// The 1–5 picker on the review form: large tap targets, and the chosen
/// value in words beside them.
class AtomStarPicker extends StatelessWidget {
  const AtomStarPicker({super.key, required this.value, required this.onChanged, this.error = false});

  /// 0 until they choose.
  final int value;
  final ValueChanged<int> onChanged;

  /// Draw the hint line in red (they tried to send without a rating).
  final bool error;

  @override
  Widget build(BuildContext context) {
    final word = atomRatingWord(value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          label: 'Your rating',
          value: value == 0 ? 'Not set' : '$value out of 5, $word',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var star = 1; star <= 5; star++)
                Semantics(
                  button: true,
                  selected: value >= star,
                  label: '$star ${star == 1 ? 'star' : 'stars'}, ${atomRatingWord(star)}',
                  excludeSemantics: true,
                  child: AtomFocusRing(
                    shape: const CircleBorder(),
                    builder: (context, onFocusChange) => Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        onTap: () => onChanged(star),
                        onFocusChange: onFocusChange,
                        customBorder: const CircleBorder(),
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Icon(
                            value >= star ? Icons.star_rounded : Icons.star_outline_rounded,
                            size: 38,
                            color: value >= star ? AtomColors.amber : AtomColors.line2,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (word.isNotEmpty) ...[
                const SizedBox(width: AtomSpace.xs),
                Flexible(
                  child: Text(word, maxLines: 1, overflow: TextOverflow.ellipsis, style: AtomText.subheading.copyWith(fontSize: 16)),
                ),
              ],
            ],
          ),
        ),
        if (value == 0)
          Padding(
            padding: const EdgeInsets.only(left: 6, top: 2),
            child: Text(
              'Tap a star to rate',
              style: AtomText.small.copyWith(color: error ? AtomColors.rose : AtomColors.muted),
            ),
          ),
      ],
    );
  }
}

/// The block above a list of reviews: the average large, stars, the count
/// and the five-bar spread. Straight from the server's `summary`.
class AtomRatingSummary extends StatelessWidget {
  const AtomRatingSummary({super.key, required this.summary});

  final ReviewSummary summary;

  @override
  Widget build(BuildContext context) {
    final count = summary.count;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(summary.averageLabel, style: AtomText.title.copyWith(fontSize: 40, height: 1.1)),
            const SizedBox(height: 2),
            AtomStars(value: summary.average, size: 15),
            const SizedBox(height: 2),
            Text('$count ${count == 1 ? 'review' : 'reviews'}', style: AtomText.small),
          ],
        ),
        const SizedBox(width: AtomSpace.md),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var star = 5; star >= 1; star--) _SpreadBar(star: star, value: summary.starCount(star), total: count),
            ],
          ),
        ),
      ],
    );
  }
}

class _SpreadBar extends StatelessWidget {
  const _SpreadBar({required this.star, required this.value, required this.total});

  final int star;
  final int value;
  final int total;

  @override
  Widget build(BuildContext context) {
    final share = total <= 0 ? 0.0 : value / total;
    return Semantics(
      label: '$star ${star == 1 ? 'star' : 'stars'}, $value',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            SizedBox(width: 10, child: Text('$star', textAlign: TextAlign.end, style: AtomText.small.copyWith(fontSize: 11))),
            const SizedBox(width: 2),
            const Icon(Icons.star_rounded, size: 11, color: AtomColors.amber),
            const SizedBox(width: 6),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AtomRadius.pill),
                child: LinearProgressIndicator(
                  value: share,
                  minHeight: 7,
                  backgroundColor: AtomColors.surface,
                  valueColor: const AlwaysStoppedAnimation(AtomColors.amber),
                ),
              ),
            ),
            SizedBox(
              width: 28,
              child: Text('$value', textAlign: TextAlign.end, style: AtomText.small.copyWith(fontSize: 11)),
            ),
          ],
        ),
      ),
    );
  }
}
