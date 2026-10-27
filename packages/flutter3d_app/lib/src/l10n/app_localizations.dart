import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/widgets.dart';

/// What this package's widgets say, in the reader's language: the status
/// screens, the text a `Flutter3dView` shows when no device opened, and the
/// stereo lesson's step buttons.
///
/// **Installed like Flutter's own**, beside them in the app's
/// `localizationsDelegates`:
///
/// ```dart
/// MaterialApp(
///   localizationsDelegates: const <LocalizationsDelegate<Object>>[
///     Flutter3dAppLocalizations.delegate,
///     ...GlobalMaterialLocalizations.delegates,
///   ],
///   supportedLocales: Flutter3dAppLocalizations.supportedLocales,
/// );
/// ```
///
/// Without it, [of] answers in English, so a widget in a test or an app that
/// never thought about languages still reads. A widget that takes a string
/// parameter still takes it, and a caller that passes one says its own words.
///
/// **English and Russian ship.** Another language is a subclass overriding
/// what it translates; every member has an English body, so one added in a
/// minor release does not break it, and a member the subclass leaves alone
/// reads in English. [delegateFor] hands out the app's tables beside the
/// engine's own:
///
/// ```dart
/// final class GermanFlutter3d extends Flutter3dAppLocalizations {
///   const GermanFlutter3d();
///
///   @override
///   String get languageCode => 'de';
///   @override
///   String get loading => 'Wird geladen…';
///   @override
///   String get close => 'Schließen';
/// }
///
/// MaterialApp(
///   localizationsDelegates: <LocalizationsDelegate<Object>>[
///     Flutter3dAppLocalizations.delegateFor(
///       const <String, Flutter3dAppLocalizations>{'de': GermanFlutter3d()},
///     ),
///     ...GlobalMaterialLocalizations.delegates,
///   ],
///   supportedLocales: const <Locale>[Locale('en'), Locale('ru'), Locale('de')],
/// );
/// ```
base class Flutter3dAppLocalizations {
  /// English, which is also what every other language falls back to.
  const Flutter3dAppLocalizations();

  /// The words for [locale]: Russian for `ru`, English for anything else.
  factory Flutter3dAppLocalizations.forLocale(Locale locale) =>
      switch (locale.languageCode) {
        'ru' => const _Russian(),
        _ => english,
      };

  /// The English words, for a caller with no [BuildContext].
  static const Flutter3dAppLocalizations english = Flutter3dAppLocalizations();

  /// The delegate an app lists in `localizationsDelegates`.
  static const LocalizationsDelegate<Flutter3dAppLocalizations> delegate =
      _Delegate();

  /// A delegate speaking the app's own tables: [byLanguage] maps a locale's
  /// language code (`de`, `pt`) to the words for it, and wins over the
  /// engine's for a language both have. A language not in it gets the
  /// engine's English or Russian, as [delegate] gives them.
  static LocalizationsDelegate<Flutter3dAppLocalizations> delegateFor(
    Map<String, Flutter3dAppLocalizations> byLanguage,
  ) => _Delegate(byLanguage);

  /// The languages that ship.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('ru'),
  ];

  /// The words for [context]'s locale, or [english] when the app installed
  /// no [delegate].
  static Flutter3dAppLocalizations of(BuildContext context) =>
      Localizations.of<Flutter3dAppLocalizations>(
        context,
        Flutter3dAppLocalizations,
      ) ??
      english;

  /// The language this speaks, as a locale's language code.
  String get languageCode => 'en';

  /// While a level is being read.
  String get loading => 'Loading…';

  /// The title of the screen shown when the renderer never started.
  String get rendererDidNotStart => 'The renderer did not start.';

  /// What a person meeting that screen most likely has to do.
  String get rebuildShaderBundle =>
      'The engine\'s shader bundle is compiled for one Flutter SDK; after '
      'changing the SDK, build the application again so the bundle is '
      'rebuilt.';

  /// The title of the screen shown when a level threw rather than loaded.
  String get levelWouldNotLoad => 'That level would not load.';

  /// The way out of a level that will not load.
  String get startOver => 'Throw the run away and start again';

  /// What a `Flutter3dView` shows when no device would open.
  String viewDidNotStart(Object error) => 'The 3D view could not start: $error';

  /// What a `Flutter3dView` says over its picture when the GPU backend
  /// would not start and [backend] draws instead.
  String drawingWithFallback(String backend) =>
      'Drawing with $backend: the GPU backend would not start, so this is '
      'slower than it should be. Impeller may be off — on iOS and macOS set '
      'FLTEnableImpeller to true in Info.plist, on Android set '
      'io.flutter.embedding.android.EnableImpeller in the manifest, on the '
      'desktop run with --enable-impeller.';

  /// What a `Flutter3dView` in a browser says over its picture when WebGPU
  /// would not start and [backend] draws instead.
  String drawingWithFallbackInBrowser(String backend) =>
      'Drawing with $backend: this browser did not give the page WebGPU, so '
      'this is slower than it should be. A recent Chrome, Edge or Safari has '
      'it, and only on a page served over HTTPS or from localhost; in Chrome, '
      'chrome://gpu says whether it is on.';

  /// The label of a button that closes what it is on.
  String get close => 'Close';

  /// A stereo lesson's button back one step.
  String get previousStep => 'Previous step';

  /// A stereo lesson's button on one step.
  String get nextStep => 'Next step';

  /// What `ModelViewer3D` says where a model would not load.
  String get modelDidNotLoad => 'This model would not load.';

  /// `ModelViewer3D`'s button that opens the phone's AR viewer.
  String get viewInAr => 'View in your space';
}

