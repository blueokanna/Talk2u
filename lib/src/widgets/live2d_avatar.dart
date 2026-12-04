import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:talk2u/l10n/generated/app_localizations.dart';
import 'package:talk2u/src/services/accelerator_telemetry_service.dart';
import 'package:talk2u/src/rendering/motion_policy.dart';
import 'package:talk2u/src/rendering/avatar_frame_gate.dart';
import 'package:talk2u/src/services/offline_speech_service.dart';
import 'package:talk2u/src/services/companion_behavior.dart';
import 'package:talk2u/src/theme/app_shapes.dart';
import 'package:webview_cef/webview_cef.dart';
import 'package:webview_windows/webview_windows.dart' as windows_webview;

abstract final class Live2dModelPaths {
  static const bundledDeepSeek =
      'asset:///model/Live2d/deepseek/deepseek_l2d/deepseek.model3.json';
  static const bundledMao =
      'asset:///model/Live2d/mao/runtime/mao_pro.model3.json';
}

Future<void>? _desktopCefInitialization;

Future<void> _initializeDesktopCef() async {
  final existing = _desktopCefInitialization;
  if (existing != null) return existing;
  final initialization = WebviewManager().initialize(userAgent: 'Talk2U/1.0');
  _desktopCefInitialization = initialization;
  try {
    await initialization;
  } catch (_) {
    if (identical(_desktopCefInitialization, initialization)) {
      _desktopCefInitialization = null;
    }
    rethrow;
  }
}

/// Drives the avatar from the chat page without knowing which platform
/// renderer is active. Performances are delivered through the same cue channel
/// the speech timeline uses, so they are ordered with spoken cues.
class Live2dAvatarController extends ChangeNotifier {
  VoidCallback? _openDiagnostics;
  void showDiagnostics() => _openDiagnostics?.call();
  String _cue = '';
  int _revision = 0;

  String get cue => _cue;
  int get revision => _revision;
  Offset _gaze = Offset.zero;
  Offset get gaze => _gaze;
  bool _tracking = false;
  bool get tracking => _tracking;
  Set<String> _supportedCues = const {};
  bool supports(String cue) => _supportedCues.contains(cue);

  /// Normalized mirrored screen coordinates: left/top -1, right/bottom +1.
  void lookAt(double x, double y) {
    final next = Offset(
      x.isFinite ? x.clamp(-1.0, 1.0) : 0,
      y.isFinite ? y.clamp(-1.0, 1.0) : 0,
    );
    if (_tracking && (next - _gaze).distanceSquared < 0.0001) return;
    _tracking = true;
    _gaze = next;
    notifyListeners();
  }

  void clearGaze() {
    if (!_tracking) return;
    _tracking = false;
    _gaze = Offset.zero;
    notifyListeners();
  }

  void perform(String cue) {
    if (cue.isEmpty) return;
    _cue = cue;
    _revision++;
    notifyListeners();
  }
}

enum AvatarAttention { idle, listening, thinking }

class Live2dAvatar extends StatefulWidget {
  final String modelPath;
  final Live2dAvatarController? controller;
  final VoidCallback? onTap;
  final ValueChanged<AvatarTouch>? onTouch;

  /// Set false for hidden IndexedStack/Offstage children. Route visibility also
  /// follows TickerMode; paint occlusion cannot be inferred by a platform view.
  final bool visible;
  final bool showDiagnosticsButton;
  final bool highRefreshRate;
  final AvatarAttention attention;

  const Live2dAvatar({
    super.key,
    required this.modelPath,
    this.controller,
    this.onTap,
    this.onTouch,
    this.visible = true,
    this.showDiagnosticsButton = true,
    this.highRefreshRate = true,
    this.attention = AvatarAttention.idle,
  });

  @override
  State<Live2dAvatar> createState() => _Live2dAvatarState();
}

