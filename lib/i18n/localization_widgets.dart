import 'package:flutter/material.dart';
import 'package:flutter/widgets.dart';
import 'dart:async';

import 'translation_service.dart';
import 'app_language.dart';

class LocalizationProvider extends InheritedWidget {
  const LocalizationProvider({
    super.key,
    required super.child,
    required this.translationService,
  });

  final TranslationService translationService;

  static LocalizationProvider? of(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<LocalizationProvider>();
  }

  static TranslationService translationServiceOf(BuildContext context) {
    return of(context)?.translationService ?? TranslationService.instance;
  }

  @override
  bool updateShouldNotify(LocalizationProvider oldWidget) {
    return translationService != oldWidget.translationService;
  }
}

class LocalizedWidget extends StatefulWidget {
  const LocalizedWidget({
    super.key,
    required this.child,
    this.translationService,
  });

  final Widget child;
  final TranslationService? translationService;

  @override
  State<LocalizedWidget> createState() => _LocalizedWidgetState();
}

class _LocalizedWidgetState extends State<LocalizedWidget> {
  late StreamSubscription<AppLanguage> _languageSubscription;

  @override
  void initState() {
    super.initState();
    _languageSubscription = (widget.translationService ?? TranslationService.instance)
        .onLanguageChanged
        .listen((_) {
      if (mounted) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _languageSubscription.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LocalizationProvider(
      translationService: widget.translationService ?? TranslationService.instance,
      child: widget.child,
    );
  }
}

extension BuildContextTranslation on BuildContext {
  TranslationService get tr => LocalizationProvider.translationServiceOf(this);

  String translate(String key, {Map<String, String>? params}) {
    return tr.translate(key, params: params);
  }

  String t(String key, {Map<String, String>? params}) => translate(key, params: params);

  String translatePlural(String key, int count, {Map<String, String>? params}) {
    return tr.translatePlural(key, count, params: params);
  }

  String tp(String key, int count, {Map<String, String>? params}) =>
      translatePlural(key, count, params: params);
}

class LocalizedText extends StatelessWidget {
  const LocalizedText(
    this.translationKey, {
    super.key,
    this.params,
    this.style,
    this.textAlign,
    this.overflow,
    this.maxLines,
  });

  final String translationKey;
  final Map<String, String>? params;
  final TextStyle? style;
  final TextAlign? textAlign;
  final TextOverflow? overflow;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    return Text(
      context.translate(translationKey, params: params),
      style: style,
      textAlign: textAlign,
      overflow: overflow,
      maxLines: maxLines,
    );
  }
}

class LocalizedTextPlural extends StatelessWidget {
  const LocalizedTextPlural(
    this.translationKey,
    this.count, {
    super.key,
    this.params,
    this.style,
    this.textAlign,
    this.overflow,
    this.maxLines,
  });

  final String translationKey;
  final int count;
  final Map<String, String>? params;
  final TextStyle? style;
  final TextAlign? textAlign;
  final TextOverflow? overflow;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    return Text(
      context.translatePlural(translationKey, count, params: params),
      style: style,
      textAlign: textAlign,
      overflow: overflow,
      maxLines: maxLines,
    );
  }
}

class LanguageSelector extends StatelessWidget {
  const LanguageSelector({
    super.key,
    this.showLabels = true,
    this.onLanguageChanged,
  });

  final bool showLabels;
  final ValueChanged<AppLanguage>? onLanguageChanged;

  @override
  Widget build(BuildContext context) {
    final tr = context.tr;
    final languages = tr.getAvailableLanguages();
    final currentLanguage = tr.currentLanguage;

    return DropdownButtonHideUnderline(
      child: DropdownButton<AppLanguage>(
        value: currentLanguage,
        isExpanded: true,
        items: languages.entries.map((entry) {
          final langCode = entry.key;
          final langLabel = entry.value;
          final language = AppLanguage.values.firstWhere((l) => l.code == langCode);
          return DropdownMenuItem<AppLanguage>(
            value: language,
            child: showLabels
                ? Text(langLabel)
                : Text(
                    language.name.toUpperCase(),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
          );
        }).toList(),
        onChanged: (language) {
          if (language != null) {
            tr.setLanguage(language);
            onLanguageChanged?.call(language);
          }
        },
      ),
    );
  }
}

class LocalizedButton extends StatelessWidget {
  const LocalizedButton({
    super.key,
    required this.translationKey,
    this.params,
    required this.onPressed,
    this.style,
    this.child,
  });

  final String translationKey;
  final Map<String, String>? params;
  final VoidCallback? onPressed;
  final ButtonStyle? style;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final label = child ?? LocalizedText(translationKey, params: params);
    return FilledButton(
      onPressed: onPressed,
      style: style,
      child: label,
    );
  }
}

class LocalizedIconButton extends StatelessWidget {
  const LocalizedIconButton({
    super.key,
    required this.translationKey,
    this.params,
    required this.icon,
    required this.onPressed,
    this.tooltipKey,
    this.tooltipParams,
    this.style,
  });

  final String translationKey;
  final Map<String, String>? params;
  final Widget icon;
  final VoidCallback? onPressed;
  final String? tooltipKey;
  final Map<String, String>? tooltipParams;
  final ButtonStyle? style;

  @override
  Widget build(BuildContext context) {
    final tooltip = tooltipKey != null
        ? context.translate(tooltipKey!, params: tooltipParams)
        : null;

    return IconButton(
      onPressed: onPressed,
      icon: icon,
      tooltip: tooltip,
      style: style,
    );
  }
}