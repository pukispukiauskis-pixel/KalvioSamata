import 'dart:math' as math;

/// Workshop overhead calculation mode for "Planas vs. Faktas".
enum OverheadMode {
  percentOfMetal,
  perProductionHour;

  String get label => switch (this) {
        OverheadMode.percentOfMetal => '% nuo gryno metalo',
        OverheadMode.perProductionHour => '€/val. gamybos',
      };

  String get shortLabel => switch (this) {
        OverheadMode.percentOfMetal => '%',
        OverheadMode.perProductionHour => '€/val.',
      };

  OverheadMode get toggled => this == OverheadMode.percentOfMetal
      ? OverheadMode.perProductionHour
      : OverheadMode.percentOfMetal;

  static OverheadMode fromName(String? raw) {
    for (final v in values) {
      if (v.name == raw) {
        return v;
      }
    }
    return OverheadMode.percentOfMetal;
  }
}

enum ProjectStatus {
  notStarted,
  inProgress,
  completed;

  String get label => switch (this) {
        ProjectStatus.notStarted => 'Nepradėtas',
        ProjectStatus.inProgress => '● Vykdomas',
        ProjectStatus.completed => '✓ Užbaigtas',
      };

  static ProjectStatus fromName(String? raw) {
    for (final v in values) {
      if (v.name == raw) {
        return v;
      }
    }
    return ProjectStatus.notStarted;
  }
}

enum TimeBucket {
  production,
  installation;

  String get label => switch (this) {
        TimeBucket.production => 'Gamyba (dirbtuvėse)',
        TimeBucket.installation => 'Montavimas ir kelionė',
      };

  static TimeBucket fromName(String? raw) {
    for (final v in values) {
      if (v.name == raw) {
        return v;
      }
    }
    return TimeBucket.production;
  }
}

/// Earnings performance tier compared to the target hourly rate.
enum EarningsTier {
  good,
  warning,
  bad,
  unknown;

  static EarningsTier fromRatio(double? ratio) {
    if (ratio == null) {
      return EarningsTier.unknown;
    }
    if (ratio >= 1.0 - 1e-9) {
      return EarningsTier.good;
    }
    if (ratio >= 0.75) {
      return EarningsTier.warning;
    }
    return EarningsTier.bad;
  }
}

/// Internal-only "Planas vs. Faktas" time & earnings record for one estimate.
/// Stored separately from [Estimate] so it can NEVER leak into client PDF proposals.
class ProjectTracking {
  const ProjectTracking({
    required this.estimateId,
    this.status = ProjectStatus.notStarted,
    this.productionSeconds = 0,
    this.installationSeconds = 0,
    this.timerStartedAt,
    this.activeBucket = TimeBucket.production,
    this.clientPriceEur = 0.0,
    this.materialsCostEur = 0.0,
    this.pureMetalCostEur = 0.0,
    this.overheadMode = OverheadMode.percentOfMetal,
    this.overheadPercent = 7.0,
    this.overheadPerHourEur = 2.50,
    this.fuelExtraCostEur = 0.0,
    this.targetHourlyRateEur = 25.0,
    this.plannedLaborCostEur = 0.0,
    this.completedAt,
    this.updatedAt,
  });

  final String estimateId;
  final ProjectStatus status;

  /// Committed (not counting running timer) seconds per bucket.
  final int productionSeconds;
  final int installationSeconds;

  /// Exact timestamp when the running timer was started (null = paused).
  /// Persisted so time keeps counting while the phone is locked / app closed.
  final DateTime? timerStartedAt;

  /// Bucket that receives the running timer and `+1/+4/+8` quick buttons.
  final TimeBucket activeBucket;

  final double clientPriceEur;
  final double materialsCostEur;
  final double pureMetalCostEur;
  final OverheadMode overheadMode;
  final double overheadPercent;
  final double overheadPerHourEur;
  final double fuelExtraCostEur;
  final double targetHourlyRateEur;
  final double plannedLaborCostEur;
  final DateTime? completedAt;
  final DateTime? updatedAt;

  bool get isTimerRunning => timerStartedAt != null;

  int runningSeconds(DateTime now) {
    final start = timerStartedAt;
    if (start == null) {
      return 0;
    }
    return math.max(0, now.difference(start).inSeconds);
  }

  int liveProductionSeconds(DateTime now) =>
      productionSeconds +
      (activeBucket == TimeBucket.production ? runningSeconds(now) : 0);

  int liveInstallationSeconds(DateTime now) =>
      installationSeconds +
      (activeBucket == TimeBucket.installation ? runningSeconds(now) : 0);

  int liveSecondsFor(TimeBucket bucket, DateTime now) =>
      bucket == TimeBucket.production
          ? liveProductionSeconds(now)
          : liveInstallationSeconds(now);

