// SPDX-License-Identifier: GPL-3.0-or-later
// Generated with the label table for engine forms; keep keys in sync with PokemonFields.cs and SaveEditors.cs.
import '../l10n/app_localizations.dart';

/// Localized label for an engine field id, or null when the app has none (upstream text or a humanized name is shown).
String? _field(AppLocalizations l, String id) => switch (id) {
  'Language' => l.fldLanguage,
  'Version' => l.fldVersion,
  'OriginalTrainerGender' => l.fldOriginalTrainerGender,
  'MetLocation' => l.fldMetLocation,
  'MetLevel' => l.fldMetLevel,
  'MetDate' => l.fldMetDate,
  'EggLocation' => l.fldEggLocation,
  'EggMetDate' => l.fldEggMetDate,
  'FatefulEncounter' => l.fldFatefulEncounter,
  'IsEgg' => l.fldIsEgg,
  'IsNicknamed' => l.fldIsNicknamed,
  'BattleVersion' => l.fldBattleVersion,
  'ObedienceLevel' => l.fldObedienceLevel,
  'MovePP' => l.fldMovePP,
  'MovePPUps' => l.fldMovePPUps,
  'PokerusStrain' => l.fldPokerusStrain,
  'PokerusDays' => l.fldPokerusDays,
  'StatNature' => l.fldStatNature,
  'Marking' => l.fldMarking,
  'MarkingColor' => l.fldMarkingColor,
  'HyperTraining' => l.fldHyperTraining,
  'AwakeningValue' => l.fldAwakeningValue,
  'GanbaruValue' => l.fldGanbaruValue,
  'DynamaxLevel' => l.fldDynamaxLevel,
  'CanGigantamax' => l.fldCanGigantamax,
  'IsAlpha' => l.fldIsAlpha,
  'IsNoble' => l.fldIsNoble,
  'TeraTypeOriginal' => l.fldTeraTypeOriginal,
  'TeraTypeOverride' => l.fldTeraTypeOverride,
  'HeightScalar' => l.fldHeightScalar,
  'WeightScalar' => l.fldWeightScalar,
  'Scale' => l.fldScale,
  'FormArgument' => l.fldFormArgument,
  'Sociability' => l.fldSociability,
  'ContestCool' => l.fldContestCool,
  'ContestBeauty' => l.fldContestBeauty,
  'ContestCute' => l.fldContestCute,
  'ContestSmart' => l.fldContestSmart,
  'ContestTough' => l.fldContestTough,
  'ContestSheen' => l.fldContestSheen,
  'HandlingTrainerGender' => l.fldHandlingTrainerGender,
  'HandlingTrainerFriendship' => l.fldHandlingTrainerFriendship,
  'OriginalTrainerFriendship' => l.fldOriginalTrainerFriendship,
  'HandlingTrainerLanguage' => l.fldHandlingTrainerLanguage,
  'OriginalTrainerMemory' => l.fldOriginalTrainerMemory,
  'OriginalTrainerMemoryVariable' => l.fldOriginalTrainerMemoryVariable,
  'OriginalTrainerMemoryFeeling' => l.fldOriginalTrainerMemoryFeeling,
  'OriginalTrainerMemoryIntensity' => l.fldOriginalTrainerMemoryIntensity,
  'HandlingTrainerMemory' => l.fldHandlingTrainerMemory,
  'HandlingTrainerMemoryVariable' => l.fldHandlingTrainerMemoryVariable,
  'HandlingTrainerMemoryFeeling' => l.fldHandlingTrainerMemoryFeeling,
  'HandlingTrainerMemoryIntensity' => l.fldHandlingTrainerMemoryIntensity,
  'OriginalTrainerAffection' => l.fldOriginalTrainerAffection,
  'HandlingTrainerAffection' => l.fldHandlingTrainerAffection,
  'Fullness' => l.fldFullness,
  'Enjoyment' => l.fldEnjoyment,
  'Tracker' => l.fldTracker,
  'SuperTrainBitFlags' => l.fldSuperTrainBitFlags,
  'SecretSuperTrainingUnlocked' => l.fldSecretSuperTrainingUnlocked,
  'SuperTrainSupremelyTrained' => l.fldSuperTrainSupremelyTrained,
  'Ribbon' => l.fldRibbon,
  'RibbonCount' => l.fldRibbonCount,
  'TechRecord' => l.fldTechRecord,
  'MovePurchased' => l.fldMovePurchased,
  'MoveMastered' => l.fldMoveMastered,
  'MovePlus' => l.fldMovePlus,
  'BoxWallpaper' => l.fldBoxWallpaper,
  'GiftRibbon' => l.fldGiftRibbon,
  'ItemCount' => l.fldItemCount,
  'BestScore' => l.fldBestScore,
  'Record' => l.fldRecord,
  'Initialized' => l.fldInitialized,
  'ConfusionChance' => l.fldConfusionChance,
  'Points' => l.fldPoints,
  'OPowerState' => l.fldOPowerState,
  'PuffCount' => l.fldPuffCount,
  'Puff' => l.fldPuff,
  'Captured' => l.fldCaptured,
  'Transferred' => l.fldTransferred,
  'GearUnlocked' => l.fldGearUnlocked,
  'PokegearContact' => l.fldPokegearContact,
  'MailWord' => l.fldMailWord,
  // K-31 editors and Pokédex details.
  'BattlePassFile' => l.fldBattlePassFile,
  'BattleTest' => l.fldBattleTest,
  'BattleVideo' => l.secBattleVideo,
  'Berry' => l.fldBerry,
  'CGearSkin' => l.secCgear,
  'ChatterRecording' => l.fldChatterRecording,
  'ChatterRecordingRaw' => l.fldChatterRecordingRaw,
  'FashionItem' => l.fldFashionItem,
  'FashionNew' => l.fldFashionNew,
  'FashionOwned' => l.fldFashionOwned,
  'FashionEquipped' => l.fldFashionEquipped,
  'FashionOwnAll' => l.fldFashionOwnAll,
  'GeonetClear' => l.fldGeonetClear,
  'GeonetPoint' => l.fldGeonetPoint,
  'GeonetSetAll' => l.fldGeonetSetAll,
  'GeonetSetLegal' => l.fldGeonetSetLegal,
  'GlobalFlag' => l.fldGlobalFlag,
  'UnityTowerFlag' => l.fldUnityTowerFlag,
  'UnityTowerFloor' => l.fldUnityTowerFloor,
  'MemoryLink' => l.fldMemoryLink,
  'MusicalShow' => l.fldMusicalShow,
  'PassDelete' => l.fldPassDelete,
  'PassMoveUp' => l.fldPassMoveUp,
  'PassMoveDown' => l.fldPassMoveDown,
  'PassUnlockCustom' => l.fldPassUnlockCustom,
  'PassUnlockRental' => l.fldPassUnlockRental,
  'PlotValue' => l.fldPlotValue,
  'PokedexSkin' => l.fldPokedexSkin,
  'PokestarMovie' => l.fldPokestarMovie,
  'TrainerDefeated' => l.fldTrainerDefeated,
  'TrainerRematchReady' => l.fldTrainerRematchReady,
  'TrainersDefeatAll' => l.fldTrainersDefeatAll,
  'TrainersRebattleAll' => l.fldTrainersRebattleAll,
  'WorldTournament' => l.fldWorldTournament,
  'DexSeen' => l.pokedexSeen,
  'DexCaught' => l.pokedexCaught,
  'DexFormSeenFlag' => l.pokedexSeen,
  'DexFormCaughtFlag' => l.pokedexCaught,
  'DexLanguage' => l.fldLanguage,
  'DexStateSeen' => l.pokedexSeen,
  'DexStateCaught' => l.pokedexCaught,
  'DexStateHeard' => l.fldDexFormHeardFlag,
  'DexMale' => l.fldDexMale,
  'DexFemale' => l.fldDexFemale,
  'DexShinyMale' => l.fldDexShinyMale,
  'DexShinyFemale' => l.fldDexShinyFemale,
  'DexAlphaMale' => l.fldDexAlphaMale,
  'DexAlphaFemale' => l.fldDexAlphaFemale,
  'DexShinyAlphaMale' => l.fldDexShinyAlphaMale,
  'DexShinyAlphaFemale' => l.fldDexShinyAlphaFemale,
  'DexGenderless' => l.fldDexGenderless,
  'DexShiny' => l.fldDexShiny,
  'DexForm' => l.fldDexForm,
  'DexFormShiny' => l.fldDexFormShiny,
  'DexFormHeardFlag' => l.fldDexFormHeardFlag,
  'DexFormViewedFlag' => l.fldDexFormViewedFlag,
  'DexGenderFirst' => l.fldDexGenderFirst,
  'DexGenderBoth' => l.fldDexGenderBoth,
  'DexForeign' => l.fldDexForeign,
  'DexCountSeen' => l.fldDexCountSeen,
  'DexCountObtained' => l.fldDexCountObtained,
  'DexGigantamaxCaught' => l.fldDexGigantamaxCaught,
  'DexBattled' => l.fldDexBattled,
  'DexDisplayForm' => l.fldDexDisplayForm,
  'DexDisplayGender' => l.fldDexDisplayGender,
  'DexDisplayShiny' => l.fldDexDisplayShiny,
  'DexDisplayDynamax' => l.fldDexDisplayDynamax,
  'DexDisplayFemale' => l.fldDexDisplayFemale,
  'DexDisplayAlpha' => l.fldDexDisplayAlpha,
  'DexDisplayGenderDifferent' => l.fldDexDisplayGenderDifferent,
  'DexState' => l.fldDexState,
  'DexIsNew' => l.fldDexIsNew,
  'DexSeenAlpha' => l.fldDexSeenAlpha,
  'DexSeenMega' => l.fldDexSeenMega,
  'DexHeight' => l.fldDexHeight,
  'DexWeight' => l.fldDexWeight,
  'DexMinHeight' => l.fldDexMinHeight,
  'DexMaxHeight' => l.fldDexMaxHeight,
  'DexMinWeight' => l.fldDexMinWeight,
  'DexMaxWeight' => l.fldDexMaxWeight,
  'DexSizeRecorded' => l.fldDexSizeRecorded,
  'DexResearchLevel' => l.fldDexResearchLevel,
  'DexResearchComplete' => l.fldDexResearchComplete,
  'DexResearchPerfect' => l.fldDexResearchPerfect,
  'DexSolitude' => l.fldDexSolitude,
  'DexReport' => l.fldDexReport,
  'DexCompleteEntry' => l.fldDexCompleteEntry,
  'DexClearEntry' => l.fldDexClearEntry,
  'DexNotInGame' => l.fldDexNotInGame,
  'DexGigantamax' => l.fldDexGigantamax,
  'DexRegionPaldea' => l.fldDexRegionPaldea,
  'DexRegionKitakami' => l.fldDexRegionKitakami,
  'DexRegionBlueberry' => l.fldDexRegionBlueberry,
  'PointNone' => l.optPointNone,
  'PointBlue' => l.optPointBlue,
  'PointYellow' => l.optPointYellow,
  'PointRed' => l.optPointRed,
  'DexStateUnknown' => l.optDexStateUnknown,
  'DexGenderSame' => l.optDexGenderSame,
  _ => null,
};

