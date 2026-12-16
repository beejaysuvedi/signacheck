import 'dart:async';
import 'dart:typed_data';

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';

/// In-memory [CameraPlatform] so widget tests can drive the scan screen
/// without hardware: initialization succeeds (or fails with a chosen
/// [CameraException]), `takePicture` returns canned bytes and the preview
/// is a plain colored box.
class FakeCameraPlatform extends CameraPlatform {
  FakeCameraPlatform({
    this.takePictureBytes,
    this.createCameraError,
    this.previewWidth = 1280,
    this.previewHeight = 720,
  });

  /// Bytes returned by [takePicture].
  Uint8List? takePictureBytes;

  /// When set, [createCamera] throws it (simulates a permission denial).
  CameraException? createCameraError;

  final double previewWidth;
  final double previewHeight;

  int availableCamerasCalls = 0;
  int createCameraCalls = 0;
  int initializeCameraCalls = 0;
  int takePictureCalls = 0;
  int disposeCalls = 0;
  FlashMode? lastFlashMode;

  final StreamController<CameraInitializedEvent> _initialized =
      StreamController<CameraInitializedEvent>.broadcast();
  final StreamController<CameraErrorEvent> _errors =
      StreamController<CameraErrorEvent>.broadcast();
  final StreamController<DeviceOrientationChangedEvent> _orientations =
      StreamController<DeviceOrientationChangedEvent>.broadcast();

  @override
  Future<List<CameraDescription>> availableCameras() async {
    availableCamerasCalls++;
    return <CameraDescription>[
      const CameraDescription(
        name: 'back',
        lensDirection: CameraLensDirection.back,
        sensorOrientation: 90,
      ),
    ];
  }

  @override
  Future<int> createCamera(
    CameraDescription cameraDescription,
    ResolutionPreset? resolutionPreset, {
    bool enableAudio = false,
  }) async {
    createCameraCalls++;
    final CameraException? error = createCameraError;
    if (error != null) throw error;
    return 1;
  }

  @override
  Future<void> initializeCamera(
    int cameraId, {
    ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown,
  }) async {
    initializeCameraCalls++;
    // The real platform delivers the event after initializeCamera returns;
    // the controller has already subscribed by then.
    scheduleMicrotask(() {
      if (!_initialized.isClosed) {
        _initialized.add(
          CameraInitializedEvent(
            cameraId,
            previewWidth,
            previewHeight,
            ExposureMode.auto,
            false,
            FocusMode.auto,
            false,
          ),
        );
      }
    });
  }

  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int cameraId) =>
      _initialized.stream;

  @override
  Stream<CameraErrorEvent> onCameraError(int cameraId) => _errors.stream;

  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() =>
      _orientations.stream;

  @override
  Future<XFile> takePicture(int cameraId) async {
    takePictureCalls++;
    final Uint8List? bytes = takePictureBytes;
    if (bytes == null) {
      throw CameraException('noBytes', 'Fake camera has no photo bytes.');
    }
    return XFile.fromData(bytes, mimeType: 'image/png');
  }

  @override
  Widget buildPreview(int cameraId) {
    return const ColoredBox(
      color: Color(0xFF123456),
      child: Center(
        child: Text(
          'FAKE_CAMERA_PREVIEW',
          textDirection: TextDirection.ltr,
          style: TextStyle(color: Colors.white, fontSize: 12),
        ),
      ),
    );
  }

  @override
  Future<void> setFlashMode(int cameraId, FlashMode mode) async {
    lastFlashMode = mode;
  }

  @override
  Future<void> dispose(int cameraId) async {
    disposeCalls++;
  }
}
