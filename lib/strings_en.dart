import 'strings.dart';

class StringsEn extends Strings {
  const StringsEn();

  // Umum.
  @override
  String get cancel => 'Cancel';
  @override
  String get save => 'Save';
  @override
  String get close => 'Close';
  @override
  String get delete => 'Delete';
  @override
  String get copy => 'Copy';
  @override
  String get paste => 'Paste';
  @override
  String get done => 'Done';
  @override
  String get gotIt => 'Got it';
  @override
  String get notNow => 'Not now';
  @override
  String get continueNext => 'Continue';
  @override
  String get processing => 'Working...';
  @override
  String get show => 'Show';
  @override
  String get hide => 'Hide';
  @override
  String get settings => 'Settings';
  @override
  String saveFailed(String why) => 'Could not save: $why';
  @override
  String get nothingMatches => 'Nothing matches';

  // Password dan brankas.
  @override
  String get password => 'Password';
  @override
  String get masterPassword => 'Master password';
  @override
  String get repeatMasterPassword => 'Repeat master password';
  @override
  String get newMasterPassword => 'New master password';
  @override
  String get repeatNewMasterPassword => 'Repeat new master password';
  @override
  String get min10 => 'At least 10 characters';
  @override
  String get masterPasswordMin10 =>
      'The master password needs at least 10 characters';
  @override
  String get passwordsDiffer => 'The passwords do not match';
  @override
  String get wrongMasterPassword => 'Wrong master password';
  @override
  String get forgotMasterPassword => 'Forgot your master password?';
  @override
  String get unlock => 'Unlock';
  @override
  String get unlockVault => 'Unlock vault';
  @override
  String get createVault => 'Create vault';
  @override
  String get lockVault => 'Lock vault';
  @override
  String get lockVaultHint => 'Lock vault (disconnects all SSH sessions)';
  @override
  String get welcome => 'Welcome to Sambung';
  @override
  String get unlockSambung => 'Unlock Sambung';
  @override
  String get createIntro =>
      'Create one master password to protect all your hosts and keys.';
  @override
  String get githubEmpty =>
      'GitHub is connected, but there is no vault there yet.';
  @override
  String get fromGitHub => 'Already have a vault? Get it from GitHub';
  @override
  String openFailed(String why) => 'Could not open the vault: $why';
  @override
  String readFailed(String why) => 'Could not read the vault: $why';
  @override
  String restoreFailed(String why) => 'Could not restore the vault: $why';
  @override
  String vaultSaveFailed(String why) => 'Could not save the vault: $why';
  @override
  String get badVaultSettings =>
      'The vault has unreasonable encryption settings';
  @override
  String get unknownVaultVersion => 'Unknown vault version';
  @override
  String get lockAndDisconnect => 'Lock and disconnect?';
  @override
  String lockWarning(int n) => n == 1
      ? '1 connected SSH session will be disconnected.'
      : '$n connected SSH sessions will be disconnected.';
  @override
  String get lock => 'Lock';

  // Buka cepat.
  @override
  String get quickPhone => 'Unlock with fingerprint or phone PIN';
  @override
  String get quickComputer => 'Remember on this computer';
  @override
  String get quickPhoneHint =>
      'No need to type the master password on this phone again.';
  @override
  String get quickComputerHint =>
      'Anyone using your computer account can open Sambung.';
  @override
  String get useFingerprint => 'Use fingerprint or PIN';
  @override
  String get fingerprintPrompt => 'Use your fingerprint or screen lock';
  @override
  String get quickStale =>
      'The key saved on this device is no longer valid. Enter your master password once more.';
  @override
  String quickFailed(String why) => '$why Enter your master password.';
  @override
  String get quickOffTitle => 'Master password still needed';
  @override
  String quickOff(String why) => '$why You can turn it on again in Settings.';
  @override
  String get secureStorageBroken =>
      'Secure storage on this phone cannot be used.';
  @override
  String get needScreenLock =>
      'Set up a screen lock or fingerprint in your phone settings first.';
  @override
  String get keyringUnavailable =>
      'Secure storage on this computer is locked or not available.';

