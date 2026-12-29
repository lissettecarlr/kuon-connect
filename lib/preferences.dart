import 'dart:ffi';

enum Option {
  closeToTray(1),
  startHidden(0),
  reconnect(1),
  onReturn(1),
  onWake(1),
  limit(0),
  cap(60);

  const Option(this.initial);
  final int initial;
}

extension EnabledOption on Preferences {
  bool enabled(Option option) => read(option) == 1;
}

abstract interface class Preferences {
  int read(Option option);
  bool write(Option option, int value);
  bool get launch;
  bool get automatic;
  bool setLaunch(bool enabled);
  bool setAutomatic(bool enabled);
}

class WindowsPreferences implements Preferences {
  final _exe = DynamicLibrary.executable();
  final _cache = <Option, int>{};
  @override
  int read(Option option) => _cache.putIfAbsent(
    option,
    () => _exe.lookupFunction<Int32 Function(Int32), int Function(int)>(
      'option_read',
    )(option.index),
  );
  @override
  bool write(Option option, int value) {
    if (_exe.lookupFunction<
          Int32 Function(Int32, Int32),
          int Function(int, int)
        >('option_write')(option.index, value) ==
        0)
      return false;
    _cache.remove(option);
    return read(option) == value;
  }

  bool _get(String name) =>
      _exe.lookupFunction<Int32 Function(), int Function()>(name)() != 0;
  bool _set(String name, bool value) =>
      _exe.lookupFunction<Int32 Function(Int32), int Function(int)>(name)(
        value ? 1 : 0,
      ) !=
      0;
  @override
  bool get launch => _get('launch_enabled');
  @override
  bool get automatic => _get('automatic_enabled');
  @override
  bool setLaunch(bool enabled) =>
      _set('set_launch', enabled) && launch == enabled;
  @override
  bool setAutomatic(bool enabled) =>
      _set('set_automatic', enabled) && automatic == enabled;
}
