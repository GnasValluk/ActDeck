import 'dart:async';

import 'package:flutter/material.dart';
import 'package:screen_retriever/screen_retriever.dart';

import '../output/display_utils.dart';
import '../state/engine_controller.dart';
import '../state/output_window_manager.dart';
import '../theme.dart';
import 'edit_dialogs.dart';
import 'quick_show_wizard.dart';
import 'remote_panel.dart';

class TopBar extends StatelessWidget {
  const TopBar({
    super.key,
    required this.controller,
    required this.output,
    required this.onToggleOutput,
    required this.onSelectDisplay,
  });

  final EngineController controller;
  final OutputWindowManager output;
  final Future<void> Function() onToggleOutput;
  final Future<void> Function(int index, String? id) onSelectDisplay;

  @override
  Widget build(BuildContext context) {
    final snapshot = controller.snapshot;
    return Container(
      height: 66,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: const BoxDecoration(
        color: ActDeckTheme.panel,
        border: Border(bottom: BorderSide(color: ActDeckTheme.border)),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [ActDeckTheme.accent, Color(0xFFFB923C)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(11),
              boxShadow: [
                BoxShadow(
                  color: ActDeckTheme.accent.withValues(alpha: 0.35),
                  blurRadius: 18,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: const Icon(Icons.graphic_eq, color: Colors.black, size: 22),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text(
                'ActDeck',
                style: TextStyle(
                  color: ActDeckTheme.text,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                ),
              ),
              InkWell(
                onTap: controller.showMode ? null : () => _renameShow(context),
                borderRadius: BorderRadius.circular(4),
                child: Tooltip(
                  message: controller.showMode ? '' : 'Bấm để đổi tên show',
                  child: Text(
                    snapshot?.showName ?? 'Đang khởi động…',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: ActDeckTheme.muted,
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(width: 24),
          Container(width: 1, height: 28, color: ActDeckTheme.border),
          const SizedBox(width: 18),
          _StatusChip(
            icon: controller.panicActive
                ? Icons.warning_amber_rounded
                : (snapshot?.audioAvailable == false
                      ? Icons.volume_off_rounded
                      : Icons.circle),
            label: controller.panicActive
                ? 'PANIC'
                : (controller.busy
                      ? 'ĐANG XỬ LÝ'
                      : (snapshot?.audioAvailable == false
                            ? 'KHÔNG CÓ AUDIO'
                            : 'AUDIO SẴN SÀNG')),
            color: controller.panicActive
                ? ActDeckTheme.red
                : (controller.busy
                      ? ActDeckTheme.yellow
                      : (snapshot?.audioAvailable == false
                            ? ActDeckTheme.red
                            : ActDeckTheme.green)),
          ),
          const Spacer(),
          _NewShowMenu(controller: controller),
          const SizedBox(width: 8),
          _TopButton(
            icon: Icons.folder_open_rounded,
            label: 'Mở',
            onTap: () => _openShow(context),
          ),
          const SizedBox(width: 8),
          _TopButton(
            icon: Icons.save_rounded,
            label: 'Lưu',
            onTap: () => _saveShow(context),
          ),
          const SizedBox(width: 8),
          _TopButton(
            icon: output.isOpen
                ? Icons.stop_screen_share_rounded
                : Icons.cast_connected_rounded,
            label: output.isOpen ? 'Tắt output' : 'Output',
            onTap: onToggleOutput,
          ),
          const SizedBox(width: 8),
          _DisplayMenu(
            selected: controller.outputDisplay,
            displayId: controller.outputDisplayId,
            onSelect: onSelectDisplay,
          ),
          const SizedBox(width: 8),
          _TopButton(
            icon: Icons.phone_iphone_rounded,
            label: controller.remoteActive ? 'Remote ON' : 'Remote',
            onTap: () => showRemoteDialog(context, controller),
            accent: controller.remoteActive ? ActDeckTheme.green : null,
          ),
          const SizedBox(width: 16),
          _ModeSwitch(
            showMode: controller.showMode,
            onChanged: controller.setShowMode,
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Phiên bản ${controller.version}',
            onPressed: () => _showAbout(context),
            icon: const Icon(Icons.info_outline_rounded),
          ),
        ],
      ),
    );
  }

  Future<void> _renameShow(BuildContext context) async {
    final name = await promptText(
      context,
      title: 'Đổi tên show',
      label: 'Tên show',
      initial: controller.snapshot?.showName ?? '',
      description:
          'Chỉ đổi tên hiển thị. Thư mục show trên máy vẫn giữ nguyên.',
    );
    if (name == null || name.trim().isEmpty) return;
    await controller.renameShow(name.trim());
  }

  Future<void> _saveShow(BuildContext context) async {
    final ok = await controller.save();
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final path = controller.defaultSavePath;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          ok ? 'Đã lưu show: $path' : (controller.error ?? 'Lưu thất bại'),
        ),
        backgroundColor: ok ? const Color(0xFF14532D) : const Color(0xFF7F1D1D),
      ),
    );
  }

  Future<void> _openShow(BuildContext context) async {
    final textController = TextEditingController(
      text: controller.defaultOpenPath,
    );
    final path = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: ActDeckTheme.surface,
        title: const Text('Mở show'),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Nhập đường dẫn tới thư mục .actdeck (chứa show.json và media/).',
                style: TextStyle(color: ActDeckTheme.muted, fontSize: 12),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: textController,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Đường dẫn show package',
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(textController.text),
            child: const Text('Mở'),
          ),
        ],
      ),
    );
    textController.dispose();
    if (path == null || path.trim().isEmpty) return;
    final ok = await controller.loadFrom(path.trim());
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Đã mở show: ${controller.snapshot?.showName ?? path}'
              : (controller.error ?? 'Mở show thất bại'),
        ),
        backgroundColor: ok ? const Color(0xFF14532D) : const Color(0xFF7F1D1D),
      ),
    );
  }

  void _showAbout(BuildContext context) {
    final audio = controller.snapshot;
    final audioLine = audio == null
        ? 'Audio: đang khởi động…'
        : audio.audioAvailable
        ? 'Audio: ${audio.audioDevice} · buffer ${audio.audioBufferMs.toStringAsFixed(0)} ms'
              ' · GO ${audio.audioStartMs.toStringAsFixed(1)} ms'
        : 'Audio: không có thiết bị (${audio.audioError ?? 'không rõ lỗi'})';
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: ActDeckTheme.surface,
        title: const Text('ActDeck'),
        content: Text(
          '${controller.version}\n\n'
          'Soundboard + cue list + màn hình trình chiếu.\n'
          'Rust core · Flutter UI · Offline-first.\n\n'
          '$audioLine\n\n'
          'Repo: github.com/GnasValluk/ActDeck',
          style: const TextStyle(height: 1.6),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }
}

