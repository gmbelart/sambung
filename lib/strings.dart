import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'strings_en.dart';
import 'strings_id.dart';

/// Bahasa yang didukung. Urutannya yang tampil di pengaturan.
enum Language {
  en('English', StringsEn()),
  id('Bahasa Indonesia', StringsId());

  const Language(this.endonym, this.strings);

  /// Nama bahasa dalam bahasa itu sendiri.
  final String endonym;
  final Strings strings;

  Locale get locale => Locale(name);
}

/// Teks yang baru dipilih bahasanya saat ditampilkan, supaya pesan yang sudah
/// ada ikut berganti ketika bahasanya diubah.
typedef Message = String Function(Strings tr);

/// Kegagalan yang penjelasannya boleh dibaca pengguna.
class AppException implements Exception {
  const AppException(this.message);
  final Message message;

  @override
  String toString() => message(const StringsEn());
}

/// Penjelasan [error] untuk pengguna. Pesan dari sistem tampil apa adanya.
String explain(Object error, Strings tr) =>
    error is AppException ? error.message(tr) : '$error';

extension StringsContext on BuildContext {
  /// Semua teks dalam bahasa yang sedang dipakai.
  Strings get tr =>
      Localizations.of<Strings>(this, Strings) ?? const StringsEn();
}

class _Delegate extends LocalizationsDelegate<Strings> {
  const _Delegate();

  @override
  bool isSupported(Locale locale) =>
      Language.values.asNameMap().containsKey(locale.languageCode);

  @override
  Future<Strings> load(Locale locale) =>
      SynchronousFuture(Language.values.byName(locale.languageCode).strings);

  @override
  bool shouldReload(_Delegate old) => false;
}

/// Semua teks yang dilihat pengguna. Teks baru ditambahkan di sini, lalu
/// kompilator menolak bahasa yang belum punya terjemahannya.
abstract class Strings {
  const Strings();

  static const delegate = _Delegate();

  // Umum.
  String get cancel;
  String get save;
  String get close;
  String get delete;
  String get copy;
  String get paste;
  String get done;
  String get gotIt;
  String get notNow;
  String get continueNext;
  String get processing;
  String get show;
  String get hide;
  String get settings;
  String saveFailed(String why);
  String get nothingMatches;

  // Password dan brankas.
  String get password;
  String get masterPassword;
  String get repeatMasterPassword;
  String get newMasterPassword;
  String get repeatNewMasterPassword;
  String get min10;
  String get masterPasswordMin10;
  String get passwordsDiffer;
  String get wrongMasterPassword;
  String get forgotMasterPassword;
  String get unlock;
  String get unlockVault;
  String get createVault;
  String get lockVault;
  String get lockVaultHint;
  String get welcome;
  String get unlockSambung;
  String get createIntro;
  String get githubEmpty;
  String get fromGitHub;
  String openFailed(String why);
  String readFailed(String why);
  String restoreFailed(String why);
  String vaultSaveFailed(String why);
  String get badVaultSettings;
  String get unknownVaultVersion;
  String get lockAndDisconnect;
  String lockWarning(int n);
  String get lock;

  // Buka cepat.
  String get quickPhone;
  String get quickComputer;
  String get quickPhoneHint;
  String get quickComputerHint;
  String get useFingerprint;
  String get fingerprintPrompt;
  String get quickStale;
  String quickFailed(String why);
  String get quickOffTitle;
  String quickOff(String why);
  String get secureStorageBroken;
  String get needScreenLock;
  String get keyringUnavailable;

  // Recovery key.
  String get recoveryKey;
  String get saveRecoveryKey;
  String get recoveryIntro;
  String get copyCode;
  String get copied;
  String get recoveryReplaces;
  String get recoveryWarning;
  String get iSavedIt;
  String get activate;
  String get wrongRecoveryKey;
  String get recoverTitle;
  String get recoverIntro;
  String get noRecoveryKey;
  String get restore;
  String get recoveryActive;
  String get recoveryMissing;
  String get replace;
  String get create;

  // Sinkronisasi.
  String get githubSync;
  String get githubDenied;
  String githubVaultUnreadable(String why);
  String get githubUnreachable;
  String get repoNotReady;
  String browserFailed(String url);
  String get syncIntro;
  String get enterCode;
  String get waitingGitHub;
  String get repoIntro;
  String createRepo(String repo);
  String get createRepoHint;
  String get grantRepo;
  String grantRepoHint(String repo);
  String get vaultFound;
  String get vaultMerge;
  String get signInGitHub;
  String get openGitHub;
  String get syncOff;
  String get syncing;
  String get synced;
  String get syncOffline;
  String get syncLoginExpired;
  String syncFailed(String why);
  String repoName(String repo);
  String get disconnect;
  String get signInAgain;
  String get syncNow;
  String repoPublic(String repo);
  String get repoGone;
  String get codeExpired;
  String get loginCancelled;
  String loginFailed(String why);
  String githubStatus(int status);
  String githubError(int status, String? why);
  String get otherVaultKey;
  String get githubBusy;

