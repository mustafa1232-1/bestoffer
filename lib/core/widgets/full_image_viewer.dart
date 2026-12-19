import 'package:flutter/material.dart';

import '../i18n/locale_text.dart';
import '../media/cached_app_image.dart';
import '../media/media_url.dart';

/// Opens [urls] full screen at the resolution they were uploaded with.
///
/// Thumbnails across the app are decoded and cached at a reduced size; this
/// viewer asks for the untouched file, so zooming in shows real detail.
Future<void> openFullImages(
  BuildContext context,
  List<String?> urls, {
  int initialIndex = 0,
  String? title,
}) {
  final images = <ImageProvider<Object>>[];
  var start = 0;
  for (var i = 0; i < urls.length; i += 1) {
    if (resolveMediaUrl(urls[i]) == null) continue;
    final provider = appCachedImageProvider(urls[i]);
    if (provider == null) continue;
    if (i == initialIndex) start = images.length;
    images.add(provider);
  }
  return openFullImageProviders(
    context,
    images,
    initialIndex: start,
    title: title,
  );
}

Future<void> openFullImageProviders(
  BuildContext context,
  List<ImageProvider<Object>> images, {
  int initialIndex = 0,
  String? title,
}) async {
  if (images.isEmpty) return;
  await Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => FullImageViewerScreen(
        images: images,
        initialIndex: initialIndex,
        title: title,
      ),
    ),
  );
}

/// Makes a product thumbnail open full screen. Without a usable [imageUrl] the
/// child is returned untouched, so a placeholder never looks tappable.
class FullImageTap extends StatelessWidget {
  const FullImageTap({
    super.key,
    required this.imageUrl,
    required this.child,
    this.title,
  });

  final String? imageUrl;
  final String? title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final url = imageUrl?.trim() ?? '';
    if (url.isEmpty) return child;
    return Semantics(
      button: true,
      label: context.lt(ar: 'فتح الصورة كاملة', en: 'Open full image'),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => openFullImages(context, [url], title: title),
        child: child,
      ),
    );
  }
}

class FullImageViewerScreen extends StatefulWidget {
  const FullImageViewerScreen({
    super.key,
    required this.images,
    this.initialIndex = 0,
    this.title,
  });

  final List<ImageProvider<Object>> images;
  final int initialIndex;
  final String? title;

  @override
  State<FullImageViewerScreen> createState() => _FullImageViewerScreenState();
}

class _FullImageViewerScreenState extends State<FullImageViewerScreen> {
  late int _index = widget.initialIndex.clamp(0, widget.images.length - 1);
  late final PageController _pages = PageController(initialPage: _index);
  bool _zoomed = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.images.length;
    final title = [
      if ((widget.title ?? '').trim().isNotEmpty) widget.title!.trim(),
      if (count > 1) '${_index + 1} / $count',
    ].join('  •  ');
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        elevation: 0,
        leading: IconButton(
          tooltip: context.lt(ar: 'إغلاق', en: 'Close'),
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.close_rounded),
        ),
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white, fontSize: 16),
        ),
      ),
      body: SafeArea(
        top: false,
        child: PageView.builder(
          controller: _pages,
          // A zoomed image pans instead of flipping to the next one.
          physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
          itemCount: count,
          onPageChanged: (value) => setState(() {
            _index = value;
            _zoomed = false;
          }),
          itemBuilder: (_, index) => _ZoomableImage(
            image: widget.images[index],
            onZoomChanged: (value) {
              if (value != _zoomed) setState(() => _zoomed = value);
            },
          ),
        ),
      ),
    );
  }
}

class _ZoomableImage extends StatefulWidget {
  const _ZoomableImage({required this.image, required this.onZoomChanged});

  final ImageProvider<Object> image;
  final ValueChanged<bool> onZoomChanged;

  @override
  State<_ZoomableImage> createState() => _ZoomableImageState();
}

class _ZoomableImageState extends State<_ZoomableImage> {
  final _transform = TransformationController();
  Offset _doubleTapAt = Offset.zero;
  int _attempt = 0;

  bool get _isZoomed => _transform.value.getMaxScaleOnAxis() > 1.01;

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _toggleZoom() {
    const scale = 3.0;
    _transform.value = _isZoomed
        ? Matrix4.identity()
        : (Matrix4.identity()
            ..setEntry(0, 0, scale)
            ..setEntry(1, 1, scale)
            ..setEntry(0, 3, -_doubleTapAt.dx * (scale - 1))
            ..setEntry(1, 3, -_doubleTapAt.dy * (scale - 1)));
    widget.onZoomChanged(_isZoomed);
  }

  Future<void> _retry() async {
    await widget.image.evict();
    if (mounted) setState(() => _attempt += 1);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onDoubleTapDown: (details) => _doubleTapAt = details.localPosition,
      onDoubleTap: _toggleZoom,
      child: InteractiveViewer(
        transformationController: _transform,
        minScale: 1,
        maxScale: 6,
        onInteractionEnd: (_) => widget.onZoomChanged(_isZoomed),
        child: SizedBox.expand(
          child: Image(
            key: ValueKey(_attempt),
            image: widget.image,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.high,
            loadingBuilder: (_, child, progress) => progress == null
                ? child
                : const Center(
                    child: CircularProgressIndicator(color: Colors.white),
                  ),
            errorBuilder: (context, _, _) => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.broken_image_outlined,
                    color: Colors.white70,
                    size: 48,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    context.lt(
                      ar: 'تعذر تحميل الصورة',
                      en: 'Could not load the image',
                    ),
                    style: const TextStyle(color: Colors.white),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _retry,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white54),
                    ),
                    icon: const Icon(Icons.refresh_rounded),
                    label: Text(context.lt(ar: 'إعادة المحاولة', en: 'Retry')),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
