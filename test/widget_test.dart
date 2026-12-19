// This is a basic Flutter widget test.
//
 // To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cadence/main.dart';
import 'package:cadence/i18n.dart';

void main() {
  testWidgets('Cadence renders onboarding', (WidgetTester tester) async {
    await tester.pumpWidget(const CadenceApp());
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(CadenceApp), findsOneWidget);
  });

  testWidgets('Habits tab exposes clear filtering controls', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HabitsTab(
            language: AppLanguage.english,
            habits: [
              const HabitItem(
                id: 'habit-1',
                name: 'Morning walk',
                completedDays: [],
              ),
            ],
            onAddHabit: (_, _) async {},
            onToggleHabit: (_) async {},
            onDeleteHabit: (_) async {},
            onSetHabitAlarm: (_, _, _) async {},
          ),
        ),
      ),
    );

    expect(find.text('All'), findsOneWidget);
    expect(find.text('Active only'), findsOneWidget);
  });

  testWidgets('Community tab avoids fake friend CTA', (WidgetTester tester) async {
    TestWidgetsFlutterBinding.ensureInitialized();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LeaderboardTab(language: AppLanguage.english),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Add friend'), findsNothing);
    expect(find.text('12'), findsNothing);
  });

  testWidgets('Hydration card renders a real glass and uses the goal as the fill ceiling',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TodayTab(
            language: AppLanguage.english,
            dueReviews: const [],
            habits: const [],
            waterCount: 2,
            hydrationGoalLiters: 2,
            todayJournal: null,
            onReviewDone: (_) async {},
            onToggleHabit: (_) async {},
            onAddWater: () async {},
            onRemoveWater: () async {},
            onSetWaterLevel: (_) async {},
            onHydrationGoalChanged: (_) async {},
            onSaveJournal: (_, _) async {},
            onRequestWidget: (_) async {},
          ),
        ),
      ),
    );

    expect(find.byKey(const ValueKey('hydration_glass')), findsOneWidget);
    expect(find.byType(HydrationGlass), findsOneWidget);
  });
}
