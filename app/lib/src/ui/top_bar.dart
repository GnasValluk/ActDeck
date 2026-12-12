import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:screen_retriever/screen_retriever.dart';

import '../output/display_utils.dart';
import '../state/engine_controller.dart';
import '../state/output_window_manager.dart';
import '../theme.dart';
import 'common.dart';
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
    return Container(
      height: 66,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: const BoxDecoration(
        color: ActDeckTheme.panel,
        border: Border(bottom: BorderSide(color: ActDeckTheme.border)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 1080;
          final compact = constraints.maxWidth < 980;
          return Row(
            children: [
              _Brand(controller: controller),
              const SizedBox(width: 18),
              if (wide) ...[
                _AudioStatus(controller: controller),
                const SizedBox(width: 18),
              ],
              const Spacer(),
              _NewShowMenu(controller: controller, compact: compact),
              const SizedBox(width: 6),
              _ToolButton(
                icon: Icons.folder_open_rounded,
                tooltip: 'Mở show',
                onTap: () => _openShow(context),
              ),
              _ToolButton(
                icon: Icons.save_rounded,
                tooltip: 'Lưu show (Ctrl+S)',
                onTap: () => _saveShow(context),
              ),
              _ToolButton(
                icon: Icons.picture_as_pdf_rounded,
                tooltip: 'Xuất run-sheet PDF',
                onTap: () => _exportRunSheet(context),
              ),
              const _ToolDivider(),
              _ToolButton(
                icon: output.isOpen
                    ? Icons.stop_screen_share_rounded
                    : Icons.cast_connected_rounded,
                label: compact
                    ? null
                    : (output.isOpen ? 'Tắt output' : 'Output'),
                tooltip: 'Bật/tắt cửa sổ trình chiếu (Ctrl+Shift+O)',
                active: output.isOpen,
                onTap: onToggleOutput,
              ),
              const SizedBox(width: 4),
              _DisplayMenu(
                selected: controller.outputDisplay,
                displayId: controller.outputDisplayId,
                onSelect: onSelectDisplay,
                compact: compact,
              ),
              const SizedBox(width: 4),
              _ToolButton(
                icon: Icons.phone_iphone_rounded,
                tooltip: controller.remoteActive
                    ? 'Remote đang bật · mở mã QR'
                    : 'Remote điện thoại (Ctrl+Shift+R)',
                active: controller.remoteActive,
                onTap: () => showRemoteDialog(context, controller),
              ),
              const _ToolDivider(),
              _ModeSwitch(
                showMode: controller.showMode,
                onChanged: controller.setShowMode,
              ),
              const SizedBox(width: 4),
              _ToolButton(
                icon: Icons.info_outline_rounded,
                tooltip: 'Phiên bản ${controller.version}',
                onTap: () => _showAbout(context),
              ),
            ],
          );
        },
      ),
    );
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
        backgroundColor: ok
            ? ActDeckTheme.successSurface
            : ActDeckTheme.errorSurface,
      ),
    );
  }

  Future<void> _exportRunSheet(BuildContext context) async {
    final showName = controller.snapshot?.showName ?? 'run-sheet';
    final safeName = showName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '-').trim();
    final location = await getSaveLocation(
      suggestedName: '${safeName.isEmpty ? 'run-sheet' : safeName}.pdf',
      acceptedTypeGroups: const [
        XTypeGroup(label: 'PDF', extensions: ['pdf']),
      ],
    );
    if (location == null || !context.mounted) return;
    final path = await controller.exportRunSheet(location.path);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          path == null
              ? (controller.error ?? 'Xuất PDF thất bại')
              : 'Đã xuất run-sheet: $path',
        ),
        backgroundColor: path == null
            ? ActDeckTheme.errorSurface
            : ActDeckTheme.successSurface,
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
        backgroundColor: ok
            ? ActDeckTheme.successSurface
            : ActDeckTheme.errorSurface,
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

class _Brand extends StatelessWidget {
  const _Brand({required this.controller});

