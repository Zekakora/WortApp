import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wortapp/core/i18n/app_localizations.dart';
import 'package:wortapp/data/database/app_database.dart';
import 'package:wortapp/providers/database_provider.dart';
import 'package:wortapp/ui/screens/settings/settings_screen.dart';

/// AI 配置保存流程回归
///
/// 曾报 `Framework.dart line 6268 pos 12: dependents.isEmpty` ——
/// 根因是弹窗用 `showDialog(...).whenComplete(() => controller.dispose())`
/// 在退出动画还没结束时释放了 TextField 的控制器。
/// 现在弹窗自持有控制器（StatefulWidget），随 State 一起 dispose。
void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets('AI 配置：填写后保存并关闭弹窗不崩溃', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: const SettingsScreen(),
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }

    // 打开 AI 配置弹窗
    await tester.tap(find.text('AI 配置').first);
    await tester.pumpAndSettle();
    expect(find.text('常用配置:'), findsOneWidget, reason: '弹窗已打开');

    // 填 API Key（弹窗里第一个输入框）
    final fields = find.byType(TextField);
    expect(fields, findsWidgets);
    await tester.enterText(fields.first, 'sk-test-key');
    await tester.pump();

    // 保存 → 弹窗关闭，且不应抛框架断言
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await tester.pumpAndSettle();

    expect(find.text('常用配置:'), findsNothing, reason: '保存后弹窗关闭');
    expect(tester.takeException(), isNull);
  });
}
