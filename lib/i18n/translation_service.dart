import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_language.dart';

class TranslationService {
  TranslationService._internal();

  static final TranslationService instance = TranslationService._internal();

  static const String _translationsPath = 'assets/translations/';
  static const List<String> _supportedLanguages = [
    'en',
    'tr',
    'es',
    'de',
    'ru',
    'fr',
  ];

  final Map<String, Map<String, dynamic>> _translations = {};
  final Map<String, String> _flattenedTranslations = {};
  final Map<String, String> _englishValueToKey = {};

  AppLanguage _currentLanguage = AppLanguage.english;
  bool _isInitialized = false;
  bool _explicitLanguageSet = false;

  AppLanguage get currentLanguage => _currentLanguage;
  String get currentLanguageCode => _currentLanguage.code;
  bool get isInitialized => _isInitialized;

  StreamController<AppLanguage>? _languageChangeController;
  Stream<AppLanguage> get onLanguageChanged =>
      _languageChangeController?.stream ?? const Stream.empty();

  Future<void> initialize() async {
    if (_isInitialized) return;

    _languageChangeController ??= StreamController<AppLanguage>.broadcast();

    if (!_explicitLanguageSet) {
      await loadSavedLanguage();
    }

    // Load active language and English immediately
    await _loadTranslationForLanguage(_currentLanguage.code);
    if (_currentLanguage.code != 'en') {
      await _loadTranslationForLanguage('en');
    }
    _flattenTranslations();
    _isInitialized = true;

    // Load remaining languages in background lazily
    unawaited(_loadRemainingTranslations());
  }

  Future<void> _loadTranslationForLanguage(String langCode) async {
    if (_translations.containsKey(langCode)) return;
    try {
      final jsonString = await rootBundle.loadString(
        '$_translationsPath$langCode.json',
      );
      final Map<String, dynamic> data =
          jsonDecode(jsonString) as Map<String, dynamic>;
      _translations[langCode] = data;
    } catch (e) {
      debugPrint('Failed to load translation for $langCode: $e');
      if (langCode == 'en') {
        _translations[langCode] = {};
      }
    }
  }

  Future<void> _loadRemainingTranslations() async {
    for (final langCode in _supportedLanguages) {
      if (!_translations.containsKey(langCode)) {
        await _loadTranslationForLanguage(langCode);
        _flattenTranslations();
      }
    }
  }

  void _flattenTranslations() {
    for (final entry in _translations.entries) {
      final langCode = entry.key;
      final data = entry.value;
      _flattenMap(data, '', langCode);
    }
  }

  void _flattenMap(Map<String, dynamic> map, String prefix, String langCode) {
    for (final entry in map.entries) {
      final key = prefix.isEmpty ? entry.key : '$prefix.${entry.key}';
      if (entry.value is Map<String, dynamic>) {
        _flattenMap(entry.value as Map<String, dynamic>, key, langCode);
      } else if (entry.value is String) {
        final val = entry.value as String;
        _flattenedTranslations['$langCode.$key'] = val;
        if (langCode == 'en') {
          _englishValueToKey[val] = key;
          _englishValueToKey[val.toLowerCase()] = key;
        }
      }
    }
  }

  Future<void> setLanguage(AppLanguage language) async {
    _explicitLanguageSet = true;
    _currentLanguage = language;

    // Save to SharedPreferences
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('app_language', language.code);
    } catch (e) {
      debugPrint('Failed to save language preference: $e');
    }

    _languageChangeController?.add(language);
  }

  Future<void> loadSavedLanguage() async {
    if (_explicitLanguageSet) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedLanguageCode = prefs.getString('app_language');
      if (savedLanguageCode != null && savedLanguageCode.isNotEmpty) {
        _currentLanguage = AppLanguageExtension.fromCode(savedLanguageCode);
      } else {
        _currentLanguage = deviceDefaultLanguage();
      }
    } catch (e) {
      debugPrint('Failed to load language preference: $e');
    }
  }

  String translateForLanguage(
    AppLanguage language,
    String key, {
    Map<String, String>? params,
  }) {
    final langCode = language.code;
    final translationKey = '$langCode.$key';

    String? result = _flattenedTranslations[translationKey];
    if (result == null) {
      final reverseKey =
          _englishValueToKey[key] ?? _englishValueToKey[key.toLowerCase()];
      if (reverseKey != null) {
        result = _flattenedTranslations['$langCode.$reverseKey'];
      }
    }
    result ??= _flattenedTranslations['en.$key'] ?? key;

    if (params != null) {
      params.forEach((paramKey, paramValue) {
        result = result!.replaceAll('{{$paramKey}}', paramValue);
      });
    }
    return result!;
  }

  String translate(String key, {Map<String, String>? params}) {
    final langCode = _currentLanguage.code;
    final translationKey = '$langCode.$key';

    String? result = _flattenedTranslations[translationKey];
    if (result == null) {
      final reverseKey =
          _englishValueToKey[key] ?? _englishValueToKey[key.toLowerCase()];
      if (reverseKey != null) {
        result = _flattenedTranslations['$langCode.$reverseKey'];
      }
    }
    result ??= _flattenedTranslations['en.$key'] ?? key;

    if (params != null) {
      params.forEach((paramKey, paramValue) {
        result = result!.replaceAll('{{$paramKey}}', paramValue);
      });
    }

    return result!;
  }

  String translatePlural(String key, int count, {Map<String, String>? params}) {
    final langCode = _currentLanguage.code;
    String pluralKey;

    if (_currentLanguage == AppLanguage.russian) {
      pluralKey = _getRussianPluralKey(count);
    } else {
      pluralKey = count == 1 ? 'one' : 'other';
    }

    final fullKey = '$key.$pluralKey';
    String result =
        _flattenedTranslations['$langCode.plural.$fullKey'] ??
        _flattenedTranslations['en.plural.$fullKey'] ??
        key;

    final allParams = <String, String>{'count': count.toString()};
    if (params != null) {
      allParams.addAll(params);
    }

    allParams.forEach((paramKey, paramValue) {
      result = result.replaceAll('{{$paramKey}}', paramValue);
    });

    return result;
  }

  String _getRussianPluralKey(int count) {
    final mod10 = count % 10;
    final mod100 = count % 100;

    if (mod10 == 1 && mod100 != 11) {
      return 'one';
    } else if (mod10 >= 2 && mod10 <= 4 && (mod100 < 10 || mod100 >= 20)) {
      return 'few';
    } else {
      return 'many';
    }
  }

  String t(String key, {Map<String, String>? params}) =>
      translate(key, params: params);

  String tp(String key, int count, {Map<String, String>? params}) =>
      translatePlural(key, count, params: params);

  List<String> getSupportedLanguages() =>
      List.unmodifiable(_supportedLanguages);

  Map<String, String> getAvailableLanguages() {
    final Map<String, String> languages = {};
    for (final lang in AppLanguage.values) {
      languages[lang.code] = lang.label;
    }
    return languages;
  }

  void dispose() {
    _languageChangeController?.close();
    _languageChangeController = null;
  }
}

extension TranslationExtension on String {
  String tr({Map<String, String>? params}) {
    return TranslationService.instance.translate(this, params: params);
  }

  String trp(int count, {Map<String, String>? params}) {
    return TranslationService.instance.translatePlural(
      this,
      count,
      params: params,
    );
  }
}
