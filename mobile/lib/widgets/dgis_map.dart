import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' as ui;

import 'package:dgis_mobile_sdk_full/dgis.dart' as sdk;
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../models.dart';
import '../parking_rules.dart';
import '../theme.dart';
import 'city_map.dart';
import 'maps.dart';

/// Starts the 2GIS SDK with the key from the app's assets (see
/// assets/dgis/README.md). Null means the drawing: a desktop or a test has no
/// SDK, and a build without the key has no map.
Future<Maps?> startDgisMaps() async {
  if (!Platform.isAndroid && !Platform.isIOS) return null;
  final String key;
  try {
    key = await rootBundle.loadString('assets/dgis/dgissdk.key');
  } catch (_) {
    return null;
  }
  final sdk.Context sdkContext;
  try {
    sdkContext = sdk.DGis.initialize(
      keySource: sdk.KeySource.fromString(sdk.KeyFromString(key)),
    );
  } catch (error) {
    debugPrint('The 2GIS SDK did not start: $error');
    return null;
  }
  return _DgisMaps(sdkContext);
}

class _DgisMaps implements Maps {
  const _DgisMaps(this.sdkContext);

  final sdk.Context sdkContext;

  @override
  Widget city({
    required bool showGas,
    required bool showChargers,
    required VoidCallback onParkingTap,
  }) => DgisMap(
    sdkContext: sdkContext,
    showGas: showGas,
    showChargers: showChargers,
    onParkingTap: onParkingTap,
  );

  @override
  Widget route({required ValueChanged<RoadRoute?> onRoute}) =>
      DgisMap(sdkContext: sdkContext, onRoute: onRoute);
}

/// The 2GIS map with the parking and the driver on it. A tap on the parking
/// opens its scheme, as on the drawing. With [onRoute] the map shows the way
/// by road from the driver to the parking instead, and does not move under
/// the finger, so the screen around it scrolls.
class DgisMap extends StatefulWidget {
  const DgisMap({
    super.key,
    required this.sdkContext,
    this.showGas = false,
    this.showChargers = false,
    this.onParkingTap,
    this.onRoute,
  });

  final sdk.Context sdkContext;
  final bool showGas;
  final bool showChargers;
  final VoidCallback? onParkingTap;
  final ValueChanged<RoadRoute?>? onRoute;

  @override
  State<DgisMap> createState() => _DgisMapState();
}

typedef _PinLook = ({bool stale, int free});

typedef _Icon = ({sdk.Image image, sdk.Anchor anchor, sdk.LogicalPixel width});

class _DgisMapState extends State<DgisMap> {
  static const _parkingTag = 'parking';

  /// The way is built again when the driver is this far from where it began.
  static const _rerouteAfterM = 150.0;

  late AppController _app;
  late double _pixelRatio;
  sdk.MapWidgetController? _controller;
  late final _images = sdk.ImageLoader(widget.sdkContext);
  late final _router = sdk.TrafficRouter(widget.sdkContext);

  /// Null until the map is ready.
  sdk.Map? _map;
  sdk.MapObjectManager? _objects;
  sdk.RouteMapObjectSource? _routes;
  sdk.Marker? _parking;
  sdk.Marker? _driver;
  _Icon? _driverIcon;

  /// What the markers show now, to change them only when the app's data does.
  _PinLook? _pinLook;
  GeoPoint? _driverAt;