  // Recovery key.
  @override
  String get recoveryKey => 'Recovery key';
  @override
  String get saveRecoveryKey => 'Save your recovery key';
  @override
  String get recoveryIntro =>
      'This code opens your vault if you forget the master password. Write it on paper or keep it in a password manager, not only on this device.';
  @override
  String get copyCode => 'Copy code';
  @override
  String get copied => 'Copied';
  @override
  String get recoveryReplaces => 'This code will replace your old one.';
  @override
  String get recoveryWarning =>
      'Anyone with this code and a copy of your vault can open it, so do not share it.';
  @override
  String get iSavedIt => 'I have saved it';
  @override
  String get activate => 'Activate';
  @override
  String get wrongRecoveryKey => 'Wrong recovery key. Check each group again.';
  @override
  String get recoverTitle => 'Forgot master password';
  @override
  String get recoverIntro =>
      'Enter the recovery key you saved, then create a new master password.';
  @override
  String get noRecoveryKey =>
      'This vault has no recovery key yet. If another device can still open it, create a recovery key there in Settings.';
  @override
  String get restore => 'Restore';
  @override
  String get recoveryActive =>
      'Active. Use it if you forget the master password.';
  @override
  String get recoveryMissing =>
      'Not set. Without it, a forgotten master password cannot be recovered.';
  @override
  String get replace => 'Replace';
  @override
  String get create => 'Create';

  // Sinkronisasi.
  @override
  String get githubSync => 'GitHub sync';
  @override
  String get githubDenied => 'GitHub rejected the sign-in. Try again.';
  @override
  String githubVaultUnreadable(String why) =>
      'Could not read the vault on GitHub: $why';
  @override
  String get githubUnreachable =>
      'Could not reach GitHub. Check your internet connection.';
  @override
  String get repoNotReady =>
      'Cannot access the repo yet. Make sure both steps are done.';
  @override
  String browserFailed(String url) =>
      'The browser did not open. Open this yourself: $url';
  @override
  String get syncIntro =>
      'Hosts and keys are kept in your own private GitHub repo. They are encrypted on this device first, so GitHub cannot read them.';
  @override
  String get enterCode => 'Enter this code on the GitHub page:';
  @override
  String get waitingGitHub => 'Waiting for approval on GitHub...';
  @override
  String get repoIntro =>
      'Sambung will only have access to one repo. You only need to do this once.';
  @override
  String createRepo(String repo) => 'Create the $repo repo';
  @override
  String get createRepoHint =>
      'The name is already filled in. Make sure it is Private, then click Create. Skip this if the repo exists.';
  @override
  String get grantRepo => 'Give access to that repo';
  @override
  String grantRepoHint(String repo) =>
      'Choose "Only select repositories", then pick $repo.';
  @override
  String get vaultFound => 'Your vault was found. Enter its master password.';
  @override
  String get vaultMerge =>
      'There is already a vault on GitHub. Enter its master password to merge the two. After this, this device uses the same master password.';
  @override
  String get signInGitHub => 'Sign in with GitHub';
  @override
  String get openGitHub => 'Open GitHub';
  @override
  String get syncOff => 'Sync is not set up';
  @override
  String get syncing => 'Syncing...';
  @override
  String get synced => 'Synced';
  @override
  String get syncOffline =>
      'You are offline. Changes will be sent once you are connected again.';
  @override
  String get syncLoginExpired =>
      'Your GitHub sign-in has expired. Connect again.';
  @override
  String syncFailed(String why) => 'Sync failed: $why';
  @override
  String repoName(String repo) => 'Repo: $repo';
  @override
  String get disconnect => 'Disconnect';
  @override
  String get signInAgain => 'Sign in again';
  @override
  String get syncNow => 'Sync now';
  @override
  String repoPublic(String repo) =>
      'The $repo repo is public. Make it private first.';
  @override
  String get repoGone =>
      'The vault repo was not found, or access to it was removed';
  @override
  String get codeExpired => 'The code has expired. Try again.';
  @override
  String get loginCancelled => 'The sign-in was cancelled on GitHub.';
  @override
  String loginFailed(String why) => 'GitHub sign-in failed: $why';
  @override
  String githubStatus(int status) => 'GitHub answered with status $status';
  @override
  String githubError(int status, String? why) =>
      'GitHub answered $status: ${why ?? 'no details'}';
  @override
  String get otherVaultKey =>
      'The vault on GitHub uses a different key. Disconnect, then connect again to merge it.';
  @override
  String get githubBusy =>
      'Another device keeps changing the vault on GitHub. Try again shortly.';

