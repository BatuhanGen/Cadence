import 'package:flutter/widgets.dart';

enum AppLanguage { english, turkish, spanish, german, russian, french }

extension AppLanguageExtension on AppLanguage {
  String get code {
    switch (this) {
      case AppLanguage.turkish:
        return 'tr';
      case AppLanguage.spanish:
        return 'es';
      case AppLanguage.german:
        return 'de';
      case AppLanguage.russian:
        return 'ru';
      case AppLanguage.french:
        return 'fr';
      case AppLanguage.english:
        return 'en';
    }
  }

  String get label {
    switch (this) {
      case AppLanguage.english:
        return 'English';
      case AppLanguage.turkish:
        return 'Türkçe';
      case AppLanguage.spanish:
        return 'Español';
      case AppLanguage.german:
        return 'Deutsch';
      case AppLanguage.russian:
        return 'Русский';
      case AppLanguage.french:
        return 'Français';
    }
  }

  static AppLanguage fromCode(String code) {
    final clean = code.toLowerCase().trim();
    if (clean.startsWith('tr') || clean.contains('turkish')) {
      return AppLanguage.turkish;
    } else if (clean.startsWith('es') || clean.contains('spanish')) {
      return AppLanguage.spanish;
    } else if (clean.startsWith('de') || clean.contains('german')) {
      return AppLanguage.german;
    } else if (clean.startsWith('ru') || clean.contains('russian')) {
      return AppLanguage.russian;
    } else if (clean.startsWith('fr') || clean.contains('french')) {
      return AppLanguage.french;
    } else {
      return AppLanguage.english;
    }
  }
}

AppLanguage deviceDefaultLanguage() {
  try {
    final locale = WidgetsBinding.instance.platformDispatcher.locale;
    final code = locale.languageCode.toLowerCase();
    return AppLanguageExtension.fromCode(code);
  } catch (_) {
    return AppLanguage.english;
  }
}