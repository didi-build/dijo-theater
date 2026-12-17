part of 'profiles_page.dart';

// TV, Sunset glass: Who's watching? as locked on the design canvas (boards "Profiles-2",
// "Profile-new-save" and "Profile-skip", Didi 2026-12-16/17). The profiles' doodle faces in a
// row, centred under the title, then Guest (for visitors) and Add profile. Unfocused tiles are
// dimmed; the focused one is full strength with the soft warm glow, and its face plays its
// animation once (the first focused one as the screen opens). Add profile makes the new profile
// right there in the row: a random face (shuffle on it), a name box, Save and Cancel; on Save the
// new profile slides level into place before Guest while the row makes room. With only one
// profile, a bar at the bottom asks once whether to skip the screen next time.
//
// Drawn on the 1280 x 720 board; every size scales with the screen's short side ([lockedU]).

/// Who's watching? in the locked look: on TV, in Sunset glass, with the new screens on.
bool get lockedPickerLook => tvLook && VyseColors.sunset && AppSettings.slimBar.value;

/// Whether Who's watching? opens as the app does: in the locked look always (Didi), unless the
/// person chose to skip it; in the old look only with two profiles or more.
bool get askAtStart => lockedPickerLook ? Profiles.ask.value : Profiles.askNow;

/// The board's tile: a 156 round and its name; the row's tiles are 200 apart.
const _round = 156.0, _pitch = 200.0;

/// The save transition's spring (the board's cubic-bezier(.34,1.56,.64,1)).
const _spring = Cubic(.34, 1.56, .64, 1);

/// The doodle line icons, on a 24 board: Guest's person, Add's plus, the face's shuffle.
const _personIcon = 'M15.6 9a3.6 3.6 0 1 0-7.2 0a3.6 3.6 0 1 0 7.2 0M5 20c1.2-3.6 4-5.4 7-5.4s5.8 1.8 7 5.4';
const _plusIcon = 'M12 5v14M5 12h14';
const _shuffleIcon = 'M4 7h4l8 10h4M4 17h4l2.5-3M13.5 10L16 7h4M18 5l2 2-2 2M18 15l2 2-2 2';

/// What a place in the row holds.
enum _Kind { profile, guest, add, making }

class _Spot {
  const _Spot(this.key, this.kind, [this.profile]);
  final String key;
  final _Kind kind;
  final Profile? profile;
}

class _LockedPickerState extends _WhoIsWatchingPageState with TickerProviderStateMixin {
  _LockedPickerState() : super._();

  /// Making a new profile in the row (Add profile pressed), and what it is so far.
  bool _making = false;
  bool _saving = false;
  int _newFace = 0, _newColor = 0;
  final _name = TextEditingController();
  final _nameFocus = FocusNode(debugLabel: "Who's watching: the new profile's name");
  final _saveFocus = FocusNode(debugLabel: "Who's watching: Save");
  final _addFocus = FocusNode(debugLabel: "Who's watching: Add profile");

  /// The profile just made: its tile keeps the making tile's place in the row's animation.
  String? _madeId;

  /// The tile focused now (its face plays once as it gets focus).
  String? _focused;

  /// A tile whose face doesn't play as it next gets focus: the profile just made, whose face was
  /// already made in front of you.
  String? _quiet;

  /// Add profile coming back after a save: fades and grows in at the end.
  late final _addIn = AnimationController(vsync: this, duration: const Duration(milliseconds: 480), value: 1);

  /// The one-profile question, while it shows.
  late bool _askSkip = widget.atStart && !Profiles.skipOffered.value && Profiles.list.value.length <= 1;

  @override
  void dispose() {
    _name.dispose();
    _nameFocus.dispose();
    _saveFocus.dispose();
    _addFocus.dispose();
    _addIn.dispose();
    super.dispose();
  }

  // ───────── Making a profile ─────────

