import 'package:flutter/services.dart';

const _channel = MethodChannel('moe/camera');

/// Asks for the camera, unless it is allowed already. True: allowed.
Future<bool> askForCamera() async =>
    await _channel.invokeMethod<bool>('ask') ?? false;