class _NewShowMenu extends StatelessWidget {
  const _NewShowMenu({required this.controller});

  final EngineController controller;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: 'Tạo show mới',
      offset: const Offset(0, 46),
      onSelected: (value) {
        if (value == 'quick') {
          showQuickShowWizard(context, controller);
        } else {
          showNewShowDialog(context, controller);
        }
      },
      itemBuilder: (context) => const [
        PopupMenuItem(
          value: 'empty',
          child: _NewShowOption(
            icon: Icons.add_box_outlined,
            title: 'Show trống',
            subtitle: 'Bắt đầu với một act rỗng',
          ),
        ),
        PopupMenuItem(
          value: 'quick',
          child: _NewShowOption(
            icon: Icons.auto_awesome_motion_rounded,
            title: 'Tạo nhanh từ thư mục',
            subtitle: 'Quét cả thư mục media thành cue list',
          ),
        ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: ActDeckTheme.border),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.add_box_outlined, size: 16, color: ActDeckTheme.text),
            SizedBox(width: 8),
            Text(
              'Mới',
              style: TextStyle(
                color: ActDeckTheme.text,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            SizedBox(width: 2),
            Icon(
              Icons.arrow_drop_down_rounded,
              size: 16,
              color: ActDeckTheme.muted,
            ),
          ],
        ),
      ),
    );
  }
}

class _NewShowOption extends StatelessWidget {
  const _NewShowOption({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 17, color: ActDeckTheme.accent),
        const SizedBox(width: 10),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              subtitle,
              style: const TextStyle(color: ActDeckTheme.muted, fontSize: 10.5),
            ),
          ],
        ),
      ],
    );
  }
}

class _ModeSwitch extends StatelessWidget {
  const _ModeSwitch({required this.showMode, required this.onChanged});

