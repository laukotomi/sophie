import 'dart:math' as math;
import 'package:flutter/material.dart';

class MarkdownPager extends StatefulWidget {
  final List<String> pages;
  final double minContentHeight;
  final Widget Function(String pageText) pageBuilder;

  const MarkdownPager({
    super.key,
    required this.pages,
    required this.pageBuilder,
    this.minContentHeight = 60,
  });

  @override
  State<MarkdownPager> createState() => _MarkdownPagerState();
}

class _MarkdownPagerState extends State<MarkdownPager> {
  final _pageController = PageController();
  final _dotsScrollController = ScrollController();
  final _dotsViewportKey = GlobalKey();
  final Map<int, double> _pageHeights = {};
  final Map<int, GlobalKey> _dotKeys = {};

  int _currentPageIndex = 0;
  late double _currentPageHeight;

  @override
  void initState() {
    super.initState();
    _currentPageHeight = widget.minContentHeight;
  }

  @override
  void dispose() {
    _pageController.dispose();
    _dotsScrollController.dispose();
    super.dispose();
  }

  void _scrollActiveDotIntoView(int index) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_dotsScrollController.hasClients) return;

      final dotBox =
          _dotKeys[index]?.currentContext?.findRenderObject() as RenderBox?;
      final viewportBox =
          _dotsViewportKey.currentContext?.findRenderObject() as RenderBox?;
      if (dotBox == null || viewportBox == null) return;

      final currentOffset = _dotsScrollController.offset;
      final viewportWidth = viewportBox.size.width;
      final dotLeft = dotBox
          .localToGlobal(Offset.zero, ancestor: viewportBox)
          .dx;
      final dotCenter = dotLeft + dotBox.size.width / 2;

      final targetOffset = (currentOffset + dotCenter - viewportWidth / 2)
          .clamp(
            _dotsScrollController.position.minScrollExtent,
            _dotsScrollController.position.maxScrollExtent,
          )
          .toDouble();

      _dotsScrollController.animateTo(
        targetOffset,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  void _updateMeasuredPageHeight(int index, Size size) {
    final current = _pageHeights[index];
    final next = size.height;
    if (current != null && (current - next).abs() < 0.5) return;

    _pageHeights[index] = next;
    if (index == _currentPageIndex) {
      final targetHeight = math.max(widget.minContentHeight, next);
      if ((_currentPageHeight - targetHeight).abs() >= 0.5 && mounted) {
        setState(() => _currentPageHeight = targetHeight);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Pre-measure page heights outside of PageView constraints so the
          // first visible page gets its correct height immediately.
          Offstage(
            offstage: true,
            child: SizedBox(
              width: constraints.maxWidth,
              child: Column(
                children: List.generate(widget.pages.length, (index) {
                  return _MeasuredSize(
                    onSize: (size) => _updateMeasuredPageHeight(index, size),
                    child: widget.pageBuilder(widget.pages[index]),
                  );
                }),
              ),
            ),
          ),
          AnimatedSize(
            alignment: Alignment.topCenter,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            child: SizedBox(
              height: _currentPageHeight,
              child: PageView.builder(
                controller: _pageController,
                itemCount: widget.pages.length,
                onPageChanged: (index) {
                  final measured = _pageHeights[index];
                  final nextHeight = measured == null
                      ? _currentPageHeight
                      : math.max(widget.minContentHeight, measured);

                  if ((_currentPageHeight - nextHeight).abs() >= 0.5 ||
                      _currentPageIndex != index) {
                    setState(() {
                      _currentPageIndex = index;
                      _currentPageHeight = nextHeight;
                    });
                    _scrollActiveDotIntoView(index);
                  }
                },
                itemBuilder: (context, index) {
                  return OverflowBox(
                    alignment: Alignment.topCenter,
                    maxHeight: double.infinity,
                    child: widget.pageBuilder(widget.pages[index]),
                  );
                },
              ),
            ),
          ),
          if (widget.pages.length > 1) ...[
            const SizedBox(height: 12),
            SizedBox(
              key: _dotsViewportKey,
              height: 24,
              child: SingleChildScrollView(
                controller: _dotsScrollController,
                scrollDirection: Axis.horizontal,
                child: Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: List.generate(widget.pages.length, (index) {
                      final isActive = index == _currentPageIndex;
                      return InkWell(
                        key: _dotKeys.putIfAbsent(index, GlobalKey.new),
                        customBorder: const CircleBorder(),
                        onTap: () {
                          _pageController.animateToPage(
                            index,
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOut,
                          );
                        },
                        child: SizedBox(
                          // Enlarges the tappable area well beyond the dot itself.
                          width: 24,
                          height: 24,
                          child: Center(
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              width: isActive ? 18 : 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: isActive
                                    ? Theme.of(context).colorScheme.primary
                                    : Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant
                                          .withAlpha(110),
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _MeasuredSize extends StatefulWidget {
  final Widget child;
  final ValueChanged<Size> onSize;

  const _MeasuredSize({required this.child, required this.onSize});

  @override
  State<_MeasuredSize> createState() => _MeasuredSizeState();
}

class _MeasuredSizeState extends State<_MeasuredSize> {
  Size? _oldSize;
  final _contentKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final size = _contentKey.currentContext?.size;
      if (size == null || _oldSize == size) return;
      _oldSize = size;
      widget.onSize(size);
    });

    return SizedBox(key: _contentKey, child: widget.child);
  }
}
