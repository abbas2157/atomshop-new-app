import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../data/atom_http.dart';
import '../../data/atom_reviews.dart';
import '../../design/atom_text.dart';
import '../../design/atom_tokens.dart';
import '../../state/atom_reviews_providers.dart';
import '../../widgets/atom_button.dart';
import '../../widgets/atom_dialog.dart';
import '../../widgets/atom_leave_guard.dart';
import '../../widgets/atom_page.dart';
import '../../widgets/atom_stars.dart';
import '../../widgets/atom_states.dart';
import '../../widgets/atom_surfaces.dart';
import '../../widgets/atom_text_field.dart';
import 'atom_review_widgets.dart';

/// Writing or changing one review (`POST api/account/reviews`,
/// `POST api/account/reviews/{uuid}`).
///
/// **One target per submission.** Rating the seller and the product is two
/// trips; the list makes the choice and this form does one job, so a proof
/// file always belongs to something in particular.
///
/// Every limit on this screen — whether a comment is needed, how long it
/// may be, how many files and how big — is read from [ReviewRules], which
/// the server sends with the pending list. Nothing here is hard-coded, so
/// an admin can change the settings without an app release.
class AtomReviewFormScreen extends ConsumerWidget {
  /// A new review for one open target on a completed order.
  const AtomReviewFormScreen.write({super.key, required PendingOrder order, required ReviewTarget target})
      : _order = order,
        _target = target,
        _review = null;

  /// Change a review they have already written.
  const AtomReviewFormScreen.edit({super.key, required MyReview review})
      : _order = null,
        _target = null,
        _review = review;

  final PendingOrder? _order;
  final ReviewTarget? _target;
  final MyReview? _review;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The rules are fetched, not remembered: the form is only ever built
    // from what the server says right now.
    final pending = ref.watch(pendingReviewsProvider);
    final review = _review;

    return AtomAsync<PendingReviews>(
      value: pending,
      onRetry: () => ref.invalidate(pendingReviewsProvider),
      loading: const _FormSkeleton(),
      data: (data) => _ReviewForm(
        rules: data.rules,
        order: _order,
        target: _target,
        review: review,
      ),
    );
  }
}

class _ReviewForm extends ConsumerStatefulWidget {
  const _ReviewForm({required this.rules, required this.order, required this.target, required this.review});

  final ReviewRules rules;
  final PendingOrder? order;
  final ReviewTarget? target;
  final MyReview? review;

  @override
  ConsumerState<_ReviewForm> createState() => _ReviewFormState();
}

class _ReviewFormState extends ConsumerState<_ReviewForm> {
  final _form = GlobalKey<FormState>();
  final _comment = TextEditingController();

  int _rating = 0;
  bool _ratingTouched = false;
  bool _dirty = false;
  bool _sending = false;

  /// Files chosen on this phone and not yet sent.
  final List<String> _picked = [];

  /// Set once the server has answered, so the screen can say what the
  /// server said about it — never that it is live.
  MyReview? _sent;

  ReviewRules get _rules => widget.rules;
  MyReview? get _review => widget.review;
  bool get _editing => _review != null;

  /// What is being reviewed, whichever mode we are in.
  String get _targetName => _review?.targetName ?? widget.target?.name ?? '';
  ReviewTargetType? get _targetType => _review?.targetType ?? widget.target?.type;

