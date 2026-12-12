import 'dart:io';

import 'package:flutter/material.dart';
import 'package:screen_retriever/screen_retriever.dart';

import '../i18n/i18n.dart';
import '../rust/api.dart' as rust;
import '../state/engine_controller.dart';
import '../theme.dart';
import 'format.dart';

/// Severity of one preflight finding.
enum PreflightLevel { error, warning }

class PreflightItem {
  const PreflightItem({
    required this.level,
    required this.title,
    required this.detail,
  });

  final PreflightLevel level;
  final String title;
  final String detail;
}

/// Everything the operator should know before the first GO.
class PreflightReport {
  const PreflightReport({
    required this.items,
    required this.actCount,
    required this.cueCount,
    required this.audioCueCount,
    required this.visualCueCount,
    required this.totalDurationSecs,
  });

  final List<PreflightItem> items;
  final int actCount;
  final int cueCount;
  final int audioCueCount;
  final int visualCueCount;
  final double totalDurationSecs;

  Iterable<PreflightItem> get errors =>
      items.where((item) => item.level == PreflightLevel.error);

  Iterable<PreflightItem> get warnings =>
      items.where((item) => item.level == PreflightLevel.warning);

  bool get hasErrors => errors.isNotEmpty;

  /// No blocking errors: the show may still have warnings worth a look.
  bool get ready => !hasErrors;
}

/// Build a deterministic preflight report from a snapshot.
///
/// [fileExists] and [displayIds] are injectable so the checks can run in tests
/// without touching the real file system or monitors. When [displayIds] is
/// `null`, monitor checks are skipped.
PreflightReport buildPreflight(
  rust.SnapshotView snapshot, {
  bool Function(String path)? fileExists,
  Set<String>? displayIds,
}) {
  final exists = fileExists ?? (path) => File(path).existsSync();
  final items = <PreflightItem>[];

  var audioCues = 0;
  var visualCues = 0;
  var duration = 0.0;
  var cueCount = 0;
  final hotkeys = <String, List<String>>{};
  final silentAudio = <String>[];

  for (final act in snapshot.acts) {
    for (final cue in act.cues) {
      cueCount++;
      if (cue.kind == 'audio') audioCues++;
      if (_isVisual(cue.kind)) visualCues++;
      if (cue.durationSecs > 0 &&
          (cue.kind == 'audio' || _isVisual(cue.kind))) {
        duration += cue.durationSecs;
      }

      final hotkey = cue.hotkey?.trim().toUpperCase();
      if (hotkey != null && hotkey.isNotEmpty) {
        hotkeys.putIfAbsent(hotkey, () => []).add(cue.name);
      }

      if (cue.kind == 'audio' || cue.kind == 'video' || cue.kind == 'image') {
        final path = cue.mediaPath;
        if (path == null || path.isEmpty) {
          items.add(
            PreflightItem(
              level: PreflightLevel.error,
              title: tr(
                'Cue thiếu media: {name}',
                'Cue is missing media: {name}',
                 {'name': cue.name},
              ),
              detail: tr(
                '{kind} · mở Inspector để thêm file',
                '{kind} · open the Inspector to add a file',
                 {'kind': cue.kindLabel},
              ),
            ),
          );
        } else if (!exists(path)) {
          items.add(
            PreflightItem(
              level: PreflightLevel.error,
              title: tr(
                'Thiếu file: {name}',
                'Missing file: {name}',
                 {'name': cue.name},
              ),
              detail: cue.media ?? path,
            ),
          );
        }
      }

      if ((cue.kind == 'audio' || cue.kind == 'video') &&
          cue.durationSecs <= 0) {
        items.add(
          PreflightItem(
            level: PreflightLevel.warning,
            title: tr(
              'Chưa biết thời lượng: {name}',
              'Unknown duration: {name}',
               {'name': cue.name},
            ),
            detail: tr(
              'Cue sẽ không tự dừng đúng lúc; thử mở lại file',
              'The cue may not stop on time; try reopening the file',
            ),
          ),
        );
      }

      if (cue.kind == 'text' && (cue.text ?? '').trim().isEmpty) {
        items.add(
          PreflightItem(
            level: PreflightLevel.warning,
            title: tr(
              'Cue chữ đang trống: {name}',
              'Text cue is empty: {name}',
               {'name': cue.name},
            ),
            detail: tr(
              'Sẽ chiếu màn hình trống khi chạy cue này',
              'A blank screen will be shown while this cue runs',
            ),
          ),
        );
      }

      if (cue.kind == 'audio' && !snapshot.audioAvailable) {
        silentAudio.add(cue.name);
      }
    }
  }

  if (cueCount == 0) {
    items.insert(
      0,
      PreflightItem(
        level: PreflightLevel.warning,
        title: tr('Show chưa có cue nào', 'The show has no cues'),
        detail: tr(
          'Kéo media vào cue list hoặc thêm act mới trước khi chạy',
          'Drag media into the cue list or add an act before running',
        ),
      ),
    );
  }

  if (silentAudio.isNotEmpty) {
    items.insert(
      0,
      PreflightItem(
        level: PreflightLevel.error,
        title: tr('Không có thiết bị âm thanh', 'No audio device'),
        detail:
            '${trPlural(silentAudio.length, vi: '{n} cue audio sẽ không phát được', enOne: '1 audio cue will be silent', enMany: '{n} audio cues will be silent')}'
            '${snapshot.audioError == null ? '' : ' · ${snapshot.audioError}'}',
      ),
    );
  }

  hotkeys.forEach((hotkey, names) {
    if (names.length < 2) return;
    items.add(
      PreflightItem(
        level: PreflightLevel.warning,
        title: tr(
          'Phím tắt {key} bị trùng',
          'Hotkey {key} is duplicated',
           {'key': hotkey},
        ),
        detail: names.join(' · '),
      ),
    );
  });

  final screens = snapshot.outputs.screens;
  if (visualCues > 0 && screens.isEmpty) {
    items.add(
      PreflightItem(
        level: PreflightLevel.warning,
        title: tr('Chưa chọn màn hình output', 'No output display selected'),
        detail: tr(
          'Hình/video/chữ sẽ không hiện ra projector cho tới khi chọn',
          'Images/video/text will not reach the projector until you pick one',
        ),
      ),
    );
  }

  if (displayIds != null && screens.isNotEmpty) {
    final saved = screens.first.displayId;
    if (saved != null && saved.isNotEmpty && !displayIds.contains(saved)) {
      items.add(
        PreflightItem(
          level: PreflightLevel.warning,
          title: tr(
            'Màn hình output đã lưu không còn kết nối',
            'The saved output display is no longer connected',
          ),
          detail: tr(
            'Cắm lại màn hình hoặc chọn màn hình khác trên thanh công cụ',
            'Reconnect the display or pick another one from the toolbar',
          ),
        ),
      );
    }
  }

  return PreflightReport(
    items: items,
    actCount: snapshot.acts.length,
    cueCount: cueCount,
    audioCueCount: audioCues,
    visualCueCount: visualCues,
    totalDurationSecs: duration,
  );
}