  // Daftar host.
  @override
  String get hosts => 'Hosts';
  @override
  String get hostList => 'Host list';
  @override
  String get newHost => 'New host';
  @override
  String get searchHostsShort => 'Search or user@address';
  @override
  String get searchHosts =>
      'Search hosts, or type user@address and press Enter';
  @override
  String get clearSearch => 'Clear search';
  @override
  String get all => 'All';
  @override
  String get noHosts => 'No hosts yet';
  @override
  String get noHostsHint =>
      'Save a server once, then connect with a single tap.';
  @override
  String get addFirstHost => 'Add your first host';
  @override
  String get noMatchHint =>
      'To connect right away, type it in full, like root@10.0.0.5';
  @override
  String get others => 'Others';
  @override
  String get pinned => 'Pinned';
  @override
  String get recent => 'Recent';
  @override
  String connectTo(String address) => 'Connect to $address';
  @override
  String connectAs(String user, int port) => 'As $user, port $port';
  @override
  String userAndPort(String user, int port) => '$user, port $port';
  @override
  String get openNewSession => 'Open new session';
  @override
  String get pin => 'Pin';
  @override
  String get unpin => 'Unpin';
  @override
  String get edit => 'Edit';
  @override
  String get duplicate => 'Duplicate';
  @override
  String openSessions(int n) => n == 1 ? '1 open session' : '$n open sessions';
  @override
  String menuOf(String name) => 'Menu for $name';
  @override
  String copyOf(String name) => '$name (copy)';
  @override
  String deleteHost(String name) => 'Delete $name?';
  @override
  String deleteHostBody(String target) =>
      '$target and its password or key will be deleted from the vault.';

  // Formulir host.
  @override
  String get editHost => 'Edit host';
  @override
  String get required => 'Required';
  @override
  String get keyNeedsPassphrase => 'This key needs a passphrase';
  @override
  String get badPrivateKey => 'Not a recognized private key';
  @override
  String get address => 'Address or IP';
  @override
  String get addressHint => '10.0.0.5 or root@10.0.0.5:22';
  @override
  String get username => 'Username';
  @override
  String get port => 'Port';
  @override
  String get portRange => '1 to 65535';
  @override
  String get signInMethod => 'Sign-in method';
  @override
  String get privateKey => 'Private key';
  @override
  String get privateKeyHint => 'Paste the file contents, such as id_ed25519';
  @override
  String get passphrase => 'Key passphrase (if any)';
  @override
  String get passwordHint => 'Leave empty to be asked each time you connect.';
  @override
  String get inTheList => 'In the list';
  @override
  String get nameOptional => 'Name (optional)';
  @override
  String get nameHint => 'For example Production server';
  @override
  String get groupOptional => 'Group (optional)';
  @override
  String get groupHint => 'For example Office';
  @override
  String get serverFingerprint => 'Server fingerprint';
  @override
  String get saveAndConnect => 'Save & connect';

  // Sesi dan tab.
  @override
  String get localTerminal => 'Local terminal';
  @override
  String get newLocalTerminal => 'New local terminal';
  @override
  String get newConnection => 'New connection';
  @override
  String get searchAnything => 'Search anything';
  @override
  String get searchCommands => 'Search sessions, hosts, or commands';
  @override
  String get sessionOpen => 'Open session';
  @override
  String closeNamed(String name) => 'Close $name';
  @override
  String get closeSession => 'Close session';
  @override
  String get sessionMenu => 'Session menu';
  @override
  String get duplicateSession => 'Duplicate session';
  @override
  String get duplicateTab => 'Duplicate tab';
  @override
  String get splitLayout => 'Split layout';
  @override
  String get splitRight => 'Split right';
  @override
  String get splitDown => 'Split down';
  @override
  String get layoutTwoSideBySide => '2 panels (side by side)';
  @override
  String get layoutTwoTopBottom => '2 panels (top & bottom)';
  @override
  String get layoutThreePanels => '3 panels';
  @override
  String get layoutFourGrid => '4 panels (2×2)';
  @override
  String get closePane => 'Close pane';
  @override
  String get switchPane => 'Switch pane';
  @override
  String get chooseSession => 'Choose session';
  @override
  String get openTabs => 'Open tabs';
  @override
  String get moveToNewTab => 'Move to new tab';
  @override
  String get unlockToSeeHosts => 'Unlock the vault to connect to saved hosts.';
  @override
  String get closeOthers => 'Close others';
  @override
  String get closeToRight => 'Close to the right';
  @override
  String get closeToLeft => 'Close to the left';
  @override
  String get closeAll => 'Close all';
  @override
  String get closeRunningTitle => 'Close running session?';
  @override
  String get closeWindowTitle => 'Close Sambung?';
  @override
  String closeSessionWarning(String name) =>
      'A program or connection is still running in $name.';
  @override
  String closeSessionsWarning(int n) => n == 1
      ? '1 session still has a running program or connection.'
      : '$n sessions still have running programs or connections.';
  @override
  String get saveHost => 'Save host';
  @override
  String get backToTerminal => 'Back to terminal';
  @override
  String get offerSaveHost => 'Save this host for later?';
  @override
  String get dismiss => 'No thanks';
  @override
  String get trustTitle => 'Trust this server?';
  @override
  String trustBody(String address, String key) =>
      'First time connecting to $address.\n\n$key\n\nCompare it with the fingerprint on the server if you can.';
  @override
  String get trust => 'Trust';
  @override
  String signInTo(String name) => 'Sign in to $name';
  @override
  String get signIn => 'Sign in';

