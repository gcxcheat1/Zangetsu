import 'package:flutter/material.dart';

import '../../core/di/injector.dart';
import '../../core/playback/playback_prefs.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/ui/settings_widgets.dart';
import '../../l10n/l10n.dart';
import '../player/player_controls_config.dart';

/// Arrange the player's controls: which bar each one sits on, in what order,
/// and which are put away.
///
/// Hidden controls stay reachable in the player's ⋮ More sheet, so nothing
/// here can make a feature unavailable — it only decides what's one tap away.
class PlayerControlsScreen extends StatefulWidget {
  const PlayerControlsScreen({super.key});

  @override
  State<PlayerControlsScreen> createState() => _PlayerControlsScreenState();
}

class _PlayerControlsScreenState extends State<PlayerControlsScreen> {
  final PlaybackPrefs _prefs = sl<PlaybackPrefs>();
  int _tab = 0; // 0 = Classic / MPV, 1 = Akatsuki Studio
  late List<String> _top;
  late List<String> _left;
  late List<String> _right;
  late List<String> _studioDock;
  late int _bottomOffsetX;
  late int _bottomOffsetY;

  static const _studioLabels = <String, (String label, IconData icon)>{
    'lock': ('Lock controls', Icons.lock_outline_rounded),
    'subtitles': ('Subtitles (CC)', Icons.closed_caption_outlined),
    'audio': ('Audio', Icons.graphic_eq_rounded),
    'sources': ('Sources', Icons.layers_outlined),
    'quality': ('Quality', Icons.hd_outlined),
    'speed': ('Speed', Icons.speed_rounded),
    'cast': ('Cast', Icons.cast_rounded),
    'fit': ('Display / Zoom', Icons.aspect_ratio_rounded),
    'episodes': ('Episodes', Icons.playlist_play_rounded),
    'rotate': ('Rotate / Fit', Icons.stay_current_portrait_rounded),
    'pip': ('PiP', Icons.picture_in_picture_alt_rounded),
    'info': ('Playback Info', Icons.info_outline_rounded),
    'more': ('More (Picture & Enhance)', Icons.tune_rounded),
  };

  @override
  void initState() {
    super.initState();
    final cfg = PlayerControlsConfig(
      top: _prefs.playerBarTop ?? PlayerControlsConfig.defaultTop,
      left: _prefs.playerBarLeft ?? PlayerControlsConfig.defaultLeft,
      right: _prefs.playerBarRight ?? PlayerControlsConfig.defaultRight,
    ).sanitised();
    _top = [...cfg.top];
    _left = [...cfg.left];
    _right = [...cfg.right];
    _studioDock = [..._prefs.studioSideDock];
    _bottomOffsetX = _prefs.playerBottomBarOffsetX;
    _bottomOffsetY = _prefs.playerBottomBarOffsetY;
  }

  PlayerControlsConfig get _cfg =>
      PlayerControlsConfig(top: _top, left: _left, right: _right);

  void _apply(VoidCallback change) {
    setState(change);
    _prefs.setPlayerBar(_top, _left, _right);
  }

  // onReorderItem (not the deprecated onReorder) already accounts for the
  // dragged row being lifted out, so `to` needs no off-by-one correction.
  void _reorder(List<String> list, int from, int to) =>
      _apply(() => list.insert(to, list.removeAt(from)));

  void _moveTo(String id, ControlSlot slot) => _apply(() {
    // Enforced here as well as in the menu — the menu greys the option out,
    // but the cap shouldn't depend on the UI being the only way in.
    if (slot == ControlSlot.top &&
        !_top.contains(id) &&
        _top.length >= PlayerControlsConfig.maxTop) {
      return;
    }
    _top.remove(id);
    _left.remove(id);
    _right.remove(id);
    switch (slot) {
      case ControlSlot.top:
        _top.add(id);
      case ControlSlot.left:
        _left.add(id);
      case ControlSlot.right:
        _right.add(id);
      case ControlSlot.hidden:
        break; // hidden is "in no list"
    }
  });