  @override
  void initState() {
    super.initState();
    final review = _review;
    if (review != null) {
      _rating = review.rating;
      _comment.text = review.comment;
    }
  }

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  void _markDirty() {
    if (!_dirty) setState(() => _dirty = true);
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  // ── Proof files ─────────────────────────────────────────────────────────

  /// How many more files the server would take.
  int get _roomLeft => _rules.filesMax - _picked.length;

  String _extensionOf(String path) {
    final name = path.split(Platform.pathSeparator).last.split('/').last;
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  }

  /// Keeps the files the server's rules allow and says why the others were
  /// left out, in the server's own numbers.
  Future<void> _accept(List<String> paths) async {
    final kept = <String>[];
    final refused = <String>{};
    for (final path in paths) {
      if (_picked.length + kept.length >= _rules.filesMax) {
        refused.add('You can add ${_rules.filesMax} ${_rules.filesMax == 1 ? 'file' : 'files'}.');
        break;
      }
      if (_rules.fileTypes.isNotEmpty && !_rules.fileTypes.contains(_extensionOf(path))) {
        refused.add('Only ${_rules.fileHint}.');
        continue;
      }
      final limit = _rules.fileBytes;
      if (limit != null) {
        final size = await File(path).length().catchError((_) => 0);
        if (size > limit) {
          refused.add('Each file must be under ${_rules.fileMb} MB.');
          continue;
        }
      }
      kept.add(path);
    }
    if (!mounted) return;
    if (kept.isNotEmpty) {
      setState(() => _picked.addAll(kept));
      _markDirty();
    }
    if (refused.isNotEmpty) _snack(refused.join(' '));
  }

  Future<void> _camera() async {
    try {
      // Only resize and recompress when the server takes JPEG; otherwise
      // the picture is sent exactly as the camera made it.
      final jpeg = _rules.fileTypes.contains('jpg') || _rules.fileTypes.contains('jpeg');
      final shot = await ImagePicker().pickImage(
        source: ImageSource.camera,
        maxWidth: jpeg ? 1600 : null,
        imageQuality: jpeg ? 85 : null,
      );
      if (shot != null) await _accept([shot.path]);
    } catch (_) {
      _snack('Could not open the camera.');
    }
  }

  Future<void> _gallery() async {
    try {
      final jpeg = _rules.fileTypes.contains('jpg') || _rules.fileTypes.contains('jpeg');
      final shots = await ImagePicker().pickMultiImage(
        limit: _roomLeft,
        maxWidth: jpeg ? 1600 : null,
        imageQuality: jpeg ? 85 : null,
      );
      if (shots.isNotEmpty) await _accept(shots.map((f) => f.path).toList(growable: false));
    } catch (_) {
      _snack('Could not open your photos.');
    }
  }

  /// For the types the server allows that are not pictures (a PDF receipt).
  Future<void> _file() async {
    try {
      final result = await FilePicker.pickFiles(
        dialogTitle: 'Add proof',
        type: _rules.fileTypes.isEmpty ? FileType.any : FileType.custom,
        allowedExtensions: _rules.fileTypes.isEmpty ? null : _rules.fileTypes,
      );
      final paths = [for (final f in result) ?f.path];
      if (paths.isNotEmpty) await _accept(paths);
    } catch (_) {
      _snack('Could not open your files.');
    }
  }

  // ── Sending ─────────────────────────────────────────────────────────────

  String? _validateComment(String? value) {
    final text = (value ?? '').trim();
    if (text.isEmpty) {
      return _rules.commentRequired ? 'Please write a few words about this.' : null;
    }
    if (_rules.commentMin > 0 && text.length < _rules.commentMin) {
      return 'Please write at least ${_rules.commentMin} characters.';
    }
    if (_rules.commentMax > 0 && text.length > _rules.commentMax) {
      return 'Please keep this under ${_rules.commentMax} characters.';
    }
    return null;
  }

  Future<void> _submit() async {
    // A second tap before the button repaints must not send twice.
    if (_sending) return;
    FocusScope.of(context).unfocus();
    setState(() => _ratingTouched = true);
    final formOk = _form.currentState?.validate() ?? false;
    if (_rating < 1) {
      _snack('Please choose a rating first.');
      return;
    }
    if (!formOk) return;

    setState(() => _sending = true);
    final api = ref.read(atomReviewsApiProvider);
    try {
      final review = _editing
          ? await api.edit(uuid: _review!.uuid, rating: _rating, comment: _comment.text, files: List.of(_picked))
          : await api.write(
              orderType: widget.order!.orderType,
              orderId: widget.order!.orderId,
              targetType: widget.target!.type,
              targetId: widget.target!.id,
              rating: _rating,
              comment: _comment.text,
              files: List.of(_picked),
            );
      if (!mounted) return;
      refreshReviews(ref);
      setState(() {
        _sending = false;
        _dirty = false;
        _sent = review;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _sending = false);
      _refused(error);
    }
  }

  /// Shows the server's own sentence, then does what the reason asks for.
  void _refused(Object error) {
    _snack(atomMessage(error));
    final reason = ReviewRefusal.of(error);

    if (reason.shouldNotHappen) {
      // The list gave us this card, so the server and the app disagree.
      debugPrint('[reviews] unexpected refusal "${reason.apiName}" for ${_targetType?.apiName} $_targetName');
      return;
    }
    if (reason.needsRefresh || reason.isPaused) {
      // The pending list is out of date (already reviewed, window closed,
      // order not finished) or reviews have been switched off. Reload it
      // and go back: the card is gone, or the whole section is.
      refreshReviews(ref);
      _dirty = false;
      Navigator.of(context).maybePop();
    }
  }

  // ── Screen ──────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final sent = _sent;
    if (sent != null) return _Sent(review: sent);

    final rules = _rules;
    final maxLength = rules.commentMax;

    return AtomLeaveGuard(
      dirty: _dirty,
      child: Form(
        key: _form,
        onChanged: _markDirty,
        child: AtomPage(
          title: _editing ? 'Change your review' : 'Write a review',
          subtitle: _targetName.isEmpty ? null : _targetName,
          bottom: AtomButton(
            label: _editing ? 'Save changes' : 'Send review',
            icon: Icons.send_rounded,
            expand: true,
            loading: _sending,
            onPressed: _sending ? null : _submit,
          ),
          children: [
            _What(type: _targetType, name: _targetName, order: widget.order),
            const SizedBox(height: AtomSpace.md),

            // A review that was showing stops showing the moment it
            // changes. Said before they save, not after.
            if (_editing && _review!.status == ReviewStatus.published) ...[
              const AtomNotice(
                tone: AtomNoticeTone.amber,
                icon: Icons.schedule_rounded,
                text: 'Your review is showing now. When you change it, it goes back to waiting while Atomshop checks it again.',
              ),
              const SizedBox(height: AtomSpace.md),
            ],

            Text('Your rating', style: AtomText.label),
            const SizedBox(height: 4),
            AtomStarPicker(
              value: _rating,
              error: _ratingTouched,
              onChanged: (value) {
                setState(() {
                  _rating = value;
                  _ratingTouched = true;
                });
                _markDirty();
              },
            ),
            const SizedBox(height: AtomSpace.lg),

            AtomTextField(
              label: 'Your review',
              controller: _comment,
              optional: !rules.commentRequired,
              maxLines: 5,
              textInputAction: TextInputAction.newline,
              textCapitalization: TextCapitalization.sentences,
              hint: 'What was good, what was not?',
              validator: _validateComment,
            ),
            if (maxLength > 0 || rules.commentMin > 0) ...[
              const SizedBox(height: 4),
              _CommentCounter(controller: _comment, min: rules.commentMin, max: maxLength),
            ],
            const SizedBox(height: AtomSpace.xs),
            Text(
              'Please do not put your phone number, CNIC or address here — everyone can read a review.',
              style: AtomText.small.copyWith(color: AtomColors.body),
            ),

            // Proof files exist only when the admin allows them.
            if (rules.allowsFiles) ...[
              const SizedBox(height: AtomSpace.lg),
              _Proof(
                rules: rules,
                picked: _picked,
                already: _review?.files ?? const [],
                editing: _editing,
                onCamera: _camera,
                onGallery: _gallery,
                onFile: _file,
                onRemove: (path) {
                  setState(() => _picked.remove(path));
                  _markDirty();
                },
              ),
            ],

            const SizedBox(height: AtomSpace.lg),
            const _NameNote(),

            // Driven by the setting, never by a belief about the app.
            if (rules.moderated) ...[
              const SizedBox(height: AtomSpace.sm),
              Row(
                children: [
                  const Icon(Icons.shield_outlined, size: 15, color: AtomColors.muted),
                  const SizedBox(width: 6),
                  Expanded(child: Text('Atomshop checks every review before it goes up.', style: AtomText.small)),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// What this review is about, so one form never looks like three.
class _What extends StatelessWidget {
  const _What({required this.type, required this.name, required this.order});

  final ReviewTargetType? type;
  final String name;
  final PendingOrder? order;

  @override
  Widget build(BuildContext context) {
    final line = type?.line ?? '';
    return AtomCard(
      color: AtomColors.surface,
      borderColor: null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (line.isNotEmpty) Text(line, style: AtomText.small),
          Text(name, style: AtomText.subheading),
          if (order != null && order!.title.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(order!.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AtomText.small.copyWith(color: AtomColors.body)),
          ],
        ],
      ),
    );
  }
}

/// Live character count, in the server's numbers.
class _CommentCounter extends StatelessWidget {
  const _CommentCounter({required this.controller, required this.min, required this.max});

  final TextEditingController controller;
  final int min;
  final int max;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final length = value.text.trim().length;
        final tooLong = max > 0 && length > max;
        final tooShort = min > 0 && length > 0 && length < min;
        final left = [
          if (min > 0 && length < min) 'At least $min characters',
        ].join();
        return Row(
          children: [
            Expanded(child: Text(left, style: AtomText.small.copyWith(color: tooShort ? AtomColors.rose : AtomColors.muted))),
            if (max > 0)
              Text(
                '$length / $max',
                style: AtomText.small.copyWith(color: tooLong ? AtomColors.rose : AtomColors.muted, fontWeight: tooLong ? FontWeight.w800 : null),
              ),
          ],
        );
      },
    );
  }
}

/// "Add proof": only ever shown when `rules.files_max > 0`, and offering
/// only the sources that can produce a type the server accepts.
class _Proof extends StatelessWidget {
  const _Proof({
    required this.rules,
    required this.picked,
    required this.already,
    required this.editing,
    required this.onCamera,
    required this.onGallery,
    required this.onFile,
    required this.onRemove,
  });

  final ReviewRules rules;
  final List<String> picked;

  /// Files already on the review being changed.
  final List<ReviewFile> already;
  final bool editing;
  final VoidCallback onCamera;
  final VoidCallback onGallery;
  final VoidCallback onFile;
  final ValueChanged<String> onRemove;

  @override
  Widget build(BuildContext context) {
    final images = rules.imageTypes.isNotEmpty;
    final documents = rules.documentTypes.isNotEmpty;
    final full = picked.length >= rules.filesMax;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Add proof', style: AtomText.label),
        const SizedBox(height: 2),
        Text(
          [
            'Up to ${rules.filesMax} ${rules.filesMax == 1 ? 'file' : 'files'}',
            if (rules.fileHint.isNotEmpty) rules.fileHint,
          ].join(' · '),
          style: AtomText.small,
        ),
        if (editing && already.isNotEmpty) ...[
          const SizedBox(height: AtomSpace.xs),
          Text('Already on this review', style: AtomText.small.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          ReviewProofStrip(files: already, size: 56),
          const SizedBox(height: 4),
          Text('Anything you add now is added to these, not put in their place.', style: AtomText.small),
        ],
        if (picked.isNotEmpty) ...[
          const SizedBox(height: AtomSpace.sm),
          Wrap(
            spacing: AtomSpace.xs,
            runSpacing: AtomSpace.xs,
            children: [for (final path in picked) _Thumb(path: path, onRemove: () => onRemove(path))],
          ),
        ],
        const SizedBox(height: AtomSpace.sm),
        Wrap(
          spacing: AtomSpace.xs,
          runSpacing: AtomSpace.xs,
          children: [
            if (images) ...[
              AtomButton(
                label: 'Take a photo',
                icon: Icons.photo_camera_outlined,
                size: AtomButtonSize.small,
                variant: AtomButtonVariant.secondary,
                onPressed: full ? null : onCamera,
              ),
              AtomButton(
                label: 'From gallery',
                icon: Icons.photo_library_outlined,
                size: AtomButtonSize.small,
                variant: AtomButtonVariant.secondary,
                onPressed: full ? null : onGallery,
              ),
            ],
            if (documents)
              AtomButton(
                label: 'Choose a file',
                icon: Icons.attach_file_rounded,
                size: AtomButtonSize.small,
                variant: AtomButtonVariant.secondary,
                onPressed: full ? null : onFile,
              ),
          ],
        ),
      ],
    );
  }
}

/// A file waiting to be sent, with the button that takes it off again.
class _Thumb extends StatelessWidget {
  const _Thumb({required this.path, required this.onRemove});

  final String path;
  final VoidCallback onRemove;

  static const _imageTypes = ['jpg', 'jpeg', 'png', 'webp', 'gif', 'heic', 'heif', 'bmp'];

  @override
  Widget build(BuildContext context) {
    final name = path.split(Platform.pathSeparator).last.split('/').last;
    final dot = name.lastIndexOf('.');
    final ext = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
    final isImage = _imageTypes.contains(ext);

    return SizedBox.square(
      dimension: 72,
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: ColoredBox(
                color: AtomColors.surface,
                child: isImage
                    ? Image.file(File(path), fit: BoxFit.cover, errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined, color: AtomColors.placeholder))
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.description_outlined, size: 22, color: AtomColors.body),
                          const SizedBox(height: 2),
                          Text(ext.toUpperCase(), style: AtomText.small.copyWith(fontSize: 10)),
                        ],
                      ),
              ),
            ),
          ),
          Positioned(
            top: -6,
            right: -6,
            child: IconButton(
              tooltip: 'Remove',
              onPressed: onRemove,
              iconSize: 16,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 30, height: 30),
              style: IconButton.styleFrom(backgroundColor: AtomColors.ink, foregroundColor: AtomColors.white),
              icon: const Icon(Icons.close_rounded),
            ),
          ),
        ],
      ),
    );
  }
}