  /// Where the last way began. Only the newest search may show its way.
  GeoPoint? _routeFrom;
  int _search = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _app = AppScope.of(context);
    _pixelRatio = MediaQuery.devicePixelRatioOf(context);
    if (_controller == null) {
      // The map screen is shown only when the parking is loaded.
      _controller = sdk.MapWidgetController(
        widget.sdkContext,
        controllerOptions: sdk.MapControllerOptions(
          position: sdk.CameraPosition(
            point: _geo(_app.parking!.location),
            zoom: const sdk.Zoom(16),
          ),
          // The app is dark, so the map is too.
          mapAppearance: sdk.MapAppearance.fixed(
            sdk.Fixed(sdk.MapTheme.defaultDarkTheme),
          ),
        ),
      );
      if (widget.onParkingTap != null) {
        _controller!.addObjectTappedCallback(_onTap);
      }
      unawaited(_start());
    }
    _sync();
  }

  Future<void> _start() async {
    final map = await _controller!.mapAsync;
    final driverIcon = await _drawDriver();
    if (!mounted) return;
    _map = map;
    _driverIcon = driverIcon;
    _objects = sdk.MapObjectManager(map);
    if (widget.onRoute != null) {
      map.interactive = false;
      map.addSource(_routes = sdk.RouteMapObjectSource(widget.sdkContext));
    }
    _sync();
  }

  void _sync() {
    if (_objects == null) return;
    final look = (stale: _app.stale, free: _app.count(SpaceStatus.free));
    if (look != _pinLook) {
      _pinLook = look;
      unawaited(_showParking(look));
    }
    final at = _app.driverLocation;
    if (!identical(at, _driverAt)) {
      _driverAt = at;
      _showDriver(at);
      if (at != null && _routes != null) _followDriver(at);
    }
  }

  /// A way that began far from the driver is of no use any more.
  void _followDriver(GeoPoint at) {
    final from = _routeFrom;
    if (from != null && distanceM(from, at) < _rerouteAfterM) return;
    _routeFrom = at;
    unawaited(_showRoute(at));
  }

  Future<void> _showRoute(GeoPoint from) async {
    final search = ++_search;
    List<sdk.TrafficRoute> found;
    try {
      found = await _router
          .findRoute(
            sdk.RouteSearchPoint(coordinates: _geo(from)),
            sdk.RouteSearchPoint(coordinates: _geo(_app.parking!.location)),
            sdk.RouteSearchOptions.car(const sdk.CarRouteSearchOptions()),
          )
          .value;
    } catch (error) {
      debugPrint('2GIS did not build the route: $error');
      found = const [];
    }
    if (!mounted || search != _search) return;
    final routes = _routes!..clear();
    if (found.isEmpty) {
      // Tried again when the driver has moved on.
      widget.onRoute?.call(null);
      return;
    }
    final route = found.first;
    routes.addObject(sdk.RouteMapObject(route, true, const sdk.RouteIndex(0)));
    final map = _map!;
    final side = (24 * _pixelRatio).round();
    try {
      map.camera.position = sdk.calcPositionForGeometry(
        map.camera,
        sdk.PolylineGeometry([
          for (final entry in route.route.geometry.entries) entry.value,
        ]),
        null,
        // The parking pin stands above its point.
        sdk.Padding(
          left: side,
          top: (72 * _pixelRatio).round(),
          right: side,
          bottom: side,
        ),
        null,
        null,
        null,
      );
    } catch (error) {
      // The way is on the map anyway, only not all of it may be in view.
      debugPrint('2GIS could not fit the route: $error');
    }
    widget.onRoute?.call(
      RoadRoute(
        lengthM: route.route.geometry.length.millimeters / 1000,
        time: route.traffic.durations.duration,
      ),
    );
  }

  Future<void> _showParking(_PinLook look) async {
    final icon = await _drawParking(look);
    // The data may have changed again while the pin was drawn.
    if (!mounted || look != _pinLook) return;
    if (_parking case final marker?) {
      marker
        ..icon = icon.image
        ..anchor = icon.anchor
        ..iconWidth = icon.width;
    } else {
      final marker = sdk.Marker(
        sdk.MarkerOptions(
          position: _geoOnGround(_app.parking!.location),
          icon: icon.image,
          anchor: icon.anchor,
          iconWidth: icon.width,
          userData: _parkingTag,
          zIndex: const sdk.ZIndex(2),
        ),
      );
      _objects!.addObject(marker);
      _parking = marker;
    }
  }

  /// Without a position the driver is not on the map.
  void _showDriver(GeoPoint? at) {
    final marker = _driver, icon = _driverIcon!;
    if (at == null) {
      if (marker != null) _objects!.removeObject(marker);
      _driver = null;
    } else if (marker != null) {
      marker.position = _geoOnGround(at);
    } else {
      final marker = sdk.Marker(
        sdk.MarkerOptions(
          position: _geoOnGround(at),
          icon: icon.image,
          anchor: icon.anchor,
          iconWidth: icon.width,
          zIndex: const sdk.ZIndex(1),
        ),
      );
      _objects!.addObject(marker);
      _driver = marker;
    }
  }

  void _onTap(sdk.RenderedObjectInfo info) {
    if (info.item.item.userData == _parkingTag) widget.onParkingTap?.call();
  }

  /// The same pin as on the drawing (city_map.dart), as a picture for 2GIS.
  Future<_Icon> _drawParking(_PinLook look) {
    final color = parkingPinColor(stale: look.stale, free: look.free);
    final letter = _text('P', display(14, color: color));
    final count = _text(
      look.stale ? '?' : '${look.free}',
      display(17, color: Colors.white),
    );
    // Room for the shadow around the pin.
    const pad = 18.0, height = 44.0, tip = 9.0;
    final width = 7 + 30 + 7 + count.width + 13;
    final size = Size(width + 2 * pad, height + tip + 2 * pad);
    return _picture(size, Offset(.5, (pad + height + tip) / size.height), (
      canvas,
    ) {
      final pin = RRect.fromRectAndRadius(
        Rect.fromLTWH(pad, pad, width, height),
        const Radius.circular(14),
      );
      final fill = Paint()..color = color;
      canvas
        ..drawRRect(
          pin.shift(const Offset(0, 4)),
          Paint()
            ..color = color.withValues(alpha: .5)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
        )
        ..drawRRect(pin, fill)
        ..drawPath(
          Path()
            ..moveTo(size.width / 2 - 8, pad + height)
            ..relativeLineTo(16, 0)
            ..relativeLineTo(-8, tip)
            ..close(),
          fill,
        )
        ..drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(pad + 7, pad + 7, 30, 30),
            const Radius.circular(9),
          ),
          Paint()..color = Colors.white,
        );
      letter.paint(
        canvas,
        Offset(
          pad + 7 + (30 - letter.width) / 2,
          pad + (height - letter.height) / 2,
        ),
      );
      count.paint(
        canvas,
        Offset(pad + 7 + 30 + 7, pad + (height - count.height) / 2),
      );
      letter.dispose();
      count.dispose();
    });
  }

  /// The driver's dot from the drawing.
  Future<_Icon> _drawDriver() => _picture(
    const Size(36, 36),
    const Offset(.5, .5),
    (canvas) {
      const me = Offset(18, 18);
      final fill = Paint();
      canvas
        ..drawCircle(me, 18, fill..color = C.accentLight.withValues(alpha: .18))
        ..drawCircle(me, 8.5, fill..color = Colors.white)
        ..drawCircle(me, 6, fill..color = C.accentLight);
    },
  );

  /// Draws in logical pixels into a PNG sharp on this screen. [anchor] is the
  /// point that stands on the map position, as a fraction of [size].
  Future<_Icon> _picture(
    Size size,
    Offset anchor,
    void Function(Canvas canvas) draw,
  ) async {
    final width = (size.width * _pixelRatio).ceil();
    final height = (size.height * _pixelRatio).ceil();
    final recorder = ui.PictureRecorder();
    draw(Canvas(recorder)..scale(_pixelRatio));
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    picture.dispose();
    image.dispose();
    return (
      image: _images.loadPngFromByteData(png!, height, width),
      anchor: sdk.Anchor(x: anchor.dx, y: anchor.dy),
      width: sdk.LogicalPixel(size.width),
    );
  }

  static TextPainter _text(String text, TextStyle style) => TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    textScaler: TextScaler.noScaling,
  )..layout();

  @override
  void dispose() {
    _controller!
      ..removeObjectTappedCallback(_onTap)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      sdk.MapWidget(sdkContext: widget.sdkContext, controller: _controller);
}

sdk.GeoPoint _geo(GeoPoint p) => sdk.GeoPoint(
  latitude: sdk.Latitude(p.lat),
  longitude: sdk.Longitude(p.lon),
);

sdk.GeoPointWithElevation _geoOnGround(GeoPoint p) => sdk.GeoPointWithElevation(
  latitude: sdk.Latitude(p.lat),
  longitude: sdk.Longitude(p.lon),
);
