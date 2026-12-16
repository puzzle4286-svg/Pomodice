// Presets and their phases. Everything here is plain data with JSON
// round-tripping; rolling and maths live in dice.dart.

import 'dart:math';

/// One group of identical dice: [count] dice, each rolling a whole number
/// from [min] to [max] inclusive (equally likely). `1 × 1–20` is a d20.
class DiceTerm {
  const DiceTerm({this.count = 1, this.min = 1, this.max = 6});

  final int count;
  final int min;
  final int max;

  /// Lowest and highest values of the whole group.
  int get low => count * min;
  int get high => count * max;

  /// Standard dice (1–N) read as "2d20", anything else as "2×(5–20)".
  String get notation {
    if (min == 1) return '${count}d$max';
    final range = min == max ? '$min' : '$min–$max';
    return count == 1 ? range : '$count×($range)';
  }

  DiceTerm copyWith({int? count, int? min, int? max}) => DiceTerm(
    count: count ?? this.count,
    min: min ?? this.min,
    max: max ?? this.max,
  );

  Map<String, dynamic> toJson() => {'count': count, 'min': min, 'max': max};

  factory DiceTerm.fromJson(Map<String, dynamic> j) => DiceTerm(
    count: (j['count'] as num?)?.toInt() ?? 1,
    min: (j['min'] as num?)?.toInt() ?? 1,
    max: (j['max'] as num?)?.toInt() ?? 6,
  );

  @override
  bool operator ==(Object other) =>
      other is DiceTerm &&
      other.count == count &&
      other.min == min &&
      other.max == max;

  @override
  int get hashCode => Object.hash(count, min, max);
}

/// A sum of dice groups plus a flat [bonus], e.g. `2d20 + 1d5 + 3`.
class DiceExpr {
  const DiceExpr({
    this.terms = const [DiceTerm(count: 1, min: 1, max: 20)],
    this.bonus = 0,
  });

  final List<DiceTerm> terms;
  final int bonus;

  int get low => terms.fold(bonus, (s, t) => s + t.low);
  int get high => terms.fold(bonus, (s, t) => s + t.high);
  double get mean => terms.fold<double>(
    bonus.toDouble(),
    (s, t) => s + t.count * (t.min + t.max) / 2,
  );

  /// Whether every term is usable (min ≤ max, sensible sizes).
  bool get isValid =>
      terms.isNotEmpty &&
      terms.every(
        (t) => t.count >= 1 && t.count <= 99 && t.min >= 0 && t.min <= t.max,
      );

  String get notation {
    final parts = [for (final t in terms) t.notation];
    var s = parts.join(' + ');
    if (bonus > 0) s += ' + $bonus';
    if (bonus < 0) s += ' − ${-bonus}';
    return s;
  }

  /// Rolls every die and adds them up.
  int roll(Random rng) {
    var total = bonus;
    for (final t in terms) {
      for (var i = 0; i < t.count; i++) {
        total += t.min + rng.nextInt(t.max - t.min + 1);
      }
    }
    return total;
  }

  DiceExpr copyWith({List<DiceTerm>? terms, int? bonus}) =>
      DiceExpr(terms: terms ?? this.terms, bonus: bonus ?? this.bonus);

  Map<String, dynamic> toJson() => {
    'terms': [for (final t in terms) t.toJson()],
    'bonus': bonus,
  };

  factory DiceExpr.fromJson(Map<String, dynamic> j) => DiceExpr(
    terms: [
      for (final t in (j['terms'] as List? ?? const []))
        DiceTerm.fromJson(Map<String, dynamic>.from(t as Map)),
    ],
    bonus: (j['bonus'] as num?)?.toInt() ?? 0,
  );
}

/// Unit a random phase's rolled number is counted in.
enum TimeUnit {
  hours('Hours', 'h', 3600),
  minutes('Minutes', 'm', 60),
  seconds('Seconds', 's', 1);

  const TimeUnit(this.label, this.short, this.secs);
  final String label;
  final String short;

  /// Seconds in one of this unit.
  final int secs;

  static TimeUnit byName(String? n) =>
      values.firstWhere((u) => u.name == n, orElse: () => TimeUnit.minutes);
}

enum PhaseKind { fixed, random, multiply }

/// Sounds played when a phase ends (`assets/sounds/<name>.wav`). Stored by
/// name, so new ones can be appended.
enum AlertSound {
  chime('Chime'),
  bell('Bell'),
  beep('Beep'),
  gong('Gong'),
  knock('Knock'),

  /// Silent; only offered per phase, never as the global default.
  none('None');

  const AlertSound(this.label);
  final String label;

  /// The real sounds, without [none].
  static List<AlertSound> get sounds => values.where((s) => s != none).toList();

  String get asset => 'sounds/$name.wav';