  double productionHours(DateTime now) => liveProductionSeconds(now) / 3600.0;
  double installationHours(DateTime now) =>
      liveInstallationSeconds(now) / 3600.0;
  double totalHours(DateTime now) =>
      productionHours(now) + installationHours(now);

  /// Planned time budget (h) = planned labor cost ÷ target hourly rate.
  double get plannedHours =>
      targetHourlyRateEur > 0 ? plannedLaborCostEur / targetHourlyRateEur : 0.0;

  double overheadCostEur(DateTime now) {
    switch (overheadMode) {
      case OverheadMode.percentOfMetal:
        return pureMetalCostEur * (overheadPercent.clamp(0.0, 100.0) / 100.0);
      case OverheadMode.perProductionHour:
        return productionHours(now) * math.max(0.0, overheadPerHourEur);
    }
  }

  double totalExpensesEur(DateTime now) =>
      materialsCostEur + overheadCostEur(now) + fuelExtraCostEur;

  double netProfitEur(DateTime now) => clientPriceEur - totalExpensesEur(now);

  /// Real hourly earnings (€/h). Null when no time has been logged yet.
  double? realHourlyRateEur(DateTime now) {
    final hours = totalHours(now);
    if (hours <= 1e-6) {
      return null;
    }
    return netProfitEur(now) / hours;
  }

  double? targetRatio(DateTime now) {
    final rate = realHourlyRateEur(now);
    if (rate == null || targetHourlyRateEur <= 0) {
      return null;
    }
    return rate / targetHourlyRateEur;
  }

  EarningsTier tier(DateTime now) => EarningsTier.fromRatio(targetRatio(now));

  /// Positive when actual hours exceeded the planned time budget.
  double overrunHours(DateTime now) => totalHours(now) - plannedHours;

  /// Extra € to add to the labor price next time to hit the target hourly rate.
  double suggestedLaborIncreaseEur(DateTime now) {
    final hours = totalHours(now);
    if (hours <= 1e-6) {
      return 0.0;
    }
    final needed = (targetHourlyRateEur * hours) - netProfitEur(now);
    return needed > 0 ? needed : 0.0;
  }

  /// Commits the running timer into the active bucket and stops it.
  ProjectTracking pauseTimer(DateTime now) {
    if (!isTimerRunning) {
      return this;
    }
    final run = runningSeconds(now);
    return ProjectTracking(
      estimateId: estimateId,
      status: status == ProjectStatus.notStarted
          ? ProjectStatus.inProgress
          : status,
      productionSeconds: productionSeconds +
          (activeBucket == TimeBucket.production ? run : 0),
      installationSeconds: installationSeconds +
          (activeBucket == TimeBucket.installation ? run : 0),
      timerStartedAt: null,
      activeBucket: activeBucket,
      clientPriceEur: clientPriceEur,
      materialsCostEur: materialsCostEur,
      pureMetalCostEur: pureMetalCostEur,
      overheadMode: overheadMode,
      overheadPercent: overheadPercent,
      overheadPerHourEur: overheadPerHourEur,
      fuelExtraCostEur: fuelExtraCostEur,
      targetHourlyRateEur: targetHourlyRateEur,
      plannedLaborCostEur: plannedLaborCostEur,
      completedAt: completedAt,
      updatedAt: now,
    );
  }

  ProjectTracking startTimer(DateTime now) {
    if (isTimerRunning) {
      return this;
    }
    return copyWith(
      timerStartedAt: now,
      status: ProjectStatus.inProgress,
      updatedAt: now,
    );
  }

  /// Switches the bucket receiving the timer & quick buttons (keeps timer running).
  ProjectTracking selectBucket(TimeBucket bucket, DateTime now) {
    if (bucket == activeBucket) {
      return this;
    }
    if (isTimerRunning) {
      return pauseTimer(now).copyWith(
        activeBucket: bucket,
        timerStartedAt: now,
        updatedAt: now,
      );
    }
    return copyWith(activeBucket: bucket, updatedAt: now);
  }

  /// Adds (or subtracts, if negative) seconds to [bucket], never below 0.
  ProjectTracking addSeconds(TimeBucket bucket, int seconds, DateTime now) {
    final nextStatus = status == ProjectStatus.completed
        ? ProjectStatus.completed
        : ProjectStatus.inProgress;
    if (bucket == TimeBucket.production) {
      return copyWith(
        productionSeconds: math.max(0, productionSeconds + seconds),
        status: nextStatus,
        updatedAt: now,
      );
    }
    return copyWith(
      installationSeconds: math.max(0, installationSeconds + seconds),
      status: nextStatus,
      updatedAt: now,
    );
  }

