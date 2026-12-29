import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'preferences.dart';
import 'vpn.dart';

// Only local, fixed event codes and timestamps can enter this log.
enum Event {
  start('客户端已启动'),
  contact('正在联系网关'),
  password('等待身份验证'),
  auth('正在验证身份'),
  tunnel('正在建立隧道'),
  online('VPN 已连接'),
  offline('网络已断开，等待恢复'),
  returned('网络已恢复'),
  switched('网络发生切换'),
  wake('电脑已唤醒'),
  repair('正在恢复原会话'),
  restored('原会话已恢复'),
  retry('将在等待后重试'),
  attempt('开始重新连接'),
  exhausted('已达到重试上限'),
  disconnected('用户已断开或取消'),
  host('网关暂时不可用'),
  lost('隧道意外中断'),
  expired('会话已过期'),
  remote('服务器主动断开，停止重试'),
  unstable('会话反复中断，已暂停重连'),
  rejected('身份验证未通过，停止重试'),
  certificate('证书或登录地址异常，停止连接'),
  conflict('已有 VPN 连接'),
  unsupported('验证方式不受支持'),
  driver('虚拟网卡配置失败'),
  timeout('身份验证超时'),
  permission('需要管理员授权'),
  failure('连接失败'),
  disabled('已关闭自动恢复');

  const Event(this.label);
  final String label;
}

class EventLog extends ChangeNotifier {
  EventLog(this.file) {
    try {
      if (file.existsSync() && file.lengthSync() < 65536) {
        for (final row in jsonDecode(file.readAsStringSync()) as List) {
          final at = DateTime.fromMillisecondsSinceEpoch(row[0] as int);
          final event = Event.values.byName(row[1] as String);
          _rows.add((at, event));
        }
      }
    } catch (_) {
      _rows.clear();
    }
  }
  final File file;
  static const limit = 200;
  final _rows = <(DateTime, Event)>[];
  int get length => _rows.length;
  (DateTime, Event) operator [](int index) => _rows[index];
  bool writeFailed = false;
  void add(Event e) {
    _rows.insert(0, (DateTime.now(), e));
    if (_rows.length > limit) _rows.length = limit;
    _save();
  }

  void clear() {
    _rows.clear();
    _save();
  }

  void _save() {
    try {
      file.parent.createSync(recursive: true);
      final tmp = File('${file.path}.$pid.tmp');
      tmp.writeAsStringSync(
        jsonEncode([
          for (final (at, e) in _rows) [at.millisecondsSinceEpoch, e.name],
        ]),
      );
      tmp.renameSync(file.path);
      writeFailed = false;
    } catch (_) {
      writeFailed = true;
    }
    notifyListeners();
  }
}

enum Decision { retry, manual, exhausted, unstable }

class RecoveryPlan {
  RecoveryPlan(this.preferences);
  final Preferences preferences;
  int attempts = 0;
  bool renewed = false;
  int fastDrops = 0;
  Duration? connectedAt;
  bool get enabled => preferences.enabled(Option.reconnect);
  bool get networkReturn => preferences.enabled(Option.onReturn);
  bool get wake => preferences.enabled(Option.onWake);
  int get delay =>
      math.min(preferences.read(Option.cap), 5 << math.min(6, attempts));
  bool get exhausted {
    final max = preferences.read(Option.limit);
    return max > 0 && attempts >= max;
  }

  void connected(Duration now) {
    connectedAt = now;
    attempts = 0;
  }

  void reset() {
    attempts = fastDrops = 0;
    connectedAt = null;
    renewed = false;
  }

  Decision decide(Phase phase, Duration now) {
    if (!enabled ||
        !const {
          Phase.interrupted,
          Phase.expired,
          Phase.network,
        }.contains(phase))
      return Decision.manual;
    if (connectedAt != null) {
      final stable = now - connectedAt! >= const Duration(minutes: 2);
      if (stable) {
        renewed = false;
        fastDrops = 0;
      } else {
        fastDrops++;
      }
      connectedAt = null;
    }
    if (fastDrops >= 3) return Decision.unstable;
    if (phase == Phase.expired) {
      if (renewed) return Decision.manual;
      renewed = true;
    }
    return exhausted ? Decision.exhausted : Decision.retry;
  }
}