/// A reviewer's name is always shortened. There is no full name anywhere.
class _NameNote extends StatelessWidget {
  const _NameNote();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Icon(Icons.person_outline_rounded, size: 15, color: AtomColors.muted),
        const SizedBox(width: 6),
        Expanded(child: Text('Your name is shown short, like "Ahmed K." — never in full.', style: AtomText.small)),
      ],
    );
  }
}

/// What the server said about the review that was just sent. The words come
/// from its `status`: a review is almost never showing the moment it is
/// sent, so the app never says it is.
class _Sent extends StatelessWidget {
  const _Sent({required this.review});

  final MyReview review;

  @override
  Widget build(BuildContext context) {
    final message = switch (review.status) {
      ReviewStatus.published => 'It is on the ${review.targetName} page now.',
      ReviewStatus.hidden => 'You can see it under "What you have written".',
      ReviewStatus.pending => 'Atomshop checks every review before it goes up. We will let you know when yours is showing.',
    };

    return AtomPage(
      title: 'Thank you',
      children: [
        const SizedBox(height: AtomSpace.lg),
        AtomEmptyState(
          icon: Icons.rate_review_outlined,
          title: 'Thank you for your review',
          message: message,
        ),
        const SizedBox(height: AtomSpace.sm),
        Center(child: ReviewStatusChip(review: review)),
        const SizedBox(height: AtomSpace.lg),
        AtomButton(
          label: 'Back to my reviews',
          icon: Icons.arrow_back_rounded,
          expand: true,
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ],
    );
  }
}

class _FormSkeleton extends StatelessWidget {
  const _FormSkeleton();

  @override
  Widget build(BuildContext context) => const AtomPage(
        title: 'Write a review',
        children: [
          AtomSkeleton(height: 72, radius: AtomRadius.card),
          SizedBox(height: AtomSpace.lg),
          AtomSkeleton(width: 180, height: 38),
          SizedBox(height: AtomSpace.lg),
          AtomSkeleton(height: 120, radius: AtomRadius.input),
        ],
      );
}

/// A hidden review is not explained beyond its chip — the server
/// deliberately sends no reason. All the app offers is support.
Future<void> showAtomHiddenReviewHelp(BuildContext context, {required VoidCallback onContact}) async {
  final contact = await showAtomConfirm(
    context,
    title: 'Not shown',
    message: 'This review is not being shown. If you would like to know more, Atomshop support can help.',
    confirmLabel: 'Contact support',
    confirmIcon: Icons.support_agent_rounded,
    cancelLabel: 'Close',
  );
  if (contact) onContact();
}
