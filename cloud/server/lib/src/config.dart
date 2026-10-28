/// Everything the service needs to know that is not in its code.
///
/// **Read once, at start, and never again.** A setting that can change while
/// the process runs is a setting two requests can disagree about, and the
/// service has nothing that would benefit from it. A missing setting stops the
/// start rather than the first request that needs it: a mail key that is only
/// found to be absent when somebody registers has already cost a registration.
library;

import 'dart:io';

/// N10: what happens to a level the moment somebody shares it.
enum ShareModeration {
  /// Kept as pending until a moderator publishes it. The default: a server
  /// somebody stands up and forgets about should not be an open file host on
  /// the day it starts.
  review,

  /// Published at once; reports send it back to review.
  open,
}

/// Where the service listens, what it calls itself, and the secrets it holds.
class Config {
  const Config({
    required this.port,
    required this.baseUrl,
    required this.databaseUrl,
    required this.blobDirectory,
    required this.mailFrom,
    required this.resendApiKey,
    required this.sessionSecret,
    required this.uploadLimitBytes,
    this.assetsDirectory = 'web/assets',
    this.viewerDirectory,
    this.learnDirectory = 'content/learn/modeler',
    this.telemetryLevelsDirectory,
    this.shareModeration = ShareModeration.review,
    this.shareModeratorToken,
    this.shareReportsToHide = 3,
    this.editor = false,
    this.hubDirectory,
    this.hubMirrors = const <Uri>[],
    this.hubToken,
    this.hubQuotaBytes = 1024 * 1024 * 1024,
    this.hubRequestsPerMinute = 120,
  });

