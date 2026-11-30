import 'package:web/web.dart' as web;

String? readToken(String server) =>
    web.window.sessionStorage.getItem('petrapark.session.$server');

void storeToken(String server, String? token) {
  final storage = web.window.sessionStorage;
  final key = 'petrapark.session.$server';
  if (token == null) {
    storage.removeItem(key);
  } else {
    storage.setItem(key, token);
  }
}
