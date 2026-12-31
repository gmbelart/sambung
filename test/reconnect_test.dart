import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sambung/background.dart';
import 'package:sambung/hosts_page.dart';
import 'package:sambung/main.dart';
import 'package:sambung/prefs.dart';
import 'package:sambung/reconnect.dart';
import 'package:sambung/ssh_link.dart';
import 'package:sambung/strings.dart';
import 'package:sambung/terminal_page.dart';
import 'package:sambung/vault.dart';
import 'package:xterm/xterm.dart';

import 'ssh_server.dart';

const _fast = KdfParams(memory: 64, iterations: 1);

class _FixedRandom implements Random {
  _FixedRandom(this.value);
  final double value;
  @override
  bool nextBool() => value >= 0.5;
  @override
  double nextDouble() => value;
  @override
  int nextInt(int max) => (value * max).floor().clamp(0, max - 1);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ReconnectPolicy dan canRetry', () {
    test('urutan jeda 1, 2, 5, 10, 20, lalu 30 detik dan acak 0-20%', () {
      final zeroJitter = ReconnectPolicy(random: _FixedRandom(0));
      final maxJitter = ReconnectPolicy(random: _FixedRandom(1));
      const expected = [1, 2, 5, 10, 20, 30, 30, 30];
      for (var i = 0; i < expected.length; i++) {
        final d0 = zeroJitter.next(attempt: i, elapsed: Duration.zero)!;
        final d1 = maxJitter.next(attempt: i, elapsed: Duration.zero)!;
        expect(d0, Duration(seconds: expected[i]));
        expect(d1, Duration(milliseconds: expected[i] * 1200));
      }
    });

    test('berhenti setelah 15 menit sejak putus', () {
      final policy = ReconnectPolicy(jitter: 0);
      expect(
        policy.next(attempt: 5, elapsed: const Duration(minutes: 14)),
        const Duration(seconds: 30),
      );
      expect(
        policy.next(
          attempt: 5,
          elapsed: const Duration(minutes: 14, seconds: 40),
        ),
        isNull,
      );
      expect(
        policy.next(attempt: 0, elapsed: const Duration(minutes: 15)),
        isNull,
      );
    });