  final EngineController controller;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: ActDeckTheme.accent,
            borderRadius: BorderRadius.circular(10),
            boxShadow: [
              BoxShadow(
                color: ActDeckTheme.accent.withValues(alpha: 0.18),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: const Icon(
            Icons.graphic_eq_rounded,
            color: ActDeckTheme.onAccent,
            size: 20,
          ),
        ),
        const SizedBox(width: 11),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 190),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'ActDeck',
                style: TextStyle(
                  color: ActDeckTheme.textStrong,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 2),
              HoverBuilder(
                cursor: controller.showMode
                    ? SystemMouseCursors.basic
                    : SystemMouseCursors.click,
                builder: (context, hovered) => GestureDetector(
                  onTap: controller.showMode ? null : () => _rename(context),
                  child: Tooltip(
                    message: controller.showMode ? '' : 'Bấm để đổi tên show',
                    child: Text(
                      controller.snapshot?.showName ?? 'Đang khởi động…',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: hovered && !controller.showMode
                            ? ActDeckTheme.text
                            : ActDeckTheme.muted,
                        fontSize: 10.5,
                        height: 1.2,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _rename(BuildContext context) async {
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
}

class _AudioStatus extends StatelessWidget {
  const _AudioStatus({required this.controller});

  final EngineController controller;

  @override
  Widget build(BuildContext context) {
    final snapshot = controller.snapshot;
    final ready = snapshot?.audioAvailable ?? false;
    final panic = controller.panicActive;
    final busy = controller.busy;
    final color = panic
        ? ActDeckTheme.red
        : busy
        ? ActDeckTheme.accent
        : ready
        ? ActDeckTheme.green
        : ActDeckTheme.red;
    final label = panic
        ? 'PANIC'
        : busy
        ? 'ĐANG XỬ LÝ'
        : ready
        ? 'AUDIO SẴN SÀNG'
        : 'KHÔNG CÓ AUDIO';
    final icon = panic
        ? Icons.warning_amber_rounded
        : busy
        ? Icons.hourglass_top_rounded
        : ready
        ? Icons.check_circle_rounded
        : Icons.volume_off_rounded;
    return StatusPill(
      label: label,
      color: color,
      icon: icon,
      pulse: panic || busy,
    );
  }
}

class _NewShowMenu extends StatelessWidget {
  const _NewShowMenu({required this.controller, this.compact = false});

  final EngineController controller;
  final bool compact;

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
      child: HoverBuilder(
        builder: (context, hovered) => AnimatedContainer(
          duration: ActDeckTheme.fast,
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 9 : 11,
            vertical: 9,
          ),
          decoration: BoxDecoration(
            color: hovered
                ? ActDeckTheme.accentSoft
                : ActDeckTheme.accent.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(ActDeckTheme.radiusSm + 1),
            border: Border.all(
              color: hovered
                  ? ActDeckTheme.accent
                  : ActDeckTheme.accent.withValues(alpha: 0.28),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.add_rounded,
                size: 15,
                color: ActDeckTheme.accentBright,
              ),
              if (!compact) ...[
                const SizedBox(width: 6),
                const Text(
                  'Mới',
                  style: TextStyle(
                    color: ActDeckTheme.accentBright,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 1),
                const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 15,
                  color: ActDeckTheme.accent,
                ),
              ],
            ],
          ),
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
        borderRadius: BorderRadius.circular(ActDeckTheme.radiusSm + 1),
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
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressScale(
      onTap: onTap,
      scale: 0.98,
      child: AnimatedContainer(
        duration: ActDeckTheme.medium,
        curve: ActDeckTheme.curve,
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? ActDeckTheme.accentSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(ActDeckTheme.radiusSm),
          border: Border.all(
            color: selected
                ? ActDeckTheme.accent.withValues(alpha: 0.45)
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
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                color: selected
                    ? ActDeckTheme.accentBright
                    : ActDeckTheme.muted,
                fontSize: 11,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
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
    this.compact = false,
  });

  final int selected;
  final String? displayId;
  final Future<void> Function(int index, String? id) onSelect;
  final bool compact;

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
      child: HoverBuilder(
        builder: (context, hovered) => AnimatedContainer(
          duration: ActDeckTheme.fast,
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
          decoration: BoxDecoration(
            color: hovered ? ActDeckTheme.surfaceHigh : Colors.transparent,
            borderRadius: BorderRadius.circular(ActDeckTheme.radiusSm),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.monitor_rounded,
                size: 16,
                color: ActDeckTheme.muted,
              ),
              if (!widget.compact) ...[
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    color: hovered ? ActDeckTheme.text : ActDeckTheme.muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 2),
                const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 14,
                  color: ActDeckTheme.faint,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.label,
    this.active = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final String? label;

  /// Highlights the button when the feature it controls is active.
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: HoverBuilder(
        builder: (context, hovered) {
          final foreground = active
              ? ActDeckTheme.accentBright
              : (hovered ? ActDeckTheme.text : ActDeckTheme.muted);
          return PressScale(
            onTap: onTap,
            scale: 0.96,
            child: AnimatedContainer(
              duration: ActDeckTheme.fast,
              curve: ActDeckTheme.curve,
              height: 34,
              padding: EdgeInsets.symmetric(horizontal: label == null ? 9 : 10),
              decoration: BoxDecoration(
                color: active
                    ? ActDeckTheme.accentSoft
                    : (hovered ? ActDeckTheme.surfaceHigh : Colors.transparent),
                borderRadius: BorderRadius.circular(ActDeckTheme.radiusSm),
                border: Border.all(
                  color: active
                      ? ActDeckTheme.accent.withValues(alpha: 0.35)
                      : Colors.transparent,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 16, color: foreground),
                  if (label != null) ...[
                    const SizedBox(width: 6),
                    Text(
                      label!,
                      style: TextStyle(
                        color: foreground,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ToolDivider extends StatelessWidget {
  const _ToolDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 22,
      margin: const EdgeInsets.symmetric(horizontal: 7),
      color: ActDeckTheme.border,
    );
  }
}
