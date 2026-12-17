import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:metapos/data/local/database_helper.dart';
import 'package:metapos/data/models/pos_config_model.dart';
import 'package:metapos/presentation/screens/login/session_login_screen.dart';
import 'package:metapos/providers/session_provider.dart';

void main() {
  group('Simplified Login Screen, Web Book Stores & 5-Tap Server Dialog', () {
    testWidgets('hides server/DB/float clutter and hardcoded previous store names at login',
        (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: SessionLoginScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Only name + pass + book store section + sign in button
      expect(find.byKey(const ValueKey('login_username_field')), findsOneWidget);
      expect(find.byKey(const ValueKey('login_password_field')), findsOneWidget);
      expect(find.text('বুক স্টোর'), findsOneWidget);
      expect(find.text('লগইন করুন'), findsOneWidget);

      // Server URL, Database Name, Opening Float, Remember login are hidden
      expect(find.byKey(const ValueKey('server_url_field')), findsNothing);
      expect(find.byKey(const ValueKey('db_name_field')), findsNothing);
      expect(find.text('সার্ভার ঠিকানা'), findsNothing);
      expect(find.text('ডেটাবেসের নাম'), findsNothing);
      expect(find.text('প্রারম্ভিক নগদ'), findsNothing);
      expect(find.text('লগইন তথ্য সংরক্ষণ করুন'), findsNothing);

      // Hardcoded previous store names must NOT appear
      expect(find.text('বইমেলা স্টল ১'), findsNothing);
      expect(find.text('Book Fair Stall 1'), findsNothing);
      expect(find.text('নীলক্ষেত শাখা'), findsNothing);
      expect(find.text('Nilkhet Branch'), findsNothing);
      expect(find.text('অমর একুশে বইমেলা'), findsNothing);
    });

    testWidgets('displays dynamic web book store names from sessionProvider',
        (tester) async {
      final webConfigs = [
        const PosConfigModel(
          id: 1,
          name: 'বই মেলা',
          currentSessionState: 'opened',
        ),
        const PosConfigModel(
          id: 2,
          name: 'নীলক্ষেত',
          currentSessionState: 'closed',
        ),
      ];

      final container = ProviderContainer(
        overrides: [
          sessionProvider.overrideWith((ref) {
            final notifier = PosSessionNotifier(
              sessionService: ref.watch(sessionServiceProvider),
            );
            notifier.state = notifier.state.copyWith(configs: webConfigs);
            return notifier;
          }),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: SessionLoginScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('বই মেলা'), findsOneWidget);
      expect(find.text('নীলক্ষেত'), findsOneWidget);
      expect(find.text('বইমেলা স্টল ১'), findsNothing);
    });

    testWidgets('tapping 5 times reveals Server URL and DB Connection dialog',
        (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: SessionLoginScreen()),
        ),
      );
      await tester.pumpAndSettle();

      final target = find.byKey(const ValueKey('server_connection_tap_target'));
      expect(target, findsOneWidget);

      // 4 taps must keep Server & DB dialog closed
      for (var i = 0; i < 4; i++) {
        await tester.tap(target);
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.byKey(const ValueKey('server_url_field')), findsNothing);
      expect(find.byKey(const ValueKey('db_name_field')), findsNothing);

      // 5th tap reveals Server & DB Connection dialog
      await tester.tap(target);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('server_url_field')), findsOneWidget);
      expect(find.byKey(const ValueKey('db_name_field')), findsOneWidget);
      expect(find.text('https://demostore.metaposbd.com'), findsOneWidget);
      expect(find.text('demostore'), findsOneWidget);
    });

    test('DatabaseHelper persists & clears web PosConfigModel list cleanly', () async {
      final tempDir = await Directory.systemTemp.createTemp('metapos_cfg_test_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final dbHelper = DatabaseHelper(
        customDbPath: p.join(tempDir.path, 'test_settings.db'),
      );
      addTearDown(() => dbHelper.close());

      final configs = [
        const PosConfigModel(id: 5, name: 'বাতিঘর ঢাকা', currentSessionState: 'opened'),
        const PosConfigModel(id: 6, name: 'প্রথমা চট্টগ্রাম', currentSessionState: 'closed'),
      ];

      await dbHelper.cachePosConfigs(configs);
      await dbHelper.setSetting('login_server_url', 'https://custom.metaposbd.com');
      await dbHelper.setSetting('login_db_name', 'customstore');

      final loaded = await dbHelper.getCachedPosConfigs();
      expect(loaded.length, 2);
      expect(loaded.map((c) => c.name).toList(), ['বাতিঘর ঢাকা', 'প্রথমা চট্টগ্রাম']);
      expect(await dbHelper.getSetting('login_server_url'), 'https://custom.metaposbd.com');
      expect(await dbHelper.getSetting('login_db_name'), 'customstore');

      await dbHelper.clearCachedPosConfigs();
      expect(await dbHelper.getCachedPosConfigs(), isEmpty);
    });
  });
}