/// Localized title for an engine section or editor id.
String? _section(AppLocalizations l, String id) => switch (id) {
  'origin' => l.secOrigin,
  'moves_detail' => l.secMovesDetail,
  'relearn_moves' => l.secRelearnMoves,
  'condition' => l.secCondition,
  'training' => l.secTraining,
  'contest' => l.secContest,
  'memories' => l.secMemories,
  'super_training' => l.secSuperTraining,
  'ribbons' => l.secRibbons,
  'tech_records' => l.secTechRecords,
  'move_shop' => l.secMoveShop,
  'plus_moves' => l.secPlusMoves,
  'all_fields' => l.secAllFields,
  'records' => l.secRecords,
  'box_layout' => l.secBoxLayout,
  'gift_ribbons' => l.secGiftRibbons,
  'roamer' => l.secRoamer,
  'clock' => l.secClock,
  'clock_initial' => l.secClockInitial,
  'clock_elapsed' => l.secClockElapsed,
  'pokeblocks' => l.secPokeblocks,
  'pokeblock' => l.secPokeblock,
  'apricorns' => l.secApricorns,
  'pokeathlon' => l.secPokeathlon,
  'pokeathlon_best' => l.secPokeathlonBest,
  'safari' => l.secSafari,
  'honey_trees' => l.secHoneyTrees,
  'honey_tree' => l.secHoneyTree,
  'poffins' => l.secPoffins,
  'poffin' => l.secPoffin,
  'chatter' => l.secChatter,
  'unity_tower' => l.secUnityTower,
  'global_link' => l.secGlobalLink,
  'entralink' => l.secEntralink,
  'battle_subway' => l.secBattleSubway,
  'medals' => l.secMedals,
  'medal' => l.secMedal,
  'join_avenue' => l.secJoinAvenue,
  'festa' => l.secFesta,
  'opower' => l.secOpower,
  'pokepuffs' => l.secPokepuffs,
  'link' => l.secLink,
  'encount' => l.secEncount,
  'secret_base' => l.secSecretBase,
  'secret_base_self' => l.secSecretBaseSelf,
  'secret_base_other' => l.secSecretBaseOther,
  'festival_plaza' => l.secFestivalPlaza,
  'festa_facility' => l.secFestaFacility,
  'pokebeans' => l.secPokebeans,
  'resort' => l.secResort,
  'capture_records' => l.secCaptureRecords,
  'transfer_records' => l.secTransferRecords,
  'capture_totals' => l.secCaptureTotals,
  'raid_galar' => l.secRaidGalar,
  'raid_armor' => l.secRaidArmor,
  'raid_crown' => l.secRaidCrown,
  'raid' => l.secRaid,
  'raid_seeds' => l.secRaidSeeds,
  'raid_paldea' => l.secRaidPaldea,
  'raid_kitakami' => l.secRaidKitakami,
  'raid_blueberry' => l.secRaidBlueberry,
  'raid_seven_star' => l.secRaidSevenStar,
  'underground_items' => l.secUndergroundItems,
  'underground_item' => l.secUndergroundItem,
  'seal_stickers' => l.secSealStickers,
  'seal' => l.secSeal,
  'battle_trainers' => l.secBattleTrainers,
  'donuts' => l.secDonuts,
  'donut' => l.secDonut,
  'gear' => l.secGear,
  'gear_outfits' => l.secGearOutfits,
  'save_general' => l.secSaveGeneral,
  'block' => l.secBlock,
  'mailbox' => l.secMailbox,
  'mail' => l.secMail,
  'pokegear' => l.secPokegear,
  'join_avenue_visitor' => l.secJoinAvenueVisitor,
  'join_avenue_occupant' => l.secJoinAvenueOccupant,
  'join_avenue_fan' => l.secJoinAvenueFan,
  'join_avenue_assistant' => l.secJoinAvenueAssistant,
  'battle_pass' => l.secBattlePass,
  'battle_passes' => l.secBattlePasses,
  'battle_trainer' => l.secBattleTrainer,
  'battle_videos' => l.secBattleVideos,
  'battle_video' => l.secBattleVideo,
  'berry_plot' => l.secBerryPlot,
  'berry_field' => l.secBerryField,
  'cgear' => l.secCgear,
  'country' => l.secCountry,
  'dlc5' => l.secDlc5,
  'dlc_content' => l.secDlcContent,
  'pokestar' => l.secPokestar,
  'pwt' => l.secPwt,
  'fashion' => l.secFashion,
  'fashion_category' => l.secFashion,
  'global_link4' => l.secGeonet,
  'dex_status' => l.secDexStatus,
  'dex_seen' => l.secDexSeen,
  'dex_shown' => l.secDexShown,
  'dex_display' => l.secDexDisplay,
  'dex_gender' => l.secDexGender,
  'dex_forms' => l.secDexForms,
  'dex_forms_seen' => l.secDexFormsSeen,
  'dex_forms_shown' => l.secDexFormsShown,
  'dex_languages' => l.secDexLanguages,
  'dex_research' => l.secDexResearch,
  'dex_sizes' => l.secDexSizes,
  'dex_seen_wild' => l.secDexSeenWild,
  'dex_obtained' => l.secDexObtained,
  'dex_caught_wild' => l.secDexCaughtWild,
  _ => null,
};

