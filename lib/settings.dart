import 'dart:ffi';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'preferences.dart';
import 'recovery.dart';

const appName = 'Kuon Connect';
const projectUrl = 'https://github.com/lissettecarlr/kuon-connect';
const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: '开发版');
const _ink = Color(0xff122747),
    _muted = Color(0xff546882),
    _line = Color(0xffe6ecf4);

class SettingsPage extends StatefulWidget {
  const SettingsPage(this.preferences, this.log, {super.key});
  final EventLog log;
  final Preferences preferences;
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  int page = 0;
  String error = '';
  Future<void> openProject() async {
    var opened = false;
    try {
      opened =
          DynamicLibrary.executable()
              .lookupFunction<Int32 Function(), int Function()>(
                'open_project_homepage',
              )() !=
          0;
    } catch (_) {
      // The link remains available in test or unsupported launch environments.
    }
    if (!opened) {
      await Clipboard.setData(const ClipboardData(text: projectUrl));
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('项目地址已复制')));
      }
    }
  }

  Widget section(String name, IconData icon, int index) {
    final selected = index == page;
    final color = selected ? Theme.of(context).colorScheme.primary : _muted;
    return Padding(
      padding: const EdgeInsets.fromLTRB(9, 0, 9, 6),
      child: Material(
        color: selected ? const Color(0xffe3edff) : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: Semantics(
          selected: selected,
          button: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => setState(() {
              page = index;
              error = '';
            }),
            child: SizedBox(
              height: 42,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 18, color: color),
                  const SizedBox(width: 8),
                  Text(
                    name,
                    style: TextStyle(
                      color: color,
                      fontSize: 14,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget option(
    String title,
    String description,
    bool value,
    bool Function(bool) save,
  ) {
    void change(bool next) {
      final success = save(next);
      setState(() => error = success ? '' : '设置保存失败，请检查 Windows 权限。');
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  color: _ink,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Semantics(
              label: title,
              child: Switch(
                key: ValueKey(title),
                value: value,
                onChanged: change,
              ),
            ),
          ],
        ),
        Text(
          description,
          style: const TextStyle(color: _muted, fontSize: 12.5, height: 1.6),
        ),
      ],
    );
  }

  Widget toggle(String title, Option key) {
    final prefs = widget.preferences;
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 14,
              color: _ink,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        Semantics(
          label: title,
          child: Switch(
            key: ValueKey(key),
            value: prefs.enabled(key),
            onChanged: (v) => save(key, v ? 1 : 0),
          ),
        ),
      ],
    );
  }

  void save(Option key, int value) {
    final success = widget.preferences.write(key, value);
    setState(() => error = success ? '' : '设置保存失败，请检查 Windows 权限。');
  }

  Widget choice(String title, Option key, List<int> values, String suffix) {
    return SizedBox(
      height: 44,
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontSize: 14, color: _ink),
            ),
          ),
          DropdownButton<int>(
            key: ValueKey(key),
            isDense: true,
            borderRadius: BorderRadius.circular(12),
            value: widget.preferences.read(key),
            underline: const SizedBox.shrink(),
            style: const TextStyle(
              fontSize: 14,
              color: _ink,
              fontFamily: 'Microsoft YaHei UI',
            ),
            items: [
              for (final v in values)
                DropdownMenuItem(
                  value: v,
                  child: Text(v == 0 ? '无限' : '$v $suffix'),
                ),
            ],
            onChanged: (v) {
              if (v != null) save(key, v);
            },
          ),
        ],
      ),
    );
  }

  Widget logs() => ListenableBuilder(
    listenable: widget.log,
    builder: (context, _) {
      final log = widget.log;
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 16, right: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    log.writeFailed ? '日志仅保留在内存中' : '最近 ${log.length} 条记录',
                    style: const TextStyle(color: _muted, fontSize: 13),
                  ),
                ),
                TextButton(
                  onPressed: log.length == 0 ? null : log.clear,
                  child: const Text('清空'),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: _line),
          Expanded(
            child: log.length == 0
                ? const Center(child: Text('暂无日志'))
                : ListView.separated(
                    itemCount: log.length,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    separatorBuilder: (_, index) =>
                        const Divider(height: 1, color: _line),
                    itemBuilder: (_, index) {
                      final (time, event) = log[index];
                      final stamp = time.toString();
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          children: [
                            Tooltip(
                              message: stamp.substring(0, 19),
                              child: Text(
                                stamp.substring(11, 19),
                                style: const TextStyle(
                                  color: _muted,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                event.label,
                                style: const TextStyle(
                                  color: _ink,
                                  fontSize: 13,
                                  height: 1.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      );
    },
  );
  @override
  Widget build(BuildContext context) {
    final prefs = widget.preferences;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        scrolledUnderElevation: 0,
        leading: IconButton(
          tooltip: '返回',
          icon: const Icon(Icons.arrow_back_rounded, size: 21),
          onPressed: () => Navigator.of(context).pop(),
        ),
        titleSpacing: 0,
        title: const Text(
          '设置',
          style: TextStyle(
            color: _ink,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: Column(
        children: [
          const Divider(height: 1, color: _line),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  width: 112,
                  color: const Color(0xfff5f8fd),
                  padding: const EdgeInsets.only(top: 16),
                  child: Column(
                    children: [
                      section('通用', Icons.tune_rounded, 0),
                      section('连接', Icons.lan_outlined, 1),
                      section('日志', Icons.receipt_long_outlined, 2),
                      section('关于', Icons.info_outline_rounded, 3),
                    ],
                  ),
                ),
                const VerticalDivider(width: 1, color: _line),
                Expanded(
                  child: page == 2
                      ? logs()
                      : page == 3
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 60,
                                height: 60,
                                decoration: BoxDecoration(
                                  color: Theme.of(context).colorScheme.primary,
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: const Icon(
                                  Icons.shield_outlined,
                                  color: Colors.white,
                                  size: 34,
                                ),
                              ),
                              const SizedBox(height: 16),
                              const Text(
                                appName,
                                style: TextStyle(
                                  color: _ink,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 20,
                                ),
                              ),
                              const SizedBox(height: 5),
                              const Text(
                                '版本 $appVersion',
                                style: TextStyle(color: _muted, fontSize: 14),
                              ),
                              const SizedBox(height: 14),
                              const Text(
                                'GitHub 项目',
                                style: TextStyle(color: _muted, fontSize: 13),
                              ),
                              TextButton(
                                onPressed: openProject,
                                child: const Text(
                                  projectUrl,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                        )
                      : ListView(
                          padding: const EdgeInsets.fromLTRB(20, 12, 18, 16),
                          children: [
                            if (page == 0) ...[
                              option(
                                '开机自动启动',
                                '登录 Windows 后打开 $appName。',
                                prefs.launch,
                                prefs.setLaunch,
                              ),
                              option(
                                '启动后自动连接',
                                '连接最近使用的服务器，可能需要密码或管理员确认。',
                                prefs.automatic,
                                prefs.setAutomatic,
                              ),
                              const Divider(height: 12, color: _line),
                              toggle('关闭窗口时最小化到托盘', Option.closeToTray),
                              toggle('启动时最小化到托盘', Option.startHidden),
                            ] else ...[
                              toggle('异常断开后自动重连', Option.reconnect),
                              toggle('网络恢复后自动连接', Option.onReturn),
                              toggle('睡眠唤醒后恢复连接', Option.onWake),
                              const Divider(height: 12, color: _line),
                              choice('最大重试次数', Option.limit, [
                                0,
                                3,
                                5,
                                10,
                              ], '次'),
                              choice('最大重试间隔', Option.cap, [
                                15,
                                30,
                                60,
                                120,
                              ], '秒'),
                              if (!prefs.enabled(Option.reconnect))
                                const Text(
                                  '自动重连已关闭，恢复选项暂不生效。',
                                  style: TextStyle(color: _muted, fontSize: 12),
                                ),
                            ],
                            if (error.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 12),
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
              ],
            ),
          ),
        ],
      ),
    );
  }
}