  // Keadaan sesi.
  @override
  String get connecting => 'Connecting';
  @override
  String get connectingWait => 'Connecting...';
  @override
  String get connected => 'Connected';
  @override
  String get ended => 'Ended';
  @override
  String get failed => 'Failed';
  @override
  String get opening => 'Opening';
  @override
  String get running => 'Running';
  @override
  String get connectAgain => 'Connect again';
  @override
  String get openAgain => 'Open again';
  @override
  String get tryAgain => 'Try again';
  @override
  String get setUpHost => 'Set up host';
  @override
  String get technicalDetails => 'Technical details';
  @override
  String get selectAll => 'Select all';
  @override
  String get clearSelection => 'Clear selection';
  @override
  String get openLink => 'Open link';
  @override
  String get copyLink => 'Copy link';
  @override
  String get click => 'click';
  @override
  String linkHint(String key) => '$key+click to open';
  @override
  String get connectionLost => 'Connection lost.';
  @override
  String get sessionEnded => 'Session ended.';
  @override
  String get terminalEnded => 'Terminal ended.';
  @override
  String get shellStopped => 'The shell stopped right away.';
  @override
  String shellFailed(String path) => 'Could not run the shell $path.';

  // Penjelasan kegagalan koneksi.
  @override
  String get hostKeyChanged =>
      "This server's identity has changed. Someone may be intercepting the connection. If the server really was reinstalled, open Edit host and delete its fingerprint.";
  @override
  String hostKeyDetail(String saved, String received) =>
      'Saved: $saved\nReceived: $received';
  @override
  String get loginRejected =>
      'Sign-in rejected. Check the username, password, or private key.';
  @override
  String get notTrusted => 'This server is not trusted.';
  @override
  String get keyUnreadable =>
      'Could not open the private key. Check the key and its passphrase.';
  @override
  String get serverSilent =>
      'The server is not responding. Make sure it is on and that your network or VPN is right.';
  @override
  String connectionRefused(int port) =>
      'The server refused the connection on port $port. Make sure SSH is running and the port is right.';
  @override
  String addressNotFound(String address) =>
      'Address $address was not found. Check the spelling.';
  @override
  String get serverUnreachable =>
      'The server cannot be reached from this network.';
  @override
  String get connectionFailed => 'Could not connect to the server.';
  @override
  String get connectionCut =>
      'The connection was lost before the terminal was ready.';

  // Pengaturan.
  @override
  String get language => 'Language';
  @override
  String get appTheme => 'App theme';
  @override
  String get themeSystem => 'Match system';
  @override
  String get themeDark => 'Dark';
  @override
  String get themeLight => 'Light';
  @override
  String get terminalColors => 'Terminal colors';
  @override
  String get colorNight => 'Night';
  @override
  String get colorBlack => 'Black';
  @override
  String get colorLight => 'Light';
  @override
  String get fontSize => 'Font size';
  @override
  String get smallerFont => 'Smaller text';
  @override
  String get largerFont => 'Larger text';
  @override
  String get touchHint =>
      'In the terminal, pinch with two fingers to change the text size. Press and hold to select text. Tap a link to open it.';
  @override
  String get keyboardShortcuts => 'Keyboard shortcuts';
  @override
  String get switchSession => 'Switch session';
  @override
  String get goToSession => 'Go to session 1 to 9';
  @override
  String get copyAndPaste => 'Copy and paste';

