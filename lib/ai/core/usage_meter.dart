import '../providers/model_provider.dart';

/// In-memory daily token and estimated CNY cost tracker for AI requests.
class UsageMeter {
  UsageMeter({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  String? _activeDay;
  ModelUsage _dailyUsage = const ModelUsage(
    promptTokens: 0,
    completionTokens: 0,
    totalTokens: 0,
  );
  double _dailyEstimatedCny = 0;

  void _rolloverIfNeeded() {
    final now = _clock();
    final key =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    if (_activeDay != key) {
      _activeDay = key;
      _dailyUsage = const ModelUsage(
        promptTokens: 0,
        completionTokens: 0,
        totalTokens: 0,
      );
      _dailyEstimatedCny = 0;
    }
  }

  ModelUsage get todayUsage {
    _rolloverIfNeeded();
    return _dailyUsage;
  }

  double get todayEstimatedCny {
    _rolloverIfNeeded();
    return _dailyEstimatedCny;
  }

  void record(ModelUsage usage, {String model = ''}) {
    _rolloverIfNeeded();
    _dailyUsage = _dailyUsage + usage;
    final cny = usage.estimateDeepSeekCny(model);
    if (cny != null) {
      _dailyEstimatedCny += cny;
    }
  }

  /// Returns true when a positive [dailyBudget] has been reached or exceeded.
  bool isBudgetExceeded(int dailyBudget) {
    if (dailyBudget <= 0) return false;
    return todayUsage.totalTokens >= dailyBudget;
  }

  /// Remaining tokens for today, or null when [dailyBudget] is 0 (unlimited).
  int? remainingBudget(int dailyBudget) {
    if (dailyBudget <= 0) return null;
    final remaining = dailyBudget - todayUsage.totalTokens;
    return remaining < 0 ? 0 : remaining;
  }
}