  final bool showMode;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: ActDeckTheme.background,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: ActDeckTheme.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ModeOption(
            label: 'Edit',
            icon: Icons.edit_rounded,
            selected: !showMode,
            onTap: () => onChanged(false),
          ),
          _ModeOption(
            label: 'Show',
            icon: Icons.play_circle_outline_rounded,
            selected: showMode,
            accent: ActDeckTheme.green,
            onTap: () => onChanged(true),
          ),
        ],
      ),
    );
  }
}

class _ModeOption extends StatelessWidget {
  const _ModeOption({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.accent = ActDeckTheme.accent,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(7),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.18) : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Row(
          children: [
            Icon(icon, size: 15, color: selected ? accent : ActDeckTheme.muted),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: selected ? accent : ActDeckTheme.muted,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Picks the display the fullscreen output opens on. Displays are listed in the
/// same sorted order the output window uses, so the saved index is stable.
class _DisplayMenu extends StatefulWidget {
  const _DisplayMenu({
    required this.selected,
    required this.displayId,
    required this.onSelect,
  });

  final int selected;
  final String? displayId;
  final Future<void> Function(int index, String? id) onSelect;

  @override
  State<_DisplayMenu> createState() => _DisplayMenuState();
}

class _DisplayMenuState extends State<_DisplayMenu> {
  List<Display> _displays = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    List<Display> displays;
    try {
      displays = sortedDisplays(await screenRetriever.getAllDisplays());
    } catch (error) {
      debugPrint('ActDeck: không lấy được danh sách màn hình: $error');
      displays = const [];
    }
    if (!mounted) return;
    setState(() {
      _displays = displays;
      _loading = false;
    });
  }

  /// Resolve the display to show as current. Falls back to the first display
  /// when the saved index points at a monitor that is no longer attached, which
  /// matches how the output window falls back.
  int _indexFor(int selected, String? displayId) {
    if (displayId != null && displayId.isNotEmpty) {
      final byId = _displays.indexWhere((display) => display.id == displayId);
      if (byId >= 0) return byId;
    }
    if (selected >= 0 && selected < _displays.length) return selected;
    return _displays.isEmpty ? -1 : 0;
  }

  @override
  Widget build(BuildContext context) {
    final index = _indexFor(widget.selected, widget.displayId);
    final current = index >= 0 && index < _displays.length
        ? _displays[index]
        : null;
    final label = _loading
        ? 'Màn hình…'
        : (current == null ? 'Màn hình' : 'MH ${index + 1}');

    return PopupMenuButton<int>(
      tooltip: current == null ? 'Chọn màn hình output' : displayLabel(current),
      enabled: !_loading && _displays.isNotEmpty,
      onSelected: (value) {
        final display = _displays[value];
        unawaited(widget.onSelect(value, display.id));
      },
      itemBuilder: (context) => [
        for (var i = 0; i < _displays.length; i++)
          PopupMenuItem<int>(
            value: i,
            child: Row(
              children: [
                Icon(
                  i == index
                      ? Icons.check_circle_rounded
                      : Icons.monitor_rounded,
                  size: 16,
                  color: i == index ? ActDeckTheme.accent : ActDeckTheme.muted,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Màn hình ${i + 1}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        displayLabel(_displays[i]),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: ActDeckTheme.muted,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: ActDeckTheme.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.monitor_rounded,
              size: 16,
              color: ActDeckTheme.muted,
            ),
            const SizedBox(width: 7),
            Text(
              label,
              style: const TextStyle(
                color: ActDeckTheme.text,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 4),
            const Icon(
              Icons.arrow_drop_down_rounded,
              size: 16,
              color: ActDeckTheme.muted,
            ),
          ],
        ),
      ),
    );
  }
}

class _TopButton extends StatelessWidget {
  const _TopButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.accent,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// Highlights the button when the feature it controls is active.
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final color = accent;
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 16),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        foregroundColor: color ?? ActDeckTheme.text,
        side: BorderSide(
          color: color?.withValues(alpha: 0.55) ?? ActDeckTheme.border,
        ),
        backgroundColor: color?.withValues(alpha: 0.1),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 8, color: color),
          const SizedBox(width: 7),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
            ),
          ),
        ],
      ),
    );
  }
}
