import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuon_connect/main.dart';
import 'package:kuon_connect/profiles.dart';
import 'package:kuon_connect/preferences.dart';
import 'package:kuon_connect/settings.dart';
import 'package:kuon_connect/recovery.dart';

import 'package:kuon_connect/vpn.dart';

class FakePreferences implements Preferences {
  final options = <Option, int>{};
  @override
  int read(Option key) => options[key] ?? key.initial;
  @override
  bool write(Option key, int value) {
    if (fail) return false;
    options[key] = value;
    return true;
  }

  @override
  bool automatic = false;
  @override
  bool launch = false;
  bool fail = false;
  @override
  bool setAutomatic(bool enabled) {
    if (fail) return false;
    automatic = enabled;
    return true;
  }

  @override
  bool setLaunch(bool enabled) {
    if (fail) return false;
    launch = enabled;
    return true;
  }
}

class FakeVpn implements Vpn {
  @override
  int uplink = 1;
  int events = 0, refreshes = 0;
  TrayState? last;
  @override
  int takeEvents() {
    final v = events;
    events = 0;
    return v;
  }

  @override
  bool repairing = false;
  @override
  bool refresh() {
    refreshes++;
    repairing = true;
    return true;
  }

  @override
  void tray(TrayState state) => last = state;
  @override
  Phase phase = Phase.idle;
  @override
  bool admin = true;
  @override
  bool saved = false;
  @override
  bool conflict = false;
  @override
  bool saveFailed = false;
  @override
  String address = '10.0.0.2';
  bool? consent;
  int attempts = 0, elevations = 0, submissions = 0;
  bool failNetwork = false;
  @override
  bool begin(String server, String user) {
    attempts++;
    phase = failNetwork ? Phase.network : Phase.password;
    return true;
  }

  @override
  bool elevate({bool automatic = false}) {
    if (automatic) elevations++;
    return false;
  }

  @override
  bool forget(String server, String user) {
    saved = false;
    return true;
  }

  @override
  bool submit(String password, bool remember, bool useSaved) {
    submissions++;
    consent = remember;
    phase = Phase.online;
    return true;
  }

  @override
  void stop() {
    phase = Phase.idle;
  }
}