  static AlertSound? byName(String? n) {
    for (final s in values) {
      if (s.name == n) return s;
    }
    return null;
  }
}

/// Vibration patterns for a phase change: off/on milliseconds, starting
/// with a pause. Stored by name, so new ones can be appended.
enum AlertVibration {
  single('Single', [0, 400]),
  double('Double', [0, 300, 150, 300]),
  triple('Triple', [0, 200, 120, 200, 120, 200]),
  long('Long', [0, 1000]),
  heartbeat('Heartbeat', [0, 120, 100, 260]),

  /// No vibration; only offered per phase, never as the global default.
  none('None', []);

  const AlertVibration(this.label, this.pattern);
  final String label;
  final List<int> pattern;

  /// The real patterns, without [none].
  static List<AlertVibration> get patterns =>
      values.where((v) => v != none).toList();

  static AlertVibration? byName(String? n) {
    for (final v in values) {
      if (v.name == n) return v;
    }
    return null;
  }
}

/// An app closed (phone) or minimized (computer) while a phase runs.
/// Ids belong to one kind of device ([platform]): a package name on
/// Android, a desktop file id (without ".desktop") on Linux. The other
/// devices' apps are kept, so backups carry them, but only this device's
/// are shown and blocked.
class BlockedApp {
  const BlockedApp({
    required this.platform,
    required this.id,
    required this.name,
  });

  /// "android" or "linux".
  final String platform;
  final String id;

  /// What the app is called, so it can be listed on other devices too.
  final String name;

  Map<String, dynamic> toJson() => {
    'platform': platform,
    'id': id,
    'name': name,
  };

  static BlockedApp? fromJson(Object? j) {
    if (j is! Map) return null;
    final platform = j['platform'];
    final id = j['id'];
    if (platform is! String || id is! String || id.isEmpty) return null;
    final name = j['name'];
    return BlockedApp(
      platform: platform,
      id: id,
      name: name is String && name.isNotEmpty ? name : id,
    );
  }

  static List<BlockedApp> listFromJson(Object? v) => [
    if (v is List)
      for (final e in v) ?BlockedApp.fromJson(e),
  ];

  @override
  bool operator ==(Object other) =>
      other is BlockedApp && other.platform == platform && other.id == id;

  @override
  int get hashCode => Object.hash(platform, id);
}

/// One item in a timer's (or a group's) list: a [Phase] or a
/// [PhaseGroup].
sealed class TimerStep {
  const TimerStep();

  String get label;

  Map<String, dynamic> toJson();

  static TimerStep fromJson(Map<String, dynamic> j) =>
      j['kind'] == 'group' ? PhaseGroup.fromJson(j) : Phase.fromJson(j);

  /// How many phases this holds (once each, ignoring repeats).
  int get phaseCount => switch (this) {
    PhaseGroup(:final steps) => steps.fold(0, (n, s) => n + s.phaseCount),
    Phase() => 1,
  };
}

/// Every phase in [steps], depth first, each once.
List<Phase> flattenPhases(List<TimerStep> steps) => [
  for (final s in steps)
    ...switch (s) {
      PhaseGroup(:final steps) => flattenPhases(steps),
      final Phase p => [p],
    },
];

/// [steps] with every phase passed through [f] along with its index in
/// [flattenPhases] order.
List<TimerStep> mapPhases(
  List<TimerStep> steps,
  Phase Function(int index, Phase p) f,
) {
  var i = 0;
  List<TimerStep> walk(List<TimerStep> list) => [
    for (final s in list)
      switch (s) {
        final PhaseGroup g => g.copyWith(steps: walk(g.steps)),
        final Phase p => f(i++, p),
      },
  ];
  return walk(steps);
}

/// Whether [steps] hold a group, at any depth, that repeats endlessly.
bool hasEndlessGroup(List<TimerStep> steps) => steps.any(
  (s) => s is PhaseGroup && (s.repeat == 0 || hasEndlessGroup(s.steps)),
);

/// Steps that run together [repeat] times before the timer moves on; 0
/// repeats them endlessly, so nothing after the group runs. Groups can hold
/// groups.
class PhaseGroup extends TimerStep {
  const PhaseGroup({
    this.label = '',
    this.repeat = 2,
    this.steps = const [],
    this.blockedApps = const [],
  });

  @override
  final String label;
  final int repeat;
  final List<TimerStep> steps;

  /// Apps blocked during every phase inside, at any depth.
  final List<BlockedApp> blockedApps;

  PhaseGroup copyWith({
    String? label,
    int? repeat,
    List<TimerStep>? steps,
    List<BlockedApp>? blockedApps,
  }) => PhaseGroup(
    label: label ?? this.label,
    repeat: repeat ?? this.repeat,
    steps: steps ?? this.steps,
    blockedApps: blockedApps ?? this.blockedApps,
  );