  /// Add profile: the tile becomes the new profile, a face and colour picked at random (a
  /// colour no one has yet, while there is one).
  void _startMaking() {
    if (_switching != null || _saving) return;
    final r = math.Random();
    final taken = {for (final p in _rowProfiles) p.doodleColor};
    final free = [for (var i = 0; i < doodleColors.length; i++) if (!taken.contains(i)) i];
    setState(() {
      _making = true;
      _name.clear();
      _newFace = r.nextInt(doodleFaceNames.length);
      _newColor = free.isEmpty ? r.nextInt(doodleColors.length) : free[r.nextInt(free.length)];
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _nameFocus.canRequestFocus) Dpad.giveFocus(_nameFocus);
    });
  }

  /// Another face for the new profile.
  void _shuffle() => setState(() => _newFace = (_newFace + 1 + math.Random().nextInt(doodleFaceNames.length - 1)) % doodleFaceNames.length);

  void _cancelMaking() {
    if (_saving) return;
    setState(() => _making = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _addFocus.canRequestFocus) Dpad.giveFocus(_addFocus);
    });
  }

  /// Save: the name box and buttons fade, then the new profile slides level into its place
  /// before Guest while the others make room, and Add profile comes back at the end.
  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    await Future<void>.delayed(const Duration(milliseconds: 240));
    final keys = {for (final k in AppSettings.keys) if (!k.startsWith('profile.')) k};
    final made = await Profiles.add(_name.text, color: _newColor, face: _newFace, settingKeys: keys, youName: _youName);
    if (!mounted) return;
    setState(() {
      _making = false;
      _saving = false;
      _madeId = made?.id;
      _askSkip = false;
      // (lit as it lands, the way the board has it, its face at rest)
      _focused = _quiet = 'made';
    });
    _addIn.value = 0;
    Future<void>.delayed(const Duration(milliseconds: 400), () {
      if (mounted) _addIn.forward();
    });
    // (on purpose: the D-pad's own fix for a vanished control would pick Save's neighbour)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final made = _madeFocus;
      if (mounted && made != null && made.canRequestFocus) Dpad.giveFocus(made);
    });
  }

  FocusNode? _madeFocus;

  // ───────── Picking ─────────

  /// The profiles in the row: before a second one is made, just "you".
  List<Profile> get _rowProfiles {
    final l = Profiles.list.value;
    return l.isNotEmpty ? l : [Profile(id: '', name: _youName, color: Profiles.you.color, face: Profiles.you.face)];
  }

  Future<void> _pickGuest() async {
    if (_switching != null) return;
    if (Profiles.active.value == Profiles.guestId) return _goOn();
    try {
      await _switchTo(Profiles.guest);
    } catch (e) {
      debugPrint('Profiles: switching to Guest: $e');
      if (mounted) setState(() => _switching = null);
      return;
    }
    if (mounted) _home();
  }

  Future<void> _answerSkip(bool skip) async {
    setState(() => _askSkip = false);
    await Profiles.answerSkip(skip: skip);
  }

  List<_Spot> get _spots {
    final more = Profiles.list.value.length < Profiles.most;
    return [
      for (final p in _rowProfiles) _Spot(p.id == _madeId ? 'made' : 'p:${p.id}', _Kind.profile, p),
      const _Spot('guest', _Kind.guest),
      if (_making) const _Spot('made', _Kind.making) else if (more) const _Spot('add', _Kind.add),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final size = MediaQuery.sizeOf(context);
    // (the board, centred on the screen)
    final top = (size.height - 720 * u) / 2;
    return CallbackShortcuts(
      bindings: backBindings(() {
        if (_switching != null) return;
        _making ? _cancelMaking() : _goOn();
      }),
      child: PageGround(
        material: false,
        cover: sunsetGlass,
        child: Material(
          type: MaterialType.transparency,
          child: DefaultTextStyle(
            style: TextStyle(fontFamily: brandTitleFont, color: sunsetInk, fontWeight: FontWeight.w800, fontSize: 20 * u),
            child: ValueListenableBuilder<List<Profile>>(
              valueListenable: Profiles.list,
              builder: (context, _, _) {
                final spots = _spots;
                final left = (size.width - (spots.length * _pitch - (_pitch - _round)) * u) / 2;
                // (the new profile is drawn last: it slides over Guest)
                final order = [...spots.where((s) => s.key != 'made'), ...spots.where((s) => s.key == 'made')];
                return Stack(children: [
                  Positioned(left: 0, right: 0, top: top + 168 * u, child: Center(
                      child: LockedGradientText('Who\u2019s watching?', style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: 52 * u, height: 1.05, letterSpacing: 52 * u * -.02)),
                    )),
                  Positioned.fill(
                    child: DpadRail(
                      child: Stack(children: [
                        for (final s in order)
                          AnimatedPositioned(
                            key: ValueKey(s.key),
                            left: left + spots.indexOf(s) * _pitch * u - (s.kind == _Kind.making ? 22 * u : 0),
                            top: top + 300 * u,
                            width: (_round + (s.kind == _Kind.making ? 44 : 0)) * u,
                            duration: const Duration(milliseconds: 640),
                            // (the new profile moves first; the others ~80 ms after it)
                            curve: Interval(s.key == 'made' ? 0 : .125, s.key == 'made' ? .875 : 1, curve: _spring),
                            child: _spot(s, u),
                          ),
                      ]),
                    ),
                  ),
                  if (_making) Positioned(left: 0, right: 0, top: top + 560 * u, child: _makingButtons(u)),
                  if (_askSkip && !_making) Positioned(left: 0, right: 0, bottom: top + 48 * u, child: Center(child: _skipBar(u))),
                  Positioned.fill(child: _switchingCover(u)),
                ]);
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _spot(_Spot s, double u) {
    switch (s.kind) {
      case _Kind.profile:
        final p = s.profile!;
        final inUse = p.id.isEmpty || p.id == Profiles.active.value;
        final node = inUse ? _first : (s.key == 'made' ? (_madeFocus ??= FocusNode(debugLabel: "Who's watching: the new profile")) : null);
        return _FaceTile(
          u: u,
          name: p.name,
          focusNode: node,
          lit: _focused == s.key,
          dim: _making,
          onFocus: (f) => _focusMoved(s.key, f),
          onTap: () => _pick(p),
          onHold: () => _edit(p),
          round: (strength, focused) => DoodleFace(
            face: p.doodleFace,
            color: p.doodleColor,
            size: _round * u,
            strength: strength,
            play: _focused == s.key && _quiet != s.key,
          ),
        );
      case _Kind.guest:
        return _FaceTile(
          u: u,
          name: 'Guest',
          focusNode: Profiles.active.value == Profiles.guestId ? _first : null,
          dim: _making,
          onFocus: (f) => _focusMoved(s.key, f),
          onTap: _pickGuest,
          round: (strength, _) => _IconRound(u: u, icon: _personIcon, width: 1.8, strength: strength),
        );
      case _Kind.add:
        return AnimatedBuilder(
          animation: _addIn,
          builder: (context, child) {
            final a = _spring.transform(_addIn.value);
            return Transform.scale(scale: .4 + .6 * a, child: _FaceTile(
              u: u,
              name: 'Add profile',
              focusNode: _addFocus,
              fade: _addIn.value,
              onFocus: (f) => _focusMoved(s.key, f),
              onTap: _startMaking,
              round: (strength, _) => _IconRound(u: u, icon: _plusIcon, width: 2, strength: strength, dashed: true),
            ));
          },
        );
      case _Kind.making:
        return _MakingTile(
          u: u,
          face: _newFace,
          color: _newColor,
          name: _name,
          nameFocus: _nameFocus,
          chrome: !_saving,
          onShuffle: _shuffle,
          onNamed: () => Dpad.giveFocus(_saveFocus),
        );
    }
  }

  void _focusMoved(String key, bool focused) {
    if (focused) {
      if (_focused != key) {
        setState(() {
          _focused = key;
          _quiet = null;
        });
      }
    } else if (_focused == key) {
      setState(() => _focused = null);
    }
  }

  Widget _makingButtons(double u) => AnimatedOpacity(
        opacity: _saving ? 0 : 1,
        duration: const Duration(milliseconds: 400),
        child: DpadRail(
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            _Pill(u: u, label: 'Save', primary: true, focusNode: _saveFocus, onTap: _save),
            SizedBox(width: 12 * u),
            _Pill(u: u, label: 'Cancel', onTap: _cancelMaking),
          ]),
        ),
      );

  Widget _skipBar(double u) {
    final p = _rowProfiles.first;
    return Container(
      constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width - 96 * u),
      padding: EdgeInsets.fromLTRB(14 * u, 14 * u, 14 * u, 18 * u),
      decoration: BoxDecoration(
        color: const Color.fromRGBO(255, 246, 236, .88),
        borderRadius: BorderRadius.circular(99),
        boxShadow: [BoxShadow(color: const Color.fromRGBO(142, 26, 6, .22), blurRadius: 44 * u, offset: Offset(0, 16 * u))],
      ),
      child: DpadRail(
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          DoodleFace(face: p.doodleFace, color: p.doodleColor, size: 48 * u),
          SizedBox(width: 18 * u),
          Flexible(
            child: Text('Only one profile here. Skip this screen next time?',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18 * u, fontWeight: FontWeight.w700)),
          ),
          SizedBox(width: 18 * u),
          _Pill(u: u, label: 'Yes, skip it', primary: true, onTap: () => _answerSkip(true)),
          SizedBox(width: 12 * u),
          _Pill(u: u, label: 'No, keep showing it', onTap: () => _answerSkip(false)),
        ]),
      ),
    );
  }

  /// Putting a profile in place: a moment with its name, over everything.
  Widget _switchingCover(double u) => IgnorePointer(
        ignoring: _switching == null,
        child: AnimatedOpacity(
          opacity: _switching == null ? 0 : 1,
          duration: const Duration(milliseconds: 220),
          child: ColoredBox(
            color: const Color.fromRGBO(255, 246, 236, .94),
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                SizedBox.square(dimension: 40 * u, child: CircularProgressIndicator(strokeWidth: 3 * u, color: const Color(0xFFD8361A))),
                SizedBox(height: 22 * u),
                Text(_switching == null ? '' : 'Switching to ${_switching!}', style: TextStyle(fontSize: 22 * u, fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
        ),
      );
}

/// A tile in the row: its round, then its name. Dimmed until focused; focused, the soft warm
/// glow round the round. [dim]: dimmed even when focused (while a profile is being made).
/// [fade]: how much of it shows (Add profile coming back).
class _FaceTile extends StatelessWidget {
  const _FaceTile({
    required this.u,
    required this.name,
    required this.round,
    required this.onTap,
    required this.onFocus,
    this.onHold,
    this.focusNode,
    this.lit = false,
    this.dim = false,
    this.fade = 1,
  });
  final double u;
  final String name;
  final Widget Function(double strength, bool focused) round;
  final VoidCallback onTap;
  final VoidCallback? onHold;
  final ValueChanged<bool> onFocus;
  final FocusNode? focusNode;
  final bool dim;

  /// Shown as focused before focus lands (the profile just made, as it slides in).
  final bool lit;
  final double fade;

  @override
  Widget build(BuildContext context) => Pressable(
        reveal: false,
        focusGlow: false,
        focusColor: Colors.transparent,
        focusRadius: 99,
        focusNode: focusNode,
        onTap: onTap,
        onLongPress: onHold,
        onFocusChange: onFocus,
        builder: (context, hovered, pressed) {
          final focused = hovered || lit;
          return TweenAnimationBuilder<double>(
          tween: Tween(end: focused && !dim ? 1 : lockedDim),
          duration: Lean.on ? Duration.zero : const Duration(milliseconds: 180),
          builder: (context, a, _) {
            final strength = a * fade;
            return AnimatedScale(
              scale: pressed ? .97 : 1,
              duration: const Duration(milliseconds: 120),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                DecoratedBox(
                  decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: focused && !dim && fade == 1 ? lockedGlow(u) : const []),
                  child: round(strength, focused),
                ),
                SizedBox(height: 14 * u),
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: sunsetInk.withValues(alpha: strength))),
              ]),
            );
          },
        );
        },
      );
}