  // Daftar host.
  String get hosts;
  String get hostList;
  String get newHost;
  String get searchHostsShort;
  String get searchHosts;
  String get clearSearch;
  String get all;
  String get noHosts;
  String get noHostsHint;
  String get addFirstHost;
  String get noMatchHint;
  String get others;
  String get pinned;
  String get recent;
  String connectTo(String address);
  String connectAs(String user, int port);
  String userAndPort(String user, int port);
  String get openNewSession;
  String get pin;
  String get unpin;
  String get edit;
  String get duplicate;
  String openSessions(int n);
  String menuOf(String name);
  String copyOf(String name);
  String deleteHost(String name);
  String deleteHostBody(String target);

  // Formulir host.
  String get editHost;
  String get required;
  String get keyNeedsPassphrase;
  String get badPrivateKey;
  String get address;
  String get addressHint;
  String get username;
  String get port;
  String get portRange;
  String get signInMethod;
  String get privateKey;
  String get privateKeyHint;
  String get passphrase;
  String get passwordHint;
  String get inTheList;
  String get nameOptional;
  String get nameHint;
  String get groupOptional;
  String get groupHint;
  String get serverFingerprint;
  String get saveAndConnect;

  // Sesi dan tab.
  String get localTerminal;
  String get newLocalTerminal;
  String get newConnection;
  String get searchAnything;
  String get searchCommands;
  String get sessionOpen;
  String closeNamed(String name);
  String get closeSession;
  String get sessionMenu;
  String get duplicateSession;
  String get duplicateTab;
  String get splitLayout;
  String get splitRight;
  String get splitDown;
  String get layoutTwoSideBySide;
  String get layoutTwoTopBottom;
  String get layoutThreePanels;
  String get layoutFourGrid;
  String get closePane;
  String get switchPane;
  String get chooseSession;
  String get openTabs;
  String get moveToNewTab;
  String get unlockToSeeHosts;
  String get closeOthers;
  String get closeToRight;
  String get closeToLeft;
  String get closeAll;
  String get closeRunningTitle;
  String get closeWindowTitle;
  String closeSessionWarning(String name);
  String closeSessionsWarning(int n);
  String get saveHost;
  String get backToTerminal;
  String get offerSaveHost;
  String get dismiss;
  String get trustTitle;
  String trustBody(String address, String key);
  String get trust;
  String signInTo(String name);
  String get signIn;

  // Keadaan sesi.
  String get connecting;
  String get connectingWait;
  String get connected;
  String get ended;
  String get failed;
  String get opening;
  String get running;
  String get connectAgain;
  String get openAgain;
  String get tryAgain;
  String get setUpHost;
  String get technicalDetails;
  String get selectAll;
  String get clearSelection;
  String get openLink;
  String get copyLink;
  String get click;
  String linkHint(String key);
  String get connectionLost;
  String get sessionEnded;
  String get terminalEnded;
  String get shellStopped;
  String shellFailed(String path);

  // Penjelasan kegagalan koneksi.
  String get hostKeyChanged;
  String hostKeyDetail(String saved, String received);
  String get loginRejected;
  String get notTrusted;
  String get keyUnreadable;
  String get serverSilent;
  String connectionRefused(int port);
  String addressNotFound(String address);
  String get serverUnreachable;
  String get connectionFailed;
  String get connectionCut;

  // Pengaturan.
  String get language;
  String get appTheme;
  String get themeSystem;
  String get themeDark;
  String get themeLight;
  String get terminalColors;
  String get colorNight;
  String get colorBlack;
  String get colorLight;
  String get fontSize;
  String get smallerFont;
  String get largerFont;
  String get touchHint;
  String get keyboardShortcuts;
  String get switchSession;
  String get goToSession;
  String get copyAndPaste;

  // Baris tombol di layar sentuh, dibaca pembaca layar.
  String get interrupt;
  String get arrowUp;
  String get arrowDown;
  String get arrowLeft;
  String get arrowRight;
  String get closeKeyboard;
  String get openKeyboard;
  String keyLocked(String name);

  // SLOT-01 sesi tahan putus
  String get reconnectWaiting;
  String reconnectIn(int seconds);
  String get reconnectTrying;
  String get reconnectNow;
  String get reconnectStop;
  String reconnectAt(String time);
  String get reconnectNeedsInput;
  String get reconnectAuto;
  String get reconnectAutoHint;
  String get reconnectNotificationChannel;
  String reconnectNotificationBody(int count);
  String get reconnectDisconnectAll;

  // SLOT-02 perintah saat tersambung
  String get startupCommandOptional;
  String get startupCommandHelper;