bool _isVisual(String kind) =>
    kind == 'video' || kind == 'image' || kind == 'text';

/// Open the preflight dialog and check files, audio and monitors right away.
Future<void> showPreflightDialog(
  BuildContext context,
  EngineController controller,
) {
  return showDialog<void>(
    context: context,
    builder: (_) => _PreflightDialog(controller: controller),
  );
}

class _PreflightDialog extends StatefulWidget {
  const _PreflightDialog({required this.controller});

  final EngineController controller;

  @override
  State<_PreflightDialog> createState() => _PreflightDialogState();
}

class _PreflightDialogState extends State<_PreflightDialog> {
  PreflightReport? _report;
  Set<String>? _displayIds;
  bool _loading = true;
  bool _testing = false;
  rust.AudioTestView? _audioTest;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _testTone() async {
    setState(() => _testing = true);
    try {
      final result = await widget.controller.testAudioTone();
      if (!mounted) return;
      setState(() {
        _audioTest = result;
        _testing = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _audioTest = rust.AudioTestView(
          ok: false,
          device: '',
          message: error.toString().replaceFirst('Exception: ', ''),
          latencyMs: 0,
          bufferMs: 0,
        );
        _testing = false;
      });
    }
  }

  Future<void> _run() async {
    setState(() => _loading = true);
    Set<String>? displayIds;
    try {
      final displays = await screenRetriever.getAllDisplays();
      displayIds = {for (final display in displays) display.id};
    } on Object catch (error) {
      debugPrint('ActDeck: preflight could not read the display list: $error');
    }
    if (!mounted) return;
    final snapshot = widget.controller.snapshot;
    setState(() {
      _displayIds = displayIds;
      _report = snapshot == null
          ? null
          : buildPreflight(snapshot, displayIds: displayIds);
      _loading = false;
    });
  }

