import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' as ui;

import 'package:dgis_mobile_sdk_full/dgis.dart' as sdk;
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../models.dart';
import '../theme.dart';
import 'city_map.dart';

/// Starts the 2GIS SDK with the key from the app's assets (see
/// assets/dgis/README.md). Null means the drawing: a desktop or a test has no
/// SDK, and a build without the key has no map.
Future<CityMapBuilder?> startDgisMap() async {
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
  return ({
    required bool showGas,
    required bool showChargers,
    required VoidCallback onParkingTap,
  }) => DgisMap(
    sdkContext: sdkContext,
    showGas: showGas,
    showChargers: showChargers,
    onParkingTap: onParkingTap,
  );
}

/// The 2GIS map with the parking and the driver on it. A tap on the parking
/// opens its scheme, as on the drawing.
class DgisMap extends StatefulWidget {
  const DgisMap({
    super.key,
    required this.sdkContext,
    required this.showGas,
    required this.showChargers,
    required this.onParkingTap,
  });

  final sdk.Context sdkContext;
  final bool showGas;
  final bool showChargers;
  final VoidCallback onParkingTap;

  @override
  State<DgisMap> createState() => _DgisMapState();
}

typedef _PinLook = ({bool stale, int free});

typedef _Icon = ({sdk.Image image, sdk.Anchor anchor, sdk.LogicalPixel width});

class _DgisMapState extends State<DgisMap> {
  static const _parkingTag = 'parking';

  late AppController _app;
  late double _pixelRatio;
  sdk.MapWidgetController? _controller;
  late final _images = sdk.ImageLoader(widget.sdkContext);

  /// Null until the map is ready.
  sdk.MapObjectManager? _objects;
  sdk.Marker? _parking;
  sdk.Marker? _driver;
  _Icon? _driverIcon;

  /// What the markers show now, to change them only when the app's data does.
  _PinLook? _pinLook;
  GeoPoint? _driverAt;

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
      )..addObjectTappedCallback(_onTap);
      unawaited(_start());
    }
    _sync();
  }

  Future<void> _start() async {
    final map = await _controller!.mapAsync;
    final driverIcon = await _drawDriver();
    if (!mounted) return;
    _driverIcon = driverIcon;
    _objects = sdk.MapObjectManager(map);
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
    }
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
    if (info.item.item.userData == _parkingTag) widget.onParkingTap();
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