/// Guest's and Add profile's round: see-through white with a line icon in ink ([dashed]: Add
/// profile's dashed edge).
class _IconRound extends StatelessWidget {
  const _IconRound({required this.u, required this.icon, required this.width, required this.strength, this.dashed = false});
  final double u, width, strength;
  final String icon;
  final bool dashed;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: _round * u,
        child: CustomPaint(painter: _IconRoundPainter(icon: icon, width: width, strength: strength, dashed: dashed, u: u)),
      );
}

class _IconRoundPainter extends CustomPainter {
  _IconRoundPainter({required this.icon, required this.width, required this.strength, required this.dashed, required this.u});
  final String icon;
  final double width, strength, u;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    canvas.drawCircle(c, size.width / 2, Paint()..color = Colors.white.withValues(alpha: .5 * strength));
    if (dashed) {
      final edge = Paint()
        ..color = sunsetInk.withValues(alpha: .35 * strength)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3 * u;
      final r = size.width / 2 - 1.5 * u;
      // (the board's 3px dashes: about 9 along, 6 apart)
      final n = (2 * math.pi * r / (9 * u)).floor();
      for (var i = 0; i < n; i++) {
        final a = i * 2 * math.pi / n;
        canvas.drawArc(Rect.fromCircle(center: c, radius: r), a, 2 * math.pi / n * .55, false, edge);
      }
    }
    _drawIcon(canvas, c, 62 * u, icon, width, sunsetInk.withValues(alpha: strength));
  }

  @override
  bool shouldRepaint(_IconRoundPainter old) => old.strength != strength || old.u != u || old.icon != icon;
}

