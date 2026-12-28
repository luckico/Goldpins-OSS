// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Which side Apple's iOS 27 vertical bar sits on (`UITraitCollection.verticalBarEdge`).
enum VerticalBarEdge { none, leading, trailing }

/// Immutable snapshot of the native iOS 27 bar & fold metrics.
@immutable
class NativeShellState {
  const NativeShellState({
    this.active = false,
    this.verticalBarEdge = VerticalBarEdge.none,
    this.contentInsets = EdgeInsets.zero,
    this.divisionRegions = const [],
  });

  static const inactive = NativeShellState();

  /// True when a native UIKit `UITabBarController` / `UINavigationBar` owns top-level navigation.
  final bool active;
  final VerticalBarEdge verticalBarEdge;
  final EdgeInsets contentInsets;

  /// Active fold/hinge division rectangles in the Flutter view's logical coordinate space.
  final List<Rect> divisionRegions;

  bool get hasVerticalBar => active && verticalBarEdge != VerticalBarEdge.none;

  Rect? get verticalDivision {
    for (final r in divisionRegions) {
      if (r.height > r.width && r.width >= 0) return r;
    }
    return null;
  }

  Rect? get horizontalDivision {
    for (final r in divisionRegions) {
      if (r.width >= r.height && r.height >= 0) return r;
    }
    return null;
  }

  factory NativeShellState.fromMap(Map<Object?, Object?> map) {
    final active = map['active'] == true;
    final edge = switch (map['verticalBarEdge']) {
      'leading' => VerticalBarEdge.leading,
      'trailing' => VerticalBarEdge.trailing,
      _ => VerticalBarEdge.none,
    };
    EdgeInsets insets = EdgeInsets.zero;
    if (map['insets'] case final Map<Object?, Object?> m) {
      insets = EdgeInsets.fromLTRB(
        _num(m['left']),
        _num(m['top']),
        _num(m['right']),
        _num(m['bottom']),
      );
    }
    final divisions = <Rect>[];
    if (map['divisionRegions'] case final List<Object?> list) {
      for (final item in list) {
        if (item is Map<Object?, Object?>) {
          final x = _num(item['x']);
          final y = _num(item['y']);
          final w = _num(item['width']);
          final h = _num(item['height']);
          if (w > 0 && h > 0) divisions.add(Rect.fromLTWH(x, y, w, h));
        }
      }
    }
    return NativeShellState(
      active: active,
      verticalBarEdge: edge,
      contentInsets: insets,
      divisionRegions: divisions,
    );
  }

  static double _num(Object? v) => v is num ? v.toDouble() : 0.0;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NativeShellState &&
          active == other.active &&
          verticalBarEdge == other.verticalBarEdge &&
          contentInsets == other.contentInsets &&
          listEquals(divisionRegions, other.divisionRegions);

  @override
  int get hashCode => Object.hash(active, verticalBarEdge, contentInsets, Object.hashAll(divisionRegions));
}

/// Exposes [NativeShellState] to descendants (also makes fold/bar layouts directly testable).
class NativeShellScope extends InheritedWidget {
  const NativeShellScope({super.key, required this.state, required super.child});

  final NativeShellState state;

  static NativeShellState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<NativeShellScope>()?.state ?? NativeShellState.inactive;

  @override
  bool updateShouldNotify(NativeShellScope oldWidget) => oldWidget.state != state;
}

/// MethodChannel bridge to `GoldpinsShellHostController` on iOS 26+.
/// Safe no-op on macOS, Windows, Android, Linux, and headless widget tests.
class NativeShellController extends ChangeNotifier {
  NativeShellController() {
    if (_supported) {
      _channel.setMethodCallHandler(_handleNativeCall);
    }
  }

  static const _channel = MethodChannel('com.luckico.goldpins/native_shell');
  static bool get _supported => !kIsWeb && Platform.isIOS;

  NativeShellState _state = NativeShellState.inactive;
  NativeShellState get state => _state;

  void Function(String destination)? onSelectDestination;
  void Function(int workspaceTab)? onSelectWorkspaceTab;
  void Function(String action)? onAction;

  String _lastSentKey = '';
  bool _disposed = false;

  Future<void> refresh() async {
    if (!_supported) return;
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>('getMetrics');
      if (raw != null && !_disposed) {
        _apply(NativeShellState.fromMap(raw));
      }
    } on MissingPluginException {
      // Older iOS (< 26) or test harness without the native shell host.
    } on PlatformException {
      // Keep previous state.
    }
  }

  Future<void> syncState(Map<String, Object?> payload) async {
    if (!_supported || !_state.active) return;
    final key = payload.toString();
    if (key == _lastSentKey) return;
    _lastSentKey = key;
    try {
      await _channel.invokeMethod<void>('setState', payload);
    } on MissingPluginException {
      // Ignore on unsupported hosts.
    } on PlatformException {
      // Ignore transient errors.
    }
  }

  Future<Object?> _handleNativeCall(MethodCall call) async {
    switch (call.method) {
      case 'onMetricsChanged':
        if (call.arguments case final Map<Object?, Object?> map) {
          _apply(NativeShellState.fromMap(map));
        }
      case 'onSelectDestination':
        if (call.arguments case final String dest) {
          onSelectDestination?.call(dest);
        }
      case 'onSelectWorkspaceTab':
        if (call.arguments case final int tab) {
          onSelectWorkspaceTab?.call(tab);
        }
      case 'onAction':
        if (call.arguments case final String action) {
          onAction?.call(action);
        }
    }
    return null;
  }

  void _apply(NativeShellState next) {
    if (_disposed || next == _state) return;
    _state = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    if (_supported) {
      _channel.setMethodCallHandler(null);
    }
    super.dispose();
  }
}