  // Baris tombol di layar sentuh, dibaca pembaca layar.
  @override
  String get interrupt => 'Stop the command, Ctrl C';
  @override
  String get arrowUp => 'Up arrow';
  @override
  String get arrowDown => 'Down arrow';
  @override
  String get arrowLeft => 'Left arrow';
  @override
  String get arrowRight => 'Right arrow';
  @override
  String get closeKeyboard => 'Close keyboard';
  @override
  String get openKeyboard => 'Open keyboard';
  @override
  String keyLocked(String name) => '$name, locked';

  // SLOT-01 sesi tahan putus
  @override
  String get reconnectWaiting => 'Reconnecting';
  @override
  String reconnectIn(int seconds) => seconds == 1
      ? 'Connection lost. Reconnecting in 1 second'
      : 'Connection lost. Reconnecting in $seconds seconds';
  @override
  String get reconnectTrying => 'Connection lost. Reconnecting...';
  @override
  String get reconnectNow => 'Connect now';
  @override
  String get reconnectStop => 'Stop';
  @override
  String reconnectAt(String time) => 'reconnected $time';
  @override
  String get reconnectNeedsInput =>
      'Connection lost. Sign in again to reconnect.';
  @override
  String get reconnectAuto => 'Reconnect automatically';
  @override
  String get reconnectAutoHint =>
      'Opens a new shell after a drop. Running programs only survive inside tmux or screen.';
  @override
  String get reconnectNotificationChannel => 'Active SSH sessions';
  @override
  String reconnectNotificationBody(int count) =>
      count == 1 ? '1 connected session' : '$count connected sessions';
  @override
  String get reconnectDisconnectAll => 'Disconnect all';

  // SLOT-02 perintah saat tersambung
  @override
  String get startupCommandOptional => 'Command on connect (optional)';
  @override
  String get startupCommandHelper =>
      'For example tmux new -A -s work so you can pick up your work from another device.';

  // SLOT-03 perintah tersimpan
  @override
  String get savedCommands => 'Saved commands';
  @override
  String get snippetNew => 'New command';
  @override
  String get snippetEdit => 'Edit command';
  @override
  String get snippetSearch => 'Search saved commands';
  @override
  String get snippetRun => 'Run';
  @override
  String get snippetTypeOnly => 'Type only';
  @override
  String get snippetName => 'Name';
  @override
  String get snippetNameHint => 'For example: Check disk space';
  @override
  String get snippetCommand => 'Command';
  @override
  String get snippetCommandHint => 'For example: df -h';
  @override
  String get snippetRunImmediately => 'Run right away';
  @override
  String get snippetRunImmediatelyHint =>
      'When off, tapping only types it so you can finish it first.';
  @override
  String get snippetLocked => 'Vault is locked';
  @override
  String get snippetLockedHint =>
      'Unlock the vault to see and run your saved commands.';
  @override
  String get snippetEmpty => 'No saved commands yet';
  @override
  String get snippetEmptyHint =>
      'Save a command once, then run it with one tap on any device.';
  @override
  String get snippetAddFirst => 'Add your first command';
  @override
  String get snippetNotConnected =>
      'Not connected yet. You can still manage the list.';
  @override
  String get snippetNoSession =>
      'Open a terminal session to run commands. You can still manage the list.';
  @override
  String snippetDelete(String name) => 'Delete $name?';
  @override
  String get snippetDeleteBody =>
      'This command will be deleted from the vault.';

  // SLOT-04 cari di terminal
  @override
  String get searchInTerminal => 'Find in terminal';
  @override
  String get searchPrevious => 'Previous match';
  @override
  String get searchNext => 'Next match';
  @override
  String get searchMatchCase => 'Match case';
  @override
  String get searchNoMatch => 'Not found';
  @override
  String searchCount(int current, int total) => '$current of $total';