void main() {
  late Directory dir;
  late Profiles profiles;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('kuon-test');
    profiles = Profiles(File('${dir.path}/profiles.json'));
  });
  tearDown(() => dir.deleteSync(recursive: true));
  test('HTTPS only, no embedded credentials, preserve port/path', () {
    expect(
      endpoint(' VPN.Example.com:10443/team '),
      'https://vpn.example.com:10443/team',
    );
    for (final text in [
      '',
      'http://example.org',
      'https://user:pw@example.org',
      'a:70000',
      'host?token=x',
      'bad host',
      'example.org#x',
    ]) {
      expect(() => endpoint(text), throwsFormatException, reason: text);
    }
  });
  test('profiles preserve recent order and associate users with endpoints', () {
    profiles.update('https://one', 'user1');
    profiles.update('https://two', 'user2');
    profiles.update('https://one', 'user3');
    final copy = Profiles(profiles.file)..load();
    expect(copy.users['https://two'], 'user2');
    expect(copy.recent, 'https://one');
    copy.update('https://one', null);
    expect((Profiles(copy.file)..load()).recent, 'https://two');
  });
  testWidgets('compact home, settings sections and preference readback', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(432, 368);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final prefs = FakePreferences();
    await tester.pumpWidget(ConnectApp(FakeVpn(), profiles, prefs));
    expect(find.textContaining('AnyConnect'), findsNothing);
    expect(find.textContaining(appVersion), findsNothing);
    await tester.enterText(find.byType(TextField), 'vpn.test');
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    expect(find.text('通用'), findsOneWidget);
    expect(find.byType(Switch), findsNWidgets(4));
    expect(prefs.automatic || prefs.launch, isFalse);
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(prefs.launch, isTrue);
    expect(prefs.automatic, isFalse);
    await tester.tap(find.byKey(const ValueKey("启动后自动连接")));
    await tester.pumpAndSettle();
    expect(prefs.automatic, isTrue);
    await tester.tap(find.text('关于'));
    await tester.pumpAndSettle();
    expect(find.text(appName), findsOneWidget);
    expect(find.text('版本 $appVersion'), findsOneWidget);
    expect(find.text(projectUrl), findsOneWidget);
    expect(find.byType(Switch), findsNothing);
    await tester.tap(find.text('通用'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widgetList<Switch>(find.byType(Switch))
          .take(2)
          .every((s) => s.value),
      isTrue,
    );
    prefs.fail = true;
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(find.textContaining('设置保存失败'), findsOneWidget);
    expect(tester.widget<Switch>(find.byType(Switch).first).value, isTrue);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('vpn.test'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  test('delay cap, finite retry count and unstable session guard', () {
    final prefs = FakePreferences();
    final plan = RecoveryPlan(prefs);
    expect(
      [for (int i = 0; i < 7; i++) (plan..attempts = i).delay],
      [5, 10, 20, 40, 60, 60, 60],
    );
    prefs.write(Option.cap, 15);
    expect(plan.delay, 15);
    prefs.write(Option.limit, 3);
    expect(plan.decide(Phase.network, Duration.zero), Decision.exhausted);
    plan.reset();
    for (int i = 0; i < 3; i++) {
      plan.connected(Duration(seconds: i * 5));
      expect(
        plan.decide(Phase.interrupted, Duration(seconds: i * 5 + 1)),
        i < 2 ? Decision.retry : Decision.unstable,
      );
    }
    plan.connected(Duration.zero);
    expect(
      plan.decide(Phase.expired, const Duration(minutes: 5)),
      Decision.retry,
    );
    plan.connected(const Duration(minutes: 5));
    expect(
      plan.decide(Phase.expired, const Duration(minutes: 6)),
      Decision.manual,
    );
  });
  test('logs store only time and event codes, persist and clear', () {
    final f = File('${dir.path}/events.json');
    final log = EventLog(f);
    for (int i = 0; i < 203; i++) {
      log.add(Event.contact);
    }
    log.add(Event.lost);
    expect(log.length, 200);
    expect(log.writeFailed, isFalse);
    expect(EventLog(f)[0].$2, Event.lost);
    log.clear();
    expect(EventLog(f).length, 0);
  });
  testWidgets('recovery preferences and log navigation', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(432, 368);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final prefs = FakePreferences();
    await tester.pumpWidget(ConnectApp(FakeVpn(), profiles, prefs));
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('连接'));
    await tester.pumpAndSettle();
    expect(find.byType(Switch), findsNWidgets(3));
    await tester.tap(find.byKey(const ValueKey(Option.limit)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('3 次').last);
    await tester.pumpAndSettle();
    expect(prefs.read(Option.limit), 3);
    await tester.tap(find.byKey(const ValueKey(Option.onWake)));
    await tester.pumpAndSettle();
    expect(prefs.enabled(Option.onWake), isFalse);
    await tester.tap(find.text('日志'));
    await tester.pumpAndSettle();
    expect(find.text('客户端已启动'), findsOneWidget);
    await tester.tap(find.text('清空'));
    await tester.pumpAndSettle();
    expect(find.text('暂无日志'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  for (final scenario in [
    'return',
    'long outage',
    'offline start',
    'sleep',
    'switch',
    'wake disabled',
    'remote',
    'expired',
    'manual',
    'retry disabled',
    'network disabled',
    'cancel',
    'no saved',
    'invalid',
    'cap',
    'offline cancel',
    'tray cancel',
    'certificate',
  ]) {
    testWidgets('recovery: $scenario', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(432, 368);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      profiles.update('https://private.example', 'private-account');
      final prefs = FakePreferences()..automatic = true;
      final vpn = FakeVpn()..saved = true;
      if (scenario == 'offline start') vpn.uplink = 0;
      await tester.pumpWidget(ConnectApp(vpn, profiles, prefs));
      Future<void> advance([int seconds = 1]) async {
        for (int i = 0; i < seconds * 5; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
      }

      await advance();
      if (scenario == 'offline start') {
        expect(vpn.attempts, 0);
        vpn.uplink = 1;
        await advance(2);
      }
      expect(vpn.last, TrayState.online);
      switch (scenario) {
        case 'return':
        case 'long outage':
        case 'offline cancel':
          vpn.uplink = 0;
          await advance();
          expect(find.text('等待网络恢复'), findsOneWidget);
          if (scenario == 'offline cancel') {
            await tester.tap(find.text('取消连接'));
            await advance();
          }
          if (scenario == 'long outage') {
            vpn.phase = Phase.interrupted;
            await advance(10);
          }
          expect(vpn.attempts, 1);
          vpn.uplink = 2;
          await advance(2);
          if (scenario == 'return') {
            expect(vpn.refreshes, 1);
            expect(vpn.last, TrayState.repairing);
            vpn.repairing = false;
            await advance();
            expect(vpn.last, TrayState.online);
          }
          if (scenario == 'long outage') {
            expect(vpn.attempts, 2);
            expect(vpn.last, TrayState.online);
          }
          if (scenario == 'offline cancel') {
            expect(vpn.attempts, 1);
            expect(vpn.last, TrayState.idle);
          }
        case 'sleep':
        case 'wake disabled':
        case 'switch':
          if (scenario == 'wake disabled') prefs.write(Option.onWake, 0);
          if (scenario == 'switch') {
            vpn.uplink = 3;
          } else {
            vpn.events = 1;
          }
          await advance();
          expect(vpn.refreshes, scenario == 'wake disabled' ? 0 : 1);
        case 'manual':
        case 'remote':
        case 'invalid':
        case 'certificate':
        case 'retry disabled':
        case 'network disabled':
          if (scenario == 'manual') {
            await tester.tap(find.text('断开连接'));
          }
          if (scenario == 'remote') vpn.phase = Phase.remoteEnd;
          if (scenario == 'invalid') vpn.phase = Phase.rejected;
          if (scenario == 'certificate') vpn.phase = Phase.certificate;
          if (scenario == 'retry disabled') {
            prefs.write(Option.reconnect, 0);
            vpn.phase = Phase.interrupted;
          }
          if (scenario == 'network disabled') {
            prefs.write(Option.onReturn, 0);
            vpn.uplink = 0;
          }
          await advance(2);
          vpn.uplink = 1;
          await advance(7);
          expect(vpn.attempts, 1);
          expect(vpn.submissions, 1);
        case 'expired':
        case 'no saved':
          if (scenario == 'no saved') vpn.saved = false;
          vpn.phase = Phase.expired;
          await advance(2);
          expect(vpn.attempts, 2);
          if (scenario == 'expired') {
            expect(vpn.submissions, 2);
            vpn.phase = Phase.expired;
            await advance(4);
            expect(vpn.attempts, 2);
          } else {
            expect(find.text('密码'), findsOneWidget);
            expect(vpn.submissions, 1);
          }
        case 'cancel':
        case 'tray cancel':
        case 'cap':
          prefs.write(Option.limit, 3);
          vpn.failNetwork = true;
          vpn.phase = Phase.interrupted;
          await advance();
          expect(find.text('立即重试'), findsOneWidget);
          if (scenario == 'cancel') {
            await tester.tap(find.text('取消'));
          }
          if (scenario == 'tray cancel') {
            vpn.events = 2;
          }
          if (scenario == 'cap') {
            await tester.tap(find.text('立即重试'));
          }
          await advance(38);
          expect(vpn.attempts, scenario == 'cap' ? 4 : 1);
          if (scenario == 'cap')
            expect(find.textContaining('已达到重试上限'), findsOneWidget);
      }
      final raw = File('${dir.path}/events.json').readAsStringSync();
      expect(raw, isNot(contains('private')));
      expect(raw, isNot(contains('10.0.0.2')));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  for (final mode in [
    'off',
    'saved',
    'missing',
    'conflict',
    'noAdmin',
    'manualResume',
    'autoResume',
    'noProfile',
    'offline',
    'cancelRetry',
    'rejected',
  ]) {
    testWidgets('auto-connect: $mode', (tester) async {
      if (mode != 'noProfile') profiles.update('https://vpn.test', 'test-user');
      final prefs = FakePreferences()..automatic = mode != 'off';
      final vpn = FakeVpn()
        ..admin = mode != 'noAdmin'
        ..saved = mode != 'missing'
        ..conflict = mode == 'conflict'
        ..failNetwork = ['offline', 'cancelRetry'].contains(mode);
      await tester.pumpWidget(
        ConnectApp(
          vpn,
          profiles,
          prefs,
          resume: mode == 'manualResume',
          autoResume: mode == 'autoResume',
          startup: vpn.failNetwork,
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));
      if (mode == 'cancelRetry') {
        await tester.tap(find.text('取消'));
      }
      if (mode == 'rejected') vpn.phase = Phase.rejected;
      for (int i = 0; i < 4; i++) {
        await tester.pump(const Duration(seconds: 6));
        await tester.pump(const Duration(milliseconds: 250));
      }
      final skips = ['off', 'noProfile', 'manualResume'].contains(mode);
      expect(
        vpn.attempts,
        skips
            ? 0
            : mode == 'offline'
            ? 3
            : 1,
      );
      expect(vpn.elevations, mode == 'noAdmin' ? 1 : 0);
      expect(
        vpn.submissions,
        ['saved', 'autoResume', 'rejected'].contains(mode) ? 1 : 0,
      );
      if (mode == 'missing') expect(find.text('密码'), findsOneWidget);
      if (mode == 'saved') {
        expect(find.text('已连接'), findsOneWidget);
        await tester.tap(find.byTooltip('设置'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('返回'));
        await tester.pumpAndSettle();
        expect(vpn.phase, Phase.online);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  for (final mode in [
    'password',
    'conflict',
    'permission',
    'saved',
    'remember',
  ]) {
    testWidgets('desktop login flow: $mode', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(432, 368);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final vpn = FakeVpn()
        ..conflict = mode == 'conflict'
        ..admin = mode != 'permission'
        ..saved = mode == 'saved';
      await tester.pumpWidget(ConnectApp(vpn, profiles, FakePreferences()));
      await tester.enterText(find.byType(TextField), 'vpn.test:10443');
      await tester.tap(find.text('连接'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'test-user');
      await tester.tap(find.text('下一步'));
      await tester.pumpAndSettle();
      expect(profiles.recent, 'https://vpn.test:10443');
      if (mode == 'conflict') {
        expect(find.text('检测到已有 VPN 连接'), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
      } else if (mode == 'permission') {
        expect(find.text('授权并继续'), findsOneWidget);
      } else {
        if (mode == 'saved') {
          await tester.tap(find.text('忘记密码'));
          await tester.pumpAndSettle();
          expect(vpn.saved, isFalse);
        }
        expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
        if (mode == 'remember') await tester.tap(find.byType(Checkbox));
        await tester.enterText(find.byType(TextField), 'only-in-memory');
        await tester.tap(find.text('连接'));
        await tester.pumpAndSettle();
        expect(find.text('已连接'), findsOneWidget);
        expect(vpn.consent, mode == 'remember');
        expect(
          profiles.file.readAsStringSync(),
          isNot(contains('only-in-memory')),
        );
        await tester.tap(find.text('断开连接'));
        await tester.pumpAndSettle();
        expect(find.text('未连接'), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