    test('canRetry membedakan galat sementara dan galat tetap', () {
      expect(canRetry(const SocketException('reset')), isTrue);
      expect(canRetry(TimeoutException('timeout')), isTrue);
      expect(canRetry(SSHStateError('closed')), isTrue);
      expect(canRetry(SSHAuthAbortError('connection closed')), isTrue);
      expect(
        canRetry(SSHAuthAbortError('aborted', SSHStateError('closed'))),
        isTrue,
      );

      expect(canRetry(SSHAuthFailError('rejected')), isFalse);
      expect(canRetry(const HostKeyChanged('a', 'b')), isFalse);
      expect(canRetry(SSHHostkeyError('untrusted')), isFalse);
      expect(canRetry(SSHKeyDecodeError('bad pem')), isFalse);
      expect(canRetry(SSHKeyDecryptError('bad passphrase')), isFalse);
      expect(canRetry(UnsupportedError('unsupported key')), isFalse);
      expect(canRetry(const InteractiveAuthRequired()), isFalse);
      expect(
        canRetry(SSHAuthAbortError('aborted', SSHHostkeyError('untrusted'))),
        isFalse,
      );
    });
  });

  group('ConnectionMonitor', () {
    test(
      'ping yang melewati batas memicu timeout dan tidak menumpuk',
      () async {
        var pings = 0;
        var timeouts = 0;
        final stuck = Completer<void>();
        final monitor = ConnectionMonitor(
          ping: () {
            pings++;
            return stuck.future;
          },
          onTimeout: () => timeouts++,
          interval: const Duration(milliseconds: 30),
          timeout: const Duration(milliseconds: 120),
        )..start();

        // Tunggu beberapa tick interval; ping kedua tidak boleh dikirim saat
        // ping pertama masih menggantung.
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(pings, 1);
        expect(timeouts, 0);

        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(pings, 1);
        expect(timeouts, 1);
        expect(monitor.active, isFalse);
        monitor.stop();
      },
    );

    test('pingNow memperketat batas waktu tanpa mengirim ping ganda', () async {
      var pings = 0;
      var timeouts = 0;
      final stuck = Completer<void>();
      final monitor = ConnectionMonitor(
        ping: () {
          pings++;
          return stuck.future;
        },
        onTimeout: () => timeouts++,
        interval: const Duration(seconds: 10),
        timeout: const Duration(seconds: 10),
      )..start();

      monitor.pingNow();
      expect(pings, 1);
      // Aplikasi kembali dibuka: perketat batas tanpa menumpuk ping.
      monitor.pingNow(limit: const Duration(milliseconds: 50));
      expect(pings, 1);
      await Future<void>.delayed(const Duration(milliseconds: 90));
      expect(timeouts, 1);
      monitor.stop();
    });
  });

  group('SshSession sambung ulang dengan TestSshServer', () {
    final skip = TestSshServer.missing;
    late TestSshServer server;
    late Vault vault;
    late Directory dir;

    if (skip == null) {
      setUpAll(() async => server = await TestSshServer.start());
      tearDownAll(() => server.dispose());
    }

    setUp(() async {
      dir = Directory.systemTemp.createTempSync('sambung_reconnect');
      vault = await Vault.create(File('${dir.path}/v.json'), 'p', kdf: _fast);
    });

    tearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    Future<void> until(
      bool Function() done, {
      Duration limit = const Duration(seconds: 10),
    }) async {
      final stop = DateTime.now().add(limit);
      while (!done() && DateTime.now().isBefore(stop)) {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }
      expect(done(), isTrue);
    }

    String screen(Session s) => s.terminal.buffer.getText();

    SshSession openAuto(
      Host host, {
      bool trust = false,
      AskSecret? askSecret,
      ReconnectPolicy? policy,
      Strings Function()? strings,
      DateTime Function()? now,
    }) {
      final s = SshSession(
        host,
        vault,
        (_, _, _) async => trust,
        askSecret ?? (_, _, {echo = false}) async => null,
      );
      s.configureReconnect(
        enabled: () => true,
        policy:
            policy ??
            ReconnectPolicy(
              delays: const [
                Duration(milliseconds: 50),
                Duration(milliseconds: 80),
                Duration(milliseconds: 100),
              ],
              maxElapsed: const Duration(seconds: 10),
              jitter: 0,
            ),
        strings: strings ?? () => Language.id.strings,
        now: now ?? () => DateTime(2026, 12, 31, 14, 5),
      );
      return s;
    }

    test(
      'dropConnections tersambung sendiri, tulisan lama dan mode reset normal',
      () async {
        final s = openAuto(server.host('a'));
        await until(() => s.status == SessionStatus.connected);

        s.type('echo sebelum-putus-77\r');
        await until(() => screen(s).contains('sebelum-putus-77'));

        // Simulasikan mode layar penuh, mouse, bracketed paste, dan kursor
        // tersembunyi sebelum putus.
        s.terminal.write('\x1b[?1049h\x1b[?1000h\x1b[?2004h\x1b[?25l');
        expect(s.terminal.isUsingAltBuffer, isTrue);
        expect(s.terminal.bracketedPasteMode, isTrue);
        expect(s.terminal.cursorVisibleMode, isFalse);

        // Shell baru boleh menyalakan bracketed paste lagi, jadi mode dicatat
        // tepat saat tersambung.
        bool? paste;
        s.addListener(() {
          if (s.status == SessionStatus.connected) {
            paste ??= s.terminal.bracketedPasteMode;
          }
        });
        await server.dropConnections();
        await until(() => s.status == SessionStatus.waiting);
        expect(s.isBusy, isTrue);
        expect(s.client, isNull);

        await until(() => s.status == SessionStatus.connected);
        expect(s.client, isNotNull);
        expect(s.terminal.isUsingAltBuffer, isFalse);
        expect(paste, isFalse);
        expect(s.terminal.cursorVisibleMode, isTrue);
        expect(s.terminal.mouseMode, MouseMode.none);

        final text = screen(s);
        expect(text, contains('sebelum-putus-77'));
        expect(text, contains('── tersambung lagi 14:05 ──'));

        s.type('echo sesudah-putus-88\r');
        await until(() => screen(s).contains('sesudah-putus-88'));
        s.release();
      },
      skip: skip,
    );

    test(
      'stop, tunggu dua percobaan gagal, resume lalu tersambung lagi',
      () async {
        final s = openAuto(server.host('b'));
        await until(() => s.status == SessionStatus.connected);

        await server.stop();
        try {
          await until(() => s.status == SessionStatus.waiting);
          await until(() => s.retryAttempt >= 2);
          expect(s.status, SessionStatus.waiting);

          await server.resume();
          await until(() => s.status == SessionStatus.connected);
          s.type('echo pulih-99\r');
          await until(() => screen(s).contains('pulih-99'));
        } finally {
          s.release();
        }
      },
      skip: skip,
    );

    test('exit tidak menyambung ulang otomatis', () async {
      final s = openAuto(server.host('c'));
      await until(() => s.status == SessionStatus.connected);
      s.type('exit\r');
      await until(() => s.status == SessionStatus.ended);
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(s.status, SessionStatus.ended);
      expect(s.hasActiveTimer, isFalse);
      s.release();
    }, skip: skip);

    test('sidik jari berubah saat menunggu berhenti dan menjelaskan', () async {
      final host = server.host('d');
      await vault.put(host);
      final s = openAuto(host);
      await until(() => s.status == SessionStatus.connected);

      await server.stop();
      try {
        await until(() => s.status == SessionStatus.waiting);
        // Ubah sidik jari tersimpan sehingga tidak cocok lagi dengan server.
        host.fingerprint = 'SHA256:berubah';
        await vault.put(host);

        await server.resume();
        await until(() => s.status == SessionStatus.failed);
        expect(s.hasActiveTimer, isFalse);
        expect(
          s.message!(Language.en.strings),
          contains('identity has changed'),
        );
        expect(s.detail!(Language.en.strings), contains(server.fingerprint));
      } finally {
        s.release();
      }
    }, skip: skip);

    test(
      'password tidak tersimpan tidak memanggil askSecret saat otomatis',
      () async {
        var askCalls = 0;
        final host = server.host('e');
        await vault.put(host);
        final s = openAuto(
          host,
          askSecret: (_, _, {echo = false}) async {
            askCalls++;
            return null;
          },
        );
        await until(() => s.status == SessionStatus.connected);

        // Hapus kunci privat sehingga percobaan berikutnya butuh password
        // yang tidak tersimpan dan tidak ada di typedPassword.
        final noKey = Host(
          id: host.id,
          label: host.label,
          address: host.address,
          port: host.port,
          username: host.username,
          fingerprint: host.fingerprint,
        );
        await vault.put(noKey);
        s.host = noKey;
        s.typedPassword = '';

        await server.dropConnections();
        await until(() => s.status == SessionStatus.ended);
        expect(askCalls, 0);
        expect(s.hasActiveTimer, isFalse);
        expect(
          s.message!(Language.en.strings),
          Language.en.strings.reconnectNeedsInput,
        );

        // Saat pengguna menyambung manual, dialog boleh muncul.
        s.reconnect();
        await until(() => askCalls == 1);
        await until(() => s.status == SessionStatus.failed);
        s.release();
      },
      skip: skip,
    );

    test(
      'menutup sesi saat menunggu tidak menyisakan Timer atau koneksi',
      () async {
        final s = openAuto(
          server.host('f'),
          policy: ReconnectPolicy(
            delays: const [Duration(seconds: 5)],
            jitter: 0,
          ),
        );
        await until(() => s.status == SessionStatus.connected);
        await server.dropConnections();
        await until(() => s.status == SessionStatus.waiting);
        expect(s.hasActiveTimer, isTrue);

        s.release();
        expect(s.hasActiveTimer, isFalse);
        expect(s.client, isNull);
        expect(s.retryAt, isNull);
      },
      skip: skip,
    );

    test('ketikan saat putus dibuang dan tidak sampai ke shell baru', () async {
      final s = openAuto(
        server.host('g'),
        policy: ReconnectPolicy(
          delays: const [Duration(milliseconds: 250)],
          jitter: 0,
        ),
      );
      await until(() => s.status == SessionStatus.connected);

      await server.dropConnections();
      await until(() => s.status == SessionStatus.waiting);

      // Ketik perintah berbahaya selama putus.
      s.type('echo JANGAN-TERKIRIM-55\r');
      s.press(TerminalKey.enter);

      await until(() => s.status == SessionStatus.connected);
      s.type('echo AMAN-66\r');
      await until(() => screen(s).contains('AMAN-66'));
      expect(screen(s), isNot(contains('JANGAN-TERKIRIM-55')));
      s.release();
    }, skip: skip);

    test('sambung ulang berhenti setelah batas waktu habis', () async {
      var now = DateTime(2026, 12, 31, 10, 0);
      final s = openAuto(
        server.host('h'),
        policy: ReconnectPolicy(
          delays: const [Duration(milliseconds: 50)],
          maxElapsed: const Duration(milliseconds: 80),
          jitter: 0,
        ),
        now: () => now,
      );
      await until(() => s.status == SessionStatus.connected);

      await server.stop();
      try {
        await until(() => s.status == SessionStatus.waiting);
        now = now.add(const Duration(seconds: 1));
        await until(() => s.status == SessionStatus.ended);
        expect(
          s.message!(Language.en.strings),
          Language.en.strings.connectionLost,
        );
        expect(s.hasActiveTimer, isFalse);
      } finally {
        await server.resume();
        s.release();
      }
    }, skip: skip);

    test('Sambungkan sekarang dan onAppResumed langsung mencoba tanpa timer ganda', () async {
      final s = openAuto(
        server.host('i'),
        policy: ReconnectPolicy(
          delays: const [Duration(seconds: 30)],
          jitter: 0,
        ),
      );
      await until(() => s.status == SessionStatus.connected);
      s.type('echo tetap-ada-11\r');
      await until(() => screen(s).contains('tetap-ada-11'));

      await server.dropConnections();
      await until(() => s.status == SessionStatus.waiting);
      expect(s.retryAt, isNotNull);

      // Tekan Sambungkan sekarang (memanggil reconnect saat waiting) ->
      // langsung menyambung tanpa menunggu 30 detik dan menjaga isi layar.
      s.reconnect();
      await until(() => s.status == SessionStatus.connected);
      expect(screen(s), contains('tetap-ada-11'));

      // Putus lagi, lalu uji onAppResumed saat waiting -> langsung menyambung.
      await server.dropConnections();
      await until(() => s.status == SessionStatus.waiting);
      s.onAppResumed();
      await until(() => s.status == SessionStatus.connected);
      expect(s.retryAt, isNull);
      s.release();
    }, skip: skip);
  });

  group('Prefs, Pengaturan, bilah tunggu, dan saluran Android', () {
    late Directory dir;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('sambung_reconnect_ui');
      BackgroundSessions.reset();
    });

    tearDown(() {
      BackgroundSessions.reset();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    test('autoReconnect bawaan menyala dan tersimpan di Prefs', () async {
      final file = File('${dir.path}/tampilan.json');
      final p = Prefs(file);
      expect(p.autoReconnect, isTrue);

      p.autoReconnect = false;
      await p.saved;
      expect(Prefs(file).autoReconnect, isFalse);

      p.autoReconnect = true;
      await p.saved;
      expect(Prefs(file).autoReconnect, isTrue);
    });

    testWidgets(
      'sakelar Pengaturan mengubah autoReconnect dan tampil rapi di 1280/390, terang/gelap, EN/ID, teks 1.5x',
      (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 1.5;
        addTearDown(() {
          tester.platformDispatcher.clearPlatformBrightnessTestValue();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
          tester.view.reset();
          debugDefaultTargetPlatformOverride = null;
        });

        final vFile = File('${dir.path}/v_set.json');
        final prefs = Prefs(File('${dir.path}/tampilan.json'))
          ..quickUnlock = false;

        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        tester.view.physicalSize = const Size(1280, 720);
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(SambungApp(vFile, prefs));
        await tester.pump();

        await tester.tap(find.byTooltip(Language.en.strings.settings));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));

        for (final (testSize, testPlatform) in const [
          (Size(1280, 720), TargetPlatform.linux),
          (Size(390, 844), TargetPlatform.android),
        ]) {
          debugDefaultTargetPlatformOverride = testPlatform;
          for (final brightness in Brightness.values) {
            for (final lang in Language.values) {
              tester.view.physicalSize = testSize;
              tester.view.devicePixelRatio = 1;
              tester.platformDispatcher.platformBrightnessTestValue =
                  brightness;
              prefs.language = lang;
              await tester.pump();
              expect(tester.takeException(), isNull);
              expect(find.text(lang.strings.reconnectAuto), findsOneWidget);
              expect(find.text(lang.strings.reconnectAutoHint), findsOneWidget);
            }
          }
        }

        // Uji mematikan sakelar di Pengaturan dan memastikan langsung tersimpan.
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        tester.view.physicalSize = const Size(1280, 720);
        prefs.language = Language.id;
        await tester.pump();
        expect(prefs.autoReconnect, isTrue);
        await tester.ensureVisible(find.text('Sambungkan ulang otomatis'));
        await tester.tap(find.text('Sambungkan ulang otomatis'));
        await tester.pump();
        expect(prefs.autoReconnect, isFalse);

        await tester.tap(find.text('Selesai'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      },
    );

    testWidgets(
      'bilah menunggu tampil rapi di 1280/390, terang/gelap, EN/ID, teks 1.5x, tombol >= 44px',
      (tester) async {
        final skip = TestSshServer.missing;
        if (skip != null) return;

        final server = (await tester.runAsync(TestSshServer.start))!;
        try {
          debugDefaultTargetPlatformOverride = TargetPlatform.linux;
          tester.platformDispatcher.textScaleFactorTestValue = 1.5;
          addTearDown(() {
            tester.platformDispatcher.clearPlatformBrightnessTestValue();
            tester.platformDispatcher.clearTextScaleFactorTestValue();
            tester.view.reset();
            debugDefaultTargetPlatformOverride = null;
          });

          final vFile = File('${dir.path}/v_wait.json');
          await tester.runAsync(() async {
            final v = await Vault.create(vFile, 'p', kdf: _fast);
            await v.put(server.host('Server Uji'));
          });
          final prefs = Prefs(File('${dir.path}/tampilan.json'))
            ..quickUnlock = false;

          tester.view.physicalSize = const Size(1280, 720);
          tester.view.devicePixelRatio = 1;
          await tester.pumpWidget(SambungApp(vFile, prefs));
          await tester.pump();

          Future<void> until(bool Function() done) async {
            for (var i = 0; i < 200 && !done(); i++) {
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 50)),
              );
              await tester.pump();
            }
            expect(done(), isTrue);
          }

          await tester.tap(find.text('Hosts'));
          await tester.pump();
          await tester.enterText(find.byType(EditableText).first, 'p');
          await tester.tap(find.text('Unlock'));
          await tester.pump();
          await until(() => find.byType(HostsPage).evaluate().isNotEmpty);

          await tester.tap(find.text('Server Uji'));
          await tester.pump();
          final session = tester
              .widgetList<TerminalPane>(
                find.byType(TerminalPane, skipOffstage: false),
              )
              .map((p) => p.session)
              .whereType<SshSession>()
              .single;
          session.configureReconnect(
            policy: ReconnectPolicy(
              delays: const [Duration(seconds: 20)],
              jitter: 0,
            ),
          );
          await until(() => session.status == SessionStatus.connected);

          // Putus koneksi -> masuk status waiting dengan bilah tunggu.
          await tester.runAsync(server.dropConnections);
          await until(() => session.status == SessionStatus.waiting);

          for (final size in const [Size(1280, 720), Size(390, 844)]) {
            for (final brightness in Brightness.values) {
              for (final lang in Language.values) {
                tester.view.physicalSize = size;
                tester.view.devicePixelRatio = 1;
                tester.platformDispatcher.platformBrightnessTestValue =
                    brightness;
                prefs.language = lang;
                await tester.pump();
                expect(tester.takeException(), isNull);
                expect(find.text(lang.strings.reconnectNow), findsOneWidget);
                expect(find.text(lang.strings.reconnectStop), findsOneWidget);

                final stopBox = tester.getSize(
                  find.ancestor(
                    of: find.text(lang.strings.reconnectStop),
                    matching: find.byWidgetPredicate(
                      (w) => w is Semantics && w.properties.button == true,
                    ),
                  ),
                );
                final nowBox = tester.getSize(
                  find.ancestor(
                    of: find.text(lang.strings.reconnectNow),
                    matching: find.byWidgetPredicate(
                      (w) => w is Semantics && w.properties.button == true,
                    ),
                  ),
                );
                expect(stopBox.height, greaterThanOrEqualTo(44));
                expect(nowBox.height, greaterThanOrEqualTo(44));
              }
            }
          }

          // Menekan Berhenti mengubah status ke ended tanpa menutup tab.
          await tester.tap(find.text(Language.id.strings.reconnectStop));
          await tester.pump();
          expect(session.status, SessionStatus.ended);

          // Kunci brankas dan bersihkan.
          tester.view.physicalSize = const Size(1280, 720);
          await tester.pump();
          await tester.tap(find.byTooltip(Language.id.strings.lockVaultHint));
          await tester.pump();
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 1));
        } finally {
          await tester.runAsync(server.dispose);
        }
      },
    );

    testWidgets(
      'saluran sambung/sesi menerima jumlah benar saat dibuka, putus, ditutup, dan brankas dikunci',
      (tester) async {
        final skip = TestSshServer.missing;
        if (skip != null) return;

        final server = (await tester.runAsync(TestSshServer.start))!;
        try {
          final calls = <Map<Object?, Object?>>[];
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            BackgroundSessions.channel,
            (call) async {
              if (call.method == 'update') {
                calls.add(Map<Object?, Object?>.from(call.arguments as Map));
              }
              return null;
            },
          );
          addTearDown(() {
            tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
              BackgroundSessions.channel,
              null,
            );
          });

          debugDefaultTargetPlatformOverride = TargetPlatform.android;
          tester.view.physicalSize = const Size(390, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(() {
            tester.view.reset();
            debugDefaultTargetPlatformOverride = null;
          });

          final vFile = File('${dir.path}/v.json');
          final h1 = server.host('Server Rahasia');
          final h2 = server.host('Server Dua');
          await tester.runAsync(() async {
            final v = await Vault.create(vFile, 'p', kdf: _fast);
            await v.put(h1);
            await v.put(h2);
          });
          final prefs = Prefs(File('${dir.path}/tampilan.json'))
            ..quickUnlock = false
            ..language = Language.id;

          await tester.pumpWidget(SambungApp(vFile, prefs));
          await tester.pump();
          await tester.enterText(find.byType(EditableText).first, 'p');
          await tester.tap(find.text('Buka'));
          await tester.pump();

          Future<void> until(bool Function() done) async {
            for (var i = 0; i < 200 && !done(); i++) {
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 50)),
              );
              await tester.pump();
            }
            expect(done(), isTrue);
          }

          await until(() => find.byType(HostsPage).evaluate().isNotEmpty);
          expect(calls, isEmpty);

          // Buka sesi pertama.
          await tester.tap(find.text('Server Rahasia'));
          await tester.pump();
          SshSession sessionAt(int index) =>
              tester
                      .widgetList<TerminalPane>(
                        find.byType(TerminalPane, skipOffstage: false),
                      )
                      .elementAt(index)
                      .session
                  as SshSession;

          final s1 = sessionAt(0);
          s1.configureReconnect(
            policy: ReconnectPolicy(
              delays: const [Duration(seconds: 5)],
              jitter: 0,
            ),
          );
          await until(() => s1.status == SessionStatus.connected);
          expect(calls.last['count'], 1);
          // Nama host dan alamat tidak boleh bocor ke pemberitahuan.
          expect(calls.last['body'], '1 sesi terhubung');
          expect(calls.last['body'], isNot(contains('Server Rahasia')));
          expect(calls.last['body'], isNot(contains('127.0.0.1')));

          // Putus jaringan: status menjadi waiting, jumlah tetap 1 sehingga
          // layanan tetap menyala.
          await tester.runAsync(server.dropConnections);
          await until(() => s1.status == SessionStatus.waiting);
          expect(calls.last['count'], 1);

          // Buka sesi kedua dari daftar host.
          await tester.tap(find.byTooltip('Daftar host'));
          await tester.pump();
          await tester.tap(find.text('Server Dua'));
          await tester.pump();
          final s2 = sessionAt(1);
          await until(() => s2.status == SessionStatus.connected);
          expect(calls.last['count'], 2);
          expect(calls.last['body'], '2 sesi terhubung');

          // Tutup sesi kedua lewat menu HP -> jumlah turun ke 1.
          await tester.tap(find.byTooltip('Menu sesi'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Tutup sesi'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Tutup').last);
          await tester.pump();
          await until(() => calls.last['count'] == 1);

          // Kunci brankas -> sesi tersisa ditutup dan jumlah turun ke 0.
          await tester.tap(find.byTooltip('Daftar host'));
          await tester.pump();
          await tester.tap(
            find.byTooltip('Kunci brankas (memutus semua sesi SSH)'),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Kunci').last);
          await tester.pump();
          await until(() => calls.last['count'] == 0);

          await tester.pumpWidget(const SizedBox());
          await tester.pump();
        } finally {
          await tester.runAsync(server.dispose);
        }
      },
    );

    testWidgets('aksi disconnectAll dari Android menutup semua sesi SSH', (
      tester,
    ) async {
      final skip = TestSshServer.missing;
      if (skip != null) return;

      final server = (await tester.runAsync(TestSshServer.start))!;
      try {
        final counts = <int>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          BackgroundSessions.channel,
          (call) async {
            if (call.method == 'update') {
              counts.add((call.arguments as Map)['count'] as int);
            }
            return null;
          },
        );
        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            BackgroundSessions.channel,
            null,
          );
        });

        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.reset();
          debugDefaultTargetPlatformOverride = null;
        });

        final vFile = File('${dir.path}/v.json');
        await tester.runAsync(() async {
          final v = await Vault.create(vFile, 'p', kdf: _fast);
          await v.put(server.host('Server Satu'));
        });
        final prefs = Prefs(File('${dir.path}/tampilan.json'))
          ..quickUnlock = false;

        await tester.pumpWidget(SambungApp(vFile, prefs));
        await tester.pump();
        await tester.enterText(find.byType(EditableText).first, 'p');
        await tester.tap(find.text('Unlock'));
        await tester.pump();

        Future<void> until(bool Function() done) async {
          for (var i = 0; i < 200 && !done(); i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 50)),
            );
            await tester.pump();
          }
          expect(done(), isTrue);
        }

        await until(() => find.byType(HostsPage).evaluate().isNotEmpty);
        await tester.tap(find.text('Server Satu'));
        await tester.pump();
        await until(() => counts.isNotEmpty && counts.last == 1);

        // Simulasikan pengguna menekan "Disconnect all" di notifikasi Android.
        final codec = const StandardMethodCodec();
        await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          BackgroundSessions.channel.name,
          codec.encodeMethodCall(const MethodCall('disconnectAll')),
          (_) {},
        );
        await tester.pump();
        expect(counts.last, 0);
        expect(find.byType(TerminalPane, skipOffstage: false), findsNothing);

        // Kunci brankas agar SyncService berhenti bersih sebelum widget dibuang.
        await tester.tap(
          find.byTooltip('Lock vault (disconnects all SSH sessions)'),
        );
        await tester.pump();
        await tester.pumpWidget(const SizedBox());
        await tester.pump();
      } finally {
        await tester.runAsync(server.dispose);
      }
    });

    testWidgets(
      'tab yang sedang menunggu tetap memunculkan peringatan tutup dan bisa dipindah ke panel lain',
      (tester) async {
        final skip = TestSshServer.missing;
        if (skip != null) return;

        final server = (await tester.runAsync(TestSshServer.start))!;
        try {
          debugDefaultTargetPlatformOverride = TargetPlatform.linux;
          tester.view.physicalSize = const Size(1280, 720);
          tester.view.devicePixelRatio = 1;
          addTearDown(() {
            tester.view.reset();
            debugDefaultTargetPlatformOverride = null;
          });

          final vFile = File('${dir.path}/v_split.json');
          await tester.runAsync(() async {
            final v = await Vault.create(vFile, 'p', kdf: _fast);
            await v.put(server.host('Server Split'));
          });
          final prefs = Prefs(File('${dir.path}/tampilan.json'))
            ..quickUnlock = false;

          await tester.pumpWidget(SambungApp(vFile, prefs));
          await tester.pump();

          Future<void> until(bool Function() done) async {
            for (var i = 0; i < 200 && !done(); i++) {
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 50)),
              );
              await tester.pump();
            }
            expect(done(), isTrue);
          }

          await tester.tap(find.text('Hosts'));
          await tester.pump();
          await tester.enterText(find.byType(EditableText).first, 'p');
          await tester.tap(find.text('Unlock'));
          await tester.pump();
          await until(() => find.byType(HostsPage).evaluate().isNotEmpty);

          await tester.tap(find.text('Server Split'));
          await tester.pump();
          final ssh = tester
              .widgetList<TerminalPane>(
                find.byType(TerminalPane, skipOffstage: false),
              )
              .map((p) => p.session)
              .whereType<SshSession>()
              .single;
          ssh.configureReconnect(
            policy: ReconnectPolicy(
              delays: const [Duration(seconds: 20)],
              jitter: 0,
            ),
          );
          await until(() => ssh.status == SessionStatus.connected);

          // Putus -> waiting. isBusy harus true sehingga tutup tab memunculkan
          // dialog konfirmasi.
          await tester.runAsync(server.dropConnections);
          await until(() => ssh.status == SessionStatus.waiting);
          expect(ssh.isBusy, isTrue);

          await tester.tap(find.byTooltip('Close Server Split'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.text('Close running session?'), findsOneWidget);
          await tester.tap(find.text('Cancel'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(ssh.status, SessionStatus.waiting);

          // Belah panel lokal lalu pindahkan sesi SSH yang sedang menunggu ke
          // tab lokal lewat pemilih panel.
          await tester.tap(find.text('Local terminal'));
          await tester.pump();
          await tester.tap(find.byTooltip('Split layout'));
          await tester.pump();
          await tester.tap(find.text('Split right'));
          await tester.pump();
          // Di pemilih panel, index 0 adalah tab atas, index 1 adalah Open tabs.
          expect(find.text(Language.en.strings.openTabs), findsOneWidget);
          await tester.tap(find.text('Server Split').at(1));
          await tester.pump();

          // Sesi yang sama tetap berstatus waiting dan tombol Connect now ada.
          expect(ssh.status, SessionStatus.waiting);
          expect(find.text('Connect now'), findsOneWidget);

          // Kunci brankas untuk menutup sesi SSH dengan bersih.
          await tester.tap(
            find.byTooltip('Lock vault (disconnects all SSH sessions)'),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          await tester.tap(find.text('Lock').last);
          await tester.pump();
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 1));
        } finally {
          await tester.runAsync(server.dispose);
        }
      },
    );
  });
}