  // SLOT-05 file di server
  @override
  String get filesTitle => 'Server files';
  @override
  String get filesUp => 'Parent folder';
  @override
  String get filesRefresh => 'Refresh';
  @override
  String get filesPathHint => 'Enter folder path';
  @override
  String get filesGo => 'Go to folder';
  @override
  String get filesShowHidden => 'Show hidden files';
  @override
  String get filesHideHidden => 'Hide hidden files';
  @override
  String get filesNewFolder => 'New folder';
  @override
  String get filesUpload => 'Upload';
  @override
  String get filesDownload => 'Download';
  @override
  String get filesRename => 'Rename';
  @override
  String get filesCopyPath => 'Copy path';
  @override
  String get filesPathCopied => 'Path copied';
  @override
  String get filesEmptyFolder => 'This folder is empty';
  @override
  String get filesLoading => 'Opening folder...';
  @override
  String get filesBrokenLink => 'Broken link';
  @override
  String get filesLink => 'Link';
  @override
  String get filesFolderName => 'Folder name';
  @override
  String get filesNewName => 'New name';
  @override
  String get filesInvalidName => 'Name cannot contain / or be . or ..';
  @override
  String filesDeleteTitle(String name) => 'Delete $name?';
  @override
  String get filesDeleteFileBody =>
      'This file will be permanently deleted from the server.';
  @override
  String get filesDeleteLinkBody =>
      'Only this link will be removed. Its target will not be touched.';
  @override
  String get filesDeleteEmptyFolderBody =>
      'This empty folder will be deleted from the server.';
  @override
  String filesDeleteFolderBody(int count) => count == 1
      ? 'This folder and 1 item inside it will be permanently deleted.'
      : 'This folder and $count items inside it will be permanently deleted.';
  @override
  String get filesCounting => 'Counting folder contents...';
  @override
  String get filesConflictTitle => 'File already exists';
  @override
  String filesConflictBody(String name) =>
      '"$name" already exists here. What should happen?';
  @override
  String get filesReplace => 'Replace';
  @override
  String get filesKeepBoth => 'Keep both';
  @override
  String get filesSkip => 'Skip';
  @override
  String get filesTransfers => 'Transfers';
  @override
  String get filesClearDone => 'Clear finished';
  @override
  String get filesQueued => 'Waiting';
  @override
  String get filesTransferDone => 'Done';
  @override
  String get filesTransferCancelled => 'Cancelled';
  @override
  String get filesCancelTransfer => 'Cancel transfer';
  @override
  String get filesCloseBusyTitle => 'Transfers are still running';
  @override
  String filesCloseBusyBody(int count) => count == 1
      ? '1 transfer is still running. Closing will cancel it.'
      : '$count transfers are still running. Closing will cancel them.';
  @override
  String get filesCloseAndCancel => 'Close and cancel';
  @override
  String get filesDisconnected =>
      'Connection lost. Reconnect the session, then tap Refresh.';
  @override
  String get filesPermissionDenied => 'Permission denied.';
  @override
  String get filesNotFound => 'File or folder not found.';
  @override
  String get filesDiskFull => 'Not enough storage space.';
  @override
  String get filesSftpUnsupported => 'This server does not support SFTP.';
  @override
  String get filesConnectionLost => 'Connection lost.';
  @override
  String get filesAlreadyExists => 'That name is already taken.';
  @override
  String filesOperationFailed(String why) => 'Could not complete action: $why';
  @override
  String filesMoreActions(String name) => 'Actions for $name';
  @override
  String get filesEditPath => 'Edit path';
  @override
  String filesUploaded(String name) => 'Uploaded $name';
  @override
  String filesDownloaded(String name) => 'Downloaded $name';
  @override
  String get filesSaveFailed => 'Could not save the file.';

