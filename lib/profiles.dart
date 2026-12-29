import 'dart:convert';
import 'dart:io';

String endpoint(String text) {
  var raw = text.trim();
  if (!raw.contains('://')) raw = 'https://$raw';
  final uri = Uri.tryParse(raw);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      !uri.hasAuthority ||
      uri.authority.contains('@') ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.port < 1 ||
      uri.port > 65535 ||
      raw.contains(RegExp(r'[\s\\]')) ||
      raw.length > 900 ||
      !(RegExp(r'^[a-zA-Z0-9.-]+$').hasMatch(uri.host) ||
          InternetAddress.tryParse(uri.host) != null)) {
    throw const FormatException('请输入有效的 HTTPS 地址，可包含端口和路径');
  }
  return uri.replace(path: uri.path == '/' ? '' : uri.path).toString();
}

class Profiles {
  Profiles(this.file);
  final File file;
  final users = <String, String>{};
  String get recent => users.keys.lastOrNull ?? '';
  void load() {
    if (!file.existsSync()) return;
    final data = jsonDecode(file.readAsStringSync()) as Map;
    for (final entry in data.entries) {
      users[endpoint(entry.key as String)] = entry.value as String;
    }
  }

  void update(String server, String? user) {
    users.remove(server);
    if (user != null) users[server] = user;
    file.parent.createSync(recursive: true);
    final tmp = File('${file.path}.tmp');
    tmp.writeAsStringSync(jsonEncode(users), flush: true);
    tmp.renameSync(file.path);
  }
}