  Future<void> _reset() async {
    await _prefs.resetPlayerBottomBarPosition();
    if (_tab == 1) {
      await _prefs.resetStudioSideDock();
      if (!mounted) return;
      setState(() {
        _studioDock = [...PlaybackPrefs.defaultStudioSideDock];
        _bottomOffsetX = 0;
        _bottomOffsetY = 0;
      });
      return;
    }
    await _prefs.resetPlayerBar();
    if (!mounted) return;
    setState(() {
      _top = [...PlayerControlsConfig.defaultTop];
      _left = [...PlayerControlsConfig.defaultLeft];
      _right = [...PlayerControlsConfig.defaultRight];
      _bottomOffsetX = 0;
      _bottomOffsetY = 0;
    });
  }

  void _saveStudioDock() => _prefs.setStudioSideDock(_studioDock);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.bg,
        title: Text(context.l10n.playerControls),
        actions: [
          TextButton(
            onPressed: _reset,
            child: Text(
              context.l10n.reset,
              style: AppText.body.copyWith(color: AppColors.accent),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, label: Text('Classic / MPV')),
                ButtonSegment(value: 1, label: Text('Akatsuki')),
              ],
              selected: {_tab},
              onSelectionChanged: (s) => setState(() => _tab = s.first),
            ),
          ),
          if (_tab == 1) ..._buildStudioTab() else ...[
          _preview(),
          const SizedBox(height: 4),
          for (final slot in ControlSlot.values) ...[
            SettingsSectionLabel(
              slot == ControlSlot.top
                  // Shown so the limit is visible before you hit it, rather
                  // than discovered as a greyed-out menu item.
                  ? '${slot.label} · ${_top.length}/${PlayerControlsConfig.maxTop}'
                  : slot.label,
            ),
            _card(slot),
          ],
          ..._buildBottomBarPositionSection(),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 14, 8, 0),
            child: Text(
              context.l10n.playerControlsHelp,
              style: AppText.caption.copyWith(color: AppColors.textTertiary),
            ),
          ),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildStudioTab() {
    final hidden = PlaybackPrefs.allStudioDockIds
        .where((id) => !_studioDock.contains(id))
        .toList();
    return [
      const SettingsSectionLabel('Side dock', first: true),
      SettingsCard(
        children: [
          if (_studioDock.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'No buttons on side dock — add from Hidden below.',
                style: TextStyle(color: AppColors.textTertiary),
              ),
            )
          else
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _studioDock.length,
              onReorder: (oldIndex, newIndex) {
                setState(() {
                  if (newIndex > oldIndex) newIndex--;
                  final item = _studioDock.removeAt(oldIndex);
                  _studioDock.insert(newIndex, item);
                });
                _saveStudioDock();
              },
              itemBuilder: (_, i) {
                final id = _studioDock[i];
                final meta = _studioLabels[id] ?? (id, Icons.circle_outlined);
                return ListTile(
                  key: ValueKey('studio_dock_$id'),
                  leading: Icon(meta.$2, color: AppColors.textPrimary),
                  title: Text(meta.$1, style: AppText.body),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Hide',
                        icon: const Icon(
                          Icons.remove_circle_outline,
                          color: AppColors.textSecondary,
                        ),
                        onPressed: () {
                          setState(() => _studioDock.remove(id));
                          _saveStudioDock();
                        },
                      ),
                      const Icon(
                        Icons.drag_handle_rounded,
                        color: AppColors.textTertiary,
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
      const SettingsSectionLabel('Hidden'),
      SettingsCard(
        children: [
          if (hidden.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'All buttons are on the side dock.',
                style: TextStyle(color: AppColors.textTertiary),
              ),
            )
          else
            for (final id in hidden)
              ListTile(
                leading: Icon(
                  _studioLabels[id]?.$2 ?? Icons.circle_outlined,
                  color: AppColors.textSecondary,
                ),
                title: Text(
                  _studioLabels[id]?.$1 ?? id,
                  style: AppText.body.copyWith(color: AppColors.textSecondary),
                ),
                trailing: IconButton(
                  tooltip: 'Add to side dock',
                  icon: Icon(
                    Icons.add_circle_outline,
                    color: AppColors.accent,
                  ),
                  onPressed: () {
                    setState(() => _studioDock.add(id));
                    _saveStudioDock();
                  },
                ),
              ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 14, 8, 0),
        child: Text(
          'All options (Sources, Quality, Audio, Subtitles, Speed, More) stay available inside the side drawer even when hidden from the side dock.',
          style: AppText.caption.copyWith(color: AppColors.textTertiary),
        ),
      ),
      ..._buildBottomBarPositionSection(),
    ];
  }

  List<Widget> _buildBottomBarPositionSection() {
    final leftFactor = ((_bottomOffsetX + 60) / 120).clamp(0.0, 1.0);
    final bottomPad = 8.0 + ((_bottomOffsetY + 12) / 92.0).clamp(0.0, 1.0) * 44.0;
    return [
      const SettingsSectionLabel('Bottom bar position'),
      SettingsCard(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  height: 96,
                  decoration: BoxDecoration(
                    color: AppColors.bg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.hairline),
                  ),
                  child: Stack(
                    children: [
                      Positioned(
                        left: 10 + leftFactor * 42,
                        right: 10 + (1.0 - leftFactor) * 42,
                        bottom: bottomPad,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: _bottomOffsetX < -12
                              ? CrossAxisAlignment.start
                              : _bottomOffsetX > 12
                                  ? CrossAxisAlignment.end
                                  : CrossAxisAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white12,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: const Text(
                                '12:34 / 24:00',
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(height: 5),
                            Container(
                              height: 4,
                              decoration: BoxDecoration(
                                color: Colors.white24,
                                borderRadius: BorderRadius.circular(2),
                              ),
                              child: FractionallySizedBox(
                                alignment: Alignment.centerLeft,
                                widthFactor: 0.48,
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: AppColors.accent,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text('Left / Right', style: AppText.body),
                    const Spacer(),
                    Text(
                      _bottomOffsetX == 0
                          ? 'Center'
                          : '${_bottomOffsetX > 0 ? '+' : ''}$_bottomOffsetX dp',
                      style: AppText.caption.copyWith(color: AppColors.textSecondary),
                    ),
                  ],
                ),
                Slider(
                  value: _bottomOffsetX.toDouble(),
                  min: -60,
                  max: 60,
                  divisions: 24,
                  activeColor: AppColors.accent,
                  onChanged: (v) {
                    final next = v.round();
                    setState(() => _bottomOffsetX = next);
                    _prefs.setPlayerBottomBarOffsetX(next);
                  },
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final (label, val) in [
                      ('Left', -36),
                      ('Center', 0),
                      ('Right', 36),
                    ])
                      ChoiceChip(
                        label: Text(label),
                        selected: (_bottomOffsetX - val).abs() <= 4,
                        onSelected: (_) {
                          setState(() => _bottomOffsetX = val);
                          _prefs.setPlayerBottomBarOffsetX(val);
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text('Up / Down', style: AppText.body),
                    const Spacer(),
                    Text(
                      _bottomOffsetY == 0
                          ? 'Default'
                          : '${_bottomOffsetY > 0 ? '+' : ''}$_bottomOffsetY dp',
                      style: AppText.caption.copyWith(color: AppColors.textSecondary),
                    ),
                  ],
                ),
                Slider(
                  value: _bottomOffsetY.toDouble(),
                  min: -12,
                  max: 80,
                  divisions: 23,
                  activeColor: AppColors.accent,
                  onChanged: (v) {
                    final next = v.round();
                    setState(() => _bottomOffsetY = next);
                    _prefs.setPlayerBottomBarOffsetY(next);
                  },
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final (label, val) in [
                      ('Low', -8),
                      ('Default', 0),
                      ('Higher', 28),
                      ('Top', 56),
                    ])
                      ChoiceChip(
                        label: Text(label),
                        selected: (_bottomOffsetY - val).abs() <= 4,
                        onSelected: (_) {
                          setState(() => _bottomOffsetY = val);
                          _prefs.setPlayerBottomBarOffsetY(val);
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    ];
  }

  /// A miniature of both bars. Without it you're editing lists and guessing
  /// what the player ends up looking like — and it's the only way to see the
  /// title being squeezed as controls pile into the top bar.
  Widget _preview() {
    Widget icons(List<String> ids) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final id in ids)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Icon(
              controlById(id)?.icon ?? Icons.help_outline,
              size: 16,
              color: Colors.white,
            ),
          ),
      ],
    );

    Widget group(List<String> ids) => DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(19),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
        child: icons(ids),
      ),
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        height: 116,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF2B3350), Color(0xFF4A3450), Color(0xFF233042)],
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
            child: Column(
              children: [
                // Top bar: back, the title, then whatever's been put up here,
                // then the fixed lock + settings.
                Row(
                  children: [
                    const Icon(
                      Icons.arrow_back_rounded,
                      size: 16,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        context.l10n.showTitleE2,
                        style: AppText.caption.copyWith(
                          color: Colors.white,
                          fontSize: 11,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    icons(_top),
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.lock_open_rounded,
                      size: 16,
                      color: Colors.white,
                    ),
                  ],
                ),
                const Spacer(),
                Row(
                  children: [
                    if (_left.isNotEmpty) group(_left),
                    const Spacer(),
                    if (_right.isNotEmpty) group(_right),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(ControlSlot slot) {
    final ids = _cfg.forSlot(slot);
    if (ids.isEmpty) {
      return SettingsCard(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Center(
              child: Text(
                slot == ControlSlot.hidden
                    ? context.l10n.everyControlIsOnABar
                    : context.l10n.nothingHereMoveControl,
                textAlign: TextAlign.center,
                style: AppText.caption.copyWith(color: AppColors.textTertiary),
              ),
            ),
          ),
        ],
      );
    }
    // Hidden has no meaningful order, so it doesn't get drag handles.
    if (slot == ControlSlot.hidden) {
      return SettingsCard(
        children: [for (final id in ids) _row(id, slot, null)],
      );
    }
    return SettingsCard(
      children: [
        ReorderableListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          onReorderItem: (f, t) => _reorder(ids, f, t),
          children: [
            for (var i = 0; i < ids.length; i++) _row(ids[i], slot, i),
          ],
        ),
      ],
    );
  }

  Widget _row(String id, ControlSlot slot, int? index) {
    final c = controlById(id)!;
    final hidden = slot == ControlSlot.hidden;
    final tint = hidden ? AppColors.textTertiary : AppColors.textPrimary;
    return Padding(
      key: ValueKey('${slot.name}_$id'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      child: Row(
        children: [
          if (index != null)
            ReorderableDragStartListener(
              index: index,
              child: const Padding(
                padding: EdgeInsetsDirectional.only(end: 10),
                child: Icon(
                  Icons.drag_indicator_rounded,
                  size: 19,
                  color: AppColors.textTertiary,
                ),
              ),
            )
          else
            const SizedBox(width: 29),
          Icon(c.icon, size: 20, color: tint),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              c.label,
              style: AppText.body.copyWith(color: tint, fontSize: 14.5),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (c.pinned)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: Text(
                context.l10n.pinned,
                style: AppText.caption.copyWith(
                  color: AppColors.textTertiary,
                  fontSize: 11.5,
                ),
              ),
            ),
          _moveMenu(id, slot, c.pinned),
        ],
      ),
    );
  }

  /// Four destinations means the old "send it to the other side" arrow no
  /// longer says enough, so each row picks its slot explicitly.
  Widget _moveMenu(String id, ControlSlot from, bool pinned) {
    // A pinned control can go anywhere except away — it's the route back to
    // everything in Hidden.
    final options = [
      for (final s in ControlSlot.values)
        if (s != from && !(pinned && s == ControlSlot.hidden)) s,
    ];
    final topFull = _top.length >= PlayerControlsConfig.maxTop;
    return PopupMenuButton<ControlSlot>(
      tooltip: context.l10n.move,
      color: AppColors.surface2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
      onSelected: (s) => _moveTo(id, s),
      itemBuilder: (c) => [
        for (final s in options)
          // A full top bar is offered greyed out rather than dropped from the
          // menu — "Top bar (full)" explains itself; a missing row doesn't.
          PopupMenuItem<ControlSlot>(
            value: s,
            height: 42,
            enabled: !(s == ControlSlot.top && topFull),
            child: Text(
              s == ControlSlot.top && topFull ? context.l10n.topBarFull(s.label) : s.label,
              style: AppText.caption.copyWith(
                color: s == ControlSlot.top && topFull
                    ? AppColors.textTertiary
                    : AppColors.textSecondary,
                fontSize: 13,
              ),
            ),
          ),
      ],
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                context.l10n.move,
                style: AppText.caption.copyWith(
                  color: AppColors.textSecondary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Icon(
                Icons.expand_more_rounded,
                size: 16,
                color: AppColors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