const _titleTextOnly = {'block', 'country', 'battle_trainer', 'battle_pass'};

String _stat(AppLocalizations l, String s) => switch (s) {
  'HP' => l.statHp,
  'ATK' => l.statAtk,
  'DEF' => l.statDef,
  'SPA' => l.statSpA,
  'SPD' => l.statSpD,
  'SPE' => l.statSpe,
  _ => s,
};

/// "RaidSeed" → "Raid Seed", "HT_HP" → "HT HP" (upstream property names without a translation).
String humanize(String name) {
  final out = StringBuffer();
  for (var i = 0; i < name.length; i++) {
    final c = name[i];
    if (c == '_') {
      out.write(' ');
      continue;
    }
    final upper = c.toUpperCase() == c && c.toLowerCase() != c;
    if (i > 0 && upper) {
      final prev = name[i - 1];
      final prevLower = prev.toLowerCase() == prev && prev.toUpperCase() != prev;
      final nextLower = i + 1 < name.length && name[i + 1].toLowerCase() == name[i + 1] && name[i + 1].toUpperCase() != name[i + 1];
      if (prevLower || (nextLower && prev.toUpperCase() == prev && prev != ' ' && prev != '_')) out.write(' ');
    }
    out.write(c);
  }
  return out.toString().replaceAll('  ', ' ').trim();
}