  /// Reads the configuration from the process environment.
  ///
  /// Throws [ConfigError] naming every variable that is missing, rather than
  /// the first one: a deploy that is three variables short should say so once.
  factory Config.fromEnvironment(Map<String, String> env) {
    final missing = <String>[];

    String required(String name) {
      final value = env[name];
      if (value == null || value.isEmpty) {
        missing.add(name);
        return '';
      }
      return value;
    }

    // The mail key is the one secret with a legitimate absence: without it the
    // service prints letters to the log instead of sending them, which is what
    // development wants and what a test can read.
    final resendApiKey = env['MODELS_RESEND_API_KEY'];

    // N10. Absent is a setting too — sharing with nobody to moderate it — but
    // present and wrong is a deploy that believes it set something it did not,
    // so those are named with the missing ones and stop the start.
    final moderationName =
        env['MODELS_SHARES_MODERATION'] ?? ShareModeration.review.name;
    final moderation = ShareModeration.values.asNameMap()[moderationName];
    if (moderation == null) {
      missing.add('MODELS_SHARES_MODERATION (review or open)');
    }
    final rawToken = env['MODELS_SHARES_MODERATOR_TOKEN'] ?? '';
    final moderatorToken = rawToken.isEmpty ? null : rawToken;
    if (moderatorToken != null && moderatorToken.length < 24) {
      missing.add('MODELS_SHARES_MODERATOR_TOKEN (24 characters or more)');
    }
    final rawReports = env['MODELS_SHARES_REPORTS_TO_HIDE'] ?? '';
    final reportsToHide = rawReports.isEmpty ? 3 : int.tryParse(rawReports);
    if (reportsToHide == null || reportsToHide <= 0) {
      missing.add('MODELS_SHARES_REPORTS_TO_HIDE (a positive number)');
    }

    // Off unless it says on. A typo is named like a missing setting rather
    // than read as either: a deploy that believes it switched editing back
    // on should not find out from a 410.
    final editor = switch (env['MODELS_EDITOR'] ?? 'off') {
      'on' => true,
      'off' || '' => false,
      _ => null,
    };
    if (editor == null) missing.add('MODELS_EDITOR (on or off)');

    // The model hub. Off without a directory; with one, every other hub
    // setting has a default, and one that is set and wrong stops the start.
    final rawHubDir = env['MODELS_HUB_DIR'] ?? '';
    final rawMirrors =
        env['MODELS_HUB_MIRRORS'] ?? 'https://mirror.models.pleion.dev/';
    final hubMirrors = <Uri?>[
      if (rawMirrors != 'none')
        for (final part in rawMirrors.split(','))
          if (part.trim().isNotEmpty) Uri.tryParse(part.trim()),
    ];
    if (hubMirrors.any(
      (Uri? uri) =>
          uri == null || uri.scheme != 'https' && uri.scheme != 'http',
    )) {
      missing.add('MODELS_HUB_MIRRORS (comma-separated http(s) URLs, or none)');
    }
    final rawHubToken = env['MODELS_HUB_TOKEN'] ?? '';
    final hubToken = rawHubToken.isEmpty ? null : rawHubToken;
    if (hubToken != null && hubToken.length < 24) {
      missing.add('MODELS_HUB_TOKEN (24 characters or more)');
    }
    final rawQuota = env['MODELS_HUB_QUOTA'] ?? '';
    final hubQuota = rawQuota.isEmpty
        ? 1024 * 1024 * 1024
        : int.tryParse(rawQuota);
    if (hubQuota == null || hubQuota <= 0) {
      missing.add('MODELS_HUB_QUOTA (bytes, a positive number)');
    }
    final rawRate = env['MODELS_HUB_RATE'] ?? '';
    final hubRate = rawRate.isEmpty ? 120 : int.tryParse(rawRate);
    if (hubRate == null || hubRate <= 0) {
      missing.add('MODELS_HUB_RATE (requests a minute, a positive number)');
    }

    final config = Config(
      // 8794: on bob, 8790–8792 are the documentation site, tooth and its API,
      // and 8793 is the nginx that sits in front of this.
      port: int.tryParse(env['MODELS_PORT'] ?? '') ?? 8794,
      baseUrl: _withoutTrailingSlash(required('MODELS_BASE_URL')),
      databaseUrl: required('MODELS_DATABASE_URL'),
      blobDirectory: required('MODELS_BLOB_DIR'),
      mailFrom: env['MODELS_MAIL_FROM'] ?? 'models@pleion.dev',
      resendApiKey: resendApiKey?.isEmpty ?? true ? null : resendApiKey,
      sessionSecret: required('MODELS_SECRET'),
      uploadLimitBytes:
          int.tryParse(env['MODELS_UPLOAD_LIMIT'] ?? '') ?? 100 * 1024 * 1024,
      // The directory whose files answer `/assets/<name>` — the mount strips
      // the prefix, so this is `web/assets`, not `web`.
      assetsDirectory: env['MODELS_ASSETS_DIR'] ?? 'web/assets',
      viewerDirectory: env['MODELS_VIEWER_DIR'],
      learnDirectory: env['MODELS_LEARN_DIR'] ?? 'content/learn/modeler',
      telemetryLevelsDirectory: env['MODELS_TELEMETRY_LEVELS_DIR'],
      shareModeration: moderation ?? ShareModeration.review,
      shareModeratorToken: moderatorToken,
      shareReportsToHide: reportsToHide ?? 3,
      editor: editor ?? false,
      hubDirectory: rawHubDir.isEmpty ? null : rawHubDir,
      hubMirrors: <Uri>[for (final uri in hubMirrors) ?uri],
      hubToken: hubToken,
      hubQuotaBytes: hubQuota ?? 1024 * 1024 * 1024,
      hubRequestsPerMinute: hubRate ?? 120,
    );

    if (missing.isNotEmpty) throw ConfigError(missing);
    return config;
  }

  /// The loopback port nginx proxies to.
  final int port;

  /// What the service calls itself in links it puts into letters.
  ///
  /// Behind a tunnel the request's own host header is the loopback address, so
  /// a verification link built from it would point at `127.0.0.1`.
  final String baseUrl;

  final String databaseUrl;

  /// Where uploaded files live, addressed by their own SHA-256.
  final String blobDirectory;

