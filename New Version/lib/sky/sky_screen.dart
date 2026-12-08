import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'device_sky.dart';
import 'nearby_sky_objects.dart';
import 'observer_location.dart';
import 'observing_window.dart';
import 'sky_label_layout.dart';
import 'sky_math.dart';
import 'sky_search_index.dart';
import 'tonight.dart';
import 'tonight_dialog.dart';

const _minMapZoom = 1.0;
const _maxMapZoom = 8.0;
const _mapZoomStep = 1.5;
const _targetMapZoom = 2.25;

const _catalogLoadTimeout = Duration(seconds: 10);
const _catalogAssets = ['assets/sky_stars.json', 'assets/sky_deep_sky.json'];

class SkyScreen extends StatefulWidget {
  const SkyScreen({
    super.key,
    this.clock,
    this.catalogBundle,
    this.observerStore,
    this.device = const AndroidSkyDevice(),
    this.bookmarks = const DeviceTonightBookmarks(),
  });

  final DateTime Function()? clock;
  final AssetBundle? catalogBundle;
  final ObserverLocationStore? observerStore;
  final SkyDevice device;
  final TonightBookmarks bookmarks;

  @override
  State<SkyScreen> createState() => _SkyScreenState();
}

class _SkyScreenState extends State<SkyScreen> with WidgetsBindingObserver {
  final _view = TransformationController();
  final _pageScroll = ScrollController();
  final _chartKey = GlobalKey();
  final _labelLayout = SkyLabelLayout();
  double? _viewSize;
  double? _pendingViewSize;
  late DateTime _now;
  DateTime? _previewBase;
  Duration _offset = Duration.zero;
  DateTime _readClock() => (widget.clock?.call() ?? DateTime.now()).toUtc();
  DateTime get _mapTime => (_previewBase ?? _now).add(_offset);
  List<SkyObject> _stars = const [];
  int _deepSkyCount = 0;
  List<SkyObject> _brightDeepSky = const [];
  bool _showDeepSky = false;
  Map<String, SkyObject> _catalogById = const {};
  SkySearchIndex _catalogSearch = SkySearchIndex(const []);
  String? _selection;
  String? _loadError;
  bool _loading = true;
  Timer? _clock;
  Timer? _observerDeadline;
  static final _deviceObserverStore = DeviceObserverLocationStore();
  ObserverLocationStore get _observerStore =>
      widget.observerStore ?? _deviceObserverStore;
  ObserverLocation? _customObserver;
  ObserverLocation get _location =>
      _customObserver ?? ObserverLocation.newDelhi;
  double get _lat => _location.latitude;
  double get _lon => _location.longitude;
  bool _loadingObserver = true;
  bool _savingObserver = false;
  String? _observerNotice;
  StreamSubscription<SkyAim>? _aimStream;
  Matrix4? _manualView;
  SkyAim? _aimReading;
  String? _aimNotice;
  Timer? _aimDeadline;
  bool get _aiming => _manualView != null;

  void _stopAim({String? notice}) {
    _aimDeadline?.cancel();
    unawaited(_aimStream?.cancel());
    _aimStream = null;
    final manual = _manualView;
    if (manual != null) _view.value = manual;
    setState(() {
      _manualView = null;
      _aimReading = null;
      _aimNotice = notice;
    });
  }

  void _centerAim(SkyAim reading, double size) {
    if (reading.altitude < 0 || size <= 0) return;
    final target = _plot(
      Horizon(reading.azimuth, reading.altitude),
      Size.square(size),
    );
    const zoom = 3.0;
    final x = size / 2 - zoom * target.dx;
    final y = size / 2 - zoom * target.dy;
    final prior = _view.value.getTranslation();
    if (_view.value.getMaxScaleOnAxis() == zoom &&
        (Offset(prior.x, prior.y) - Offset(x, y)).distance < 1.5) {
      return;
    }
    _view.value = Matrix4.diagonal3Values(zoom, zoom, 1)
      ..setTranslationRaw(x, y, 0);
  }

  void _toggleAim() {
    if (_aiming) {
      _stopAim();
      return;
    }
    setState(() {
      _manualView = _view.value.clone();
      _aimNotice = 'Waiting for the phone compass…';
    });
    _aimDeadline = Timer(const Duration(seconds: 6), () {
      if (mounted && _aiming && _aimReading == null) {
        _stopAim(notice: 'No compass signal. Drag the map or try again.');
      }
    });
    _aimStream = widget.device
        .aim(_location)
        .listen(
          (reading) {
            if (!mounted || !_aiming) return;
            _aimDeadline?.cancel();
            final notice = !reading.reliable
                ? 'Compass accuracy is low. Move away from metal and calibrate your phone.'
                : reading.altitude < 0
                ? 'Point the back of your phone above the horizon.'
                : 'Follow phone · approximate pointing';
            final wasAbove = (_aimReading?.altitude ?? -1) >= 0;
            _aimReading = reading;
            if (_aimNotice != notice || wasAbove != (reading.altitude >= 0)) {
              setState(() => _aimNotice = notice);
            }
            if (_viewSize case final size?) _centerAim(reading, size);
          },
          onError: (Object _) {
            if (mounted && _aiming) {
              _stopAim(
                notice:
                    'Phone compass unavailable. You can still drag the map.',
              );
            }
          },
        );
  }

  double _magnitude = 5;
  int _catalogRequest = 0;
  int _searchRequest = 0;
  _ObjectSearch? _activeSearch;