/// Label for a field: the app's translation, combined with upstream [text] (a move or ribbon name) when both exist.
String fieldLabel(AppLocalizations l, String label, String? text) {
  final id = label.startsWith('all.') ? label.substring(4) : label;
  String? own = _field(l, id);
  if (own == null) {
    final m = RegExp(r'^(HT|AV|GV)_(HP|ATK|DEF|SPA|SPD|SPE)$').firstMatch(id);
    if (m != null) {
      final group = switch (m.group(1)) { 'HT' => l.fldHyperTraining, 'AV' => l.fldAwakeningValue, _ => l.fldGanbaruValue };
      own = '$group · ${_stat(l, m.group(2)!)}';
    }
  }
  final slot = id == 'MoveSlot' ? int.tryParse(text ?? '') : null;
  if (slot != null) return l.fldMoveSlot(slot);
  final t = text == null ? null : translatedText(l, text);
  // Ribbon names, research tasks and language names already say what they are.
  if (t != null && t.isNotEmpty) return own == null || _textOnly.contains(id) ? t : '$own · $t';
  return own ?? humanize(id);
}

const _textOnly = {'Ribbon', 'DexResearchTask', 'DexLanguage', 'PassPokemon'};

/// Engine texts starting with "@" are ids the app translates (a map colour, a Pokédex state); others are shown as they are.
String translatedText(AppLocalizations l, String text) {
  if (!text.startsWith('@')) return text;
  final id = text.substring(1);
  return _field(l, id) ?? humanize(id);
}

/// Title for a section or editor: the app's translation, with upstream [text] (a block name, an index) appended.
String sectionTitle(AppLocalizations l, String title, String? text) {
  final own = _section(l, title);
  final t = text == null ? null : translatedText(l, text);
  // Sections named after one thing (a country, a trainer, a pass) show just its name.
  if (t != null && t.isNotEmpty) return own == null || _titleTextOnly.contains(title) ? t : '$own $t';
  return own ?? humanize(title);
}
