import 'package:cashew_selfhosted/struct/defaultPreferences.dart';
import 'package:cashew_selfhosted/struct/perUserViewSettings.dart';
import 'package:cashew_selfhosted/widgets/periodCyclePicker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('home sections start on the last 30 days, except overdue and upcoming',
      () async {
    final defaults = await getDefaultPreferences();
    const prefix = 'selectedPeriodCycleType';
    // Derived from the synced keys, so a new section cannot be forgotten.
    final sections = syncedViewSettingKeys
        .where((key) => key.startsWith(prefix))
        .map((key) => key.substring(prefix.length))
        .toList();
    expect(sections, isNotEmpty);
    for (final section in sections) {
      // Upcoming transactions are in the future, so past days would hide them.
      final expected = section == 'OverdueUpcoming'
          ? CycleType.allTime
          : CycleType.pastDays;
      expect(defaults['$prefix$section'], expected.index, reason: section);
      expect(defaults['customPeriodPastDays$section'], 30, reason: section);
    }
  });

  test('envelopes and the pie chart replace budgets and the spending graph',
      () async {
    final defaults = await getDefaultPreferences();
    for (final layout in ['', 'FullScreen']) {
      expect(defaults['showEnvelopes$layout'], true);
      expect(defaults['showPinnedBudgets$layout'], false);
      expect(defaults['showPieChart$layout'], true);
      expect(defaults['showSpendingGraph$layout'], false);
    }
  });
}