  // SLOT-06 port forwarding
  @override
  String get forwardsTitle => 'Ports';
  @override
  String forwardsTitleCount(int n) => 'Ports ($n)';
  @override
  String get forwardsEmptyHint =>
      'Open a service on the server from this device, or the other way around.';
  @override
  String get forwardsAdd => 'Add port';
  @override
  String get forwardsEdit => 'Edit port';
  @override
  String get forwardsAddTemporary => 'Add temporary port';
  @override
  String get forwardsTemporaryBadge => 'Temporary';
  @override
  String get forwardsTemporaryHint =>
      'Temporary ports are not saved to the host. They close when the tab closes.';
  @override
  String get forwardsNextConnectHint => 'Changes apply on the next connection.';
  @override
  String get forwardsTypeLocal => 'Local';
  @override
  String get forwardsTypeRemote => 'Remote';
  @override
  String get forwardsTypeSocks => 'Proxy (SOCKS5)';
  @override
  String get forwardsDescLocal =>
      'Reach a service on the server from this device';
  @override
  String get forwardsDescRemote =>
      'Reach a service on this device from the server';
  @override
  String get forwardsDescSocks => 'Use the server as a proxy (SOCKS5)';
  @override
  String get forwardsListenPort => 'Port to open';
  @override
  String get forwardsListenPortHint => 'For example 5432';
  @override
  String get forwardsTargetLocal => 'Target on server';
  @override
  String get forwardsTargetRemote => 'Target on this device';
  @override
  String get forwardsTargetHint => 'localhost:5432';
  @override
  String get forwardsTargetHelper =>
      'Use host:port, or just a port for localhost. For IPv6, use [::1]:5432.';
  @override
  String get forwardsBadTarget => 'Enter host:port (port 1 to 65535)';
  @override
  String get forwardsDuplicate =>
      'Another rule already uses this side, address, and port';
  @override
  String get forwardsLowPortNote =>
      'Ports below 1024 usually need special permission.';
  @override
  String get forwardsAdvanced => 'Advanced';
  @override
  String get forwardsBindHost => 'Listen address';
  @override
  String get forwardsBindHostHelper =>
      'Default is 127.0.0.1 (this device only).';
  @override
  String get forwardsPublicWarning =>
      'Other devices on the network can connect through this port.';
  @override
  String get forwardsStatusOpening => 'Opening...';
  @override
  String get forwardsStatusOpen => 'Open';
  @override
  String get forwardsStatusStopped => 'Stopped';
  @override
  String get forwardsStatusFailed => 'Failed';
  @override
  String get forwardsStop => 'Stop';
  @override
  String get forwardsStart => 'Open again';
  @override
  String get forwardsCopyAddress => 'Copy address';
  @override
  String get forwardsEditRule => 'Edit rule';
  @override
  String get forwardsDeleteRule => 'Remove rule';
  @override
  String get forwardsPaletteHint =>
      'View or add forwarded ports for this session';
  @override
  String forwardsOpenCount(int n) => n == 1 ? '1 port open' : '$n ports open';
  @override
  String forwardsInUseByOther(int port) =>
      'Port $port is already used by another program.';
  @override
  String forwardsInUseBySambung(int port) =>
      'Port $port is already opened by another Sambung session.';
  @override
  String get forwardsHeldByOldConnection =>
      'The server may still be holding this port for the dropped connection. Trying again for up to 10 minutes.';
  @override
  String get forwardsServerRefused =>
      'Server refused to open this port. Check AllowTcpForwarding or GatewayPorts on the server.';
  @override
  String forwardsPermissionDenied(int port) =>
      'Permission denied for port $port.';
  @override
  String forwardsOpenFailed(String detail) => 'Could not open port: $detail';
  @override
  String forwardsTargetUnreachable(String target) =>
      'Could not reach $target. Check that the service is running.';
  @override
  String forwardsConnectionError(String detail) =>
      'A forwarded connection failed: $detail';
  @override
  String get forwardsNoActiveSession =>
      'Session is not connected. Ports open automatically when connected.';
  @override
  String get forwardsPanelEmpty => 'No ports are forwarded in this session.';

  // SLOT-07 jump host
  @override
  String get jumpConnectThrough => 'Connect through';
  @override
  String get jumpDirect => 'Direct';
  @override
  String get jumpDeletedHost => 'Deleted host';
  @override
  String jumpVia(String name) => 'via $name';
  @override
  String get jumpViaMissing => 'missing jump host';
  @override
  String jumpDeleteWarning(int n) => n == 1
      ? '1 other host connects through this server and will stop working until edited.'
      : '$n other hosts connect through this server and will stop working until edited.';
  @override
  String jumpFailed(String name, String reason) =>
      'Could not connect to $name: $reason';
  @override
  String jumpHostKeyChanged(String name) =>
      "$name's identity has changed. Someone may be intercepting the connection. If the server really was reinstalled, open Edit host for $name and delete its fingerprint.";
  @override
  String jumpForwardFailed(String jump, String target) =>
      '$jump could not reach $target.';
  @override
  String jumpForwardTimeout(String jump, String target) =>
      '$jump could not reach $target: no response.';
  @override
  String jumpForwardDenied(String jump) =>
      '$jump does not allow forwarding connections.';
  @override
  String get jumpMissing =>
      'The jump host for this server was deleted. Open Edit host to pick another one or connect directly.';
  @override
  String get jumpLoop =>
      'The jump host chain forms a loop. Open Edit host and check Connect through.';
  @override
  String get jumpTooDeep =>
      'Too many jump hosts in a row (maximum 5). Open Edit host to shorten the chain.';
}
