part of '../portal_browser_page.dart';

/// The browser's layout: its panes (side by side, or one step at a time on a phone), the top bar,
/// the category and list headers and their slivers, and the player pane.
extension _PortalBrowserLayout on _PortalBrowserPageState {
  double _scale(BuildContext context) => (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1.0, 1.6);

  /// Tablets and up: two or three cards side by side under one slim bar.
  Widget _panes(BuildContext context, Size size, bool ready, List<IptvStream> list) {
    final touch = _touchDevice;
    final short = size.height < 520; // a phone on its side
    final left = Layout.inset(context), right = pageRight(context);
    final top = Layout.topChrome(context) + (short ? 8 : 22);
    final cw = size.width - left - right;
    const gap = 14.0;
    final roomy = cw > 1900;
    final listW = (cw * .3).clamp(340.0, roomy ? 520.0 : 440.0);
    var catW = (cw * .24).clamp(210.0, roomy ? 340.0 : 300.0);
    // The picture needs a pane worth watching; otherwise the channel opens in the full player.
    final three = _live && cw - catW - listW - gap * 2 >= 340 && size.height >= 420;
    if (!three) {
      catW = (cw * .3).clamp(190.0, 300.0);
      _watching = null;
    }
    final bottom = pageBottom(context) - 16;
    final scale = _scale(context);
    _rowExtent = (touch ? 80 : 74) * scale;

    final cats = ready ? _cats() : const <_Cat>[];
    final categories = _pane(
      _catScroll,
      _catHeader(ready: ready, touch: touch, compact: short, shown: _realCount(cats)),
      _catSlivers(cats, ready: ready, touch: touch, extent: (touch ? 48 : 40) * scale, bottom: bottom),
    );
    final content = _pane(
      _live ? _listScroll : _gridScroll,
      _listHeader(list, ready: ready, touch: touch, compact: short, back: false),
      _live
          ? _channelSlivers(list, ready: ready, touch: touch, embedded: three, bottom: bottom)
          : _posterSlivers(list, ready: ready, bottom: bottom),
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(left, top, right, short ? 8 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _topBar(ready, compact: short, touch: touch),
          SizedBox(height: short ? 8 : 16),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(width: catW, child: _Card(child: categories)),
                const SizedBox(width: gap),
                if (three) ...[
                  SizedBox(width: listW, child: _Card(child: content)),
                  const SizedBox(width: gap),
                  // not clipped: nothing sits between the picture and the window but paint
                  Expanded(child: _Card(clip: false, child: _watchPane(list, touch: touch, bottom: bottom))),
                ] else
                  Expanded(child: _Card(child: content)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Phones and narrow windows: one list at a time. Categories scroll with the page header; the
  /// channel step keeps its header (and the way back) in place when the screen is tall enough.
  Widget _steps(BuildContext context, Size size, bool ready, List<IptvStream> list) {
    const touch = true; // big targets either way: this is the small layout
    // Everything below is laid out for a phone's 16px margins; a narrow window adds the rail's.
    final extra = EdgeInsets.only(left: Layout.inset(context) - 16, right: pageRight(context) - 16);
    // A phone on its side: one slim row instead of the page header, so the list starts on screen.
    final short = size.height < 520;
    final slim = short && size.width - extra.horizontal >= 480;
    _watching = null; // no pane to play in here: channels open in the full player
    final top = Layout.topChrome(context) + 12;
    final bottom = pageBottom(context);
    final scale = _scale(context);
    _rowExtent = 80 * scale;
    final Widget body;
    if (!_channelsStep) {
      final cats = ready ? _cats() : const <_Cat>[];
      final fav = _data.isFavoritePortal(_portal.key);
      final pageHeader = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(title: _title, subtitle: _meta(ready)),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: _SectionTabs(value: _section, onChanged: _open, touch: touch, expand: true)),
            const SizedBox(width: 6),
            _IconTool(
              icon: fav ? Icons.star_rounded : Icons.star_border_rounded,
              tooltip: fav ? 'Unfavorite portal' : 'Favorite portal',
              active: fav,
              touch: touch,
              onTap: () => _data.toggleFavoritePortal(_portal.key),
            ),
          ]),
        ],
      );
      body = PageScrollbar(
        controller: _catScroll,
        child: CustomScrollView(
          controller: _catScroll,
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, top, 12, 6),
                child: slim ? _topBar(ready, compact: true, touch: touch) : pageHeader,
              ),
            ),
            SliverToBoxAdapter(child: _catHeader(ready: ready, touch: touch, compact: short, shown: _realCount(cats))),
            ..._catSlivers(cats, ready: ready, touch: touch, extent: 48 * scale, bottom: bottom),
          ],
        ),
      );
    } else {
      final header = _listHeader(list, ready: ready, touch: touch, compact: short, back: true);
      final slivers =
          _live ? _channelSlivers(list, ready: ready, touch: touch, embedded: false, bottom: bottom) : _posterSlivers(list, ready: ready, bottom: bottom);
      final c = _live ? _listScroll : _gridScroll;
      body = Padding(
        padding: EdgeInsets.only(top: top - 6),
        child: size.height >= 520
            ? _pane(c, header, slivers)
            : CustomScrollView(controller: c, slivers: [SliverToBoxAdapter(child: header), ...slivers]),
      );
    }
    return Stack(children: [
      const Positioned(top: -220, right: -160, child: PageGlow()),
      Positioned.fill(child: Padding(padding: extra, child: body)),
    ]);
  }

  /// A header that stays put over its own scrolling list.
  Widget _pane(ScrollController c, Widget header, List<Widget> slivers) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          Expanded(
            child: _PaneScrollbar(controller: c, child: CustomScrollView(controller: c, slivers: slivers)),
          ),
        ],
      );

  Widget _topBar(bool ready, {required bool compact, required bool touch}) {
    final fav = _data.isFavoritePortal(_portal.key);
    final meta = _meta(ready);
    return Row(
      children: [
        if (Navigator.of(context).canPop()) ...[
          Transform.translate(offset: const Offset(-6, 0), child: BackLink(onTap: () => Navigator.of(context).maybePop())),
          const SizedBox(width: 4),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: compact ? 17 : 21, fontWeight: FontWeight.w800, letterSpacing: -.3, height: 1.15),
              ),
              if (!compact && meta.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: VyseColors.textDim)),
              ],
            ],
          ),
        ),
        const SizedBox(width: 8),
        _IconTool(
          icon: fav ? Icons.star_rounded : Icons.star_border_rounded,
          tooltip: fav ? 'Unfavorite portal' : 'Favorite portal',
          active: fav,
          touch: touch,
          onTap: () => _data.toggleFavoritePortal(_portal.key),
        ),
        const SizedBox(width: 10),
        _SectionTabs(value: _section, onChanged: _open, touch: touch),
      ],
    );
  }

  Widget _catHeader({required bool ready, required bool touch, required bool compact, required int shown}) {
    final searching = _catSearch || _catText.text.isNotEmpty;
    final field = _PaneSearch(
      controller: _catText,
      hint: 'Search categories',
      touch: touch,
      autofocus: compact,
      onClose: compact
          ? () {
              _catText.clear();
              _set(() => _catSearch = false);
            }
          : null,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (compact && searching)
            field
          else
            Row(children: [
              Expanded(
                child: _PaneTitle(
                  title: 'Categories',
                  meta: !ready ? '' : (shown == 1 ? '1 category' : '${fmtThousands(shown)} categories'),
                  inline: compact,
                ),
              ),
              if (compact)
                _IconTool(icon: Icons.search_rounded, tooltip: 'Search categories', touch: touch, onTap: () => _set(() => _catSearch = true)),
              _IconTool(
                icon: Icons.sort_by_alpha_rounded,
                tooltip: _catAz ? 'Back to portal order' : 'Sort A to Z',
                active: _catAz,
                touch: touch,
                onTap: () => _set(() => _catAz = !_catAz),
              ),
            ]),
          if (!compact) ...[const SizedBox(height: 10), field],
        ],
      ),
    );
  }

  List<Widget> _catSlivers(List<_Cat> cats, {required bool ready, required bool touch, required double extent, required double bottom}) {
    if (!ready) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
            child: Shimmer(
              child: Column(children: [
                for (var i = 0; i < 9; i++) const Padding(padding: EdgeInsets.only(bottom: 10), child: SkeletonBox(width: double.infinity, height: 28, radius: 9)),
              ]),
            ),
          ),
        ),
      ];
    }
    if (cats.isEmpty) {
      return const [
        SliverFillRemaining(
          hasScrollBody: false,
          child: _PaneNote(icon: Icons.search_off_rounded, title: 'No category matches', body: 'Try a shorter name.'),
        ),
      ];
    }
    final sel = _data.browserSelectedCategoryId;
    return [
      SliverFixedExtentList.builder(
        itemExtent: extent,
        itemCount: cats.length,
        itemBuilder: (context, i) {
          final c = cats[i];
          final fav = c.id == favoritesCategoryId;
          return _CategoryTile(
            label: c.name,
            count: c.count,
            icon: c.icon,
            selected: fav ? _favorites : !_favorites && (c.id.isEmpty ? isAllCategory(sel) : sel == c.id),
            onTap: () => fav ? _pickFavorites() : _pickCategory(c.id),
          );
        },
      ),
      SliverToBoxAdapter(child: SizedBox(height: bottom)),
    ];
  }

  Widget _listHeader(List<IptvStream> list, {required bool ready, required bool touch, required bool compact, required bool back}) {
    final accent = accentOf(context);
    final title = _categoryTitle();
    final searching = _listSearch || _text.text.isNotEmpty;
    final field = _PaneSearch(
      controller: _text,
      hint: _favorites || !isAllCategory(_data.browserSelectedCategoryId) ? 'Search in $title' : 'Search all $_noun',
      touch: touch,
      autofocus: compact,
      onClose: compact
          ? () {
              _text.clear();
              _set(() => _listSearch = false);
            }
          : null,
    );
    final checked = _live && (_alive.running || _alive.working > 0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(back ? 6 : 14, 12, 10, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (compact && searching)
                field
              else
                Row(children: [
                  if (back) ...[
                    _IconTool(icon: Icons.arrow_back_rounded, tooltip: 'Back to categories', touch: touch, onTap: _backToCategories),
                    const SizedBox(width: 4),
                  ],
                  Expanded(child: _PaneTitle(title: title, meta: ready ? _counted(list.length) : 'Loading', inline: compact)),
                  if (compact) _IconTool(icon: Icons.search_rounded, tooltip: 'Search', touch: touch, onTap: () => _set(() => _listSearch = true)),
                  _listMenu(touch: touch, ready: ready),
                ]),
              if (!compact) ...[
                const SizedBox(height: 10),
                Padding(padding: EdgeInsets.only(left: back ? 8 : 0), child: field),
              ],
              if (checked) ...[
                const SizedBox(height: 8),
                Padding(
                  padding: EdgeInsets.only(left: back ? 8 : 0),
                  child: Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    if (_alive.working > 0)
                      _Chip(label: 'Working only · ${_alive.working}', selected: _workingOnly, onTap: () => _set(() => _workingOnly = !_workingOnly)),
                    if (_alive.running)
                      Text(
                        'Checked ${_alive.done} of ${_alive.total}',
                        style: TextStyle(fontSize: 12, color: VyseColors.textFaint, fontFeatures: [FontFeature.tabularFigures()]),
                      ),
                  ]),
                ),
              ],
            ],
          ),
        ),
        // Thin line while the section loads, like Discover.
        SizedBox(height: 2, child: ready ? null : LinearProgressIndicator(minHeight: 2, color: accent, backgroundColor: Colors.transparent)),
      ],
    );
  }

  /// Order, and for live channels the check for which ones answer.
  Widget _listMenu({required bool touch, required bool ready}) {
    final accent = accentOf(context);
    PopupMenuItem<Object> item(Object value, String label, {bool on = false, IconData? icon}) => PopupMenuItem<Object>(
          value: value,
          height: 42,
          child: Row(children: [
            Icon(icon ?? (on ? Icons.check_rounded : null), size: 17, color: on ? accent : VyseColors.textDim),
            const SizedBox(width: 10),
            Text(label, style: TextStyle(fontSize: 13.5, fontWeight: on ? FontWeight.w700 : FontWeight.w500, color: on ? accent : VyseColors.text)),
          ]),
        );
    return PopupMenuButton<Object>(
      tooltip: 'Sort and tools',
      // On the root navigator: a menu on this tab's would count as a page over the browser,
      // and the player in the pane stops when it's covered.
      useRootNavigator: true,
      color: VyseColors.surfaceHi,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: VyseColors.stroke)),
      onSelected: (v) {
        if (v is ChannelSort) {
          _set(() => _sort = v);
        } else if (_alive.running) {
          _alive.stop();
        } else {
          _checkCategory();
        }
      },
      itemBuilder: (context) => [
        item(ChannelSort.portal, 'Portal order', on: _sort == ChannelSort.portal),
        item(ChannelSort.az, 'A to Z', on: _sort == ChannelSort.az),
        item(ChannelSort.za, 'Z to A', on: _sort == ChannelSort.za),
        if (_live && ready && _data.browserAllStreams.isNotEmpty) ...[
          const PopupMenuDivider(height: 8),
          _alive.running
              ? item('check', 'Stop checking', icon: Icons.stop_rounded)
              : item('check', 'Check which work', icon: Icons.wifi_tethering_rounded),
        ],
      ],
      // the menu button is the focus stop; the button drawn inside it only looks the part (as a
      // stop of its own, OK on it did nothing)
      child: ExcludeFocus(
        child: IgnorePointer(
          child: _IconTool(icon: Icons.tune_rounded, active: _sort != ChannelSort.portal || _alive.running, touch: touch, onTap: () {}),
        ),
      ),
    );
  }

  List<Widget> _channelSlivers(List<IptvStream> list, {required bool ready, required bool touch, required bool embedded, required double bottom}) {
    final extent = _rowExtent;
    if (!ready) {
      return [
        SliverToBoxAdapter(
          child: Shimmer(child: Column(children: [for (var i = 0; i < 7; i++) _RowSkeleton(height: extent)])),
        ),
      ];
    }
    if (list.isEmpty) return [SliverFillRemaining(hasScrollBody: false, child: _emptyNote())];
    return [
      SliverFixedExtentList.builder(
        itemExtent: extent,
        itemCount: list.length,
        itemBuilder: (context, i) {
          final s = list[i];
          return _ChannelRow(
            portal: _portal,
            stream: s,
            selected: embedded && _watching?.streamId == s.streamId,
            favorite: LiveFavorites.has(_portal, s),
            alive: _alive.results[s.streamId],
            touch: touch,
            onTap: () => _tapStream(list, i, embedded: embedded),
            onFavorite: () => LiveFavorites.toggle(_portal, s, url: xtreamUrl(_portal, s, IptvSection.live)),
            onInfo: embedded ? null : () => _showInfo(list, i),
          );
        },
      ),
      SliverToBoxAdapter(child: SizedBox(height: bottom)),
    ];
  }

  List<Widget> _posterSlivers(List<IptvStream> list, {required bool ready, required double bottom}) {
    if (ready && list.isEmpty) return [SliverFillRemaining(hasScrollBody: false, child: _emptyNote())];
    final maxW = switch (Layout.of(context)) {
      FormFactor.phone => 124.0,
      FormFactor.tablet => 150.0,
      FormFactor.desktop => 172.0,
    };
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
        sliver: !ready
            ? captionedGrid(
                maxWidth: maxW,
                aspect: 1.5,
                caption: 0,
                itemCount: 18,
                itemBuilder: (_, i) => const Shimmer(child: SkeletonBox(width: double.infinity, height: double.infinity, radius: 7)),
              )
            : captionedGrid(
                maxWidth: maxW,
                aspect: 1.5,
                caption: 0,
                itemCount: list.length,
                itemBuilder: (context, i) => FadeSlideIn(
                  key: ValueKey('${_section.name}/$i/${list[i].streamId}'),
                  delay: Duration(milliseconds: 22 * (i % 20)),
                  offset: 12,
                  child: StreamCard(name: list[i].name, image: list[i].icon, poster: true, onTap: () => _tapStream(list, i, embedded: false)),
                ),
              ),
      ),
      SliverToBoxAdapter(child: SizedBox(height: bottom)),
    ];
  }

  Widget _emptyNote() {
    if (_favorites && _text.text.trim().isEmpty) {
      return const _PaneNote(icon: Icons.star_border_rounded, title: 'No favorites yet', body: 'Star a channel to keep it here.');
    }
    if (_data.browserAllStreams.isEmpty) {
      return _PaneNote(
        icon: Icons.travel_explore_rounded,
        title: 'Nothing in this section',
        body: 'This portal has no $_noun, or it did not answer.',
        action: ('Try again', () => _open(_section)),
      );
    }
    return const _PaneNote(icon: Icons.search_off_rounded, title: 'Nothing matches', body: 'Try another category, or clear the search.');
  }

  Widget _player(IptvStream s, List<IptvStream> list, {required bool expanded}) => BrowserLivePlayer(
        key: _playerKey,
        item: LiveItem.stream(_portal, s, IptvSection.live),
        expanded: expanded,
        onExpand: _toggleExpanded,
        onStep: list.length > 1 ? _stepChannel : null,
        guide: expanded ? _NowNextStrip(portal: _portal, stream: s) : null,
      );

  Widget _watchPane(List<IptvStream> list, {required bool touch, required double bottom}) {
    final s = _watching;
    if (s == null) {
      return _PaneNote(
        icon: Icons.live_tv_rounded,
        title: 'Pick a channel',
        body: 'It plays here. ${touch ? 'Double-tap' : 'Double-click'} the picture for full screen.',
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        const pad = 10.0;
        // As wide as the pane, unless that would leave no room for the guide underneath.
        var w = box.maxWidth - pad * 2;
        var h = w * 9 / 16;
        final maxH = math.max(120.0, box.maxHeight - 210);
        if (h > maxH) {
          h = maxH;
          w = h * 16 / 9;
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(pad),
              child: Center(child: SizedBox(width: w, height: h, child: _player(s, list, expanded: false))),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(18, 8, 18, bottom),
                child: _ChannelDetails(portal: _portal, stream: s, category: _catNames[s.categoryId] ?? '', touch: touch),
              ),
            ),
          ],
        );
      },
    );
  }
}