/// One of the line icons (on a 24 board), [size] across, centred on [c].
void _drawIcon(Canvas canvas, Offset c, double size, String icon, double width, Color color) {
  final k = size / 24;
  canvas.save();
  canvas.translate(c.dx - size / 2, c.dy - size / 2);
  canvas.scale(k);
  canvas.drawPath(
    svgPathOf(icon),
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round,
  );
  canvas.restore();
}

/// The profile being made, where Add profile was: its face full strength with the shuffle
/// button on it, and a name box in place of the name (in the top half: a TV's keyboard covers
/// the bottom). [chrome] off (saving): the box and the button fade, the name shows.
class _MakingTile extends StatelessWidget {
  const _MakingTile({
    required this.u,
    required this.face,
    required this.color,
    required this.name,
    required this.nameFocus,
    required this.chrome,
    required this.onShuffle,
    required this.onNamed,
  });
  final double u;
  final int face, color;
  final TextEditingController name;
  final FocusNode nameFocus;
  final bool chrome;
  final VoidCallback onShuffle, onNamed;

  @override
  Widget build(BuildContext context) {
    const fade = Duration(milliseconds: 400);
    // (its own column for a remote: Up from the name reaches the shuffle button)
    return DpadRail(
      axis: Axis.vertical,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
      SizedBox.square(
        dimension: _round * u,
        child: Stack(clipBehavior: Clip.none, children: [
          DoodleFace(face: face, color: color, size: _round * u, play: true),
          Positioned(
            right: -6 * u,
            bottom: -2 * u,
            child: AnimatedOpacity(
              opacity: chrome ? 1 : 0,
              duration: fade,
              child: Pressable(
                tooltip: 'Another face',
                reveal: false,
                focusGlow: false,
                focusColor: Colors.transparent,
                focusRadius: 99,
                focusable: chrome,
                onTap: onShuffle,
                builder: (context, focused, pressed) => AnimatedScale(
                  scale: pressed ? .9 : (focused ? 1.08 : 1),
                  duration: const Duration(milliseconds: 140),
                  child: Container(
                    width: 44 * u,
                    height: 44 * u,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white,
                      boxShadow: focused
                          ? [BoxShadow(color: const Color(0xFFFF7A1F), spreadRadius: 3 * u), ...lockedGlow(u)]
                          : [BoxShadow(color: sunsetInk.withValues(alpha: .2), blurRadius: 12 * u, offset: Offset(0, 4 * u))],
                    ),
                    child: CustomPaint(painter: _IconPainter(_shuffleIcon, 2.2, 20 * u)),
                  ),
                ),
              ),
            ),
          ),
        ]),
      ),
      SizedBox(height: 14 * u),
      SizedBox(
        width: 200 * u,
        height: 60 * u,
        child: Stack(alignment: Alignment.topCenter, children: [
          AnimatedOpacity(
            opacity: chrome ? 0 : 1,
            duration: fade,
            child: ListenableBuilder(listenable: name, builder: (context, _) => Text(name.text.trim(), maxLines: 1, overflow: TextOverflow.ellipsis)),
          ),
          AnimatedOpacity(
            opacity: chrome ? 1 : 0,
            duration: fade,
            child: ListenableBuilder(
              listenable: nameFocus,
              builder: (context, _) => Container(
                width: 200 * u,
                height: 60 * u,
                alignment: Alignment.centerLeft,
                padding: EdgeInsets.symmetric(horizontal: 20 * u),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16 * u),
                  color: Colors.white.withValues(alpha: .85),
                  boxShadow: nameFocus.hasFocus
                      ? [
                          BoxShadow(color: const Color(0xFFFF7A1F), spreadRadius: 3 * u),
                          BoxShadow(color: const Color.fromRGBO(216, 54, 26, .25), blurRadius: 30 * u, offset: Offset(0, 10 * u)),
                        ]
                      : const [],
                ),
                child: TextField(
                  controller: name,
                  focusNode: nameFocus,
                  enabled: chrome,
                  maxLength: 20,
                  maxLines: 1,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  cursorColor: const Color(0xFFD8361A),
                  cursorWidth: 2 * u,
                  style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w700, fontSize: 22 * u, color: sunsetInk),
                  decoration: InputDecoration.collapsed(
                    hintText: 'Name',
                    hintStyle: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w700, fontSize: 22 * u, color: sunsetInk.withValues(alpha: .35)),
                  ).copyWith(counterText: ''),
                  onSubmitted: (_) => onNamed(),
                ),
              ),
            ),
          ),
        ]),
      ),
    ]),
    );
  }
}