  final String mailFrom;

  /// Absent in development: letters go to the log instead.
  final String? resendApiKey;

  /// Signs the short-lived download links the viewer is handed.
  final String sessionSecret;

  /// The largest upload accepted, in bytes.
  ///
  /// A hundred megabytes by default, because that is what a free Cloudflare
  /// tunnel passes: accepting more here would only move the failure to a place
  /// with no error message in it.
  final int uploadLimitBytes;

  /// The stylesheet and the two small scripts, served under `/assets/`.
  ///
  /// A directory rather than bytes in the binary, because nginx serves the same
  /// directory in production and the service only has to in development.
  final String assetsDirectory;

  /// The web build of the modeller, served under `/app/` — or null, when nginx
  /// serves it and this process should not.
  final String? viewerDirectory;

  /// The tutorial's Markdown, one file a case, served under `/learn/modeler/`.
  ///
  /// **A setting, because the default only works from a checkout.** It is a
  /// path relative to the working directory, which is `cloud/server` when
  /// somebody runs the service by hand and `/opt/flutter3d-models` under
  /// systemd, where there is no `content/` at all. The pages were read from the
  /// relative path with nothing to override it, the deploy copied no Markdown
  /// anywhere, and an absent directory reads as an empty tutorial by design —
  /// so production would have served the index with nothing on it and said
  /// nothing.
  final String learnDirectory;

  /// N7: the level documents telemetry runs are played again in, or null for
  /// a server that takes no telemetry. Optional, because most deploys of the
  /// models service have no game to play them with.
  final String? telemetryLevelsDirectory;

  /// N10: whether a shared level waits for a moderator or opens at once.
  final ShareModeration shareModeration;

  /// What `Authorization: Bearer …` has to say on `/api/v1/moderation/`, or
  /// null for a server nobody moderates — whose moderation routes are off,
  /// and which in [ShareModeration.review] takes no shares at all, since none
  /// could ever open.
  final String? shareModeratorToken;

  /// How many reports send a published level back to review.
  final int shareReportsToHide;

  /// Whether a model opened at `/app/` may be saved back: `MODELS_EDITOR`.
  ///
  /// **Off by default.** Off, `POST /api/v1/models/<id>/source` answers 410
  /// and the pages offer viewing; rendering, inspection, preview pictures and
  /// storage all stay. The viewer build is the other half of the switch —
  /// `tool/build_viewer.sh` compiles the modeller to view or to edit, and
  /// turning editing back on is this setting and that build together.
  final bool editor;

  /// The model hub's store (`MODELS_HUB_DIR`), or null for a server with no
  /// hub: `hello.json` and the tree under it are then pages' 404s.
  final String? hubDirectory;

  /// The static mirrors `hello.json` announces (`MODELS_HUB_MIRRORS`,
  /// comma-separated, `none` for none); mirror.models.pleion.dev by default.
  final List<Uri> hubMirrors;

  /// `MODELS_HUB_TOKEN`: the operator's bearer token for publishing as
  /// `pleion` and withdrawing; null, nobody can withdraw.
  final String? hubToken;

  /// `MODELS_HUB_QUOTA`: what one account may publish to the hub, in bytes.
  final int hubQuotaBytes;

  /// `MODELS_HUB_RATE`: requests a minute one address may make of the hub's
  /// tree at the origin.
  final int hubRequestsPerMinute;

  /// Whether letters are actually sent.
  bool get sendsMail => resendApiKey != null;

  static String _withoutTrailingSlash(String url) =>
      url.endsWith('/') ? url.substring(0, url.length - 1) : url;
}

/// What is missing from the environment.
class ConfigError implements Exception {
  const ConfigError(this.missing);

  final List<String> missing;

  @override
  String toString() =>
      'Configuration incomplete. Set: ${missing.join(', ')}.\n'
      'See cloud/README.md for what each one is.';
}

/// The environment this process was started with.
Config readConfig() => Config.fromEnvironment(Platform.environment);
