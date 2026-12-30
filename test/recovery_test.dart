import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sambung/github.dart';
import 'package:sambung/prefs.dart';
import 'package:sambung/quick_unlock.dart';
import 'package:sambung/secret_store.dart';
import 'package:sambung/settings_dialog.dart';
import 'package:sambung/theme.dart';
import 'package:sambung/unlock_page.dart';
import 'package:sambung/vault.dart';

const fast = KdfParams(memory: 64, iterations: 1);

/// Tanpa ini tes memakai keyring sungguhan milik komputer yang menjalankannya.
class MemoryStore implements SecretStore {
  String? value;
  @override
  Future<bool> exists() async => value != null;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async => value = v;
  @override
  Future<void> clear() async => value = null;
}

void main() {
  late Directory dir;
  late File file;
  late Prefs prefs;
  Vault? opened;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('sambung');
    file = File('${dir.path}/v.json');
    prefs = Prefs(File('${dir.path}/tampilan.json'));
    opened = null;
  });
  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows menolak bila berkasnya belum sempat ditutup.
      if (!Platform.isWindows) rethrow;
    }
  });

  Future<void> show(WidgetTester t, Widget home) =>
      t.pumpWidget(MaterialApp(theme: appTheme(Brightness.dark), home: home));

  Widget unlockPage() => UnlockPage(
    file: file,
    github: GitHub(),
    ready: Future.value(),
    quick: QuickUnlock(prefs, store: MemoryStore(), asksUser: false),
    auto: false,
    onUnlocked: (v) => opened = v,
  );

  /// Enkripsi berjalan di isolate, jadi perlu waktu sungguhan.
  Future<void> until(WidgetTester t, bool Function() done) async {
    for (var i = 0; i < 100 && !done(); i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(done(), isTrue);
  }

  Finder field(String label) => find.widgetWithText(TextField, label);

  testWidgets('lupa password: pulihkan dengan recovery key', (t) async {
    final code = newRecoveryCode();
    await t.runAsync(() async {
      final v = await Vault.create(file, 'password-lama', kdf: fast);
      await v.put(Host(id: 'a', label: 'A', address: 'x', username: 'u'));
      await v.setRecovery(code);
    });
    await show(t, unlockPage());
    await t.tap(find.text('Forgot your master password?'));
    await until(t, () => field('Recovery key').evaluate().isNotEmpty);
    await t.enterText(field('Recovery key'), 'AAAA-BBBB');
    await t.enterText(field('New master password'), 'password-baru');
    await t.enterText(field('Repeat new master password'), 'password-baru');
    await t.tap(find.text('Restore'));
    await until(
      t,
      () => find.textContaining('Wrong recovery key').evaluate().isNotEmpty,
    );
    await t.enterText(field('Recovery key'), code);
    await t.tap(find.text('Restore'));
    await until(t, () => opened != null);
    expect(opened!.hosts.single.label, 'A');
    await t.runAsync(() => Vault.unlock(file, 'password-baru'));
  });

  testWidgets('tanpa recovery key ada penjelasannya', (t) async {
    await t.runAsync(() => Vault.create(file, 'password-lama', kdf: fast));
    await show(t, unlockPage());
    await t.tap(find.text('Forgot your master password?'));
    await until(
      t,
      () => find.textContaining('has no recovery key').evaluate().isNotEmpty,
    );
  });

  testWidgets('kode baru aktif hanya setelah dinyatakan tersimpan', (t) async {
    t.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(400, 800);
    addTearDown(t.view.reset);
    final vault = (await t.runAsync(
      () => Vault.create(file, 'password-lama', kdf: fast),
    ))!;
    await show(t, Scaffold(body: SettingsDialog(prefs, vault: vault)));
    Future<void> open(String button) async {
      await t.ensureVisible(find.text(button));
      await t.tap(find.text(button));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
    }

    await open('Create');
    await t.tap(find.text('Activate'));
    await t.pump();
    expect(vault.hasRecovery, isFalse);
    await t.tap(find.text('Not now'));
    await t.pump(const Duration(milliseconds: 300));
    expect(vault.hasRecovery, isFalse);

    await open('Create');
    String? copied;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (c) async {
        if (c.method == 'Clipboard.setData') copied = c.arguments['text'];
        return null;
      },
    );
    await t.ensureVisible(find.text('Copy code'));
    await t.tap(find.text('Copy code'));
    await t.ensureVisible(find.text('I have saved it'));
    await t.tap(find.text('I have saved it'));
    await t.pump();
    await t.tap(find.text('Activate'));
    await until(t, () => find.text('Activate').evaluate().isEmpty);
    expect(find.text('Replace'), findsOneWidget);
    await t.runAsync(
      () => OpenedVault.withRecovery(file.readAsStringSync(), copied!),
    );
  });
}
