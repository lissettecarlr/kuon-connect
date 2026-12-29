import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'preferences.dart';
import 'profiles.dart';
import 'settings.dart';
import 'recovery.dart';
import 'vpn.dart';

Future<void> main(List<String> args) async {
  final file = File(
    '${Platform.environment['LOCALAPPDATA']}\\$appName\\profiles.json',
  );
  final vpn = WindowsVpn();
  final profiles = Profiles(file);
  // A local smoke check stops at the first password prompt, even when a
  // Windows credential exists. It never calls the credential or submit APIs.
  if (args.contains('check')) {
    var result = 20;
    try {
      profiles.load();
      final server = profiles.recent;
      if (server.isNotEmpty && vpn.begin(server, profiles.users[server]!)) {
        for (int i = 0; i < 200 && vpn.phase == Phase.contact; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        result = vpn.phase == Phase.password ? 0 : 30 + vpn.phase.index;
        vpn.stop();
        for (int i = 0; i < 100 && vpn.phase == Phase.stopping; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        if (result == 0 && vpn.phase != Phase.idle) result = 21;
      }
    } catch (_) {
      result = 22;
    }
    exit(result);
  }
  runApp(
    ConnectApp(
      vpn,
      profiles,
      WindowsPreferences(),
      resume: args.contains('resume'),
      autoResume: args.contains('auto-resume'),
      startup: args.contains('startup'),
    ),
  );
}

const blue = Color(0xff175ddd),
    ink = Color(0xff122747),
    muted = Color(0xff546882);

class ConnectApp extends StatelessWidget {
  const ConnectApp(
    this.vpn,
    this.profiles,
    this.preferences, {
    super.key,
    this.resume = false,
    this.autoResume = false,
    this.startup = false,
  });
  final Vpn vpn;
  final Profiles profiles;
  final Preferences preferences;
  final bool resume, autoResume, startup;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: appName,
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      fontFamily: 'Microsoft YaHei UI',
      colorScheme: ColorScheme.fromSeed(seedColor: blue, primary: blue),
      scaffoldBackgroundColor: Colors.white,
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: const Color(0xfff8faff),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 15,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xffd5dfed)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: blue, width: 1.6),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: blue,
          minimumSize: const Size.fromHeight(48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    ),
    home: Home(vpn, profiles, preferences, resume, autoResume, startup),
  );
}

