// Curbox (focus, blockers and its other switches, neth.iecal.curbox) through its public
// API; the Android side is CurboxFocus.kt. Android only.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/macro.dart';

const _channel = MethodChannel('pomodice/curbox');

bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// Whether Curbox is installed and has allowed Pomodice.
class CurboxStatus {
  const CurboxStatus({
    this.installed = false,
    this.granted = false,
    this.version = 0,
  });

  final bool installed;
  final bool granted;

  /// Curbox's API version (4+ is needed for exact end times).
  final int version;
}

class CurboxGroup {
  const CurboxGroup(this.id, this.name);
  final String id;
  final String name;
}

Future<CurboxStatus> curboxStatus() async {
  if (!_android) return const CurboxStatus();
  try {
    final m = await _channel.invokeMapMethod<String, Object?>('status');
    return CurboxStatus(
      installed: m?['installed'] == true,
      granted: m?['granted'] == true,
      version: (m?['version'] as num?)?.toInt() ?? 0,
    );
  } catch (e) {
    debugPrint('Curbox status failed: $e');
    return const CurboxStatus();
  }
}

/// Opens Curbox's approval screen; true when Pomodice is now allowed.
Future<bool> requestCurboxAccess() async {
  if (!_android) return false;
  try {
    return await _channel.invokeMethod<bool>('requestAccess') ?? false;
  } catch (e) {
    debugPrint('Curbox access request failed: $e');
    return false;
  }
}

/// Curbox's groups of one kind ([kind] is its list: FOCUS_GROUPS,
/// APP_BLOCKER_GROUPS…); null when Curbox can't be reached or denies.
Future<List<CurboxGroup>?> curboxGroups({String kind = 'FOCUS_GROUPS'}) async {
  if (!_android) return null;
  try {
    final raw = await _channel.invokeMethod<String>('groups', {'kind': kind});
    if (raw == null) return null;
    return [
      for (final g in jsonDecode(raw) as List)
        if (g is Map && g['id'] is String)
          CurboxGroup(g['id'] as String, g['name'] as String? ?? ''),
    ];
  } catch (e) {
    debugPrint('Curbox groups failed: $e');
    return null;
  }
}

/// Starts focus with [group] until [endsAt]. Returns Curbox's answer:
/// OK, DENIED, FAILED, UNAVAILABLE (not reachable)…
Future<String> startCurboxFocus(String group, DateTime endsAt) async {
  if (!_android) return 'UNAVAILABLE';
  try {
    return await _channel.invokeMethod<String>('start', {
          'group': group,
          'endsAt': endsAt.millisecondsSinceEpoch,
        }) ??
        'UNAVAILABLE';
  } catch (e) {
    debugPrint('Curbox start failed: $e');
    return 'UNAVAILABLE';
  }
}

/// Stops focus if a session of [group] runs (SKIPPED when none does).
Future<String> stopCurboxFocus(String group) async {
  if (!_android) return 'UNAVAILABLE';
  try {
    return await _channel.invokeMethod<String>('stop', {'group': group}) ??
        'UNAVAILABLE';
  } catch (e) {
    debugPrint('Curbox stop failed: $e');
    return 'UNAVAILABLE';
  }
}

/// Sets a Curbox switch ([action] on or off, for [target] when it is a
/// group). Returns Curbox's answer and the switch's state before, when
/// Curbox told it (null for Do Not Disturb, or when unknown).
Future<({String answer, bool? was})> setCurboxSwitch(
  CurboxAction action, {
  String target = '',
  required bool enable,
}) async {
  if (!_android) return (answer: 'UNAVAILABLE', was: null);
  try {
    final m = await _channel.invokeMapMethod<String, Object?>('setSwitch', {
      'command': action.command,
      'target': target,
      'enable': enable,
      'listKind': action.listKind,
      'statusKey': action.statusKey,
    });
    return (
      answer: m?['answer'] as String? ?? 'UNAVAILABLE',
      was: m?['was'] as bool?,
    );
  } catch (e) {
    debugPrint('Curbox switch failed: $e');
    return (answer: 'UNAVAILABLE', was: null);
  }
}