final class _Russian extends Flutter3dAppLocalizations {
  const _Russian();

  @override
  String get languageCode => 'ru';
  @override
  String get loading => 'Загрузка…';
  @override
  String get rendererDidNotStart => 'Рендерер не запустился.';
  @override
  String get rebuildShaderBundle =>
      'Шейдеры движка собраны под одну версию Flutter SDK; после смены SDK '
      'соберите приложение заново, чтобы они пересобрались.';
  @override
  String get levelWouldNotLoad => 'Этот уровень не загрузился.';
  @override
  String get startOver => 'Бросить забег и начать заново';
  @override
  String viewDidNotStart(Object error) => '3D-вид не запустился: $error';
  @override
  String drawingWithFallback(String backend) =>
      'Рисует $backend: GPU-бэкенд не запустился, поэтому всё медленнее, чем '
      'должно быть. Возможно, выключен Impeller — на iOS и macOS задайте '
      'FLTEnableImpeller = true в Info.plist, на Android — '
      'io.flutter.embedding.android.EnableImpeller в манифесте, на десктопе '
      'запустите с --enable-impeller.';
  @override
  String drawingWithFallbackInBrowser(String backend) =>
      'Рисует $backend: браузер не дал странице WebGPU, поэтому всё '
      'медленнее, чем должно быть. WebGPU есть в свежих Chrome, Edge и '
      'Safari, и только на странице, открытой по HTTPS или с localhost; в '
      'Chrome включён ли он, показывает chrome://gpu.';
  @override
  String get close => 'Закрыть';
  @override
  String get previousStep => 'Предыдущий шаг';
  @override
  String get nextStep => 'Следующий шаг';
  @override
  String get modelDidNotLoad => 'Модель не загрузилась.';
  @override
  String get viewInAr => 'Посмотреть у себя';
}

final class _Delegate extends LocalizationsDelegate<Flutter3dAppLocalizations> {
  const _Delegate([
    this.byLanguage = const <String, Flutter3dAppLocalizations>{},
  ]);

  /// The app's own tables, by language code.
  final Map<String, Flutter3dAppLocalizations> byLanguage;

  @override
  bool isSupported(Locale locale) =>
      byLanguage.containsKey(locale.languageCode) ||
      Flutter3dAppLocalizations.supportedLocales.any(
        (Locale it) => it.languageCode == locale.languageCode,
      );

  @override
  Future<Flutter3dAppLocalizations> load(Locale locale) =>
      SynchronousFuture<Flutter3dAppLocalizations>(
        byLanguage[locale.languageCode] ??
            Flutter3dAppLocalizations.forLocale(locale),
      );

  @override
  bool shouldReload(_Delegate old) => !identical(byLanguage, old.byLanguage);
}