  void _resizeChart(double size) {
    final previous = _viewSize ??= size;
    if (_pendingViewSize == size ||
        (_pendingViewSize == null && previous == size)) {
      return;
    }
    _pendingViewSize = size;
    // LayoutBuilder runs while widgets are building. Notify the toolbar and
    // viewer only after layout, using the latest requested size.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _pendingViewSize != size) return;
      _pendingViewSize = null;
      final before = _viewSize!;
      _viewSize = size;
      if (_aiming) {
        // A pre-compass pan belongs to the previous chart size.
        _manualView = Matrix4.identity();
        if (_aimReading case final reading?) _centerAim(reading, size);
        return;
      }
      final matrix = _view.value;
      if (before == size || matrix.isIdentity()) return;
      if (before <= 0 || size <= 0) {
        _view.value = Matrix4.identity();
        return;
      }
      final ratio = size / before;
      final boundary = size * (1 - matrix.getMaxScaleOnAxis());
      final translation = matrix.getTranslation();
      _view.value = matrix.clone()
        ..setTranslationRaw(
          (translation.x * ratio).clamp(boundary, 0),
          (translation.y * ratio).clamp(boundary, 0),
          0,
        );
    });
  }

  Future<void> _showOnMap(Horizon position, double chartSize) async {
    if (_aiming) _stopAim();
    final zoom = math.max(_targetMapZoom, _view.value.getMaxScaleOnAxis());
    _view.value = _centerChart(
      _plot(position, Size.square(chartSize)),
      chartSize,
      zoom,
    );
    // The chart can be outside ListView's cache on a short screen.
    if (_chartKey.currentContext == null && _pageScroll.hasClients) {
      _pageScroll.jumpTo(0);
      await WidgetsBinding.instance.endOfFrame;
    }
    final chart = _chartKey.currentContext;
    if (chart != null && chart.mounted) {
      await Scrollable.ensureVisible(
        chart,
        alignment: .5,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _now = _readClock();
    WidgetsBinding.instance.addObserver(this);
    _loadCatalogs();
    _loadObserver();
    _startClock();
  }

  void _startClock() {
    _clock?.cancel();
    if (_previewBase != null) return;
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      _tick();
    });
  }

  void _tick() {
    setState(() => _now = _readClock());
    _refreshSearchSky();
  }

  _SearchSky _searchSky() =>
      _SearchSky(SkyFrame(_mapTime, _lat, _lon), _previewBase != null);

  void _refreshSearchSky() {
    final search = _activeSearch;
    if (search != null) search.sky.value = _searchSky();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_previewBase == null) _tick();
      _startClock();
    } else if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _clock?.cancel();
    }
  }

  void _setPreview(Duration offset) {
    setState(() {
      _previewBase ??= _readClock();
      _offset = offset;
    });
    _clock?.cancel();
    _refreshSearchSky();
  }

  void _resumeLive() {
    setState(() {
      _previewBase = null;
      _offset = Duration.zero;
      _now = _readClock();
    });
    _startClock();
    _refreshSearchSky();
  }

  Future<void> _openTonight() async {
    final shortlist = [
      ..._stars.where((star) => star.magnitude <= 2.5),
      ..._brightDeepSky,
    ];
    final plan = planTonight(_mapTime, _location, shortlist);
    final selected = await showDialog<TonightTarget>(
      context: context,
      builder: (_) => TonightDialog(plan: plan, bookmarks: widget.bookmarks),
    );
    if (!mounted || selected == null) return;
    if (_aiming) _stopAim();
    setState(() {
      _selection = selected.object.id;
      _previewBase = selected.best;
      _offset = Duration.zero;
    });
    _clock?.cancel();
    _refreshSearchSky();
    final frame = SkyFrame(selected.best, _lat, _lon);
    final object = selected.object.isPlanetary
        ? frame
              .solarSystem()
              .where((body) => body.id == selected.object.id)
              .firstOrNull
        : selected.object;
    final size = _viewSize;
    if (object != null && size != null) {
      await _showOnMap(frame.position(object), size);
    }
  }

  void _showObservingWindow(SkyObject target) {
    final start = _mapTime;
    final window = observingWindow(target, start, _lat, _lon);
    final darkPeriods = window?.darkPeriods;
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Plan: ${target.name}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('24 hours from ${_utcMinute(start)}'),
              const SizedBox(height: 12),
              if (window == null)
                const Text('No ephemeris for part of this time window.')
              else ...[
                Text(
                  'Highest: ${window.peak.altitude.toStringAsFixed(1)}° at '
                  '${_utcMinute(window.peak.time)}',
                ),
                if (window.peak.altitude <= 0)
                  const Text('Not above the horizon in this window.'),
                if (window.peak.altitude > 0 && window.crossings.isEmpty)
                  const Text('No horizon crossing in this window.'),
                for (final crossing in window.crossings)
                  Text(
                    '${crossing.kind == CrossingKind.rise ? 'Rises' : 'Sets'}: '
                    '${_utcMinute(crossing.time)}',
                  ),
                const SizedBox(height: 12),
                const Text('Above the horizon after dark'),
                if (darkPeriods == null)
                  const Text('Astronomical darkness is unavailable.')
                else if (darkPeriods.isEmpty)
                  const Text('No overlap with astronomical darkness.')
                else
                  for (final period in darkPeriods)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        '${_utcMinute(period.start)} to ${_utcMinute(period.end)}',
                      ),
                    ),
                const Text(
                  'Astronomical darkness uses the Sun below −18°. Moonlight, '
                  'light pollution, terrain and weather are not modeled.',
                ),
              ],
              const SizedBox(height: 12),
              const Text(
                'Approximate, geometric horizon. Daylight, terrain and weather '
                'can prevent viewing even when an object is above the horizon.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clock?.cancel();
    _observerDeadline?.cancel();
    _aimDeadline?.cancel();
    unawaited(_aimStream?.cancel());
    _view.dispose();
    _pageScroll.dispose();
    super.dispose();
  }

  Future<void> _loadCatalogs() async {
    final request = ++_catalogRequest;
    final bundle = widget.catalogBundle ?? rootBundle;
    try {
      final files = await Future.wait(
        _catalogAssets.map((asset) => bundle.loadString(asset)),
        eagerError: true,
      ).timeout(_catalogLoadTimeout);
      final decoded = (jsonDecode(files.first) as List<dynamic>)
          .map((row) => SkyObject.fromHyg(row as List<dynamic>))
          .toList(growable: false);
      final deep = (jsonDecode(files.last) as List<dynamic>)
          .map((row) => SkyObject.fromOpenNgc(row as List<dynamic>))
          .toList(growable: false);
      if (!mounted || request != _catalogRequest) return;
      final search = SkySearchIndex(decoded.followedBy(deep));
      setState(() {
        _stars = decoded;
        _deepSkyCount = deep.length;
        _brightDeepSky = deep.where((object) => object.magnitude <= 9).toList();
        _catalogSearch = search;
        _catalogById = {
          for (final object in [...decoded, ...deep]) object.id: object,
        };
        _loading = false;
        _loadError = null;
      });
    } catch (error) {
      if (!mounted || request != _catalogRequest) return;
      // CachingAssetBundle can retain an unresolved or invalid string.
      // Discard just these entries so an explicit retry starts fresh.
      for (final asset in _catalogAssets) {
        bundle.evict(asset);
      }
      setState(() {
        _loading = false;
        _loadError = error is TimeoutException
            ? 'Sky catalogs took too long to load.'
            : 'Sky catalogs could not be loaded.';
      });
    }
  }

  Future<void> _loadObserver() async {
    void finish(ObserverLocation? location, {String? notice}) {
      if (!mounted || !_loadingObserver) return;
      _observerDeadline?.cancel();
      setState(() {
        _customObserver = location;
        _observerNotice = notice;
        _loadingObserver = false;
      });
      _refreshSearchSky();
    }

    const fallback = 'Saved location unavailable. Using New Delhi.';
    _observerDeadline = Timer(
      const Duration(seconds: 3),
      () => finish(null, notice: fallback),
    );
    try {
      finish(await _observerStore.load());
    } catch (_) {
      finish(null, notice: fallback);
    }
  }

  Future<void> _observer() async {
    if (_loadingObserver || _savingObserver) return;
    final answer = await showDialog<_ObserverEdit>(
      context: context,
      builder: (_) => _ObserverDialog(
        location: _location,
        device: widget.device,
        canReset: _customObserver != null || _observerNotice != null,
      ),
    );
    if (!mounted || answer == null) return;
    if (_aiming) _stopAim();
    setState(() {
      _customObserver = answer.location;
      _savingObserver = true;
      _observerNotice = null;
    });
    _refreshSearchSky();
    try {
      await _observerStore.save(answer.location);
    } catch (_) {
      if (mounted) {
        setState(
          () => _observerNotice =
              'Location change applies for this session only.',
        );
      }
    } finally {
      if (mounted) setState(() => _savingObserver = false);
    }
  }

  Future<void> _search(List<SkyObject> bodies) async {
    final request = ++_searchRequest;
    final delegate = _ObjectSearch(_catalogSearch, bodies, _searchSky());
    _activeSearch = delegate;
    try {
      final selected = await showSearch<SkyObject?>(
        context: context,
        delegate: delegate,
      );
      if (!mounted || selected == null) return;
      setState(() => _selection = selected.id);
      _view.value = Matrix4.identity();
    } finally {
      // showSearch returns when popped, before the route's exit animation
      // removes text-field and animation listeners from the delegate.
      await delegate.routeCompleted;
      if (identical(_activeSearch, delegate)) _activeSearch = null;
      delegate.dispose();
      if (kIsWeb && request == _searchRequest) {
        // Object queries are not autofill data. Leaving the context open
        // retains hidden browser forms for every completed search.
        TextInput.finishAutofillContext(shouldSave: false);
      }
    }
  }

  Future<void> _showNearbyObjects(
    SkyObject current,
    Iterable<SkyObject> choices,
  ) async {
    final options = choices.toList(growable: false);
    if (options.isEmpty) return;
    final chosen = await showDialog<SkyObject>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text('Near ${current.name}'),
        contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Text('These markers are close together at this zoom.'),
            ),
            for (final object in options.take(nearbySkyLimit))
              ListTile(
                title: Text(object.name),
                subtitle: object.alias.isNotEmpty
                    ? Text(object.alias)
                    : object.isPlanetary
                    ? const Text('Solar system')
                    : object.deepSkyType == null
                    ? null
                    : Text(object.deepSkyType!),
                onTap: () => Navigator.pop(context, object),
              ),
            if (options.length > nearbySkyLimit)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  'Showing the closest objects. Use Search for more.',
                ),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    if (!mounted || chosen == null) return;
    // Keep the current pan and zoom when switching between near markers.
    setState(() => _selection = chosen.id);
  }

  @override
  Widget build(BuildContext context) {
    final frame = SkyFrame(_mapTime, _lat, _lon);
    final bodies = frame.solarSystem();
    var target = _catalogById[_selection];
    for (final object in bodies) {
      if (object.id == _selection) {
        target = object;
        break;
      }
    }
    final selected = target;
    final selectedPosition = selected == null ? null : frame.position(selected);
    final plotObjects = [
      ...bodies,
      ..._stars,
      if (_showDeepSky) ..._brightDeepSky,
      if (selected != null &&
          selected.isDeepSky &&
          (!_showDeepSky || selected.magnitude > 9))
        selected,
    ];
    final visible = <(SkyObject, Horizon)>[];
    for (final object in plotObjects) {
      if (!object.isPlanetary &&
          !object.isDeepSky &&
          object.magnitude > _magnitude &&
          object.id != _selection) {
        continue;
      }
      final p = frame.visiblePosition(object);
      if (p != null) visible.add((object, p));
    }
    final sunPosition = bodies.isEmpty ? null : frame.position(bodies.first);
    final light = sunPosition == null ? null : skyLight(sunPosition.alt);
    final clockText = frame.instant
        .toIso8601String()
        .split('.')
        .first
        .replaceFirst('T', ' ');

    return Scaffold(
      appBar: AppBar(
        title: const Text('Sky'),
        actions: [
          if (selected != null)
            IconButton(
              tooltip: 'Open observing planner',
              onPressed: () => _showObservingWindow(selected),
              icon: const Icon(Icons.schedule),
            ),
          IconButton(
            tooltip: 'Search sky objects',
            onPressed: _loading ? null : () => _search(bodies),
            icon: const Icon(Icons.search),
          ),
          if (widget.device.supported)
            IconButton(
              tooltip: _aiming
                  ? 'Stop following phone'
                  : 'Follow phone compass',
              isSelected: _aiming,
              onPressed: _loadingObserver ? null : _toggleAim,
              icon: const Icon(Icons.explore_outlined),
              selectedIcon: const Icon(Icons.explore),
            ),
          IconButton(
            tooltip: 'Set observer location',
            onPressed: _loadingObserver || _savingObserver ? null : _observer,
            icon: const Icon(Icons.place_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final chartSize = math.min(
              math.min(constraints.maxWidth, 620.0),
              math.max(240.0, constraints.maxHeight * .72),
            );
            _resizeChart(chartSize);
            return ListView(
              controller: _pageScroll,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 5,
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${_previewBase == null ? 'Live' : 'Preview (paused)'} · $clockText UTC',
                        semanticsLabel: 'Sky time $clockText UTC',
                      ),
                      TextButton.icon(
                        onPressed: _loadingObserver || _savingObserver
                            ? null
                            : _observer,
                        icon: const Icon(Icons.location_on_outlined, size: 17),
                        label: Text(
                          _loadingObserver
                              ? 'Loading observer location…'
                              : _customObserver != null
                              ? '${_lat.toStringAsFixed(3)}°, ${_lon.toStringAsFixed(3)}°'
                              : 'New Delhi (default)',
                        ),
                      ),
                    ],
                  ),
                ),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 6,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _loading || _loadingObserver
                          ? null
                          : _openTonight,
                      icon: const Icon(Icons.nights_stay_outlined),
                      label: const Text('Tonight'),
                    ),
                    OutlinedButton(
                      onPressed: _offset.inMinutes < -1380
                          ? null
                          : () =>
                                _setPreview(_offset - const Duration(hours: 1)),
                      child: const Text('−1 hour'),
                    ),
                    OutlinedButton(
                      onPressed: _previewBase == null
                          ? () => _setPreview(Duration.zero)
                          : _resumeLive,
                      child: Text(_previewBase == null ? 'Pause' : 'Live now'),
                    ),
                    OutlinedButton(
                      onPressed: _offset.inMinutes > 1380
                          ? null
                          : () =>
                                _setPreview(_offset + const Duration(hours: 1)),
                      child: const Text('+1 hour'),
                    ),
                  ],
                ),
                if (_previewBase != null)
                  SizedBox(
                    width: 420,
                    child: Slider(
                      min: -1440,
                      max: 1440,
                      divisions: 192,
                      value: _offset.inMinutes.toDouble(),
                      label: '${_offset.inMinutes} minutes',
                      semanticFormatterCallback: (value) =>
                          'Preview offset ${value.round()} minutes',
                      onChanged: (value) =>
                          _setPreview(Duration(minutes: value.round())),
                    ),
                  ),
                if (_observerNotice case final notice?)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(notice, textAlign: TextAlign.center),
                  ),
                if (_loading)
                  const LinearProgressIndicator(
                    semanticsLabel: 'Loading sky catalogs',
                  ),
                if (_loadError != null)
                  Center(
                    child: TextButton(
                      onPressed: () {
                        setState(() {
                          _loading = true;
                          _loadError = null;
                        });
                        _loadCatalogs();
                      },
                      child: Text('$_loadError Tap to retry.'),
                    ),
                  ),
                if (!_aiming)
                  _SkyZoomToolbar(controller: _view, chartSize: chartSize),
                if (_aimNotice case final notice?)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(notice, textAlign: TextAlign.center),
                  ),
                Center(
                  child: SizedBox.square(
                    key: _chartKey,
                    dimension: chartSize,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          InteractiveViewer(
                            panEnabled: !_aiming,
                            scaleEnabled: !_aiming,
                            // Cancel any old-size gesture inertia on rotation.
                            key: ValueKey(chartSize),
                            transformationController: _view,
                            minScale: _minMapZoom,
                            maxScale: _maxMapZoom,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTapUp: (d) {
                                // InteractiveViewer transforms hit-test coordinates
                                // into child space. Keep the hit target screen-sized.
                                final labelId = _labelLayout.hit(
                                  d.localPosition,
                                );
                                if (labelId != null &&
                                    visible.any(
                                      (entry) => entry.$1.id == labelId,
                                    )) {
                                  setState(() => _selection = labelId);
                                  return;
                                }
                                SkyObject? nearest;
                                var best = 21 / _view.value.getMaxScaleOnAxis();
                                for (final point in visible) {
                                  final delta =
                                      (_plot(point.$2, Size.square(chartSize)) -
                                              d.localPosition)
                                          .distance;
                                  if (delta < best) {
                                    best = delta;
                                    nearest = point.$1;
                                  }
                                }
                                final picked = nearest;
                                if (picked != null) {
                                  setState(() => _selection = picked.id);
                                }
                              },
                              child: CustomPaint(
                                painter: _SkyChart(
                                  points: visible,
                                  labelLayout: _labelLayout,
                                  selectedId: _selection,
                                  light: light,
                                ),
                                child: Semantics(
                                  label:
                                      'Horizon map. North is up. Use search to select an object by name.',
                                  child: const SizedBox.expand(),
                                ),
                              ),
                            ),
                          ),
                          if (_aiming && (_aimReading?.altitude ?? -1) >= 0)
                            const IgnorePointer(
                              child: Center(child: Icon(Icons.add, size: 32)),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: Center(
                    child: Text(
                      light == SkyLight.daylight
                          ? 'Daylight · Stars plotted by position, not visibility'
                          : '${_lightLabel(light)} · ${visible.length} objects above the geometric horizon',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                if (selected != null && selectedPosition != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: _ObjectCard(
                      object: selected,
                      position: selectedPosition,
                      equatorial: frame.equatorial(selected),
                      onClear: () => setState(() => _selection = null),
                      onPlan: () => _showObservingWindow(selected),
                      nearbyAction: selectedPosition.alt < 0
                          ? null
                          : Builder(
                              builder: (_) {
                                final nearby = findNearbySkyObjects(
                                  selected: selected,
                                  position: selectedPosition,
                                  plotted: visible,
                                  radius: _radius(Size.square(chartSize)),
                                );
                                if (nearby.isEmpty) {
                                  return const SizedBox.shrink();
                                }
                                return ValueListenableBuilder(
                                  valueListenable: _view,
                                  builder: (_, matrix, _) {
                                    final choices = overlappingSkyObjectsAtZoom(
                                      nearby,
                                      matrix.getMaxScaleOnAxis(),
                                    );
                                    return choices.isEmpty
                                        ? const SizedBox.shrink()
                                        : TextButton.icon(
                                            onPressed: () => _showNearbyObjects(
                                              selected,
                                              choices,
                                            ),
                                            icon: const Icon(
                                              Icons.layers_outlined,
                                            ),
                                            label: const Text('Nearby objects'),
                                          );
                                  },
                                );
                              },
                            ),
                      onShowOnMap: selectedPosition.alt >= 0
                          ? () => _showOnMap(selectedPosition, chartSize)
                          : null,
                    ),
                  )
                else
                  const Padding(
                    padding: EdgeInsets.all(10),
                    child: Text(
                      'Tap an object or use Search for its live coordinates.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 420,
                        child: Column(
                          children: [
                            Text(
                              'Star magnitude: ${_magnitude.toStringAsFixed(1)}',
                            ),
                            Slider(
                              min: 2,
                              max: 6.5,
                              divisions: 9,
                              value: _magnitude,
                              label: _magnitude.toStringAsFixed(1),
                              onChanged: (value) =>
                                  setState(() => _magnitude = value),
                              semanticFormatterCallback: (value) =>
                                  'Star magnitude limit ${value.toStringAsFixed(1)}',
                            ),
                          ],
                        ),
                      ),
                      FilterChip(
                        label: const Text('Plot brighter deep-sky objects'),
                        tooltip:
                            'Plots catalog V magnitude 9 or brighter; search includes all objects',
                        selected: _showDeepSky,
                        onSelected: (value) =>
                            setState(() => _showDeepSky = value),
                      ),
                      Text(
                        '${_stars.length} stars, $_deepSkyCount deep-sky objects, Sun, Moon and 7 planets. '
                        'Positions update every second; approximate, not telescope alignment data. '
                        'Terrain, refraction, weather and light pollution are not modeled.',
                        style: Theme.of(context).textTheme.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                      TextButton(
                        onPressed: () => showAboutDialog(
                          context: context,
                          applicationName: 'Celestify Sky',
                          children: const [
                            Text(
                              'HYG Database v4.1, David Nash / Astronomy Nexus. '
                              'Star catalog subset, CC BY-SA 4.0. Archived source: '
                              'github.com/astronexus/HYG-Database. '
                              'License: creativecommons.org/licenses/by-sa/4.0/.',
                            ),
                            SizedBox(height: 8),
                            Text(
                              'OpenNGC, Mattia Verga: adapted deep-sky catalog, '
                              'CC BY-SA 4.0. github.com/mattiaverga/OpenNGC.',
                            ),
                            SizedBox(height: 8),
                            Text(
                              'Planet positions: NASA/JPL approximate elements, '
                              'ssd.jpl.nasa.gov/planets/approx_pos.html. '
                              'Lunar approximation: Paul Schlyter, '
                              'stjarnhimlen.se/comp/ppcomp.html.',
                            ),
                          ],
                        ),
                        child: const Text('Data and accuracy'),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SkyZoomToolbar extends StatelessWidget {
  const _SkyZoomToolbar({required this.controller, required this.chartSize});

  final TransformationController controller;
  final double chartSize;

  void _zoom(double factor) {
    final current = controller.value.getMaxScaleOnAxis();
    final target = (current * factor).clamp(_minMapZoom, _maxMapZoom);
    if (target == _minMapZoom) {
      controller.value = Matrix4.identity();
      return;
    }
    final center = Offset(chartSize / 2, chartSize / 2);
    final anchor = controller.toScene(center);
    // Keep the point at the viewport center in place unless doing so
    // would leave a blank margin past the edge of the chart.
    controller.value = _centerChart(anchor, chartSize, target);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Matrix4>(
      valueListenable: controller,
      builder: (_, matrix, _) {
        final zoom = matrix.getMaxScaleOnAxis();
        final label = zoom.toStringAsFixed(zoom % 1 == 0 ? 0 : 1);
        final targetStyle = IconButton.styleFrom(
          minimumSize: const Size.square(48),
          tapTargetSize: MaterialTapTargetSize.padded,
          visualDensity: VisualDensity.standard,
        );
        return Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 4,
          children: [
            IconButton(
              tooltip: 'Zoom out',
              style: targetStyle,
              onPressed: zoom <= _minMapZoom
                  ? null
                  : () => _zoom(1 / _mapZoomStep),
              icon: const Icon(Icons.remove),
            ),
            Text('$label×', semanticsLabel: 'Map zoom $label times'),
            IconButton(
              tooltip: 'Zoom in',
              style: targetStyle,
              onPressed: zoom >= _maxMapZoom ? null : () => _zoom(_mapZoomStep),
              icon: const Icon(Icons.add),
            ),
            IconButton(
              tooltip: 'Reset map zoom',
              style: targetStyle,
              onPressed: matrix.isIdentity()
                  ? null
                  : () => controller.value = Matrix4.identity(),
              icon: const Icon(Icons.center_focus_strong),
            ),
          ],
        );
      },
    );
  }
}

class _ObserverEdit {
  const _ObserverEdit(this.location);
  final ObserverLocation? location;
}

class _ObserverDialog extends StatefulWidget {
  const _ObserverDialog({
    required this.location,
    required this.canReset,
    required this.device,
  });
  final SkyDevice device;
  final ObserverLocation location;
  final bool canReset;

  @override
  State<_ObserverDialog> createState() => _ObserverDialogState();
}

class _ObserverDialogState extends State<_ObserverDialog> {
  final _form = GlobalKey<FormState>();
  bool _locating = false;
  String? _locationMessage;

  Future<void> _locate() async {
    setState(() {
      _locating = true;
      _locationMessage = 'Getting your device location…';
    });
    try {
      final location = await widget.device.locate();
      if (!mounted) return;
      _lat.text = location.latitude.toStringAsFixed(5);
      _lon.text = location.longitude.toStringAsFixed(5);
      setState(
        () => _locationMessage =
            'Location found. Tap Apply location to use and save it.',
      );
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _locationMessage = switch (error) {
          PlatformException(code: 'denied') =>
            'Location permission was denied. Enter coordinates instead, or allow access in Android Settings.',
          PlatformException(code: 'timeout') =>
            'No location fix. Try outdoors or enter coordinates manually.',
          _ =>
            'Device location is unavailable. Turn on Android Location or enter coordinates manually.',
        },
      );
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  late final TextEditingController _lat = TextEditingController(
    text: widget.location.latitude.toString(),
  );
  late final TextEditingController _lon = TextEditingController(
    text: widget.location.longitude.toString(),
  );

  @override
  void dispose() {
    _lat.dispose();
    _lon.dispose();
    super.dispose();
  }

  String? _coordinate(String? text, double limit) {
    final number = double.tryParse(text?.trim().replaceAll(',', '.') ?? '');
    if (number == null || !number.isFinite || number.abs() > limit) {
      return 'Enter a number from −${limit.toInt()} to ${limit.toInt()}.';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      title: const Text('Observer location'),
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Latitude: north positive. Longitude: east positive. '
              'Celestify uses these coordinates offline.',
            ),
            if (widget.device.supported)
              TextButton.icon(
                onPressed: _locating ? null : _locate,
                icon: const Icon(Icons.my_location),
                label: const Text('Use my location'),
              ),
            if (_locationMessage case final message?)
              Semantics(liveRegion: true, child: Text(message)),
            TextFormField(
              enabled: !_locating,
              controller: _lat,
              decoration: const InputDecoration(labelText: 'Latitude'),
              keyboardType: const TextInputType.numberWithOptions(
                signed: true,
                decimal: true,
              ),
              validator: (value) => _coordinate(value, 90),
            ),
            TextFormField(
              enabled: !_locating,
              controller: _lon,
              decoration: const InputDecoration(labelText: 'Longitude'),
              keyboardType: const TextInputType.numberWithOptions(
                signed: true,
                decimal: true,
              ),
              validator: (value) => _coordinate(value, 180),
            ),
          ],
        ),
      ),
      actions: [
        if (widget.canReset)
          TextButton(
            onPressed: () => Navigator.pop(context, const _ObserverEdit(null)),
            child: const Text('Reset to New Delhi'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _locating
              ? null
              : () {
                  if (!_form.currentState!.validate()) return;
                  final location = ObserverLocation.tryCreate(
                    double.tryParse(_lat.text.trim().replaceAll(',', '.')),
                    double.tryParse(_lon.text.trim().replaceAll(',', '.')),
                  );
                  if (location != null) {
                    Navigator.pop(context, _ObserverEdit(location));
                  }
                },
          child: const Text('Apply location'),
        ),
      ],
    );
  }
}

// A single epoch for both catalog rows and moving solar-system targets.
class _SearchSky {
  _SearchSky(this.frame, this.paused);

  final SkyFrame frame;
  final bool paused;
  late final _bodies = {for (final body in frame.solarSystem()) body.id: body};

  String horizonLabel(SkyObject object) {
    final current = object.isPlanetary ? _bodies[object.id] : object;
    final status = current == null
        ? 'Position unavailable'
        : frame.position(current).alt >= 0
        ? 'Above geometric horizon'
        : 'Below geometric horizon';
    return '$status · ${paused ? 'Paused map' : 'Live map'}';
  }
}

class _ObjectSearch extends SearchDelegate<SkyObject?> {
  _ObjectSearch(this.index, this.bodies, _SearchSky initial)
    : sky = ValueNotifier(initial),
      super(searchFieldLabel: 'Name, Messier, NGC, IC or HIP');
  final SkySearchIndex index;
  final List<SkyObject> bodies;
  final ValueNotifier<_SearchSky> sky;
  Future<Object?>? routeCompleted;

  @override
  void dispose() {
    sky.dispose();
    super.dispose();
  }

  @override
  List<Widget> buildActions(BuildContext context) => [
    IconButton(
      onPressed: () => query = '',
      tooltip: 'Clear search',
      icon: const Icon(Icons.clear),
    ),
  ];
  @override
  Widget buildLeading(BuildContext context) {
    routeCompleted ??= ModalRoute.of(context)?.completed;
    return IconButton(
      onPressed: () => close(context, null),
      tooltip: 'Back',
      icon: const Icon(Icons.arrow_back),
    );
  }

  @override
  Widget buildResults(BuildContext context) => _list(context);
  @override
  Widget buildSuggestions(BuildContext context) => _list(context);

  Widget _list(BuildContext context) {
    final matching = index.search(query, bodies: bodies);
    if (matching.isEmpty) {
      return const Center(child: Text('No matching catalog objects.'));
    }
    return ListView.builder(
      itemCount: matching.length,
      itemBuilder: (_, i) {
        final object = matching[i];
        final description = object.isPlanetary
            ? 'Solar system'
            : [
                if (object.alias.isNotEmpty) object.alias,
                if (object.deepSkyType != null) object.deepSkyType!,
                if (object.magnitude.isFinite)
                  'Magnitude ${object.magnitude.toStringAsFixed(2)}',
              ].join(' · ');
        return ListTile(
          leading: Icon(
            object.isPlanetary
                ? Icons.public
                : object.isDeepSky
                ? Icons.blur_on
                : Icons.star_outline,
          ),
          title: Text(object.name),
          subtitle: ValueListenableBuilder(
            valueListenable: sky,
            builder: (_, epoch, _) => Text(
              [
                epoch.horizonLabel(object),
                if (description.isNotEmpty) description,
              ].join(' · '),
            ),
          ),
          onTap: () => close(context, object),
        );
      },
    );
  }
}

class _ObjectCard extends StatelessWidget {
  const _ObjectCard({
    required this.object,
    required this.position,
    required this.equatorial,
    required this.onClear,
    required this.onPlan,
    required this.onShowOnMap,
    this.nearbyAction,
  });
  final SkyObject object;
  final Horizon position;
  final Equatorial equatorial;
  final VoidCallback onClear, onPlan;
  final VoidCallback? onShowOnMap;
  final Widget? nearbyAction;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    object.name,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  onPressed: onClear,
                  tooltip: 'Clear selected object',
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Wrap(
              spacing: 16,
              runSpacing: 5,
              children: [
                Text('Alt ${position.alt.toStringAsFixed(2)}°'),
                Text('Az ${position.az.toStringAsFixed(2)}°'),
                Text('RA ${(equatorial.ra / 15).toStringAsFixed(3)}h'),
                Text('Dec ${equatorial.dec.toStringAsFixed(2)}°'),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              position.alt < 0 ? 'Below your horizon' : 'Above your horizon',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const Text(
              'RA/Dec: mean of date · Alt/Az: geometric, azimuth from north',
            ),
            Wrap(
              spacing: 8,
              children: [
                if (onShowOnMap != null)
                  TextButton.icon(
                    onPressed: onShowOnMap,
                    icon: const Icon(Icons.center_focus_strong),
                    label: const Text('Show on map'),
                  ),
                ?nearbyAction,
                TextButton.icon(
                  onPressed: onPlan,
                  icon: const Icon(Icons.schedule),
                  label: const Text('Plan next 24 hours'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _lightLabel(SkyLight? light) => switch (light) {
  SkyLight.daylight => 'Daylight',
  SkyLight.civilTwilight => 'Civil twilight',
  SkyLight.nauticalTwilight => 'Nautical twilight',
  SkyLight.astronomicalTwilight => 'Astronomical twilight',
  SkyLight.night => 'Night',
  null => 'Sun position unavailable',
};

String _utcMinute(DateTime time) =>
    '${time.toUtc().toIso8601String().substring(0, 16).replaceFirst('T', ' ')} UTC';

double _radius(Size size) => math.min(size.width, size.height) * .435;
Matrix4 _centerChart(Offset anchor, double size, double zoom) {
  final center = size / 2;
  final boundary = size * (1 - zoom);
  return Matrix4.diagonal3Values(zoom, zoom, zoom)..setTranslationRaw(
    (center - anchor.dx * zoom).clamp(boundary, 0),
    (center - anchor.dy * zoom).clamp(boundary, 0),
    0,
  );
}

Offset _plot(Horizon p, Size size) {
  final center = size.center(Offset.zero);
  final angle = p.az * math.pi / 180;
  final radius = _radius(size) * (90 - p.alt) / 90;
  return center + Offset(radius * math.sin(angle), -radius * math.cos(angle));
}

class _SkyChart extends CustomPainter {
  const _SkyChart({
    required this.points,
    required this.labelLayout,
    required this.selectedId,
    required this.light,
  });
  final List<(SkyObject, Horizon)> points;
  final SkyLabelLayout labelLayout;
  final String? selectedId;
  final SkyLight? light;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = _radius(size);
    final background = Paint()..color = const Color(0xff08111f);
    canvas.drawRect(Offset.zero & size, background);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = switch (light) {
          SkyLight.daylight => const Color(0xff254c6c),
          SkyLight.civilTwilight => const Color(0xff213755),
          SkyLight.nauticalTwilight => const Color(0xff192943),
          SkyLight.astronomicalTwilight => const Color(0xff132036),
          SkyLight.night || null => const Color(0xff0b172a),
        },
    );
    final grid = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .7
      ..color = const Color(0xff52657e);
    for (final factor in [1.0, 2 / 3, 1 / 3]) {
      canvas.drawCircle(center, radius * factor, grid);
    }
    for (var i = 0; i < 8; i++) {
      final a = math.pi * i / 4;
      canvas.drawLine(
        center,
        center + Offset(math.sin(a) * radius, -math.cos(a) * radius),
        grid,
      );
    }
    final fixed = [
      _fixedLabel(canvas, 'N', center + Offset(0, -radius - 13)),
      _fixedLabel(canvas, 'E', center + Offset(radius + 12, 0)),
      _fixedLabel(canvas, 'S', center + Offset(0, radius + 13)),
      _fixedLabel(canvas, 'W', center + Offset(-radius - 12, 0)),
      _fixedLabel(canvas, '90°', center + const Offset(12, -7), small: true),
    ];
    final labels = <(SkyObject, Offset, bool)>[];
    final starPaint = Paint();
    // Stars first; solar-system symbols must stay visible above dense stars.
    for (final item in points.where(
      (entry) => !entry.$1.isPlanetary && !entry.$1.isDeepSky,
    )) {
      final star = item.$1;
      final brightness = (1 - (star.magnitude + 1) / 9).clamp(.28, 1.0);
      starPaint.color = Color.lerp(
        const Color(0xff08111f),
        const Color(0xffe2ecff),
        brightness.toDouble(),
      )!;
      canvas.drawCircle(
        _plot(item.$2, size),
        (2.4 - star.magnitude * .27).clamp(.65, 3.0).toDouble(),
        starPaint,
      );
    }
    final deep = Paint()
      ..color = const Color(0xff8ab8e5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final item in points.where((entry) => entry.$1.isDeepSky)) {
      final p = _plot(item.$2, size);
      canvas.drawRect(Rect.fromCenter(center: p, width: 5, height: 5), deep);
    }
    for (final item in points.where((entry) => entry.$1.isPlanetary)) {
      final body = item.$1;
      final p = _plot(item.$2, size);
      starPaint.color = body.id == 'moon'
          ? const Color(0xffc7e3f8)
          : const Color(0xffffc16b);
      canvas.drawCircle(p, 3.4, starPaint);
      if (body.id != selectedId) labels.add((body, p, false));
    }
    for (final item in points) {
      if (item.$1.id != selectedId) continue;
      final p = _plot(item.$2, size);
      canvas.drawCircle(
        p,
        8.5,
        Paint()
          ..color = const Color(0xff80f2ed)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );
      labels.add((item.$1, p, true));
      break;
    }
    final bounds = (Offset.zero & size).deflate(4);
    final text = <String, TextPainter>{};
    try {
      final requests = <SkyLabelRequest>[];
      for (final (object, anchor, selected) in labels) {
        final painter = _text(object.name, small: !selected)
          ..layout(maxWidth: math.max(0, bounds.width));
        text[object.id] = painter;
        requests.add((
          id: object.id,
          anchor: anchor,
          textSize: painter.size,
          selected: selected,
        ));
      }
      final placements = labelLayout.place(
        bounds: bounds,
        requests: requests,
        fixedLabels: fixed,
        markers: [
          for (final r in requests)
            Rect.fromCircle(center: r.anchor, radius: r.selected ? 9.5 : 4),
        ],
      );
      for (final r in requests) {
        final placement = placements[r.id];
        if (placement == null || !placement.leader) continue;
        final rect = placement.rect;
        final edge = Offset(
          r.anchor.dx.clamp(rect.left, rect.right),
          r.anchor.dy.clamp(rect.top, rect.bottom),
        );
        final delta = edge - r.anchor;
        final markerRadius = r.selected ? 9.5 : 4.0;
        if (delta.distance <= markerRadius) continue;
        final paint = Paint()
          ..strokeWidth = .8
          ..color = r.selected
              ? const Color(0xff80f2ed)
              : const Color(0xffaebdd3);
        canvas.drawLine(
          r.anchor + delta / delta.distance * markerRadius,
          edge,
          paint,
        );
      }
      for (final entry in placements.entries) {
        text[entry.key]!.paint(canvas, entry.value.rect.topLeft);
      }
    } finally {
      for (final painter in text.values) {
        painter.dispose();
      }
    }
  }

  Rect _fixedLabel(
    Canvas canvas,
    String label,
    Offset at, {
    bool small = false,
  }) {
    final painter = _text(label, small: small)..layout();
    final rect = Rect.fromCenter(
      center: at,
      width: painter.width,
      height: painter.height,
    );
    painter.paint(canvas, rect.topLeft);
    painter.dispose();
    return rect;
  }

  TextPainter _text(String label, {required bool small}) => TextPainter(
    text: TextSpan(
      text: label,
      style: TextStyle(
        color: const Color(0xffe9f1fb),
        fontSize: small ? 9 : 12,
        shadows: const [Shadow(color: Color(0xff08111f), blurRadius: 3)],
        fontWeight: FontWeight.w600,
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
    ellipsis: '…',
  );

  @override
  bool shouldRepaint(covariant _SkyChart oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.selectedId != selectedId ||
      oldDelegate.light != light;
}
