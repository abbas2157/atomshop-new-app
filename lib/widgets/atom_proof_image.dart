import 'package:flutter/material.dart';

import '../core/auth/session_manager.dart';
import '../design/atom_text.dart';
import '../design/atom_tokens.dart';

/// A proof file attached to a review.
///
/// These are **not** [AtomNetworkImage]: a review file is a plain
/// authenticated `GET` that streams the file, nothing is on a public bucket,
/// and a waiting or hidden review's files open only for their author. So
/// this widget sends the customer's token and keeps the picture in memory
/// only — never on disk, and never past the session ([forget] clears it on
/// sign-out, so the next person on this phone cannot see them).
///
/// [AtomNetworkImage] stays the only way to show a public picture.
class AtomProofImage extends StatefulWidget {
  const AtomProofImage({super.key, required this.url, this.fit = BoxFit.cover, this.semanticLabel});

  final String url;
  final BoxFit fit;
  final String? semanticLabel;

  /// Every picture shown so far, so they can all be dropped at once.
  static final Set<NetworkImage> _shown = {};

  /// Drops every proof picture from memory. Called when the session ends.
  static void forget() {
    for (final image in _shown) {
      image.evict().ignore();
    }
    _shown.clear();
  }

  @override
  State<AtomProofImage> createState() => _AtomProofImageState();
}

class _AtomProofImageState extends State<AtomProofImage> {
  late Future<NetworkImage?> _image = _load();

  @override
  void didUpdateWidget(AtomProofImage old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) _image = _load();
  }

  Future<NetworkImage?> _load() async {
    final url = widget.url.trim();
    if (url.isEmpty) return null;
    final token = await SessionManager.getToken();
    final image = NetworkImage(url, headers: {
      'Accept': '*/*',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    });
    AtomProofImage._shown.add(image);
    return image;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<NetworkImage?>(
      future: _image,
      builder: (context, snapshot) {
        final image = snapshot.data;
        if (image == null) return const _ProofPlaceholder();
        return Image(
          image: image,
          fit: widget.fit,
          semanticLabel: widget.semanticLabel,
          errorBuilder: (_, _, _) => const _ProofPlaceholder(icon: Icons.broken_image_outlined),
          loadingBuilder: (context, child, progress) => progress == null ? child : const _ProofPlaceholder(),
        );
      },
    );
  }
}

class _ProofPlaceholder extends StatelessWidget {
  const _ProofPlaceholder({this.icon = Icons.image_outlined});

  final IconData icon;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: AtomColors.surface,
        child: Center(child: Icon(icon, size: 22, color: AtomColors.placeholder)),
      );
}

/// A proof file that is not a picture (a PDF): a tile with its type.
class AtomProofDocument extends StatelessWidget {
  const AtomProofDocument({super.key, this.onTap, this.label = 'Document'});

  /// Null when there is nothing to open it with. A review file is not on a
  /// public bucket and is not kept on the phone, so a document is shown,
  /// not opened.
  final VoidCallback? onTap;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      label: '$label attachment',
      child: Material(
        color: AtomColors.surface,
        child: InkWell(
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.description_outlined, size: 22, color: AtomColors.body),
              const SizedBox(height: 2),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: AtomText.small.copyWith(fontSize: 10)),
            ],
          ),
        ),
      ),
    );
  }
}