  // SLOT-03 perintah tersimpan
  String get savedCommands;
  String get snippetNew;
  String get snippetEdit;
  String get snippetSearch;
  String get snippetRun;
  String get snippetTypeOnly;
  String get snippetName;
  String get snippetNameHint;
  String get snippetCommand;
  String get snippetCommandHint;
  String get snippetRunImmediately;
  String get snippetRunImmediatelyHint;
  String get snippetLocked;
  String get snippetLockedHint;
  String get snippetEmpty;
  String get snippetEmptyHint;
  String get snippetAddFirst;
  String get snippetNotConnected;
  String get snippetNoSession;
  String snippetDelete(String name);
  String get snippetDeleteBody;

  // SLOT-04 cari di terminal
  String get searchInTerminal;
  String get searchPrevious;
  String get searchNext;
  String get searchMatchCase;
  String get searchNoMatch;
  String searchCount(int current, int total);

  // SLOT-05 file di server
  String get filesTitle;
  String get filesUp;
  String get filesRefresh;
  String get filesPathHint;
  String get filesGo;
  String get filesShowHidden;
  String get filesHideHidden;
  String get filesNewFolder;
  String get filesUpload;
  String get filesDownload;
  String get filesRename;
  String get filesCopyPath;
  String get filesPathCopied;
  String get filesEmptyFolder;
  String get filesLoading;
  String get filesBrokenLink;
  String get filesLink;
  String get filesFolderName;
  String get filesNewName;
  String get filesInvalidName;
  String filesDeleteTitle(String name);
  String get filesDeleteFileBody;
  String get filesDeleteLinkBody;
  String get filesDeleteEmptyFolderBody;
  String filesDeleteFolderBody(int count);
  String get filesCounting;
  String get filesConflictTitle;
  String filesConflictBody(String name);
  String get filesReplace;
  String get filesKeepBoth;
  String get filesSkip;
  String get filesTransfers;
  String get filesClearDone;
  String get filesQueued;
  String get filesTransferDone;
  String get filesTransferCancelled;
  String get filesCancelTransfer;
  String get filesCloseBusyTitle;
  String filesCloseBusyBody(int count);
  String get filesCloseAndCancel;
  String get filesDisconnected;
  String get filesPermissionDenied;
  String get filesNotFound;
  String get filesDiskFull;
  String get filesSftpUnsupported;
  String get filesConnectionLost;
  String get filesAlreadyExists;
  String filesOperationFailed(String why);
  String filesMoreActions(String name);
  String get filesEditPath;
  String filesUploaded(String name);
  String filesDownloaded(String name);
  String get filesSaveFailed;

  // SLOT-06 port forwarding
  String get forwardsTitle;
  String forwardsTitleCount(int n);
  String get forwardsEmptyHint;
  String get forwardsAdd;
  String get forwardsEdit;
  String get forwardsAddTemporary;
  String get forwardsTemporaryBadge;
  String get forwardsTemporaryHint;
  String get forwardsNextConnectHint;
  String get forwardsTypeLocal;
  String get forwardsTypeRemote;
  String get forwardsTypeSocks;
  String get forwardsDescLocal;
  String get forwardsDescRemote;
  String get forwardsDescSocks;
  String get forwardsListenPort;
  String get forwardsListenPortHint;
  String get forwardsTargetLocal;
  String get forwardsTargetRemote;
  String get forwardsTargetHint;
  String get forwardsTargetHelper;
  String get forwardsBadTarget;
  String get forwardsDuplicate;
  String get forwardsLowPortNote;
  String get forwardsAdvanced;
  String get forwardsBindHost;
  String get forwardsBindHostHelper;
  String get forwardsPublicWarning;
  String get forwardsStatusOpening;
  String get forwardsStatusOpen;
  String get forwardsStatusStopped;
  String get forwardsStatusFailed;
  String get forwardsStop;
  String get forwardsStart;
  String get forwardsCopyAddress;
  String get forwardsEditRule;
  String get forwardsDeleteRule;
  String get forwardsPaletteHint;
  String forwardsOpenCount(int n);
  String forwardsInUseByOther(int port);
  String forwardsInUseBySambung(int port);
  String get forwardsServerRefused;
  String get forwardsHeldByOldConnection;
  String forwardsPermissionDenied(int port);
  String forwardsOpenFailed(String detail);
  String forwardsTargetUnreachable(String target);
  String forwardsConnectionError(String detail);
  String get forwardsNoActiveSession;
  String get forwardsPanelEmpty;

  // SLOT-07 jump host
  String get jumpConnectThrough;
  String get jumpDirect;
  String get jumpDeletedHost;
  String jumpVia(String name);
  String get jumpViaMissing;
  String jumpDeleteWarning(int n);
  String jumpFailed(String name, String reason);
  String jumpHostKeyChanged(String name);
  String jumpForwardFailed(String jump, String target);
  String jumpForwardTimeout(String jump, String target);
  String jumpForwardDenied(String jump);
  String get jumpMissing;
  String get jumpLoop;
  String get jumpTooDeep;
}
