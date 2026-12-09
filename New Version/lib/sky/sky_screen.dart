import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show FontFeature;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ui/sky_night_vision.dart';
import 'device_sky.dart';
import 'nearby_sky_objects.dart';
import 'observer_location.dart';
import 'observing_window.dart';
import 'sky_camera.dart';
import 'sky_coordinate_grid.dart';
import 'sky_constellation_layer.dart';
import 'sky_label_layout.dart';
import 'sky_math.dart';
import 'sky_milky_way_layer.dart';
import 'sky_orbit_picker.dart';
import 'sky_orbits.dart';
import 'sky_photo_overlay.dart';
import 'sky_profile_catalog.dart';
import 'sky_profile_sheet.dart';
import 'sky_map_gestures.dart';
import 'sky_search_index.dart';
import 'sky_symbols.dart';
import 'sky_time.dart';
import 'sky_visibility_graph.dart';
import 'tonight.dart';
import 'tonight_dialog.dart';

const _mapZoomStep = 1.5;
const _targetMapZoom = 2.25;
const _skyOverlayColor = Color(0xec0d0d11);

const _catalogLoadTimeout = Duration(seconds: 10);

enum _ProfileAction { closeUp, track, plan }

const _catalogAssets = ['assets/sky_stars.json', 'assets/sky_deep_sky.json'];

class SkyScreen extends StatefulWidget {
  const SkyScreen({
    super.key,
    this.clock,
    this.catalogBundle,
    this.observerStore,
    this.initialTarget,
    this.startExpanded = false,
    this.device = const AndroidSkyDevice(),
    this.bookmarks = const DeviceTonightBookmarks(),
  });

  final DateTime Function()? clock;
  final AssetBundle? catalogBundle;
  final ObserverLocationStore? observerStore;
  final TonightTarget? initialTarget;
  final bool startExpanded;
  final SkyDevice device;
  final TonightBookmarks bookmarks;

  @override
  State<SkyScreen> createState() => _SkyScreenState();
}

