import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cadence/i18n.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Language Tests', () {
    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      await TranslationService.instance.initialize();
    });

    test('Turkish language uses Turkish labels for core UI strings', () async {
      final tr = TranslationService.instance;
      await tr.setLanguage(AppLanguage.turkish);

      expect(tr.translate('common.save'), equals('Kaydet'));
      expect(tr.translate('common.cancel'), equals('İptal'));
      expect(tr.translate('common.delete'), equals('Sil'));
    });

    test('Spanish language uses Spanish labels', () async {
      final tr = TranslationService.instance;
      await tr.setLanguage(AppLanguage.spanish);

      expect(tr.translate('common.save'), equals('Guardar'));
      expect(tr.translate('common.cancel'), equals('Cancelar'));
      expect(tr.translate('common.delete'), equals('Eliminar'));
    });

    test('German language uses German labels', () async {
      final tr = TranslationService.instance;
      await tr.setLanguage(AppLanguage.german);

      expect(tr.translate('common.save'), equals('Speichern'));
      expect(tr.translate('common.cancel'), equals('Abbrechen'));
      expect(tr.translate('common.delete'), equals('Löschen'));
    });

    test('Russian language uses Russian labels', () async {
      final tr = TranslationService.instance;
      await tr.setLanguage(AppLanguage.russian);

      expect(tr.translate('common.save'), equals('Сохранить'));
      expect(tr.translate('common.cancel'), equals('Отмена'));
      expect(tr.translate('common.delete'), equals('Удалить'));
    });

    test('French language uses French labels', () async {
      final tr = TranslationService.instance;
      await tr.setLanguage(AppLanguage.french);

      expect(tr.translate('common.save'), equals('Enregistrer'));
      expect(tr.translate('common.cancel'), equals('Annuler'));
      expect(tr.translate('common.delete'), equals('Supprimer'));
    });

    test('English language uses English labels as fallback', () async {
      final tr = TranslationService.instance;
      await tr.setLanguage(AppLanguage.english);

      expect(tr.translate('common.save'), equals('Save'));
      expect(tr.translate('common.cancel'), equals('Cancel'));
      expect(tr.translate('common.delete'), equals('Delete'));
    });

    test('Pluralization works for Turkish (no plural forms)', () async {
      final tr = TranslationService.instance;
      await tr.setLanguage(AppLanguage.turkish);

      expect(tr.translatePlural('day', 1), equals('1 gün'));
      expect(tr.translatePlural('day', 5), equals('5 gün'));
    });

    test('Pluralization works for Russian (complex plural rules)', () async {
      final tr = TranslationService.instance;
      await tr.setLanguage(AppLanguage.russian);

      expect(tr.translatePlural('day', 1), equals('1 день'));
      expect(tr.translatePlural('day', 2), equals('2 дня'));
      expect(tr.translatePlural('day', 5), equals('5 дней'));
    });

    test('Pluralization works for English (simple plural)', () async {
      final tr = TranslationService.instance;
      await tr.setLanguage(AppLanguage.english);

      expect(tr.translatePlural('day', 1), equals('1 day'));
      expect(tr.translatePlural('day', 5), equals('5 days'));
    });

    test('Interpolation works correctly', () async {
      final tr = TranslationService.instance;
      await tr.setLanguage(AppLanguage.english);

      expect(tr.translate('today.waterGoal', params: {'goal': '2'}), equals('Goal: 2L'));
      expect(tr.translate('today.waterProgress', params: {'current': '3', 'goal': '8'}), equals('3 / 8 glasses'));
    });
  });
}