/// Single source of truth for the version shown in the About panel.
///
/// Keep this in sync with `pubspec.yaml`. `scripts/check_branding.py` fails
/// when the two disagree, so the About panel cannot silently drift again.
const String appVersion = '2.18.5';
const String appBuildNumber = '48';
const String appVersionFull = '$appVersion+$appBuildNumber';