class Home extends StatefulWidget {
  const Home(
    this.vpn,
    this.profiles,
    this.preferences,
    this.resume,
    this.autoResume,
    this.startup, {
    super.key,
  });
  final Vpn vpn;
  final Profiles profiles;
  final Preferences preferences;
  final bool resume, autoResume, startup;
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  Vpn get vpn => widget.vpn;
  Profiles get profiles => widget.profiles;
  final server = TextEditingController(),
      user = TextEditingController(),
      password = TextEditingController();
  final focus = FocusNode();
  Phase phase = Phase.idle;
  bool login = false,
      hidden = true,
      remember = false,
      saved = false,
      conflict = false;
  String error = '', url = '', account = '';
  late final Timer timer;
  final elapsed = Stopwatch();
  bool automaticAttempt = false;
  bool hadSession = false;
  void settings() {
    FocusScope.of(context).unfocus();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsPage(widget.preferences, log),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    log.add(Event.start);
    try {
      profiles.load();
    } catch (_) {
      error = '无法读取本地记录，请重新输入地址';
    }
    server.text = short(profiles.recent);
    timer = Timer.periodic(const Duration(milliseconds: 200), poll);
    if (widget.resume && vpn.admin && profiles.recent.isNotEmpty) {
      selectServer();
    } else if (!widget.resume &&
        (!widget.autoResume || vpn.admin) &&
        error.isEmpty &&
        profiles.recent.isNotEmpty &&
        widget.preferences.automatic) {
      // Manual connections and the diagnostic command never auto-submit.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !widget.preferences.automatic) return;
        url = profiles.recent;
        user.text = profiles.users[url]!;
        automaticAttempt = true;
        begin();
      });
    }
  }

  String short(String s) => s.replaceFirst('https://', '');
  @override
  void dispose() {
    timer.cancel();
    log.dispose();
    focus.dispose();
    server.dispose();
    user.dispose();
    password.dispose();
    super.dispose();
  }

  Duration now = Duration.zero;
  Duration? due;
  bool desired = false, recovering = false, offline = false, repairing = false;
  int link = -1;
  Duration lastWake = const Duration(seconds: -10);
  late final plan = RecoveryPlan(widget.preferences);
  late final log = EventLog(File('${profiles.file.parent.path}/events.json'));
  TrayState? previousTray;
  int get remaining =>
      ((due! - now).inMilliseconds / 1000).ceil().clamp(0, 999);
  bool get paused => offline || due != null;
  bool get isError => phase.index >= Phase.network.index && !paused && !login;

  TrayState get trayState {
    if (offline) return TrayState.offline;
    if (due != null) return TrayState.countdown;
    if (repairing || (recovering && phase == Phase.contact))
      return TrayState.repairing;
    if (phase == Phase.online) return TrayState.online;
    if (phase == Phase.password) return TrayState.login;
    if (phase == Phase.stopping) return TrayState.stopping;
    if (isError) return TrayState.error;
    return phase == Phase.idle || login ? TrayState.idle : TrayState.connecting;
  }

  void poll(Timer t) {
    now = Duration(milliseconds: t.tick * 200);
    final events = vpn.takeEvents();
    if (events & 6 != 0) {
      cancel();
    } else {
      checkState(t, events);
    }
    final status = trayState;
    if (status != previousTray) {
      previousTray = status;
      vpn.tray(status);
    }
  }

  void checkState(Timer t, int events) {
    final next = vpn.phase;
    if (!desired) {
      if (phase == Phase.stopping &&
          (next == Phase.idle || next.index >= Phase.network.index)) {
        setState(() {
          phase = Phase.idle;
          login = false;
        });
      }
      return;
    }
    final woke = events & 1 != 0 && now - lastWake > const Duration(seconds: 4);
    if (woke) {
      lastWake = now;
      log.add(Event.wake);
    }
    if (offline && phase == Phase.idle) {
      if (!plan.enabled ||
          !plan.networkReturn ||
          (automaticAttempt && !widget.preferences.automatic)) {
        cancel();
        return;
      }
      if (t.tick % 5 == 0 || woke) {
        final sample = vpn.uplink;
        if (sample > 0) {
          link = sample;
          offline = false;
          log.add(Event.returned);
          begin(retry: true);
        }
      }
      return;
    }
    if ((t.tick % 5 == 0 || woke) &&
        (next == Phase.online || due != null || offline)) {
      final old = link;
      final sample = vpn.uplink;
      if (sample >= 0) link = sample;
      final switched = old > 0 && link > 0 && old != link;
      if (switched) log.add(Event.switched);
      if (link == 0 && !offline) {
        log.add(Event.offline);
        if (!plan.enabled || !plan.networkReturn) {
          cancel();
          setState(() => error = '网络已断开，请在网络恢复后重新连接');
          return;
        }
        setState(() {
          offline = true;
          due = null;
        });
      } else if (link > 0 && (offline || switched || (woke && plan.wake))) {
        final back = offline;
        if (back) log.add(Event.returned);
        setState(() => offline = false);
        if (next == Phase.online &&
            plan.enabled &&
            ((woke && plan.wake) ||
                ((back || switched) && plan.networkReturn))) {
          vpn.refresh();
        } else if ((back || due != null) &&
            next.index >= Phase.network.index &&
            phase == next &&
            desired) {
          due = now;
        }
      }
    }
    if (paused &&
        (!plan.enabled ||
            (offline && !plan.networkReturn) ||
            (!recovering &&
                automaticAttempt &&
                !widget.preferences.automatic))) {
      log.add(Event.disabled);
      cancel();
      return;
    }
    if (due != null) {
      if (now >= due!) {
        retryNow();
      } else if (t.tick % 5 == 0) {
        setState(() {});
      }
      return;
    }
    if (phase == next) {
      if (next == Phase.online) {
        final busy = vpn.repairing;
        if (busy != repairing) {
          log.add(busy ? Event.repair : Event.restored);
          setState(() => repairing = busy);
        }
        if (t.tick % 5 == 0) setState(() {});
      }
      if (next == Phase.password && t.tick % 10 == 0) {
        final active = vpn.conflict;
        if (active != conflict) setState(() => conflict = active);
      }
      return;
    }
    repairing = false;
    if (next == Phase.password) {
      conflict = vpn.conflict;
      saved = remember = vpn.saved;
      log.add(conflict ? Event.conflict : Event.password);
      try {
        profiles.update(url, account);
      } catch (_) {
        error = '未能保存地址与用户名';
      }
      hidden = true;
      if (vpn.admin && !conflict && !saved) requestInput();
    } else {
      password.clear();
      saved = remember = false;
    }
    if (next == Phase.tunnel) log.add(Event.tunnel);
    if (next == Phase.online) {
      hadSession = true;
      plan.connected(now);
      log.add(Event.online);
      recovering = automaticAttempt = false;
      elapsed
        ..reset()
        ..start();
      error = vpn.saveFailed ? '连接成功，但保存密码失败' : '';
    }
    if (next == Phase.idle) {
      desired = offline = recovering = automaticAttempt = login = false;
      log.add(Event.disconnected);
      error = '';
      elapsed.stop();
    }
    if (next.index >= Phase.network.index) {
      elapsed.stop();
      login = false;
      final (event, message) = switch (next) {
        Phase.network => (Event.host, '无法连接网关，请检查网络、地址和端口'),
        Phase.certificate => (Event.certificate, '证书不可信或登录地址发生变化，已停止连接'),
        Phase.unsupported => (Event.unsupported, '网关要求其他验证方式，请联系管理员'),
        Phase.rejected => (Event.rejected, '认证未通过或结果未确认，请检查账号后手动重试'),
        Phase.driver => (Event.driver, '无法配置虚拟网卡，请检查 Wintun 和系统权限'),
        Phase.interrupted => (Event.lost, 'VPN 连接已中断，请重新连接'),
        Phase.remoteEnd => (Event.remote, '服务器已主动断开本次连接，请手动重新登录'),
        Phase.expired => (Event.expired, '会话已过期，请重新登录'),
        Phase.timeout => (Event.timeout, '登录已超时，请重新连接'),
        Phase.conflict => (Event.conflict, '检测到已有 VPN，请先断开原连接'),
        Phase.permission => (Event.permission, '建立隧道需要管理员权限'),
        _ => (Event.failure, '连接失败，请重试'),
      };
      log.add(event);
      final decision = plan.decide(next, now);
      if (decision == Decision.retry) {
        final sample = vpn.uplink;
        if (sample >= 0) link = sample;
        if (link != 0 || plan.networkReturn) {
          if (link == 0) {
            if (!offline) log.add(Event.offline);
            offline = true;
          } else {
            offline = false;
            due =
                now + Duration(seconds: next == Phase.expired ? 1 : plan.delay);
            log.add(Event.retry);
          }
          setState(() {
            phase = next;
            error = '';
          });
          return;
        }
      }
      if (decision == Decision.exhausted) log.add(Event.exhausted);
      if (decision == Decision.unstable) log.add(Event.unstable);
      desired = automaticAttempt = recovering = offline = false;
      error = switch (decision) {
        Decision.exhausted => '已达到重试上限，请检查网络后重新连接',
        Decision.unstable => '会话反复中断，已暂停重连。请检查其他设备的登录状态',
        _ => message,
      };
    }
    setState(() => phase = next);
    if (next == Phase.password && (automaticAttempt || recovering)) {
      final auto = automaticAttempt && widget.preferences.automatic;
      final restore = recovering && plan.enabled;
      automaticAttempt = false;
      if (!conflict && saved && (auto || restore)) {
        if (vpn.admin) {
          submit();
        } else if (auto && !vpn.elevate(automatic: true)) {
          setState(() => error = '未获得系统授权，可以手动继续连接');
        }
      }
    }
  }

  void retryNow() {
    if (!desired || offline || due == null) return;
    if (plan.exhausted) {
      log.add(Event.exhausted);
      cancel();
      setState(() => error = '已达到重试上限');
      return;
    }
    due = null;
    recovering = hadSession;
    plan.attempts++;
    log.add(Event.attempt);
    begin(retry: true);
  }

  void requestInput() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) focus.requestFocus();
  });
  void selectServer() {
    try {
      url = endpoint(server.text);
    } on FormatException catch (e) {
      setState(() => error = e.message);
      return;
    }
    server.text = short(url);
    user.text = profiles.users[url] ?? '';
    setState(() {
      login = true;
      error = '';
    });
    requestInput();
  }

  void begin({bool retry = false}) {
    if (!retry) {
      plan.reset();
      recovering = hadSession = offline = false;
      link = vpn.uplink;
    }
    account = user.text.trim();
    if (account.isEmpty || account.contains('\x00')) {
      automaticAttempt = false;
      setState(() => error = '请输入用户名');
      return;
    }
    if (!retry && link == 0 && plan.enabled && plan.networkReturn) {
      desired = true;
      log.add(Event.offline);
      setState(() {
        offline = true;
        phase = Phase.idle;
        error = '';
      });
      return;
    }
    if (!vpn.begin(url, account)) {
      desired = recovering = false;
      automaticAttempt = false;
      setState(() => error = '无法启动 VPN，请检查地址和用户名长度');
      return;
    }
    desired = true;
    log.add(Event.contact);
    setState(() {
      phase = Phase.contact;
      error = '';
    });
  }

  void submit() {
    if (conflict) return;
    if (!vpn.admin) {
      if (!vpn.elevate()) setState(() => error = '未获得系统授权，可以重新尝试');
      return;
    }
    if (!saved && password.text.isEmpty) {
      setState(() => error = '请输入密码');
      return;
    }
    if (password.text.contains('\x00') ||
        !vpn.submit(password.text, remember, saved)) {
      setState(() => error = '无法提交，请检查密码或重新连接');
      return;
    }
    log.add(Event.auth);
    password.clear();
    setState(() {
      phase = Phase.auth;
      error = '';
    });
  }

  void cancel() {
    if (desired) log.add(Event.disconnected);
    desired = automaticAttempt = recovering = offline = repairing = hadSession =
        false;
    due = null;
    plan.reset();
    elapsed.stop();
    final native = vpn.phase;
    if (native.index >= 1 && native.index <= 6) vpn.stop();
    setState(() {
      login = false;
      phase = vpn.phase == Phase.stopping ? Phase.stopping : Phase.idle;
      error = '';
    });
    password.clear();
  }

  void forgetSaved() {
    if (!vpn.forget(url, account)) {
      setState(() => error = '无法删除已保存的凭据');
      return;
    }
    setState(() {
      saved = false;
      remember = false;
      error = '';
    });
    requestInput();
  }

  void history() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      showDragHandle: true,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(22, 0, 22, 10),
            child: Text('最近使用', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          for (final entry in profiles.users.entries.toList().reversed)
            ListTile(
              leading: const Icon(Icons.dns_outlined),
              title: Text(short(entry.key)),
              subtitle: Text(entry.value),
              onTap: () {
                Navigator.pop(ctx);
                setState(() {
                  server.text = short(entry.key);
                  error = '';
                });
              },
              trailing: IconButton(
                tooltip: '删除记录和密码',
                icon: const Icon(Icons.delete_outline),
                onPressed: () {
                  Navigator.pop(ctx);
                  if (!vpn.forget(entry.key, entry.value)) {
                    setState(() => error = '删除凭据失败');
                    return;
                  }
                  try {
                    profiles.update(entry.key, null);
                    setState(() {
                      if (server.text == short(entry.key))
                        server.text = short(profiles.recent);
                      error = '';
                    });
                  } catch (_) {
                    setState(() => error = '删除记录失败');
                  }
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget field(
    String label,
    TextEditingController controller,
    IconData icon,
    VoidCallback done, {
    Widget? suffix,
    bool obscure = false,
    String? hint,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: ink,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          key: ValueKey(label),
          controller: controller,
          focusNode: focus,
          obscureText: obscure,
          autocorrect: false,
          enableSuggestions: false,
          onSubmitted: (_) => done(),
          style: const TextStyle(fontSize: 15, color: ink),
          decoration: InputDecoration(
            prefixIcon: Icon(icon, size: 20, color: muted),
            suffixIcon: suffix,
            hintText: hint,
          ),
        ),
      ],
    );
  }

  Widget action(
    String text,
    VoidCallback? call, {
    IconData icon = Icons.arrow_forward_rounded,
  }) => FilledButton(
    onPressed: call,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          text,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        const SizedBox(width: 9),
        Icon(icon, size: 19),
      ],
    ),
  );
  Widget controls(Widget primary, {String back = '取消'}) => Row(
    children: [
      SizedBox(
        width: 94,
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 44),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          onPressed: cancel,
          child: Text(back),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(child: primary),
    ],
  );
  Widget hint(String msg) => Text(
    msg,
    style: const TextStyle(color: muted, fontSize: 13, height: 1.55),
  );
  Widget detail(String title, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      children: [
        SizedBox(width: 78, child: hint(title)),
        Expanded(
          child: Text(
            value,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: ink, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) {
    final waiting = [
      Phase.contact,
      Phase.auth,
      Phase.tunnel,
      Phase.stopping,
    ].contains(phase);
    final pass = phase == Phase.password, online = phase == Phase.online;
    final warning =
        paused ||
        repairing ||
        (recovering && waiting && phase != Phase.stopping);
    final title = offline
        ? '等待网络恢复'
        : due != null
        ? (phase == Phase.expired ? '会话已过期' : '等待重试')
        : warning
        ? '正在重新连接'
        : isError
        ? (phase == Phase.rejected
              ? '认证失败'
              : phase == Phase.remoteEnd
              ? '已断开'
              : '连接异常')
        : online
        ? '已连接'
        : pass
        ? '身份验证'
        : waiting
        ? switch (phase) {
            Phase.contact => '正在联系网关',
            Phase.auth => '正在验证',
            Phase.tunnel => '正在建立隧道',
            _ => '正在断开',
          }
        : login
        ? '登录 VPN'
        : '未连接';
    return Scaffold(
      body: Column(
        children: [
          Header(
            title,
            online && !warning,
            waiting,
            settings,
            warning: warning,
            failed: isError,
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(28, 18, 28, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (paused || repairing) ...[
                    detail('服务器', short(url)),
                    detail('用户名', account),
                    const SizedBox(height: 10),
                    hint(
                      offline
                          ? '网络恢复后将自动尝试连接。'
                          : repairing
                          ? '正在恢复原有 VPN 会话…'
                          : phase == Phase.expired
                          ? '将在 $remaining 秒后重新验证身份'
                          : '网关暂时不可用，$remaining 秒后进行第 ${plan.attempts + 1} 次重试',
                    ),
                    const SizedBox(height: 20),
                    if (due != null)
                      controls(
                        action('立即重试', retryNow, icon: Icons.refresh_rounded),
                      )
                    else
                      action('取消连接', cancel, icon: Icons.close_rounded),
                  ] else if (online) ...[
                    detail('服务器', short(url)),
                    detail('用户名', account),
                    detail('分配 IP', vpn.address),
                    detail(
                      '连接时长',
                      elapsed.elapsed
                          .toString()
                          .split('.')
                          .first
                          .padLeft(8, '0'),
                    ),
                    const SizedBox(height: 16),
                    action('断开连接', cancel, icon: Icons.power_settings_new),
                  ] else if (waiting) ...[
                    detail('服务器', short(url)),
                    detail('用户名', account),
                    const SizedBox(height: 22),
                    const LinearProgressIndicator(minHeight: 3),
                    const SizedBox(height: 20),
                    TextButton(
                      onPressed: phase == Phase.stopping ? null : cancel,
                      child: const Text('取消'),
                    ),
                  ] else if (pass) ...[
                    Text(
                      '$account  ·  ${short(url)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: muted, fontSize: 13),
                    ),
                    const SizedBox(height: 14),
                    if (conflict) ...[
                      const Text(
                        '检测到已有 VPN 连接',
                        style: TextStyle(
                          fontSize: 17,
                          color: ink,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      hint('网关已返回密码验证请求。请先在原客户端断开连接，本窗口会自动更新。'),
                      const SizedBox(height: 20),
                      action('返回', cancel, icon: Icons.arrow_back),
                    ] else if (!vpn.admin) ...[
                      hint('网关已响应。建立虚拟网卡需要 Windows 管理员权限。授权后请确认用户名，再输入密码。'),
                      const SizedBox(height: 18),
                      controls(
                        action(
                          '授权并继续',
                          submit,
                          icon: Icons.admin_panel_settings_outlined,
                        ),
                      ),
                    ] else ...[
                      if (!saved)
                        field(
                          '密码',
                          password,
                          Icons.lock_outline,
                          submit,
                          obscure: hidden,
                          suffix: IconButton(
                            tooltip: hidden ? '显示密码' : '隐藏密码',
                            onPressed: () => setState(() => hidden = !hidden),
                            icon: Icon(
                              hidden
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              size: 19,
                            ),
                          ),
                        )
                      else
                        const ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.key),
                          title: Text('使用 Windows 已保存的密码'),
                        ),
                      Row(
                        children: [
                          Checkbox(
                            value: remember,
                            onChanged: (v) {
                              if (saved && v == false) {
                                forgetSaved();
                              } else {
                                setState(() => remember = v ?? false);
                              }
                            },
                          ),
                          const Text('记住密码'),
                          const Spacer(),
                          if (saved)
                            TextButton(
                              onPressed: forgetSaved,
                              child: const Text('忘记密码'),
                            ),
                        ],
                      ),
                      controls(action('连接', submit, icon: Icons.lock_outline)),
                    ],
                  ] else if (login) ...[
                    hint(short(url)),
                    const SizedBox(height: 14),
                    field(
                      '用户名',
                      user,
                      Icons.person_outline,
                      begin,
                      hint: '请输入用户名',
                    ),
                    const SizedBox(height: 20),
                    controls(action('下一步', begin), back: '返回'),
                  ] else ...[
                    field(
                      'VPN 服务器',
                      server,
                      Icons.language_rounded,
                      selectServer,
                      hint: '输入域名或 HTTPS 地址',
                      suffix: profiles.users.isEmpty
                          ? null
                          : IconButton(
                              tooltip: '最近使用',
                              onPressed: history,
                              icon: const Icon(Icons.expand_more),
                            ),
                    ),
                    const SizedBox(height: 12),
                    hint('支持域名、IP 地址和自定义端口。'),
                    const SizedBox(height: 24),
                    action('连接', selectServer),
                  ],
                  if (error.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        error,
                        style: const TextStyle(
                          color: Color(0xffad382c),
                          fontSize: 13,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class Header extends StatelessWidget {
  const Header(
    this.title,
    this.online,
    this.waiting,
    this.onSettings, {
    required this.warning,
    required this.failed,
    super.key,
  });
  final String title;
  final bool online, waiting, warning, failed;
  final VoidCallback onSettings;
  @override
  Widget build(BuildContext context) => Container(
    height: 124,
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors: failed
            ? const [Color(0xff832b3a), Color(0xffbd4247)]
            : warning
            ? const [Color(0xff794009), Color(0xffbf6814)]
            : online
            ? const [Color(0xff045263), Color(0xff008978)]
            : const [Color(0xff102f76), Color(0xff1667e4)],
      ),
    ),
    child: Stack(
      children: [
        Positioned.fill(child: CustomPaint(painter: OrbitPainter())),
        Positioned(
          top: 8,
          right: 10,
          child: IconButton(
            tooltip: '设置',
            onPressed: onSettings,
            style: IconButton.styleFrom(
              foregroundColor: Colors.white,
              backgroundColor: const Color(0x1affffff),
              hoverColor: const Color(0x33ffffff),
            ),
            icon: const Icon(Icons.settings_outlined, size: 21),
          ),
        ),
        Positioned(
          right: 86,
          top: 43,
          child: Icon(
            failed
                ? Icons.error_outline
                : warning
                ? Icons.sync
                : online
                ? Icons.verified_user_outlined
                : Icons.shield_outlined,
            size: 44,
            color: Colors.white,
          ),
        ),
        const Positioned(
          left: 28,
          top: 19,
          child: Text(
            appName,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.4,
              color: Colors.white,
            ),
          ),
        ),
        Positioned(
          left: 28,
          bottom: 18,
          child: Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: failed || warning
                      ? Colors.white
                      : online
                      ? const Color(0xff71ffce)
                      : waiting
                      ? Colors.amberAccent
                      : const Color(0xffbbd5ff),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class OrbitPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final center = Offset(size.width - 108, 65);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..color = const Color(0x39ffffff)
      ..strokeWidth = 1;
    for (final r in [43.0, 65.0, 88.0, 114.0]) {
      canvas.drawCircle(center, r, pen);
      final a = r * 0.16;
      canvas.drawCircle(
        center + Offset(math.cos(a) * r, math.sin(a) * r),
        3,
        Paint()..color = const Color(0xff82dedf),
      );
    }
    canvas.drawCircle(center, 43, Paint()..color = const Color(0x16ffffff));
  }

  @override
  bool shouldRepaint(OrbitPainter oldDelegate) => false;
}
