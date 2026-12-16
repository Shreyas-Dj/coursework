import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_preferences.dart';
import '../services/storage_service.dart';

// Colors used throughout the dark camera screen.
const _backgroundColor = Color(0xFF101110);
const _surfaceColor = Color(0xFF191B18);
const _accentColor = Color(0xFFC6F36A);
const _primaryTextColor = Color(0xFFF0F0EE);
const _mutedTextColor = Color(0xFF888888);

class CaptureScreen extends StatefulWidget {
  const CaptureScreen({super.key});

  @override
  State<CaptureScreen> createState() => _CaptureScreenState();
}

class _CaptureScreenState extends State<CaptureScreen>
    with WidgetsBindingObserver {
  // The controller connects the camera to the live preview and shutter.
  CameraController? _cameraController;
  // Photos taken during this scan stay here until the screen closes.
  final List<XFile> _photos = [];
  // A message to show if the camera cannot be started.
  String? _cameraError;
  // These flags keep the controls in sync while the camera is busy.
  bool _isInitializing = false;
  bool _isCapturing = false;
  bool _flashEnabled = false;
  bool _showGridOverlay = true;
  bool _photoCountReminderEnabled = true;
  int _photoCountReminder = 30;
  // Start with the rear camera when one is available.
  CameraLensDirection _lensDirection = CameraLensDirection.back;

  @override
  void initState() {
    super.initState();
    // Watch for the app being paused so we can release the camera safely.
    WidgetsBinding.instance.addObserver(this);
    _showGridOverlay = AppPreferences.showGridOverlay;
    _photoCountReminderEnabled = AppPreferences.photoCountReminderEnabled;
    _photoCountReminder = AppPreferences.photoCountReminder;
    // Turn on the camera as soon as this screen opens.
    _initializeCamera();
  }

  @override
  void dispose() {
    // Stop watching the app and release the camera when leaving this screen.
    WidgetsBinding.instance.removeObserver(this);
    _cameraController?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;

    // Close the camera when the app is hidden, then reopen it when the app returns.
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _cameraController = null;
      controller.dispose();
    } else if (state == AppLifecycleState.resumed) {
      _initializeCamera();
    }
  }

  Future<void> _initializeCamera({CameraDescription? camera}) async {
    if (_isInitializing) return;
    _isInitializing = true;
    CameraController? pendingController;

    try {
      // Find the available cameras on this phone.
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        throw CameraException(
          'NoCameraAvailable',
          'No camera was found on this device.',
        );
      }

      // Use the requested camera, or choose the one that matches our current side.
      final selectedCamera =
          camera ??
          cameras.firstWhere(
            (availableCamera) =>
                availableCamera.lensDirection == _lensDirection,
            orElse: () => cameras.first,
          );
      final controller = CameraController(
        selectedCamera,
        ResolutionPreset.high,
        // Taking pictures does not need microphone access.
        enableAudio: false,
      );
      pendingController = controller;
      await controller.initialize();

      if (!mounted) return;
      await controller.setFlashMode(FlashMode.off);
      if (!mounted) return;
      // Save the ready camera so the screen can show its preview.
      setState(() {
        _cameraController = controller;
        _cameraError = null;
        _lensDirection = selectedCamera.lensDirection;
        _flashEnabled = false;
      });
      pendingController = null;
    } on CameraException catch (error) {
      if (!mounted) return;
      // Show a helpful message instead of leaving the preview blank.
      setState(() {
        _cameraError = _cameraErrorMessage(error);
        _cameraController = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _cameraError = 'Unable to start the camera: $error';
        _cameraController = null;
      });
    } finally {
      // If setup stopped early, close the camera controller we just created.
      await pendingController?.dispose();
      _isInitializing = false;
    }
  }

  String _cameraErrorMessage(CameraException error) {
    // Explain common camera problems in words that are useful to the user.
    switch (error.code) {
      case 'CameraAccessDenied':
      case 'CameraAccessDeniedWithoutPrompt':
        return 'Camera access is off. Allow camera access in your device settings.';
      case 'NoCameraAvailable':
        return error.description ?? 'No camera was found on this device.';
      default:
        return error.description ??
            'Unable to start the camera (${error.code}).';
    }
  }

  Future<void> _takePhoto() async {
    final controller = _cameraController;
    // Do nothing until the camera is ready, or while another photo is being taken.
    if (controller == null || !controller.value.isInitialized || _isCapturing) {
      return;
    }

    setState(() => _isCapturing = true);
    try {
      // Take a photo and add it to the strip of captured photos.
      final photo = await controller.takePicture();
      await AppPreferences.addTemporaryPhoto(photo.path);
      if (!mounted) return;
      setState(() => _photos.add(photo));
    } on CameraException catch (error) {
      if (!mounted) return;
      _showMessage(_cameraErrorMessage(error));
    } catch (error) {
      if (!mounted) return;
      _showMessage('Could not capture the photo: $error');
    } finally {
      if (mounted) setState(() => _isCapturing = false);
    }
  }

  Future<void> _toggleFlash() async {
    final controller = _cameraController;
    if (controller == null) return;

    final enableFlash = !_flashEnabled;
    try {
      // Turn the camera light on or off and update its button.
      await controller.setFlashMode(
        enableFlash ? FlashMode.torch : FlashMode.off,
      );
      if (mounted) setState(() => _flashEnabled = enableFlash);
    } on CameraException catch (error) {
      if (mounted) _showMessage(_cameraErrorMessage(error));
    }
  }

  Future<void> _switchCamera() async {
    late final List<CameraDescription> cameras;
    try {
      cameras = await availableCameras();
    } on CameraException catch (error) {
      if (mounted) _showMessage(_cameraErrorMessage(error));
      return;
    } catch (error) {
      if (mounted) _showMessage('Unable to switch camera: $error');
      return;
    }
    if (!mounted) return;
    if (cameras.length < 2) {
      _showMessage('This device has only one camera.');
      return;
    }

    // Pick the other side of the phone, then start its camera.
    final direction = _lensDirection == CameraLensDirection.back
        ? CameraLensDirection.front
        : CameraLensDirection.back;
    final camera = cameras.firstWhere(
      (availableCamera) => availableCamera.lensDirection == direction,
      orElse: () => cameras.first,
    );
    final oldController = _cameraController;
    setState(() {
      _cameraController = null;
      _cameraError = null;
    });
    await oldController?.dispose();
    await _initializeCamera(camera: camera);
  }

  void _finishCapture() {
    // Send the saved photo file paths back to the screen that opened the camera.
    Navigator.of(context).pop(_photos.map((photo) => photo.path).toList());
  }

  void _showMessage(String message) {
    // Show a short message at the bottom of the screen.
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _removePhoto(XFile photo) async {
    if (mounted) setState(() => _photos.remove(photo));
    try {
      await StorageService.clearTemporaryPhotos(paths: [photo.path]);
    } on FileSystemException catch (error) {
      debugPrint('Could not remove temporary photo: $error');
    }
  }

  void _reviewPhotos() {
    if (_photos.isEmpty) return;

    // Keep the gallery open underneath the existing full-size photo dialog.
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: _surfaceColor,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.75,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 12, 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'REVIEW PHOTOS  ·  ${_photos.length}',
                          style: const TextStyle(
                            color: _primaryTextColor,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close photo review',
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        icon: const Icon(Icons.close_rounded),
                        color: _mutedTextColor,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: _photos.isEmpty
                      ? const Center(
                          child: Text(
                            'No photos left to review',
                            style: TextStyle(color: _mutedTextColor),
                          ),
                        )
                      : PhotoReviewGallery(
                          photos: _photos,
                          onPhotoTap: (photo) => _reviewPhoto(
                            photo,
                            onRemoved: () => setSheetState(() {}),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _reviewPhoto(XFile photo, {VoidCallback? onRemoved}) {
    // Open a larger preview so the photo can be checked or removed.
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: _surfaceColor,
        insetPadding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.zero,
              child: FutureBuilder(
                future: photo.readAsBytes(),
                builder: (context, snapshot) {
                  if (!snapshot.hasData) {
                    return const SizedBox(
                      height: 300,
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  return Image.memory(
                    snapshot.data!,
                    height: 360,
                    width: double.infinity,
                    fit: BoxFit.contain,
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Photo ${_photos.indexOf(photo) + 1}',
                      style: const TextStyle(
                        color: _primaryTextColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      unawaited(_removePhoto(photo));
                      onRemoved?.call();
                      Navigator.of(dialogContext).pop();
                    },
                    child: const Text(
                      'Remove',
                      style: TextStyle(color: Color(0xFFFF7770)),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: const Text('DONE'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = _cameraController;

    return Scaffold(
      backgroundColor: _backgroundColor,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: Column(
            children: [
              // Close and Done buttons.
              _buildTopBar(),
              const SizedBox(height: 18),
              // Instructions and the number of photos still needed.
              _buildCaptureSummary(),
              const SizedBox(height: 16),
              // Show the camera picture, or an explanation if the camera is unavailable.
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.zero,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (controller != null && controller.value.isInitialized)
                        CameraPreviewFrame(
                          aspectRatio: _cameraPreviewAspectRatio(controller),
                          child: CameraPreview(controller),
                        )
                      else
                        _buildCameraPlaceholder(),
                      if (_showGridOverlay &&
                          controller != null &&
                          controller.value.isInitialized)
                        const IgnorePointer(child: _ViewfinderOverlay()),
                      Positioned(
                        top: 14,
                        right: 14,
                        child: _IconControl(
                          icon: _flashEnabled
                              ? Icons.flash_on_rounded
                              : Icons.flash_off_rounded,
                          label: _flashEnabled
                              ? 'Turn flash off'
                              : 'Turn flash on',
                          onPressed: _toggleFlash,
                          active: _flashEnabled,
                          accentColor: _activeAccentColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              // A reminder to move around the subject between photos.
              _buildGuidance(),
              const SizedBox(height: 12),
              // Small previews of the latest photos.
              _buildRecentPhotos(),
              const SizedBox(height: 12),
              // Buttons for reviewing, taking, and switching cameras.
              _buildCameraControls(),
            ],
          ),
        ),
      ),
    );
  }

  double _cameraPreviewAspectRatio(CameraController controller) {
    final value = controller.value;
    final orientation =
        value.previewPauseOrientation ??
        value.lockedCaptureOrientation ??
        value.deviceOrientation;
    final isLandscape =
        orientation == DeviceOrientation.landscapeLeft ||
        orientation == DeviceOrientation.landscapeRight;
    return isLandscape ? value.aspectRatio : 1 / value.aspectRatio;
  }

  Widget _buildTopBar() {
    // Keep the close button, screen title, and Done button on one line.
    final accentColor = _activeAccentColor;
    return SizedBox(
      height: 44,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Expanded(
            child: Text(
              'NEW SCAN',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: accentColor,
                fontSize: 14,
                fontWeight: FontWeight.w700,
                letterSpacing: 2,
              ),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _IconControl(
                icon: Icons.close_rounded,
                label: 'Close capture',
                onPressed: () => Navigator.of(context).maybePop(),
                accentColor: _activeAccentColor,
              ),
              SizedBox(
                width: 50,
                height: 30,
                child: TextButton(
                  onPressed: _photos.isEmpty ? null : _finishCapture,
                  style: TextButton.styleFrom(
                    backgroundColor: const Color(0xFF191B18),
                    foregroundColor: accentColor,
                    disabledForegroundColor: const Color(0xFF555555),
                    shape: const RoundedRectangleBorder(
                      borderRadius: BorderRadius.zero,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(
                    'DONE',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCaptureSummary() {
    final count = _photos.length;
    final accentColor = _activeAccentColor;
    // Show a different tip once at least 30 photos have been taken.
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _photoCountReminderEnabled && count >= _photoCountReminder
                    ? 'Target reached. Add extra angles for detail'
                    : 'Move around your subject for full coverage',
                style: const TextStyle(color: _mutedTextColor, fontSize: 12),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: _surfaceColor,
            borderRadius: BorderRadius.zero,
            border: Border.all(color: const Color(0xFF343832)),
          ),
          child: Row(
            children: [
              Icon(
                Icons.photo_camera_back_outlined,
                size: 16,
                color: accentColor,
              ),
              const SizedBox(width: 7),
              Text(
                '$count',
                style: const TextStyle(
                  color: _primaryTextColor,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (_photoCountReminderEnabled)
                Text(
                  ' / $_photoCountReminder+',
                  style: const TextStyle(color: _mutedTextColor, fontSize: 12),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCameraPlaceholder() {
    final error = _cameraError;
    final accentColor = _activeAccentColor;
    // Show camera status and offer another try if camera setup failed.
    return Container(
      color: const Color(0xFF090909),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            error == null ? Icons.camera_alt_outlined : Icons.no_photography,
            color: error == null ? accentColor : const Color(0xFFFF7770),
            size: 38,
          ),
          const SizedBox(height: 14),
          Text(
            error ?? (_isInitializing ? 'Starting camera…' : 'Camera preview'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: _primaryTextColor, fontSize: 14),
          ),
          if (error != null) ...[
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: _initializeCamera,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Try again'),
            ),
          ] else if (_isInitializing) ...[
            const SizedBox(height: 16),
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildGuidance() {
    // Remind people to overlap photos so the 3D scan has enough detail.
    final accentColor = _activeAccentColor;
    return Row(
      children: [
        Icon(Icons.tips_and_updates_outlined, color: accentColor, size: 17),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            _captureGuidanceMessage,
            style: const TextStyle(color: _mutedTextColor, fontSize: 12),
          ),
        ),
      ],
    );
  }

  Widget _buildRecentPhotos() {
    if (_photos.isEmpty) {
      // Show an empty strip until the first photo is taken.
      return Container(
        height: 58,
        width: double.infinity,
        decoration: BoxDecoration(
          color: _surfaceColor,
          borderRadius: BorderRadius.zero,
          border: Border.all(color: const Color(0xFF343832)),
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.collections_outlined, color: _mutedTextColor, size: 17),
            SizedBox(width: 8),
            Text(
              'Your photos will appear here',
              style: TextStyle(color: _mutedTextColor, fontSize: 12),
            ),
          ],
        ),
      );
    }

    // Show every photo, newest first, in a horizontally scrollable strip.
    return CapturePhotoStrip(
      photos: _photos.reversed.toList(),
      onPhotoTap: (photo) => _reviewPhoto(photo),
      onReviewTap: _reviewPhotos,
    );
  }

  Widget _buildCameraControls() {
    // Keep the shutter in the middle and the other controls on each side.
    return SizedBox(
      height: 78,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const SizedBox(width: 64),
          Semantics(
            button: true,
            label: 'Take photo',
            child: GestureDetector(
              onTap: _takePhoto,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                width: 70,
                height: 70,
                decoration: BoxDecoration(
                  border: Border.all(
                    color: controllerReady
                        ? _primaryTextColor
                        : _mutedTextColor,
                    width: 3,
                  ),
                ),
                padding: const EdgeInsets.all(6),
                child: Container(
                  decoration: BoxDecoration(
                    color: controllerReady
                        ? _primaryTextColor
                        : const Color(0xFF555555),
                  ),
                  child: _isCapturing
                      ? const Padding(
                          padding: EdgeInsets.all(17),
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: _backgroundColor,
                          ),
                        )
                      : null,
                ),
              ),
            ),
          ),
          SizedBox(
            width: 64,
            child: Align(
              alignment: Alignment.centerRight,
              child: _IconControl(
                icon: Icons.flip_camera_android_rounded,
                label: 'Switch camera',
                onPressed: _switchCamera,
                enabled: controllerReady && !_isInitializing,
                accentColor: _activeAccentColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Color get _activeAccentColor => _accentColor;

  String get _captureGuidanceMessage {
    final count = _photos.length;
    if (count == 0) {
      return 'Keep the subject centered and overlap each shot';
    }
    if (count < 10) {
      return 'Rotate slightly between shots for even coverage';
    }
    if (count < 20) {
      return 'Aim for overlap and keep the subject framed steadily';
    }
    return 'Great coverage. Keep at it gng for extra detail';
  }

  bool get controllerReady =>
      _cameraController != null && _cameraController!.value.isInitialized;
}

// Crop the camera preview to fill the viewfinder without distorting it.
class CameraPreviewFrame extends StatelessWidget {
  const CameraPreviewFrame({
    super.key,
    required this.aspectRatio,
    required this.child,
  });

  final double aspectRatio;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (!constraints.maxWidth.isFinite ||
          !constraints.maxHeight.isFinite ||
          constraints.maxWidth <= 0 ||
          constraints.maxHeight <= 0 ||
          aspectRatio <= 0) {
        return Center(child: child);
      }

      final frameWidth = constraints.maxWidth;
      final frameHeight = constraints.maxHeight;
      final frameAspectRatio = frameWidth / frameHeight;
      final previewWidth = aspectRatio > frameAspectRatio
          ? frameHeight * aspectRatio
          : frameWidth;
      final previewHeight = aspectRatio > frameAspectRatio
          ? frameHeight
          : frameWidth / aspectRatio;

      return ClipRect(
        child: OverflowBox(
          alignment: Alignment.center,
          minWidth: previewWidth,
          maxWidth: previewWidth,
          minHeight: previewHeight,
          maxHeight: previewHeight,
          child: SizedBox(
            width: previewWidth,
            height: previewHeight,
            child: child,
          ),
        ),
      );
    },
  );
}

// A horizontally scrollable row of captured photos and a separate review action.
class CapturePhotoStrip extends StatelessWidget {
  const CapturePhotoStrip({
    super.key,
    required this.photos,
    required this.onPhotoTap,
    required this.onReviewTap,
  });

  final List<XFile> photos;
  final ValueChanged<XFile> onPhotoTap;
  final VoidCallback onReviewTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 58,
      child: Row(
        children: [
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: photos.length,
              separatorBuilder: (context, index) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final photo = photos[index];
                return InkWell(
                  key: ValueKey(photo.path),
                  onTap: () => onPhotoTap(photo),
                  child: SizedBox(
                    width: 58,
                    height: 58,
                    child: ClipRRect(
                      borderRadius: BorderRadius.zero,
                      child: FutureBuilder(
                        future: photo.readAsBytes(),
                        builder: (context, snapshot) => Container(
                          color: _surfaceColor,
                          alignment: Alignment.center,
                          child: snapshot.hasData
                              ? Image.memory(
                                  snapshot.data!,
                                  fit: BoxFit.cover,
                                  width: 58,
                                  height: 58,
                                )
                              : Icon(
                                  snapshot.hasError
                                      ? Icons.broken_image_outlined
                                      : Icons.image_outlined,
                                  color: _mutedTextColor,
                                ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 58,
            height: 58,
            child: TextButton(
              onPressed: photos.isEmpty ? null : onReviewTap,
              style: TextButton.styleFrom(
                backgroundColor: _surfaceColor,
                foregroundColor: _mutedTextColor,
                disabledForegroundColor: const Color(0xFF555555),
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.zero,
                ),
                padding: EdgeInsets.zero,
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: const TextStyle(fontSize: 11),
              ),
              child: const Column(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.open_in_full_rounded, size: 15),
                  SizedBox(height: 4),
                  Text('Review'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// A scrollable grid used by the photo review sheet.
class PhotoReviewGallery extends StatelessWidget {
  const PhotoReviewGallery({
    super.key,
    required this.photos,
    required this.onPhotoTap,
  });

  final List<XFile> photos;
  final ValueChanged<XFile> onPhotoTap;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 10,
        mainAxisSpacing: 12,
        childAspectRatio: 0.78,
      ),
      itemCount: photos.length,
      itemBuilder: (context, index) {
        final photo = photos[index];
        return InkWell(
          onTap: () => onPhotoTap(photo),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: FutureBuilder(
                  future: photo.readAsBytes(),
                  builder: (context, snapshot) {
                    if (!snapshot.hasData) {
                      return Container(
                        color: _backgroundColor,
                        alignment: Alignment.center,
                        child: Icon(
                          snapshot.hasError
                              ? Icons.broken_image_outlined
                              : Icons.image_outlined,
                          color: _mutedTextColor,
                        ),
                      );
                    }
                    return Image.memory(
                      snapshot.data!,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) => Container(
                        color: _backgroundColor,
                        alignment: Alignment.center,
                        child: const Icon(
                          Icons.broken_image_outlined,
                          color: _mutedTextColor,
                        ),
                      ),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Photo ${index + 1}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: _primaryTextColor,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// A round button used for camera actions such as flash and camera switching.
class _IconControl extends StatelessWidget {
  const _IconControl({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.active = false,
    this.enabled = true,
    this.accentColor = const Color.from(
      alpha: 1,
      red: 0.776,
      green: 0.953,
      blue: 0.416,
    ),
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool active;
  final bool enabled;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: active ? accentColor.withValues(alpha: 0.16) : _surfaceColor,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        child: InkWell(
          customBorder: const RoundedRectangleBorder(
            borderRadius: BorderRadius.zero,
          ),
          onTap: enabled ? onPressed : null,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Icon(
              icon,
              color: enabled
                  ? (active ? accentColor : _primaryTextColor)
                  : _mutedTextColor,
              size: 19,
            ),
          ),
        ),
      ),
    );
  }
}

class _ViewfinderOverlay extends StatelessWidget {
  const _ViewfinderOverlay();

  @override
  Widget build(BuildContext context) {
    // Draw the photo guide lines over the live camera picture.
    return CustomPaint(painter: _ViewfinderPainter());
  }
}

class _ViewfinderPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    // Divide the picture into thirds to help line up each shot.
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..strokeWidth = 0.7;
    for (var division = 1; division < 3; division++) {
      final x = size.width * division / 3;
      final y = size.height * division / 3;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // Draw a small box in the center to mark the focus area.
    final focusPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final focusRect = Rect.fromCenter(
      center: Offset(size.width / 2, size.height / 2),
      width: 46,
      height: 46,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(focusRect, const Radius.circular(4)),
      focusPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
