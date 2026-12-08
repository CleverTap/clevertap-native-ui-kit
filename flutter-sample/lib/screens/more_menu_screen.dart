import 'package:flutter/material.dart';

import 'banner_showcase_screen.dart';
import 'arrangement_demo_screen.dart';
import 'animation_demo_screen.dart';
import 'home_screen_demo.dart';
import 'bridge_integration_screen.dart';
import 'other_demos_screen.dart';
import 'carousel_parity_screen.dart';

class MoreMenuScreen extends StatelessWidget {
  const MoreMenuScreen({super.key});

  static const _items = [
    (Icons.link, 'Bridge Integration', 'Core SDK bridge demo with mock data'),
    (Icons.image_outlined, 'Banner Showcase', 'Browse all 10 pre-defined banners'),
    (Icons.align_horizontal_left, 'Arrangements', 'Explore all 7 arrangement strategies'),
    (Icons.auto_awesome, 'Animations', 'Container and element animations'),
    (Icons.house_outlined, 'Home Screen', 'Example home screen layout'),
    (Icons.grid_view, 'Other Demos', 'Gallery, E-commerce, Social, Dashboard'),
    (Icons.view_carousel, 'Free-flow Carousel Parity', 'Dashboard-style free_flow carousel (cross-platform)'),
  ];

  Widget _destinationFor(String title) {
    return switch (title) {
      'Bridge Integration' => const BridgeIntegrationScreen(),
      'Banner Showcase' => const _FullScreenShell(title: 'Banner Showcase', child: BannerShowcaseScreen()),
      'Arrangements' => const ArrangementDemoScreen(),
      'Animations' => const AnimationDemoScreen(),
      'Home Screen' => const _FullScreenShell(title: 'Home Screen', child: _HomeScreenShell()),
      'Other Demos' => const _FullScreenShell(title: 'Other Demos', child: OtherDemosScreen()),
      'Free-flow Carousel Parity' => const CarouselParityScreen(),
      _ => const SizedBox.shrink(),
    };
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFFF5F5F5),
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: _items.length + 1, // +1 for section header
        separatorBuilder: (_, __) => const Divider(height: 1, color: Color(0xFFF0F0F0)),
        itemBuilder: (ctx, i) {
          if (i == 0) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text(
                'Developer Tools',
                style: Theme.of(context)
                    .textTheme
                    .titleSmall
                    ?.copyWith(color: const Color(0xFF666666)),
              ),
            );
          }
          final (icon, title, description) = _items[i - 1];
          return ListTile(
            tileColor: Colors.white,
            leading: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, color: Theme.of(context).colorScheme.primary),
            ),
            title: Text(title, style: const TextStyle(fontWeight: FontWeight.w500)),
            subtitle: Text(description,
                style: const TextStyle(fontSize: 12, color: Color(0xFF888888))),
            trailing: const Icon(Icons.chevron_right, color: Color(0xFFAAAAAA)),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => _destinationFor(title)),
              );
            },
          );
        },
      ),
    );
  }
}

/// Wraps a widget without its own Scaffold in a Scaffold with an AppBar.
class _FullScreenShell extends StatelessWidget {
  final String title;
  final Widget child;

  const _FullScreenShell({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: child,
    );
  }
}

class _HomeScreenShell extends StatelessWidget {
  const _HomeScreenShell();

  @override
  Widget build(BuildContext context) => const HomeScreenDemo();
}