class _SkyScreenState extends State<SkyScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  final _view = ValueNotifier(SkyCamera.home);
  final _pageScroll = ScrollController();
  // Only the chart in the scrollable controls needs ensureVisible. Using
  // this key in fullscreen too would reparent the whole chart between trees.
  final _compactChartKey = GlobalKey();
  late bool _expandedMap = widget.startExpanded;
  bool _backToControls = false;
  bool _initialTargetApplied = false;
  SkyObject? _targetFallback;
  String? _closeUpId;
  SkyDirection? _closeUpDirection;
  final _labelLayout = SkyLabelLayout();
  final _labelText = _SkyLabelTextCache();
  final _coordinateGrid = SkyCoordinateGrid();
  bool _showCoordinateGrid = true;
  final _milkyWay = SkyMilkyWayLayer();
  bool _showMilkyWay = false;
  bool _showOrbits = false;
  SkyOrbitTrack? _trackedOrbit;
  SkyOrbitTrack? _importedIss;
  bool _issChanged = false;
  bool _orbitDialogOpen = false;
  static const _issKey = 'celestify.sky.iss-tle.v1';

  List<SkyOrbitTrack> get _orbits => [
    for (final track in defaultSkyOrbits)
      track.id == SkyOrbitTrack.issId ? _importedIss ?? track : track,
  ];
  final _constellationLayer = SkyConstellationLayer();
  bool _showConstellations = false;
  bool _showConstellationArtwork = false;
  SkyObject? _tracking;
  bool _showTimeControls = false;
  bool _timePickerOpen = false;
  int _timeRate = 0;
  int _speed = 60;
  String get _timeMode => _previewBase == null
      ? 'Live'
      : _timeRate == 0
      ? 'Preview (paused)'
      : 'Preview (${_timeRate < 0 ? '−' : '+'}${_timeRate.abs()}×)';
  late final Ticker _aimTicker = createTicker(_animateAim);
  Duration _lastAimFrame = Duration.zero;
  SkyDirection? _aimTarget;
  SkyDirection? _aimScreenUp;
  late DateTime _now;
  DateTime? _previewBase;
  Duration _offset = Duration.zero;
  DateTime _readClock() => (widget.clock?.call() ?? DateTime.now()).toUtc();
  DateTime get _mapTime => (_previewBase ?? _now).add(_offset);
  List<SkyObject> _stars = const [];
  List<SkyObject> _plottedStars = const [];
  int _deepSkyCount = 0;
  List<SkyObject> _brightDeepSky = const [];
  bool _showDeepSky = true;
  Map<String, SkyObject> _catalogById = const {};
  SkySearchIndex _catalogSearch = SkySearchIndex(const []);
  String? _selection;
  Set<String> _photoAssets = const {};
  bool _profileOpen = false;

  ModalRoute<dynamic>? _skyRoute;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _skyRoute = ModalRoute.of(context);
  }

  // A delayed route result can arrive while this element is being removed.
  // Use the route captured while active rather than a new inherited lookup.
  bool get _skyRouteIsCurrent => mounted && (_skyRoute?.isCurrent ?? true);

  Future<void> _loadPhotoIndex() async {
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      final photos = manifest
          .listAssets()
          .where(
            (path) =>
                path.startsWith('assets/sky_photos/') && path.endsWith('.jpg'),
          )
          .toSet();
      if (mounted && photos.isNotEmpty) setState(() => _photoAssets = photos);
    } catch (_) {
      // Optional photos must not block the offline catalog.
    }
  }

  Future<void> _openProfile(SkyObject object) async {
    if (!_skyRouteIsCurrent || _profileOpen || _activeSearch != null) return;
    _profileOpen = true;
    final frame = SkyFrame(_mapTime, _lat, _lon);
    final position = skyRegionKind(object.id) == null
        ? frame.position(object)
        : null;
    final window = position == null
        ? null
        : observingWindow(
            object,
            frame.instant,
            _lat,
            _lon,
            includeDarkness: false,
          );
    final wasTracking = _tracking?.id == object.id;
    try {
      Future<Object?>? sheetRemoved;
      final action = await showModalBottomSheet<_ProfileAction>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        constraints: const BoxConstraints(maxWidth: 620),
        builder: (context) {
          final sheet = ModalRoute.of(context);
          sheetRemoved ??= sheet?.completed;
          return SkyProfileSheet(
            object: object,
            frame: frame,
            paused: _previewBase != null && _timeRate == 0,
            horizonWindow: window,
            isTracking: wasTracking,
            onPlan: position == null
                ? null
                : () {
                    if (sheet?.isCurrent == true)
                      Navigator.pop(context, _ProfileAction.plan);
                  },
            onTrack: position == null
                ? null
                : () {
                    if (sheet?.isCurrent == true) {
                      Navigator.pop(context, _ProfileAction.track);
                    }
                  },
            photoAsset: skyPhotoAsset(object.id, _photoAssets),
            onCloseUp: position == null
                ? null
                : () {
                    if (sheet?.isCurrent == true) {
                      Navigator.pop(context, _ProfileAction.closeUp);
                    }
                  },
          );
        },
      );
      // A pop result arrives while the sheet is still in the overlay. Do not
      // replace the chart tree (and its inherited dependencies) mid-dismissal.
      await sheetRemoved;
      if (action == _ProfileAction.plan &&
          _skyRouteIsCurrent &&
          position != null) {
        _showObservingWindow(object);
      }
      if (action == _ProfileAction.track &&
          _skyRouteIsCurrent &&
          position != null) {
        _toggleTracking(object);
      }
      if (action == _ProfileAction.closeUp &&
          _skyRouteIsCurrent &&
          position != null) {
        final current = SkyFrame(_mapTime, _lat, _lon);
        final target = object.isPlanetary
            ? current.solarSystem().where((o) => o.id == object.id).firstOrNull
            : object;
        if (target == null) return;
        setState(() {
          _select(target.id);
          if (!_expandedMap) {
            _expandedMap = true;
            _backToControls = true;
          }
        });
        await _zoomToSelected(target, current.position(target));
      }
    } finally {
      _profileOpen = false;
    }
  }

  void _tapObject(SkyObject object) {
    if (!_skyRouteIsCurrent || _profileOpen || _activeSearch != null) return;
    setState(() => _select(object.id));
    unawaited(_openProfile(object));
  }

  void _select(String? id) {
    _trackedOrbit = null;
    if (_tracking?.id != id) _tracking = null;
    _selection = id;
  }

  void _toggleTracking(SkyObject object) {
    if (_tracking?.id == object.id) {
      setState(() {
        _tracking = null;
        _closeUpId = null;
        _closeUpDirection = null;
      });
      return;
    }
    if (_aiming) _stopAim();
    setState(() {
      _select(object.id);
      _tracking = object;
    });
    _refreshSearchSky();
  }

  String? _loadError;
  bool _loading = true;
  Timer? _clock;
  Timer? _observerDeadline;
  ObserverLocationStore get _observerStore =>
      widget.observerStore ?? DeviceObserverLocationStore.instance;
  ObserverLocation? _customObserver;
  ObserverLocation get _location =>
      _customObserver ?? ObserverLocation.newDelhi;
  double get _lat => _location.latitude;
  double get _lon => _location.longitude;
  bool _loadingObserver = true;
  bool _savingObserver = false;
  String? _observerNotice;
  StreamSubscription<SkyAim>? _aimStream;
  SkyCamera? _manualView;
  SkyAim? _aimReading;
  String? _aimNotice;
  Timer? _aimDeadline;
  bool get _aiming => _manualView != null;

  void _stopAim({String? notice}) {
    _aimDeadline?.cancel();
    _aimTicker.stop();
    _aimTarget = null;
    _aimScreenUp = null;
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

  void _animateAim(Duration elapsed) {
    final target = _aimTarget;
    if (target == null) return;
    final delta = (elapsed - _lastAimFrame).inMicroseconds.clamp(0, 50000);
    _lastAimFrame = elapsed;
    final camera = _view.value;
    final screenUp = _aimScreenUp;
    if (camera.forward.dot(target) > .9999998 &&
        (screenUp == null || camera.up.dot(screenUp) > .9999998)) {
      final exact = camera.look(target);
      _view.value = screenUp == null ? exact : exact.alignScreenUp(screenUp, 1);
      _aimTicker.stop();
      return;
    }
    final blend = 1 - math.exp(-delta / 65000);
    final next = camera.easeToward(target, blend);
    _view.value = screenUp == null ? next : next.alignScreenUp(screenUp, blend);
  }

  void _centerAim(SkyAim reading) {
    final destination = SkyDirection.fromHorizon(
      Horizon(reading.azimuth, reading.altitude),
    );
    _aimScreenUp = reading.screenUp;
    if (_aimReading == null) {
      final next = _view.value.look(destination);
      _view.value = reading.screenUp == null
          ? next
          : next.alignScreenUp(reading.screenUp!, 1);
    }
    _aimTarget = destination;
    if (!_aimTicker.isActive) {
      _lastAimFrame = Duration.zero;
      _aimTicker.start();
    }
  }

  void _toggleAim() {
    if (_aiming) {
      _stopAim();
      return;
    }
    setState(() {
      _tracking = null;
      _trackedOrbit = null;
      _closeUpId = null;
      _closeUpDirection = null;
      _manualView = _view.value;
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
                : 'Following phone · approximate pointing';
            _centerAim(reading);
            _aimReading = reading;
            if (_aimNotice != notice) setState(() => _aimNotice = notice);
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

  void _filterPlottedStars() {
    _plottedStars = [
      for (final star in _stars)
        if (star.magnitude <= _magnitude) star,
    ];
  }

  int _catalogRequest = 0;
  int _searchRequest = 0;
  _ObjectSearch? _activeSearch;

  Future<void> _showOnMap(Horizon position, {double? zoom}) async {
    if (_aiming) _stopAim();
    final camera = _view.value;
    _view.value = camera
        .lookLevel(SkyDirection.fromHorizon(position))
        .withZoom(zoom ?? math.max(_targetMapZoom, camera.zoom));
    if (_expandedMap) return;
    // The chart can be outside ListView's cache on a short screen.
    if (_compactChartKey.currentContext == null && _pageScroll.hasClients) {
      _pageScroll.jumpTo(0);
      await WidgetsBinding.instance.endOfFrame;
    }
    final chart = _compactChartKey.currentContext;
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
    unawaited(_loadPhotoIndex());
    _loadObserver();
    unawaited(_loadIssElements());
    _startClock();
  }

  void _startClock() {
    _clock?.cancel();
    if (_previewBase == null) {
      _clock = Timer.periodic(
        _showOrbits
            ? const Duration(milliseconds: 250)
            : const Duration(seconds: 1),
        (_) => _tick(),
      );
    } else if (_timeRate != 0) {
      const step = Duration(milliseconds: 250);
      var previous = 0;
      _clock = Timer.periodic(step, (timer) {
        final delta = timer.tick - previous;
        previous = timer.tick;
        final raw = _mapTime.add(step * (_timeRate * delta));
        final bounded = boundedSkyTime(raw);
        setState(() {
          _previewBase = bounded;
          _offset = Duration.zero;
          if (bounded != raw) {
            _timeRate = 0;
            timer.cancel();
          }
        });
        _refreshSearchSky();
      });
    }
  }

  void _tick() {
    setState(() => _now = _readClock());
    _refreshSearchSky();
  }

  _SearchSky _searchSky() =>
      _SearchSky(SkyFrame(_mapTime, _lat, _lon), _previewBase != null);

  Future<void> _zoomToSelected(SkyObject object, Horizon position) async {
    await _showOnMap(position, zoom: SkyCamera.maxZoom);
    if (!mounted || _selection != object.id) return;
    _closeUpId = object.id;
    _closeUpDirection = _view.value.forward;
  }

  void _refreshSearchSky() {
    if (_trackedOrbit case final track?) {
      final sample = track.positionAt(_mapTime, _lat, _lon);
      if (sample != null && !_aiming) {
        _view.value = _view.value.lookLevel(
          SkyDirection.fromHorizon(sample.horizon),
        );
      }
    }
    final search = _activeSearch;
    final anchor = _closeUpDirection;
    final camera = _view.value;
    final keepCloseUp =
        anchor != null &&
        _selection == _closeUpId &&
        !_aiming &&
        camera.zoom >= SkyCamera.detailZoom &&
        (camera.forward - anchor).length < 1e-8;
    if (anchor != null && !keepCloseUp) {
      _closeUpId = null;
      _closeUpDirection = null;
    }
    if (search == null && !keepCloseUp && _tracking == null) return;
    final sky = _searchSky();
    if (search != null) search.sky.value = sky;
    if (keepCloseUp || _tracking != null) {
      final locked = _tracking;
      final target = locked != null && !locked.isPlanetary
          ? locked
          : _selectedAt(() => sky.frame.solarSystem());
      if (target != null) {
        final next = camera.lookLevel(sky.frame.direction(target));
        if (keepCloseUp) _closeUpDirection = next.forward;
        _view.value = next;
      }
    }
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
      _offset = boundedSkyTime(
        _previewBase!.add(offset),
      ).difference(_previewBase!);
      _timeRate = 0;
    });
    _clock?.cancel();
    _refreshSearchSky();
  }

  void _playPreview(int direction) {
    setState(() {
      _previewBase = boundedSkyTime(_mapTime);
      _offset = Duration.zero;
      _timeRate = direction * _speed;
    });
    _startClock();
    _refreshSearchSky();
  }

  void _pausePreview() {
    if (_timeRate == 0) {
      _setPreview(Duration.zero);
    } else {
      _playPreview(0);
    }
  }

  Future<void> _chooseSkyTime() async {
    if (_timePickerOpen) return;
    _timePickerOpen = true;
    DateTime? time;
    try {
      time = await pickSkyTime(context, _mapTime);
    } finally {
      _timePickerOpen = false;
    }
    if (!mounted || time == null) return;
    setState(() {
      _previewBase = time;
      _offset = Duration.zero;
      _timeRate = 0;
    });
    _startClock();
    _refreshSearchSky();
  }

  void _resumeLive() {
    setState(() {
      _previewBase = null;
      _timeRate = 0;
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
    await _applyTonightTarget(selected);
  }

  void _maybeApplyInitialTarget() {
    final target = widget.initialTarget;
    if (_initialTargetApplied ||
        target == null ||
        _loading ||
        _loadingObserver) {
      return;
    }
    _initialTargetApplied = true;
    unawaited(_applyTonightTarget(target));
  }

  Future<void> _applyTonightTarget(TonightTarget selected) async {
    if (_aiming) _stopAim();
    setState(() {
      _select(selected.object.id);
      _targetFallback = selected.object;
      _previewBase = selected.best;
      _timeRate = 0;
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
    if (object != null) {
      await _showOnMap(frame.position(object));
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
                const SizedBox(height: 16),
                SkyVisibilityGraph(window: window),
                if (window.twilight case final schedule?) ...[
                  const SizedBox(height: 16),
                  AstronomicalTwilightSummary(schedule: schedule),
                ],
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
    _aimTicker.dispose();
    _view.dispose();
    _labelText.dispose();
    _coordinateGrid.dispose();
    _milkyWay.dispose();
    _constellationLayer.dispose();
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
          .map((row) => skyProfileCatalogObject(row as List<dynamic>))
          .toList(growable: false);
      if (!mounted || request != _catalogRequest) return;
      final search = SkySearchIndex([...decoded, ...deep, ...skyProfileExtras]);
      setState(() {
        _stars = decoded;
        _filterPlottedStars();
        _deepSkyCount = deep.length;
        _brightDeepSky = deep.where((object) => object.magnitude <= 9).toList()
          ..sort((a, b) {
            final brightness = a.magnitude.compareTo(b.magnitude);
            return brightness != 0 ? brightness : a.id.compareTo(b.id);
          });
        _catalogSearch = search;
        _catalogById = {
          for (final object in [...decoded, ...deep, ...skyProfileExtras])
            object.id: object,
        };
        _loading = false;
        _loadError = null;
      });
      _maybeApplyInitialTarget();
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
      _maybeApplyInitialTarget();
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
      _maybeApplyInitialTarget();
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
    if (!_skyRouteIsCurrent || _activeSearch != null || _profileOpen) return;
    final request = ++_searchRequest;
    final delegate = _ObjectSearch(_catalogSearch, bodies, _searchSky());
    _activeSearch = delegate;
    try {
      final selected = await showSearch<SkyObject?>(
        context: context,
        delegate: delegate,
      );
      await delegate.routeCompleted;
      if (!_skyRouteIsCurrent || selected == null) return;
      if (skyRegionKind(selected.id) != null) {
        _activeSearch = null;
        unawaited(_openProfile(selected));
        return;
      }
      setState(() => _select(selected.id));
      if (_aiming) _stopAim();
      final frame = _searchSky().frame;
      final target = selected.isPlanetary
          ? frame
                .solarSystem()
                .where((body) => body.id == selected.id)
                .firstOrNull
          : selected;
      if (target != null) {
        _view.value = _view.value.lookLevel(frame.direction(target));
      }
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
    setState(() => _select(chosen.id));
  }

  SkyObject? _selectedAt(List<SkyObject> Function() bodies) {
    final id = _selection;
    if (id == null) return null;
    final catalogMatch = _catalogById[id];
    if (catalogMatch != null) return catalogMatch;
    final fallback = _targetFallback;
    if (fallback != null && fallback.id == id && !fallback.isPlanetary) {
      return fallback;
    }
    return bodies().where((object) => object.id == id).firstOrNull;
  }

  Future<void> _loadIssElements() async {
    try {
      final text = await SharedPreferencesAsync().getString(_issKey);
      if (mounted && !_issChanged && text != null) {
        final track = SkyOrbitTrack.parseTle(text);
        setState(() => _importedIss = track);
      }
    } catch (_) {
      // Damaged or unavailable storage never blocks the bundled data.
    }
  }

  Future<void> _saveIssElements(SkyOrbitTrack? track) async {
    setState(() {
      _issChanged = true;
      _importedIss = track;
      if (track != null) _showOrbits = true;
      if (_trackedOrbit?.id == SkyOrbitTrack.issId) {
        _trackedOrbit = track;
      }
    });
    _startClock();
    _refreshSearchSky();
    try {
      final preferences = SharedPreferencesAsync();
      final data = track?.tleText;
      if (data == null) {
        await preferences.remove(_issKey);
      } else {
        await preferences.setString(_issKey, data);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('ISS data applies for this session only.'),
          ),
        );
      }
    }
  }

  Future<void> _chooseOrbit({String? focusId}) async {
    if (_orbitDialogOpen || !_skyRouteIsCurrent) return;
    _orbitDialogOpen = true;
    try {
      Future<Object?>? removed;
      final choice = await showDialog<SkyOrbitChoice>(
        context: context,
        builder: (context) {
          removed ??= ModalRoute.of(context)?.completed;
          final list = _orbits;
          return SkyOrbitPicker(
            tracks: focusId == null
                ? list
                : [
                    ...list.where((track) => track.id == focusId),
                    ...list.where((track) => track.id != focusId),
                  ],
            time: _mapTime,
            latitude: _lat,
            longitude: _lon,
            hasImportedIss: _importedIss != null,
            selectedId: _trackedOrbit?.id,
          );
        },
      );
      await removed;
      if (!_skyRouteIsCurrent || choice == null) return;
      if (choice.action == SkyOrbitAction.importIss) {
        final track = await readIssTle(context);
        if (mounted && track != null) {
          await _saveIssElements(track);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'ISS elements updated · ${orbitUtc(track.epoch)}',
                ),
              ),
            );
          }
        }
        return;
      }
      if (choice.action == SkyOrbitAction.restoreIss) {
        await _saveIssElements(null);
        return;
      }
      final track = choice.track;
      if (track == null) return;
      if (_trackedOrbit?.id == track.id &&
          choice.action == SkyOrbitAction.track) {
        setState(() => _trackedOrbit = null);
        return;
      }
      if (_aiming) _stopAim();
      setState(() {
        _select(null);
        _closeUpId = null;
        _closeUpDirection = null;
        _trackedOrbit = track;
        _showOrbits = true;
        if (choice.action == SkyOrbitAction.previewEpoch) {
          _previewBase = boundedSkyTime(track.epoch);
          _offset = Duration.zero;
          _timeRate = 0;
        }
      });
      _startClock();
      _refreshSearchSky();
    } finally {
      _orbitDialogOpen = false;
    }
  }

  Future<void> _toggleMilkyWay() async {
    setState(() => _showMilkyWay = !_showMilkyWay);
    if (!_showMilkyWay) return;
    await _milkyWay.load();
    if (mounted && _showMilkyWay) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final frame = SkyFrame(_mapTime, _lat, _lon);
    final colors = Theme.of(context).colorScheme;
    final nightVision = SkyNightVision.of(context);
    final bodies = frame.solarSystem();
    final selected = _selectedAt(() => bodies);
    final selectedPosition = selected == null ? null : frame.position(selected);
    final orbitLock = _trackedOrbit;
    final orbitSamples = <(SkyOrbitTrack, SkyOrbitPosition)>[
      if (_showOrbits)
        for (final track in _orbits)
          if (track.positionAt(_mapTime, _lat, _lon) case final point?)
            (track, point),
    ];
    final orbitLockPoint = orbitSamples
        .where((entry) => entry.$1.id == orbitLock?.id)
        .firstOrNull
        ?.$2;
    final photoAssetsById = {
      for (final id in skyPhotographedIds(_photoAssets))
        id: skyPhotoAsset(id, _photoAssets)!,
    };
    final plotObjects = <SkyObject>{
      ...bodies,
      ..._plottedStars,
      if (_showDeepSky) ..._brightDeepSky,
      if (_showDeepSky)
        for (final id in photoAssetsById.keys)
          if (_catalogById[id] case final object?)
            if (object.isDeepSky) object,
      if (selected != null && !selected.isPlanetary) selected,
    };
    final directions = <(SkyObject, SkyDirection)>[];
    // Only a plotted object can reveal a photo, but a tap is not required.
    final photoCandidates = <(SkyObject, SkyDirection, String)>[];
    for (final object in plotObjects) {
      if (!object.isPlanetary &&
          !object.isDeepSky &&
          object.magnitude > _magnitude &&
          object.id != _selection) {
        continue;
      }
      final direction = frame.direction(object);
      directions.add((object, direction));
      if (photoAssetsById[object.id] case final asset?) {
        photoCandidates.add((object, direction, asset));
      }
    }
    final sunPosition = bodies.isEmpty ? null : frame.position(bodies.first);
    final light = sunPosition == null ? null : skyLight(sunPosition.alt);
    final clockText = frame.instant
        .toIso8601String()
        .split('.')
        .first
        .replaceFirst('T', ' ');

    final timeButton = OutlinedButton.styleFrom(
      minimumSize: const Size(48, 42),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      tapTargetSize: MaterialTapTargetSize.padded,
    );

    final safe = MediaQuery.viewPaddingOf(context);
    Widget viewAltitude() => ValueListenableBuilder(
      valueListenable: _view,
      builder: (_, camera, _) {
        final altitude =
            (math.asin(camera.forward.z.clamp(-1, 1)) * 180 / math.pi).round();
        final label = 'View altitude: $altitude°';
        return DecoratedBox(
          decoration: BoxDecoration(
            color: _skyOverlayColor,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            child: Text(label, style: const TextStyle(fontSize: 11)),
          ),
        );
      },
    );

    ({SkyObject object, Offset anchor, double mix, String asset})?
    closeUpTarget(SkyCamera camera, Size size) {
      if (camera.zoom <= 11.5 || size.shortestSide < 180) return null;
      final center = size.center(Offset.zero);
      ({SkyObject object, Offset anchor, double mix, String asset})? best;
      var bestDistance = double.infinity;
      for (final (object, direction, asset) in photoCandidates) {
        final anchor = camera.project(direction, size);
        if (anchor == null) continue;
        final distance = (anchor - center).distanceSquared;
        if (distance > bestDistance ||
            (distance == bestDistance && object.id != _selection)) {
          continue;
        }
        final mix = skyPhotoMix(
          camera.zoom,
          math.sqrt(distance) / size.shortestSide,
        );
        if (mix <= 0) continue;
        best = (object: object, anchor: anchor, mix: mix, asset: asset);
        bestDistance = distance;
      }
      return best;
    }

    Widget closeUpPhoto(Size size, bool expanded) {
      final insetTop = expanded
          ? math.min(size.height * .32, safe.top + kToolbarHeight + 57)
          : 46.0;
      final insetBottom = expanded
          ? math.min(size.height * .34, safe.bottom + 102)
          : 28.0;
      final bounds = Rect.fromLTRB(
        (expanded ? safe.left : 0) + 10,
        insetTop,
        size.width - (expanded ? safe.right : 0) - 10,
        size.height - insetBottom,
      );
      return ValueListenableBuilder(
        valueListenable: _view,
        builder: (context, camera, _) {
          final target = closeUpTarget(camera, size);
          return AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            child: target == null
                ? const SizedBox.expand()
                : SkyPhotoOverlay(
                    key: ValueKey('map-photo-${target.object.id}'),
                    asset: target.asset,
                    subject: target.object.name,
                    archival: target.object.isPlanetary,
                    bounds: bounds,
                    anchor: target.anchor,
                    zoom: camera.zoom,
                    mix: target.mix,
                  ),
          );
        },
      );
    }

    Widget skyMap(
      Size canvasSize, {
      bool expanded = false,
    }) => SizedBox.fromSize(
      key: expanded ? null : _compactChartKey,
      size: canvasSize,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(expanded ? 0 : 14),
        child: Stack(
          fit: StackFit.expand,
          children: [
            SkyMapGestures(
              camera: _view,
              size: canvasSize,
              manual: !_aiming,
              centeredZoom: _tracking != null || orbitLockPoint != null,
              onTap: (localPosition) {
                final labelId = _labelLayout.hit(localPosition);
                if (labelId != null) {
                  if (orbitSamples.any((entry) => entry.$1.id == labelId)) {
                    unawaited(_chooseOrbit(focusId: labelId));
                    return;
                  }
                  final label = directions
                      .where((entry) => entry.$1.id == labelId)
                      .firstOrNull;
                  if (label != null) {
                    _tapObject(label.$1);
                    return;
                  }
                }
                SkyObject? nearest;
                var best = 17.0 * 17.0;
                final camera = _view.value;
                for (final (track, point) in orbitSamples) {
                  final pixel = camera.project(
                    SkyDirection.fromHorizon(point.horizon),
                    canvasSize,
                  );
                  if (pixel != null &&
                      (pixel - localPosition).distanceSquared < best) {
                    unawaited(_chooseOrbit(focusId: track.id));
                    return;
                  }
                }
                for (final (object, direction) in directions) {
                  final pixel = camera.project(direction, canvasSize);
                  if (pixel == null) continue;
                  final delta = (pixel - localPosition).distanceSquared;
                  if (delta < best) {
                    best = delta;
                    nearest = object;
                  }
                }
                final picked = nearest;
                if (picked != null) _tapObject(picked);
              },
              child: RepaintBoundary(
                child: CustomPaint(
                  key: const ValueKey('sky-map-canvas'),
                  painter: _SkyChart(
                    points: directions,
                    camera: _view,
                    labelLayout: _labelLayout,
                    labelText: _labelText,
                    altitudeTextSize: MediaQuery.textScalerOf(
                      context,
                    ).scale(11),
                    showCrosshair: _aiming && _aimReading != null,
                    selectedId: _selection,
                    grid: _showCoordinateGrid ? _coordinateGrid : null,
                    constellations: _showConstellations
                        ? _constellationLayer
                        : null,
                    frame: frame,
                    milkyWay: _showMilkyWay ? _milkyWay : null,
                    orbitSamples: orbitSamples,
                    orbitLockId: orbitLock?.id,
                    showConstellationArtwork: _showConstellationArtwork,
                    expanded: expanded,
                    photoTransition: photoCandidates.isEmpty
                        ? null
                        : (view, size) {
                            final target = closeUpTarget(view, size);
                            return target == null
                                ? null
                                : (target.object.id, target.mix);
                          },
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
            if (photoCandidates.isNotEmpty)
              IgnorePointer(child: closeUpPhoto(canvasSize, expanded)),
            if (!expanded)
              Positioned(
                bottom: 6,
                left: 7,
                child: IgnorePointer(child: viewAltitude()),
              ),
            if (_aiming && _aimReading != null)
              const IgnorePointer(
                child: Center(child: Icon(Icons.add, size: 32)),
              ),
            Positioned(
              top: expanded ? safe.top + kToolbarHeight + 6 : 6,
              right: expanded ? safe.right + 7 : 7,
              child: Material(
                color: _skyOverlayColor,
                borderRadius: BorderRadius.circular(10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (expanded || _aiming)
                      _SkyZoomToolbar(
                        controller: _view,
                        canReset:
                            !_aiming && _tracking == null && orbitLock == null,
                      ),
                    IconButton(
                      tooltip: _showCoordinateGrid
                          ? 'Hide coordinate grid'
                          : 'Show coordinate grid',
                      isSelected: _showCoordinateGrid,
                      onPressed: () => setState(() {
                        _showCoordinateGrid = !_showCoordinateGrid;
                      }),
                      icon: const Icon(Icons.grid_off),
                      selectedIcon: const Icon(Icons.grid_on),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'Sky layers',
                      constraints: const BoxConstraints(
                        minWidth: 214,
                        maxWidth: 280,
                      ),
                      icon: Icon(
                        _showConstellations
                            ? Icons.auto_awesome
                            : Icons.auto_awesome_outlined,
                      ),
                      onSelected: (value) {
                        if (value == 'red') {
                          if (nightVision != null) {
                            nightVision.value = !nightVision.value;
                          }
                        } else if (value == 'milky') {
                          unawaited(_toggleMilkyWay());
                        } else if (value == 'orbitCatalog') {
                          unawaited(_chooseOrbit());
                        } else if (value == 'orbits') {
                          setState(() {
                            _showOrbits = !_showOrbits;
                            if (!_showOrbits) _trackedOrbit = null;
                          });
                          _startClock();
                        } else {
                          setState(() {
                            if (value == 'lines') {
                              _showConstellations = !_showConstellations;
                              if (!_showConstellations) {
                                _showConstellationArtwork = false;
                              }
                            } else {
                              _showConstellationArtwork =
                                  !_showConstellationArtwork;
                              if (_showConstellationArtwork) {
                                _showConstellations = true;
                              }
                            }
                          });
                        }
                      },
                      itemBuilder: (_) => [
                        CheckedPopupMenuItem(
                          value: 'milky',
                          checked: _showMilkyWay,
                          child: const Text('Milky Way'),
                        ),
                        CheckedPopupMenuItem(
                          value: 'orbits',
                          checked: _showOrbits,
                          child: const Text('Orbit markers'),
                        ),
                        const PopupMenuItem(
                          value: 'orbitCatalog',
                          child: Text('Offline orbit catalogue'),
                        ),
                        if (nightVision != null)
                          CheckedPopupMenuItem(
                            value: 'red',
                            checked: nightVision.value,
                            child: const Text('Red night vision'),
                          ),
                        CheckedPopupMenuItem(
                          value: 'lines',
                          checked: _showConstellations,
                          child: const Text('Constellation lines and names'),
                        ),
                        CheckedPopupMenuItem(
                          value: 'art',
                          checked:
                              _showConstellations && _showConstellationArtwork,
                          child: const Text('Constellation artwork'),
                        ),
                      ],
                    ),
                    if (!expanded)
                      IconButton(
                        tooltip: 'Expand sky map',
                        onPressed: _toggleExpandedMap,
                        icon: const Icon(Icons.fullscreen),
                      ),
                  ],
                ),
              ),
            ),
            if (!expanded)
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(expanded ? 0 : 14),
                      border: Border.all(color: colors.outlineVariant),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );

    Widget timeControls() => Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 3,
      children: [
        IconButton(
          tooltip: 'Choose sky date and time',
          onPressed: _chooseSkyTime,
          icon: const Icon(Icons.calendar_month_outlined),
        ),
        IconButton(
          tooltip: 'Rewind sky time',
          onPressed: _mapTime.isAfter(firstSkyTime)
              ? () => _playPreview(-1)
              : null,
          icon: const Icon(Icons.fast_rewind),
        ),
        IconButton(
          tooltip: 'Pause sky simulation',
          onPressed: _timeRate == 0 && _previewBase != null
              ? null
              : _pausePreview,
          icon: const Icon(Icons.pause),
        ),
        IconButton(
          tooltip: 'Fast-forward sky time',
          onPressed: _mapTime.isBefore(lastSkyTime)
              ? () => _playPreview(1)
              : null,
          icon: const Icon(Icons.fast_forward),
        ),
        PopupMenuButton<int>(
          tooltip: 'Simulation speed',
          initialValue: _speed,
          onSelected: (speed) {
            setState(() => _speed = speed);
            if (_timeRate != 0) _playPreview(_timeRate.sign);
          },
          itemBuilder: (_) => [
            for (final speed in [60, 600, 3600])
              PopupMenuItem(value: speed, child: Text('$speed×')),
          ],
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text('$_speed×'),
          ),
        ),
      ],
    );

    Widget timeToggle() => IconButton(
      tooltip: _showTimeControls ? 'Hide time simulation' : 'Time simulation',
      isSelected: _showTimeControls,
      onPressed: () => setState(() => _showTimeControls = !_showTimeControls),
      icon: const Icon(Icons.timelapse),
    );

    Widget trackButton(SkyObject object) => IconButton(
      tooltip: _tracking?.id == object.id
          ? 'Stop tracking object'
          : 'Track selected object',
      isSelected: _tracking?.id == object.id,
      onPressed: () => _toggleTracking(object),
      icon: const Icon(Icons.lock_open),
      selectedIcon: const Icon(Icons.lock),
    );

    Widget orbitStatus() => Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        TextButton(
          onPressed: () => _chooseOrbit(focusId: orbitLock?.id),
          child: Text(
            orbitLock == null
                ? (orbitSamples.isEmpty
                      ? 'No orbital data at this date'
                      : 'Offline orbit catalogue')
                : orbitLockPoint == null
                ? '${orbitLock.name} · no valid position'
                : '${orbitLock.name} · Alt ${orbitLockPoint.horizon.alt.toStringAsFixed(1)}°',
          ),
        ),
        if (orbitLock != null)
          IconButton(
            tooltip: 'Stop tracking orbit',
            onPressed: () => setState(() => _trackedOrbit = null),
            icon: const Icon(Icons.lock_outlined),
          ),
      ],
    );

    Widget expandedSkyBody(BoxConstraints map) => Stack(
      fit: StackFit.expand,
      children: [
        skyMap(Size(map.maxWidth, map.maxHeight), expanded: true),
        if (_loading)
          Positioned(
            top: safe.top + kToolbarHeight,
            left: 0,
            right: 0,
            child: const IgnorePointer(
              child: LinearProgressIndicator(
                semanticsLabel: 'Loading sky catalogs',
              ),
            ),
          ),
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: Material(
            color: _skyOverlayColor,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Wrap(
                  spacing: 8,
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    viewAltitude(),
                    timeToggle(),
                    Text(
                      '$_timeMode · $clockText UTC',
                      semanticsLabel: 'Sky time $clockText UTC',
                    ),
                    if (light == SkyLight.daylight)
                      const Text('Daylight · Chart view'),
                    if (selected != null && selectedPosition != null) ...[
                      Text(
                        '${selected.name} · Alt ${selectedPosition.alt.toStringAsFixed(2)}° · '
                        'Az ${selectedPosition.az.toStringAsFixed(2)}°',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      IconButton(
                        tooltip: 'Zoom to selected object',
                        onPressed: () =>
                            _zoomToSelected(selected, selectedPosition),
                        icon: const Icon(Icons.center_focus_strong),
                      ),
                      trackButton(selected),
                    ],
                    if (_showOrbits) orbitStatus(),
                    if (_aimNotice case final note?)
                      Text(note, maxLines: 2, overflow: TextOverflow.ellipsis),
                    TextButton(
                      onPressed: _previewBase == null
                          ? () => _setPreview(Duration.zero)
                          : _resumeLive,
                      child: Text(_previewBase == null ? 'Pause' : 'Live now'),
                    ),
                    if (_showTimeControls)
                      SizedBox(width: double.infinity, child: timeControls()),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );

    final content = Scaffold(
      extendBodyBehindAppBar: _expandedMap,
      backgroundColor: _expandedMap ? Colors.black : null,
      appBar: AppBar(
        systemOverlayStyle: nightVision?.value == true
            ? skyNightSystemBars
            : null,
        backgroundColor: _expandedMap ? _skyOverlayColor : null,
        surfaceTintColor: _expandedMap ? Colors.transparent : null,
        leading: _expandedMap && _backToControls
            ? IconButton(
                tooltip: 'Exit expanded sky map',
                onPressed: _toggleExpandedMap,
                icon: const Icon(Icons.fullscreen_exit),
              )
            : null,
        title: const Text('Sky', maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (_expandedMap && !_backToControls)
            IconButton(
              tooltip: 'Show Sky controls',
              onPressed: _toggleExpandedMap,
              icon: const Icon(Icons.tune),
            ),
          if (selected != null) ...[
            IconButton(
              tooltip: 'Object details',
              onPressed: () => _openProfile(selected),
              icon: const Icon(Icons.info_outline),
            ),
            IconButton(
              tooltip: 'Open observing planner',
              onPressed: () => _showObservingWindow(selected),
              icon: const Icon(Icons.schedule),
            ),
          ],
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
        top: !_expandedMap,
        bottom: !_expandedMap,
        left: !_expandedMap,
        right: !_expandedMap,
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (_expandedMap) return expandedSkyBody(constraints);
            final chartSize = math.min(
              math.min(math.max(1.0, constraints.maxWidth - 24), 620.0),
              math.max(240.0, constraints.maxHeight * .72),
            );
            final canvasSize = Size.square(chartSize);
            final inlineZoom =
                constraints.maxWidth >= 600 &&
                MediaQuery.textScalerOf(context).scale(14) <= 17;
            return ListView(
              key: const PageStorageKey('sky-map-controls'),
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
                      Tooltip(
                        message: _showTimeControls
                            ? 'Hide time simulation'
                            : 'Time simulation',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => setState(
                            () => _showTimeControls = !_showTimeControls,
                          ),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.surfaceContainerLow,
                              border: Border.all(color: colors.outlineVariant),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              child: Text(
                                '$_timeMode · $clockText UTC',
                                semanticsLabel: 'Sky time $clockText UTC',
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.labelMedium
                                    ?.copyWith(
                                      color: _previewBase == null
                                          ? colors.primary
                                          : colors.secondary,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                              ),
                            ),
                          ),
                        ),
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
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 6,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _loading || _loadingObserver
                          ? null
                          : _openTonight,
                      icon: const Icon(Icons.nights_stay_outlined),
                      label: const Text('Tonight'),
                      style: timeButton.copyWith(
                        backgroundColor: WidgetStateProperty.resolveWith(
                          (states) => states.contains(WidgetState.disabled)
                              ? null
                              : colors.primaryContainer,
                        ),
                        foregroundColor: WidgetStateProperty.resolveWith(
                          (states) => states.contains(WidgetState.disabled)
                              ? null
                              : colors.onPrimaryContainer,
                        ),
                      ),
                    ),
                    OutlinedButton(
                      style: timeButton,
                      onPressed: _offset.inMinutes < -1380
                          ? null
                          : () =>
                                _setPreview(_offset - const Duration(hours: 1)),
                      child: const Text('−1 hour'),
                    ),
                    OutlinedButton(
                      style: timeButton,
                      onPressed: _previewBase == null
                          ? () => _setPreview(Duration.zero)
                          : _resumeLive,
                      child: Text(_previewBase == null ? 'Pause' : 'Live now'),
                    ),
                    OutlinedButton(
                      style: timeButton,
                      onPressed: _offset.inMinutes > 1380
                          ? null
                          : () =>
                                _setPreview(_offset + const Duration(hours: 1)),
                      child: const Text('+1 hour'),
                    ),
                    if (!_aiming && _previewBase == null)
                      SizedBox(
                        width: inlineZoom ? null : constraints.maxWidth,
                        child: _SkyZoomToolbar(
                          controller: _view,
                          canReset: _tracking == null && orbitLock == null,
                        ),
                      ),
                  ],
                ),
                if (_showTimeControls) timeControls(),
                if (_previewBase != null && _timeRate == 0)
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
                if (!_aiming && _previewBase != null)
                  _SkyZoomToolbar(
                    controller: _view,
                    canReset: _tracking == null && orbitLock == null,
                  ),
                if (_aimNotice case final notice?)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(notice, textAlign: TextAlign.center),
                  ),
                Center(child: skyMap(canvasSize)),
                if (_showOrbits) orbitStatus(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: Center(
                    child: Text(
                      light == SkyLight.daylight
                          ? 'Daylight · Stars plotted by position, not visibility'
                          : '${_lightLabel(light)} · Full sky, including below the geometric horizon',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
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
                      onClear: () => setState(() => _select(null)),
                      onPlan: () => _showObservingWindow(selected),
                      trackAction: trackButton(selected),
                      nearbyAction: _NearbyAction(
                        view: _view,
                        size: canvasSize,
                        selected: selected,
                        direction: frame.direction(selected),
                        points: directions,
                        onOpen: (choices) =>
                            _showNearbyObjects(selected, choices),
                      ),
                      onShowOnMap: () => _showOnMap(selectedPosition),
                    ),
                  )
                else
                  const Padding(
                    padding: EdgeInsets.all(10),
                    child: Text(
                      'Drag to explore. Tap an object or use Search for its coordinates.',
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
                              max: 7,
                              divisions: 10,
                              value: _magnitude,
                              label: _magnitude.toStringAsFixed(1),
                              onChanged: (value) => setState(() {
                                _magnitude = value;
                                _filterPlottedStars();
                              }),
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
                              'Constellation figures: adapted from d3-celestial by Olaf Frohn '
                              '(BSD 3-Clause); traditional stick figures, not IAU boundaries.',
                            ),
                            SizedBox(height: 8),
                            Text(
                              'Milky Way: optical photometry from ESA/Gaia/DPAC. '
                              'Tone-mapped for display, not a visibility prediction.',
                            ),
                            SizedBox(height: 8),
                            Text(
                              'Orbit data: CelesTrak SGP4 elements for ISS and Hubble, and NASA/JPL '
                              'Horizons for bundled minor bodies. Dates are limited to '
                              'the validity window shown for each object.',
                            ),
                            SizedBox(height: 8),
                            Text(
                              'Offline positions adapted from Astronomy Engine '
                              '(VSOP87B planets and Improved Lunar Ephemeris). Checked against sampled '
                              'NASA/JPL Horizons positions. Sea level, no refraction or terrain; '
                              '1800–2050.',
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
    // Home remains on the Navigator stack when a system back first closes the map.
    return PopScope(
      canPop: !_backToControls,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _backToControls) _toggleExpandedMap();
      },
      child: CallbackShortcuts(
        bindings: _expandedMap
            ? {
                const SingleActivator(LogicalKeyboardKey.escape):
                    _toggleExpandedMap,
              }
            : const {},
        child: Focus(autofocus: true, child: content),
      ),
    );
  }

  void _toggleExpandedMap() {
    setState(() {
      _expandedMap = !_expandedMap;
      _backToControls = _expandedMap;
    });
  }
}

class _NearbyAction extends StatelessWidget {
  const _NearbyAction({
    required this.view,
    required this.size,
    required this.selected,
    required this.direction,
    required this.points,
    required this.onOpen,
  });
  final ValueNotifier<SkyCamera> view;
  final Size size;
  final SkyObject selected;
  final SkyDirection direction;
  final List<(SkyObject, SkyDirection)> points;
  final ValueChanged<Iterable<SkyObject>> onOpen;

  @override
  Widget build(BuildContext context) {
    // Narrow the list at the frame update, not during each gesture.
    final nearby = points
        .where(
          (item) => item.$1.id != selected.id && item.$2.dot(direction) > .998,
        )
        .toList(growable: false);
    if (nearby.isEmpty) return const SizedBox.shrink();
    return ValueListenableBuilder(
      valueListenable: view,
      builder: (_, camera, _) {
        final origin = camera.project(direction, size);
        if (origin == null || !(Offset.zero & size).contains(origin)) {
          return const SizedBox.shrink();
        }
        final candidates = <(SkyObject, double)>[];
        for (final (object, other) in nearby) {
          final pixel = camera.project(other, size);
          if (pixel == null || !(Offset.zero & size).contains(pixel)) continue;
          final distance = (pixel - origin).distanceSquared;
          if (distance <= 9) candidates.add((object, distance));
        }
        if (candidates.isEmpty) return const SizedBox.shrink();
        candidates.sort((a, b) {
          final compare = a.$2.compareTo(b.$2);
          return compare == 0 ? a.$1.id.compareTo(b.$1.id) : compare;
        });
        return TextButton.icon(
          onPressed: () =>
              onOpen(candidates.take(nearbySkyLimit + 1).map((x) => x.$1)),
          icon: const Icon(Icons.layers_outlined),
          label: const Text('Nearby objects'),
        );
      },
    );
  }
}

class _SkyZoomToolbar extends StatelessWidget {
  const _SkyZoomToolbar({required this.controller, this.canReset = true});
  final ValueNotifier<SkyCamera> controller;
  final bool canReset;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: controller,
      builder: (_, camera, _) {
        final zoom = camera.zoom;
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
              onPressed: zoom <= SkyCamera.minZoom
                  ? null
                  : () => controller.value = controller.value.withZoom(
                      controller.value.zoom / _mapZoomStep,
                    ),
              icon: const Icon(Icons.remove),
            ),
            Text(
              '$label×',
              semanticsLabel: 'Map zoom $label times',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            IconButton(
              tooltip: 'Zoom in',
              style: targetStyle,
              onPressed: zoom >= SkyCamera.maxZoom
                  ? null
                  : () => controller.value = controller.value.withZoom(
                      controller.value.zoom * _mapZoomStep,
                    ),
              icon: const Icon(Icons.add),
            ),
            if (canReset)
              IconButton(
                tooltip: 'Reset map zoom',
                style: targetStyle,
                onPressed: identical(camera, SkyCamera.home)
                    ? null
                    : () => controller.value = SkyCamera.home,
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
    if (skyRegionKind(object.id) case final kind?) return kind;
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
    this.trackAction,
  });
  final SkyObject object;
  final Horizon position;
  final Equatorial equatorial;
  final VoidCallback onClear, onPlan;
  final VoidCallback? onShowOnMap;
  final Widget? nearbyAction, trackAction;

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
                ?trackAction,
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

class _SkyChart extends CustomPainter {
  _SkyChart({
    required this.points,
    required this.camera,
    required this.labelLayout,
    required this.labelText,
    required this.altitudeTextSize,
    required this.showCrosshair,
    required this.selectedId,
    this.photoTransition,
    this.grid,
    this.constellations,
    this.milkyWay,
    this.orbitSamples = const [],
    this.orbitLockId,
    required this.frame,
    this.showConstellationArtwork = false,
    this.expanded = false,
  }) : super(repaint: camera);
  final List<(SkyObject, SkyDirection)> points;
  final ValueNotifier<SkyCamera> camera;
  final SkyLabelLayout labelLayout;
  final _SkyLabelTextCache labelText;
  final double altitudeTextSize;
  final bool showCrosshair;
  final String? selectedId;
  final (String, double)? Function(SkyCamera, Size)? photoTransition;
  final SkyCoordinateGrid? grid;
  final SkyConstellationLayer? constellations;
  final SkyMilkyWayLayer? milkyWay;
  final List<(SkyOrbitTrack, SkyOrbitPosition)> orbitSamples;
  final String? orbitLockId;
  final SkyFrame frame;
  final bool showConstellationArtwork;
  final bool expanded;

  @override
  void paint(Canvas canvas, Size size) {
    final view = camera.value;
    final bounds = Offset.zero & size;
    canvas.drawRect(bounds, Paint()..color = Colors.black);
    milkyWay?.paint(canvas, view, size, frame: frame, nightRed: false);
    // Clip the translucent ground wash to altitudes below zero in the
    // current camera. Catalog markers and labels are drawn above it.
    final corners = [
      bounds.topLeft,
      bounds.topRight,
      bounds.bottomRight,
      bounds.bottomLeft,
    ];
    final ground = <Offset>[], horizon = <Offset>[];
    for (var i = 0; i < corners.length; i++) {
      final a = corners[i], b = corners[(i + 1) % corners.length];
      final ha = view.upAt(a, size), hb = view.upAt(b, size);
      if (ha < 0) ground.add(a);
      if ((ha < 0) != (hb < 0)) {
        final point = Offset.lerp(a, b, ha / (ha - hb))!;
        ground.add(point);
        horizon.add(point);
      }
    }
    if (ground.length >= 3) {
      canvas.drawPath(
        Path()..addPolygon(ground, true),
        Paint()..color = const Color(0x441a854a),
      );
    }
    // The live altitude badge and compass crosshair sit above the canvas.
    // Leave them room so a valid chart label is not obscured by the UI.
    final fixed = <Rect>[
      Rect.fromLTRB(
        7,
        math.max(0.0, size.height - 12 - altitudeTextSize * 1.4),
        math.min(size.width, 19 + altitudeTextSize * 8.5),
        size.height - 6,
      ),
      if (showCrosshair)
        Rect.fromCenter(center: bounds.center, width: 28, height: 28),
    ];
    grid?.paint(
      canvas,
      view,
      size,
      fixed,
      fontSize: altitudeTextSize,
      expanded: expanded,
    );
    if (horizon.length >= 2) {
      canvas.drawLine(
        horizon.first,
        horizon.last,
        Paint()
          ..color = const Color(0xff5d6672)
          ..strokeWidth = 1.05,
      );
      final center = Offset.lerp(horizon.first, horizon.last, .5)!;
      final label = bounds.deflate(25).contains(center + const Offset(0, -11));
      if (label) {
        fixed.add(
          _fixedLabel(canvas, 'Horizon', center + const Offset(0, -11)),
        );
      }
    }
    const compass = [
      ('N', SkyDirection(0, 1, 0)),
      ('E', SkyDirection(1, 0, 0)),
      ('S', SkyDirection(0, -1, 0)),
      ('W', SkyDirection(-1, 0, 0)),
      ('Zenith', SkyDirection(0, 0, 1)),
      ('Nadir', SkyDirection(0, 0, -1)),
    ];
    for (final (name, direction) in compass) {
      final p = view.project(direction, size);
      if (p != null && bounds.deflate(16).contains(p)) {
        fixed.add(_fixedLabel(canvas, name, p));
      }
    }
    constellations?.paint(
      canvas,
      view,
      size,
      fixed,
      frame: frame,
      fontSize: altitudeTextSize,
      showArtwork: showConstellationArtwork,
    );
    double starCore(SkyObject star) =>
        (2.4 - star.magnitude * .27).clamp(.65, 3.0).toDouble();
    bool isStar(SkyObject object) => !object.isPlanetary && !object.isDeepSky;
    final projected = <(SkyObject, Offset)>[];
    for (final (object, direction) in points) {
      if (view.project(direction, size) case final pixel?) {
        projected.add((object, pixel));
      }
    }
    final detailId = view.zoom > SkyCamera.detailZoom
        ? skyDetailObjectId(
            projected.map((entry) => (entry.$1.id, entry.$2)),
            size,
            selectedId: selectedId,
          )
        : null;
    double radius(SkyObject object) => SkySymbol.of(object).plotRadius(
      size,
      view.zoom,
      detail: object.id == detailId,
      baseRadius: isStar(object) ? starCore(object) : null,
    );
    final labelBounds = bounds.deflate(4);
    final labels = <(SkyObject, Offset, SkySymbol, bool)>[];
    final stars = <(SkyObject, Offset, SkySymbol, bool)>[];
    final galaxies = <(SkyObject, Offset, SkySymbol, bool)>[];
    final nebulae = <(SkyObject, Offset, SkySymbol, bool)>[];
    final other = <(SkyObject, Offset, SkySymbol, bool)>[];
    final quota = skyLabelBudget(
      size,
      view.zoom,
      textScale: altitudeTextSize / 11,
    );
    final labelCells = <(int, int), int>{};
    final fill = Paint();
    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15;

    void paintMarkerRaw(SkyObject object, Offset anchor) {
      final symbol = SkySymbol.of(object);
      final extent = radius(object);
      final closeUp = object.id == detailId;
      if (object.isDeepSky) {
        symbol.paintDeepSky(
          canvas,
          anchor,
          fill,
          outline,
          scale: extent / symbol.defaultRadius,
          closeUp: closeUp,
        );
        return;
      }
      final Color color;
      if (object.isPlanetary) {
        color = object.id == 'moon'
            ? const Color(0xffc7e3f8)
            : const Color(0xffffc16b);
      } else {
        final brightness = ((6.5 - object.magnitude) / 8).clamp(.075, 1.0);
        color = Color.lerp(
          const Color(0xff202020),
          const Color(0xffdedede),
          brightness.toDouble(),
        )!;
      }
      if (closeUp && extent > 12) {
        // Keep enough contrast to read the foreground astronomy controls,
        // rather than flashing a uniformly white panel at close range.
        canvas.drawCircle(
          anchor,
          extent,
          Paint()
            ..shader = RadialGradient(
              colors: [color.withAlpha(100), color.withAlpha(46)],
            ).createShader(Rect.fromCircle(center: anchor, radius: extent)),
        );
        canvas.drawCircle(
          anchor,
          extent,
          Paint()
            ..color = color.withAlpha(220)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
      } else {
        fill.color = color;
        canvas.drawCircle(anchor, extent, fill);
      }
    }

    final transition = photoTransition?.call(view, size);
    double markerOpacity(SkyObject object) =>
        transition?.$1 == object.id ? 1 - transition!.$2 : 1;

    void paintMarker(SkyObject object, Offset anchor) {
      final opacity = markerOpacity(object);
      if (opacity <= 0) return;
      if (opacity >= 1) {
        paintMarkerRaw(object, anchor);
        return;
      }
      canvas.saveLayer(
        Rect.fromCircle(center: anchor, radius: radius(object) + 6),
        Paint()..color = Color.fromARGB((opacity * 255).round(), 255, 255, 255),
      );
      paintMarkerRaw(object, anchor);
      canvas.restore();
    }

    // Paint close-ups after other symbols so smaller marks cannot hide them.
    for (final (object, anchor) in projected.where(
      (entry) => isStar(entry.$1),
    )) {
      if (object.id == selectedId || object.id == detailId) continue;
      paintMarker(object, anchor);
      if (stars.length < quota && labelBounds.contains(anchor)) {
        stars.add((object, anchor, SkySymbol.star, false));
      }
    }
    for (final (object, anchor) in projected.where(
      (entry) => entry.$1.isDeepSky,
    )) {
      if (object.id == selectedId || object.id == detailId) continue;
      final symbol = SkySymbol.of(object);
      paintMarker(object, anchor);
      if (!labelBounds.contains(anchor)) continue;
      final group = symbol == SkySymbol.galaxy
          ? galaxies
          : symbol.isNebular
          ? nebulae
          : other;
      if (group.length < quota) group.add((object, anchor, symbol, false));
    }
    for (final (object, anchor) in projected.where(
      (entry) => entry.$1.isPlanetary,
    )) {
      if (object.id == selectedId || object.id == detailId) continue;
      paintMarker(object, anchor);
      if (labelBounds.contains(anchor)) {
        labels.add((object, anchor, SkySymbol.solarSystem, false));
      }
    }
    for (final (object, anchor) in projected) {
      if (object.id != selectedId && object.id != detailId) continue;
      paintMarker(object, anchor);
      if (object.id == selectedId && object.id != detailId) {
        canvas.drawCircle(
          anchor,
          math.max(8.5, radius(object) + 1.5),
          Paint()
            ..color = const Color(
              0xff80f2ed,
            ).withAlpha((markerOpacity(object) * 255).round())
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4,
        );
      }
      if (labelBounds.contains(anchor)) {
        labels.add((object, anchor, SkySymbol.of(object), true));
      }
    }
    // Reserve room for each category so a bright star field cannot hide
    // all galaxy and nebula names. The source catalogs are magnitude ordered.
    final groups = [stars, galaxies, stars, nebulae, stars, other];
    for (var row = 0; row < quota && labels.length < quota; row++) {
      for (
        var group = 0;
        group < groups.length && labels.length < quota;
        group++
      ) {
        final index = group.isEven ? row * 3 + group ~/ 2 : row;
        final entries = groups[group];
        if (index >= entries.length) continue;
        final entry = entries[index];
        // At wide fields, prevent a localized cluster from consuming the
        // whole label budget. Markers remain individually tappable.
        if (view.zoom < 2.2) {
          final anchor = entry.$2;
          final cell = ((anchor.dx / 76).floor(), (anchor.dy / 49).floor());
          final used = labelCells[cell] ?? 0;
          if (used >= 2) continue;
          labelCells[cell] = used + 1;
        }
        labels.add(entry);
      }
    }
    final text = <String, TextPainter>{};
    final radii = <String, double>{};
    final requests = <SkyLabelRequest>[];
    final coveredLabel = transition != null && transition.$2 >= .53
        ? transition.$1
        : null;
    for (final (object, anchor, symbol, selected) in labels) {
      if (object.id == coveredLabel) continue;
      final painter = labelText.painter(
        object.name,
        selected,
        labelBounds.width,
      );
      text[object.id] = painter;
      radii[object.id] = math.max(
        radius(object) + 1,
        object.id == selectedId && object.id != detailId
            ? 9.5
            : symbol.labelClearance,
      );
      requests.add((
        id: object.id,
        anchor: anchor,
        textSize: painter.size,
        selected: selected,
      ));
    }
    for (final (track, point) in orbitSamples) {
      final anchor = view.project(
        SkyDirection.fromHorizon(point.horizon),
        size,
      );
      if (anchor == null || !labelBounds.contains(anchor)) continue;
      final selected = track.id == orbitLockId;
      final ink = Paint()
        ..color = selected ? const Color(0xff80f2ed) : const Color(0xffe2d499)
        ..strokeWidth = 1.3
        ..style = PaintingStyle.stroke;
      final path = Path()
        ..moveTo(anchor.dx, anchor.dy - 5)
        ..lineTo(anchor.dx + 5, anchor.dy)
        ..lineTo(anchor.dx, anchor.dy + 5)
        ..lineTo(anchor.dx - 5, anchor.dy)
        ..close();
      canvas.drawPath(path, ink);
      if (selected) canvas.drawCircle(anchor, 8.5, ink);
      final painter = labelText.painter(
        track.name,
        selected,
        labelBounds.width,
      );
      text[track.id] = painter;
      radii[track.id] = selected ? 9.5 : 6.5;
      requests.insert(0, (
        id: track.id,
        anchor: anchor,
        textSize: painter.size,
        selected: selected,
      ));
    }
    final placements = labelLayout.place(
      bounds: labelBounds,
      requests: requests,
      fixedLabels: fixed,
      markers: [
        for (final r in requests)
          Rect.fromCircle(center: r.anchor, radius: radii[r.id]!),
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
      final markerRadius = radii[r.id]!;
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
    if (detailId != null && !placements.containsKey(detailId)) {
      final object = projected
          .firstWhere((entry) => entry.$1.id == detailId)
          .$1;
      _fixedLabel(
        canvas,
        object.name,
        bounds.center + Offset(0, size.shortestSide * .32),
      );
    }
  }

  Rect _fixedLabel(Canvas canvas, String label, Offset at) {
    final painter = labelText.painter(label, false, 100);
    final rect = Rect.fromCenter(
      center: at,
      width: painter.width,
      height: painter.height,
    );
    painter.paint(canvas, rect.topLeft);
    return rect;
  }

  @override
  bool shouldRepaint(covariant _SkyChart oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.selectedId != selectedId ||
      oldDelegate.photoTransition != photoTransition ||
      oldDelegate.grid != grid ||
      oldDelegate.constellations != constellations ||
      oldDelegate.milkyWay != milkyWay ||
      oldDelegate.orbitSamples != orbitSamples ||
      oldDelegate.orbitLockId != orbitLockId ||
      oldDelegate.showConstellationArtwork != showConstellationArtwork ||
      oldDelegate.expanded != expanded ||
      oldDelegate.altitudeTextSize != altitudeTextSize ||
      oldDelegate.showCrosshair != showCrosshair;
}

/// Keep native paragraphs across drag frames. Include the layout width in
/// the key and bound the native memory used during long sky tours.
class _SkyLabelTextCache {
  final _entries = <(String, bool, double), TextPainter>{};

  TextPainter painter(String label, bool selected, double maxWidth) {
    final width = math.max(0.0, maxWidth);
    final key = (label, selected, width);
    final cached = _entries.remove(key);
    if (cached != null) {
      _entries[key] = cached;
      return cached;
    }
    if (_entries.length >= 256) {
      _entries.remove(_entries.keys.first)!.dispose();
    }
    return _entries[key] = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          color: const Color(0xffe9f1fb),
          fontSize: selected ? 12 : 9,
          shadows: const [Shadow(color: Color(0xff08111f), blurRadius: 3)],
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: width);
  }

  void dispose() {
    for (final painter in _entries.values) {
      painter.dispose();
    }
    _entries.clear();
  }
}
