part of 'player_screen.dart';

enum _StudioTab { sources, quality, audio, subtitles, speed, more }

/// Akatsuki Studio player overlay: keeps the existing center play/pause and
/// wavy/normal seekbar while placing all tools (Sources, Quality, Audio,
/// Subtitles, Speed, Picture/Enhance/Playback) in a draggable side dock that
/// snaps left or right and remembers the last-used side.
class _StudioControlsOverlay extends StatefulWidget {
  const _StudioControlsOverlay({
    required this.controller,
    required this.state,
    required this.visible,
    required this.showTitle,
    required this.duration,
    required this.zoomLabel,
    required this.onDurationChanged,
    required this.onInteract,
    required this.onRotate,
    required this.onBack,
    required this.onLock,
    required this.onZoom,
    required this.onPrev,
    required this.onNext,
    required this.megaSkipEnabled,
    required this.megaSkipSeconds,
    required this.onMegaSkip,
    this.onEpisodes,
    this.onMinimize,
    this.onPip,
    this.onSetFitIndex,
    this.onOpenSubtitles,
    this.fitIndex = 0,
  });

  final PlayerCubit controller;
  final PlayerState state;
  final bool visible;
  final String? showTitle;
  final Duration duration;
  final String zoomLabel;
  final ValueChanged<Duration> onDurationChanged;
  final VoidCallback onInteract;
  final VoidCallback onRotate;
  final VoidCallback onBack;
  final VoidCallback onLock;
  final VoidCallback onZoom;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;
  final bool megaSkipEnabled;
  final int megaSkipSeconds;
  final VoidCallback onMegaSkip;
  final VoidCallback? onEpisodes;
  final VoidCallback? onMinimize;
  final VoidCallback? onPip;
  final ValueChanged<int>? onSetFitIndex;
  final VoidCallback? onOpenSubtitles;
  final int fitIndex;

  @override
  State<_StudioControlsOverlay> createState() => _StudioControlsOverlayState();
}

class _StudioControlsOverlayState extends State<_StudioControlsOverlay> {
  late bool _dockRight = sl<PlaybackPrefs>().studioSideRight;
  late double _dockY = sl<PlaybackPrefs>().studioDockY;
  bool _dockCollapsed = true;
  double _dragOffsetX = 0;
  double _dragOffsetY = 0;
  _StudioTab? _openTab;
  int _zoomPct = 100;
  late String _enhance = sl<PlaybackPrefs>().studioEnhancePreset;
  bool _statsOn = false;

  void _openDrawer(_StudioTab tab) {
    widget.onInteract();
    setState(() => _openTab = tab);
  }

  void _closeDrawer() {
    widget.onInteract();
    setState(() => _openTab = null);
  }

  Future<void> _applyEnhance(String preset) async {
    setState(() => _enhance = preset);
    await sl<PlaybackPrefs>().setStudioEnhancePreset(preset);
    final c = widget.controller;
    switch (preset) {
      case 'vivid':
        await c.setMpvProperty('brightness', '2');
        await c.setMpvProperty('contrast', '12');
        await c.setMpvProperty('saturation', '22');
        await c.setMpvProperty('gamma', '2');
      case 'bright':
        await c.setMpvProperty('brightness', '10');
        await c.setMpvProperty('contrast', '8');
        await c.setMpvProperty('saturation', '6');
        await c.setMpvProperty('gamma', '8');
      default:
        await c.setMpvProperty('brightness', '0');
        await c.setMpvProperty('contrast', '0');
        await c.setMpvProperty('saturation', '0');
        await c.setMpvProperty('gamma', '0');
    }
  }

  Future<void> _setZoomPct(int next) async {
    final clamped = next.clamp(75, 160);
    setState(() => _zoomPct = clamped);
    final zoomVal = ((clamped - 100) / 100.0).toStringAsFixed(2);
    await widget.controller.setMpvProperty('video-zoom', zoomVal);
  }

