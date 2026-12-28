// SPDX-License-Identifier: GPL-3.0-or-later
import '../../l10n/app_localizations.dart';

/// Emoji flags, asked for by the user (design system §7 otherwise keeps emoji out of the interface).
/// Windows draws the two letters instead.
const _flags = {
  'USA': '🇺🇸', 'Europe': '🇪🇺', 'Japan': '🇯🇵', 'World': '🌐', 'Australia': '🇦🇺', 'Korea': '🇰🇷', //
  'China': '🇨🇳', 'Asia': '🌏', 'Germany': '🇩🇪', 'France': '🇫🇷', 'Spain': '🇪🇸', 'Italy': '🇮🇹', //
  'Netherlands': '🇳🇱', 'Sweden': '🇸🇪', 'UK': '🇬🇧', 'Taiwan': '🇹🇼', 'Brazil': '🇧🇷', 'Russia': '🇷🇺', //
  'Canada': '🇨🇦', 'Denmark': '🇩🇰', 'Norway': '🇳🇴', 'Greece': '🇬🇷', 'Ireland': '🇮🇪', 'Scandinavia': '🌍',
};

String regionLabel(AppLocalizations l10n, String region) {
  final flag = _flags[region];
  return flag == null ? regionName(l10n, region) : '$flag ${regionName(l10n, region)}';
}

/// The pack's region names in the app's language; one it does not know is shown as it is.
String regionName(AppLocalizations l10n, String region) {
  final name = l10n.cheatsRegionName(region.toLowerCase());
  return name.isEmpty ? region : name;
}
