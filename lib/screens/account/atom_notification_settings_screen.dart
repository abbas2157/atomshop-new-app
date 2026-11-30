import 'package:app_settings/app_settings.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/atom_account.dart';
import '../../data/atom_http.dart';
import '../../design/atom_text.dart';
import '../../design/atom_tokens.dart';
import '../../responsive/atom_responsive.dart';
import '../../shell/atom_feedback.dart';
import '../../widgets/atom_page.dart';
import '../../widgets/atom_states.dart';
import '../../widgets/atom_surfaces.dart';

/// Notification settings: the customer's own switches, one per kind of
/// notification (GET/POST api/notifications/settings).
///
/// The server owns the list and its words, so a kind added later appears
/// here without an app release. A switch only stops Atomshop sending that
/// kind — whether the phone then shows it is the phone's own permission,
/// which is why the note at the top links to it.
class AtomNotificationSettingsScreen extends ConsumerStatefulWidget {
  const AtomNotificationSettingsScreen({super.key});

  @override
  ConsumerState<AtomNotificationSettingsScreen> createState() => _AtomNotificationSettingsScreenState();
}

class _AtomNotificationSettingsScreenState extends ConsumerState<AtomNotificationSettingsScreen> {
  late final AppLifecycleListener _lifecycle;
  List<NotificationPref>? _prefs;
  Object? _error;

  /// Types with a save in flight: their switch is disabled until it lands.
  final _saving = <String>{};
  AuthorizationStatus? _push;

  @override
  void initState() {
    super.initState();
    // Coming back from the phone's settings may have changed permission.
    _lifecycle = AppLifecycleListener(onResume: _readPush);
    _readPush();
    _load();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _readPush() async {
    try {
      final settings = await FirebaseMessaging.instance.getNotificationSettings();
      if (mounted) setState(() => _push = settings.authorizationStatus);
    } catch (_) {
      // Firebase not ready: the note is hidden rather than guessing.
    }
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final prefs = await ref.read(atomAccountApiProvider).notificationSettings();
      if (mounted) setState(() => _prefs = prefs);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  /// Flips one switch at once: the screen shows the new position immediately
  /// and puts it back if the server refuses, so what is drawn is always what
  /// the last answer said.
  Future<void> _toggle(NotificationPref pref, bool on) async {
    final before = _prefs!;
    setState(() {
      _prefs = [for (final p in before) p.type == pref.type ? p.toggled(on) : p];
      _saving.add(pref.type);
    });
    try {
      // Only this switch is sent, so a kind this build doesn't know about
      // is never turned off by being left out.
      final fresh = await ref.read(atomAccountApiProvider).saveNotificationSettings({pref.type: on});
      if (!mounted) return;
      setState(() => _prefs = fresh);
    } catch (e) {
      if (!mounted) return;
      setState(() => _prefs = before);
      atomToast(atomMessage(e));
    } finally {
      if (mounted) setState(() => _saving.remove(pref.type));
    }
  }

  /// A line of plain words under each switch. The server sends the label;
  /// this only adds what the kind actually is. An unknown kind shows none.
  static String _about(String type) => switch (type) {
        'order_status' => 'When your order is approved, on its way or delivered.',
        'instalment_paid' => 'A receipt each time a payment of yours is recorded.',
        'deal_closed' => 'When an order is settled early and closed.',
        'account_verified' => 'When your account is verified.',
        'review_published' => 'When a review you wrote is published.',
        'broadcast' => 'Offers, new arrivals and news from Atomshop.',
        _ => '',
      };

  static IconData _icon(String type) => switch (type) {
        'order_status' => Icons.inventory_2_outlined,
        'instalment_paid' => Icons.receipt_long_outlined,
        'deal_closed' => Icons.handshake_outlined,
        'account_verified' => Icons.verified_user_outlined,
        'review_published' => Icons.star_outline_rounded,
        'broadcast' => Icons.campaign_outlined,
        _ => Icons.notifications_none_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final prefs = _prefs;
    final pushOff = _push == AuthorizationStatus.denied;

    return AtomPage(
      title: 'Notification settings',
      subtitle: 'Choose what Atomshop sends you.',
      onRefresh: _load,
      children: [
        if (pushOff)
          Padding(
            padding: const EdgeInsets.only(bottom: AtomSpace.sm),
            child: AtomCard(
              child: Row(
                children: [
                  const Icon(Icons.notifications_off_outlined, size: 20, color: AtomColors.amberInk),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Your phone is set to show none of these. Turn notifications on for Atomshop to see them.',
                      style: AtomText.body,
                    ),
                  ),
                  TextButton(
                    onPressed: () => AppSettings.openAppSettings(type: AppSettingsType.notification),
                    child: const Text('Open'),
                  ),
                ],
              ),
            ),
          ),
        if (prefs == null && _error != null)
          Padding(
            padding: const EdgeInsets.only(top: AtomSpace.xl),
            child: Center(child: AtomErrorState(error: _error, onRetry: _load)),
          )
        else if (prefs == null)
          Column(
            children: [
              for (var i = 0; i < 5; i++)
                const Padding(padding: EdgeInsets.only(bottom: AtomSpace.sm), child: AtomSkeleton(height: 68, radius: AtomRadius.card)),
            ],
          )
        else if (prefs.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: AtomSpace.xl),
            child: AtomEmptyState(
              icon: Icons.notifications_none_rounded,
              title: 'Nothing to choose yet',
              message: 'There are no notification settings on your account right now.',
            ),
          )
        else ...[
          AtomCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < prefs.length; i++) ...[
                  if (i > 0) const Divider(height: 1, indent: 62, color: AtomColors.line),
                  _PrefRow(
                    pref: prefs[i],
                    icon: _icon(prefs[i].type),
                    about: _about(prefs[i].type),
                    busy: _saving.contains(prefs[i].type),
                    onChanged: (on) => _toggle(prefs[i], on),
                  ),
                ],
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.only(top: AtomSpace.sm),
            child: Text(
              'Due dates and anything about your money are always sent, whatever you choose here.',
              style: AtomText.small,
            ),
          ),
        ],
        SizedBox(height: context.atomGutter),
      ],
    );
  }
}

class _PrefRow extends StatelessWidget {
  const _PrefRow({required this.pref, required this.icon, required this.about, required this.busy, required this.onChanged});

  final NotificationPref pref;
  final IconData icon;
  final String about;
  final bool busy;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      toggled: pref.enabled,
      label: [pref.label, if (about.isNotEmpty) about].join('. '),
      excludeSemantics: true,
      child: InkWell(
        onTap: busy ? null : () => onChanged(!pref.enabled),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(color: AtomColors.surface, borderRadius: BorderRadius.circular(11)),
                  child: Icon(icon, size: 18, color: AtomColors.primary),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(pref.label, style: AtomText.label.copyWith(fontSize: 15)),
                      if (about.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(about, style: AtomText.small),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Switch(
                  value: pref.enabled,
                  onChanged: busy ? null : onChanged,
                  activeThumbColor: Colors.white,
                  activeTrackColor: AtomColors.primary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
