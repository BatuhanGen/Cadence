import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hive/hive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:home_widget/home_widget.dart';
import 'package:open_filex/open_filex.dart';
import 'package:android_intent_plus/android_intent.dart';
import 'package:android_intent_plus/flag.dart';
import 'package:image_picker/image_picker.dart';

import 'package:cadence/widgets/water_cup_widget.dart';
import 'package:cadence/i18n.dart';
export 'package:cadence/widgets/water_cup_widget.dart';

const MethodChannel _folderChannel = MethodChannel(
  'com.example.cadence/folder',
);
const String storageKey = 'cadence_state_v2';
const String themeStorageKey = 'cadence_theme_mode';
const String hiveBoxName = 'cadence';
const String legacyStorageKey = 'habittree_state_v2';
const String legacyThemeStorageKey = 'habittree_theme_mode';
const String legacyHiveBoxName = 'habittree';
const String hiveAlarmsKey = 'alarms';
const String hiveTasksKey = 'tasks';
const String hiveLaunchStateKey = 'last_launch';
const String scoredDatesKey = 'scored_dates';
const String pendingScoreDatesKey = 'pending_score_dates';
const String scoredHabitEventsKey = 'scored_habit_events';
const String scoredHydrationDatesKey = 'scored_hydration_dates';
const List<int> spacedDays = [1, 3, 7, 14, 28];
const double glassLiters = 0.25;
const Color kWarmOffWhite = Color(0xFFF8F9FA);

SharedPreferences? _cachedPrefs;

Future<SharedPreferences> getPrefs() async {
  _cachedPrefs ??= await SharedPreferences.getInstance();
  return _cachedPrefs!;
}

Future<void> migrateLegacyPreferences(SharedPreferences preferences) async {
  if (!preferences.containsKey(storageKey)) {
    final legacyState = preferences.getString(legacyStorageKey);
    if (legacyState != null) {
      await preferences.setString(storageKey, legacyState);
    }
  }

  if (!preferences.containsKey(themeStorageKey)) {
    final legacyTheme = preferences.getString(legacyThemeStorageKey);
    if (legacyTheme != null) {
      await preferences.setString(themeStorageKey, legacyTheme);
    }
  }
}

const Color kTransformativeTeal = Color(0xFF008080);
const Color kPatinaBlue = Color(0xFF4B9CD3);
const Color kCharcoal = Color(0xFF1A1A1B);
const Color kSoftGray = Color(0xFF6B7280);

enum _AttachmentSource { file, folder }

const List<String> kReviewAttachmentExtensions = <String>[
  'pdf',
  'doc',
  'docx',
  'xls',
  'xlsx',
  'ppt',
  'pptx',
  'txt',
  'csv',
  'json',
  'zip',
  'jpg',
  'jpeg',
  'png',
  'gif',
  'webp',
  'mp4',
  'mov',
  'mp3',
  'wav',
];

class _PickedAttachment {
  const _PickedAttachment({required this.path, required this.name});

  final String path;
  final String name;
}

String _fileExtension(String path) {
  final dotIndex = path.lastIndexOf('.');
  if (dotIndex == -1 || dotIndex == path.length - 1) {
    return '.jpg';
  }
  final extension = path.substring(dotIndex);
  return extension.length <= 6 ? extension : '.jpg';
}

String _fileNameFromPath(String path) {
  if (path.isEmpty) {
    return 'Attachment';
  }
  final normalizedPath = path
      .replaceAll('\\', '/')
      .replaceFirst(RegExp(r'/+$'), '');
  if (normalizedPath.isEmpty) {
    return 'Attachment';
  }
  final lastSegment = normalizedPath.split('/').last;
  return lastSegment.isEmpty ? 'Attachment' : lastSegment;
}

String _mimeTypeFromPath(String path) {
  final extension = _fileExtension(path).toLowerCase();
  switch (extension) {
    case '.jpg':
    case '.jpeg':
      return 'image/jpeg';
    case '.png':
      return 'image/png';
    case '.gif':
      return 'image/gif';
    case '.webp':
      return 'image/webp';
    case '.mp4':
      return 'video/mp4';
    case '.mov':
      return 'video/quicktime';
    case '.mp3':
      return 'audio/mpeg';
    case '.wav':
      return 'audio/wav';
    case '.pdf':
      return 'application/pdf';
    case '.doc':
      return 'application/msword';
    case '.docx':
      return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
    case '.xls':
      return 'application/vnd.ms-excel';
    case '.xlsx':
      return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
    case '.ppt':
      return 'application/vnd.ms-powerpoint';
    case '.pptx':
      return 'application/vnd.openxmlformats-officedocument.presentationml.presentation';
    case '.txt':
      return 'text/plain';
    case '.csv':
      return 'text/csv';
    case '.json':
      return 'application/json';
    case '.zip':
      return 'application/zip';
    case '.apk':
      return 'application/vnd.android.package-archive';
    default:
      return '*/*';
  }
}

String _sanitizeAttachmentName(String rawName) {
  final trimmed = rawName.trim();
  if (trimmed.isEmpty) {
    return 'attachment';
  }
  return trimmed.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_');
}

Future<String> _storePickedAttachmentFile(PlatformFile file) async {
  final documentsDirectory = await getApplicationDocumentsDirectory();
  final attachmentsRoot = Directory(
    p.join(documentsDirectory.path, 'review_attachments'),
  );
  await attachmentsRoot.create(recursive: true);

  final importDirectory = Directory(
    p.join(
      attachmentsRoot.path,
      DateTime.now().millisecondsSinceEpoch.toString(),
    ),
  );
  await importDirectory.create(recursive: true);

  final fallbackExtension = p.extension(file.name);
  final targetName = _sanitizeAttachmentName(
    file.name.trim().isNotEmpty
        ? file.name
        : 'attachment${fallbackExtension.isNotEmpty ? fallbackExtension : ''}',
  );
  final storedFile = File(p.join(importDirectory.path, targetName));

  if (file.path != null && file.path!.isNotEmpty) {
    await File(file.path!).copy(storedFile.path);
    return storedFile.path;
  }

  if (file.bytes == null) {
    throw const FileSystemException('missing_file_data');
  }

  await storedFile.writeAsBytes(file.bytes!, flush: true);
  return storedFile.path;
}

Future<_PickedAttachment?> _pickReviewAttachment(
  _AttachmentSource source,
) async {
  if (source == _AttachmentSource.folder) {
    final selectedDirectory = await FilePicker.platform.getDirectoryPath();
    if (selectedDirectory == null || selectedDirectory.trim().isEmpty) {
      return null;
    }

    final normalizedDirectory = selectedDirectory.trim();
    if (Platform.isAndroid && normalizedDirectory == Platform.pathSeparator) {
      throw const FileSystemException('protected_directory');
    }

    return _PickedAttachment(
      path: normalizedDirectory,
      name: _fileNameFromPath(normalizedDirectory),
    );
  }

  final result = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: kReviewAttachmentExtensions,
    allowCompression: false,
  );
  if (result == null || result.files.isEmpty) {
    return null;
  }

  final selectedFile = result.files.first;
  final storedPath = await _storePickedAttachmentFile(selectedFile);
  return _PickedAttachment(
    path: storedPath,
    name: selectedFile.name.isNotEmpty
        ? selectedFile.name
        : _fileNameFromPath(storedPath),
  );
}

Future<bool> _openFolderViaPlatformChannel(String path) async {
  try {
    final result = await _folderChannel.invokeMethod<bool>('openFolder', {
      'path': path,
    });
    return result == true;
  } catch (_) {
    return false;
  }
}

Future<void> _openAttachment(
  BuildContext context,
  String path, {
  AppLanguage language = AppLanguage.english,
}) async {
  final attachmentType = FileSystemEntity.typeSync(path, followLinks: false);

  Future<void> showOpenError(String message) async {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          localizedText(AppLanguage.english, en: message, tr: message),
        ),
      ),
    );
  }

  if (attachmentType == FileSystemEntityType.directory) {
    if (Platform.isAndroid) {
      if (await _openFolderViaPlatformChannel(path)) {
        return;
      }

      final flags = <int>[
        Flag.FLAG_ACTIVITY_NEW_TASK,
        Flag.FLAG_GRANT_READ_URI_PERMISSION,
      ];
      final candidateTypes = <String?>[
        'vnd.android.document/directory',
        'resource/folder',
        'inode/directory',
        '*/*',
        null,
      ];

      Future<bool> tryAndroidIntent(String? type, String targetPath) async {
        try {
          final intent = AndroidIntent(
            action: 'android.intent.action.VIEW',
            data: Uri.file(targetPath).toString(),
            type: type,
            flags: flags,
          );
          final canResolve = await intent.canResolveActivity();
          if (canResolve == true) {
            await intent.launchChooser('Open folder');
            return true;
          }
        } catch (_) {
          // continue to next option
        }
        return false;
      }

      for (final type in candidateTypes) {
        if (await tryAndroidIntent(type, path)) {
          return;
        }
      }

      final parentPath = Directory(path).parent.path;
      if (parentPath != path) {
        for (final type in candidateTypes) {
          if (await tryAndroidIntent(type, parentPath)) {
            return;
          }
        }
      }
    }

    for (final type in [
      'vnd.android.document/directory',
      'resource/folder',
      'inode/directory',
      '*/*',
    ]) {
      try {
        final result = await OpenFilex.open(path, type: type);
        if (result.type == ResultType.done) {
          return;
        }
      } catch (_) {
        // try the next type
      }
    }

    await showOpenError(
      'Unable to open folder. Please make sure a file manager app is installed.',
    );
    return;
  }

  final mimeType = _mimeTypeFromPath(path);
  try {
    final result = await OpenFilex.open(path, type: mimeType);
    if (result.type == ResultType.done) {
      return;
    }
  } catch (_) {
    // fallback to Android intent when open_filex doesn't succeed
  }

  if (Platform.isAndroid) {
    final flags = <int>[
      Flag.FLAG_ACTIVITY_NEW_TASK,
      Flag.FLAG_GRANT_READ_URI_PERMISSION,
    ];
    try {
      final intent = AndroidIntent(
        action: 'android.intent.action.VIEW',
        data: Uri.file(path).toString(),
        type: mimeType,
        flags: flags,
      );
      final canResolve = await intent.canResolveActivity();
      if (canResolve == true) {
        await intent.launchChooser('Open attachment');
        return;
      }
    } catch (_) {
      // fallback to error display
    }
  }

  await showOpenError('Unable to open attachment. Path: $path');
}

bool _isRemoteAvatarUrl(String value) {
  return value.startsWith('http://') || value.startsWith('https://');
}

bool _isImageDataUri(String value) {
  return value.startsWith('data:image/');
}

Uint8List? _decodeImageDataUri(String dataUri) {
  final match = RegExp(r'^data:(image/[^;]+);base64,(.+)$').firstMatch(dataUri);
  if (match == null) return null;
  return base64Decode(match.group(2)!);
}

Widget _buildAvatarImage(
  String avatarValue,
  double width,
  double height,
  Widget fallback, {
  BoxFit fit = BoxFit.cover,
}) {
  if (_isRemoteAvatarUrl(avatarValue)) {
    return CachedNetworkImage(
      imageUrl: avatarValue,
      fit: fit,
      width: width,
      height: height,
      placeholder: (context, url) => fallback,
      errorWidget: (context, url, error) => fallback,
    );
  }
  if (_isImageDataUri(avatarValue)) {
    final bytes = _decodeImageDataUri(avatarValue);
    if (bytes != null) {
      return Image.memory(bytes, fit: fit, width: width, height: height);
    }
    return fallback;
  }
  final file = File(avatarValue);
  try {
    return Image.file(file, fit: fit, width: width, height: height);
  } catch (_) {
    return fallback;
  }
}

Future<String?> _localImageFileToDataUri(String localPath) async {
  final file = File(localPath);
  if (!await file.exists()) {
    return null;
  }
  final bytes = await file.readAsBytes();
  final extension = _fileExtension(localPath).toLowerCase();
  final mimeType = extension == '.png'
      ? 'image/png'
      : extension == '.gif'
      ? 'image/gif'
      : extension == '.webp'
      ? 'image/webp'
      : 'image/jpeg';
  return 'data:$mimeType;base64,${base64Encode(bytes)}';
}

Future<String?> _resolveAvatarUrl(String? avatarPath, String userId) async {
  if (avatarPath == null || avatarPath.isEmpty) {
    return null;
  }
  if (_isRemoteAvatarUrl(avatarPath) || _isImageDataUri(avatarPath)) {
    return avatarPath;
  }
  return await _localImageFileToDataUri(avatarPath);
}

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
String? _pendingNotificationPayload;

bool _hiveInitialized = false;

Future<void> _ensureHiveInitialized() async {
  if (!_hiveInitialized) {
    final directory = await getApplicationDocumentsDirectory();
    Hive.init(directory.path);
    _hiveInitialized = true;
  }

  if (!Hive.isBoxOpen(hiveBoxName)) {
    await Hive.openBox(hiveBoxName);
  }

  if (Hive.isBoxOpen(legacyHiveBoxName) ||
      await Hive.boxExists(legacyHiveBoxName)) {
    final legacyBox = Hive.isBoxOpen(legacyHiveBoxName)
        ? Hive.box(legacyHiveBoxName)
        : await Hive.openBox(legacyHiveBoxName);
    final cadenceBox = Hive.box(hiveBoxName);

    for (final key in <String>[hiveAlarmsKey, hiveTasksKey]) {
      if (!cadenceBox.containsKey(key) && legacyBox.containsKey(key)) {
        await cadenceBox.put(key, legacyBox.get(key));
      }
    }

    await legacyBox.close();
  }
}

Future<Box> _openHiveBox() async {
  await _ensureHiveInitialized();
  return Hive.box(hiveBoxName);
}

Future<void> saveAlarmsToHive(List<AlarmItem> alarms) async {
  final box = await _openHiveBox();
  await box.put(hiveAlarmsKey, alarms.map((alarm) => alarm.toJson()).toList());
}

Future<void> saveTasksToHive(List<TaskItem> tasks) async {
  final box = await _openHiveBox();
  await box.put(hiveTasksKey, tasks.map((task) => task.toJson()).toList());
}

Future<List<AlarmItem>> loadAlarmsFromHive() async {
  final box = await _openHiveBox();
  final stored = box.get(hiveAlarmsKey);
  if (stored is List) {
    return stored
        .cast<Map>()
        .map((map) => AlarmItem.fromJson(Map<String, dynamic>.from(map)))
        .toList();
  }
  return [];
}

Future<List<TaskItem>> loadTasksFromHive() async {
  final box = await _openHiveBox();
  final stored = box.get(hiveTasksKey);
  if (stored is List) {
    return stored
        .cast<Map>()
        .map((map) => TaskItem.fromJson(Map<String, dynamic>.from(map)))
        .toList();
  }
  return [];
}

enum AlarmRepeat { once, daily, weekdays, weekends }

class ReminderService {
  ReminderService._();

  static final ReminderService instance = ReminderService._();

  Future<void> init() async {}

  Future<void> initForBackground() async {}

  Future<void> previewAlarmSound(String soundLabel) async {}

  Future<void> showNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
    String? sound,
  }) async {}
}

class AndroidAlarmManager {
  static Future<void> initialize() async {}

  static Future<bool> oneShotAt(
    DateTime scheduledDate,
    int id,
    Future<void> Function(int) callback, {
    bool exact = true,
    bool wakeup = false,
    bool rescheduleOnReboot = false,
    bool allowWhileIdle = false,
  }) async {
    return true;
  }
}

// Top-level helper for compute to parse JSON in a background isolate.
Map<String, dynamic> _parseJson(String raw) {
  return jsonDecode(raw) as Map<String, dynamic>;
}

String _fixUtf8(String text) {
  if (text.isEmpty) return text;
  return text
      .replaceAll('Ä°', 'İ')
      .replaceAll('Ä±', 'ı')
      .replaceAll('Ã¼', 'ü')
      .replaceAll('Ãœ', 'Ü')
      .replaceAll('Ã¶', 'ö')
      .replaceAll('Ã–', 'Ö')
      .replaceAll('Ã§', 'ç')
      .replaceAll('Ã‡', 'Ç')
      .replaceAll('ÅŸ', 'ş')
      .replaceAll('Åž', 'Ş')
      .replaceAll('ÄŸ', 'ğ')
      .replaceAll('ÄĞ', 'Ğ');
}

String localizedText(
  AppLanguage language, {
  required String en,
  required String tr,
  String? es,
  String? de,
  String? ru,
  String? fr,
}) {
  String? specific;
  switch (language) {
    case AppLanguage.turkish:
      specific = tr;
      break;
    case AppLanguage.spanish:
      specific = es;
      break;
    case AppLanguage.german:
      specific = de;
      break;
    case AppLanguage.russian:
      specific = ru;
      break;
    case AppLanguage.french:
      specific = fr;
      break;
    case AppLanguage.english:
      return en;
  }

  if (specific != null && specific.isNotEmpty) {
    return language == AppLanguage.turkish ? _fixUtf8(specific) : specific;
  }

  // Fallback to TranslationService lookup using en as key
  if (TranslationService.instance.isInitialized) {
    final translated = TranslationService.instance.translateForLanguage(
      language,
      en,
    );
    if (translated != en) {
      return translated;
    }
  }

  return language == AppLanguage.turkish ? _fixUtf8(tr) : en;
}

String localizedAlarmRepeat(AppLanguage language, AlarmRepeat repeat) {
  switch (repeat) {
    case AlarmRepeat.once:
      return localizedText(
        language,
        en: 'Once',
        tr: 'Bir kez',
        es: 'Una vez',
        de: 'Einmal',
        ru: 'Один раз',
        fr: 'Une fois',
      );
    case AlarmRepeat.daily:
      return localizedText(
        language,
        en: 'Daily',
        tr: 'Günlük',
        es: 'Diario',
        de: 'Täglich',
        ru: 'Ежедневно',
        fr: 'Quotidien',
      );
    case AlarmRepeat.weekdays:
      return localizedText(
        language,
        en: 'Weekdays',
        tr: 'Hafta içi',
        es: 'Días laborables',
        de: 'Wochentage',
        ru: 'Будни',
        fr: 'Jours ouvrés',
      );
    case AlarmRepeat.weekends:
      return localizedText(
        language,
        en: 'Weekends',
        tr: 'Hafta sonu',
        es: 'Fines de semana',
        de: 'Wochenende',
        ru: 'Выходные',
        fr: 'Week-ends',
      );
  }
}

AlarmRepeat alarmRepeatFromName(String raw) {
  return AlarmRepeat.values.firstWhere(
    (value) => value.name == raw,
    orElse: () => AlarmRepeat.daily,
  );
}

final ValueNotifier<ThemeMode> themeModeNotifier = ValueNotifier<ThemeMode>(
  ThemeMode.light,
);

ThemeData _buildLightTheme() {
  const lightScheme = ColorScheme.light(
    primary: kTransformativeTeal,
    secondary: kPatinaBlue,
    surface: Colors.white,
    onSurface: kCharcoal,
    surfaceVariant: Color(0xFFF4F4F4),
    outline: Color(0xFFBDBDBD),
    background: kWarmOffWhite,
    onBackground: kCharcoal,
    onPrimary: Colors.white,
    onSecondary: Colors.white,
    tertiary: kSoftGray,
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: lightScheme,
    scaffoldBackgroundColor: lightScheme.background,
    appBarTheme: AppBarTheme(
      centerTitle: false,
      elevation: 0,
      backgroundColor: Colors.transparent,
      foregroundColor: lightScheme.onBackground,
      surfaceTintColor: Colors.transparent,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: const Color(0xFFF6F6F6),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: lightScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: lightScheme.outline.withOpacity(0.18)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: const Color(0xFFF4F4F4),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: lightScheme.outline.withOpacity(0.18)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: lightScheme.outline.withOpacity(0.18)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: lightScheme.primary),
      ),
      labelStyle: TextStyle(color: lightScheme.onSurface),
      hintStyle: TextStyle(color: lightScheme.onSurface.withOpacity(0.72)),
    ),
    splashFactory: InkSplash.splashFactory,
    splashColor: lightScheme.onSurface.withOpacity(0.08),
    highlightColor: lightScheme.onSurface.withOpacity(0.04),
    textTheme: Typography.blackMountainView
        .apply(
          bodyColor: lightScheme.onBackground,
          displayColor: lightScheme.onBackground,
        )
        .copyWith(
          titleLarge: TextStyle(
            fontWeight: FontWeight.w900,
            letterSpacing: 0.5,
            color: lightScheme.onBackground,
          ),
          titleMedium: TextStyle(
            fontWeight: FontWeight.w900,
            letterSpacing: 0.5,
            color: lightScheme.onBackground,
          ),
          bodyLarge: TextStyle(
            fontWeight: FontWeight.w400,
            color: lightScheme.onBackground,
          ),
          bodyMedium: TextStyle(
            fontWeight: FontWeight.w400,
            color: lightScheme.onBackground,
          ),
          bodySmall: TextStyle(
            fontWeight: FontWeight.w400,
            color: lightScheme.onBackground,
          ),
        ),
    primaryTextTheme: Typography.blackMountainView.apply(
      bodyColor: lightScheme.onBackground,
      displayColor: lightScheme.onBackground,
    ),
    iconTheme: IconThemeData(color: lightScheme.onSurface),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: lightScheme.primary,
        minimumSize: const Size(0, 50),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        textStyle: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: lightScheme.onPrimary,
        ),
      ).copyWith(splashFactory: InkRipple.splashFactory),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 50),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        side: BorderSide(color: lightScheme.onSurface.withOpacity(0.18)),
        textStyle: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: lightScheme.onSurface,
        ),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: lightScheme.primary,
        minimumSize: const Size(0, 50),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        textStyle: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: lightScheme.onPrimary,
        ),
      ).copyWith(splashFactory: InkRipple.splashFactory),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: lightScheme.surface,
      indicatorColor: lightScheme.primary.withOpacity(0.12),
      labelTextStyle: MaterialStateProperty.all(
        TextStyle(color: lightScheme.onSurface, fontWeight: FontWeight.w700),
      ),
      iconTheme: MaterialStateProperty.resolveWith(
        (states) => IconThemeData(color: lightScheme.onSurface),
      ),
    ),
  );
}

ThemeData _buildDarkTheme() {
  const darkScheme = ColorScheme.dark(
    primary: kTransformativeTeal,
    secondary: kPatinaBlue,
    surface: Color(0xFF121212),
    onSurface: Colors.white,
    surfaceVariant: Color(0xFF1F1F1F),
    outline: Color(0xFF444444),
    background: Color(0xFF0B0B0B),
    onBackground: Colors.white,
    onPrimary: Colors.white,
    onSecondary: Colors.white,
    tertiary: Color(0xFF9CA3AF),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: darkScheme,
    scaffoldBackgroundColor: darkScheme.background,
    canvasColor: darkScheme.background,
    cardColor: darkScheme.surface,
    cardTheme: CardThemeData(
      elevation: 0,
      color: darkScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: darkScheme.outline.withOpacity(0.25)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: const Color(0xFF171717),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
    appBarTheme: AppBarTheme(
      centerTitle: false,
      elevation: 0,
      backgroundColor: Colors.transparent,
      foregroundColor: darkScheme.onBackground,
      surfaceTintColor: Colors.transparent,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: const Color(0xFF161616),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: darkScheme.outline.withOpacity(0.18)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: darkScheme.outline.withOpacity(0.18)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: darkScheme.primary.withOpacity(0.85)),
      ),
      labelStyle: TextStyle(color: darkScheme.onSurface),
      hintStyle: TextStyle(color: darkScheme.onSurface.withOpacity(0.78)),
    ),
    splashFactory: InkSplash.splashFactory,
    splashColor: darkScheme.onSurface.withOpacity(0.12),
    highlightColor: darkScheme.onSurface.withOpacity(0.06),
    textTheme: Typography.whiteMountainView
        .apply(
          bodyColor: darkScheme.onBackground,
          displayColor: darkScheme.onBackground,
        )
        .copyWith(
          titleLarge: TextStyle(
            fontWeight: FontWeight.w900,
            letterSpacing: 0.5,
            color: darkScheme.onBackground,
          ),
          titleMedium: TextStyle(
            fontWeight: FontWeight.w900,
            letterSpacing: 0.5,
            color: darkScheme.onBackground,
          ),
          bodyLarge: TextStyle(
            fontWeight: FontWeight.w400,
            color: darkScheme.onBackground,
          ),
          bodyMedium: TextStyle(
            fontWeight: FontWeight.w400,
            color: darkScheme.onBackground,
          ),
          bodySmall: TextStyle(
            fontWeight: FontWeight.w400,
            color: darkScheme.onBackground,
          ),
        ),
    primaryTextTheme: Typography.whiteMountainView.apply(
      bodyColor: darkScheme.onBackground,
      displayColor: darkScheme.onBackground,
    ),
    iconTheme: IconThemeData(color: darkScheme.onSurface),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: darkScheme.primary,
        minimumSize: const Size(0, 50),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        textStyle: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: darkScheme.onPrimary,
        ),
      ).copyWith(splashFactory: InkRipple.splashFactory),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 50),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        side: BorderSide(color: darkScheme.onSurface.withOpacity(0.18)),
        textStyle: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: darkScheme.onSurface,
        ),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: darkScheme.primary,
        minimumSize: const Size(0, 50),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        textStyle: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: darkScheme.onPrimary,
        ),
      ).copyWith(splashFactory: InkRipple.splashFactory),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: darkScheme.surface,
      indicatorColor: darkScheme.primary.withOpacity(0.12),
      labelTextStyle: MaterialStateProperty.all(
        TextStyle(color: darkScheme.onSurface),
      ),
      iconTheme: MaterialStateProperty.resolveWith(
        (states) => IconThemeData(color: darkScheme.onSurface),
      ),
    ),
  );
}

