import 'package:flutter/material.dart';

import '../../../core/media/cached_app_image.dart';

class OpenMarketImageGalleryScreen extends StatefulWidget {
  const OpenMarketImageGalleryScreen({
    super.key,
    required this.images,
    this.initialIndex = 0,
  });

  final List<String> images;
  final int initialIndex;

  @override
  State<OpenMarketImageGalleryScreen> createState() =>
      _OpenMarketImageGalleryScreenState();
}

class _OpenMarketImageGalleryScreenState
    extends State<OpenMarketImageGalleryScreen> {
  late final PageController _controller;
  late int _index;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex;
    _controller = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      title: Text('${_index + 1} / ${widget.images.length}'),
    ),
    body: PageView.builder(
      controller: _controller,
      itemCount: widget.images.length,
      onPageChanged: (value) => setState(() => _index = value),
      itemBuilder: (_, index) => InteractiveViewer(
        minScale: 1,
        maxScale: 5,
        child: Center(
          child: CachedAppImage(
            imageUrl: widget.images[index],
            fit: BoxFit.contain,
          ),
        ),
      ),
    ),
  );
}