  @override
  Map<String, dynamic> toJson() => {
    'kind': 'group',
    'label': label,
    'repeat': repeat,
    if (blockedApps.isNotEmpty)
      'blockedApps': [for (final a in blockedApps) a.toJson()],
    'steps': [for (final s in steps) s.toJson()],
  };

  factory PhaseGroup.fromJson(Map<String, dynamic> j) => PhaseGroup(
    label: j['label'] as String? ?? '',
    repeat: max(0, (j['repeat'] as num?)?.toInt() ?? 1),
    blockedApps: BlockedApp.listFromJson(j['blockedApps']),
    steps: [
      for (final s in (j['steps'] as List? ?? const []))
        TimerStep.fromJson(Map<String, dynamic>.from(s as Map)),
    ],
  );
}

/// One timed step of a preset. [label] is optional ("Focus", "Break").
sealed class Phase extends TimerStep {
  const Phase({
    this.label = '',
    this.sound,
    this.vibration,
    this.startMacros = const [],
    this.endMacros = const [],
    this.blockedApps = const [],
  });

  @override
  final String label;

  /// Apps blocked while this phase runs. Groups it is in add theirs.
  final List<BlockedApp> blockedApps;

  /// Id of the sound when this phase ends: a built-in [AlertSound] name or
  /// a custom sound's id. Null, or an id that no longer exists, uses the
  /// global sound from Settings.
  final String? sound;

  /// Id of the vibration when this phase changes: a built-in
  /// [AlertVibration] name or a recorded one's id. Null, or an id that no
  /// longer exists, uses the global one.
  final String? vibration;

  /// Ids of the macros fired when this phase starts, and when it ends (is
  /// skipped, or the timer stops); see models/macro.dart. Deleted ids
  /// fire nothing.
  final List<String> startMacros;
  final List<String> endMacros;
  PhaseKind get kind;

  /// The same phase with other macro lists.
  Phase withMacros({
    required List<String> startMacros,
    required List<String> endMacros,
  }) => _copy(startMacros: startMacros, endMacros: endMacros);

  /// The same phase with other blocked apps.
  Phase withBlockedApps(List<BlockedApp> blockedApps) =>
      _copy(blockedApps: blockedApps);

  Phase _copy({
    List<String>? startMacros,
    List<String>? endMacros,
    List<BlockedApp>? blockedApps,
  }) {
    final start = startMacros ?? this.startMacros;
    final end = endMacros ?? this.endMacros;
    final blocked = blockedApps ?? this.blockedApps;
    return switch (this) {
      final FixedPhase p => FixedPhase(
        label: p.label,
        sound: p.sound,
        vibration: p.vibration,
        startMacros: start,
        endMacros: end,
        blockedApps: blocked,
        seconds: p.seconds,
      ),
      final RandomPhase p => RandomPhase(
        label: p.label,
        sound: p.sound,
        vibration: p.vibration,
        startMacros: start,
        endMacros: end,
        blockedApps: blocked,
        dice: p.dice,
        unit: p.unit,
      ),
      final MultiplyPhase p => MultiplyPhase(
        label: p.label,
        sound: p.sound,
        vibration: p.vibration,
        startMacros: start,
        endMacros: end,
        blockedApps: blocked,
        random: p.random,
        factor: p.factor,
        dice: p.dice,
      ),
    };
  }

  /// Fields every phase type saves.
  Map<String, dynamic> get _common => {
    'label': label,
    'sound': ?sound,
    'vibration': ?vibration,
    if (startMacros.isNotEmpty) 'startMacros': startMacros,
    if (endMacros.isNotEmpty) 'endMacros': endMacros,
    if (blockedApps.isNotEmpty)
      'blockedApps': [for (final a in blockedApps) a.toJson()],
  };

  static List<String> _ids(Object? v) => [
    if (v is List)
      for (final id in v)
        if (id is String) id,
  ];