  String _endsAtLabel(Duration pos, Duration dur, double rate) {
    if (dur <= Duration.zero || pos >= dur) return '';
    final remainingSec =
        ((dur - pos).inSeconds / (rate <= 0 ? 1.0 : rate)).round();
    final end = DateTime.now().add(Duration(seconds: remainingSec));
    final h12 = end.hour % 12 == 0 ? 12 : end.hour % 12;
    final mm = end.minute.toString().padLeft(2, '0');
    final ampm = end.hour >= 12 ? 'PM' : 'AM';
    return 'Ends $h12:$mm $ampm';
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final ep = c.currentEpisode;
    final epNum = ep?.number?.toInt();
    final showTitle = widget.showTitle ?? '';
    final title = showTitle.isNotEmpty ? showTitle : (ep?.title ?? '');
    final activeLabel = c.state.active?.label ?? '';
    final subtitle = activeLabel.isNotEmpty
        ? activeLabel
        : (epNum != null ? 'Episode $epNum' : (ep?.title ?? ''));
    final hasNext = c.hasPlayableNext;
    final multiEpisode = c.episodes.length > 1;
    final size = MediaQuery.sizeOf(context);

    return Stack(
      fit: StackFit.expand,
      children: [
        // Top & bottom subtle scrims.
        const Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 110,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x66000000), Color(0x00000000)],
                ),
              ),
            ),
          ),
        ),
        const Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          height: 165,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [Color(0x8C000000), Color(0x00000000)],
                ),
              ),
            ),
          ),
        ),

        // Top bar (back, minimize, title + source/episode subtitle).
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            left: false,
            right: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Row(
                children: [
                  _circleBtn(
                    icon: Icons.arrow_back_rounded,
                    tooltip: context.l10n.back,
                    onTap: widget.onBack,
                  ),
                  if (widget.onMinimize != null) ...[
                    const SizedBox(width: 8),
                    _circleBtn(
                      icon: Icons.keyboard_arrow_down_rounded,
                      tooltip: 'Minimize',
                      onTap: widget.onMinimize!,
                    ),
                  ],
                  const SizedBox(width: 12),
                  Expanded(
                    child: IgnorePointer(
                      child: _ShowAfterFirstFrame(
                        controller: c,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.body.copyWith(
                                color: Colors.white,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.2,
                                shadows: const [
                                  Shadow(
                                    color: Color(0x99000000),
                                    blurRadius: 6,
                                  ),
                                ],
                              ),
                            ),
                            if (subtitle.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 1),
                                child: Text(
                                  subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppText.caption.copyWith(
                                    color: Colors.white70,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w500,
                                    letterSpacing: 0.15,
                                    shadows: const [
                                      Shadow(
                                        color: Color(0x88000000),
                                        blurRadius: 4,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),

        // Center Play/Pause + Previous/Next (kept like the existing design).
        Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (multiEpisode) ...[
                _TransportButton(
                  icon: Icons.skip_previous_rounded,
                  label: 'Previous',
                  onTap: widget.onPrev,
                ),
                const SizedBox(width: 24),
              ],
              StreamBuilder<int?>(
                stream: c.player.stream.width,
                initialData: c.player.state.width,
                builder: (context, frame) {
                  return StreamBuilder<bool>(
                    stream: c.player.stream.buffering,
                    builder: (context, bSnap) {
                      final buffering = bSnap.data ?? c.player.state.buffering;
                      if (buffering) {
                        if ((frame.data ?? 0) <= 0) {
                          return const SizedBox(width: 58, height: 58);
                        }
                        return const SizedBox(
                          width: 58,
                          height: 58,
                          child: Center(
                            child: SizedBox(
                              width: 32,
                              height: 32,
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 3,
                              ),
                            ),
                          ),
                        );
                      }
                      return StreamBuilder<bool>(
                        stream: c.player.stream.playing,
                        builder: (context, snap) {
                          final playing = snap.data ?? c.player.state.playing;
                          return _AnimatedPlayPause(
                            playing: playing,
                            onTap: () {
                              c.togglePlay();
                              widget.onInteract();
                            },
                          );
                        },
                      );
                    },
                  );
                },
              ),
              if (multiEpisode) ...[
                const SizedBox(width: 24),
                _TransportButton(
                  icon: Icons.skip_next_rounded,
                  label: context.l10n.nextEpisode2,
                  onTap: hasNext
                      ? () {
                          c.playNext();
                          widget.onInteract();
                        }
                      : null,
                ),
              ],
            ],
          ),
        ),

        // Optional live stats readout when enabled in More → Stats.
        if (_statsOn)
          Positioned(
            top: 66,
            left: _dockRight ? 24 : null,
            right: _dockRight ? null : 24,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xB3000000),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white12),
                ),
                child: Text(
                  '${c.player.state.width ?? 0}×${c.player.state.height ?? 0} · '
                  '${c.player.state.rate}× · ${c.decoderMode.toUpperCase()}',
                  style: AppText.caption.copyWith(color: Colors.white70),
                ),
              ),
            ),
          ),

        // Bottom: existing wavy/normal seekbar + Ends at time.
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            top: false,
            left: false,
            right: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(28, 0, 28, 12),
              child: StreamBuilder<Duration>(
                stream: c.player.stream.duration,
                initialData: c.player.state.duration,
                builder: (context, snap) {
                  final d = snap.data ?? widget.duration;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (d > Duration.zero) widget.onDurationChanged(d);
                  });
                  final effDur = d > Duration.zero ? d : widget.duration;
                  final ends = _endsAtLabel(
                    c.player.state.position,
                    effDur,
                    c.player.state.rate,
                  );
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TickerMode(
                        enabled: widget.visible,
                        child: PlayerSeekBar(
                          controller: c,
                          duration: effDur,
                          onInteract: widget.onInteract,
                          trailing: widget.megaSkipEnabled
                              ? _MegaSkipPill(
                                  seconds: widget.megaSkipSeconds,
                                  onTap: widget.onMegaSkip,
                                )
                              : null,
                        ),
                      ),
                      if (ends.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            ends,
                            style: AppText.caption.copyWith(
                              color: Colors.white70,
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),

        // Draggable Side Pill Dock + collapse/expand arrow (moves up/down & snaps left/right).
        if (_openTab == null)
          AnimatedPositioned(
            duration: (_dragOffsetX != 0 || _dragOffsetY != 0)
                ? Duration.zero
                : const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            top: 8,
            bottom: 16,
            right: _dockRight
                ? (12 - _dragOffsetX).clamp(6.0, size.width - 76)
                : null,
            left: !_dockRight
                ? (12 + _dragOffsetX).clamp(6.0, size.width - 76)
                : null,
            child: Align(
              alignment: Alignment(
                0,
                (_dockY + (_dragOffsetY / ((size.height - 60).clamp(120.0, 900.0) / 2)))
                    .clamp(-1.0, 1.0),
              ),
              child: GestureDetector(
                onPanUpdate: (d) {
                  widget.onInteract();
                  setState(() {
                    _dragOffsetX += d.delta.dx;
                    _dragOffsetY += d.delta.dy;
                  });
                },
                onPanEnd: (_) {
                  final threshold = size.width * 0.25;
                  final nextRight = _dockRight
                      ? _dragOffsetX > -threshold
                      : _dragOffsetX > threshold;
                  final trackH = (size.height - 60).clamp(120.0, 900.0) / 2;
                  final nextY = (_dockY + (_dragOffsetY / trackH)).clamp(-1.0, 1.0);
                  setState(() {
                    _dockRight = nextRight;
                    _dockY = nextY;
                    _dragOffsetX = 0;
                    _dragOffsetY = 0;
                  });
                  unawaited(sl<PlaybackPrefs>().setStudioSideRight(nextRight));
                  unawaited(sl<PlaybackPrefs>().setStudioDockY(nextY));
                },
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_dockRight) _dockArrowBtn(),
                    if (!_dockCollapsed) ...[
                      if (_dockRight) const SizedBox(width: 6),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Material(
                            color: const Color(0xCC121216),
                            shape: const CircleBorder(),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: widget.onLock,
                              child: Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.white12),
                                ),
                                child: const Icon(
                                  Icons.lock_outline_rounded,
                                  color: Colors.white,
                                  size: 24,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Container(
                            width: 50,
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            decoration: BoxDecoration(
                              color: const Color(0xD9121216),
                              borderRadius: BorderRadius.circular(26),
                              border: Border.all(color: Colors.white12),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: _buildSideDockButtons(),
                            ),
                          ),
                        ],
                      ),
                      if (!_dockRight) const SizedBox(width: 6),
                    ],
                    if (!_dockRight) _dockArrowBtn(),
                  ],
                ),
              ),
            ),
          ),

        // Side Panel Drawer (Sources, Quality, Audio, Subtitles, Speed, More).
        if (_openTab != null) ...[
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _closeDrawer,
              child: const ColoredBox(color: Color(0x55000000)),
            ),
          ),
          Positioned(
            top: 0,
            bottom: 0,
            right: _dockRight ? 0 : null,
            left: !_dockRight ? 0 : null,
            width: math.min(size.width * 0.62, 460),
            child: _StudioSideDrawer(
              tab: _openTab!,
              dockRight: _dockRight,
              controller: c,
              fitIndex: widget.fitIndex,
              zoomPct: _zoomPct,
              enhance: _enhance,
              statsOn: _statsOn,
              endsAt: _endsAtLabel(
                c.player.state.position,
                widget.duration,
                c.player.state.rate,
              ),
              onSelectTab: (t) {
                widget.onInteract();
                setState(() => _openTab = t);
              },
              onSetFitIndex: (idx) {
                widget.onSetFitIndex?.call(idx);
                setState(() {});
              },
              onZoomDelta: (delta) => _setZoomPct(_zoomPct + delta),
              onSelectEnhance: _applyEnhance,
              onToggleStats: () => setState(() => _statsOn = !_statsOn),
              onPip: widget.onPip,
              onRotate: widget.onRotate,
              onOpenSubtitles: widget.onOpenSubtitles,
              onClose: _closeDrawer,
            ),
          ),
        ],
      ],
    );
  }

  Widget _dockArrowBtn() {
    final pointInward = _dockRight ? !_dockCollapsed : _dockCollapsed;
    return Material(
      color: const Color(0xCC121216),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          widget.onInteract();
          setState(() => _dockCollapsed = !_dockCollapsed);
        },
        child: Container(
          width: 26,
          height: 42,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white12),
          ),
          child: Icon(
            pointInward
                ? Icons.chevron_right_rounded
                : Icons.chevron_left_rounded,
            color: Colors.white,
            size: 18,
          ),
        ),
      ),
    );
  }

  List<Widget> _buildSideDockButtons() {
    final ids = sl<PlaybackPrefs>().studioSideDock;
    final out = <Widget>[];
    for (final id in ids) {
      switch (id) {
        case 'subtitles':
          out.add(
            _dockAction(
              label: 'CC',
              tooltip: 'Subtitles',
              onTap: () => _openDrawer(_StudioTab.subtitles),
            ),
          );
        case 'audio':
          out.add(
            _dockIcon(
              icon: Icons.graphic_eq_rounded,
              tooltip: 'Audio',
              onTap: () => _openDrawer(_StudioTab.audio),
            ),
          );
        case 'sources':
          out.add(
            _dockIcon(
              icon: Icons.layers_outlined,
              tooltip: 'Sources',
              onTap: () => _openDrawer(_StudioTab.sources),
            ),
          );
        case 'quality':
          out.add(
            _dockIcon(
              icon: Icons.hd_outlined,
              tooltip: 'Quality',
              onTap: () => _openDrawer(_StudioTab.quality),
            ),
          );
        case 'speed':
          out.add(
            _dockIcon(
              icon: Icons.speed_rounded,
              tooltip: 'Speed',
              onTap: () => _openDrawer(_StudioTab.speed),
            ),
          );
        case 'episodes':
          if (widget.onEpisodes != null) {
            out.add(
              _dockIcon(
                icon: Icons.playlist_play_rounded,
                tooltip: 'Episodes',
                onTap: () {
                  widget.onInteract();
                  widget.onEpisodes!();
                },
              ),
            );
          }
        case 'rotate':
          out.add(
            _dockIcon(
              icon: Icons.stay_current_portrait_rounded,
              tooltip: 'Rotate / Fit',
              onTap: widget.onRotate,
            ),
          );
        case 'pip':
          if (widget.onPip != null) {
            out.add(
              _dockAction(
                label: 'PiP',
                tooltip: 'Picture in picture',
                onTap: widget.onPip!,
              ),
            );
          }
        case 'more':
          out.add(
            _dockIcon(
              icon: Icons.tune_rounded,
              tooltip: 'Picture & More',
              onTap: () => _openDrawer(_StudioTab.more),
            ),
          );
      }
    }
    if (out.isEmpty) {
      out.add(
        _dockIcon(
          icon: Icons.tune_rounded,
          tooltip: 'More',
          onTap: () => _openDrawer(_StudioTab.more),
        ),
      );
    }
    return out;
  }

  Widget _circleBtn({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Material(
      color: const Color(0x88141418),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () {
          widget.onInteract();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Icon(icon, color: Colors.white, size: 22),
        ),
      ),
    );
  }

  Widget _dockIcon({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
        child: Icon(icon, color: Colors.white, size: 21),
      ),
    );
  }

  Widget _dockAction({
    required String label,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        child: Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _StudioSideDrawer extends StatelessWidget {
  const _StudioSideDrawer({
    required this.tab,
    required this.dockRight,
    required this.controller,
    required this.fitIndex,
    required this.zoomPct,
    required this.enhance,
    required this.statsOn,
    required this.endsAt,
    required this.onSelectTab,
    required this.onSetFitIndex,
    required this.onZoomDelta,
    required this.onSelectEnhance,
    required this.onToggleStats,
    required this.onRotate,
    required this.onClose,
    this.onOpenSubtitles,
    this.onPip,
  });

  final _StudioTab tab;
  final bool dockRight;
  final PlayerCubit controller;
  final int fitIndex;
  final int zoomPct;
  final String enhance;
  final bool statsOn;
  final String endsAt;
  final ValueChanged<_StudioTab> onSelectTab;
  final ValueChanged<int> onSetFitIndex;
  final ValueChanged<int> onZoomDelta;
  final ValueChanged<String> onSelectEnhance;
  final VoidCallback onToggleStats;
  final VoidCallback onRotate;
  final VoidCallback onClose;
  final VoidCallback? onOpenSubtitles;
  final VoidCallback? onPip;

  @override
  Widget build(BuildContext context) {
    final rail = Container(
      width: 56,
      decoration: BoxDecoration(
        color: const Color(0xCC0D0D12),
        border: Border(
          right: dockRight
              ? const BorderSide(color: Colors.white10)
              : BorderSide.none,
          left: !dockRight
              ? const BorderSide(color: Colors.white10)
              : BorderSide.none,
        ),
      ),
      child: SafeArea(
        left: !dockRight,
        right: false,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _railBtn(Icons.layers_outlined, _StudioTab.sources),
            _railBtn(Icons.hd_outlined, _StudioTab.quality),
            _railBtn(Icons.graphic_eq_rounded, _StudioTab.audio),
            _railBtn(Icons.closed_caption_outlined, _StudioTab.subtitles),
            _railBtn(Icons.speed_rounded, _StudioTab.speed),
            _railBtn(Icons.more_vert_rounded, _StudioTab.more),
          ],
        ),
      ),
    );

    final body = Expanded(
      child: SafeArea(
        left: false,
        right: dockRight,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _titleFor(tab),
                      style: AppText.body.copyWith(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                  IconButton(
                    iconSize: 20,
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(
                      Icons.close_rounded,
                      color: Colors.white70,
                    ),
                    onPressed: onClose,
                  ),
                ],
              ),
              const Divider(color: Colors.white10, height: 12),
              Expanded(child: _buildBody(context)),
            ],
          ),
        ),
      ),
    );

    return Material(
      color: const Color(0xF0121218),
      child: Row(
        children: dockRight ? [rail, body] : [body, rail],
      ),
    );
  }

  Widget _railBtn(IconData icon, _StudioTab t) {
    final selected = tab == t;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () => onSelectTab(t),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: selected ? AppColors.accent : Colors.transparent,
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: AppColors.accent.withValues(alpha: 0.35),
                      blurRadius: 10,
                    ),
                  ]
                : null,
          ),
          child: Icon(
            icon,
            color: selected ? Colors.white : Colors.white70,
            size: 21,
          ),
        ),
      ),
    );
  }

  String _titleFor(_StudioTab t) => switch (t) {
    _StudioTab.sources => 'Sources',
    _StudioTab.quality => 'Quality',
    _StudioTab.audio => 'Audio',
    _StudioTab.subtitles => 'Subtitles',
    _StudioTab.speed => 'Speed',
    _StudioTab.more => 'More',
  };

  Widget _buildBody(BuildContext context) {
    return switch (tab) {
      _StudioTab.sources => _sourcesTab(),
      _StudioTab.quality => _qualityTab(),
      _StudioTab.audio => _audioTab(),
      _StudioTab.subtitles => _subtitlesTab(),
      _StudioTab.speed => _speedTab(),
      _StudioTab.more => _moreTab(context),
    };
  }

  Widget _sourcesTab() {
    final seenUrls = <String>{};
    final sources = [
      for (final s in controller.state.sources)
        if (seenUrls.add(s.url)) s,
    ];
    final active = controller.state.active;
    if (sources.isEmpty) {
      return const Center(
        child: Text(
          'No alternate sources',
          style: TextStyle(color: Colors.white54),
        ),
      );
    }
    return ListView.separated(
      itemCount: sources.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final s = sources[i];
        final isSel = active?.url == s.url;
        return _optionCard(
          selected: isSel,
          leading: Text(
            '${i + 1}',
            style: TextStyle(
              color: isSel ? AppColors.accent : Colors.white54,
              fontWeight: FontWeight.w700,
            ),
          ),
          title: s.label ?? 'Source ${i + 1}',
          subtitle: Uri.tryParse(s.url)?.host ?? '',
          trailing: s.quality?.isNotEmpty == true ? s.quality! : null,
          onTap: () {
            controller.switchSource(s);
            onClose();
          },
        );
      },
    );
  }

  Widget _qualityTab() {
    final hlsVariants = controller.state.qualities;
    if (hlsVariants.isNotEmpty) {
      final seenQ = <String>{};
      final uniqueVariants = [
        for (final v in hlsVariants)
          if (seenQ.add(v.quality.trim().toLowerCase())) v,
      ];
      final activeQ = controller.state.activeQuality;
      return ListView(
        children: [
          _optionCard(
            selected: activeQ == null,
            title: 'Auto (adaptive)',
            subtitle: 'Automatically adjusts to your connection',
            onTap: () {
              controller.selectQuality(null);
              onClose();
            },
          ),
          const SizedBox(height: 8),
          for (final v in uniqueVariants) ...[
            _optionCard(
              selected: activeQ?.url == v.url,
              title: v.quality,
              subtitle: v.bandwidth > 0
                  ? '${(v.bandwidth / 1000000).toStringAsFixed(1)} Mbps'
                  : 'HLS stream',
              onTap: () {
                controller.selectQuality(v);
                onClose();
              },
            ),
            const SizedBox(height: 8),
          ],
        ],
      );
    }

    final seenQuality = <String>{};
    final sources = [
      for (final s in controller.state.sources)
        if ((s.quality ?? '').trim().isNotEmpty &&
            seenQuality.add(s.quality!.trim().toLowerCase()))
          s,
    ];
    final active = controller.state.active;
    return ListView(
      children: [
        _optionCard(
          selected: active == null || sources.length <= 1,
          title: 'Auto (adaptive)',
          subtitle: 'Automatically adjusts to your connection',
          onTap: onClose,
        ),
        const SizedBox(height: 8),
        for (final s in sources) ...[
          _optionCard(
            selected: active?.url == s.url,
            title: s.quality!,
            subtitle: s.label ?? '',
            onTap: () {
              controller.switchSource(s);
              onClose();
            },
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _audioTab() {
    final tracks = controller.player.state.tracks.audio;
    final current = controller.player.state.track.audio;
    return ListView(
      children: [
        _optionCard(
          selected: current.id == 'auto',
          title: 'Default (adaptive)',
          subtitle: 'Use the track this stream marks as default',
          onTap: () {
            controller.player.setAudioTrack(AudioTrack.auto());
            onClose();
          },
        ),
        const SizedBox(height: 8),
        for (final t in tracks)
          if (t.id != 'auto' && t.id != 'no') ...[
            _optionCard(
              selected: current.id == t.id,
              title: t.title?.isNotEmpty == true
                  ? t.title!
                  : (t.language ?? 'Track ${t.id}'),
              subtitle: t.language ?? 'Audio',
              trailing: 'Stereo',
              onTap: () {
                controller.player.setAudioTrack(t);
                onClose();
              },
            ),
            const SizedBox(height: 8),
          ],
      ],
    );
  }

  Widget _subtitlesTab() {
    final tracks = controller.player.state.tracks.subtitle;
    final current = controller.player.state.track.subtitle;
    final captionsOn = current.id != 'no';
    return ListView(
      children: [
        if (onOpenSubtitles != null) ...[
          _optionCard(
            selected: false,
            title: 'Subtitle settings & auto-translate',
            subtitle: 'Default language, auto-translate, OpenSubtitles & style',
            trailing: '→',
            onTap: () {
              onClose();
              onOpenSubtitles!();
            },
          ),
          const SizedBox(height: 10),
        ],
        _optionCard(
          selected: !captionsOn,
          title: 'Off',
          subtitle: 'Hide subtitles',
          onTap: () {
            controller.player.setSubtitleTrack(SubtitleTrack.no());
            onClose();
          },
        ),
        const SizedBox(height: 8),
        for (final t in tracks)
          if (t.id != 'no' && t.id != 'auto') ...[
            _optionCard(
              selected: current.id == t.id,
              title: t.title?.isNotEmpty == true
                  ? t.title!
                  : (t.language ?? 'Subtitle ${t.id}'),
              subtitle: t.language ?? 'Subtitles',
              onTap: () {
                controller.player.setSubtitleTrack(t);
                onClose();
              },
            ),
            const SizedBox(height: 8),
          ],
      ],
    );
  }

  Widget _speedTab() {
    final rate = controller.player.state.rate;
    const speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];
    return ListView(
      children: [
        Row(
          children: [
            Text(
              '${rate == rate.roundToDouble() ? rate.toInt() : rate}×',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 28,
                fontWeight: FontWeight.w800,
              ),
            ),
            const Spacer(),
            if (endsAt.isNotEmpty)
              Text(
                endsAt,
                style: AppText.caption.copyWith(color: Colors.white70),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final s in speeds)
              ChoiceChip(
                label: Text('${s == s.roundToDouble() ? s.toInt() : s}×'),
                selected: (rate - s).abs() < 0.01,
                selectedColor: AppColors.accent,
                backgroundColor: const Color(0xFF22222A),
                labelStyle: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
                onSelected: (_) {
                  controller.setRate(s);
                  onClose();
                },
              ),
          ],
        ),
      ],
    );
  }

  Widget _moreTab(BuildContext context) {
    final captionsOn = controller.player.state.track.subtitle.id != 'no';
    return ListView(
      children: [
        Text(
          'PICTURE',
          style: AppText.overline.copyWith(color: Colors.white54),
        ),
        const SizedBox(height: 8),
        Text(
          'Aspect ratio',
          style: AppText.body.copyWith(
            color: Colors.white,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (final (idx, label) in [(0, 'Fit'), (1, 'Fill'), (2, 'Crop')])
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: idx == 2 ? 0 : 8),
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      backgroundColor: fitIndex == idx
                          ? AppColors.accent.withValues(alpha: 0.25)
                          : const Color(0xFF1E1E26),
                      side: BorderSide(
                        color: fitIndex == idx
                            ? AppColors.accent
                            : Colors.white12,
                      ),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () => onSetFitIndex(idx),
                    child: Text(label),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Zoom',
                    style: AppText.body.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    'Crop black bars or shrink picture',
                    style: AppText.caption.copyWith(color: Colors.white54),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: () => onZoomDelta(-5),
              icon: const Icon(Icons.remove_circle_outline, color: Colors.white),
            ),
            Text(
              '$zoomPct%',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
            IconButton(
              onPressed: () => onZoomDelta(5),
              icon: const Icon(Icons.add_circle_outline, color: Colors.white),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          'VIDEO ENHANCE',
          style: AppText.overline.copyWith(color: Colors.white54),
        ),
        const SizedBox(height: 8),
        _optionCard(
          selected: enhance == 'natural',
          title: 'Natural',
          subtitle: 'Nothing applied — picture as sent',
          onTap: () => onSelectEnhance('natural'),
        ),
        const SizedBox(height: 8),
        _optionCard(
          selected: enhance == 'vivid',
          title: 'Vivid',
          subtitle: 'Bright, punchy, high-saturation animation',
          onTap: () => onSelectEnhance('vivid'),
        ),
        const SizedBox(height: 8),
        _optionCard(
          selected: enhance == 'bright',
          title: 'Bright',
          subtitle: 'Lifts picture in a bright room',
          onTap: () => onSelectEnhance('bright'),
        ),
        const SizedBox(height: 14),
        Text(
          'PLAYBACK',
          style: AppText.overline.copyWith(color: Colors.white54),
        ),
        const SizedBox(height: 8),
        _optionCard(
          selected: captionsOn,
          title: 'Captions',
          subtitle: captionsOn ? 'On' : 'Off',
          trailing: captionsOn ? 'On' : 'Off',
          onTap: () {
            if (captionsOn) {
              controller.player.setSubtitleTrack(SubtitleTrack.no());
            } else {
              final tracks = controller.player.state.tracks.subtitle
                  .where((t) => t.id != 'no' && t.id != 'auto')
                  .toList();
              if (tracks.isNotEmpty) {
                controller.player.setSubtitleTrack(tracks.first);
              }
            }
            onClose();
          },
        ),
        if (onPip != null) ...[
          const SizedBox(height: 8),
          _optionCard(
            selected: false,
            title: 'Picture in picture',
            subtitle: 'Pop video out over other apps',
            trailing: '→',
            onTap: () {
              onClose();
              onPip!();
            },
          ),
        ],
        const SizedBox(height: 8),
        _optionCard(
          selected: false,
          title: 'Rotate',
          subtitle: 'Cycle screen orientation',
          trailing: '→',
          onTap: onRotate,
        ),
        const SizedBox(height: 8),
        _optionCard(
          selected: statsOn,
          title: 'Stats',
          subtitle: 'Resolution, speed & decoder readout',
          trailing: statsOn ? 'On' : 'Off',
          onTap: onToggleStats,
        ),
        const SizedBox(height: 8),
        _optionCard(
          selected: false,
          title: 'Decoder',
          subtitle: 'Current: ${controller.decoderMode.toUpperCase()}',
          trailing: '→',
          onTap: () => _showDecoderPicker(context),
        ),
      ],
    );
  }

  Future<void> _showDecoderPicker(BuildContext context) async {
    const modes = [
      ('auto', 'Best (auto)', 'Hardware first, switches automatically if needed'),
      ('copy', 'Hardware only', 'Prefer device hardware decoder'),
      ('sw', 'Software only', 'Prefer CPU decoding for tricky streams'),
    ];
    final current = controller.decoderMode;
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: AppColors.hairline),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.memory_rounded, color: AppColors.accent, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Video decoder',
                        style: AppText.body.copyWith(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: const Icon(
                        Icons.close_rounded,
                        color: AppColors.textSecondary,
                        size: 20,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                for (final (mode, title, sub) in modes) ...[
                  _optionCard(
                    selected: current == mode,
                    title: title,
                    subtitle: sub,
                    onTap: () {
                      controller.setDecoder(mode);
                      Navigator.of(ctx).pop();
                      onClose();
                    },
                  ),
                  const SizedBox(height: 8),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _optionCard({
    required bool selected,
    required String title,
    required String subtitle,
    Widget? leading,
    String? trailing,
    required VoidCallback onTap,
  }) {
    return Material(
      color: selected
          ? AppColors.accent.withValues(alpha: 0.16)
          : const Color(0xFF1D1D24),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? AppColors.accent : Colors.white10,
            ),
          ),
          child: Row(
            children: [
              if (leading != null) ...[
                leading,
                const SizedBox(width: 10),
              ] else ...[
                Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: selected ? AppColors.accent : Colors.white38,
                  size: 17,
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.body.copyWith(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (subtitle.isNotEmpty)
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.caption.copyWith(
                          color: Colors.white60,
                          fontSize: 11,
                        ),
                      ),
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white10,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    trailing,
                    style: AppText.caption.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
