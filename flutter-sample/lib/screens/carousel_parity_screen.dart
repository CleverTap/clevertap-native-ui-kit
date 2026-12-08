import 'package:flutter/material.dart';
import 'package:clevertap_native_display/clevertap_native_display.dart';

import '../widgets/json_loader.dart';
import '../widgets/error_widget.dart';
import 'json_viewer_screen.dart';

/// Renders the dashboard-style `free_flow` carousel using the byte-identical
/// cross-platform `carousel_parity.json` config (SDK-6462, W8).
///
/// This config is shared verbatim with the Android, iOS and RN samples so the
/// rendered gallery can be screenshot-diffed across frameworks. The rendered
/// gallery carries `Key('parity-carousel-demo')` for automated capture.
class CarouselParityScreen extends StatefulWidget {
  const CarouselParityScreen({super.key});

  static const String assetPath = 'assets/configs/carousel_parity.json';

  @override
  State<CarouselParityScreen> createState() => _CarouselParityScreenState();
}

class _CarouselParityScreenState extends State<CarouselParityScreen> {
  NativeDisplayConfig? _config;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final config = await JsonLoader.loadFromAsset(CarouselParityScreen.assetPath);
    if (!mounted) return;
    setState(() {
      _config = config;
      _error = config == null
          ? 'Failed to load ${CarouselParityScreen.assetPath}'
          : null;
      _loading = false;
    });
  }

  void _showJsonViewer() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            const JsonViewerScreen(assetPath: CarouselParityScreen.assetPath),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Free-flow Carousel Parity'),
        actions: [
          IconButton(
            icon: const Icon(Icons.code),
            tooltip: 'View JSON',
            onPressed: _loading ? null : _showJsonViewer,
          ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: ErrorDisplay(message: _error!),
        ),
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: NativeDisplayView(
        key: const Key('parity-carousel-demo'),
        config: _config!,
      ),
    );
  }
}
