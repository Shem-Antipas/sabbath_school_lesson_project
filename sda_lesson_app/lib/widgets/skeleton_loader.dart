import 'package:flutter/material.dart';

enum SkeletonLayout { list, cards, reader }

class AppSkeletonLoader extends StatefulWidget {
  final SkeletonLayout layout;
  final int itemCount;
  final EdgeInsets padding;

  const AppSkeletonLoader({
    super.key,
    this.layout = SkeletonLayout.list,
    this.itemCount = 6,
    this.padding = const EdgeInsets.all(16),
  });

  @override
  State<AppSkeletonLoader> createState() => _AppSkeletonLoaderState();
}

class _AppSkeletonLoaderState extends State<AppSkeletonLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final base = isDark ? const Color(0xFF2A2A2A) : const Color(0xFFE6E6E6);
    final pulse = isDark ? const Color(0xFF3A3A3A) : const Color(0xFFF2F2F2);

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final color = Color.lerp(base, pulse, _controller.value) ?? base;
        switch (widget.layout) {
          case SkeletonLayout.cards:
            return GridView.builder(
              padding: widget.padding,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 14,
                crossAxisSpacing: 14,
                childAspectRatio: 0.65,
              ),
              itemCount: widget.itemCount,
              itemBuilder: (_, __) => _cardTile(color),
            );
          case SkeletonLayout.reader:
            return SingleChildScrollView(
              padding: widget.padding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _block(color, height: 220, radius: 16),
                  const SizedBox(height: 24),
                  _block(color, width: 160, height: 14, radius: 8),
                  const SizedBox(height: 16),
                  for (int i = 0; i < widget.itemCount; i++) ...[
                    _block(
                      color,
                      width: i % 4 == 0 ? 220 : double.infinity,
                      height: 12,
                      radius: 8,
                    ),
                    const SizedBox(height: 12),
                  ],
                ],
              ),
            );
          case SkeletonLayout.list:
            return ListView.separated(
              padding: widget.padding,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: widget.itemCount,
              separatorBuilder: (_, __) => const SizedBox(height: 16),
              itemBuilder: (_, __) => _listTile(color),
            );
        }
      },
    );
  }

  Widget _listTile(Color color) {
    return Row(
      children: [
        _block(color, width: 52, height: 52, radius: 26),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _block(color, width: double.infinity, height: 14, radius: 8),
              const SizedBox(height: 8),
              _block(color, width: 180, height: 12, radius: 8),
            ],
          ),
        ),
      ],
    );
  }

  Widget _cardTile(Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: _block(color, radius: 14)),
        const SizedBox(height: 10),
        _block(color, height: 14, radius: 8),
        const SizedBox(height: 6),
        _block(color, width: 120, height: 12, radius: 8),
      ],
    );
  }

  Widget _block(
    Color color, {
    double? width,
    double? height,
    double radius = 10,
  }) {
    return Container(
      width: width,
      height: height ?? 16,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}
