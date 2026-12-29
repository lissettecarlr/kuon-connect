import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

enum Phase {
  idle,
  contact,
  password,
  auth,
  tunnel,
  online,
  stopping,
  network,
  certificate,
  unsupported,
  rejected,
  driver,
  interrupted,
  timeout,
  conflict,
  storage,
  permission,
  remoteEnd,
  expired,
}

enum TrayState {
  idle,
  connecting,
  online,
  offline,
  repairing,
  error,
  login,
  stopping,
  countdown,
}

abstract interface class Vpn {
  int get uplink;
  int takeEvents();
  bool get repairing;
  bool refresh();
  void tray(TrayState status);
  Phase get phase;
  bool get admin;
  bool get conflict;
  bool get saved;
  bool get saveFailed;
  String get address;
  bool elevate({bool automatic = false});
  bool begin(String server, String user);
  bool forget(String server, String user);
  bool submit(String password, bool remember, bool useSaved);
  void stop();
}

typedef _Pair = Int32 Function(Pointer<Utf8>, Pointer<Utf8>);
typedef _Call = int Function(Pointer<Utf8>, Pointer<Utf8>);

class WindowsVpn implements Vpn {
  final _exe = DynamicLibrary.executable();
  @override
  int get uplink => _exe.lookupFunction<Int32 Function(), int Function()>(
    'uplink_signature',
  )();
  @override
  int takeEvents() =>
      _exe.lookupFunction<Int32 Function(), int Function()>('take_events')();
  @override
  bool get repairing => _read('vpn_repairing') != 0;
  @override
  bool refresh() => _read('vpn_refresh') != 0;
  @override
  void tray(TrayState status) =>
      _exe.lookupFunction<Void Function(Int32), void Function(int)>(
        'set_tray_state',
      )(status.index);
  final _lib = DynamicLibrary.open(
    '${File(Platform.resolvedExecutable).parent.path}\\kuon_vpn.dll',
  );
  int _read(String name) =>
      _lib.lookupFunction<Int32 Function(), int Function()>(name)();
  @override
  Phase get phase => Phase.values[_read('vpn_phase')];
  @override
  bool get admin => _read('vpn_admin') != 0;
  @override
  bool get saved => _read('vpn_saved') != 0;
  @override
  bool get conflict => _read('vpn_conflict') != 0;
  @override
  bool get saveFailed => _read('vpn_save_failed') != 0;
  @override
  String get address => _lib
      .lookupFunction<Pointer<Utf8> Function(), Pointer<Utf8> Function()>(
        'vpn_address',
      )()
      .toDartString();
  @override
  bool elevate({bool automatic = false}) =>
      DynamicLibrary.executable()
          .lookupFunction<Int32 Function(Int32), int Function(int)>(
            'restart_elevated',
          )(automatic ? 1 : 0) !=
      0;
  bool _pair(String name, String server, String user) => using(
    (a) =>
        _lib.lookupFunction<_Pair, _Call>(name)(
          server.toNativeUtf8(allocator: a),
          user.toNativeUtf8(allocator: a),
        ) !=
        0,
  );
  @override
  bool begin(String server, String user) => _pair('vpn_begin', server, user);
  @override
  bool forget(String server, String user) => _pair('vpn_forget', server, user);
  @override
  bool submit(String password, bool remember, bool useSaved) {
    final input = password.toNativeUtf8();
    try {
      return _lib.lookupFunction<
            Int32 Function(Pointer<Utf8>, Int32, Int32),
            int Function(Pointer<Utf8>, int, int)
          >('vpn_submit')(input, remember ? 1 : 0, useSaved ? 1 : 0) !=
          0;
    } finally {
      input
          .cast<Uint8>()
          .asTypedList(input.length)
          .fillRange(0, input.length, 0);
      malloc.free(input);
    }
  }

  @override
  void stop() =>
      _lib.lookupFunction<Void Function(), void Function()>('vpn_stop')();
}