  static Phase fromJson(Map<String, dynamic> j) {
    final label = j['label'] as String? ?? '';
    final sound = j['sound'] as String?;
    final vibration = j['vibration'] as String?;
    // Before start and end lists, a phase had one macro (fired at start).
    final startMacros = [
      ..._ids(j['startMacros']),
      if (j['macro'] case final String old) old,
    ];
    final endMacros = _ids(j['endMacros']);
    final blockedApps = BlockedApp.listFromJson(j['blockedApps']);
    return switch (j['kind']) {
      'random' => RandomPhase(
        label: label,
        sound: sound,
        vibration: vibration,
        startMacros: startMacros,
        endMacros: endMacros,
        blockedApps: blockedApps,
        dice: DiceExpr.fromJson(Map<String, dynamic>.from(j['dice'] as Map)),
        unit: TimeUnit.byName(j['unit'] as String?),
      ),
      'multiply' => MultiplyPhase(
        label: label,
        sound: sound,
        vibration: vibration,
        startMacros: startMacros,
        endMacros: endMacros,
        blockedApps: blockedApps,
        random: j['random'] as bool? ?? false,
        factor: (j['factor'] as num?)?.toDouble() ?? 2,
        dice: j['dice'] == null
            ? const DiceExpr(terms: [DiceTerm(count: 1, min: 1, max: 12)])
            : DiceExpr.fromJson(Map<String, dynamic>.from(j['dice'] as Map)),
      ),
      _ => FixedPhase(
        label: label,
        sound: sound,
        vibration: vibration,
        startMacros: startMacros,
        endMacros: endMacros,
        blockedApps: blockedApps,
        seconds: (j['seconds'] as num?)?.toInt() ?? 300,
      ),
    };
  }
}

/// A plain delay, e.g. 5 minutes.
class FixedPhase extends Phase {
  const FixedPhase({
    super.label,
    super.sound,
    super.vibration,
    super.startMacros,
    super.endMacros,
    super.blockedApps,
    this.seconds = 300,
  });

  final int seconds;

  @override
  PhaseKind get kind => PhaseKind.fixed;

  @override
  Map<String, dynamic> toJson() => {
    'kind': 'fixed',
    ..._common,
    'seconds': seconds,
  };
}

/// A delay rolled fresh every time the phase starts: [dice] × [unit].
class RandomPhase extends Phase {
  const RandomPhase({
    super.label,
    super.sound,
    super.vibration,
    super.startMacros,
    super.endMacros,
    super.blockedApps,
    this.dice = const DiceExpr(),
    this.unit = TimeUnit.minutes,
  });

  final DiceExpr dice;
  final TimeUnit unit;

  @override
  PhaseKind get kind => PhaseKind.random;

  @override
  Map<String, dynamic> toJson() => {
    'kind': 'random',
    ..._common,
    'dice': dice.toJson(),
    'unit': unit.name,
  };
}

/// The previous phase's length multiplied by a set [factor], or, when
/// [random], by a number rolled from [dice].
class MultiplyPhase extends Phase {
  const MultiplyPhase({
    super.label,
    super.sound,
    super.vibration,
    super.startMacros,
    super.endMacros,
    super.blockedApps,
    this.random = false,
    this.factor = 2,
    this.dice = const DiceExpr(terms: [DiceTerm(count: 1, min: 1, max: 12)]),
  });

  final bool random;
  final double factor;
  final DiceExpr dice;

  @override
  PhaseKind get kind => PhaseKind.multiply;

  @override
  Map<String, dynamic> toJson() => {
    'kind': 'multiply',
    ..._common,
    'random': random,
    'factor': factor,
    'dice': dice.toJson(),
  };
}

class Preset {
  const Preset({
    required this.id,
    required this.name,
    this.color = 0xFF00897B,
    this.repeat = 0,
    this.steps = const [],
  });

  final String id;
  final String name;

  /// Content colour (ARGB), from the house palette.
  final int color;

  /// How many rounds the timer runs; 0 is endless.
  final int repeat;

  /// Its phases and groups, in order.
  final List<TimerStep> steps;

  /// Whether it starts again after the last round, endlessly.
  bool get loop => repeat == 0;

  /// Whether it, or any group in it, repeats endlessly.
  bool get endless => repeat == 0 || hasEndlessGroup(steps);

  /// Every phase, depth first, each once. A run's phase index points
  /// into this.
  List<Phase> get phases => flattenPhases(steps);

  Preset copyWith({
    String? id,
    String? name,
    int? color,
    int? repeat,
    List<TimerStep>? steps,
  }) => Preset(
    id: id ?? this.id,
    name: name ?? this.name,
    color: color ?? this.color,
    repeat: repeat ?? this.repeat,
    steps: steps ?? this.steps,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'color': color,
    'repeat': repeat,
    // For older versions, which only know looping or not.
    'loop': repeat != 1,
    'phases': [for (final s in steps) s.toJson()],
  };

  factory Preset.fromJson(Map<String, dynamic> j) => Preset(
    id: j['id'] as String,
    name: j['name'] as String? ?? 'Timer',
    color: (j['color'] as num?)?.toInt() ?? 0xFF00897B,
    repeat: switch (j['repeat']) {
      final num n => max(0, n.toInt()),
      _ => (j['loop'] as bool? ?? true) ? 0 : 1,
    },
    steps: [
      for (final p in (j['phases'] as List? ?? const []))
        TimerStep.fromJson(Map<String, dynamic>.from(p as Map)),
    ],
  );

  static String newId() =>
      '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 32)}';
}
