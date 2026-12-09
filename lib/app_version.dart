/// Single source of truth for the version shown in the About panel.
///
/// Keep this in sync with `pubspec.yaml`. `scripts/check_branding.py` fails
/// when the two disagree, so the About panel cannot silently drift again.
const String appVersion = '2.10.0';
const String appBuildNumber = '34';
const String appVersionFull = '$appVersion+$appBuildNumber';