  ProjectTracking complete(DateTime now) {
    return pauseTimer(now).copyWith(
      status: ProjectStatus.completed,
      completedAt: now,
      updatedAt: now,
    );
  }

  ProjectTracking copyWith({
    ProjectStatus? status,
    int? productionSeconds,
    int? installationSeconds,
    DateTime? timerStartedAt,
    TimeBucket? activeBucket,
    double? clientPriceEur,
    double? materialsCostEur,
    double? pureMetalCostEur,
    OverheadMode? overheadMode,
    double? overheadPercent,
    double? overheadPerHourEur,
    double? fuelExtraCostEur,
    double? targetHourlyRateEur,
    double? plannedLaborCostEur,
    DateTime? completedAt,
    DateTime? updatedAt,
  }) {
    return ProjectTracking(
      estimateId: estimateId,
      status: status ?? this.status,
      productionSeconds: productionSeconds ?? this.productionSeconds,
      installationSeconds: installationSeconds ?? this.installationSeconds,
      timerStartedAt: timerStartedAt ?? this.timerStartedAt,
      activeBucket: activeBucket ?? this.activeBucket,
      clientPriceEur: clientPriceEur ?? this.clientPriceEur,
      materialsCostEur: materialsCostEur ?? this.materialsCostEur,
      pureMetalCostEur: pureMetalCostEur ?? this.pureMetalCostEur,
      overheadMode: overheadMode ?? this.overheadMode,
      overheadPercent: overheadPercent ?? this.overheadPercent,
      overheadPerHourEur: overheadPerHourEur ?? this.overheadPerHourEur,
      fuelExtraCostEur: fuelExtraCostEur ?? this.fuelExtraCostEur,
      targetHourlyRateEur: targetHourlyRateEur ?? this.targetHourlyRateEur,
      plannedLaborCostEur: plannedLaborCostEur ?? this.plannedLaborCostEur,
      completedAt: completedAt ?? this.completedAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'estimateId': estimateId,
        'status': status.name,
        'productionSeconds': productionSeconds,
        'installationSeconds': installationSeconds,
        if (timerStartedAt != null)
          'timerStartedAt': timerStartedAt!.toIso8601String(),
        'activeBucket': activeBucket.name,
        'clientPriceEur': clientPriceEur,
        'materialsCostEur': materialsCostEur,
        'pureMetalCostEur': pureMetalCostEur,
        'overheadMode': overheadMode.name,
        'overheadPercent': overheadPercent,
        'overheadPerHourEur': overheadPerHourEur,
        'fuelExtraCostEur': fuelExtraCostEur,
        'targetHourlyRateEur': targetHourlyRateEur,
        'plannedLaborCostEur': plannedLaborCostEur,
        if (completedAt != null) 'completedAt': completedAt!.toIso8601String(),
        if (updatedAt != null) 'updatedAt': updatedAt!.toIso8601String(),
      };

  factory ProjectTracking.fromJson(Map<String, dynamic> json) {
    double d(String k, double fb) => (json[k] as num?)?.toDouble() ?? fb;
    DateTime? dt(String k) => DateTime.tryParse((json[k] as String?) ?? '');
    return ProjectTracking(
      estimateId: (json['estimateId'] as String?) ?? '',
      status: ProjectStatus.fromName(json['status'] as String?),
      productionSeconds: (json['productionSeconds'] as num?)?.toInt() ?? 0,
      installationSeconds: (json['installationSeconds'] as num?)?.toInt() ?? 0,
      timerStartedAt: dt('timerStartedAt'),
      activeBucket: TimeBucket.fromName(json['activeBucket'] as String?),
      clientPriceEur: d('clientPriceEur', 0.0),
      materialsCostEur: d('materialsCostEur', 0.0),
      pureMetalCostEur: d('pureMetalCostEur', 0.0),
      overheadMode: OverheadMode.fromName(json['overheadMode'] as String?),
      overheadPercent: d('overheadPercent', 7.0),
      overheadPerHourEur: d('overheadPerHourEur', 2.50),
      fuelExtraCostEur: d('fuelExtraCostEur', 0.0),
      targetHourlyRateEur: d('targetHourlyRateEur', 25.0),
      plannedLaborCostEur: d('plannedLaborCostEur', 0.0),
      completedAt: dt('completedAt'),
      updatedAt: dt('updatedAt'),
    );
  }
}

/// Formats seconds as `HH:MM:SS`.
String formatDurationHms(int totalSeconds) {
  final s = math.max(0, totalSeconds);
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = s % 60;
  return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}';
}

/// Formats seconds as compact hours, e.g. `12,5 val.`.
String formatHoursShort(int totalSeconds) {
  final hours = math.max(0, totalSeconds) / 3600.0;
  return '${hours.toStringAsFixed(1).replaceAll('.', ',')} val.';
}
