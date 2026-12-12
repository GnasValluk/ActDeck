import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../i18n/i18n.dart';
import '../media/video_thumbnails.dart';
import '../state/engine_controller.dart';
import '../state/output_window_manager.dart';
import '../theme.dart';
import 'common.dart';
import 'cue_list_panel.dart';
import 'deck_panel.dart';
import 'inspector_panel.dart';
import 'library_panel.dart';
import 'preflight.dart';
import 'preview_panel.dart';
import 'remote_panel.dart';
import 'top_bar.dart';
import 'transport_bar.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, this.openOutput = false});

  final bool openOutput;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final EngineController _controller;
  late final OutputWindowManager _output;
  late final VideoThumbnailStore _thumbnails;
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    _controller = EngineController();
    _output = OutputWindowManager();
    _thumbnails = VideoThumbnailStore();
    _controller.addListener(_syncOutput);
    _boot();
  }

  Future<void> _boot() async {
    await _controller.initialize();
    if (!mounted || !widget.openOutput) return;
    await _output.selectDisplay(
      _controller.outputDisplay,
      _controller.outputDisplayId,
    );
    await _output.open(
      display: _controller.outputDisplay,
      displayId: _controller.outputDisplayId,
    );
    _syncOutput();
  }

  @override
  void dispose() {
    _controller.removeListener(_syncOutput);
    _thumbnails.dispose();
    _output.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _syncOutput() {
    final stage = _controller.stageCue;
    _output.syncCue(stage);
    if (stage != null) _controller.ensureWaveform(stage.id);
  }

  Future<void> _toggleOutput() async {
    final wasOpen = _output.isOpen;
    await _output.toggle();
    _syncOutput();
    if (!mounted) return;
    final error = _output.error;
    if (!wasOpen && error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error),
          backgroundColor: ActDeckTheme.errorSurface,
        ),
      );
    }
  }

  /// Persist the chosen display in the show and move an open output window.
  Future<void> _selectDisplay(int index, String? id) async {
    await _controller.setOutputDisplay(index, displayId: id);
    await _output.selectDisplay(index, id);
    _syncOutput();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // Keeps a 1x1 video texture painted so libmpv decodes the frames used
        // for preview thumbnails. The opaque Scaffold covers it.
        Positioned(
          left: 0,
          bottom: 0,
          width: 1,
          height: 1,
          child: VideoThumbnailHost(store: _thumbnails),
        ),
        AnimatedBuilder(
          animation: Listenable.merge([_controller, _output, _thumbnails]),
          builder: (context, _) {
            final snapshot = _controller.snapshot;
            return Scaffold(
              body: Focus(
                autofocus: true,
                child: CallbackShortcuts(
                  bindings: _shortcuts(),
                  child: Column(
                    children: [
                      TopBar(
                        controller: _controller,
                        output: _output,
                        onToggleOutput: _toggleOutput,
                        onSelectDisplay: _selectDisplay,
                      ),
                      AnimatedSize(
                        duration: ActDeckTheme.medium,
                        curve: ActDeckTheme.curve,
                        child: _controller.error == null
                            ? const SizedBox(width: double.infinity)
                            : _ErrorBanner(
                                message: _controller.error!,
                                onClose: _controller.clearError,
                              ),
                      ),
                      Expanded(
                        child: snapshot == null
                            ? const _BootScreen()
                            : Entrance(
                                child: LayoutBuilder(
                                  builder: (context, constraints) {
                                    final showLibrary =
                                        !_controller.showMode &&
                                        constraints.maxWidth >= 1120;
                                    final showRight =
                                        constraints.maxWidth >= 900;
                                    final showInspector =
                                        showRight && !_controller.showMode;
                                    return Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        if (showLibrary)
                                          SizedBox(
                                            width: 250,
                                            child: LibraryPanel(
                                              controller: _controller,
                                            ),
                                          ),
                                        Expanded(child: _center()),
                                        if (showRight)
                                          SizedBox(
                                            width: 332,
                                            child: Column(
                                              children: [
                                                SizedBox(
                                                  height: 218,
                                                  child: PreviewPanel(
                                                    controller: _controller,
                                                    thumbnails: _thumbnails,
                                                  ),
                                                ),
                                                if (showInspector)
                                                  Expanded(
                                                    child: InspectorPanel(
                                                      controller: _controller,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                      ],
                                    );
                                  },
                                ),
                              ),
                      ),
                      TransportBar(controller: _controller),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _center() {
    final snapshot = _controller.snapshot;
    final cueCount = snapshot?.totalCues ?? 0;
    return Container(
      decoration: const BoxDecoration(
        color: ActDeckTheme.background,
        border: Border(
          left: BorderSide(color: ActDeckTheme.border),
          right: BorderSide(color: ActDeckTheme.border),
        ),
      ),
      child: Stack(
        children: [
          const Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: _DotGridPainter()),
            ),
          ),
          Column(
            children: [
              Container(
                height: 52,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: const BoxDecoration(
                  color: ActDeckTheme.panel,
                  border: Border(
                    bottom: BorderSide(color: ActDeckTheme.border),
                  ),
                ),
                child: Row(
                  children: [
                    _TabButton(
                      label: 'CUE LIST',
                      icon: Icons.format_list_numbered_rounded,
                      selected: _tab == 0,
                      onTap: () => setState(() => _tab = 0),
                    ),
                    const SizedBox(width: 4),
                    _TabButton(
                      label: 'DECK',
                      icon: Icons.grid_view_rounded,
                      selected: _tab == 1,
                      onTap: () => setState(() => _tab = 1),
                    ),
                    const Spacer(),
                    PressScale(
                      onTap: () => showPreflightDialog(context, _controller),
                      scale: 0.94,
                      child: Tooltip(
                        message: tr(
                          'Kiểm tra trước show (F9)',
                          'Preflight check (F9)',
                        ),
                        child: Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: ActDeckTheme.surface,
                            borderRadius: BorderRadius.circular(
                              ActDeckTheme.radiusSm,
                            ),
                            border: Border.all(color: ActDeckTheme.border),
                          ),
                          child: const Icon(
                            Icons.fact_check_outlined,
                            size: 16,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      tr(
                        '{cues} cue · {acts} act',
                        '{cues} cues · {acts} acts',
                         {
                          'cues': cueCount,
                          'acts': snapshot?.acts.length ?? 0,
                        },
                      ),
                      style: const TextStyle(
                        color: ActDeckTheme.faint,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: ActDeckTheme.medium,
                  switchInCurve: ActDeckTheme.curve,
                  switchOutCurve: Curves.easeIn,
                  transitionBuilder: (child, animation) {
                    final slide = Tween<Offset>(
                      begin: const Offset(0.015, 0),
                      end: Offset.zero,
                    ).animate(animation);
                    return FadeTransition(
                      opacity: animation,
                      child: SlideTransition(position: slide, child: child),
                    );
                  },
                  child: _tab == 0
                      ? CueListPanel(
                          key: const ValueKey('cues'),
                          controller: _controller,
                        )
                      : DeckPanel(
                          key: const ValueKey('deck'),
                          controller: _controller,
                        ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Map<ShortcutActivator, VoidCallback> _shortcuts() {
    final bindings = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.space): _controller.go,
      const SingleActivator(LogicalKeyboardKey.arrowRight): _controller.next,
      const SingleActivator(LogicalKeyboardKey.arrowLeft): _controller.previous,
      const SingleActivator(LogicalKeyboardKey.escape): _controller.panic,
      const SingleActivator(LogicalKeyboardKey.f9): () =>
          showPreflightDialog(context, _controller),
      const SingleActivator(LogicalKeyboardKey.keyS, control: true):
          _controller.save,
      const SingleActivator(
        LogicalKeyboardKey.keyO,
        control: true,
        shift: true,
      ): _toggleOutput,
      const SingleActivator(
        LogicalKeyboardKey.keyR,
        control: true,
        shift: true,
      ): () =>
          showRemoteDialog(context, _controller),
    };
    for (final act in _controller.snapshot?.acts ?? const []) {
      for (final cue in act.cues) {
        final key = _keyForLabel(cue.hotkey);
        if (key != null) {
          bindings[SingleActivator(key)] = () => _controller.triggerCue(cue.id);
        }
      }
    }
    for (final page in _controller.snapshot?.deckPages ?? const []) {
      for (final pad in page.pads) {
        final key = _keyForLabel(pad.key);
        final cueId = pad.cueId;
        if (key != null && cueId != null) {
          bindings[SingleActivator(key)] = () => _controller.triggerCue(cueId);
        }
      }
    }
    return bindings;
  }

  LogicalKeyboardKey? _keyForLabel(String? label) {
    switch (label?.toUpperCase()) {
      case 'F1':
        return LogicalKeyboardKey.f1;
      case 'F2':
        return LogicalKeyboardKey.f2;
      case 'F3':
        return LogicalKeyboardKey.f3;
      case 'F4':
        return LogicalKeyboardKey.f4;
      case 'F5':
        return LogicalKeyboardKey.f5;
      case 'F6':
        return LogicalKeyboardKey.f6;
      case 'F7':
        return LogicalKeyboardKey.f7;
      case 'F8':
        return LogicalKeyboardKey.f8;
      default:
        return null;
    }
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressScale(
      onTap: onTap,
      scale: 0.97,
      child: AnimatedContainer(
        duration: ActDeckTheme.medium,
        curve: ActDeckTheme.curve,
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? ActDeckTheme.accentSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(ActDeckTheme.radiusSm),
          border: Border.all(
            color: selected
                ? ActDeckTheme.accent.withValues(alpha: 0.35)
                : Colors.transparent,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 14,
              color: selected ? ActDeckTheme.accentBright : ActDeckTheme.faint,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: selected
                    ? ActDeckTheme.accentBright
                    : ActDeckTheme.muted,
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.9,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.onClose});

  final String message;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: ActDeckTheme.errorSurface,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          const Icon(
            Icons.error_outline_rounded,
            color: ActDeckTheme.red,
            size: 16,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(color: Color(0xFFFFC9C9), fontSize: 11.5),
            ),
          ),
          PressScale(
            onTap: onClose,
            scale: 0.9,
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Icon(
                Icons.close_rounded,
                size: 15,
                color: Color(0xFFFFC9C9),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BootScreen extends StatelessWidget {
  const _BootScreen();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 600),
        curve: ActDeckTheme.curve,
        builder: (context, value, child) => Opacity(
          opacity: value,
          child: Transform.scale(scale: 0.94 + value * 0.06, child: child),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: ActDeckTheme.background,
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: ActDeckTheme.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: Image.asset(
                'assets/branding/actdeck-icon.png',
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(height: 20),
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
            const SizedBox(height: 16),
            Text(
              tr('Đang khởi động ActDeck…', 'Starting ActDeck…'),
              style: const TextStyle(color: ActDeckTheme.muted, fontSize: 11.5),
            ),
          ],
        ),
      ),
    );
  }
}

class _DotGridPainter extends CustomPainter {
  const _DotGridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.white.withValues(alpha: 0.016);
    const step = 26.0;
    for (var x = step / 2; x < size.width; x += step) {
      for (var y = step / 2; y < size.height; y += step) {
        canvas.drawCircle(Offset(x, y), 1, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
