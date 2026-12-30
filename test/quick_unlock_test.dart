import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sambung/github.dart';
import 'package:sambung/prefs.dart';
import 'package:sambung/quick_unlock.dart';
import 'package:sambung/secret_store.dart';
import 'package:sambung/unlock_page.dart';
import 'package:sambung/vault.dart';

class FakeStore implements SecretStore {
  String? value;
  Exception? error;
  int reads = 0;

  void _check() {
    if (error != null) throw error!;
  }

  @override
  Future<bool> exists() async => value != null;
  @override
  Future<String?> read() async {
    reads++;
    _check();
    return value;
  }

  @override
  Future<void> write(String v) async {
    _check();
    value = v;
  }

  @override
  Future<void> clear() async => value = null;
}

const fast = KdfParams(memory: 64, iterations: 1);
final cancelled = SecretCancelled();

void main() {
  late Directory dir;
  late File file;
  late Prefs prefs;
  late FakeStore store;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('sambung');
    file = File('${dir.path}/v.json');
    prefs = Prefs(File('${dir.path}/tampilan.json'));
    store = FakeStore();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<Vault> create() async {
    final v = await Vault.create(file, 'p', kdf: fast);
    await v.put(Host(id: 'a', label: 'A', address: 'x', username: 'u'));
    return v;
  }

  test('kunci tersimpan membuka brankas dan tidak tertulis di file', () async {
    final vault = await create();
    final quick = QuickUnlock(prefs, store: store, asksUser: true);
    expect(await quick.open(file), isNull);
    await quick.enable(vault);
    expect((await quick.open(file))!.hosts.single.label, 'A');
    await prefs.saved;
    for (final f in dir.listSync().whereType<File>()) {
      expect(f.readAsStringSync(), isNot(contains(store.value!)));
    }
    expect(await vault.export(), isNot(contains(store.value!)));
  });

  test('kunci lama dibuang bila brankas berganti', () async {
    final quick = QuickUnlock(prefs, store: store, asksUser: true);
    await quick.enable(await create());
    await create();
    await expectLater(quick.open(file), throwsA(isA<QuickUnlockStale>()));
    expect(store.value, isNull);
  });

  test('batal menyimpan kunci, kerusakan membuangnya', () async {
    final quick = QuickUnlock(prefs, store: store, asksUser: true);
    await quick.enable(await create());
    store.error = cancelled;
    await expectLater(quick.open(file), throwsA(isA<QuickUnlockCancelled>()));
    expect(store.value, isNotNull);
    store.error = SecretBroken();
    await expectLater(quick.open(file), throwsA(isA<QuickUnlockStale>()));
    expect(store.value, isNull);
  });

  test('keyring terkunci tidak membuang kunci', () async {
    final quick = QuickUnlock(prefs, store: store, asksUser: false);
    await quick.enable(await create());
    store.error = SecretUnavailable();
    await expectLater(quick.open(file), throwsA(isA<QuickUnlockFailed>()));
    expect(store.value, isNotNull);
  });

  test('tombol Kunci membuang kunci hanya di komputer', () async {
    final vault = await create();
    final phone = QuickUnlock(prefs, store: store, asksUser: true);
    await phone.enable(vault);
    await phone.locked();
    expect(store.value, isNotNull);
    await QuickUnlock(prefs, store: store, asksUser: false).locked();
    expect(store.value, isNull);
    expect(prefs.quickUnlock, isTrue);
  });

  Future<List<Vault>> page(
    WidgetTester tester, {
    bool asksUser = true,
    bool auto = true,
  }) async {
    final opened = <Vault>[];
    await tester.pumpWidget(
      MaterialApp(
        home: UnlockPage(
          file: file,
          github: GitHub(clientId: '', appSlug: ''),
          ready: Future.value(),
          quick: QuickUnlock(prefs, store: store, asksUser: asksUser),
          auto: auto,
          onUnlocked: opened.add,
        ),
      ),
    );
    return opened;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('sekali password, berikutnya langsung terbuka', (tester) async {
    await tester.runAsync(create);
    final first = await page(tester);
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'p');
    await tester.tap(find.text('Unlock'));
    await settle(tester);
    expect(first, hasLength(1));
    expect(store.value, isNotNull);
    await tester.pumpWidget(const SizedBox());
    final second = await page(tester);
    await settle(tester);
    expect(second, hasLength(1));
  });

  testWidgets('batal menampilkan password dan tombol coba lagi', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await QuickUnlock(
        prefs,
        store: store,
        asksUser: true,
      ).enable(await create());
    });
    store.error = cancelled;
    final opened = await page(tester);
    await settle(tester);
    expect(opened, isEmpty);
    expect(find.byType(TextField), findsOneWidget);
    store.error = null;
    await tester.tap(find.text('Use fingerprint or PIN'));
    await settle(tester);
    expect(opened, hasLength(1));
  });

  testWidgets('setelah dikunci tidak langsung meminta sidik jari', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await QuickUnlock(
        prefs,
        store: store,
        asksUser: true,
      ).enable(await create());
    });
    await page(tester, auto: false);
    await settle(tester);
    expect(store.reads, 0);
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('gagal menyimpan kunci tetap membuka brankas', (tester) async {
    await tester.runAsync(create);
    store.error = SecretUnavailable();
    final opened = await page(tester);
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'p');
    await tester.tap(find.text('Unlock'));
    await settle(tester);
    expect(find.textContaining('Set up a screen lock'), findsOneWidget);
    await tester.tap(find.text('Got it'));
    await settle(tester);
    expect(opened, hasLength(1));
    expect(prefs.quickUnlock, isFalse);
  });

  group('DesktopChannelSecretStore', () {
    const channel = MethodChannel('sambung/kunci');

    void mockChannel(Future<Object?>? Function(MethodCall call)? handler) {
      TestWidgetsFlutterBinding.ensureInitialized();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, handler);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    }

    test('exists, write, read, dan clear lewat MethodChannel', () async {
      String? stored;
      final calls = <String>[];
      mockChannel((call) async {
        calls.add(call.method);
        switch (call.method) {
          case 'exists':
            return stored != null;
          case 'read':
            return stored;
          case 'write':
            stored = (call.arguments as Map)['value'] as String;
            return null;
          case 'clear':
            stored = null;
            return null;
          default:
            return null;
        }
      });

      final desktopStore = DesktopChannelSecretStore();
      expect(await desktopStore.exists(), isFalse);
      expect(await desktopStore.read(), isNull);

      await desktopStore.write('rahasia');
      expect(await desktopStore.exists(), isTrue);
      expect(await desktopStore.read(), 'rahasia');

      await desktopStore.clear();
      expect(await desktopStore.exists(), isFalse);
      expect(await desktopStore.read(), isNull);
      expect(calls, [
        'exists',
        'read',
        'write',
        'exists',
        'read',
        'clear',
        'exists',
        'read',
      ]);
    });

    test('memetakan galat platform dan plugin yang hilang', () async {
      String? errorCode;
      mockChannel((call) async => throw PlatformException(code: errorCode!));

      final desktopStore = DesktopChannelSecretStore();
      errorCode = 'batal';
      await expectLater(desktopStore.read(), throwsA(isA<SecretCancelled>()));

      errorCode = 'rusak';
      await expectLater(desktopStore.read(), throwsA(isA<SecretBroken>()));

      errorCode = 'tidak_tersedia';
      await expectLater(
        desktopStore.write('x'),
        throwsA(isA<SecretUnavailable>()),
      );

      // Tanpa handler terdaftar, MethodChannel melempar MissingPluginException.
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      await expectLater(
        desktopStore.exists(),
        throwsA(isA<SecretUnavailable>()),
      );
    });

    test('alur QuickUnlock desktop enable, open, dan locked', () async {
      String? stored;
      mockChannel((call) async {
        switch (call.method) {
          case 'exists':
            return stored != null;
          case 'read':
            return stored;
          case 'write':
            stored = (call.arguments as Map)['value'] as String;
            return null;
          case 'clear':
            stored = null;
            return null;
          default:
            return null;
        }
      });

      final vault = await create();
      final quick = QuickUnlock(
        prefs,
        store: DesktopChannelSecretStore(),
        asksUser: false,
      );

      expect(await quick.open(file), isNull);
      await quick.enable(vault);
      await prefs.saved;
      expect(prefs.quickUnlock, isTrue);
      expect(stored, isNotNull);

      final opened = await quick.open(file);
      expect(opened!.hosts.single.label, 'A');

      await quick.locked();
      expect(stored, isNull);
      expect(prefs.quickUnlock, isTrue);
      expect(await quick.open(file), isNull);
    });
  });
}