class _Live2dAvatarState extends State<Live2dAvatar>
    with WidgetsBindingObserver {
  bool _rendererReady = false;
  bool _foreground = true;
  bool _tickerEnabled = true;
  bool _reducedMotion = false;
  bool get _active => _foreground && _tickerEnabled && widget.visible;

  int? _lastBackgroundColor;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final policy = AppMotionPolicy.of(context);
    _tickerEnabled = policy.active;
    _reducedMotion = policy.reducedMotion;
    final backgroundColor = Theme.of(context).colorScheme.surface.toARGB32();
    if (_lastBackgroundColor != backgroundColor) {
      _lastBackgroundColor = backgroundColor;
      // The initial value travels in creationParams. A theme change while the
      // platform view already exists must update the native clear colour, or the
      // avatar keeps the old light background in dark mode (and vice versa).
      _invoke('setBackgroundColor', {'value': backgroundColor});
    }
    _syncRenderPolicy();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _syncRenderPolicy();
  }

  void _syncRenderPolicy() {
    _invoke('setRenderPolicy', {
      'active': _active,
      'reducedMotion': _reducedMotion,
      'highRefreshRate': widget.highRefreshRate,
    });
    if (_active && _rendererReady) {
      _syncAttention();
      _pushSpeechState();
      _syncController();
    }
  }

  MethodChannel? _channel;
  WebViewController? _desktopController;
  windows_webview.WebviewController? _windowsController;
  StreamSubscription<dynamic>? _windowsMessageSubscription;
  double _lastAmplitude = -1;
  bool _wasSpeaking = false;
  int _lastCueRevision = -1;
  int _lastControllerRevision = -1;
  Offset? _lastGaze;
  bool? _lastTracking;
  String? _error;
  Map<String, dynamic>? _readyDetails;
  bool _diagnosticsLoading = false;
  bool _recoverableError = false;
  bool _restartScheduled = false;
  int _viewGeneration = 0;
  int _automaticRestarts = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    OfflineSpeechService.instance.addListener(_syncMouth);
    widget.controller?.addListener(_syncController);
    widget.controller?._openDiagnostics = _showDiagnostics;
    _lastControllerRevision = widget.controller?.revision ?? -1;
    if (_usesDesktopRenderer) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_usesWindowsWebView) {
          unawaited(_initializeWindowsRenderer());
        } else {
          unawaited(_initializeDesktopRenderer());
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant Live2dAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?.removeListener(_syncController);
      if (oldWidget.controller?._openDiagnostics == _showDiagnostics) {
        oldWidget.controller?._openDiagnostics = null;
      }
      widget.controller?._openDiagnostics = _showDiagnostics;
      oldWidget.controller?._supportedCues = const {};
      widget.controller?._supportedCues = _supportedCues;
      widget.controller?.addListener(_syncController);
      _lastControllerRevision = widget.controller?.revision ?? -1;
    }
    if (oldWidget.modelPath != widget.modelPath) {
      _restartRenderer();
    } else if (oldWidget.visible != widget.visible ||
        oldWidget.highRefreshRate != widget.highRefreshRate) {
      _syncRenderPolicy();
    } else if (oldWidget.attention != widget.attention) {
      _syncAttention();
    }
  }

  void _syncAttention() {
    if (!_active || !_rendererReady || _channel == null) return;
    _invoke('setAttention', {'phase': widget.attention.name});
  }

  void _syncController({bool force = false}) {
    final controller = widget.controller;
    if (controller == null || !_rendererReady) return;
    if (_active &&
        !_reducedMotion &&
        (controller.gaze != _lastGaze ||
            controller.tracking != _lastTracking)) {
      _lastGaze = controller.gaze;
      _lastTracking = controller.tracking;
      _invoke('setGaze', {
        'x': controller.gaze.dx,
        'y': controller.gaze.dy,
        'tracking': controller.tracking,
      });
    }
    if (!force && controller.revision == _lastControllerRevision) return;
    _lastControllerRevision = controller.revision;
    if (_rendererReady &&
        _active &&
        !_reducedMotion &&
        controller.cue.isNotEmpty) {
      _invoke('perform', {'cue': controller.cue});
    }
  }

  bool get _usesWindowsWebView =>
      defaultTargetPlatform == TargetPlatform.windows;
  bool get _usesDesktopCef => defaultTargetPlatform == TargetPlatform.linux;
  bool get _usesDesktopRenderer => _usesWindowsWebView || _usesDesktopCef;

  void _syncMouth() {
    _pushSpeechState();
  }

  void _pushSpeechState({bool force = false}) {
    if (!_rendererReady || !_active) return;
    final speech = OfflineSpeechService.instance;
    if (force || speech.speaking != _wasSpeaking) {
      _invoke('setSpeaking', {'value': speech.speaking});
      if (!speech.speaking && !speech.generating) {
        _invoke('setMouth', {'value': 0.0});
        _invoke('resetExpression', const {});
        _lastCueRevision = -1;
      }
    }
    if (speech.speaking &&
        (force || speech.animationCueRevision != _lastCueRevision)) {
      if (!_reducedMotion) {
        _invoke('perform', {'cue': speech.animationCue});
      }
      _lastCueRevision = speech.animationCueRevision;
    }
    _wasSpeaking = speech.speaking;
    final value = speech.amplitude;
    final changedClosure = (value == 0) != (_lastAmplitude == 0);
    if (!force && !changedClosure && (value - _lastAmplitude).abs() < 0.025) {
      return;
    }
    _lastAmplitude = value;
    _invoke('setMouth', {'value': value});
  }

  void _invoke(String method, Map<String, Object> arguments) {
    _channel?.invokeMethod<void>(method, arguments).catchError((_) {});
    if (_desktopController == null && _windowsController == null) return;
    var script = switch (method) {
      'setRenderPolicy' =>
        'window.Talk2UFrameGate?.setPolicy(${jsonEncode(arguments)})',
      'setGaze' =>
        'Talk2UAvatar.setGaze?.(${jsonEncode(arguments['x'])}, ${jsonEncode(arguments['y'])})',
      'setMouth' => 'Talk2UAvatar.setMouth(${jsonEncode(arguments['value'])})',
      'setSpeaking' =>
        'Talk2UAvatar.setSpeaking(${jsonEncode(arguments['value'])})',
      'perform' => 'Talk2UAvatar.perform(${jsonEncode(arguments['cue'])})',
      'resetExpression' => 'Talk2UAvatar.resetExpression()',
      _ => null,
    };
    if (script == null) return;
    if (method != 'setRenderPolicy') {
      script = '$script; window.Talk2UFrameGate?.invalidate()';
    }
    final desktop = _desktopController;
    if (desktop != null && desktop.value) {
      desktop.executeJavaScript(script).catchError((_) {});
    }
    final windows = _windowsController;
    if (windows != null && windows.value.isInitialized) {
      windows.executeScript(script).catchError((_) {});
    }
  }

  String _desktopAssetPath(String relativePath) {
    final separator = Platform.pathSeparator;
    final executableDirectory = File(Platform.resolvedExecutable).parent.path;
    final normalizedRelativePath = relativePath.replaceAll('/', separator);
    return '$executableDirectory${separator}data${separator}flutter_assets'
        '$separator$normalizedRelativePath';
  }

  String _desktopModelUri() {
    const prefix = 'asset:///';
    if (widget.modelPath.startsWith(prefix)) {
      return Uri.file(
        _desktopAssetPath(widget.modelPath.substring(prefix.length)),
      ).toString();
    }
    final parsed = Uri.tryParse(widget.modelPath);
    if (parsed != null && parsed.hasScheme) return parsed.toString();
    return Uri.file(widget.modelPath).toString();
  }

  String _desktopPageUri() => Uri.file(
    _desktopAssetPath('assets/live2d/index.html'),
  ).replace(queryParameters: {'model': _desktopModelUri()}).toString();

  /// Desktop renderers load a Web host from bundled assets. Cubism Core for Web
  /// is licensed and cannot ship here, so a build without the host files has no
  /// renderer at all; reporting that precisely beats a failed WebView page.
  Future<bool> _desktopHostInstalled() async {
    try {
      final host = await rootBundle.load('assets/live2d/index.html');
      return host.lengthInBytes > 0;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _ensureDesktopHost() async {
    if (await _desktopHostInstalled()) return true;
    if (!mounted) return false;
    setState(() {
      _error = AppLocalizations.of(context).live2dDesktopHostMissing;
      _recoverableError = false;
    });
    return false;
  }

  Future<void> _initializeWindowsRenderer() async {
    if (!await _ensureDesktopHost()) return;
    final generation = _viewGeneration;
    final controller = windows_webview.WebviewController();
    StreamSubscription<dynamic>? subscription;
    try {
      await controller.initialize();
      if (!mounted || generation != _viewGeneration) {
        controller.dispose();
        return;
      }
      await controller.setBackgroundColor(Colors.transparent);
      await controller.addVirtualHostNameMapping(
        'talk2u.assets',
        _desktopAssetPath(''),
        windows_webview.WebviewHostResourceAccessKind.allow,
      );
      final modelMapping = _windowsModelMapping();
      final modelFolder = modelMapping.folder;
      if (modelFolder != null) {
        await controller.addVirtualHostNameMapping(
          'talk2u.model',
          modelFolder,
          windows_webview.WebviewHostResourceAccessKind.allow,
        );
      }
      await controller.addScriptToExecuteOnDocumentCreated(
        avatarFrameGateScript(active: _active, reducedMotion: _reducedMotion),
      );
      if (!mounted || generation != _viewGeneration) {
        controller.dispose();
        return;
      }
      await controller.addScriptToExecuteOnDocumentCreated('''
        window.Talk2uNative = {
          postMessage: message => window.chrome.webview.postMessage(message),
          getRendererCapabilities: () => JSON.stringify({
            viewHardwareAccelerated: true,
            applicationHardwareAccelerationRequested: true,
            webViewVersion: navigator.userAgent,
            nativeProbe: {
              preferredNativeBackend: 'WebView2 GPU compositor'
            }
          })
        };
      ''');
      if (!mounted || generation != _viewGeneration) {
        controller.dispose();
        return;
      }
      subscription = controller.webMessage.listen((message) {
        if (!mounted || generation != _viewGeneration) return;
        if (message is String) {
          _handleStatus(message);
        } else if (message != null) {
          _handleStatus(jsonEncode(message));
        }
      });
      _windowsMessageSubscription = subscription;
      _windowsController = controller;
      final page = Uri.https('talk2u.assets', '/assets/live2d/index.html', {
        'model': modelMapping.url,
      }).toString();
      await controller.loadUrl(page);
      if (!mounted || generation != _viewGeneration) {
        await subscription.cancel();
        return; // Restart/dispose already released this assigned controller.
      }
      _syncRenderPolicy();
      setState(() {});
    } catch (error) {
      await subscription?.cancel();
      if (!mounted || generation != _viewGeneration) {
        if (subscription == null) controller.dispose();
        return;
      }
      if (identical(_windowsController, controller)) {
        _windowsController = null;
        _windowsMessageSubscription = null;
      }
      controller.dispose();
      final strings = AppLocalizations.of(context);
      setState(() {
        _error = strings.live2dRuntimeFailed('$error');
        _recoverableError = true;
      });
    }
  }

  ({String url, String? folder}) _windowsModelMapping() {
    const assetPrefix = 'asset:///';
    if (widget.modelPath.startsWith(assetPrefix)) {
      return (
        url: Uri.https(
          'talk2u.assets',
          '/${widget.modelPath.substring(assetPrefix.length)}',
        ).toString(),
        folder: null,
      );
    }

    final parsed = Uri.tryParse(widget.modelPath);
    if (parsed != null && parsed.hasScheme && parsed.scheme != 'file') {
      return (url: parsed.toString(), folder: null);
    }
    final modelFile = File(
      parsed?.scheme == 'file' ? parsed!.toFilePath() : widget.modelPath,
    ).absolute;
    var root = modelFile.parent;
    var foundImportRoot = false;
    while (root.parent.path != root.path) {
      if (p.basename(root.path).toLowerCase() == 'live2d_models') {
        foundImportRoot = true;
        break;
      }
      root = root.parent;
    }
    if (!foundImportRoot) root = modelFile.parent;
    final relative = p
        .relative(modelFile.path, from: root.path)
        .replaceAll('\\', '/');
    return (
      url: Uri.https('talk2u.model', '/$relative').toString(),
      folder: root.path,
    );
  }

  Future<void> _initializeDesktopRenderer() async {
    if (!await _ensureDesktopHost()) return;
    final generation = _viewGeneration;
    try {
      await _initializeDesktopCef();
      if (!mounted || generation != _viewGeneration) return;
      final controller = WebviewManager().createWebView(
        loading: const Center(child: CircularProgressIndicator()),
        injectUserScripts: InjectUserScripts()
          ..add(
            UserScript(
              avatarFrameGateScript(
                active: _active,
                reducedMotion: _reducedMotion,
              ),
              ScriptInjectTime.LOAD_START,
            ),
          ),
      );
      _desktopController = controller;
      controller.setWebviewListener(
        WebviewEventsListener(
          onConsoleMessage: (level, message, source, line) {
            if (level >= 4 &&
                mounted &&
                generation == _viewGeneration &&
                _error == null) {
              final strings = AppLocalizations.of(context);
              setState(() => _error = strings.live2dScriptFailed(message));
            }
          },
        ),
      );
      await controller.initialize(_desktopPageUri());
      if (!mounted || generation != _viewGeneration) return;
      await controller.setJavaScriptChannels({
        JavascriptChannel(
          name: 'Talk2uNative',
          onMessageReceived: (message) {
            if (mounted && generation == _viewGeneration) {
              _handleStatus(message.message);
            }
          },
        ),
      });
      if (!mounted || generation != _viewGeneration) return;
      await controller.executeJavaScript('window.flushTalk2uStatus?.()');
      if (!mounted || generation != _viewGeneration) return;
      _syncRenderPolicy();
      setState(() {});
    } catch (error) {
      if (!mounted || generation != _viewGeneration) return;
      final strings = AppLocalizations.of(context);
      setState(() {
        _error = strings.live2dRuntimeFailed('$error');
        _recoverableError = true;
      });
    }
  }

  void _onCreated(int viewId) {
    final generation = _viewGeneration;
    final channel = MethodChannel('talk2u/live2d_$viewId');
    _channel?.setMethodCallHandler(null);
    channel.setMethodCallHandler((call) async {
      if (generation != _viewGeneration ||
          call.method != 'status' ||
          call.arguments is! String) {
        return;
      }
      _handleStatus(call.arguments as String);
    });
    _channel = channel;
    _syncRenderPolicy();
    if (mounted) {
      setState(() {
        _error = null;
        _readyDetails = null;
        _recoverableError = false;
      });
    }
    channel.invokeMethod<String>('getStatus').then((status) {
      if (mounted && generation == _viewGeneration && status != null) {
        _handleStatus(status);
      }
    }, onError: (_) {});
  }

  void _handleStatus(String message) {
    try {
      final status = jsonDecode(message) as Map<String, dynamic>;
      if (!mounted) return;
      final strings = AppLocalizations.of(context);
      setState(() {
        _error = status['type'] == 'error'
            ? status['message'] as String? ?? strings.live2dLoadFailed
            : null;
        _recoverableError =
            status['type'] == 'error' && status['recoverable'] == true;
        if (status['type'] == 'ready') {
          _readyDetails = status;
          widget.controller?._supportedCues = _supportedCues;
        } else if (status['type'] == 'error') {
          _readyDetails = null;
          _rendererReady = false;
          widget.controller?._supportedCues = const {};
        }
      });
      if (status['type'] == 'ready' && !_rendererReady) {
        _rendererReady = true;
        _syncRenderPolicy();
        _pushSpeechState();
        _syncController();
      }
      if (_recoverableError && _automaticRestarts < 1) {
        _automaticRestarts++;
        _scheduleRendererRestart();
      }
    } catch (_) {
      if (mounted) {
        final strings = AppLocalizations.of(context);
        setState(() => _error = strings.live2dInvalidStatus);
      }
    }
  }

  Set<String> get _supportedCues =>
      (_readyDetails?['cueCoverage'] as List?)?.whereType<String>().toSet() ??
      const {};

  void _scheduleRendererRestart() {
    if (_restartScheduled) return;
    _restartScheduled = true;
    Future<void>.delayed(const Duration(milliseconds: 500), () {
      _restartScheduled = false;
      if (mounted && _recoverableError) _restartRenderer();
    });
  }

  void _restartRenderer() {
    widget.controller?._supportedCues = const {};
    _rendererReady = false;
    _wasSpeaking = false;
    _lastGaze = null;
    _channel?.setMethodCallHandler(null);
    _channel = null;
    _desktopController?.dispose();
    _desktopController = null;
    unawaited(_windowsMessageSubscription?.cancel());
    _windowsMessageSubscription = null;
    _windowsController?.dispose();
    _windowsController = null;
    setState(() {
      _viewGeneration++;
      _error = null;
      _readyDetails = null;
      _recoverableError = false;
      _lastAmplitude = -1;
      _lastCueRevision = -1;
    });
    if (_usesWindowsWebView) {
      unawaited(_initializeWindowsRenderer());
    } else if (_usesDesktopCef) {
      unawaited(_initializeDesktopRenderer());
    }
  }

  Map<String, dynamic> _decodeDiagnostics(
    String raw,
    AppLocalizations strings,
  ) {
    dynamic value = jsonDecode(raw);
    if (value is String) value = jsonDecode(value);
    if (value is! Map) throw FormatException(strings.diagnosticsInvalidJson);
    return Map<String, dynamic>.from(value);
  }

  Future<void> _showDiagnostics() async {
    if (_diagnosticsLoading ||
        (_channel == null &&
            _desktopController == null &&
            _windowsController == null)) {
      return;
    }
    final strings = AppLocalizations.of(context);
    setState(() => _diagnosticsLoading = true);
    try {
      final details = await _readDiagnostics(strings);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) => _Live2dDiagnosticsDialog(
          initialDetails: details,
          strings: strings,
          read: () => _readDiagnostics(strings),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.diagnosticsFailed('$error'))),
      );
    } finally {
      if (mounted) setState(() => _diagnosticsLoading = false);
    }
  }

  Future<Map<String, dynamic>> _readDiagnostics(
    AppLocalizations strings,
  ) async {
    final raw = _channel != null
        ? await _channel!.invokeMethod<String>('diagnostics')
        : _windowsController != null
        ? await _windowsController!.executeScript('Talk2UAvatar.diagnostics()')
        : await _desktopController!.evaluateJavascript(
            'Talk2UAvatar.diagnostics()',
          );
    if (raw == null) return _readyDetails ?? const {};
    return _decodeDiagnostics(raw.toString(), strings);
  }

  @override
  void dispose() {
    if (widget.controller?._openDiagnostics == _showDiagnostics) {
      widget.controller?._openDiagnostics = null;
    }
    widget.controller?._supportedCues = const {};
    _viewGeneration++;
    WidgetsBinding.instance.removeObserver(this);
    OfflineSpeechService.instance.removeListener(_syncMouth);
    widget.controller?.removeListener(_syncController);
    _channel?.setMethodCallHandler(null);
    _desktopController?.dispose();
    unawaited(_windowsMessageSubscription?.cancel());
    _windowsController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final Widget renderer;
    if (defaultTargetPlatform == TargetPlatform.android) {
      renderer = PlatformViewLink(
        key: ValueKey('${widget.modelPath}::$_viewGeneration'),
        viewType: 'talk2u/live2d',
        surfaceFactory: (context, controller) => AndroidViewSurface(
          controller: controller as AndroidViewController,
          gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
          hitTestBehavior: PlatformViewHitTestBehavior.opaque,
        ),
        onCreatePlatformView: (params) {
          return PlatformViewsService.initExpensiveAndroidView(
              id: params.id,
              viewType: 'talk2u/live2d',
              layoutDirection: TextDirection.ltr,
              creationParams: {
                'modelPath': widget.modelPath,
                'active': _active,
                'reducedMotion': _reducedMotion,
                'highRefreshRate': widget.highRefreshRate,
                'backgroundColor': Theme.of(
                  context,
                ).colorScheme.surface.toARGB32(),
              },
              creationParamsCodec: const StandardMessageCodec(),
            )
            ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
            ..addOnPlatformViewCreatedListener(_onCreated)
            ..create();
        },
      );
    } else if (_usesWindowsWebView) {
      final controller = _windowsController;
      renderer = controller == null
          ? const Center(child: CircularProgressIndicator())
          : windows_webview.Webview(controller);
    } else if (_usesDesktopCef) {
      final controller = _desktopController;
      renderer = controller == null
          ? const Center(child: CircularProgressIndicator())
          : ValueListenableBuilder<bool>(
              valueListenable: controller,
              builder: (context, ready, _) =>
                  ready ? controller.webviewWidget : controller.loadingWidget,
            );
    } else {
      renderer = Center(child: Text(strings.currentPlatformUnavailable));
    }
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          renderer,
          if (widget.onTap != null || widget.onTouch != null)
            Positioned.fill(
              child: LayoutBuilder(
                builder: (context, bounds) => Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    radius: 36,
                    highlightColor: Colors.transparent,
                    onTap: () {},
                    onTapUp: (tap) async {
                      final channel = _channel;
                      if (widget.onTouch == null ||
                          channel == null ||
                          !_rendererReady) {
                        widget.onTap?.call();
                        return;
                      }
                      try {
                        final area = await channel
                            .invokeMethod<String>('hitTest', {
                              'x': tap.localPosition.dx / bounds.maxWidth,
                              'y': tap.localPosition.dy / bounds.maxHeight,
                            });
                        if (!mounted ||
                            !_active ||
                            !identical(channel, _channel)) {
                          return;
                        }
                        for (final region in AvatarTouch.values) {
                          if (region.name == area) {
                            widget.onTouch?.call(region);
                            return;
                          }
                        }
                        widget.onTap?.call();
                      } on PlatformException {
                        /* A retiring platform view can reject a tap. */
                      }
                    },
                  ),
                ),
              ),
            ),
          if (widget.showDiagnosticsButton && _readyDetails != null)
            Align(
              alignment: Alignment.topRight,
              child: SafeArea(
                child: IconButton.filledTonal(
                  tooltip: strings.live2dDiagnosticsTooltip,
                  onPressed: _diagnosticsLoading ? null : _showDiagnostics,
                  icon: _diagnosticsLoading
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.info_outline),
                ),
              ),
            ),
          if (_error != null)
            Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Material(
                  color: Theme.of(context).colorScheme.errorContainer,
                  shape: AppShapes.field,
                  clipBehavior: Clip.antiAlias,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _error!,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onErrorContainer,
                                ),
                          ),
                        ),
                        IconButton(
                          tooltip: strings.reloadLive2d,
                          onPressed: _restartRenderer,
                          icon: const Icon(Icons.refresh),
                          color: Theme.of(context).colorScheme.onErrorContainer,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Live2dDiagnosticsDialog extends StatefulWidget {
  const _Live2dDiagnosticsDialog({
    required this.initialDetails,
    required this.strings,
    required this.read,
  });

  final Map<String, dynamic> initialDetails;
  final AppLocalizations strings;
  final Future<Map<String, dynamic>> Function() read;

  @override
  State<_Live2dDiagnosticsDialog> createState() =>
      _Live2dDiagnosticsDialogState();
}

class _Live2dDiagnosticsDialogState extends State<_Live2dDiagnosticsDialog> {
  late Map<String, dynamic> _details = widget.initialDetails;
  AcceleratorTelemetrySample? _accelerator =
      AcceleratorTelemetryService.instance.latest;
  Timer? _timer;
  bool _refreshing = false;
  bool _mounted = true;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
    _refresh();
  }

  @override
  void dispose() {
    _mounted = false;
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    _refreshing = true;
    try {
      final details = await widget.read();
      final accelerator = await AcceleratorTelemetryService.instance.sample();
      if (!_mounted || !mounted) return;
      setState(() {
        _details = details;
        _accelerator = accelerator;
      });
    } catch (_) {
      // Keep the last good sample; a transient platform-channel failure must
      // not tear down a dialog the user is reading.
    } finally {
      _refreshing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    final usage = _details['resourceUsage'] as Map?;
    final renderer = _details['renderer'] as Map?;
    final policy = _details['rendererPolicy'] as Map?;
    final platform = renderer?['platform'] as Map?;
    final interop = platform?['vulkanInterop'] as Map?;
    final backend =
        policy?['actualBackend']?.toString() ??
        renderer?['backend']?.toString() ??
        strings.usageUnavailable;
    final gpuDevice =
        interop?['device']?.toString() ??
        renderer?['renderer']?.toString() ??
        strings.usageUnavailable;
    final frameCount = _details['frameCount']?.toString() ?? '0';
    final accelerator = _accelerator;
    return AlertDialog(
      title: Text(strings.live2dDiagnostics),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  strings.live2dDiagnosticsAutoRefresh,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            _DiagnosticRow(label: strings.renderBackend, value: backend),
            _DiagnosticRow(label: strings.gpuDevice, value: gpuDevice),
            _DiagnosticRow(label: strings.renderedFrames, value: frameCount),
            _DiagnosticRow(
              label: strings.cpuUsage,
              value: _usageText(
                usage?['cpu'] as Map?,
                strings,
                strings.usageUnavailable,
              ),
            ),
            _DiagnosticRow(
              label: strings.gpuUsage,
              value: _usageText(
                usage?['gpu'] as Map?,
                strings,
                strings.gpuUsageUnavailable,
              ),
            ),
            _DiagnosticRow(
              label: strings.npuUsage,
              value:
                  accelerator?.available != true || accelerator?.percent == null
                  ? strings.npuUsageUnavailable
                  : strings.npuRecentWorkload(
                      accelerator!.percent!.toStringAsFixed(1),
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.close),
        ),
      ],
    );
  }
}

String _usageText(
  Map<dynamic, dynamic>? metric,
  AppLocalizations strings,
  String unavailable,
) {
  final percent = metric?['percent'];
  if (metric?['available'] != true || percent is! num) return unavailable;
  return strings.percentValue(percent.toStringAsFixed(1));
}

class _DiagnosticRow extends StatelessWidget {
  final String label;
  final String value;

  const _DiagnosticRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 82,
          child: Text(label, style: Theme.of(context).textTheme.labelMedium),
        ),
        const SizedBox(width: 12),
        Expanded(child: SelectableText(value)),
      ],
    ),
  );
}