class _IconPainter extends CustomPainter {
  const _IconPainter(this.icon, this.width, this.size);
  final String icon;
  final double width, size;

  @override
  void paint(Canvas canvas, Size box) => _drawIcon(canvas, box.center(Offset.zero), size, icon, width, sunsetInk);

  @override
  bool shouldRepaint(_IconPainter old) => old.size != size;
}

/// A round-ended button: [primary] in the ember gradient (Save, Yes), the others see-through
/// white. Focused: the soft warm glow.
class _Pill extends StatelessWidget {
  const _Pill({required this.u, required this.label, required this.onTap, this.primary = false, this.focusNode});
  final double u;
  final String label;
  final VoidCallback onTap;
  final bool primary;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => Pressable(
        reveal: false,
        focusGlow: false,
        focusColor: Colors.transparent,
        focusRadius: 99,
        focusNode: focusNode,
        onTap: onTap,
        builder: (context, focused, pressed) => AnimatedScale(
          scale: pressed ? .92 : 1,
          duration: const Duration(milliseconds: 120),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            padding: EdgeInsets.symmetric(horizontal: (primary ? 30 : 26) * u, vertical: 13 * u),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(99),
              gradient: primary ? const LinearGradient(colors: emberGradientColors, stops: emberGradientStops) : null,
              color: primary ? null : Colors.white.withValues(alpha: focused ? .92 : .62),
              boxShadow: focused ? lockedGlow(u) : const [],
            ),
            child: Text(
              label,
              style: TextStyle(
                fontFamily: brandTitleFont,
                fontWeight: primary ? FontWeight.w800 : FontWeight.w700,
                fontSize: (primary ? 18 : 17) * u,
                height: 1.2,
                color: primary ? Colors.white : sunsetInk,
              ),
            ),
          ),
        ),
      );
}
