import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/auth/auth_guard.dart';
import '../../../core/media/cached_app_image.dart';
import '../../../core/moderation/user_moderation_actions.dart';
import '../../../core/network/api_error_mapper.dart';
import '../../../core/platform/ios_store_policy.dart';
import '../../auth/state/auth_controller.dart';
import '../../social/state/social_controller.dart';
import '../../social/ui/social_call_screen.dart';
import '../../social/ui/social_chat_thread_screen.dart';
import '../data/open_market_api.dart';
import '../data/open_market_catalog.dart';
import '../data/open_market_value_parser.dart';
import 'open_market_image_gallery_screen.dart';

class OpenMarketListingScreen extends ConsumerStatefulWidget {
  const OpenMarketListingScreen({super.key, required this.listingId});
  final int listingId;
  @override
  ConsumerState<OpenMarketListingScreen> createState() =>
      _OpenMarketListingScreenState();
}

class _OpenMarketListingScreenState
    extends ConsumerState<OpenMarketListingScreen> {
  Map<String, dynamic>? _listing;
  String? _error;
  bool _busy = false;
  bool _favorite = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final v = await ref.read(openMarketApiProvider).detail(widget.listingId);
      if (mounted) {
        setState(() {
          _listing = v;
          _favorite = v['isFavorite'] == true;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = mapAnyError(e, fallback: 'تعذر فتح الإعلان.'));
      }
    }
  }

  /// The seller, when the signed-in viewer is someone else.
  int? _sellerIdForModeration(Map<String, dynamic> item) {
    final auth = ref.read(authControllerProvider);
    if (!auth.isAuthed) return null;
    final sellerId = openMarketInt(item['sellerUserId']);
    if (sellerId == null || sellerId <= 0) return null;
    if (sellerId == auth.user?.id) return null;
    return sellerId;
  }

  Future<Map<String, dynamic>?> _contact(String channel) async {
    final signedIn = await requireAuthBeforeAction(
      context,
      featureArabic: 'سجّل الدخول للتواصل مع البائع.',
      featureEnglish: 'Sign in to contact the seller.',
    );
    if (!signedIn || !mounted) return null;
    setState(() => _busy = true);
    try {
      return await ref
          .read(openMarketApiProvider)
          .contact(widget.listingId, channel);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(mapAnyError(e, fallback: 'تعذر بدء التواصل.')),
          ),
        );
      }
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openAppChat({bool call = false}) async {
    final channel = call ? 'call_app' : 'message_app';
    final contact = await _contact(channel);
    if (contact == null || !mounted) return;
    final sellerId = openMarketInt(contact['sellerUserId']);
    if (sellerId == null) return;
    final thread = await ref
        .read(socialControllerProvider.notifier)
        .createThreadWithUser(sellerId);
    if (thread == null || !mounted) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر بدء المحادثة داخل مسلكي.')),
        );
      }
      return;
    }
    if (call) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => SocialCallScreen(
            threadId: thread.id,
            isCaller: true,
            remoteDisplayName:
                '${contact['sellerName'] ?? _listing?['sellerName'] ?? ''}',
          ),
        ),
      );
    } else {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => SocialChatThreadScreen(
            threadId: thread.id,
            peerName:
                '${contact['sellerName'] ?? _listing?['sellerName'] ?? ''}',
            peerPhone: thread.peerPhone,
            peerUserId: sellerId,
            peerImageUrl: thread.peer.imageUrl,
          ),
        ),
      );
    }
  }

  String _digits(String value) => value.replaceAll(RegExp(r'\D'), '');
  Future<void> _external(String channel) async {
    var contact = _listing ?? const <String, dynamic>{};
    final raw = channel.contains('whatsapp')
        ? '${contact['whatsappPhone'] ?? contact['phone'] ?? ''}'
        : '${contact['phone'] ?? ''}';
    if (_digits(raw).isEmpty) {
      final serverContact = await _contact(channel);
      if (serverContact == null) return;
      contact = serverContact;
    }
    final resolvedRaw = channel.contains('whatsapp')
        ? '${contact['whatsappPhone'] ?? contact['phone'] ?? ''}'
        : '${contact['phone'] ?? ''}';
    final digits = _digits(resolvedRaw);
    if (digits.isEmpty) return;
    final international = digits.startsWith('0')
        ? '964${digits.substring(1)}'
        : digits;
    final uri = channel.contains('whatsapp')
        ? Uri.parse(
            'https://wa.me/$international?text=${Uri.encodeComponent('مرحبًا، أسأل عن إعلان ${_listing?['title'] ?? ''} في سوق بسماية المفتوح.')}',
          )
        : Uri(scheme: 'tel', path: resolvedRaw);
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر فتح وسيلة التواصل على هذا الجهاز.')),
      );
    }
    // Guests may use the public phone number; only signed-in inquiries are logged.
    if (identical(contact, _listing) &&
        mounted &&
        ref.read(authControllerProvider).isAuthed) {
      await _contact(channel);
    }
  }

  Future<void> _showContact(bool message) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                message ? 'اختر طريقة المراسلة' : 'اختر طريقة الاتصال',
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              ListTile(
                minTileHeight: 52,
                leading: Icon(
                  message ? Icons.forum_outlined : Icons.call_outlined,
                ),
                title: Text(message ? 'مراسلة داخل مسلكي' : 'اتصال داخل مسلكي'),
                onTap: () {
                  Navigator.pop(sheet);
                  _openAppChat(call: !message);
                },
              ),
              ListTile(
                minTileHeight: 52,
                leading: const Icon(Icons.chat_outlined),
                title: Text(message ? 'مراسلة عبر واتساب' : 'اتصال عبر واتساب'),
                onTap: () {
                  Navigator.pop(sheet);
                  _external(message ? 'message_whatsapp' : 'call_whatsapp');
                },
              ),
              if (!message)
                ListTile(
                  minTileHeight: 52,
                  leading: const Icon(Icons.phone_outlined),
                  title: const Text('اتصال عبر رقم الهاتف'),
                  onTap: () {
                    Navigator.pop(sheet);
                    _external('call_phone');
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_listing == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: _error == null
              ? const CircularProgressIndicator()
              : Text(_error!),
        ),
      );
    }
    final item = _listing!;
    final images = openMarketStringList(item['images']);
    final attributes = item['attributes'] is Map
        ? Map<String, dynamic>.from(item['attributes'] as Map)
        : const <String, dynamic>{};
    return Scaffold(
      appBar: AppBar(
        title: const Text('تفاصيل الإعلان'),
        actions: [
          IconButton(
            tooltip: _favorite ? 'إزالة من المفضلة' : 'إضافة إلى المفضلة',
            onPressed: () async {
              final signedIn = await requireAuthBeforeAction(
                context,
                featureArabic: 'سجّل الدخول لحفظ الإعلان في المفضلة.',
                featureEnglish: 'Sign in to save this listing.',
              );
              if (!signedIn || !mounted) return;
              final next = !_favorite;
              setState(() => _favorite = next);
              try {
                await ref
                    .read(openMarketApiProvider)
                    .favorite(widget.listingId, next);
              } catch (_) {
                if (mounted) setState(() => _favorite = !next);
              }
            },
            icon: Icon(
              _favorite
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
            ),
          ),
          if (_sellerIdForModeration(item) case final sellerId?)
            UserModerationMenuButton(
              userId: sellerId,
              userName: '${item['sellerName'] ?? ''}',
              reportTitle: 'الإبلاغ عن الإعلان',
              contextNote:
                  'بلاغ عن إعلان في السوق المفتوح رقم ${widget.listingId}: ${item['title'] ?? ''}',
              onBlocked: () {
                if (mounted) Navigator.of(context).maybePop();
              },
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 110),
          children: [
            AspectRatio(
              aspectRatio: 1.15,
              child: images.isEmpty
                  ? const ColoredBox(
                      color: Color(0xFFE8ECE8),
                      child: Icon(Icons.image_outlined, size: 72),
                    )
                  : PageView.builder(
                      itemCount: images.length,
                      itemBuilder: (_, i) => GestureDetector(
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => OpenMarketImageGalleryScreen(
                              images: images,
                              initialIndex: i,
                            ),
                          ),
                        ),
                        child: CachedAppImage(
                          imageUrl: images[i],
                          fit: BoxFit.contain,
                          memCacheWidth: 900,
                        ),
                      ),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (item['isPromoted'] == true && !openMarketPromotionHidden)
                    const Chip(
                      avatar: Icon(Icons.workspace_premium_rounded, size: 18),
                      label: Text('إعلان مميّز'),
                    ),
                  Text(
                    '${item['title'] ?? ''}',
                    style: Theme.of(context).textTheme.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${item['priceIqd'] ?? 0} د.ع',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  if (item['negotiable'] == true)
                    const Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: Text('السعر قابل للتفاوض'),
                    ),
                  if ('${item['usageDuration'] ?? ''}'.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        children: [
                          const Icon(Icons.schedule_outlined, size: 19),
                          const SizedBox(width: 6),
                          Text('مدة الاستخدام: ${item['usageDuration']}'),
                        ],
                      ),
                    ),
                  const Divider(height: 32),
                  Row(
                    children: [
                      CircleAvatar(
                        backgroundImage:
                            (item['sellerImageUrl'] ?? '').toString().isEmpty
                            ? null
                            : NetworkImage('${item['sellerImageUrl']}'),
                        child: (item['sellerImageUrl'] ?? '').toString().isEmpty
                            ? const Icon(Icons.person_outline)
                            : null,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${item['sellerName'] ?? 'مستخدم مسلكي'}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text('${item['locationLabel'] ?? 'بسماية'}'),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 32),
                  if (item['brand'] != null || attributes.isNotEmpty) ...[
                    Text(
                      'المواصفات',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 10),
                    if (item['brand'] != null)
                      _SpecificationRow(
                        label: 'الماركة',
                        value:
                            marketBrandNames['${item['brand']}'] ??
                            '${item['brand']}',
                      ),
                    ...attributes.entries.map(
                      (entry) => _SpecificationRow(
                        label: marketFields[entry.key]?.label ?? entry.key,
                        value: '${entry.value}',
                      ),
                    ),
                    const Divider(height: 32),
                  ],
                  Text(
                    'التفاصيل',
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  Text('${item['description'] ?? ''}'),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _busy ? null : () => _showContact(false),
                icon: const Icon(Icons.call_outlined),
                label: const Text('اتصال'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                onPressed: _busy ? null : () => _showContact(true),
                icon: const Icon(Icons.forum_outlined),
                label: const Text('مراسلة'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SpecificationRow extends StatelessWidget {
  const _SpecificationRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
        ),
        const SizedBox(width: 16),
        Flexible(
          child: Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w800),
            textAlign: TextAlign.end,
          ),
        ),
      ],
    ),
  );
}
