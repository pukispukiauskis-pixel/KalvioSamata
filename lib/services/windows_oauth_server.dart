import 'dart:async';
import 'dart:io';

/// Temporary localhost HTTP server used on Windows desktop to receive the
/// Supabase Google OAuth redirect (`http://localhost:8923/callback`).
class WindowsOAuthCallbackServer {
  WindowsOAuthCallbackServer._(this._server);

  static const int defaultPort = 8923;
  static const String callbackPath = '/callback';

  final HttpServer _server;
  bool _closed = false;

  int get port => _server.port;

  String get redirectUrl => 'http://localhost:${_server.port}$callbackPath';

  static Future<WindowsOAuthCallbackServer> bind({
    int port = defaultPort,
  }) async {
    final server = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      port,
      shared: true,
    );
    return WindowsOAuthCallbackServer._(server);
  }

  /// Waits for the browser OAuth redirect and returns the callback [Uri]
  /// containing the PKCE `code` (or implicit fragment tokens).
  Future<Uri> waitForCallback({
    Duration timeout = const Duration(minutes: 3),
  }) async {
    final completer = Completer<Uri>();

    final sub = _server.listen(
      (HttpRequest request) async {
        try {
          if (request.uri.path == '/favicon.ico') {
            request.response.statusCode = HttpStatus.noContent;
            await request.response.close();
            return;
          }

          if (request.uri.path != callbackPath && request.uri.path != '/') {
            request.response.statusCode = HttpStatus.notFound;
            await request.response.close();
            return;
          }

          final params = request.uri.queryParameters;
          final error = params['error'];
          if (error != null && error.isNotEmpty) {
            final desc = params['error_description'] ?? error;
            await _sendHtml(
              request.response,
              title: 'Prisijungimo klaida',
              heading: 'Nepavyko prisijungti su Google',
              body: desc,
              isError: true,
            );
            if (!completer.isCompleted) {
              completer.completeError(
                StateError('Google prisijungimo klaida: $desc'),
              );
            }
            return;
          }

          final code = params['code'];
          if (code != null && code.isNotEmpty) {
            await _sendHtml(
              request.response,
              title: 'Kalvio Sąmata – Prisijungta',
              heading: 'Prisijungta!',
              body:
                  'Galite uždaryti šį langą ir grįžti į „Kalvio Sąmata“ programėlę.',
            );
            final fullUri = Uri(
              scheme: 'http',
              host: 'localhost',
              port: _server.port,
              path: request.uri.path,
              queryParameters: params,
            );
            if (!completer.isCompleted) {
              completer.complete(fullUri);
            }
            return;
          }

          // Fallback for implicit-flow fragments (#access_token=...):
          // browsers do not send URL fragments to HTTP servers, so forward
          // the hash to query params once.
          if (params['access_token'] != null &&
              params['access_token']!.isNotEmpty) {
            await _sendHtml(
              request.response,
              title: 'Kalvio Sąmata – Prisijungta',
              heading: 'Prisijungta!',
              body:
                  'Galite uždaryti šį langą ir grįžti į „Kalvio Sąmata“ programėlę.',
            );
            final fragment = params.entries
                .where((e) => e.key != 'from_hash')
                .map(
                  (e) =>
                      '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}',
                )
                .join('&');
            final fullUri = Uri(
              scheme: 'http',
              host: 'localhost',
              port: _server.port,
              path: request.uri.path,
              fragment: fragment,
            );
            if (!completer.isCompleted) {
              completer.complete(fullUri);
            }
            return;
          }

          if (params['from_hash'] != '1') {
            await _sendHashForwardHtml(request.response);
            return;
          }

          await _sendHtml(
            request.response,
            title: 'Prisijungimo klaida',
            heading: 'Negautas prisijungimo kodas',
            body:
                'Bandykite dar kartą paspausti „Prisijungti su Google“ programėlėje.',
            isError: true,
          );
          if (!completer.isCompleted) {
            completer.completeError(
              StateError('OAuth atsakymas neturėjo prisijungimo kodo.'),
            );
          }
        } catch (err) {
          if (!completer.isCompleted) {
            completer.completeError(err);
          }
        }
      },
      onError: (Object err) {
        if (!completer.isCompleted) {
          completer.completeError(err);
        }
      },
      onDone: () {
        if (!completer.isCompleted) {
          completer.completeError(
            StateError('Prisijungimo langas buvo atšauktas.'),
          );
        }
      },
    );

    try {
      return await completer.future.timeout(
        timeout,
        onTimeout: () {
          throw TimeoutException(
            'Baigėsi prisijungimo laukimo laikas. Bandykite dar kartą.',
          );
        },
      );
    } finally {
      await sub.cancel();
      await close();
    }
  }

  Future<void> close() async {
    if (_closed) {
      return;
    }
    _closed = true;
    await _server.close(force: true);
  }

  static Future<void> _sendHtml(
    HttpResponse response, {
    required String title,
    required String heading,
    required String body,
    bool isError = false,
  }) async {
    final accent = isError ? '#F87171' : '#F59E0B';
    final badge = isError ? '!' : '&#10003;';
    final safeHeading = _escapeHtml(heading);
    final safeBody = _escapeHtml(body);
    final safeTitle = _escapeHtml(title);

    response.statusCode = HttpStatus.ok;
    response.headers.set(
      HttpHeaders.contentTypeHeader,
      'text/html; charset=utf-8',
    );
    response.write('''<!DOCTYPE html>
<html lang="lt">
<head>
  <meta charset="utf-8" />
  <title>$safeTitle</title>
  <style>
    body {
      margin: 0;
      min-height: 100vh;
      display: flex;
      align-items: center;
      justify-content: center;
      background: #0F1216;
      color: #F3F4F6;
      font-family: 'Segoe UI', system-ui, sans-serif;
    }
    .card {
      max-width: 440px;
      padding: 32px 28px;
      border-radius: 18px;
      background: #171B22;
      border: 1px solid #2A313D;
      text-align: center;
      box-shadow: 0 18px 40px rgba(0, 0, 0, 0.45);
    }
    .icon {
      width: 56px;
      height: 56px;
      margin: 0 auto 16px;
      border-radius: 50%;
      display: flex;
      align-items: center;
      justify-content: center;
      font-size: 28px;
      font-weight: 800;
      color: #111317;
      background: $accent;
    }
    h1 {
      margin: 0 0 10px;
      font-size: 22px;
      font-weight: 800;
    }
    p {
      margin: 0;
      color: #9CA3AF;
      font-size: 14.5px;
      line-height: 1.5;
    }
  </style>
</head>
<body>
  <div class="card">
    <div class="icon">$badge</div>
    <h1>$safeHeading</h1>
    <p>$safeBody</p>
  </div>
</body>
</html>''');
    await response.close();
  }

  static Future<void> _sendHashForwardHtml(HttpResponse response) async {
    response.statusCode = HttpStatus.ok;
    response.headers.set(
      HttpHeaders.contentTypeHeader,
      'text/html; charset=utf-8',
    );
    response.write('''<!DOCTYPE html>
<html lang="lt">
<head>
  <meta charset="utf-8" />
  <title>Kalvio Sąmata – Jungiamasi...</title>
</head>
<body style="background:#0F1216;color:#F3F4F6;font-family:Segoe UI,sans-serif;text-align:center;padding-top:80px;">
  <p>Užbaigiamas prisijungimas...</p>
  <script>
    (function () {
      var hash = window.location.hash ? window.location.hash.substring(1) : '';
      var target = '/callback?from_hash=1' + (hash ? '&' + hash : '');
      window.location.replace(target);
    })();
  </script>
</body>
</html>''');
    await response.close();
  }

  static String _escapeHtml(String text) {
    return text
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&#39;');
  }
}