  Widget _audioCard() {
    final snapshot = widget.controller.snapshot;
    final test = _audioTest;
    final available = snapshot?.audioAvailable ?? false;
    final device = test != null && test.device.isNotEmpty
        ? test.device
        : (snapshot?.audioDevice.isNotEmpty ?? false)
        ? snapshot!.audioDevice
        : tr('Chưa có thiết bị', 'No device yet');
    final ok = test?.ok ?? available;
    final color = ok ? ActDeckTheme.green : ActDeckTheme.red;
    final estimated = test == null
        ? null
        : (test.latencyMs + test.bufferMs).clamp(0.0, 5000.0);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: ActDeckTheme.panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: ActDeckTheme.border),
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(Icons.volume_up_rounded, color: color, size: 17),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      tr('Âm thanh', 'Audio'),
                      style: const TextStyle(
                        color: ActDeckTheme.text,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        device,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: color, fontSize: 10),
                      ),
                    ),
                    if (estimated != null) ...[
                      const SizedBox(width: 8),
                      Text(
                        '≈ ${estimated.round()} ms',
                        style: const TextStyle(
                          color: ActDeckTheme.muted,
                          fontSize: 9.5,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  test?.message ??
                      tr(
                        'Phát thử 440 Hz để kiểm tra loa/interface và độ trễ.',
                        'Play a 440 Hz test tone to check speakers/interface and latency.',
                      ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: ActDeckTheme.muted,
                    fontSize: 10,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: _testing ? null : _testTone,
            icon: _testing
                ? const SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: ActDeckTheme.accent,
                    ),
                  )
                : const Icon(Icons.play_arrow_rounded, size: 16),
            label: Text(
              _testing
                  ? tr('Đang phát…', 'Playing…')
                  : tr('Phát thử', 'Test tone'),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: ActDeckTheme.accentBright,
              side: BorderSide(
                color: ActDeckTheme.accent.withValues(alpha: 0.4),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              textStyle: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;
    return AlertDialog(
      backgroundColor: ActDeckTheme.surface,
      title: Row(
        children: [
          const Icon(
            Icons.fact_check_outlined,
            color: ActDeckTheme.accent,
            size: 21,
          ),
          const SizedBox(width: 10),
          Text(tr('Kiểm tra trước show', 'Preflight check')),
          const Spacer(),
          if (!_loading && report != null) _StatusChip(report: report),
        ],
      ),
      content: SizedBox(
        width: 560,
        child: _loading
            ? const SizedBox(
                height: 120,
                child: Center(
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: ActDeckTheme.accent,
                  ),
                ),
              )
            : report == null
            ? Text(
                tr('Chưa có show để kiểm tra.', 'There is no show to check.'),
                style: const TextStyle(color: ActDeckTheme.muted, fontSize: 12),
              )
            : ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 420),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _audioCard(),
                      const SizedBox(height: 10),
                      _SummaryCard(report: report),
                      if (report.items.isEmpty)
                        const _AllClear()
                      else
                        for (final item in report.items) _ItemTile(item: item),
                      if (_displayIds == null) ...[
                        const SizedBox(height: 10),
                        Text(
                          tr(
                            'Không đọc được danh sách màn hình; bỏ qua kiểm tra monitor.',
                            'Could not read the display list; skipping monitor checks.',
                          ),
                          style: const TextStyle(
                            color: ActDeckTheme.muted,
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
      ),
      actions: [
        TextButton.icon(
          onPressed: _loading ? null : _run,
          icon: const Icon(Icons.refresh_rounded, size: 16),
          label: Text(tr('Kiểm tra lại', 'Check again')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('Đóng', 'Close')),
        ),
      ],
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.report});

  final PreflightReport report;

  @override
  Widget build(BuildContext context) {
    final errors = report.errors.length;
    final warnings = report.warnings.length;
    final color = errors > 0
        ? ActDeckTheme.red
        : (warnings > 0 ? ActDeckTheme.yellow : ActDeckTheme.green);
    final label = errors > 0
        ? tr(
            '{errors} lỗi · {warnings} cảnh báo',
            '{errors} errors · {warnings} warnings',
             {'errors': errors, 'warnings': warnings},
          )
        : (warnings > 0
              ? tr(
                  '{warnings} cảnh báo',
                  '{warnings} warnings',
                   {'warnings': warnings},
                )
              : tr('SẴN SÀNG', 'READY'));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.report});

  final PreflightReport report;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: ActDeckTheme.panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: ActDeckTheme.border),
      ),
      child: Row(
        children: [
          _Metric(value: '${report.actCount}', label: 'act'),
          _Metric(value: '${report.cueCount}', label: 'cue'),
          _Metric(value: '${report.audioCueCount}', label: 'audio'),
          _Metric(
            value: '${report.visualCueCount}',
            label: tr('hình', 'visual'),
          ),
          _Metric(
            value: formatDuration(report.totalDurationSecs),
            label: tr('thời lượng', 'duration'),
          ),
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: const TextStyle(
              color: ActDeckTheme.text,
              fontSize: 15,
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          Text(
            label,
            style: const TextStyle(color: ActDeckTheme.muted, fontSize: 9.5),
          ),
        ],
      ),
    );
  }
}

class _AllClear extends StatelessWidget {
  const _AllClear();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      decoration: BoxDecoration(
        color: ActDeckTheme.green.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: ActDeckTheme.green.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.verified_rounded,
            color: ActDeckTheme.green,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              tr(
                'Không phát hiện vấn đề. Sẵn sàng chạy show.',
                'No problems found. Ready to run the show.',
              ),
              style: const TextStyle(
                color: ActDeckTheme.text,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ItemTile extends StatelessWidget {
  const _ItemTile({required this.item});

  final PreflightItem item;

  @override
  Widget build(BuildContext context) {
    final isError = item.level == PreflightLevel.error;
    final color = isError ? ActDeckTheme.red : ActDeckTheme.yellow;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.22)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isError ? Icons.error_outline_rounded : Icons.warning_amber_rounded,
            color: color,
            size: 17,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  style: const TextStyle(
                    color: ActDeckTheme.text,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (item.detail.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    item.detail,
                    style: const TextStyle(
                      color: ActDeckTheme.muted,
                      fontSize: 10.5,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
