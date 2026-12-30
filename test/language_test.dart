import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sambung/github.dart';
import 'package:sambung/main.dart';
import 'package:sambung/prefs.dart';
import 'package:sambung/secret_store.dart';
import 'package:sambung/strings.dart';
import 'package:sambung/vault.dart';

void main() {
  late Directory dir;
  late File file;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('sambung');
    file = File('${dir.path}/tampilan.json');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('Inggris bawaannya, pilihan bahasa tersimpan', () async {
    // Pengaturan dari versi yang belum punya pilihan bahasa.
    file.writeAsStringSync('{"themeMode":"dark"}');
    final p = Prefs(file);
    expect(p.language, Language.en);
    p.language = Language.id;
    await p.saved;
    expect(Prefs(file).language, Language.id);
    file.writeAsStringSync('{"language":"xx","fontSize":20}');
    expect(Prefs(file).language, Language.en);
    expect(Prefs(file).fontSize, 20);
  });

  testWidgets('bahasa berganti seketika tanpa menutup sesi', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    tester.view.physicalSize = const Size(1280, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      SambungApp(
        File('${dir.path}/v.json'),
        // Tes tidak boleh menyentuh keyring komputer.
        Prefs(file)..quickUnlock = false,
      ),
    );
    await tester.pump();
    expect(find.text('Local terminal'), findsOneWidget);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Bahasa Indonesia').hitTestable());
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Pengaturan'), findsOneWidget);
    expect(find.text('Terminal lokal'), findsOneWidget);
    expect(find.text('Local terminal'), findsNothing);
    // Teks bawaan Flutter ikut berganti.
    final context = tester.element(find.text('Pengaturan'));
    expect(MaterialLocalizations.of(context).copyButtonLabel, 'Salin');
    await tester.tap(find.text('Selesai'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // Layar pertama juga punya tombol bahasa, untuk HP yang belum punya
    // brankas.
    await tester.tap(find.text('Host'));
    await tester.pump();
    expect(find.text('Selamat datang di Sambung'), findsOneWidget);
    await tester.tap(find.text('English'));
    await tester.pump();
    expect(find.text('Welcome to Sambung'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    debugDefaultTargetPlatformOverride = null;
  });

  test('pesan kegagalan mengikuti bahasa saat ditampilkan', () {
    final e = GitHubException((tr) => tr.repoGone, 404);
    expect(explain(e, Language.en.strings), contains('was not found'));
    expect(explain(e, Language.id.strings), contains('tidak ditemukan'));
    expect(
      () => OpenedVault.hasRecovery('{"version":9}'),
      throwsA(
        isA<AppException>().having(
          (e) => e.message(Language.id.strings),
          'pesan',
          'Versi brankas tidak dikenal',
        ),
      ),
    );
  });

  testWidgets('jendela sidik jari Android mengikuti bahasa', (tester) async {
    final titles = <Object?>[];
    const channel = MethodChannel('sambung/kunci');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      titles.add((call.arguments as Map)['title']);
      return null;
    });
    var language = Language.en;
    final store = AndroidSecretStore(() => language.strings);
    await store.read();
    language = Language.id;
    await store.write('x');
    expect(titles, ['Unlock Sambung', 'Buka Sambung']);
  });

  test('tidak ada teks yang ditulis langsung di tampilan', () {
    final literal = RegExp(
      r'''(?:\bText\(|\b(?:tooltip|labelText|hintText|helperText|title|subtitle|body|action):)\s*r?['"](?!\$)[^'"$]*[A-Za-z]{3}''',
    );
    // Nama aplikasi dan contoh perintah sama di semua bahasa.
    const same = ["title: 'Sambung"];
    final found = [
      for (final f in Directory('lib').listSync().whereType<File>())
        if (!f.path.contains('strings'))
          for (final m in literal.allMatches(f.readAsStringSync()))
            if (!same.any(m[0]!.startsWith)) '${f.path}: ${m[0]}',
    ];
    expect(found, isEmpty);
  });

  test('terjemahan tidak tertinggal dalam bahasa Inggris', () {
    Map<String, String> read(String code) => {
      for (final m in RegExp(
        r'String (?:get )?(\w+)(?:\([^)]*\))?\s*=>\s*([^;]+);',
      ).allMatches(File('lib/strings_$code.dart').readAsStringSync()))
        m[1]!: m[2]!,
    };
    final en = read('en'), id = read('id');
    expect(id.keys, en.keys);
    expect(en, hasLength(greaterThan(200)));
    // Istilah yang memang sama di kedua bahasa.
    const same = {
      'password',
      'masterPassword',
      'recoveryKey',
      'repoName',
      'userAndPort',
      'username',
      'port',
      'privateKey',
    };
    expect({
      for (final k in en.keys)
        if (en[k] == id[k]) k,
    }, same);
  });
}
