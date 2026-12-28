// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:goldpins_engine/goldpins_engine.dart';

import '../l10n/app_localizations.dart';
import 'session.dart';
import 'store/safe_write.dart';

export 'session.dart' show AppErrorCode;

/// Maps a stable error code to an actionable, localized sentence.
String errorMessage(AppLocalizations l10n, String code) => switch (code) {
      EngineErrorCode.unsupportedSave => l10n.errorUnsupported,
      EngineErrorCode.corruptSave || EngineErrorCode.badChecksum => l10n.errorCorrupt,
      EngineErrorCode.multipleSaves => l10n.errorMultipleSaves,
      EngineErrorCode.engineMissing => l10n.errorEngineMissing,
      EngineErrorCode.notAvailable => l10n.readOnlyNotice,
      EngineErrorCode.invalidRequest => l10n.errorInvalidEdit,
      AppErrorCode.readFile => l10n.errorReadFile,
      AppErrorCode.reopenFile => l10n.errorReopenFile,
      AppErrorCode.folderMismatch => l10n.errorFolderMismatch,
      AppErrorCode.notKinkanFolder => l10n.errorNotKinkanFolder,
      AppErrorCode.kinkanMissing => l10n.errorKinkanMissing,
      AppErrorCode.kinkanNotConnected => l10n.errorKinkanNotConnected,
      AppErrorCode.kinkanSaveNotFound => l10n.errorKinkanSaveNotFound,
      AppErrorCode.partyLast => l10n.errorPartyLast,
      AppErrorCode.boxFull => l10n.errorBoxFull,
      StoreErrorCode.gameRunning => l10n.errorGameRunning,
      StoreErrorCode.leaseHeld => l10n.errorLeaseHeld,
      StoreErrorCode.sourceChanged => l10n.errorSourceChanged,
      StoreErrorCode.folderNotWritable => l10n.errorFolderNotWritable,
      StoreErrorCode.backupMissing => l10n.errorBackupMissing,
      StoreErrorCode.backupFailed ||
      StoreErrorCode.writeFailed ||
      StoreErrorCode.verifyFailed ||
      EngineErrorCode.serializeSelfCheckFailed =>
        l10n.errorWriteFailed,
      _ => l10n.errorGeneric,
    };

String noticeMessage(AppLocalizations l10n, Notice n) => switch (n) {
      Notice.saved => l10n.savedNotice,
      Notice.restored => l10n.restoredNotice,
      Notice.exported => l10n.exportedNotice,
      Notice.legalityFixed => l10n.legalityFixedNotice,
      Notice.batchDone => l10n.batchDoneNotice,
      Notice.encounterGenerated => l10n.encounterGeneratedNotice,
      Notice.giftReceived => l10n.giftReceivedNotice,
      Notice.imported => l10n.importedNotice,
    };