class _NoGlowScrollBehavior extends MaterialScrollBehavior {
  const _NoGlowScrollBehavior();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return child;
  }
}

@pragma('vm:entry-point')
Future<void> _homeWidgetBackgroundCallback(Uri? uri) async {
  WidgetsFlutterBinding.ensureInitialized();
  ui.DartPluginRegistrant.ensureInitialized();
  if (uri == null || uri.scheme != 'cadence' || uri.host != 'water') return;

  final preferences = await SharedPreferences.getInstance();
  final encoded = preferences.getString(storageKey);
  if (encoded == null) return;

  try {
    final decoded = jsonDecode(encoded);
    if (decoded is! Map<String, dynamic>) return;
    final today = dayKey(DateTime.now());
    final waterByDay = Map<String, dynamic>.from(
      decoded['waterByDay'] as Map? ?? const <String, dynamic>{},
    );
    final current = (waterByDay[today] as num?)?.toInt() ?? 0;
    final next = uri.path == '/remove'
        ? (current - 1).clamp(0, 32).toInt()
        : (current + 1).clamp(0, 32).toInt();
    waterByDay[today] = next;
    decoded['waterByDay'] = waterByDay;
    await preferences.setString(storageKey, jsonEncode(decoded));

    await HomeWidget.saveWidgetData<String>('water_date', today);
    await HomeWidget.saveWidgetData<int>('water_count', next);
    await HomeWidget.updateWidget(
      name: 'WaterAppWidgetProvider',
      androidName: 'WaterAppWidgetProvider',
      qualifiedAndroidName: 'com.example.cadence.WaterAppWidgetProvider',
    );
  } catch (error) {
    debugPrint('Failed to apply water widget action: $error');
  }
}

void main() async {
  final startupSw = Stopwatch()..start();
  debugPrint('[startup] main() begin at ${DateTime.now().toIso8601String()}');
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb && Platform.isAndroid) {
    await HomeWidget.registerInteractivityCallback(
      _homeWidgetBackgroundCallback,
    );
  }
  // Tune image cache for lightning-fast memory & scrolling performance
  PaintingBinding.instance.imageCache.maximumSize = 100;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 50 * 1024 * 1024;

  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      systemNavigationBarColor: Colors.transparent,
      statusBarColor: Colors.transparent,
    ),
  );
  debugPrint(
    '[startup] binding initialized in ${startupSw.elapsedMilliseconds}ms',
  );

  // Non-blocking initialization of translation service
  unawaited(TranslationService.instance.initialize());

  runApp(const LocalizedWidget(child: CadenceApp()));
  debugPrint('[startup] runApp() called in ${startupSw.elapsedMilliseconds}ms');

  unawaited(
    (() async {
      try {
        final preferences = await getPrefs();
        await migrateLegacyPreferences(preferences);
        final savedTheme = preferences.getString(themeStorageKey);
        if (savedTheme == 'dark') {
          themeModeNotifier.value = ThemeMode.dark;
        } else {
          themeModeNotifier.value = ThemeMode.light;
        }
      } catch (error) {
        debugPrint('SharedPreferences init failed: $error');
      }

      debugPrint(
        '[startup] deferred startup complete after ${startupSw.elapsedMilliseconds}ms',
      );
    })(),
  );
}

class CadenceApp extends StatefulWidget {
  const CadenceApp({super.key});

  @override
  State<CadenceApp> createState() => _CadenceAppState();
}

/// Entrypoint mounts the app immediately on frame 1 without delay.
class Entrypoint extends StatelessWidget {
  const Entrypoint({super.key});

  @override
  Widget build(BuildContext context) {
    return const CadenceApp();
  }
}

class _CadenceAppState extends State<CadenceApp> {
  AppData? data;
  bool loading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_pendingNotificationPayload != null) {
        _navigateToNotificationPayload(_pendingNotificationPayload!);
      }
    });
  }

  void _navigateToNotificationPayload(String payload) {
    _pendingNotificationPayload = null;
  }

  @override
  void dispose() {
    // no listener to remove
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeModeNotifier,
      builder: (context, mode, _) {
        return MaterialApp(
          navigatorKey: navigatorKey,
          title: 'Cadence',
          debugShowCheckedModeBanner: false,
          scrollBehavior: const _NoGlowScrollBehavior(),
          themeMode: mode,
          theme: _buildLightTheme(),
          darkTheme: _buildDarkTheme(),
          home: const RootScreen(),
        );
      },
    );
  }
}

class TaskDetailScreen extends StatelessWidget {
  const TaskDetailScreen({super.key, required this.taskId});

  final String taskId;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<TaskItem>>(
      future: loadTasksFromHive(),
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        final tasks = snapshot.data ?? <TaskItem>[];
        final task = tasks.firstWhere(
          (item) => item.id == taskId,
          orElse: () => TaskItem(
            id: taskId,
            title: 'Unknown task',
            scheduledAtIso: '',
            targetMinutes: 0,
            started: false,
            startedAtIso: null,
            completed: false,
            completedAtIso: null,
            soundLabel: 'default',
            notificationIds: const [],
          ),
        );

        return Scaffold(
          appBar: AppBar(title: const Text('Task details')),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  task.title,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Scheduled: ${task.scheduledAtIso.isNotEmpty ? task.scheduledAtIso : '-'}',
                ),
                const SizedBox(height: 10),
                Text('Target minutes: ${task.targetMinutes}'),
                const SizedBox(height: 10),
                Text(
                  'Status: ${task.completed ? 'Completed' : (task.started ? 'Started' : 'Pending')}',
                ),
                const SizedBox(height: 10),
                if (task.notificationIds.isNotEmpty)
                  Text('Notification IDs: ${task.notificationIds.join(', ')}'),
              ],
            ),
          ),
        );
      },
    );
  }
}

class AlarmDetailScreen extends StatelessWidget {
  const AlarmDetailScreen({
    super.key,
    required this.alarmId,
    this.language = AppLanguage.english,
  });

  final String alarmId;
  final AppLanguage language;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<AlarmItem>>(
      future: loadAlarmsFromHive(),
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        final alarms = snapshot.data ?? <AlarmItem>[];
        final alarm = alarms.firstWhere(
          (item) => item.id == alarmId,
          orElse: () => AlarmItem(
            id: alarmId,
            label: 'Unknown alarm',
            hour: 0,
            minute: 0,
            repeat: AlarmRepeat.once.name,
            enabled: false,
            soundLabel: 'default',
            notificationIds: const [],
          ),
        );

        return Scaffold(
          appBar: AppBar(
            title: Text(
              localizedText(
                language,
                en: 'Alarm details',
                tr: 'Alarm detaylarÄ±',
              ),
            ),
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  alarm.label,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '${localizedText(language, en: 'Time', tr: 'Saat')}: ${timeLabel(alarm.hour, alarm.minute)}',
                ),
                const SizedBox(height: 10),
                Text(
                  '${localizedText(language, en: 'Repeat', tr: 'Tekrar')}: ${localizedAlarmRepeat(language, alarmRepeatFromName(alarm.repeat))}',
                ),
                const SizedBox(height: 10),
                Text(
                  '${localizedText(language, en: 'Enabled', tr: 'Etkin')}: ${localizedText(language, en: alarm.enabled ? 'Yes' : 'No', tr: alarm.enabled ? 'Evet' : 'HayÄ±r')}',
                ),
                const SizedBox(height: 10),
                if (alarm.notificationIds.isNotEmpty)
                  Text(
                    '${localizedText(language, en: 'Notification IDs', tr: 'Bildirim kimlikleri')}: ${alarm.notificationIds.join(', ')}',
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class OnboardingData {
  final String name;
  final String email;
  final String focus;
  final String planStyle;
  final int dailyMinutes;
  final AppLanguage language;
  final String? avatarPath;
  final int age;
  final double height;
  final double weight;

  const OnboardingData({
    required this.name,
    required this.email,
    required this.focus,
    required this.planStyle,
    required this.dailyMinutes,
    this.language = AppLanguage.english,
    this.avatarPath,
    this.age = 25,
    this.height = 175.0,
    this.weight = 70.0,
  });

  factory OnboardingData.fromJson(Map<String, dynamic> json) {
    return OnboardingData(
      name: (json['name'] ?? 'User').toString(),
      email: (json['email'] ?? '').toString(),
      focus: (json['focus'] ?? 'Discipline').toString(),
      planStyle: (json['planStyle'] ?? 'Balanced').toString(),
      dailyMinutes: (json['dailyMinutes'] as num?)?.toInt() ?? 30,
      language: json['language'] == null
          ? AppLanguage.english
          : AppLanguageExtension.fromCode(json['language'].toString()),
      avatarPath: json['avatarPath']?.toString(),
      age: (json['age'] as num?)?.toInt() ?? 25,
      height: (json['height'] as num?)?.toDouble() ?? 175.0,
      weight: (json['weight'] as num?)?.toDouble() ?? 70.0,
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'email': email,
    'focus': focus,
    'planStyle': planStyle,
    'dailyMinutes': dailyMinutes,
    'language': language.code,
    'avatarPath': avatarPath,
    'age': age,
    'height': height,
    'weight': weight,
  };

  OnboardingData copyWith({
    String? name,
    String? email,
    String? focus,
    String? planStyle,
    int? dailyMinutes,
    AppLanguage? language,
    String? avatarPath,
    int? age,
    double? height,
    double? weight,
  }) {
    return OnboardingData(
      name: name ?? this.name,
      email: email ?? this.email,
      focus: focus ?? this.focus,
      planStyle: planStyle ?? this.planStyle,
      dailyMinutes: dailyMinutes ?? this.dailyMinutes,
      language: language ?? this.language,
      avatarPath: avatarPath ?? this.avatarPath,
      age: age ?? this.age,
      height: height ?? this.height,
      weight: weight ?? this.weight,
    );
  }
}

class ReviewItem {
  final String id;
  final String title;
  final String category;
  final int stageIndex;
  final String nextReviewAt;
  final List<int> intervalDays;
  final List<int> notificationIds;
  final bool alarmEnabled;
  final int? alarmHour;
  final int? alarmMinute;
  final String alarmSoundLabel;
  final int missedCount;
  final double masteryLevel;
  final String? attachmentPath;

  const ReviewItem({
    required this.id,
    required this.title,
    this.category = 'General',
    required this.stageIndex,
    required this.nextReviewAt,
    required this.intervalDays,
    required this.notificationIds,
    this.alarmEnabled = true,
    this.alarmHour,
    this.alarmMinute,
    this.alarmSoundLabel = 'default',
    this.missedCount = 0,
    this.masteryLevel = 0.0,
    this.attachmentPath,
  });

  factory ReviewItem.fromJson(Map<String, dynamic> json) {
    final parsedIntervalDays = ((json['intervalDays'] ?? []) as List)
        .map((value) => (value as num).toInt())
        .where((value) => value > 0)
        .toList();
    final alarmHour = (json['alarmHour'] as num?)?.toInt();
    final alarmMinute = (json['alarmMinute'] as num?)?.toInt();
    final rawSoundLabel = (json['alarmSoundLabel'] ?? alarmSoundLabels.first)
        .toString();
    final alarmSoundLabel = alarmSoundLabels.contains(rawSoundLabel)
        ? rawSoundLabel
        : alarmSoundLabels.first;
    return ReviewItem(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      category: (json['category'] ?? 'General').toString(),
      stageIndex: (json['stageIndex'] as num?)?.toInt() ?? 0,
      nextReviewAt: (json['nextReviewAt'] ?? DateTime.now().toIso8601String())
          .toString(),
      intervalDays: parsedIntervalDays.isNotEmpty
          ? parsedIntervalDays
          : spacedDays,
      notificationIds: ((json['notificationIds'] ?? []) as List)
          .map((value) => (value as num).toInt())
          .toList(),
      alarmEnabled:
          json['alarmEnabled'] as bool? ??
          (alarmHour != null || alarmMinute != null),
      alarmHour: alarmHour,
      alarmMinute: alarmMinute,
      alarmSoundLabel: alarmSoundLabel,
      missedCount: (json['missedCount'] as num?)?.toInt() ?? 0,
      masteryLevel: (json['masteryLevel'] as num?)?.toDouble() ?? 0.0,
      attachmentPath: json['attachmentPath']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'category': category,
    'stageIndex': stageIndex,
    'nextReviewAt': nextReviewAt,
    'intervalDays': intervalDays,
    'notificationIds': notificationIds,
    'alarmEnabled': alarmEnabled,
    'alarmHour': alarmHour,
    'alarmMinute': alarmMinute,
    'alarmSoundLabel': alarmSoundLabel,
    'missedCount': missedCount,
    'masteryLevel': masteryLevel,
    'attachmentPath': attachmentPath,
  };

  ReviewItem copyWith({
    String? id,
    String? title,
    String? category,
    int? stageIndex,
    String? nextReviewAt,
    List<int>? intervalDays,
    List<int>? notificationIds,
    bool? alarmEnabled,
    int? alarmHour,
    int? alarmMinute,
    String? alarmSoundLabel,
    int? missedCount,
    double? masteryLevel,
    String? attachmentPath,
  }) {
    return ReviewItem(
      id: id ?? this.id,
      title: title ?? this.title,
      category: category ?? this.category,
      stageIndex: stageIndex ?? this.stageIndex,
      nextReviewAt: nextReviewAt ?? this.nextReviewAt,
      intervalDays: intervalDays ?? this.intervalDays,
      notificationIds: notificationIds ?? this.notificationIds,
      alarmEnabled: alarmEnabled ?? this.alarmEnabled,
      alarmHour: alarmHour ?? this.alarmHour,
      alarmMinute: alarmMinute ?? this.alarmMinute,
      alarmSoundLabel: alarmSoundLabel ?? this.alarmSoundLabel,
      missedCount: missedCount ?? this.missedCount,
      masteryLevel: masteryLevel ?? this.masteryLevel,
      attachmentPath: attachmentPath ?? this.attachmentPath,
    );
  }
}

class HabitItem {
  final String id;
  final String name;
  final List<String> completedDays;
  final int targetMinutes;
  final bool alarmEnabled;
  final int? alarmHour;
  final int? alarmMinute;
  final String alarmSoundLabel;
  final List<int> notificationIds;

  String get title => name;

  TimeOfDay get scheduledTime =>
      TimeOfDay(hour: alarmHour ?? 0, minute: alarmMinute ?? 0);

  const HabitItem({
    required this.id,
    required this.name,
    required this.completedDays,
    this.targetMinutes = 0,
    this.alarmEnabled = false,
    this.alarmHour,
    this.alarmMinute,
    this.alarmSoundLabel = 'default',
    this.notificationIds = const [],
  });

  factory HabitItem.fromJson(Map<String, dynamic> json) {
    return HabitItem(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      completedDays: ((json['completedDays'] ?? []) as List)
          .map((value) => value.toString())
          .toList(),
      targetMinutes: (json['targetMinutes'] as num?)?.toInt() ?? 0,
      alarmEnabled: json['alarmEnabled'] as bool? ?? false,
      alarmHour: (json['alarmHour'] as num?)?.toInt(),
      alarmMinute: (json['alarmMinute'] as num?)?.toInt(),
      alarmSoundLabel: (json['alarmSoundLabel'] ?? 'default').toString(),
      notificationIds: ((json['notificationIds'] ?? []) as List)
          .map((value) => (value as num).toInt())
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'completedDays': completedDays,
    'targetMinutes': targetMinutes,
    'alarmEnabled': alarmEnabled,
    'alarmHour': alarmHour,
    'alarmMinute': alarmMinute,
    'alarmSoundLabel': alarmSoundLabel,
    'notificationIds': notificationIds,
  };
}

class AlarmItem {
  final String id;
  final String label;
  final int hour;
  final int minute;
  final String repeat;
  final bool enabled;
  final String soundLabel;
  final List<int> notificationIds;

  const AlarmItem({
    required this.id,
    required this.label,
    required this.hour,
    required this.minute,
    required this.repeat,
    required this.enabled,
    required this.soundLabel,
    required this.notificationIds,
  });

  factory AlarmItem.fromJson(Map<String, dynamic> json) {
    return AlarmItem(
      id: (json['id'] ?? '').toString(),
      label: (json['label'] ?? '').toString(),
      hour: (json['hour'] as num?)?.toInt() ?? 8,
      minute: (json['minute'] as num?)?.toInt() ?? 0,
      repeat: (json['repeat'] ?? AlarmRepeat.daily.name).toString(),
      enabled: (json['enabled'] as bool?) ?? true,
      soundLabel: (json['soundLabel'] ?? alarmSoundLabels.first).toString(),
      notificationIds: ((json['notificationIds'] ?? []) as List)
          .map((value) => (value as num).toInt())
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'hour': hour,
    'minute': minute,
    'repeat': repeat,
    'enabled': enabled,
    'soundLabel': soundLabel,
    'notificationIds': notificationIds,
  };
}

const List<String> alarmSoundLabels = ['Musical alarm', 'Musical alarm 2'];

enum TaskStatus { pending, inProgress, completed }

class JournalEntry {
  final String id;
  final String dateKey;
  final String content;
  final String mood;
  final String createdAt;

  const JournalEntry({
    required this.id,
    required this.dateKey,
    required this.content,
    this.mood = 'neutral',
    required this.createdAt,
  });

  factory JournalEntry.fromJson(Map<String, dynamic> json) {
    return JournalEntry(
      id: (json['id'] ?? '').toString(),
      dateKey: (json['dateKey'] ?? '').toString(),
      content: (json['content'] ?? '').toString(),
      mood: (json['mood'] ?? 'neutral').toString(),
      createdAt: (json['createdAt'] ?? DateTime.now().toIso8601String())
          .toString(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'dateKey': dateKey,
    'content': content,
    'mood': mood,
    'createdAt': createdAt,
  };
}

class TaskItem {
  final String id;
  final String title;
  final String scheduledAtIso;
  final int targetMinutes;
  final bool started;
  final String? startedAtIso;
  final bool completed;
  final String? completedAtIso;
  final String soundLabel;
  final List<int> notificationIds;

  const TaskItem({
    required this.id,
    required this.title,
    required this.scheduledAtIso,
    required this.targetMinutes,
    required this.started,
    required this.startedAtIso,
    required this.completed,
    required this.completedAtIso,
    required this.soundLabel,
    required this.notificationIds,
  });

  factory TaskItem.fromJson(Map<String, dynamic> json) {
    return TaskItem(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      scheduledAtIso:
          (json['scheduledAtIso'] ?? DateTime.now().toIso8601String())
              .toString(),
      targetMinutes: ((json['targetMinutes'] as num?)?.toInt() ?? 60),
      started: (json['started'] as bool?) ?? false,
      startedAtIso: json['startedAtIso']?.toString(),
      completed: (json['completed'] as bool?) ?? false,
      completedAtIso: json['completedAtIso']?.toString(),
      soundLabel: (json['soundLabel'] ?? alarmSoundLabels.first).toString(),
      notificationIds: ((json['notificationIds'] ?? []) as List)
          .map((value) => (value as num).toInt())
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'scheduledAtIso': scheduledAtIso,
    'targetMinutes': targetMinutes,
    'started': started,
    'startedAtIso': startedAtIso,
    'completed': completed,
    'completedAtIso': completedAtIso,
    'soundLabel': soundLabel,
    'notificationIds': notificationIds,
  };
}

class AppData {
  final OnboardingData? onboarding;
  final List<ReviewItem> reviewItems;
  final List<HabitItem> habits;
  final Map<String, int> waterByDay;
  final Map<String, List<String>> completedHabitTitlesByDay;
  final Map<String, List<String>> completedReviewTitlesByDay;
  final int hydrationGoalLiters;
  final List<AlarmItem> alarms;
  final List<JournalEntry> journalEntries;
  final List<TaskItem> tasks;
  final AppLanguage language;

  const AppData({
    this.onboarding,
    required this.reviewItems,
    required this.habits,
    required this.waterByDay,
    required this.hydrationGoalLiters,
    required this.alarms,
    this.journalEntries = const [],
    this.tasks = const [],
    this.completedHabitTitlesByDay = const <String, List<String>>{},
    this.completedReviewTitlesByDay = const <String, List<String>>{},
    this.language = AppLanguage.english,
  });

  factory AppData.empty() {
    return AppData(
      onboarding: null,
      reviewItems: [],
      habits: [],
      waterByDay: {},
      hydrationGoalLiters: 2,
      alarms: [],
      journalEntries: [],
      tasks: [],
      completedHabitTitlesByDay: <String, List<String>>{},
      completedReviewTitlesByDay: <String, List<String>>{},
    );
  }

  static Map<String, dynamic> _toMap(dynamic value) {
    if (value is Map<String, dynamic>) {
      return value;
    }
    if (value is Map) {
      return Map<String, dynamic>.from(
        value.map((key, value) => MapEntry(key.toString(), value)),
      );
    }
    return <String, dynamic>{};
  }

  static List<dynamic> _toList(dynamic value) {
    if (value is List) {
      return value;
    }
    return <dynamic>[];
  }

  static int _toInt(dynamic value, int fallback) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? fallback;
  }

  static List<String> _toStringList(dynamic value) {
    return _toList(value).map((item) => item.toString()).toList();
  }

  factory AppData.fromJson(Map<String, dynamic> json) {
    return AppData(
      onboarding: json['onboarding'] == null
          ? null
          : OnboardingData.fromJson(_toMap(json['onboarding'])),
      reviewItems: _toList(
        json['reviewItems'],
      ).map((value) => ReviewItem.fromJson(_toMap(value))).toList(),
      habits: _toList(
        json['habits'],
      ).map((value) => HabitItem.fromJson(_toMap(value))).toList(),
      waterByDay: Map<String, int>.from(
        _toMap(json['waterByDay']).map(
          (key, value) => MapEntry(key, _toInt(value, 0).clamp(0, 32).toInt()),
        ),
      ),
      completedHabitTitlesByDay: Map<String, List<String>>.from(
        _toMap(
          json['completedHabitTitlesByDay'],
        ).map((key, value) => MapEntry(key, _toStringList(value))),
      ),
      completedReviewTitlesByDay: Map<String, List<String>>.from(
        _toMap(
          json['completedReviewTitlesByDay'],
        ).map((key, value) => MapEntry(key, _toStringList(value))),
      ),
      hydrationGoalLiters: _toInt(
        json['hydrationGoalLiters'],
        2,
      ).clamp(1, 5).toInt(),
      alarms: _toList(
        json['alarms'],
      ).map((value) => AlarmItem.fromJson(_toMap(value))).toList(),
      journalEntries: _toList(
        json['journalEntries'],
      ).map((value) => JournalEntry.fromJson(_toMap(value))).toList(),
      tasks: _toList(
        json['tasks'],
      ).map((value) => TaskItem.fromJson(_toMap(value))).toList(),
      language: json['language'] == null
          ? AppLanguage.english
          : AppLanguageExtension.fromCode(json['language'].toString()),
    );
  }

  Map<String, dynamic> toJson() => {
    'onboarding': onboarding?.toJson(),
    'reviewItems': reviewItems.map((entry) => entry.toJson()).toList(),
    'habits': habits.map((entry) => entry.toJson()).toList(),
    'waterByDay': waterByDay,
    'completedHabitTitlesByDay': completedHabitTitlesByDay,
    'completedReviewTitlesByDay': completedReviewTitlesByDay,
    'hydrationGoalLiters': hydrationGoalLiters,
    'alarms': alarms.map((entry) => entry.toJson()).toList(),
    'journalEntries': journalEntries.map((entry) => entry.toJson()).toList(),
    'tasks': tasks.map((entry) => entry.toJson()).toList(),
    'language': language.code,
  };

  AppData copyWith({
    OnboardingData? onboarding,
    List<ReviewItem>? reviewItems,
    List<HabitItem>? habits,
    Map<String, int>? waterByDay,
    Map<String, List<String>>? completedHabitTitlesByDay,
    Map<String, List<String>>? completedReviewTitlesByDay,
    int? hydrationGoalLiters,
    List<AlarmItem>? alarms,
    List<JournalEntry>? journalEntries,
    List<TaskItem>? tasks,
    AppLanguage? language,
  }) {
    return AppData(
      onboarding: onboarding ?? this.onboarding,
      reviewItems: reviewItems ?? this.reviewItems,
      habits: habits ?? this.habits,
      waterByDay: waterByDay ?? this.waterByDay,
      completedHabitTitlesByDay:
          completedHabitTitlesByDay ?? this.completedHabitTitlesByDay,
      completedReviewTitlesByDay:
          completedReviewTitlesByDay ?? this.completedReviewTitlesByDay,
      hydrationGoalLiters: hydrationGoalLiters ?? this.hydrationGoalLiters,
      alarms: alarms ?? this.alarms,
      journalEntries: journalEntries ?? this.journalEntries,
      tasks: tasks ?? this.tasks,
      language: language ?? this.language,
    );
  }
}

String dayKey(DateTime value) {
  final month = value.month.toString().padLeft(2, '0');
  final day = value.day.toString().padLeft(2, '0');
  return '${value.year}-$month-$day';
}

String timeLabel(int hour, int minute) {
  final hourText = hour.toString().padLeft(2, '0');
  final minuteText = minute.toString().padLeft(2, '0');
  return '$hourText:$minuteText';
}

String dateLabel(String iso) {
  final date = DateTime.tryParse(iso);
  if (date == null) return '-';
  final day = date.day.toString().padLeft(2, '0');
  final month = date.month.toString().padLeft(2, '0');
  return '$day/$month/${date.year}';
}

String dateTimeLabel(String iso) {
  final date = DateTime.tryParse(iso);
  if (date == null) return '-';
  return '${dateLabel(iso)} ${timeLabel(date.hour, date.minute)}';
}

DateTime scheduleAtMorning(DateTime date) {
  return DateTime(date.year, date.month, date.day, 9);
}

// Notification and alarm scheduling have been removed; timezone setup is intentionally no-op.
void ensureTzInitializedSync() {}

int computeStreak(List<String> completedDays) {
  if (completedDays.isEmpty) {
    return 0;
  }

  final daySet = completedDays.toSet();
  var pointer = DateTime.now();
  var streak = 0;

  while (daySet.contains(dayKey(pointer))) {
    streak += 1;
    pointer = pointer.subtract(const Duration(days: 1));
  }

  return streak;
}

class RootScreen extends StatefulWidget {
  const RootScreen({super.key});

  @override
  State<RootScreen> createState() => _RootScreenState();
}

class _RootScreenState extends State<RootScreen> with WidgetsBindingObserver {
  AppData data = AppData.empty();
  bool loading = true;
  final ValueNotifier<int> _tabIndex = ValueNotifier<int>(0);
  Timer? _notificationSettingsDebounce;
  Timer? _hydrationGoalDebounce;
  Future<void> _saveQueue = Future<void>.value();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    loadAppData();
  }

  @override
  void dispose() {
    _tabIndex.dispose();
    _notificationSettingsDebounce?.cancel();
    _hydrationGoalDebounce?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (!loading) unawaited(_reloadStateAfterWidgetUse());
      unawaited(_syncPendingScores());
      unawaited(_syncReminderSchedules(persistChanges: false));
    }
  }

  Future<void> _reloadStateAfterWidgetUse() async {
    await _saveQueue;
    await loadAppData();
    await _awardHydrationGoalPoints();
    await _awardDailyScoreIfEligible();
  }

  Future<void> _syncHomeWidgets() async {
    if (kIsWeb || !Platform.isAndroid) return;
    final today = dayKey(DateTime.now());
    final journal = todayJournalEntry;
    try {
      await HomeWidget.saveWidgetData<String>('water_card_image', null);
      await HomeWidget.saveWidgetData<String>('journal_card_image', null);
      await HomeWidget.saveWidgetData<String>('water_date', today);
      await HomeWidget.saveWidgetData<int>(
        'water_count',
        data.waterByDay[today] ?? 0,
      );
      await HomeWidget.saveWidgetData<int>('water_goal', data.hydrationGoalLiters);
      await HomeWidget.saveWidgetData<String>(
        'widget_language',
        data.language.code,
      );
      await HomeWidget.saveWidgetData<String>(
        'journal_content',
        journal?.content ?? '',
      );
      await HomeWidget.updateWidget(
        name: 'WaterAppWidgetProvider',
        androidName: 'WaterAppWidgetProvider',
        qualifiedAndroidName: 'com.example.cadence.WaterAppWidgetProvider',
      );
      await HomeWidget.updateWidget(
        name: 'JournalAppWidgetProvider',
        androidName: 'JournalAppWidgetProvider',
        qualifiedAndroidName: 'com.example.cadence.JournalAppWidgetProvider',
      );
    } catch (error) {
      debugPrint('Failed to sync home screen widgets: $error');
    }
  }

  Future<void> _requestHomeWidget(String providerName) async {
    if (kIsWeb || !Platform.isAndroid) return;
    final language = data.language;
    try {
      await WidgetsBinding.instance.endOfFrame;
      await _syncHomeWidgets();
      final supported = await HomeWidget.isRequestPinWidgetSupported();
      if (supported != true) {
        _showWidgetMessage(
          localizedText(
            language,
            en: 'Pinning widgets is not supported by this launcher.',
            tr: 'Bu başlatıcı widget sabitlemeyi desteklemiyor.',
          ),
        );
        return;
      }
      await HomeWidget.requestPinWidget(
        name: providerName,
        androidName: providerName,
        qualifiedAndroidName: 'com.example.cadence.$providerName',
      );
    } catch (error) {
      debugPrint('Failed to request widget pin: $error');
      _showWidgetMessage(
        localizedText(
          language,
          en: 'Could not add the widget. Add it from the home screen widget list.',
          tr: 'Widget eklenemedi. Ana ekran widget listesinden ekleyin.',
        ),
      );
    }
  }

  void _showWidgetMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Widget _buildPremiumBackground(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [scheme.background, scheme.surfaceVariant, scheme.surface],
        ),
      ),
    );
  }

  Future<void> _syncReminderSchedules({bool persistChanges = true}) async {}

  Future<void> loadAppData() async {
    final prefs = await getPrefs();
    await prefs.reload();
    await migrateLegacyPreferences(prefs);
    final raw = prefs.getString(storageKey);
    if (raw != null) {
      try {
        // Fast synchronous jsonDecode for typical payloads (<50KB) to avoid 50ms isolate overhead
        final dynamic parsed = raw.length > 50000
            ? await compute(_parseJson, raw)
            : jsonDecode(raw);
        final loaded = AppData.fromJson(parsed as Map<String, dynamic>);
        setState(() {
          data = loaded.copyWith(
            onboarding:
                loaded.onboarding ??
                const OnboardingData(
                  name: 'User',
                  email: '',
                  focus: 'Discipline',
                  planStyle: 'Balanced',
                  dailyMinutes: 30,
                  language: AppLanguage.english,
                ),
          );
          unawaited(TranslationService.instance.setLanguage(data.language));
        });
      } catch (e) {
        debugPrint('Failed to load app data: $e');
        setState(() {
          data = AppData.empty().copyWith(
            onboarding: const OnboardingData(
              name: 'User',
              email: '',
              focus: 'Discipline',
              planStyle: 'Balanced',
              dailyMinutes: 30,
              language: AppLanguage.english,
            ),
            language: deviceDefaultLanguage(),
          );
        });
      }
    } else {
      setState(() {
        data = AppData.empty().copyWith(
          onboarding: const OnboardingData(
            name: 'User',
            email: '',
            focus: 'Discipline',
            planStyle: 'Balanced',
            dailyMinutes: 30,
            language: AppLanguage.english,
          ),
          language: deviceDefaultLanguage(),
        );
        unawaited(TranslationService.instance.setLanguage(data.language));
      });
    }

    // Schedule reminder sync after first frame to reduce startup jank
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_syncReminderSchedules(persistChanges: true));
    });
    if (!mounted) {
      return;
    }
    setState(() {
      loading = false;
    });
    await _syncHomeWidgets();
  }

  Future<void> saveAppData() async {
    final snapshot = AppData(
      onboarding: data.onboarding,
      reviewItems: List<ReviewItem>.of(data.reviewItems),
      habits: List<HabitItem>.of(data.habits),
      waterByDay: Map<String, int>.of(data.waterByDay),
      hydrationGoalLiters: data.hydrationGoalLiters,
      alarms: List<AlarmItem>.of(data.alarms),
      journalEntries: List<JournalEntry>.of(data.journalEntries),
      tasks: List<TaskItem>.of(data.tasks),
      completedHabitTitlesByDay: data.completedHabitTitlesByDay.map(
        (key, value) => MapEntry(key, List<String>.of(value)),
      ),
      completedReviewTitlesByDay: data.completedReviewTitlesByDay.map(
        (key, value) => MapEntry(key, List<String>.of(value)),
      ),
      language: data.language,
    );

    _saveQueue = _saveQueue.then((_) async {
      try {
        final prefs = await getPrefs();
        final encoded = jsonEncode(snapshot.toJson());
        await prefs.setString(storageKey, encoded);
        await saveAlarmsToHive(snapshot.alarms);
        await saveTasksToHive(snapshot.tasks);
        await _syncHomeWidgets();
      } catch (error) {
        debugPrint('Failed to save app data: $error');
      }
    });
    await _saveQueue;
  }

  Future<void> saveOnboarding(
    OnboardingData onboarding, {
    int? hydrationGoal,
  }) async {
    setState(() {
      data = data.copyWith(
        onboarding: onboarding,
        language: onboarding.language,
        hydrationGoalLiters: hydrationGoal ?? data.hydrationGoalLiters,
      );
    });
    await saveAppData();
  }

  Future<void> saveProfile(OnboardingData onboarding) async {
    // Offline mode: persist profile locally only.
    setState(() {
      data = data.copyWith(
        onboarding: onboarding,
        language: onboarding.language,
      );
    });
    await saveAppData();

    final avatarUrl = await _resolveAvatarUrl(
      onboarding.avatarPath,
      _userDocId(onboarding.email),
    );
    final String? avatarPathToSave =
        avatarUrl ??
        (_isRemoteAvatarUrl(onboarding.avatarPath ?? '') ||
                _isImageDataUri(onboarding.avatarPath ?? '')
            ? onboarding.avatarPath
            : null);

    if (avatarPathToSave != null) {
      setState(() {
        data = data.copyWith(
          onboarding:
              data.onboarding?.copyWith(avatarPath: avatarPathToSave) ??
              onboarding.copyWith(avatarPath: avatarPathToSave),
        );
      });
      await saveAppData();
    }

    await _syncPendingScores();
    await _awardDailyScoreIfEligible();
  }

  // ignore: unused_element
  Future<String?> _authenticateWithEmail(
    String email,
    String password,
    String? username, {
    required bool isRegister,
  }) async {
    // Offline mode: perform local-only onboarding for register, and
    // local email match for sign-in.
    final normalizedEmail = email.trim().toLowerCase();
    if (normalizedEmail.isEmpty || !normalizedEmail.contains('@')) {
      return localizedText(
        AppLanguage.english,
        en: 'Please enter a valid email address.',
        tr: 'LÃ¼tfen geÃ§erli bir e-posta adresi girin.',
      );
    }

    if (isRegister) {
      final name = (username?.isNotEmpty ?? false)
          ? username!
          : normalizedEmail.split('@').first;
      await saveOnboarding(
        OnboardingData(
          name: name,
          email: normalizedEmail,
          focus: 'Discipline',
          planStyle: 'Balanced',
          dailyMinutes: 30,
          language: deviceDefaultLanguage(),
          avatarPath: null,
        ),
      );
      return null;
    }

    // Sign-in: accept if local onboarding email matches.
    if (data.onboarding != null &&
        data.onboarding!.email.trim().toLowerCase() == normalizedEmail) {
      return null;
    }
    return localizedText(
      AppLanguage.english,
      en: 'No local account found for this email. Please register.',
      tr: 'Bu e-posta iÃ§in yerel hesap bulunamadÄ±. LÃ¼tfen kaydolun.',
    );
  }

  String _userDocId(String name) {
    return name.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '_');
  }

  Future<Set<String>> _loadStringSet(String key) async {
    final prefs = await getPrefs();
    return prefs.getStringList(key)?.toSet() ?? <String>{};
  }

  Future<void> _saveStringSet(String key, Set<String> values) async {
    final prefs = await getPrefs();
    await prefs.setStringList(key, values.toList());
  }

  Map<String, List<String>> _addCompletedTitleToDayMap(
    Map<String, List<String>> source,
    String completedDayKey,
    String title,
  ) {
    final normalizedTitle = title.trim();
    if (completedDayKey.isEmpty || normalizedTitle.isEmpty) {
      return source;
    }

    final currentEntries = source[completedDayKey] ?? const <String>[];
    if (currentEntries.contains(normalizedTitle)) {
      return source;
    }

    final updatedMap = Map<String, List<String>>.from(source);
    updatedMap[completedDayKey] = <String>[...currentEntries, normalizedTitle];
    return updatedMap;
  }

  Map<String, List<String>> _removeCompletedTitleFromDayMap(
    Map<String, List<String>> source,
    String completedDayKey,
    String title,
  ) {
    final normalizedTitle = title.trim();
    final currentEntries = source[completedDayKey];
    if (completedDayKey.isEmpty ||
        normalizedTitle.isEmpty ||
        currentEntries == null ||
        !currentEntries.contains(normalizedTitle)) {
      return source;
    }

    final updatedEntries = List<String>.from(currentEntries)
      ..remove(normalizedTitle);
    final updatedMap = Map<String, List<String>>.from(source);
    if (updatedEntries.isEmpty) {
      updatedMap.remove(completedDayKey);
    } else {
      updatedMap[completedDayKey] = updatedEntries;
    }
    return updatedMap;
  }

  void _recordCompletedReview(String completedDayKey, String title) {
    final updatedMap = _addCompletedTitleToDayMap(
      data.completedReviewTitlesByDay,
      completedDayKey,
      title,
    );
    if (identical(updatedMap, data.completedReviewTitlesByDay)) {
      return;
    }
    setState(() {
      data = data.copyWith(completedReviewTitlesByDay: updatedMap);
    });
    unawaited(saveAppData());
  }

  void _recordCompletedHabit(String completedDayKey, String title) {
    final updatedMap = _addCompletedTitleToDayMap(
      data.completedHabitTitlesByDay,
      completedDayKey,
      title,
    );
    if (identical(updatedMap, data.completedHabitTitlesByDay)) {
      return;
    }
    setState(() {
      data = data.copyWith(completedHabitTitlesByDay: updatedMap);
    });
    unawaited(saveAppData());
  }

  void _removeCompletedReview(String completedDayKey, String title) {
    final updatedMap = _removeCompletedTitleFromDayMap(
      data.completedReviewTitlesByDay,
      completedDayKey,
      title,
    );
    if (identical(updatedMap, data.completedReviewTitlesByDay)) {
      return;
    }
    setState(() {
      data = data.copyWith(completedReviewTitlesByDay: updatedMap);
    });
    unawaited(saveAppData());
  }

  void _removeCompletedHabit(String completedDayKey, String title) {
    final updatedMap = _removeCompletedTitleFromDayMap(
      data.completedHabitTitlesByDay,
      completedDayKey,
      title,
    );
    if (identical(updatedMap, data.completedHabitTitlesByDay)) {
      return;
    }
    setState(() {
      data = data.copyWith(completedHabitTitlesByDay: updatedMap);
    });
    unawaited(saveAppData());
  }

  Future<void> _recordDailyScoreLocally(String dayKey) async {
    final dates = await _loadStringSet(scoredDatesKey);
    dates.add(dayKey);
    await _saveStringSet(scoredDatesKey, dates);
  }

  Future<void> _addPendingScore(String dayKey) async {
    final pending = await _loadStringSet(pendingScoreDatesKey);
    pending.add(dayKey);
    await _saveStringSet(pendingScoreDatesKey, pending);
  }

  Future<bool> _sendScoreForDate(String scoreDayKey, {int points = 100}) async {
    // Offline mode: record that the day was scored locally and return success.
    if (points <= 0) return false;
    await _recordDailyScoreLocally(scoreDayKey);
    return true;
  }

  Future<void> _syncPendingScores() async {
    final pending = await _loadStringSet(pendingScoreDatesKey);
    final successfullySynced = <String>{};
    for (final dayKey in pending) {
      final success = await _sendScoreForDate(dayKey);
      if (success) {
        successfullySynced.add(dayKey);
      }
    }
    if (successfullySynced.isNotEmpty) {
      final remaining = pending.difference(successfullySynced);
      await _saveStringSet(pendingScoreDatesKey, remaining);
    }
  }

  Future<bool> _awardPointsForToday(int points) async {
    if (points <= 0) {
      return false;
    }
    final todayKey = dayKey(DateTime.now());
    final success = await _sendScoreForDate(todayKey, points: points);
    if (success) {
      _recordDailyScoreLocally(todayKey);
    }
    return success;
  }

  Future<bool> _awardHabitCompletionPoints(String habitId) async {
    final todayKey = dayKey(DateTime.now());
    final eventKey = '$todayKey|$habitId';
    final awarded = await _loadStringSet(scoredHabitEventsKey);
    if (awarded.contains(eventKey)) {
      return false;
    }
    final success = await _awardPointsForToday(100);
    if (!success) {
      return false;
    }
    awarded.add(eventKey);
    await _saveStringSet(scoredHabitEventsKey, awarded);
    return true;
  }

  Future<bool> _awardHydrationGoalPoints() async {
    if (data.hydrationGoalLiters <= 0) {
      return false;
    }
    final todayKey = dayKey(DateTime.now());
    final awarded = await _loadStringSet(scoredHydrationDatesKey);
    if (awarded.contains(todayKey)) {
      return false;
    }
    final success = await _awardPointsForToday(100);
    if (!success) {
      return false;
    }
    awarded.add(todayKey);
    await _saveStringSet(scoredHydrationDatesKey, awarded);
    return true;
  }

  bool _isEligibleForDailyScore(String todayKey) {
    final waterCount = data.waterByDay[todayKey] ?? 0;
    final waterCompleted =
        data.hydrationGoalLiters > 0 &&
        waterCount * glassLiters >= data.hydrationGoalLiters;

    final habitsReady = data.habits.isEmpty
        ? true
        : data.habits.every((habit) => habit.completedDays.contains(todayKey));

    final dueReviewItems = data.reviewItems.where((item) {
      final parsed = DateTime.tryParse(item.nextReviewAt);
      return parsed != null &&
          dayKey(parsed) == todayKey &&
          parsed.isBefore(DateTime.now());
    }).toList();
    final reviewsReady = dueReviewItems.isEmpty;

    final activeDailyWork =
        data.habits.isNotEmpty ||
        dueReviewItems.isNotEmpty ||
        todaysTasks.isNotEmpty;

    if (!activeDailyWork) {
      return false;
    }

    return waterCompleted && habitsReady && reviewsReady;
  }

  Future<void> _awardDailyScoreIfEligible() async {
    if (data.onboarding == null) {
      return;
    }
    final todayKey = dayKey(DateTime.now());
    final scoredDates = await _loadStringSet(scoredDatesKey);
    if (scoredDates.contains(todayKey)) {
      return;
    }

    if (!_isEligibleForDailyScore(todayKey)) {
      return;
    }

    final sent = await _sendScoreForDate(todayKey);
    if (sent) {
      await _recordDailyScoreLocally(todayKey);
      debugPrint('[INFO] Daily score awarded for $todayKey');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              localizedText(
                data.language,
                en: 'GÃ¼nÃ¼n GÃ¶revleri TamamlandÄ±! 100 Puan HesabÄ±na GeÃ§ti ğŸ†',
                tr: 'GÃ¼nÃ¼n gÃ¶revleri tamamlandÄ±! 100 puan hesabÄ±na geÃ§ti ğŸ†',
              ),
            ),
          ),
        );
      }
    } else {
      await _addPendingScore(todayKey);
      await _recordDailyScoreLocally(todayKey);
    }
  }

  List<TaskItem> get todaysTasks {
    final today = dayKey(DateTime.now());
    return data.tasks
        .where(
          (task) =>
              dayKey(
                DateTime.tryParse(task.scheduledAtIso) ?? DateTime.now(),
              ) ==
              today,
        )
        .toList();
  }

  JournalEntry? get todayJournalEntry {
    final today = dayKey(DateTime.now());
    try {
      return data.journalEntries.firstWhere((entry) => entry.dateKey == today);
    } catch (_) {
      return null;
    }
  }

  Future<void> completeReview(String id) async {
    final index = data.reviewItems.indexWhere((item) => item.id == id);
    if (index != -1) {
      final updated = data.reviewItems[index];
      final now = DateTime.now();
      final next = DateTime.tryParse(updated.nextReviewAt);
      if (next == null || next.isAfter(now)) {
        return;
      }
      final intervals = updated.intervalDays.isNotEmpty
          ? updated.intervalDays
          : spacedDays;
      final nextStage = updated.stageIndex < intervals.length - 1
          ? updated.stageIndex + 1
          : updated.stageIndex;
      final intervalForNextStage =
          intervals[nextStage.clamp(0, intervals.length - 1)];
      final scheduledBase = DateTime(
        now.year,
        now.month,
        now.day,
        updated.alarmHour ?? next.hour,
        updated.alarmMinute ?? next.minute,
      );
      final nextReview = scheduledBase.add(
        Duration(days: intervalForNextStage),
      );
      final newItem = ReviewItem(
        id: updated.id,
        title: updated.title,
        category: updated.category,
        stageIndex: nextStage,
        nextReviewAt: nextReview.toIso8601String(),
        intervalDays: intervals,
        notificationIds: updated.notificationIds,
        alarmEnabled: updated.alarmEnabled,
        alarmHour: updated.alarmHour,
        alarmMinute: updated.alarmMinute,
        alarmSoundLabel: updated.alarmSoundLabel,
        missedCount: 0,
        masteryLevel: (updated.masteryLevel + 0.1).clamp(0.0, 1.0),
        attachmentPath: updated.attachmentPath,
      );
      final scheduledReview = ReviewItem(
        id: newItem.id,
        title: newItem.title,
        category: newItem.category,
        stageIndex: newItem.stageIndex,
        nextReviewAt: newItem.nextReviewAt,
        intervalDays: newItem.intervalDays,
        notificationIds: const [],
        alarmEnabled: newItem.alarmEnabled,
        alarmHour: newItem.alarmHour,
        alarmMinute: newItem.alarmMinute,
        alarmSoundLabel: newItem.alarmSoundLabel,
        missedCount: newItem.missedCount,
        masteryLevel: newItem.masteryLevel,
        attachmentPath: newItem.attachmentPath,
      );
      setState(() {
        data.reviewItems[index] = scheduledReview;
      });
      _recordCompletedReview(dayKey(now), updated.title);
    }
  }

  Future<void> undoReviewCompletion(String id) async {
    final index = data.reviewItems.indexWhere((item) => item.id == id);
    if (index == -1) return;

    final updated = data.reviewItems[index];
    final intervals = updated.intervalDays.isNotEmpty
        ? updated.intervalDays
        : spacedDays;
    final previousStage = updated.stageIndex > 0 ? updated.stageIndex - 1 : 0;
    final undoneReview = ReviewItem(
      id: updated.id,
      title: updated.title,
      category: updated.category,
      stageIndex: previousStage,
      nextReviewAt: DateTime.now().toIso8601String(),
      intervalDays: intervals,
      notificationIds: const [],
      alarmEnabled: updated.alarmEnabled,
      alarmHour: updated.alarmHour,
      alarmMinute: updated.alarmMinute,
      alarmSoundLabel: updated.alarmSoundLabel,
      missedCount: 0,
      masteryLevel: (updated.masteryLevel - 0.1).clamp(0.0, 1.0),
      attachmentPath: updated.attachmentPath,
    );
    setState(() {
      data.reviewItems[index] = undoneReview;
    });
    _removeCompletedReview(dayKey(DateTime.now()), updated.title);
  }

  Future<void> toggleReviewDone(String id, bool completed) async {
    if (completed) {
      await completeReview(id);
    } else {
      await undoReviewCompletion(id);
    }
  }

  Future<void> toggleHabitToday(String habitId) async {
    final index = data.habits.indexWhere((habit) => habit.id == habitId);
    if (index == -1) {
      return;
    }
    final habit = data.habits[index];
    final today = dayKey(DateTime.now());
    final updatedDays = List<String>.from(habit.completedDays);
    final wasCompletedToday = updatedDays.contains(today);
    if (wasCompletedToday) {
      updatedDays.remove(today);
    } else {
      updatedDays.add(today);
    }
    final updated = HabitItem(
      id: habit.id,
      name: habit.name,
      completedDays: updatedDays,
      targetMinutes: habit.targetMinutes,
      alarmEnabled: habit.alarmEnabled,
      alarmHour: habit.alarmHour,
      alarmMinute: habit.alarmMinute,
      alarmSoundLabel: habit.alarmSoundLabel,
      notificationIds: habit.notificationIds,
    );
    setState(() {
      data.habits[index] = updated;
    });
    if (wasCompletedToday) {
      _removeCompletedHabit(today, habit.name);
    } else {
      _recordCompletedHabit(today, habit.name);
      unawaited(_awardHabitCompletionPoints(habit.id));
    }
    unawaited(saveAppData());
  }

  Future<void> addWaterGlass() async {
    final today = dayKey(DateTime.now());
    final current = data.waterByDay[today] ?? 0;
    final nextCount = current + 1;
    setState(() {
      data.waterByDay[today] = nextCount;
    });
    unawaited(saveAppData());
    if (nextCount * glassLiters >= data.hydrationGoalLiters) {
      unawaited(_awardHydrationGoalPoints());
    }
  }

  Future<void> removeWaterGlass() async {
    final today = dayKey(DateTime.now());
    final current = data.waterByDay[today] ?? 0;
    setState(() {
      data.waterByDay[today] = (current - 1).clamp(0, double.infinity).toInt();
    });
    unawaited(saveAppData());
  }

  Future<void> setWaterLevel(int glasses) async {
    final today = dayKey(DateTime.now());
    final nextCount = glasses.clamp(0, 32);
    setState(() {
      data.waterByDay[today] = nextCount;
    });
    unawaited(saveAppData());
    if (nextCount * glassLiters >= data.hydrationGoalLiters) {
      unawaited(_awardHydrationGoalPoints());
    }
  }

  Future<void> setHydrationGoal(int liters) async {
    final normalized = liters.clamp(1, 5);
    setState(() {
      data = data.copyWith(hydrationGoalLiters: normalized);
    });
    _hydrationGoalDebounce?.cancel();
    _hydrationGoalDebounce = Timer(const Duration(milliseconds: 250), () {
      unawaited(saveAppData());
    });
  }

  Future<void> saveJournalEntry(String content, String mood) async {
    final trimmedContent = content.trim();
    final today = dayKey(DateTime.now());
    final existing = data.journalEntries.indexWhere(
      (entry) => entry.dateKey == today,
    );

    if (trimmedContent.isEmpty) {
      if (existing != -1) {
        setState(() {
          data.journalEntries.removeAt(existing);
        });
        await saveAppData();
      }
      return;
    }

    if (existing != -1) {
      final updated = JournalEntry(
        id: data.journalEntries[existing].id,
        dateKey: today,
        content: trimmedContent,
        mood: mood,
        createdAt: data.journalEntries[existing].createdAt,
      );
      setState(() {
        data.journalEntries[existing] = updated;
      });
    } else {
      final now = DateTime.now();
      final entry = JournalEntry(
        id: '${now.microsecondsSinceEpoch}',
        dateKey: today,
        content: trimmedContent,
        mood: mood,
        createdAt: now.toIso8601String(),
      );
      setState(() {
        data.journalEntries.add(entry);
      });
    }
    await saveAppData();
  }

  Future<void> addHabit(String name, int targetMinutes) async {
    final habit = HabitItem(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: name,
      completedDays: [],
      targetMinutes: targetMinutes,
      alarmEnabled: false,
      alarmHour: null,
      alarmMinute: null,
      alarmSoundLabel: 'default',
    );
    setState(() {
      data.habits.add(habit);
    });
    unawaited(saveAppData());
  }

  Future<void> removeHabit(String habitId) async {
    final index = data.habits.indexWhere((habit) => habit.id == habitId);
    if (index == -1) {
      return;
    }
    setState(() {
      data.habits.removeAt(index);
    });
    unawaited(saveAppData());
  }

  Future<void> setHabitAlarm(
    String habitId,
    TimeOfDay time,
    String soundLabel,
  ) async {
    final index = data.habits.indexWhere((habit) => habit.id == habitId);
    if (index == -1) {
      return;
    }
    final habit = data.habits[index];
    final updated = HabitItem(
      id: habit.id,
      name: habit.name,
      completedDays: habit.completedDays,
      targetMinutes: habit.targetMinutes,
      alarmEnabled: true,
      alarmHour: time.hour,
      alarmMinute: time.minute,
      alarmSoundLabel: soundLabel,
      notificationIds: habit.notificationIds,
    );
    setState(() {
      data.habits[index] = updated;
    });
    unawaited(saveAppData());
  }

  Future<void> setLanguage(AppLanguage language) async {
    setState(() {
      data = data.copyWith(
        language: language,
        onboarding: data.onboarding?.copyWith(language: language),
      );
    });
    await saveAppData();
    await TranslationService.instance.setLanguage(language);
  }

  DateTime _buildNextReviewDateTime(int daysFromToday, TimeOfDay time) {
    final now = DateTime.now();
    return DateTime(
      now.year,
      now.month,
      now.day,
      time.hour,
      time.minute,
    ).add(Duration(days: daysFromToday));
  }

  Future<void> addReviewItem(
    String title,
    List<int> intervalDays,
    int stageIndex, {
    TimeOfDay? reviewTime,
    String? soundLabel,
    String? attachmentPath,
  }) async {
    final validIntervals = intervalDays.where((value) => value > 0).toList();
    final intervals = validIntervals.isNotEmpty ? validIntervals : spacedDays;
    final boundedStage = stageIndex.clamp(0, intervals.length - 1);
    final selectedTime = reviewTime ?? TimeOfDay.now();
    final item = ReviewItem(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      title: title,
      category: 'General',
      stageIndex: boundedStage,
      nextReviewAt: _buildNextReviewDateTime(
        intervals[boundedStage],
        selectedTime,
      ).toIso8601String(),
      intervalDays: intervals,
      notificationIds: [],
      alarmEnabled: true,
      alarmHour: selectedTime.hour,
      alarmMinute: selectedTime.minute,
      alarmSoundLabel: soundLabel ?? alarmSoundLabels.first,
      attachmentPath: attachmentPath,
    );
    setState(() {
      data.reviewItems.add(item);
    });
    unawaited(saveAppData());
    unawaited(_syncReminderSchedules(persistChanges: true));
  }

  Future<void> removeReview(String id) async {
    setState(() {
      data.reviewItems.removeWhere((item) => item.id == id);
    });
    unawaited(saveAppData());
    unawaited(_syncReminderSchedules(persistChanges: true));
  }

  Future<void> addAlarm({
    required String label,
    required TimeOfDay time,
    required AlarmRepeat repeat,
    required String soundLabel,
  }) async {
    final alarm = AlarmItem(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      label: label,
      hour: time.hour,
      minute: time.minute,
      repeat: repeat.name,
      enabled: true,
      soundLabel: soundLabel,
      notificationIds: const [],
    );
    setState(() {
      data.alarms.add(alarm);
    });
    unawaited(saveAppData());
  }

  Future<void> toggleAlarm(String alarmId, bool enabled) async {
    final index = data.alarms.indexWhere((alarm) => alarm.id == alarmId);
    if (index == -1) {
      return;
    }
    final updated = AlarmItem(
      id: data.alarms[index].id,
      label: data.alarms[index].label,
      hour: data.alarms[index].hour,
      minute: data.alarms[index].minute,
      repeat: data.alarms[index].repeat,
      enabled: enabled,
      soundLabel: data.alarms[index].soundLabel,
      notificationIds: data.alarms[index].notificationIds,
    );
    setState(() {
      data.alarms[index] = updated;
    });
    unawaited(saveAppData());
  }

  Future<void> removeAlarm(String alarmId) async {
    setState(() {
      data.alarms.removeWhere((alarm) => alarm.id == alarmId);
    });
    unawaited(saveAppData());
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    themeModeNotifier.value = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(themeStorageKey, mode.name);
  }

  Future<void> _showAddMenu() async {
    if (_tabIndex.value != 1 && _tabIndex.value != 2) {
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 12),
              Container(
                width: 48,
                height: 4,
                decoration: BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.onSurface.withOpacity(0.18),
                  borderRadius: BorderRadius.circular(32),
                ),
              ),
              const SizedBox(height: 18),
              if (_tabIndex.value == 1) ...[
                ListTile(
                  leading: const Icon(Icons.add_task_outlined),
                  title: Text(
                    localizedText(
                      data.language,
                      en: 'Add habit',
                      tr: 'AlÄ±ÅŸkanlÄ±k ekle',
                    ),
                  ),
                  onTap: () {
                    Navigator.of(context).pop();
                    _showAddHabitDialog();
                  },
                ),
              ],
              if (_tabIndex.value == 2) ...[
                ListTile(
                  leading: const Icon(Icons.menu_book_outlined),
                  title: Text(
                    localizedText(
                      data.language,
                      en: 'Add review item',
                      tr: 'Tekrar Ã¶ÄŸesi ekle',
                    ),
                  ),
                  onTap: () {
                    Navigator.of(context).pop();
                    _showAddReviewDialog();
                  },
                ),
              ],
              const SizedBox(height: 18),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showAddHabitDialog() async {
    String name = '';
    String minutesText = '';

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      useRootNavigator: true,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return AlertDialog(
              title: Text(
                localizedText(
                  data.language,
                  en: 'Add habit',
                  tr: 'AlÄ±ÅŸkanlÄ±k ekle',
                ),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      onChanged: (v) => setModalState(() => name = v),
                      decoration: InputDecoration(
                        labelText: localizedText(
                          data.language,
                          en: 'Habit name',
                          tr: 'AlÄ±ÅŸkanlÄ±k adÄ±',
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      onChanged: (v) => setModalState(() => minutesText = v),
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: localizedText(
                          data.language,
                          en: 'Duration (minutes, optional)',
                          tr: 'SÃ¼re (dakika, isteÄŸe baÄŸlÄ±)',
                        ),
                        hintText: localizedText(
                          data.language,
                          en: 'Leave empty for no duration',
                          tr: 'SÃ¼re girmeden devam et',
                        ),
                      ),
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: Text(
                    localizedText(data.language, en: 'Cancel', tr: 'Ä°ptal'),
                  ),
                ),
                FilledButton(
                  onPressed: () {
                    final trimmed = name.trim();
                    if (trimmed.isEmpty) return;
                    final minutes = int.tryParse(minutesText.trim()) ?? 0;
                    Navigator.of(
                      dialogContext,
                    ).pop({'name': trimmed, 'targetMinutes': minutes});
                  },
                  child: Text(
                    localizedText(data.language, en: 'Save', tr: 'Kaydet'),
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    if (result != null) {
      await addHabit(result['name'] as String, result['targetMinutes'] as int);
    }
  }

  Future<void> _showAddReviewDialog() async {
    final titleController = TextEditingController();
    String? attachmentPath;
    String? attachmentName;
    try {
      var selectedTime = TimeOfDay.now();
      var selectedSound = alarmSoundLabels.first;

      Future<void> selectAttachment(StateSetter setModalState) async {
        final selectedSource = await showModalBottomSheet<_AttachmentSource>(
          context: context,
          builder: (context) {
            return SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    leading: const Icon(Icons.insert_drive_file),
                    title: Text(
                      localizedText(
                        data.language,
                        en: 'Choose file',
                        tr: 'Dosya seÃ§',
                      ),
                    ),
                    onTap: () =>
                        Navigator.of(context).pop(_AttachmentSource.file),
                  ),
                  ListTile(
                    leading: const Icon(Icons.folder_open),
                    title: Text(
                      localizedText(
                        data.language,
                        en: 'Choose folder',
                        tr: 'KlasÃ¶r seÃ§',
                      ),
                    ),
                    onTap: () =>
                        Navigator.of(context).pop(_AttachmentSource.folder),
                  ),
                ],
              ),
            );
          },
        );

        if (selectedSource == null) return;

        try {
          final selectedAttachment = await _pickReviewAttachment(
            selectedSource,
          );
          if (selectedAttachment == null) {
            return;
          }

          setModalState(() {
            attachmentPath = selectedAttachment.path;
            attachmentName = selectedAttachment.name;
          });
        } on FileSystemException catch (error) {
          if (!mounted) return;
          final isProtectedDirectory = error.message == 'protected_directory';
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                localizedText(
                  data.language,
                  en: isProtectedDirectory
                      ? 'Android blocked that folder. Please choose a different folder.'
                      : 'Unable to pick the attachment. Please try a different file or folder.',
                  tr: isProtectedDirectory
                      ? 'Android bu klasore izin vermedi. Lutfen farkli bir klasor secin.'
                      : 'Ek secilemedi. Lutfen farkli bir dosya veya klasor deneyin.',
                ),
              ),
            ),
          );
        } catch (_) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                localizedText(
                  data.language,
                  en: 'Unable to pick the attachment. Please try a different file or folder.',
                  tr: 'Ek secilemedi. Lutfen farkli bir dosya veya klasor deneyin.',
                ),
              ),
            ),
          );
        }
      }

      final result = await showDialog<Map<String, dynamic>>(
        context: context,
        useRootNavigator: true,
        builder: (dialogContext) {
          return StatefulBuilder(
            builder: (context, setModalState) {
              return AlertDialog(
                title: Text(
                  localizedText(
                    data.language,
                    en: 'Add review item',
                    tr: 'Tekrar Ã¶ÄŸesi ekle',
                  ),
                ),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        controller: titleController,
                        decoration: InputDecoration(
                          labelText: localizedText(
                            data.language,
                            en: 'Topic or concept',
                            tr: 'Konu veya kavram',
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          localizedText(
                            data.language,
                            en: 'Attachment',
                            tr: 'Ek',
                          ),
                        ),
                        subtitle: Text(
                          attachmentName ??
                              localizedText(
                                data.language,
                                en: 'Select a file or folder from your device',
                                tr: 'CihazÄ±nÄ±zdan dosya veya klasÃ¶r seÃ§in',
                              ),
                        ),
                        trailing: TextButton(
                          onPressed: () async {
                            await selectAttachment(setModalState);
                          },
                          child: Text(
                            localizedText(
                              data.language,
                              en: 'Choose',
                              tr: 'SeÃ§',
                            ),
                          ),
                        ),
                        onTap: attachmentPath != null
                            ? () => _openAttachment(
                                context,
                                attachmentPath!,
                                language: data.language,
                              )
                            : null,
                      ),
                      const SizedBox(height: 16),
                      if (attachmentPath != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: InkWell(
                            onTap: () => _openAttachment(
                              context,
                              attachmentPath!,
                              language: data.language,
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: Theme.of(
                                  context,
                                ).colorScheme.surface.withOpacity(0.08),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.outline.withOpacity(0.25),
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.attach_file),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      attachmentName ??
                                          _fileNameFromPath(attachmentPath!),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  const Icon(Icons.open_in_new, size: 18),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          localizedText(
                            data.language,
                            en: 'Review time',
                            tr: 'Tekrar saati',
                          ),
                        ),
                        subtitle: Text(selectedTime.format(context)),
                        onTap: () async {
                          final picked = await showTimePicker(
                            context: context,
                            initialTime: selectedTime,
                          );
                          if (picked != null) {
                            setModalState(() => selectedTime = picked);
                          }
                        },
                      ),
                      const SizedBox(height: 16),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              value: selectedSound,
                              decoration: InputDecoration(
                                labelText: localizedText(
                                  data.language,
                                  en: 'Alarm sound',
                                  tr: 'Alarm sesi',
                                ),
                              ),
                              items: alarmSoundLabels
                                  .map(
                                    (sound) => DropdownMenuItem(
                                      value: sound,
                                      child: Text(sound),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (value) {
                                if (value != null) {
                                  setModalState(() => selectedSound = value);
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            icon: const Icon(Icons.play_arrow),
                            tooltip: localizedText(
                              data.language,
                              en: 'Preview sound',
                              tr: 'Sesi Ã¶nizle',
                            ),
                            onPressed: () {
                              ReminderService.instance.previewAlarmSound(
                                selectedSound,
                              );
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: Text(
                      localizedText(data.language, en: 'Cancel', tr: 'Ä°ptal'),
                    ),
                  ),
                  FilledButton(
                    onPressed: () {
                      final title = titleController.text.trim();
                      if (title.isEmpty) return;
                      Navigator.of(dialogContext).pop({
                        'title': title,
                        'time': selectedTime,
                        'sound': selectedSound,
                        'attachmentPath': attachmentPath,
                      });
                    },
                    child: Text(
                      localizedText(data.language, en: 'Save', tr: 'Kaydet'),
                    ),
                  ),
                ],
              );
            },
          );
        },
      );

      if (result != null && result['title'] != null) {
        await addReviewItem(
          result['title'] as String,
          spacedDays,
          0,
          reviewTime: result['time'] as TimeOfDay,
          soundLabel: result['sound'] as String,
          attachmentPath: result['attachmentPath'] as String?,
        );
      }
    } finally {
      titleController.dispose();
    }
  }

  Future<void> _showAddAlarmDialog() async {
    final labelController = TextEditingController();
    var selectedTime = TimeOfDay.now();
    var repeat = AlarmRepeat.daily;
    var selectedSound = alarmSoundLabels.first;

    try {
      final result = await showDialog<Map<String, dynamic>>(
        context: context,
        useRootNavigator: true,
        builder: (dialogContext) {
          return StatefulBuilder(
            builder: (context, setModalState) {
              return AlertDialog(
                title: Text(
                  localizedText(
                    data.language,
                    en: 'Add alarm',
                    tr: 'Alarm ekle',
                  ),
                ),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        controller: labelController,
                        decoration: InputDecoration(
                          labelText: localizedText(
                            data.language,
                            en: 'Label',
                            tr: 'Etiket',
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          localizedText(data.language, en: 'Time', tr: 'Saat'),
                        ),
                        subtitle: Text(selectedTime.format(context)),
                        onTap: () async {
                          final picked = await showTimePicker(
                            context: context,
                            initialTime: selectedTime,
                          );
                          if (picked != null) {
                            setModalState(() => selectedTime = picked);
                          }
                        },
                      ),
                      DropdownButtonFormField<AlarmRepeat>(
                        value: repeat,
                        decoration: InputDecoration(
                          labelText: localizedText(
                            data.language,
                            en: 'Repeat',
                            tr: 'Tekrar',
                          ),
                        ),
                        items: AlarmRepeat.values
                            .map(
                              (value) => DropdownMenuItem<AlarmRepeat>(
                                value: value,
                                child: Text(
                                  localizedAlarmRepeat(data.language, value),
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (value) {
                          if (value != null) {
                            setModalState(() => repeat = value);
                          }
                        },
                      ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              value: selectedSound,
                              decoration: InputDecoration(
                                labelText: localizedText(
                                  data.language,
                                  en: 'Sound',
                                  tr: 'Ses',
                                ),
                              ),
                              items: alarmSoundLabels
                                  .map(
                                    (label) => DropdownMenuItem<String>(
                                      value: label,
                                      child: Text(label),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (value) {
                                if (value != null) {
                                  setModalState(() => selectedSound = value);
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            icon: const Icon(Icons.play_arrow),
                            tooltip: localizedText(
                              data.language,
                              en: 'Preview sound',
                              tr: 'Sesi Ã¶nizle',
                            ),
                            onPressed: () {
                              ReminderService.instance.previewAlarmSound(
                                selectedSound,
                              );
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: Text(
                      localizedText(data.language, en: 'Cancel', tr: 'Ä°ptal'),
                    ),
                  ),
                  FilledButton(
                    onPressed: () {
                      final label = labelController.text.trim();
                      if (label.isEmpty) return;
                      Navigator.of(dialogContext).pop({
                        'label': label,
                        'time': selectedTime,
                        'repeat': repeat,
                        'soundLabel': selectedSound,
                      });
                    },
                    child: Text(
                      localizedText(data.language, en: 'Save', tr: 'Kaydet'),
                    ),
                  ),
                ],
              );
            },
          );
        },
      );

      if (result != null) {
        await addAlarm(
          label: result['label'] as String,
          time: result['time'] as TimeOfDay,
          repeat: result['repeat'] as AlarmRepeat,
          soundLabel: result['soundLabel'] as String,
        );
      }
    } finally {
      labelController.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final now = DateTime.now();
    final dueReviews = data.reviewItems.where((entry) {
      final next = DateTime.tryParse(entry.nextReviewAt);
      return next != null && !next.isAfter(now);
    }).toList();

    final today = dayKey(DateTime.now());
    final waterCount = data.waterByDay[today] ?? 0;
    // currentTab derived from _tabIndex; UI parts react via ValueListenableBuilder

    Widget buildActivePage() {
      switch (_tabIndex.value) {
        case 0:
          return TodayTab(
            language: data.language,
            dueReviews: dueReviews,
            habits: data.habits,
            waterCount: waterCount,
            hydrationGoalLiters: data.hydrationGoalLiters,
            todayJournal: todayJournalEntry,
            onReviewDone: completeReview,
            onToggleHabit: toggleHabitToday,
            onAddWater: addWaterGlass,
            onRemoveWater: removeWaterGlass,
            onSetWaterLevel: setWaterLevel,
            onHydrationGoalChanged: setHydrationGoal,
            onSaveJournal: saveJournalEntry,
            onRequestWidget: _requestHomeWidget,
          );
        case 1:
          return HabitsTab(
            language: data.language,
            habits: data.habits,
            onAddHabit: addHabit,
            onToggleHabit: toggleHabitToday,
            onDeleteHabit: removeHabit,
            onSetHabitAlarm: setHabitAlarm,
          );
        case 2:
        default:
          return ProfileTab(
            language: data.language,
            habits: data.habits,
            waterByDay: data.waterByDay,
            hydrationGoalLiters: data.hydrationGoalLiters,
            completedHabitTitlesByDay: data.completedHabitTitlesByDay,
            journalEntries: data.journalEntries,
            alarms: data.alarms,
            onAddAlarm: addAlarm,
            onToggleAlarm: toggleAlarm,
            onDeleteAlarm: removeAlarm,
            onRequestAddAlarm: _showAddAlarmDialog,
          );
      }
    }

    return Scaffold(
      extendBodyBehindAppBar: true,
      extendBody: true,
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: const SizedBox.shrink(),
        actions: [
          ValueListenableBuilder<int>(
            valueListenable: _tabIndex,
            builder: (context, idx, _) {
              if (idx != 2) return const SizedBox.shrink();
              return IconButton(
                icon: const Icon(Icons.settings),
                tooltip: localizedText(
                  data.language,
                  en: 'Settings',
                  tr: 'Ayarlar',
                ),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (ctx) => SettingsTab(
                        selectedTheme: themeModeNotifier.value,
                        onThemeChanged: setThemeMode,
                        hydrationGoalLiters: data.hydrationGoalLiters,
                        onHydrationGoalChanged: setHydrationGoal,
                        language: data.language,
                        onLanguageChanged: setLanguage,
                        appData: data,
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ],
      ),
      body: Stack(
        children: [
          Positioned.fill(child: _buildPremiumBackground(context)),
          ValueListenableBuilder<int>(
            valueListenable: _tabIndex,
            builder: (context, idx, _) {
              return SafeArea(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  child: KeyedSubtree(
                    key: ValueKey<int>(idx),
                    child: buildActivePage(),
                  ),
                ),
              );
            },
          ),
        ],
      ),
      floatingActionButton: ValueListenableBuilder<int>(
        valueListenable: _tabIndex,
        builder: (context, idx, _) {
          return (idx == 1)
              ? FloatingActionButton(
                  onPressed: _showAddMenu,
                  child: const Icon(Icons.add),
                )
              : const SizedBox.shrink();
        },
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      bottomNavigationBar: Builder(
        builder: (context) {
          final isDark = Theme.of(context).brightness == Brightness.dark;
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Container(
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.black.withOpacity(0.55)
                    : Colors.white.withOpacity(0.72),
                borderRadius: BorderRadius.circular(32),
                border: isDark
                    ? Border.all(color: Colors.white.withOpacity(0.08))
                    : Border.all(color: Colors.black.withOpacity(0.04)),
              ),
              child: Theme(
                data: Theme.of(context).copyWith(
                  navigationBarTheme: NavigationBarThemeData(
                    backgroundColor: Colors.transparent,
                    indicatorColor: isDark
                        ? Colors.white.withOpacity(0.22)
                        : Theme.of(
                            context,
                          ).colorScheme.primary.withOpacity(0.18),
                    labelTextStyle: MaterialStateProperty.all(
                      TextStyle(
                        color: isDark
                            ? Colors.white
                            : Theme.of(context).colorScheme.onSurface,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    iconTheme: MaterialStateProperty.resolveWith(
                      (states) => IconThemeData(
                        color: isDark
                            ? Colors.white
                            : Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ),
                ),
                child: ValueListenableBuilder<int>(
                  valueListenable: _tabIndex,
                  builder: (context, idx, _) {
                    return NavigationBar(
                      selectedIndex: idx,
                      onDestinationSelected: (index) => _tabIndex.value = index,
                      backgroundColor: Colors.transparent,
                      indicatorColor: isDark
                          ? Colors.white.withOpacity(0.22)
                          : Theme.of(
                              context,
                            ).colorScheme.primary.withOpacity(0.18),
                      surfaceTintColor: Colors.transparent,
                      shadowColor: Colors.transparent,
                      destinations: [
                        NavigationDestination(
                          icon: const Icon(Icons.today_outlined),
                          selectedIcon: const Icon(Icons.today),
                          label: localizedText(
                            data.language,
                            en: 'Today',
                            tr: 'BugÃ¼n',
                          ),
                        ),
                        NavigationDestination(
                          icon: const Icon(Icons.checklist_outlined),
                          selectedIcon: const Icon(Icons.checklist),
                          label: localizedText(
                            data.language,
                            en: 'Habits',
                            tr: 'AlÄ±ÅŸkanlÄ±klar',
                          ),
                        ),
                        NavigationDestination(
                          icon: const Icon(Icons.person_outline),
                          selectedIcon: const Icon(Icons.person),
                          label: localizedText(
                            data.language,
                            en: 'Profile',
                            tr: 'Profil',
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.onSubmit});

  final Future<void> Function(OnboardingData data, int hydrationGoal) onSubmit;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _pageController = PageController();
  int _currentPage = 0;

  final TextEditingController nameController = TextEditingController();
  final TextEditingController emailController = TextEditingController();
  final TextEditingController ageController = TextEditingController();
  final TextEditingController heightController = TextEditingController();
  final TextEditingController weightController = TextEditingController();

  AppLanguage selectedLanguage = AppLanguage.turkish;
  String? avatarPath;
  int hydrationGoalLiters = 2;

  @override
  void initState() {
    super.initState();
    selectedLanguage = deviceDefaultLanguage();
  }

  @override
  void dispose() {
    _pageController.dispose();
    nameController.dispose();
    emailController.dispose();
    ageController.dispose();
    heightController.dispose();
    weightController.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 80,
      );
      if (picked != null) {
        setState(() {
          avatarPath = picked.path;
        });
      }
    } catch (_) {}
  }

  void showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void _nextPage() {
    if (_currentPage == 1 && nameController.text.trim().isEmpty) {
      showMessage(
        localizedText(
          selectedLanguage,
          en: 'Please enter your name.',
          tr: 'Lütfen adınızı girin.',
        ),
      );
      return;
    }
    if (_currentPage < 4) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    }
  }

  void _previousPage() {
    if (_currentPage > 0) {
      _pageController.previousPage(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    }
  }

  Future<void> _completeOnboarding() async {
    final name = nameController.text.trim();
    if (name.isEmpty) {
      showMessage(
        localizedText(
          selectedLanguage,
          en: 'Please enter your name.',
          tr: 'Lütfen adınızı girin.',
        ),
      );
      return;
    }
    final email = emailController.text.trim().toLowerCase();
    final age = int.tryParse(ageController.text.trim()) ?? 25;
    final height = double.tryParse(heightController.text.trim()) ?? 175.0;
    final weight = double.tryParse(weightController.text.trim()) ?? 70.0;

    await widget.onSubmit(
      OnboardingData(
        name: name,
        email: email,
        focus: 'Discipline',
        planStyle: 'Balanced',
        dailyMinutes: 30,
        language: selectedLanguage,
        avatarPath: avatarPath,
        age: age,
        height: height,
        weight: weight,
      ),
      hydrationGoalLiters,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            // Progress Indicator Header
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              child: Row(
                children: [
                  if (_currentPage > 0)
                    IconButton(
                      icon: const Icon(Icons.arrow_back_ios_new_rounded),
                      onPressed: _previousPage,
                    )
                  else
                    const SizedBox(width: 48),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: LinearProgressIndicator(
                        value: (_currentPage + 1) / 5.0,
                        minHeight: 8,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '${_currentPage + 1}/5',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
            Expanded(
              child: PageView(
                controller: _pageController,
                physics: const NeverScrollableScrollPhysics(),
                onPageChanged: (page) => setState(() => _currentPage = page),
                children: [
                  // Page 0: Welcome & Language
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text(
                          'Cadence 🚀',
                          style: TextStyle(
                            fontSize: 36,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          localizedText(
                            selectedLanguage,
                            en: 'Welcome! Choose your preferred language.',
                            tr: 'Hoş geldiniz! Lütfen tercih ettiğiniz dili seçin.',
                          ),
                          style: TextStyle(
                            fontSize: 16,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 32),
                        InputDecorator(
                          decoration: InputDecoration(
                            labelText: localizedText(
                              selectedLanguage,
                              en: 'Language',
                              tr: 'Dil / Language',
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<AppLanguage>(
                              value: selectedLanguage,
                              isExpanded: true,
                              items: AppLanguage.values.map((lang) {
                                return DropdownMenuItem(
                                  value: lang,
                                  child: Text(lang.label),
                                );
                              }).toList(),
                              onChanged: (lang) {
                                if (lang != null)
                                  setState(() => selectedLanguage = lang);
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Page 1: Name & Email
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          localizedText(
                            selectedLanguage,
                            en: 'What is your name?',
                            tr: 'Sizi Tanıyalım! 👋',
                          ),
                          style: const TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w900,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          localizedText(
                            selectedLanguage,
                            en: 'Tell us your name and email address.',
                            tr: 'Lütfen adınızı ve e-posta adresinizi girin.',
                          ),
                          style: TextStyle(
                            fontSize: 15,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 32),
                        TextField(
                          controller: nameController,
                          decoration: InputDecoration(
                            labelText: localizedText(
                              selectedLanguage,
                              en: 'Your Name',
                              tr: 'Adınız',
                            ),
                            hintText: localizedText(
                              selectedLanguage,
                              en: 'e.g. Alex',
                              tr: 'Örn. Mehmet',
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: emailController,
                          keyboardType: TextInputType.emailAddress,
                          decoration: InputDecoration(
                            labelText: localizedText(
                              selectedLanguage,
                              en: 'Email Address',
                              tr: 'E-posta Adresiniz',
                            ),
                            hintText: 'isim@ornek.com',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Page 2: Age, Height, Weight
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          localizedText(
                            selectedLanguage,
                            en: 'Personal Details 📏',
                            tr: 'Kişisel Bilgileriniz 📏',
                          ),
                          style: const TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w900,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          localizedText(
                            selectedLanguage,
                            en: 'How old are you and what are your measurements?',
                            tr: 'Kaç yaşındasınız? Boy ve kilonuzu girin.',
                          ),
                          style: TextStyle(
                            fontSize: 15,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 32),
                        TextField(
                          controller: ageController,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: localizedText(
                              selectedLanguage,
                              en: 'Your Age',
                              tr: 'Yaşınız',
                            ),
                            hintText: localizedText(
                              selectedLanguage,
                              en: 'e.g. 24',
                              tr: 'Örn. 24',
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: heightController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                decoration: InputDecoration(
                                  labelText: localizedText(
                                    selectedLanguage,
                                    en: 'Height (cm)',
                                    tr: 'Boyunuz (cm)',
                                  ),
                                  hintText: '175',
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextField(
                                controller: weightController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                decoration: InputDecoration(
                                  labelText: localizedText(
                                    selectedLanguage,
                                    en: 'Weight (kg)',
                                    tr: 'Kilonuz (kg)',
                                  ),
                                  hintText: '70',
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  // Page 3: Hydration Goal
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          localizedText(
                            selectedLanguage,
                            en: 'Daily Water Target 💧',
                            tr: 'Günlük Su Hedefiniz 💧',
                          ),
                          style: const TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w900,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          localizedText(
                            selectedLanguage,
                            en: 'How many liters of water do you aim to drink daily?',
                            tr: 'Günde kaç litre su içmeyi hedefliyorsunuz?',
                          ),
                          style: TextStyle(
                            fontSize: 15,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 32),
                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          alignment: WrapAlignment.center,
                          children: [1, 2, 3, 4, 5].map((liters) {
                            final isSelected = hydrationGoalLiters == liters;
                            return ChoiceChip(
                              label: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                child: Text(
                                  '$liters Litre ${liters == 2 ? '(Varsayılan)' : ''}',
                                ),
                              ),
                              selected: isSelected,
                              onSelected: (_) =>
                                  setState(() => hydrationGoalLiters = liters),
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                  ),
                  // Page 4: Profile Picture & Finish
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          localizedText(
                            selectedLanguage,
                            en: 'Profile Photo 📸',
                            tr: 'Profil Fotoğrafı 📸',
                          ),
                          style: const TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w900,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          localizedText(
                            selectedLanguage,
                            en: 'Add a profile photo or skip for now.',
                            tr: 'Dilerseniz galeriden profil fotoğrafı ekleyin.',
                          ),
                          style: TextStyle(
                            fontSize: 15,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 32),
                        GestureDetector(
                          onTap: _pickImage,
                          child: CircleAvatar(
                            radius: 54,
                            backgroundColor: colorScheme.primaryContainer,
                            child: avatarPath != null
                                ? ClipOval(
                                    child: _buildAvatarImage(
                                      avatarPath!,
                                      108,
                                      108,
                                      const Icon(Icons.person, size: 54),
                                    ),
                                  )
                                : const Icon(
                                    Icons.add_a_photo_rounded,
                                    size: 48,
                                  ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          localizedText(
                            selectedLanguage,
                            en: 'Tap to pick photo',
                            tr: 'Fotoğraf seçmek için dokunun',
                          ),
                          style: TextStyle(
                            fontSize: 13,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            // Bottom Action Button
            Padding(
              padding: const EdgeInsets.all(24),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  onPressed: _currentPage == 4
                      ? _completeOnboarding
                      : _nextPage,
                  child: Text(
                    _currentPage == 4
                        ? localizedText(
                            selectedLanguage,
                            en: 'Complete & Start 🚀',
                            tr: 'Kurulumu Tamamla & Başla 🚀',
                          )
                        : localizedText(
                            selectedLanguage,
                            en: 'Continue →',
                            tr: 'Devam Et →',
                          ),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _AuthFlowMode { landing, login, register }

class EmailLoginScreen extends StatefulWidget {
  const EmailLoginScreen({super.key, required this.onAuthenticate});

  final Future<String?> Function(
    String email,
    String password,
    String? username, {
    required bool isRegister,
  })
  onAuthenticate;

  @override
  State<EmailLoginScreen> createState() => _EmailLoginScreenState();
}

class _EmailLoginScreenState extends State<EmailLoginScreen> {
  final TextEditingController emailController = TextEditingController();
  final TextEditingController passwordController = TextEditingController();
  final TextEditingController usernameController = TextEditingController();
  AppLanguage selectedLanguage = AppLanguage.english;
  _AuthFlowMode _mode = _AuthFlowMode.landing;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    selectedLanguage = deviceDefaultLanguage();
  }

  @override
  void dispose() {
    emailController.dispose();
    passwordController.dispose();
    usernameController.dispose();
    super.dispose();
  }

  String t({required String en, required String tr}) {
    return localizedText(selectedLanguage, en: en, tr: tr);
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _handleSubmit() async {
    if (_isLoading) return;
    final email = emailController.text.trim().toLowerCase();
    final password = passwordController.text.trim();
    final username = _mode == _AuthFlowMode.register
        ? usernameController.text.trim()
        : null;
    setState(() {
      _isLoading = true;
    });
    final error = await widget.onAuthenticate(
      email,
      password,
      username?.isEmpty == true ? null : username,
      isRegister: _mode == _AuthFlowMode.register,
    );
    setState(() {
      _isLoading = false;
    });
    if (error != null) {
      _showMessage(error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLanding = _mode == _AuthFlowMode.landing;
    final isRegister = _mode == _AuthFlowMode.register;
    final title = isLanding
        ? t(en: 'Welcome', tr: 'HoÅŸ Geldiniz')
        : isRegister
        ? t(en: 'Create a new account', tr: 'Yeni Hesap OluÅŸtur')
        : t(en: 'Welcome back', tr: 'HoÅŸ Geldiniz');
    final submitLabel = isRegister
        ? t(en: 'Create account', tr: 'Hesap OluÅŸtur')
        : t(en: 'Sign in', tr: 'GiriÅŸ Yap');

    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              const Color(0xFF6366F1).withOpacity(0.1),
              const Color(0xFFEC4899).withOpacity(0.1),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ShaderMask(
                    shaderCallback: (bounds) => LinearGradient(
                      colors: [
                        const Color(0xFF6366F1),
                        const Color(0xFFEC4899),
                      ],
                    ).createShader(bounds),
                    child: const Text(
                      'Cadence',
                      style: TextStyle(
                        fontSize: 48,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (!isLanding)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () {
                          setState(() {
                            _mode = _AuthFlowMode.landing;
                          });
                        },
                        icon: const Icon(Icons.arrow_back),
                        label: Text(t(en: 'Back', tr: 'Geri')),
                      ),
                    ),
                  const SizedBox(height: 8),
                  Text(
                    title,
                    style: const TextStyle(
                      color: Color(0xFF334155),
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 10),
                  if (isLanding)
                    Text(
                      t(
                        en: 'Enter your email to continue.',
                        tr: 'Devam etmek iÃ§in e-postanÄ±zÄ± girin.',
                      ),
                      style: const TextStyle(
                        color: Color(0xFF475569),
                        fontSize: 16,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: emailController,
                    keyboardType: TextInputType.emailAddress,
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: Theme.of(context).colorScheme.surface,
                      labelText: t(en: 'Email', tr: 'E-posta'),
                      hintText: 'name@example.com',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  if (isRegister) ...[
                    const SizedBox(height: 16),
                    TextField(
                      controller: usernameController,
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: Theme.of(context).colorScheme.surface,
                        labelText: t(en: 'Username', tr: 'KullanÄ±cÄ± adÄ±'),
                        hintText: t(en: 'e.g. Mehmet', tr: 'Ã¶r. Mehmet'),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  TextField(
                    controller: passwordController,
                    obscureText: true,
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: Theme.of(context).colorScheme.surface,
                      labelText: t(en: 'Password', tr: 'Åifre'),
                      hintText: t(en: 'Enter password', tr: 'Åifre girin'),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (isLanding)
                    Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton(
                                onPressed: () {
                                  setState(() {
                                    _mode = _AuthFlowMode.login;
                                  });
                                },
                                style: FilledButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 16,
                                  ),
                                  backgroundColor: const Color(0xFF6366F1),
                                ),
                                child: Text(
                                  t(en: 'Sign in', tr: 'GiriÅŸ Yap'),
                                  style: const TextStyle(fontSize: 16),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () {
                                  setState(() {
                                    _mode = _AuthFlowMode.register;
                                  });
                                },
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 16,
                                  ),
                                  side: const BorderSide(
                                    color: Color(0xFF6366F1),
                                  ),
                                ),
                                child: Text(
                                  t(en: 'Create account', tr: 'Hesap OluÅŸtur'),
                                  style: const TextStyle(fontSize: 16),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Text(
                          t(
                            en: 'Or use Google to sign in quickly.',
                            tr: 'HÄ±zlÄ±ca giriÅŸ yapmak iÃ§in Google kullan.',
                          ),
                          style: const TextStyle(
                            color: Color(0xFF475569),
                            fontSize: 14,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    )
                  else
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _handleSubmit,
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          backgroundColor: const Color(0xFF6366F1),
                        ),
                        child: _isLoading
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                  valueColor: AlwaysStoppedAnimation(
                                    Colors.white,
                                  ),
                                  strokeWidth: 2,
                                ),
                              )
                            : Text(
                                submitLabel,
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                      ),
                    ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class TodayTab extends StatelessWidget {
  const TodayTab({
    super.key,
    required this.language,
    required this.dueReviews,
    required this.habits,
    required this.waterCount,
    required this.hydrationGoalLiters,
    required this.todayJournal,
    required this.onReviewDone,
    required this.onToggleHabit,
    required this.onAddWater,
    required this.onRemoveWater,
    required this.onSetWaterLevel,
    required this.onHydrationGoalChanged,
    required this.onSaveJournal,
    required this.onRequestWidget,
  });

  final AppLanguage language;
  final List<ReviewItem> dueReviews;
  final List<HabitItem> habits;
  final int waterCount;
  final int hydrationGoalLiters;
  final JournalEntry? todayJournal;
  final Future<void> Function(String id) onReviewDone;
  final Future<void> Function(String id) onToggleHabit;
  final Future<void> Function() onAddWater;
  final Future<void> Function() onRemoveWater;
  final Future<void> Function(int glasses) onSetWaterLevel;
  final Future<void> Function(int liters) onHydrationGoalChanged;
  final Future<void> Function(String content, String mood) onSaveJournal;
  final Future<void> Function(String providerName) onRequestWidget;

  @override
  Widget build(BuildContext context) {
    final consumedLiters = waterCount * glassLiters;
    final progressValue = hydrationGoalLiters > 0
        ? (consumedLiters / hydrationGoalLiters).clamp(0.0, 1.0)
        : 0.0;
    final remainingLiters = (hydrationGoalLiters - consumedLiters).clamp(
      0.0,
      double.infinity,
    );
    final goalReached =
        hydrationGoalLiters > 0 && consumedLiters >= hydrationGoalLiters;
    final nearGoal = progressValue >= 0.72 && !goalReached;
    // pendingHabits and effectiveGoal were removed to reduce analyzer warnings;
    // keep calculations above for UI values only.

    final cardGradient = goalReached
        ? const LinearGradient(
            colors: [Color(0xFFDCFCE7), Color(0xFFE6FFFB)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          )
        : nearGoal
        ? const LinearGradient(
            colors: [Color(0xFFE0F2FE), Color(0xFFD1FAE5)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          )
        : const LinearGradient(
            colors: [Color(0xFFE0F7FF), Color(0xFFF0F9FF)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          );

    final progressGradient = goalReached
        ? const LinearGradient(
            colors: [Color(0xFF4ADE80), Color(0xFF10B981)],
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
          )
        : nearGoal
        ? const LinearGradient(
            colors: [Color(0xFF7DD3FC), Color(0xFF34D399)],
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
          )
        : const LinearGradient(
            colors: [Color(0xFF7DD3FC), Color(0xFF38BDF8)],
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
          );

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ModernCard(
            gradient: cardGradient,
            child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: goalReached
                          ? const LinearGradient(
                              colors: [Color(0xFF34D399), Color(0xFF10B981)],
                            )
                          : nearGoal
                          ? const LinearGradient(
                              colors: [Color(0xFF7DD3FC), Color(0xFF34D399)],
                            )
                          : const LinearGradient(
                              colors: [Color(0xFF7DD3FC), Color(0xFF38BDF8)],
                            ),
                      boxShadow: [
                        BoxShadow(
                          color:
                              (goalReached
                                      ? const Color(0xFF10B981)
                                      : const Color(0xFF38BDF8))
                                  .withOpacity(0.25),
                          blurRadius: 14,
                          offset: const Offset(0, 7),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.water_drop_rounded,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SectionHeading(
                      title: localizedText(
                        language,
                        en: 'Water tracking',
                        tr: 'Su Takibi',
                      ),
                      subtitle: localizedText(
                        language,
                        en: 'Tap the glass to set your intake',
                        tr: 'BardaÄŸa dokunup seviyeyi ayarla',
                      ),
                    ),
                  ),
                  if (!kIsWeb && Platform.isAndroid)
                    IconButton(
                      tooltip: localizedText(
                        language,
                        en: 'Add water widget to home screen',
                        tr: 'Su widget’ını ana ekrana ekle',
                      ),
                      onPressed: () => unawaited(
                        onRequestWidget('WaterAppWidgetProvider'),
                      ),
                      icon: const Icon(Icons.add_to_home_screen_rounded),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    consumedLiters.toStringAsFixed(2),
                    style: TextStyle(
                      fontSize: 36,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -1.2,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 9),
                    child: Text(
                      'L',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: goalReached
                          ? const Color(0xFF10B981).withOpacity(0.12)
                          : nearGoal
                          ? const Color(0xFF34D399).withOpacity(0.11)
                          : const Color(0xFF0EA5E9).withOpacity(0.10),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      goalReached
                          ? localizedText(
                              language,
                              en: 'Goal reached',
                              tr: 'Hedef tamam',
                            )
                          : '${remainingLiters.toStringAsFixed(2)} ${localizedText(language, en: 'L left', tr: 'L kaldı', es: 'L restantes', de: 'L übrig', ru: 'л осталось', fr: 'L restants')}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: goalReached
                            ? const Color(0xFF047857)
                            : Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      localizedText(
                        language,
                        en: 'Daily target',
                        tr: 'GÃ¼nlÃ¼k hedef',
                      ),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: localizedText(
                      language,
                      en: 'Set hydration goal',
                      tr: 'Su hedefini ayarla',
                    ),
                    onPressed: () {
                      showModalBottomSheet(
                        context: context,
                        isScrollControlled: true,
                        backgroundColor: Colors.transparent,
                        builder: (bottomSheetContext) {
                          return Container(
                            padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.surface,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(28),
                              ),
                            ),
                            child: SafeArea(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Center(
                                    child: Container(
                                      width: 42,
                                      height: 5,
                                      decoration: BoxDecoration(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant
                                            .withOpacity(0.35),
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 18),
                                  Text(
                                    localizedText(
                                      language,
                                      en: 'Hydration goal',
                                      tr: 'Su hedefi',
                                    ),
                                    style: TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w800,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurface,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Wrap(
                                    spacing: 10,
                                    runSpacing: 10,
                                    children: [1, 2, 3, 4, 5].map((goal) {
                                      final isSelected =
                                          hydrationGoalLiters == goal;
                                      return ChoiceChip(
                                        label: Text('$goal L'),
                                        selected: isSelected,
                                        onSelected: (_) {
                                          Navigator.of(
                                            bottomSheetContext,
                                          ).pop();
                                          unawaited(
                                            onHydrationGoalChanged(goal),
                                          );
                                        },
                                        showCheckmark: false,
                                        selectedColor: Theme.of(
                                          context,
                                        ).colorScheme.primary,
                                        labelStyle: TextStyle(
                                          color: isSelected
                                              ? Colors.white
                                              : Theme.of(
                                                  context,
                                                ).colorScheme.onSurfaceVariant,
                                          fontWeight: FontWeight.w700,
                                        ),
                                        backgroundColor: Theme.of(context)
                                            .colorScheme
                                            .surfaceVariant
                                            .withOpacity(0.55),
                                      );
                                    }).toList(),
                                  ),
                                  const SizedBox(height: 16),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: FilledButton.tonal(
                                          onPressed: () => Navigator.of(
                                            bottomSheetContext,
                                          ).pop(),
                                          child: Text(
                                            localizedText(
                                              language,
                                              en: 'Close',
                                              tr: 'Kapat',
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      );
                    },
                    icon: const Icon(Icons.settings_rounded),
                    style: IconButton.styleFrom(
                      backgroundColor: Theme.of(
                        context,
                      ).colorScheme.primary.withOpacity(0.12),
                      foregroundColor: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              LayoutBuilder(
                builder: (context, boxConstraints) {
                  final maxWidth = boxConstraints.maxWidth;
                  final cupWidth = (maxWidth * 0.34).clamp(110.0, 150.0);
                  final cupHeight = (cupWidth * 1.72).clamp(190.0, 250.0);

                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      HydrationGlass(
                        key: const ValueKey('hydration_glass'),
                        goalLiters: hydrationGoalLiters,
                        progressValue: progressValue,
                        progressGradient: progressGradient,
                        width: cupWidth,
                        height: cupHeight,
                        onLevelSelected: (glasses) =>
                            unawaited(onSetWaterLevel(glasses)),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              localizedText(
                                language,
                                en: 'Tap on the glass to set the exact level.',
                                tr: 'BardaÄŸa dokunup tam seviyeyi ayarla.',
                              ),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: Theme.of(
                                  context,
                                ).colorScheme.primary.withOpacity(0.1),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '${consumedLiters.toStringAsFixed(2)} / ${hydrationGoalLiters.toStringAsFixed(0)} L',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                              ),
                            ),
                            Text(
                              localizedText(
                                language,
                                en: 'Target ceiling: ${hydrationGoalLiters.toStringAsFixed(0)} L',
                                tr: 'Hedef tavan: ${hydrationGoalLiters.toStringAsFixed(0)} L',
                                es: 'Límite objetivo: ${hydrationGoalLiters.toStringAsFixed(0)} L',
                                de: 'Obergrenze: ${hydrationGoalLiters.toStringAsFixed(0)} L',
                                ru: 'Целевой предел: ${hydrationGoalLiters.toStringAsFixed(0)} л',
                                fr: 'Limite cible: ${hydrationGoalLiters.toStringAsFixed(0)} L',
                              ),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
            ),
        ),
        const SizedBox(height: 16),
        JournalEntryEditorCard(
          language: language,
          initialEntry: todayJournal,
          onSave: onSaveJournal,
          onRequestWidget: () => onRequestWidget('JournalAppWidgetProvider'),
        ),
        const SizedBox(height: 16),
        ModernCard(
          gradient: LinearGradient(
            colors: [const Color(0xFFEFF6FF), const Color(0xFFF0FDF4)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: SectionHeading(
                      title: localizedText(
                        language,
                        en: 'Streak analytics & momentum',
                        tr: 'Seri analizleri & istikrar',
                      ),
                      subtitle: localizedText(
                        language,
                        en: 'Track your daily consistency and habit heatmaps',
                        tr: 'Günlük istikrarını ve alışkanlık haritanı takip et',
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF59E0B).withOpacity(0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('🔥', style: TextStyle(fontSize: 14)),
                        const SizedBox(width: 4),
                        Text(
                          '${habits.isEmpty ? 0 : habits.map((h) => computeStreak(h.completedDays)).fold(0, (a, b) => a > b ? a : b)} ${localizedText(language, en: 'Days', tr: 'Gün')}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 13,
                            color: Color(0xFFD97706),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (habits.isEmpty)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      localizedText(
                        language,
                        en: 'No habits tracked yet. Add habits to build streaks!',
                        tr: 'Henüz takip edilen alışkanlık yok. Seri oluşturmak için alışkanlık ekle!',
                      ),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 13,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              else
                ...habits.map((habit) {
                  final streak = computeStreak(habit.completedDays);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 14.0),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Theme.of(
                          context,
                        ).colorScheme.surface.withOpacity(0.8),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: Theme.of(
                            context,
                          ).colorScheme.outline.withOpacity(0.15),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                habit.name,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurface,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: streak > 0
                                      ? const Color(
                                          0xFF10B981,
                                        ).withOpacity(0.15)
                                      : Theme.of(
                                          context,
                                        ).colorScheme.surfaceVariant,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '$streak ${localizedText(language, en: 'days streak', tr: 'gün seri')}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: streak > 0
                                        ? const Color(0xFF047857)
                                        : Theme.of(
                                            context,
                                          ).colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          HabitStreakChart(habit: habit, days: 21),
                        ],
                      ),
                    ),
                  );
                }),
            ],
          ),
        ),
      ],
    );
  }
}

class JournalEntryEditorCard extends StatefulWidget {
  const JournalEntryEditorCard({
    super.key,
    required this.language,
    required this.initialEntry,
    required this.onSave,
    required this.onRequestWidget,
  });

  final AppLanguage language;
  final JournalEntry? initialEntry;
  final Future<void> Function(String content, String mood) onSave;
  final Future<void> Function() onRequestWidget;

  @override
  State<JournalEntryEditorCard> createState() => _JournalEntryEditorCardState();
}

class _JournalEntryEditorCardState extends State<JournalEntryEditorCard> {
  final TextEditingController _controller = TextEditingController();
  bool _saving = false;
  bool _saved = false;
  Timer? _saveFeedbackTimer;

  @override
  void initState() {
    super.initState();
    _controller.text = widget.initialEntry?.content ?? '';
  }

  @override
  void didUpdateWidget(covariant JournalEntryEditorCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldContent = oldWidget.initialEntry?.content ?? '';
    final newContent = widget.initialEntry?.content ?? '';
    if (oldContent != newContent) {
      _controller.text = newContent;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _saveFeedbackTimer?.cancel();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _saved = false;
    });
    try {
      await widget.onSave(_controller.text.trim(), 'neutral');
      if (mounted) {
        setState(() => _saved = true);
        _saveFeedbackTimer?.cancel();
        _saveFeedbackTimer = Timer(const Duration(milliseconds: 1400), () {
          if (mounted) {
            setState(() => _saved = false);
          }
        });
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ModernCard(
        gradient: LinearGradient(
          colors: [
            const Color(0xFF10B981).withOpacity(0.12),
            const Color(0xFF14B8A6).withOpacity(0.08),
          ],
        ),
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: SectionHeading(
                  title: localizedText(
                    widget.language,
                    en: 'Daily journal',
                    tr: 'GÃ¼nlÃ¼k',
                  ),
                  subtitle: localizedText(
                    widget.language,
                    en: 'Write your thoughts for today',
                    tr: 'BugÃ¼n iÃ§in dÃ¼ÅŸÃ¼ncelerinizi yazÄ±n',
                  ),
                ),
              ),
              if (!kIsWeb && Platform.isAndroid)
                IconButton(
                  tooltip: localizedText(
                    widget.language,
                    en: 'Add journal widget to home screen',
                    tr: 'Günlük widget’ını ana ekrana ekle',
                  ),
                  onPressed: () => unawaited(widget.onRequestWidget()),
                  icon: const Icon(Icons.add_to_home_screen_rounded),
                ),
            ],
          ),
          TextField(
            controller: _controller,
            minLines: 3,
            maxLines: 5,
            decoration: InputDecoration(
              hintText: localizedText(
                widget.language,
                en: 'Write what happened today...',
                tr: 'BugÃ¼n neler olduÄŸunu yazÄ±n...',
              ),
            ),
          ),
          const SizedBox(height: 12),
          AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: _saved
                  ? const LinearGradient(
                      colors: [Color(0xFF10B981), Color(0xFF059669)],
                    )
                  : _saving
                  ? const LinearGradient(
                      colors: [Color(0xFF14B8A6), Color(0xFF0EA5E9)],
                    )
                  : const LinearGradient(
                      colors: [Color(0xFF10B981), Color(0xFF14B8A6)],
                    ),
              boxShadow: [
                BoxShadow(
                  color:
                      (_saved || _saving
                              ? const Color(0xFF10B981)
                              : const Color(0xFF14B8A6))
                          .withOpacity(0.28),
                  blurRadius: 14,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: _saving ? null : _save,
                borderRadius: BorderRadius.circular(18),
                splashColor: Colors.white.withOpacity(0.18),
                highlightColor: Colors.white.withOpacity(0.08),
                child: AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: SizedBox(
                    height: 52,
                    child: Center(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 180),
                        child: Row(
                          key: ValueKey<String>(
                            _saving ? 'saving' : (_saved ? 'saved' : 'idle'),
                          ),
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (_saving)
                              const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    Colors.white,
                                  ),
                                ),
                              )
                            else if (_saved)
                              const Icon(
                                Icons.check_rounded,
                                color: Colors.white,
                              )
                            else
                              const Icon(
                                Icons.save_rounded,
                                color: Colors.white,
                              ),
                            const SizedBox(width: 10),
                            Text(
                              _saving
                                  ? localizedText(
                                      widget.language,
                                      en: 'Saving...',
                                      tr: 'Kaydediliyor...',
                                    )
                                  : _saved
                                  ? localizedText(
                                      widget.language,
                                      en: 'Saved',
                                      tr: 'Kaydedildi',
                                    )
                                  : localizedText(
                                      widget.language,
                                      en: 'Save entry',
                                      tr: 'Kaydet',
                                    ),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
        ),
    );
  }
}

class HabitStreakChart extends StatelessWidget {
  const HabitStreakChart({super.key, required this.habit, this.days = 21});

  final HabitItem habit;
  final int days;

  @override
  Widget build(BuildContext context) {
    final start = DateTime.now().subtract(Duration(days: days - 1));
    final marks = <bool>[];
    for (var i = 0; i < days; i++) {
      marks.add(
        habit.completedDays.contains(dayKey(start.add(Duration(days: i)))),
      );
    }
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: marks
          .map(
            (done) => Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: done ? const Color(0xFF10B981) : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: done
                      ? const Color(0xFF047857)
                      : const Color(0xFFCBD5E1),
                  width: 1.2,
                ),
                boxShadow: done
                    ? [
                        BoxShadow(
                          color: const Color(0xFF10B981).withOpacity(0.22),
                          blurRadius: 4,
                          offset: const Offset(0, 2),
                        ),
                      ]
                    : null,
              ),
            ),
          )
          .toList(),
    );
  }
}

class HabitsTab extends StatefulWidget {
  const HabitsTab({
    super.key,
    required this.language,
    required this.habits,
    required this.onAddHabit,
    required this.onToggleHabit,
    required this.onDeleteHabit,
    required this.onSetHabitAlarm,
  });

  final AppLanguage language;
  final List<HabitItem> habits;
  final Future<void> Function(String name, int targetMinutes) onAddHabit;
  final Future<void> Function(String id) onToggleHabit;
  final Future<void> Function(String habitId) onDeleteHabit;
  final Future<void> Function(String habitId, TimeOfDay time, String soundLabel)
  onSetHabitAlarm;

  @override
  State<HabitsTab> createState() => _HabitsTabState();
}

class _HabitsTabState extends State<HabitsTab> {
  bool _showCompleted = true;

  Future<void> _pickAlarm(String habitId) async {
    var selectedTime = TimeOfDay.now();
    var selectedSound = alarmSoundLabels.first;

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return AlertDialog(
              title: Text(
                localizedText(
                  widget.language,
                  en: 'Set habit alarm',
                  tr: 'AlÄ±ÅŸkanlÄ±k alarmÄ± ayarla',
                ),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      localizedText(
                        widget.language,
                        en: 'Alarm time',
                        tr: 'Alarm saati',
                      ),
                    ),
                    subtitle: Text(selectedTime.format(context)),
                    onTap: () async {
                      final picked = await showTimePicker(
                        context: context,
                        initialTime: selectedTime,
                      );
                      if (picked != null) {
                        setModalState(() => selectedTime = picked);
                      }
                    },
                  ),
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: selectedSound,
                          decoration: InputDecoration(
                            labelText: localizedText(
                              widget.language,
                              en: 'Alarm sound',
                              tr: 'Alarm sesi',
                            ),
                          ),
                          items: alarmSoundLabels
                              .map(
                                (sound) => DropdownMenuItem(
                                  value: sound,
                                  child: Text(sound),
                                ),
                              )
                              .toList(),
                          onChanged: (value) {
                            if (value != null) {
                              setModalState(() => selectedSound = value);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        icon: const Icon(Icons.play_arrow),
                        tooltip: localizedText(
                          widget.language,
                          en: 'Preview sound',
                          tr: 'Sesi Ã¶nizle',
                        ),
                        onPressed: () {
                          ReminderService.instance.previewAlarmSound(
                            selectedSound,
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text(
                    localizedText(widget.language, en: 'Cancel', tr: 'Ä°ptal'),
                  ),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(
                    ctx,
                  ).pop({'time': selectedTime, 'sound': selectedSound}),
                  child: Text(
                    localizedText(widget.language, en: 'Save', tr: 'Kaydet'),
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    if (result != null && result['time'] != null) {
      await widget.onSetHabitAlarm(
        habitId,
        result['time'] as TimeOfDay,
        result['sound'] as String,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = dayKey(DateTime.now());
    final completedToday = widget.habits
        .where((habit) => habit.completedDays.contains(today))
        .length;
    final bestStreak = widget.habits.isEmpty
        ? 0
        : widget.habits
              .map((habit) => computeStreak(habit.completedDays))
              .reduce((a, b) => a > b ? a : b);
    final visibleHabits =
        List<HabitItem>.from(
          widget.habits.where(
            (habit) => _showCompleted || !habit.completedDays.contains(today),
          ),
        )..sort((a, b) {
          final aDone = a.completedDays.contains(today) ? 1 : 0;
          final bDone = b.completedDays.contains(today) ? 1 : 0;
          if (aDone != bDone) {
            return aDone.compareTo(bDone);
          }
          final aStreak = computeStreak(a.completedDays);
          final bStreak = computeStreak(b.completedDays);
          if (aStreak != bStreak) {
            return bStreak.compareTo(aStreak);
          }
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ModernCard(
          gradient: const LinearGradient(
            colors: [Color(0xFFFDE68A), Color(0xFFF8FAFC)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeading(
                title: localizedText(
                  widget.language,
                  en: 'Habits',
                  tr: 'AlÄ±ÅŸkanlÄ±klar',
                ),
                subtitle: localizedText(
                  widget.language,
                  en: 'Small wins, steady momentum',
                  tr: 'KÃ¼Ã§Ã¼k kazanÃ§lar, dÃ¼zenli ivme',
                ),
              ),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  StatChip(
                    icon: Icons.check_circle_rounded,
                    label: '$completedToday',
                    subtitle: localizedText(
                      widget.language,
                      en: 'done today',
                      tr: 'bugÃ¼n tamamlandÄ±',
                    ),
                    color: const Color(0xFF10B981),
                  ),
                  StatChip(
                    icon: Icons.local_fire_department_rounded,
                    label: '$bestStreak',
                    subtitle: localizedText(
                      widget.language,
                      en: 'best streak',
                      tr: 'en iyi seri',
                    ),
                    color: const Color(0xFFFF6D00),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Material(
                color: Colors.transparent,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: Text(
                        localizedText(widget.language, en: 'All', tr: 'TÃ¼mÃ¼'),
                      ),
                      selected: _showCompleted,
                      onSelected: (_) => setState(() => _showCompleted = true),
                      selectedColor: Theme.of(
                        context,
                      ).colorScheme.primary.withOpacity(0.18),
                      backgroundColor: Theme.of(
                        context,
                      ).colorScheme.surface.withOpacity(0.55),
                    ),
                    ChoiceChip(
                      label: Text(
                        localizedText(
                          widget.language,
                          en: 'Active only',
                          tr: 'Sadece aÃ§Ä±k',
                        ),
                      ),
                      selected: !_showCompleted,
                      onSelected: (_) => setState(() => _showCompleted = false),
                      selectedColor: Theme.of(
                        context,
                      ).colorScheme.primary.withOpacity(0.18),
                      backgroundColor: Theme.of(
                        context,
                      ).colorScheme.surface.withOpacity(0.55),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (widget.habits.isEmpty)
          EmptyHint(
            text: localizedText(
              widget.language,
              en: 'No habits yet.',
              tr: 'HenÃ¼z alÄ±ÅŸkanlÄ±k yok.',
            ),
          ),
        ...visibleHabits.map((habit) {
          final doneToday = habit.completedDays.contains(today);
          final streak = computeStreak(habit.completedDays);
          final doneLast7 = List.generate(7, (index) {
            final day = dayKey(DateTime.now().subtract(Duration(days: index)));
            return habit.completedDays.contains(day) ? 1 : 0;
          }).reduce((a, b) => a + b);
          final weeklyProgress = (doneLast7 / 7).clamp(0.0, 1.0);
          final alarmLabel =
              habit.alarmEnabled &&
                  habit.alarmHour != null &&
                  habit.alarmMinute != null
              ? timeLabel(habit.alarmHour!, habit.alarmMinute!)
              : localizedText(
                  widget.language,
                  en: 'No reminder',
                  tr: 'HatÄ±rlatma yok',
                );

          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: ModernCard(
              gradient: LinearGradient(
                colors: [
                  Theme.of(context).colorScheme.surface.withOpacity(0.94),
                  Theme.of(
                    context,
                  ).colorScheme.surfaceVariant.withOpacity(0.82),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      GestureDetector(
                        onTap: () => widget.onToggleHabit(habit.id),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: doneToday
                                ? const Color(0xFF10B981)
                                : const Color(0xFFE2E8F0),
                            border: Border.all(
                              color: doneToday
                                  ? const Color(0xFF059669)
                                  : const Color(0xFFCBD5E1),
                              width: 1.8,
                            ),
                          ),
                          child: doneToday
                              ? const Icon(
                                  Icons.check_rounded,
                                  size: 18,
                                  color: Colors.white,
                                )
                              : null,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              habit.name,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: Theme.of(context).colorScheme.onSurface,
                                decoration: doneToday
                                    ? TextDecoration.lineThrough
                                    : TextDecoration.none,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              doneToday
                                  ? localizedText(
                                      widget.language,
                                      en: 'Done today',
                                      tr: 'BugÃ¼n tamamlandÄ±',
                                    )
                                  : localizedText(
                                      widget.language,
                                      en: 'Tap to mark done today',
                                      tr: 'BugÃ¼n tamamladÄ± olarak iÅŸaretle',
                                    ),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: doneToday
                                    ? const Color(0xFF10B981)
                                    : Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Icon(
                                  Icons.alarm_rounded,
                                  size: 14,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  alarmLabel,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => _pickAlarm(habit.id),
                        icon: const Icon(Icons.schedule_outlined),
                        tooltip: localizedText(
                          widget.language,
                          en: 'Set reminder',
                          tr: 'HatÄ±rlatma ayarla',
                        ),
                      ),
                      PopupMenuButton<String>(
                        icon: const Icon(Icons.more_vert_rounded),
                        itemBuilder: (context) => [
                          PopupMenuItem(
                            value: 'delete',
                            child: Text(
                              localizedText(
                                widget.language,
                                en: 'Delete',
                                tr: 'Sil',
                              ),
                            ),
                          ),
                        ],
                        onSelected: (value) async {
                          if (value != 'delete') return;
                          final confirmed = await showDialog<bool>(
                            context: context,
                            builder: (context) {
                              return AlertDialog(
                                title: Text(
                                  localizedText(
                                    widget.language,
                                    en: 'Delete habit',
                                    tr: 'AlÄ±ÅŸkanlÄ±ÄŸÄ± sil',
                                  ),
                                ),
                                content: Text(
                                  localizedText(
                                    widget.language,
                                    en: 'Are you sure you want to delete this habit?',
                                    tr: 'Bu alÄ±ÅŸkanlÄ±ÄŸÄ± silmek istediÄŸinizden emin misiniz?',
                                  ),
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.of(context).pop(false),
                                    child: Text(
                                      localizedText(
                                        widget.language,
                                        en: 'Cancel',
                                        tr: 'Ä°ptal',
                                      ),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.of(context).pop(true),
                                    child: Text(
                                      localizedText(
                                        widget.language,
                                        en: 'Delete',
                                        tr: 'Sil',
                                      ),
                                      style: TextStyle(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.error,
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          );
                          if (confirmed == true) {
                            await widget.onDeleteHabit(habit.id);
                          }
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Theme.of(
                              context,
                            ).colorScheme.primary.withOpacity(0.08),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${localizedText(widget.language, en: 'Streak', tr: 'Seri')}: $streak',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (habit.targetMinutes > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Theme.of(
                              context,
                            ).colorScheme.surfaceVariant.withOpacity(0.7),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${(habit.targetMinutes / 60).toStringAsFixed(1)}h',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: LinearProgressIndicator(
                      value: weeklyProgress.toDouble(),
                      minHeight: 10,
                      backgroundColor: Theme.of(
                        context,
                      ).colorScheme.surfaceVariant.withOpacity(0.4),
                      valueColor: AlwaysStoppedAnimation<Color>(
                        doneToday
                            ? const Color(0xFF10B981)
                            : const Color(0xFF7DD3FC),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  HabitStreakChart(habit: habit, days: 21),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}

class LibraryTab extends StatefulWidget {
  const LibraryTab({
    super.key,
    required this.language,
    required this.reviewItems,
    required this.onAddReviewItem,
    required this.onToggleReviewDone,
    required this.onDeleteReviewItem,
    required this.onRequestUpdateReview,
  });

  final AppLanguage language;
  final List<ReviewItem> reviewItems;
  final Future<void> Function(
    String title,
    List<int> intervalDays,
    int stageIndex,
  )
  onAddReviewItem;
  final Future<void> Function(String id, bool completed) onToggleReviewDone;
  final Future<void> Function(String id) onDeleteReviewItem;
  final Future<void> Function(ReviewItem review) onRequestUpdateReview;

  @override
  State<LibraryTab> createState() => _LibraryTabState();
}

class _LibraryTabState extends State<LibraryTab> {
  String _filter = 'all';

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final dueItems = widget.reviewItems.where((item) {
      final next = DateTime.tryParse(item.nextReviewAt);
      return next != null && !next.isAfter(now);
    }).toList();
    final ordered = List<ReviewItem>.from(widget.reviewItems)
      ..sort((a, b) => a.nextReviewAt.compareTo(b.nextReviewAt));
    final filtered = ordered.where((entry) {
      final next = DateTime.tryParse(entry.nextReviewAt);
      final isDue = next != null && !next.isAfter(now);
      switch (_filter) {
        case 'due':
          return isDue;
        case 'done':
          return !isDue;
        default:
          return true;
      }
    }).toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ModernCard(
          gradient: const LinearGradient(
            colors: [Color(0xFFE0E7FF), Color(0xFFF8FAFC)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeading(
                title: localizedText(
                  widget.language,
                  en: 'Spaced repetition',
                  tr: 'AralÄ±klÄ± tekrar',
                ),
                subtitle: localizedText(
                  widget.language,
                  en: 'Learn it once, revisit it with intention',
                  tr: 'Bir kez Ã¶ÄŸren, bilinÃ§li tekrar et',
                ),
              ),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  StatChip(
                    icon: Icons.today_rounded,
                    label: '${dueItems.length}',
                    subtitle: localizedText(
                      widget.language,
                      en: 'due',
                      tr: 'bekleyen',
                    ),
                    color: const Color(0xFF8B5CF6),
                  ),
                  StatChip(
                    icon: Icons.library_books_rounded,
                    label: '${widget.reviewItems.length}',
                    subtitle: localizedText(
                      widget.language,
                      en: 'items',
                      tr: 'Ã¶ÄŸeler',
                    ),
                    color: const Color(0xFF06B6D4),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Material(
          color: Colors.transparent,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: Text(
                  localizedText(widget.language, en: 'All', tr: 'TÃ¼mÃ¼'),
                ),
                selected: _filter == 'all',
                onSelected: (_) => setState(() => _filter = 'all'),
                selectedColor: Theme.of(
                  context,
                ).colorScheme.primary.withOpacity(0.15),
              ),
              ChoiceChip(
                label: Text(
                  localizedText(widget.language, en: 'Due', tr: 'Bekleyen'),
                ),
                selected: _filter == 'due',
                onSelected: (_) => setState(() => _filter = 'due'),
                selectedColor: Theme.of(
                  context,
                ).colorScheme.primary.withOpacity(0.15),
              ),
              ChoiceChip(
                label: Text(
                  localizedText(widget.language, en: 'Queued', tr: 'SÄ±rada'),
                ),
                selected: _filter == 'done',
                onSelected: (_) => setState(() => _filter = 'done'),
                selectedColor: Theme.of(
                  context,
                ).colorScheme.primary.withOpacity(0.15),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (filtered.isEmpty)
          EmptyHint(
            text: localizedText(
              widget.language,
              en: 'No review items yet.',
              tr: 'HenÃ¼z tekrar Ã¶ÄŸesi yok.',
            ),
          ),
        ...filtered.map((entry) {
          final next = DateTime.tryParse(entry.nextReviewAt);
          final isDue = next != null && !next.isAfter(now);
          final isToday = next != null && dayKey(next) == dayKey(now);
          final intervals = entry.intervalDays.isNotEmpty
              ? entry.intervalDays
              : spacedDays;
          final totalStages = intervals.length;
          final stageProgress = ((entry.stageIndex + 1) / totalStages)
              .clamp(0.0, 1.0)
              .toDouble();

          return Padding(
            key: ValueKey(entry.id),
            padding: const EdgeInsets.only(bottom: 10),
            child: ModernCard(
              gradient: LinearGradient(
                colors: [
                  isDue
                      ? const Color(0xFFFFF7ED).withOpacity(0.95)
                      : Theme.of(context).colorScheme.surface.withOpacity(0.94),
                  isDue
                      ? const Color(0xFFFDE68A).withOpacity(0.75)
                      : Theme.of(
                          context,
                        ).colorScheme.surfaceVariant.withOpacity(0.82),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 12,
                        height: 12,
                        margin: const EdgeInsets.only(top: 6),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isDue
                              ? const Color(0xFFF59E0B)
                              : const Color(0xFF94A3B8),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.title,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              isDue
                                  ? localizedText(
                                      widget.language,
                                      en: isToday
                                          ? 'Due today at ${timeLabel(next.hour, next.minute)}'
                                          : 'Due since ${dateTimeLabel(entry.nextReviewAt)}',
                                      tr: isToday
                                          ? 'BugÃ¼n ${timeLabel(next.hour, next.minute)}'
                                          : 'GÃ¼ncellendi: ${dateTimeLabel(entry.nextReviewAt)}',
                                    )
                                  : localizedText(
                                      widget.language,
                                      en: 'Next: ${dateTimeLabel(entry.nextReviewAt)}',
                                      tr: 'Sonraki: ${dateTimeLabel(entry.nextReviewAt)}',
                                    ),
                              style: TextStyle(
                                fontSize: 12,
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      PopupMenuButton<String>(
                        icon: const Icon(Icons.more_horiz_rounded),
                        itemBuilder: (context) => [
                          PopupMenuItem(
                            value: 'set_time',
                            child: Text(
                              localizedText(
                                widget.language,
                                en: 'Set time',
                                tr: 'Saati ayarla',
                              ),
                            ),
                          ),
                          PopupMenuItem(
                            value: 'delete',
                            child: Text(
                              localizedText(
                                widget.language,
                                en: 'Delete',
                                tr: 'Sil',
                              ),
                            ),
                          ),
                        ],
                        onSelected: (value) {
                          if (value == 'delete') {
                            widget.onDeleteReviewItem(entry.id);
                          } else if (value == 'set_time') {
                            widget.onRequestUpdateReview(entry);
                          }
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (entry.attachmentPath != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: InkWell(
                        onTap: () => _openAttachment(
                          context,
                          entry.attachmentPath!,
                          language: widget.language,
                        ),
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: Theme.of(
                              context,
                            ).colorScheme.surface.withOpacity(0.08),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: Theme.of(
                                context,
                              ).colorScheme.outline.withOpacity(0.2),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.attach_file_rounded, size: 18),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  _fileNameFromPath(entry.attachmentPath!),
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const Icon(Icons.open_in_new_rounded, size: 18),
                            ],
                          ),
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Theme.of(
                              context,
                            ).colorScheme.primary.withOpacity(0.08),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            entry.missedCount > 0
                                ? localizedText(
                                    widget.language,
                                    en: 'Missed ${entry.missedCount} day(s)',
                                    tr: '${entry.missedCount} gÃ¼n kaÃ§Ä±rÄ±ldÄ±',
                                  )
                                : localizedText(
                                    widget.language,
                                    en: 'Stage ${entry.stageIndex < intervals.length ? entry.stageIndex + 1 : intervals.length}/${intervals.length}',
                                    tr: 'AÅŸama ${entry.stageIndex < intervals.length ? entry.stageIndex + 1 : intervals.length}/${intervals.length}',
                                  ),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (ctx) => ReviewDetailScreen(
                                reviewItem: entry,
                                language: widget.language,
                              ),
                            ),
                          );
                        },
                        child: Text(
                          localizedText(
                            widget.language,
                            en: 'Details',
                            tr: 'Detay',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: LinearProgressIndicator(
                      value: stageProgress,
                      minHeight: 10,
                      backgroundColor: Theme.of(
                        context,
                      ).colorScheme.surfaceVariant.withOpacity(0.35),
                      valueColor: AlwaysStoppedAnimation<Color>(
                        isDue
                            ? const Color(0xFFF59E0B)
                            : const Color(0xFF8B5CF6),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Checkbox(
                        value: !isDue,
                        onChanged: isDue
                            ? (_) => widget.onToggleReviewDone(entry.id, isDue)
                            : null,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          localizedText(
                            widget.language,
                            en: isDue ? 'Mark review done' : 'Review not due',
                            tr: isDue
                                ? 'Ä°ncelemeyi tamamla'
                                : 'Tekrar gÃ¼nÃ¼ deÄŸil',
                          ),
                          style: TextStyle(
                            color: isDue
                                ? Theme.of(context).colorScheme.onSurface
                                : Theme.of(
                                    context,
                                  ).colorScheme.onSurface.withOpacity(0.5),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}

class ProfileTab extends StatefulWidget {
  const ProfileTab({
    super.key,
    required this.language,
    required this.habits,
    required this.waterByDay,
    required this.hydrationGoalLiters,
    required this.completedHabitTitlesByDay,
    required this.journalEntries,
    required this.alarms,
    required this.onAddAlarm,
    required this.onToggleAlarm,
    required this.onDeleteAlarm,
    required this.onRequestAddAlarm,
  });

  final AppLanguage language;
  final List<HabitItem> habits;
  final Map<String, int> waterByDay;
  final int hydrationGoalLiters;
  final Map<String, List<String>> completedHabitTitlesByDay;
  final List<JournalEntry> journalEntries;
  final List<AlarmItem> alarms;
  final Future<void> Function({
    required String label,
    required TimeOfDay time,
    required AlarmRepeat repeat,
    required String soundLabel,
  })
  onAddAlarm;
  final Future<void> Function(String alarmId, bool enabled) onToggleAlarm;
  final Future<void> Function(String alarmId) onDeleteAlarm;
  final Future<void> Function() onRequestAddAlarm;

  @override
  State<ProfileTab> createState() => _ProfileTabState();
}

class _ProfileTabState extends State<ProfileTab> {
  DateTime _selectedOverviewDate = DateTime.now();

  Future<void> _pickOverviewDate() async {
    final entryDays = <String>{
      ...widget.journalEntries.map((entry) => entry.dateKey),
      ...widget.waterByDay.entries
          .where((entry) => entry.value > 0)
          .map((entry) => entry.key),
      ...widget.habits.expand((habit) => habit.completedDays),
      ...widget.completedHabitTitlesByDay.keys,
    };

    final picked = await showDialog<DateTime>(
      context: context,
      builder: (context) {
        return _EntryCalendarDialog(
          initialDate: _selectedOverviewDate,
          firstDate: DateTime(2020),
          lastDate: DateTime.now().add(const Duration(days: 365)),
          highlightedDayKeys: entryDays,
          language: widget.language,
        );
      },
    );

    if (picked != null) {
      setState(() {
        _selectedOverviewDate = picked;
      });
    }
  }

  JournalEntry? _journalEntryForDate(String dayKeyValue) {
    try {
      return widget.journalEntries.firstWhere(
        (entry) => entry.dateKey == dayKeyValue,
      );
    } catch (_) {
      return null;
    }
  }

  void _showOverviewDetailsDialog(
    BuildContext context,
    String title,
    List<String> items,
    String emptyMessage,
  ) {
    showDialog<void>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: double.maxFinite,
            child: items.isEmpty
                ? Text(emptyMessage)
                : ListView.separated(
                    shrinkWrap: true,
                    itemCount: items.length,
                    separatorBuilder: (context, _) => const Divider(height: 16),
                    itemBuilder: (context, index) {
                      return Text(items[index]);
                    },
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(
                localizedText(widget.language, en: 'Close', tr: 'Kapat'),
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final today = dayKey(DateTime.now());
    final selectedKey = dayKey(_selectedOverviewDate);
    final selectedJournalEntry = _journalEntryForDate(selectedKey);
    final selectedWater = widget.waterByDay[selectedKey] ?? 0;
    final selectedWaterLiters = selectedWater * glassLiters;
    final selectedHabits = widget.habits
        .where((habit) => habit.completedDays.contains(selectedKey))
        .toList();
    final selectedHabitCompletedTitles =
        widget.completedHabitTitlesByDay[selectedKey] ?? [];
    String habitHistoryLabel(HabitItem habit) {
      if (habit.targetMinutes <= 0) {
        return habit.name;
      }
      return '${habit.name} - ${(habit.targetMinutes / 60).toStringAsFixed(1)}h';
    }

    final selectedHabitDetailsByTitle = <String, String>{
      for (final title in selectedHabitCompletedTitles) title: title,
      for (final habit in selectedHabits) habit.name: habitHistoryLabel(habit),
    };
    final selectedHabitDetailItems = selectedHabitDetailsByTitle.values.toList(
      growable: false,
    );
    final selectedHabitsDone = selectedHabitDetailsByTitle.length;
    final hydrationDays = widget.waterByDay.values
        .where(
          (value) => widget.hydrationGoalLiters > 0
              ? value * glassLiters >= widget.hydrationGoalLiters
              : false,
        )
        .length;
    final habitsDone = widget.habits
        .where((habit) => habit.completedDays.contains(today))
        .length;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ModernCard(
          gradient: LinearGradient(
            colors: [
              Theme.of(context).colorScheme.surface.withOpacity(0.95),
              Theme.of(context).colorScheme.surfaceVariant.withOpacity(0.8),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeading(
                title: localizedText(
                  widget.language,
                  en: 'Profile',
                  tr: 'Profil',
                ),
                subtitle: localizedText(
                  widget.language,
                  en: 'Your progress, routine and reminders',
                  tr: 'Ä°lerlemeniz, rutininiz ve hatÄ±rlatmalarÄ±nÄ±z',
                ),
              ),
              Text(
                localizedText(
                  widget.language,
                  en: 'Overview',
                  tr: 'Genel durum',
                ),
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 10),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                childAspectRatio: 1.6,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                children: [
                  _OverviewItemCard(
                    icon: Icons.local_drink,
                    label: localizedText(
                      widget.language,
                      en: 'Completed hydration goal days',
                      tr: 'Su alÄ±m hedefi tamamlanan gÃ¼nler',
                    ),
                    value: '$hydrationDays',
                    color: const Color(0xFF0EA5E9),
                  ),
                  _OverviewItemCard(
                    icon: Icons.task_alt,
                    label: localizedText(
                      widget.language,
                      en: 'Completed Habits',
                      tr: 'Tamamlanan AlÄ±ÅŸkanlÄ±klar',
                    ),
                    value: '$habitsDone',
                    color: const Color(0xFFF59E0B),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        ModernCard(
          gradient: LinearGradient(
            colors: [
              Theme.of(context).colorScheme.surface.withOpacity(0.95),
              Theme.of(context).colorScheme.surfaceVariant.withOpacity(0.8),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: SectionHeading(
                      title: localizedText(
                        widget.language,
                        en: 'Daily history',
                        tr: 'GÃ¼nlÃ¼k Ã¶zet',
                      ),
                      subtitle: localizedText(
                        widget.language,
                        en: 'See your activity and journal for any day',
                        tr: 'Her gÃ¼n iÃ§in etkinlik ve gÃ¼nlÃ¼ÄŸÃ¼ gÃ¶rÃ¼n',
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _pickOverviewDate,
                    icon: const Icon(Icons.calendar_today),
                  ),
                ],
              ),
              Row(
                children: [
                  IconButton(
                    onPressed: () {
                      setState(() {
                        _selectedOverviewDate = _selectedOverviewDate.subtract(
                          const Duration(days: 1),
                        );
                      });
                    },
                    icon: const Icon(Icons.arrow_back_ios),
                  ),
                  Expanded(
                    child: Text(
                      dateLabel(selectedKey),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () {
                      setState(() {
                        _selectedOverviewDate = _selectedOverviewDate.add(
                          const Duration(days: 1),
                        );
                      });
                    },
                    icon: const Icon(Icons.arrow_forward_ios),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  StatChip(
                    icon: Icons.local_drink,
                    label: '${selectedWaterLiters.toStringAsFixed(2)} L',
                    subtitle: localizedText(
                      widget.language,
                      en: 'liters',
                      tr: 'litre',
                    ),
                    color: const Color(0xFF0EA5E9),
                  ),
                  StatChip(
                    icon: Icons.check_circle,
                    label: '$selectedHabitsDone',
                    subtitle: localizedText(
                      widget.language,
                      en: 'habits done',
                      tr: 'tamamlanan alÄ±ÅŸkanlÄ±k',
                    ),
                    color: const Color(0xFFF59E0B),
                    onTap: () {
                      _showOverviewDetailsDialog(
                        context,
                        localizedText(
                          widget.language,
                          en: 'Completed habits',
                          tr: 'Tamamlanan alÄ±ÅŸkanlÄ±klar',
                        ),
                        selectedHabitDetailItems,
                        localizedText(
                          widget.language,
                          en: 'No habits completed on this day.',
                          tr: 'Bu gÃ¼n tamamlanan alÄ±ÅŸkanlÄ±k yok.',
                        ),
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (selectedJournalEntry != null) ...[
                Text(
                  localizedText(
                    widget.language,
                    en: 'Journal note',
                    tr: 'GÃ¼nlÃ¼k notu',
                  ),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  selectedJournalEntry.content.isEmpty
                      ? localizedText(
                          widget.language,
                          en: 'No journal text for this day.',
                          tr: 'Bu gÃ¼n iÃ§in gÃ¼nlÃ¼k metni yok.',
                        )
                      : selectedJournalEntry.content,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (ctx) => JournalDetailScreen(
                            entry: selectedJournalEntry,
                            language: widget.language,
                          ),
                        ),
                      );
                    },
                    child: Text(
                      localizedText(
                        widget.language,
                        en: 'Read journal',
                        tr: 'GÃ¼nlÃ¼ÄŸÃ¼ oku',
                      ),
                    ),
                  ),
                ),
              ] else ...[
                Text(
                  localizedText(
                    widget.language,
                    en: 'No journal entry for this date.',
                    tr: 'Bu tarih iÃ§in gÃ¼nlÃ¼k kaydÄ± yok.',
                  ),
                ),
              ],
            ],
          ),
        ),
        // Task and alarm widgets were removed from the profile screen.
      ],
    );
  }
}

class _EntryCalendarDialog extends StatefulWidget {
  const _EntryCalendarDialog({
    required this.initialDate,
    required this.firstDate,
    required this.lastDate,
    required this.highlightedDayKeys,
    required this.language,
  });

  final DateTime initialDate;
  final DateTime firstDate;
  final DateTime lastDate;
  final Set<String> highlightedDayKeys;
  final AppLanguage language;

  @override
  State<_EntryCalendarDialog> createState() => _EntryCalendarDialogState();
}

class _EntryCalendarDialogState extends State<_EntryCalendarDialog> {
  late DateTime displayedMonth;
  late DateTime selectedDate;

  static const _monthNamesEn = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  static const _monthNamesTr = [
    'Ocak',
    'Åubat',
    'Mart',
    'Nisan',
    'MayÄ±s',
    'Haziran',
    'Temmuz',
    'AÄŸustos',
    'EylÃ¼l',
    'Ekim',
    'KasÄ±m',
    'AralÄ±k',
  ];

  @override
  void initState() {
    super.initState();
    displayedMonth = DateTime(
      widget.initialDate.year,
      widget.initialDate.month,
    );
    selectedDate = widget.initialDate;
  }

  String _monthLabel() {
    final month = widget.language == AppLanguage.turkish
        ? _monthNamesTr[displayedMonth.month - 1]
        : _monthNamesEn[displayedMonth.month - 1];
    return '$month ${displayedMonth.year}';
  }

  List<String> get _weekdayLabels {
    return widget.language == AppLanguage.turkish
        ? ['P', 'S', 'Ã‡', 'P', 'C', 'C', 'P']
        : ['S', 'M', 'T', 'W', 'T', 'F', 'S'];
  }

  void _changeMonth(int monthDelta) {
    setState(() {
      displayedMonth = DateTime(
        displayedMonth.year,
        displayedMonth.month + monthDelta,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final firstOfMonth = DateTime(displayedMonth.year, displayedMonth.month, 1);
    final daysInMonth = DateTime(
      displayedMonth.year,
      displayedMonth.month + 1,
      0,
    ).day;
    final startOffset = firstOfMonth.weekday % 7;
    final rows = <TableRow>[];

    rows.add(
      TableRow(
        children: _weekdayLabels
            .map(
              (label) => Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    label,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            )
            .toList(),
      ),
    );

    var day = 1;
    while (day <= daysInMonth) {
      final cells = <Widget>[];
      for (var index = 0; index < 7; index += 1) {
        if (rows.length == 1 && index < startOffset) {
          cells.add(const SizedBox(height: 42));
          continue;
        }
        if (day > daysInMonth) {
          cells.add(const SizedBox(height: 42));
          continue;
        }

        final currentDate = DateTime(
          displayedMonth.year,
          displayedMonth.month,
          day,
        );
        final dayKeyValue = dayKey(currentDate);
        final hasEntry = widget.highlightedDayKeys.contains(dayKeyValue);
        final isWithinRange =
            !currentDate.isBefore(widget.firstDate) &&
            !currentDate.isAfter(widget.lastDate);
        final isSelected = dayKey(selectedDate) == dayKeyValue;

        final backgroundColor = isSelected
            ? Theme.of(context).colorScheme.primary
            : hasEntry
            ? Theme.of(context).colorScheme.primary.withOpacity(0.18)
            : Colors.transparent;
        final textColor = isSelected
            ? Colors.white
            : isWithinRange
            ? Theme.of(context).colorScheme.onSurface
            : Theme.of(context).colorScheme.onSurface.withOpacity(0.35);

        cells.add(
          GestureDetector(
            onTap: isWithinRange
                ? () {
                    setState(() {
                      selectedDate = currentDate;
                    });
                  }
                : null,
            child: Container(
              height: 42,
              margin: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: backgroundColor,
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Text(
                day.toString(),
                style: TextStyle(
                  color: textColor,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.normal,
                ),
              ),
            ),
          ),
        );

        day += 1;
      }
      rows.add(TableRow(children: cells));
    }

    return AlertDialog(
      title: Text(_monthLabel()),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              IconButton(
                onPressed: () => _changeMonth(-1),
                icon: const Icon(Icons.arrow_back_ios),
              ),
              Expanded(
                child: Text(
                  _monthLabel(),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                onPressed: () => _changeMonth(1),
                icon: const Icon(Icons.arrow_forward_ios),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Table(children: rows),
          const SizedBox(height: 12),
          Row(
            children: [
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.primary.withOpacity(0.18),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  localizedText(
                    widget.language,
                    en: 'Highlighted days have any journal, water, habit, or review activity.',
                    tr: 'Renkli gÃ¼nlerde gÃ¼nlÃ¼k, su, alÄ±ÅŸkanlÄ±k veya tekrar etkinliÄŸi var.',
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            localizedText(widget.language, en: 'Cancel', tr: 'Ä°ptal'),
          ),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(selectedDate),
          child: Text(localizedText(widget.language, en: 'OK', tr: 'Tamam')),
        ),
      ],
    );
  }
}

class LeaderboardTab extends StatelessWidget {
  const LeaderboardTab({super.key, required this.language});

  final AppLanguage language;

  @override
  Widget build(BuildContext context) {
    return const SizedBox.shrink();
  }
}

class SettingsTab extends StatefulWidget {
  const SettingsTab({
    super.key,
    required this.selectedTheme,
    required this.onThemeChanged,
    required this.hydrationGoalLiters,
    required this.onHydrationGoalChanged,
    required this.language,
    required this.onLanguageChanged,
    required this.appData,
  });

  final ThemeMode selectedTheme;
  final Future<void> Function(ThemeMode mode) onThemeChanged;
  final int hydrationGoalLiters;
  final Future<void> Function(int liters) onHydrationGoalChanged;
  final AppLanguage language;
  final Future<void> Function(AppLanguage language) onLanguageChanged;
  final AppData appData;

  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab> {
  late AppLanguage _language;

  @override
  void initState() {
    super.initState();
    // theme selection is driven by parent via `widget.selectedTheme`
    _language = widget.language;
  }

  @override
  void didUpdateWidget(covariant SettingsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.language != widget.language) {
      _language = widget.language;
    }
  }

  // Theme changes are handled by parent via `widget.onThemeChanged`.

  void _updateLanguage(AppLanguage language) {
    setState(() {
      _language = language;
    });
    widget.onLanguageChanged(language);
  }

  String _escapeCsv(String input) {
    final value = input.replaceAll('"', '""');
    return '"$value"';
  }

  Future<void> _exportCsv() async {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          localizedText(
            _language,
            en: 'Preparing CSV...',
            tr: 'CSV hazÄ±rlanÄ±yor...',
          ),
        ),
      ),
    );

    final app = widget.appData;
    final allDates = <String>{};
    allDates.addAll(app.journalEntries.map((entry) => entry.dateKey));
    allDates.addAll(app.waterByDay.keys);
    allDates.addAll(app.completedHabitTitlesByDay.keys);
    allDates.addAll(app.completedReviewTitlesByDay.keys);
    for (final task in app.tasks) {
      try {
        final taskDate = DateTime.parse(
          task.scheduledAtIso,
        ).toIso8601String().split('T').first;
        allDates.add(taskDate);
      } catch (_) {}
    }
    // exportTime and sortedDates removed because they were unused after refactor

    final rows = <List<String>>[];
    rows.add([
      'event_date',
      'event_time',
      'event_type',
      'entity_name',
      'entity_category',
      'status',
      'value',
      'unit',
      'details',
      'source',
      'raw_metadata_json',
    ]);

    void addEventRow({
      required String eventType,
      required String eventDate,
      String eventTime = '',
      required String entityName,
      required String entityCategory,
      required String status,
      String value = '',
      String unit = '',
      String details = '',
      String source = 'app',
      Map<String, dynamic>? metadata,
    }) {
      rows.add([
        eventDate,
        eventTime,
        eventType,
        entityName,
        entityCategory,
        status,
        value,
        unit,
        details,
        source,
        metadata == null ? '' : jsonEncode(metadata),
      ]);
    }

    for (final journal in app.journalEntries) {
      final createdAt = DateTime.tryParse(journal.createdAt);
      addEventRow(
        eventType: 'journal_entry',
        eventDate: journal.dateKey,
        eventTime: createdAt != null
            ? createdAt.toIso8601String().split('T').last
            : '',
        entityName: journal.id,
        entityCategory: 'journal',
        status: 'created',
        details: journal.content,
        source: 'journal',
        metadata: {
          'mood': journal.mood,
          'createdAt': journal.createdAt,
          'content': journal.content,
        },
      );
    }

    for (final habit in app.habits) {
      final completionDays = habit.completedDays.toSet();
      for (final date in completionDays) {
        addEventRow(
          eventType: 'habit_completed',
          eventDate: date,
          entityName: habit.name,
          entityCategory: 'habit',
          status: 'done',
          value: '1',
          unit: 'count',
          details: 'Habit completed',
          source: 'habit',
          metadata: {
            'habitId': habit.id,
            'targetMinutes': habit.targetMinutes,
            'alarmEnabled': habit.alarmEnabled,
          },
        );
      }
    }

    for (final mapEntry in app.completedReviewTitlesByDay.entries) {
      final date = mapEntry.key;
      for (final reviewTitle in mapEntry.value) {
        addEventRow(
          eventType: 'review_completed',
          eventDate: date,
          entityName: reviewTitle,
          entityCategory: 'review',
          status: 'completed',
          value: '1',
          unit: 'count',
          details: 'Review item completed',
          source: 'review',
          metadata: {'date': date, 'reviewTitle': reviewTitle},
        );
      }
    }

    for (final task in app.tasks) {
      try {
        final scheduled = DateTime.parse(task.scheduledAtIso);
        final date = scheduled.toIso8601String().split('T').first;
        if (!task.started && !task.completed) {
          continue;
        }
        addEventRow(
          eventType: task.completed ? 'task_completed' : 'task_started',
          eventDate: date,
          eventTime: scheduled.toIso8601String().split('T').last,
          entityName: task.title,
          entityCategory: 'task',
          status: task.completed ? 'completed' : 'started',
          value: task.targetMinutes.toString(),
          unit: 'minutes',
          details: task.completed ? 'Task completed' : 'Task started',
          source: 'task',
          metadata: {
            'taskId': task.id,
            'targetMinutes': task.targetMinutes,
            'startedAtIso': task.startedAtIso,
            'completedAtIso': task.completedAtIso,
          },
        );
      } catch (_) {}
    }

    for (final entry in app.waterByDay.entries) {
      final date = entry.key;
      final glassCount = entry.value;
      final liters = glassCount * glassLiters;
      addEventRow(
        eventType: 'hydration',
        eventDate: date,
        entityName: 'water_intake',
        entityCategory: 'hydration',
        status: liters >= app.hydrationGoalLiters
            ? 'goal_met'
            : (liters > 0 ? 'partial' : 'none'),
        value: liters.toStringAsFixed(2),
        unit: 'lt',
        details: 'Daily water intake',
        source: 'hydration',
        metadata: {
          'goalLiters': app.hydrationGoalLiters,
          'glassCount': glassCount,
          'actualLiters': double.parse(liters.toStringAsFixed(2)),
        },
      );
    }

    final csvBuffer = StringBuffer();
    for (final row in rows) {
      csvBuffer.writeln(row.map((cell) => _escapeCsv(cell)).join(','));
    }

    try {
      Directory? downloadsDir;
      if (Platform.isAndroid) {
        final dirs = await getExternalStorageDirectories(
          type: StorageDirectory.downloads,
        );
        if (dirs != null && dirs.isNotEmpty) {
          downloadsDir = dirs.first;
        }
      }

      if (downloadsDir == null) {
        Directory? baseDir = await getExternalStorageDirectory();
        baseDir ??= await getApplicationDocumentsDirectory();
        downloadsDir = Directory(p.join(baseDir.path, 'Download'));
      }

      if (!await downloadsDir.exists()) {
        await downloadsDir.create(recursive: true);
      }

      final filename =
          'tracker_user_activity_${DateTime.now().toIso8601String().replaceAll(':', '')}.csv';

      if (Platform.isAndroid) {
        try {
          final saved = await _folderChannel.invokeMethod<String>(
            'saveFileToDownloads',
            {'filename': filename, 'content': csvBuffer.toString()},
          );
          if (saved != null) {
            await OpenFilex.open(saved);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  '${localizedText(_language, en: 'CSV exported to', tr: 'CSV dÄ±ÅŸa aktarÄ±ldÄ±:')} $saved',
                ),
              ),
            );
            return;
          }
        } catch (_) {}
      }

      final file = File(p.join(downloadsDir.path, filename));
      await file.writeAsString(csvBuffer.toString());
      await OpenFilex.open(file.path);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${localizedText(_language, en: 'CSV exported to', tr: 'CSV dÄ±ÅŸa aktarÄ±ldÄ±:')} ${file.path}',
          ),
        ),
      );
    } catch (_) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            localizedText(
              _language,
              en: 'Export failed',
              tr: 'DÄ±ÅŸa aktarma baÅŸarÄ±sÄ±z',
            ),
          ),
        ),
      );
    }
  }

  void _showExportOptionsBottomSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  localizedText(
                    _language,
                    en: 'Export Data',
                    tr: 'Veriyi Dışa Aktar',
                  ),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 16),
                ListTile(
                  leading: const Icon(Icons.table_chart, color: Colors.blue),
                  title: const Text('CSV Format (.csv)'),
                  subtitle: const Text('Excel / Tablo uyumlu'),
                  onTap: () {
                    Navigator.pop(context);
                    _exportFileAndShare('csv');
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.text_snippet, color: Colors.green),
                  title: const Text('TXT Format (.txt)'),
                  subtitle: const Text('Düzenli metin raporu'),
                  onTap: () {
                    Navigator.pop(context);
                    _exportFileAndShare('txt');
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.code, color: Colors.orange),
                  title: const Text('JSON Format (.json)'),
                  subtitle: const Text('Ham veri / Yedekleme'),
                  onTap: () {
                    Navigator.pop(context);
                    _exportFileAndShare('json');
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _exportFileAndShare(String format) async {
    final app = widget.appData;
    String content = '';
    String extension = format;

    if (format == 'json') {
      content = jsonEncode({
        'habits': app.habits.map((h) => h.toJson()).toList(),
        'waterByDay': app.waterByDay,
        'journalEntries': app.journalEntries.map((e) => e.toJson()).toList(),
        'tasks': app.tasks.map((t) => t.toJson()).toList(),
      });
    } else if (format == 'txt') {
      final sb = StringBuffer();
      sb.writeln('=== CADENCE ROUTINE REPORT ===');
      sb.writeln('Total Habits: ${app.habits.length}');
      sb.writeln('Total Journal Entries: ${app.journalEntries.length}');
      sb.writeln('Total Tasks: ${app.tasks.length}');
      sb.writeln('==============================');
      content = sb.toString();
    } else {
      await _exportCsv();
      return;
    }

    try {
      final tempDir = await getTemporaryDirectory();
      final filename =
          'cadence_export_${DateTime.now().millisecondsSinceEpoch}.$extension';
      final file = File(p.join(tempDir.path, filename));
      await file.writeAsString(content);

      await OpenFilex.open(file.path);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              localizedText(
                _language,
                en: 'File exported. Save to files or share.',
                tr: 'Dosya dışa aktarıldı. Dosyalara kaydedin veya paylaşın.',
              ),
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              localizedText(
                _language,
                en: 'Export failed',
                tr: 'Dışa aktarma başarısız',
              ),
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          localizedText(_language, en: 'Settings', tr: 'Ayarlar'),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ModernCard(
              gradient: LinearGradient(
                colors: [
                  colorScheme.primary.withOpacity(0.08),
                  colorScheme.surface.withOpacity(0.92),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    localizedText(_language, en: 'Theme', tr: 'Tema'),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<ThemeMode>(
                    value: widget.selectedTheme == ThemeMode.system
                        ? ThemeMode.light
                        : widget.selectedTheme,
                    isExpanded: true,
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: colorScheme.surface,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(
                          color: colorScheme.outline.withOpacity(0.24),
                        ),
                      ),
                    ),
                    items: [
                      DropdownMenuItem(
                        value: ThemeMode.light,
                        child: Text(
                          localizedText(
                            _language,
                            en: 'Light',
                            tr: 'Açık',
                            es: 'Claro',
                            de: 'Hell',
                            ru: 'Светлая',
                            fr: 'Clair',
                          ),
                        ),
                      ),
                      DropdownMenuItem(
                        value: ThemeMode.dark,
                        child: Text(
                          localizedText(
                            _language,
                            en: 'Dark',
                            tr: 'Koyu',
                            es: 'Oscuro',
                            de: 'Dunkel',
                            ru: 'Темная',
                            fr: 'Sombre',
                          ),
                        ),
                      ),
                    ],
                    onChanged: (mode) async {
                      if (mode != null) {
                        await widget.onThemeChanged(mode);
                      }
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            ModernCard(
              gradient: LinearGradient(
                colors: [
                  colorScheme.primary.withOpacity(0.08),
                  colorScheme.surface.withOpacity(0.92),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    localizedText(_language, en: 'Language', tr: 'Dil'),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 12),
                  InputDecorator(
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: colorScheme.surface,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(
                          color: colorScheme.outline.withOpacity(0.24),
                        ),
                      ),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<AppLanguage>(
                        value: _language,
                        isExpanded: true,
                        items: AppLanguage.values.map((lang) {
                          return DropdownMenuItem(
                            value: lang,
                            child: Text(lang.label),
                          );
                        }).toList(),
                        onChanged: (lang) {
                          if (lang != null) {
                            _updateLanguage(lang);
                          }
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            ModernCard(
              gradient: LinearGradient(
                colors: [
                  colorScheme.surface.withOpacity(0.95),
                  colorScheme.surfaceVariant.withOpacity(0.9),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionHeading(
                    title: localizedText(
                      _language,
                      en: 'Activity',
                      tr: 'Aktivite Ã–zeti',
                    ),
                    subtitle: localizedText(
                      _language,
                      en: 'Export your data to CSV',
                      tr: 'Verinizi CSV olarak dÄ±ÅŸa aktarÄ±n',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '${localizedText(_language, en: 'Journals', tr: 'GÃ¼nlÃ¼kler')}: ${widget.appData.journalEntries.length}',
                    style: TextStyle(color: colorScheme.onSurface),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${localizedText(_language, en: 'Habits', tr: 'AlÄ±ÅŸkanlÄ±klar')}: ${widget.appData.habits.length}',
                    style: TextStyle(color: colorScheme.onSurface),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${localizedText(_language, en: 'Reviews', tr: 'Tekrarlar')}: ${widget.appData.reviewItems.length}',
                    style: TextStyle(color: colorScheme.onSurface),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${localizedText(_language, en: 'Hydration days', tr: 'Su kayÄ±tlÄ± gÃ¼nler')}: ${widget.appData.waterByDay.length}',
                    style: TextStyle(color: colorScheme.onSurface),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () => _showExportOptionsBottomSheet(context),
                      icon: const Icon(Icons.share),
                      label: Text(
                        localizedText(
                          _language,
                          en: 'Export Data',
                          tr: 'Veriyi Dışa Aktar',
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AiCoachTab extends StatefulWidget {
  const AiCoachTab({super.key, required this.language, required this.appData});

  final AppLanguage language;
  final AppData appData;

  @override
  State<AiCoachTab> createState() => _AiCoachTabState();
}

class _AiCoachTabState extends State<AiCoachTab> {
  final TextEditingController queryController = TextEditingController();
  String? answer;
  String status = '';
  bool loading = false;
  bool aiReady = false;

  @override
  void initState() {
    super.initState();
    _checkAiReady();
  }

  @override
  void dispose() {
    queryController.dispose();
    super.dispose();
  }

  Future<void> _checkAiReady() async {
    setState(() => aiReady = false);
  }

  Future<void> _retryAiInit() async {
    setState(() {
      loading = true;
      status = localizedText(
        widget.language,
        en: 'Retrying AI initialization...',
        tr: 'AI baÅŸlatmasÄ± yeniden deneniyor...',
      );
    });

    if (!mounted) return;
    setState(() {
      aiReady = false;
      status = 'AI removed';
      loading = false;
    });
  }

  Future<void> _askQuestion() async {
    final question = queryController.text.trim();
    if (question.isEmpty) return;

    setState(() {
      loading = true;
      status = localizedText(
        widget.language,
        en: 'Preparing your history...',
        tr: 'GeÃ§miÅŸiniz hazÄ±rlanÄ±yor...',
      );
    });

    setState(() {
      answer = 'AI functionality has been removed.';
      status = '';
      loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ModernCard(
          gradient: LinearGradient(
            colors: [
              colorScheme.primary.withOpacity(0.12),
              colorScheme.secondary.withOpacity(0.08),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeading(
                title: localizedText(
                  widget.language,
                  en: 'AI Coach',
                  tr: 'AI KoÃ§',
                ),
                subtitle: localizedText(
                  widget.language,
                  en: 'Ask questions about your habits and journal history',
                  tr: 'AlÄ±ÅŸkanlÄ±k ve gÃ¼nlÃ¼k geÃ§miÅŸinizle ilgili sorun',
                ),
              ),
              const SizedBox(height: 12),
              Text(
                localizedText(
                  widget.language,
                  en: 'This tab uses your habit and journal history together with an on-device AI model for private coaching.',
                  tr: 'Bu sekme, kiÅŸisel rehberlik iÃ§in alÄ±ÅŸkanlÄ±k ve gÃ¼nlÃ¼k geÃ§miÅŸinizi cihazda Ã§alÄ±ÅŸan bir AI modeli ile birleÅŸtirir.',
                ),
                style: TextStyle(color: colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: queryController,
                minLines: 3,
                maxLines: 6,
                decoration: InputDecoration(
                  filled: true,
                  fillColor: colorScheme.surface,
                  hintText: localizedText(
                    widget.language,
                    en: 'Ask your AI coach a question...',
                    tr: 'AI koÃ§una bir soru sor...',
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(
                      color: colorScheme.outline.withOpacity(0.4),
                    ),
                  ),
                ),
                style: TextStyle(color: colorScheme.onSurface),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: loading ? null : _askQuestion,
                  child: Text(
                    loading
                        ? localizedText(
                            widget.language,
                            en: 'Thinking...',
                            tr: 'DÃ¼ÅŸÃ¼nÃ¼yor...',
                          )
                        : localizedText(
                            widget.language,
                            en: 'Ask AI Coach',
                            tr: 'AI KoÃ§una Sor',
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (!aiReady)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'AI functionality has been removed.',
                      style: TextStyle(color: colorScheme.error),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: _retryAiInit,
                        child: Text(
                          localizedText(
                            widget.language,
                            en: 'Retry initialization',
                            tr: 'Yeniden dene',
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              if (status.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(status, style: TextStyle(color: colorScheme.error)),
              ],
              if (answer != null && answer!.isNotEmpty) ...[
                const SizedBox(height: 16),
                ModernCard(
                  gradient: LinearGradient(
                    colors: [
                      colorScheme.surface.withOpacity(0.95),
                      colorScheme.surfaceVariant.withOpacity(0.9),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        localizedText(
                          widget.language,
                          en: 'AI Response',
                          tr: 'AI YanÄ±tÄ±',
                        ),
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        answer!,
                        style: TextStyle(
                          color: colorScheme.onSurface,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class AppShowcasePage extends StatelessWidget {
  const AppShowcasePage({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: ShaderMask(
          shaderCallback: (bounds) => LinearGradient(
            colors: [const Color(0xFF6366F1), const Color(0xFFEC4899)],
          ).createShader(bounds),
          child: const Text(
            'Cadence',
            style: TextStyle(
              fontWeight: FontWeight.w900,
              fontSize: 24,
              letterSpacing: 0.5,
              color: Colors.white,
            ),
          ),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SizedBox(
            height: 320,
            child: PageView(
              children: const [
                _AppScreenshotCard(
                  title: 'Track habits and progress',
                  description:
                      'See your streak and daily completion at a glance.',
                ),
                _AppScreenshotCard(
                  title: 'Set reminders and alarms',
                  description: 'Stay on schedule with timed notifications.',
                ),
                _AppScreenshotCard(
                  title: 'Review with spaced repetition',
                  description: 'Retain more with dynamic review intervals.',
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const SectionHeading(
            title: 'About this app',
            subtitle: 'A minimalist learning and habit system with reminders.',
          ),
          Text(
            'Cadence combines habits, spaced repetition, tasks, alarms, and dynamic notifications in a single workflow.',
            style: TextStyle(color: colorScheme.onSurfaceVariant, height: 1.5),
          ),
          const SizedBox(height: 20),
          const _FeatureListItem(
            icon: Icons.check_circle_outline,
            title: 'Habit tracking',
            subtitle: 'Track daily consistency and streaks.',
          ),
          const _FeatureListItem(
            icon: Icons.notifications_active_outlined,
            title: 'Alarms & notifications',
            subtitle: 'Only sends reminders for incomplete work.',
          ),
          const _FeatureListItem(
            icon: Icons.auto_stories_outlined,
            title: 'Spaced repetition',
            subtitle: 'Schedules review items by completion state.',
          ),
        ],
      ),
    );
  }
}

class _AppScreenshotCard extends StatelessWidget {
  const _AppScreenshotCard({required this.title, required this.description});

  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 14),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          gradient: const LinearGradient(
            colors: [Color(0xFF6366F1), Color(0xFF8B5CF6)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          boxShadow: [
            BoxShadow(
              color: Theme.of(context).brightness == Brightness.dark
                  ? Colors.black.withOpacity(0.28)
                  : Colors.black.withOpacity(0.12),
              blurRadius: 18,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Align(
                alignment: Alignment.topRight,
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Theme.of(
                      context,
                    ).colorScheme.onPrimary.withOpacity(0.22),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Icon(
                    Icons.phone_iphone,
                    color: Colors.white,
                    size: 24,
                  ),
                ),
              ),
              const Spacer(),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 22,
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                description,
                style: TextStyle(
                  color: Theme.of(
                    context,
                  ).colorScheme.onPrimary.withOpacity(0.7),
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Icon(
                    Icons.circle,
                    color: Theme.of(
                      context,
                    ).colorScheme.onPrimary.withOpacity(0.7),
                    size: 10,
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    Icons.circle,
                    color: Theme.of(
                      context,
                    ).colorScheme.onPrimary.withOpacity(0.7),
                    size: 10,
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    Icons.circle,
                    color: Theme.of(
                      context,
                    ).colorScheme.onPrimary.withOpacity(0.7),
                    size: 10,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FeatureListItem extends StatelessWidget {
  const _FeatureListItem({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: const Color(0xFF6366F1).withOpacity(0.12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: const Color(0xFF6366F1), size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: TextStyle(color: colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class HeaderStatsCard extends StatelessWidget {
  const HeaderStatsCard({
    super.key,
    required this.language,
    required this.dueReviewCount,
    required this.pendingHabitCount,
    required this.consumedLiters,
  });

  final AppLanguage language;
  final int dueReviewCount;
  final int pendingHabitCount;
  final double consumedLiters;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            colorScheme.primary.withOpacity(0.12),
            colorScheme.secondary.withOpacity(0.12),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colorScheme.outline.withOpacity(0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            localizedText(language, en: 'Today Overview', tr: 'BugÃ¼n Ã–zeti'),
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              StatChip(
                icon: Icons.menu_book,
                label: '$dueReviewCount',
                subtitle: localizedText(
                  language,
                  en: 'reviews',
                  tr: 'incelemeler',
                ),
                color: const Color(0xFF10B981),
              ),
              StatChip(
                icon: Icons.checklist,
                label: '$pendingHabitCount',
                subtitle: localizedText(
                  language,
                  en: 'habits',
                  tr: 'alÄ±ÅŸkanlÄ±klar',
                ),
                color: const Color(0xFFF59E0B),
              ),
              StatChip(
                icon: Icons.local_drink,
                label: '${consumedLiters.toStringAsFixed(2)} L',
                subtitle: localizedText(
                  language,
                  en: 'hydration',
                  tr: 'hidrasyon',
                ),
                color: const Color(0xFF06B6D4),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class StatChip extends StatelessWidget {
  const StatChip({
    super.key,
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.color,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: colorScheme.surface.withOpacity(0.9),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: colorScheme.outline.withOpacity(0.3)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: color.withOpacity(0.16),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, color: color, size: 16),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                    color: colorScheme.onSurface,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.onSurface.withOpacity(0.7),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class GradientActionButton extends StatelessWidget {
  const GradientActionButton({
    super.key,
    required this.label,
    required this.onTap,
    required this.gradient,
    this.padding = const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
  });

  final String label;
  final VoidCallback onTap;
  final Gradient gradient;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          HapticFeedback.lightImpact();
          onTap();
        },
        borderRadius: BorderRadius.circular(18),
        splashColor: colorScheme.onSurface.withOpacity(0.14),
        highlightColor: colorScheme.onSurface.withOpacity(0.08),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            gradient: gradient,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: colorScheme.onSurface.withOpacity(0.08)),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              color: colorScheme.onPrimary,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ),
    );
  }
}

class SoftCard extends StatelessWidget {
  const SoftCard({super.key, required this.child, this.tint});

  final Widget child;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final base = tint ?? colorScheme.surface;
    final bgOpacity = colorScheme.brightness == Brightness.dark ? 0.06 : 0.08;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: base.withOpacity(bgOpacity),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: colorScheme.outline.withOpacity(0.16)),
      ),
      child: child,
    );
  }
}

class ModernCard extends StatelessWidget {
  const ModernCard({super.key, required this.child, required this.gradient});

  final Widget child;
  final Gradient gradient;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: colorScheme.surface.withOpacity(0.12),
          gradient: gradient,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: colorScheme.onSurface.withOpacity(0.10),
            width: 1.0,
          ),
        ),
        child: child,
      ),
    );
  }
}

class GlassmorphicCard extends StatelessWidget {
  const GlassmorphicCard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colorScheme.surface.withOpacity(0.08),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: colorScheme.onSurface.withOpacity(0.08),
          width: 1.0,
        ),
      ),
      child: child,
    );
  }
}

class SectionHeading extends StatelessWidget {
  const SectionHeading({
    super.key,
    required this.title,
    required this.subtitle,
  });

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 20,
            letterSpacing: 0.7,
            fontWeight: FontWeight.w900,
            color: colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: TextStyle(
            color: colorScheme.onSurface.withOpacity(0.75),
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 10),
      ],
    );
  }
}

class ActionTile extends StatelessWidget {
  const ActionTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.onAction,
  });

  final String title;
  final String subtitle;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colorScheme.outline),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: colorScheme.onSurface.withOpacity(0.7),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          FilledButton(
            onPressed: onAction,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            ),
            child: Text(
              actionLabel,
              style: TextStyle(fontSize: 13, color: colorScheme.onPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

class EmptyHint extends StatelessWidget {
  const EmptyHint({
    super.key,
    required this.text,
    this.icon = Icons.auto_awesome_motion,
    this.onTap,
  });

  final String text;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          color: colorScheme.surface.withOpacity(0.12),
          border: Border.all(
            color: colorScheme.outline.withOpacity(0.16),
            width: 1,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(icon, size: 36, color: colorScheme.primary),
            const SizedBox(height: 14),
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colorScheme.onSurface.withOpacity(0.75),
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class HabitHistoryScreen extends StatelessWidget {
  const HabitHistoryScreen({
    super.key,
    required this.habit,
    required this.language,
  });

  final HabitItem habit;
  final AppLanguage language;

  @override
  Widget build(BuildContext context) {
    final sortedDays = habit.completedDays.toList()..sort();

    return Scaffold(
      appBar: AppBar(
        title: Text(habit.name),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ModernCard(
            gradient: LinearGradient(
              colors: [
                const Color(0xFF6366F1).withValues(alpha: 0.15),
                const Color(0xFF8B5CF6).withValues(alpha: 0.1),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  habit.name,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(
                      context,
                    ).colorScheme.onSurface.withOpacity(0.5),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        localizedText(
                          language,
                          en: 'Current streak',
                          tr: 'Devam eden seri',
                        ),
                        style: const TextStyle(
                          color: Color(0xFF94A3B8),
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        localizedText(
                          language,
                          en: 'ğŸ”¥ ${computeStreak(habit.completedDays)} days',
                          tr: 'ğŸ”¥ ${computeStreak(habit.completedDays)} gÃ¼n',
                        ),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF8B5CF6),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          ModernCard(
            gradient: LinearGradient(
              colors: [
                Colors.white.withValues(alpha: 0.9),
                Colors.white.withValues(alpha: 0.7),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Last 12 Weeks',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                _CalendarGrid(completedDays: habit.completedDays),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (habit.completedDays.isNotEmpty)
            ModernCard(
              gradient: LinearGradient(
                colors: [
                  Colors.white.withValues(alpha: 0.9),
                  Colors.white.withValues(alpha: 0.7),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Recent Activity',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 12),
                  ...sortedDays.reversed
                      .take(10)
                      .map(
                        (day) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.check_circle,
                                color: Color(0xFF10B981),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                day,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _CalendarGrid extends StatelessWidget {
  const _CalendarGrid({required this.completedDays});

  final List<String> completedDays;

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final startDate = today.subtract(const Duration(days: 84));
    final days = <DateTime>[];

    for (int i = 0; i < 84; i++) {
      days.add(startDate.add(Duration(days: i)));
    }

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: days.map((date) {
        final dateStr = dayKey(date);
        final completed = completedDays.contains(dateStr);

        return Container(
          height: 40,
          width: 40,
          decoration: BoxDecoration(
            color: completed
                ? const Color(0xFF10B981)
                : const Color(0xFFFFFFFF),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: completed
                  ? const Color(0xFF047857)
                  : const Color(0xFFCBD5E1),
              width: 1.4,
            ),
            boxShadow: completed
                ? [
                    BoxShadow(
                      color: const Color(0xFF10B981).withOpacity(0.18),
                      blurRadius: 6,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: completed
              ? const Center(
                  child: Icon(Icons.check, size: 18, color: Colors.white),
                )
              : null,
        );
      }).toList(),
    );
  }
}

class ReviewDetailScreen extends StatelessWidget {
  const ReviewDetailScreen({
    super.key,
    required this.reviewItem,
    required this.language,
  });

  final ReviewItem reviewItem;
  final AppLanguage language;

  List<int> get reviewIntervals {
    return reviewItem.intervalDays.isNotEmpty
        ? reviewItem.intervalDays
        : spacedDays;
  }

  List<DateTime> scheduleDates(int count) {
    final intervals = reviewIntervals;
    final dates = <DateTime>[];
    var currentDate = DateTime.now();

    for (int index = 0; index < count; index += 1) {
      final interval = index < intervals.length
          ? intervals[index]
          : intervals.last;
      currentDate = currentDate.add(Duration(days: interval));
      dates.add(currentDate);
    }

    return dates;
  }

  @override
  Widget build(BuildContext context) {
    final nextReviewDate =
        DateTime.tryParse(reviewItem.nextReviewAt) ?? DateTime.now();
    final daysUntil = nextReviewDate.difference(DateTime.now()).inDays;
    final stages = reviewIntervals;
    final schedule = scheduleDates(8);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          localizedText(
            language,
            en: 'Review Details',
            tr: 'Ä°nceleme DetaylarÄ±',
          ),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ModernCard(
            gradient: LinearGradient(
              colors: [
                const Color(0xFF8B5CF6).withOpacity(0.15),
                const Color(0xFF6366F1).withOpacity(0.1),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  reviewItem.title,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 16),
                if (reviewItem.attachmentPath != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: InkWell(
                      onTap: () => _openAttachment(
                        context,
                        reviewItem.attachmentPath!,
                        language: language,
                      ),
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: Theme.of(
                            context,
                          ).colorScheme.surface.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: Theme.of(
                              context,
                            ).colorScheme.outline.withOpacity(0.25),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.attach_file),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _fileNameFromPath(reviewItem.attachmentPath!),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(Icons.open_in_new, size: 18),
                          ],
                        ),
                      ),
                    ),
                  ),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(
                      context,
                    ).colorScheme.onSurface.withOpacity(isDark ? 0.08 : 0.5),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Current Stage',
                        style: TextStyle(
                          color: Color(0xFF94A3B8),
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Stage ${reviewItem.stageIndex + 1}',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF8B5CF6),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        localizedText(
                          language,
                          en: 'Repeating every ${stages.last} day${stages.last > 1 ? 's' : ''} after final stage',
                          tr: 'Son aÅŸamadan sonra her ${stages.last} gÃ¼n tekrar',
                        ),
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF94A3B8),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          ModernCard(
            gradient: LinearGradient(
              colors: isDark
                  ? [
                      const Color(0xFF1F2937).withOpacity(0.9),
                      const Color(0xFF111827).withOpacity(0.7),
                    ]
                  : [
                      Theme.of(context).colorScheme.surface.withOpacity(0.9),
                      Theme.of(context).colorScheme.surface.withOpacity(0.7),
                    ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  localizedText(
                    language,
                    en: 'Next Review',
                    tr: 'Sonraki inceleme',
                  ),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        const Color(0xFF10B981).withOpacity(0.1),
                        const Color(0xFF06B6D4).withOpacity(0.1),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        dateTimeLabel(reviewItem.nextReviewAt),
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF10B981),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${localizedText(language, en: 'In', tr: 'Ä°Ã§inde')} $daysUntil ${localizedText(language, en: 'days', tr: 'gÃ¼n')}',
                        style: const TextStyle(color: Color(0xFF94A3B8)),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${localizedText(language, en: 'Alarm time:', tr: 'Alarm saati:')} ${timeLabel(reviewItem.alarmHour ?? nextReviewDate.hour, reviewItem.alarmMinute ?? nextReviewDate.minute)}',
                        style: const TextStyle(color: Color(0xFF94A3B8)),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${localizedText(language, en: 'Alarm sound:', tr: 'Alarm sesi:')} ${reviewItem.alarmSoundLabel}',
                        style: const TextStyle(color: Color(0xFF94A3B8)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          ModernCard(
            gradient: LinearGradient(
              colors: isDark
                  ? [
                      const Color(0xFF1F2937).withOpacity(0.9),
                      const Color(0xFF111827).withOpacity(0.7),
                    ]
                  : [
                      Theme.of(context).colorScheme.surface.withOpacity(0.9),
                      Theme.of(context).colorScheme.surface.withOpacity(0.7),
                    ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  localizedText(
                    language,
                    en: 'Spaced Repetition Schedule',
                    tr: 'AralÄ±klÄ± Tekrar PlanÄ±',
                  ),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                Column(
                  children: List.generate(schedule.length, (index) {
                    final isCompleted = index < reviewItem.stageIndex;
                    final interval = index < stages.length
                        ? stages[index]
                        : stages.last;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Row(
                        children: [
                          Container(
                            height: 36,
                            width: 36,
                            decoration: BoxDecoration(
                              color: isCompleted
                                  ? const Color(0xFF10B981)
                                  : const Color(0xFFF59E0B),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Center(
                              child: Icon(
                                isCompleted ? Icons.check : Icons.schedule,
                                color: Colors.white,
                                size: 18,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  localizedText(
                                    language,
                                    en: 'Stage ${index + 1}',
                                    tr: 'AÅŸama ${index + 1}',
                                  ),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  localizedText(
                                    language,
                                    en: 'After $interval day${interval > 1 ? 's' : ''}',
                                    tr: '$interval gÃ¼n sonra',
                                  ),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF94A3B8),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  dateLabel(schedule[index].toIso8601String()),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF94A3B8),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class JournalDetailScreen extends StatelessWidget {
  const JournalDetailScreen({
    super.key,
    required this.entry,
    required this.language,
  });

  final JournalEntry entry;
  final AppLanguage language;

  @override
  Widget build(BuildContext context) {
    final parsedDate = DateTime.tryParse(entry.dateKey);
    final subtitle = parsedDate != null
        ? dateLabel(entry.dateKey)
        : entry.dateKey;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          localizedText(language, en: 'Journal entry', tr: 'GÃ¼nlÃ¼k kaydÄ±'),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ModernCard(
            gradient: LinearGradient(
              colors: [
                const Color(0xFF8B5CF6).withOpacity(0.15),
                const Color(0xFF6366F1).withOpacity(0.1),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  entry.content.isEmpty
                      ? localizedText(
                          language,
                          en: 'No content yet.',
                          tr: 'HenÃ¼z iÃ§erik yok.',
                        )
                      : entry.content,
                  style: const TextStyle(fontSize: 15, height: 1.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OverviewItemCard extends StatelessWidget {
  const _OverviewItemCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.15)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                height: 28,
                width: 28,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, color: color, size: 16),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 10,
                    color: colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w900,
                color: colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

extension FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
