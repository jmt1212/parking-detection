import 'dart:ui';

import 'package:flutter/material.dart' show OutlinedButton, TextField;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:parking_ui/api.dart';
import 'package:parking_ui/common.dart';
import 'package:parking_ui/main.dart';
import 'package:parking_ui/pages/model_page.dart';

void main() {
  test('Photo.fromJson membaca slot dan hasil deteksi', () {
    final photo = Photo.fromJson({
      'id': 'abc',
      'original_name': 'cropgedq.jpg',
      'width': 960,
      'height': 318,
      'slots': [
        {
          'id': 1,
          'label': 'Slot A1',
          'bbox': [97, 120, 189, 166],
        },
      ],
      'last_result': {
        'model': 'best_3.pt',
        'summary': {'total': 1, 'empty': 0, 'occupied': 1, 'anomaly': 0},
        'slots': [
          {
            'id': 1,
            'label': 'Slot A1',
            'bbox': [97, 120, 189, 166],
            'status': 'occupied',
            'cars': 1,
          },
        ],
        'cars': [
          {
            'bbox': [90.5, 100, 200, 170],
            'conf': 0.8,
          },
        ],
        'elapsed_ms': 50,
        'warning': null,
        'layout_source': 'photo',
        'layout_warning': null,
      },
    });
    expect(photo.slots.single.boundingRect, const Rect.fromLTRB(97, 120, 189, 166));
    expect(photo.lastResult!.statuses, ['occupied']);
    expect(photo.lastResult!.slots.single.label, 'Slot A1');
    expect(photo.lastResult!.cars.single.left, 90.5);
    expect(photo.slots.single.toJson()['bbox'], [97, 120, 189, 166]);
  });

  test('Building.code mengambil kode setelah kata "Gedung"', () {
    Building b(String name) =>
        Building.fromJson({'id': 'x', 'name': name, 'photo_count': 0, 'lot_count': 0, 'layout_photo_id': null});
    expect(b('Gedung T').code, 'T');
    expect(b('gedung  ab').code, 'AB');
    expect(b('Perpustakaan').code, 'P');
    expect(b('Gedung Baru').code, 'BAR');
    expect(b('Gedung Q').location, '');
  });

  test('Layout menskalakan lot ke ukuran foto lain dan mendeteksi rasio berbeda', () {
    final layout = Layout.fromJson({
      'width': 960,
      'height': 318,
      'slots': [
        {'id': 1, 'label': 'Q-01', 'bbox': [97, 120, 189, 166]},
      ],
    });
    expect(layout.scaledTo(const Size(1920, 636)).single.boundingRect, const Rect.fromLTRB(194, 240, 378, 332));
    expect(layout.aspectDiffers(const Size(1920, 636)), isFalse);
    expect(layout.aspectDiffers(const Size(531, 376)), isTrue);
    expect(Layout.fromJson({'width': null, 'height': null, 'slots': []}).scaledTo(const Size(10, 10)), isEmpty);
  });

  test('nextSlotLabel melanjutkan nomor terbesar dengan kode gedung', () {
    Slot s(String label) => Slot(label: label, points: const []);
    expect(nextSlotLabel([], 'T'), 'T-01');
    expect(nextSlotLabel([s('T-01'), s('T-07'), s('Slot A3')], 'T'), 'T-08');
  });

  testWidgets('Masuk dan pendaftaran mengikuti bahasa aplikasi', (tester) async {
    await tester.pumpWidget(const ParkingApp());
    expect(find.text('Masuk ke PetraPark'), findsOneWidget);
    expect(find.text('Kelola'), findsNothing);
    await tester.tap(find.text('Belum punya akun? Daftar'));
    await tester.pumpAndSettle();
    expect(find.text('Buat akun'), findsOneWidget);
    expect(find.text('Ulangi kata sandi'), findsOneWidget);
    await tester.tap(find.text('Daftar'));
    await tester.pumpAndSettle();
    expect(find.text('Masukkan nama pengguna.'), findsOneWidget);
  });

  testWidgets('Peran menentukan halaman awal dan akses kelola', (tester) async {
    addTearDown(() => api.role.value = null);
    await tester.pumpWidget(const ParkingApp());
    api.role.value = 'user';
    await tester.pump();
    expect(find.text('Ketersediaan parkir kampus'), findsOneWidget);
    expect(find.text('Kelola'), findsNothing);
    expect(find.text('Unggah foto'), findsNothing);
    api.role.value = 'admin';
    await tester.pump();
    expect(find.text('Kelola gedung'), findsOneWidget);
    expect(find.text('Tambah gedung'), findsOneWidget);
  });

  for (final role in ['user', 'admin']) {
    testWidgets('Tombol Keluar mengakhiri sesi $role', (tester) async {
      var logouts = 0;
      await http.runWithClient(() async {
        await api.authenticate('contoh', 'contoh-sandi', signup: false);
        await tester.pumpWidget(const ParkingApp());
        await tester.pumpAndSettle();
        await tester.tap(find.text('Keluar'));
        await tester.pumpAndSettle();
        expect(logouts, 1);
        expect(api.authHeaders, isEmpty);
        expect(find.text('Masuk ke PetraPark'), findsOneWidget);
        expect(find.text('Keluar'), findsNothing);
      }, () => MockClient((request) async {
        switch (request.url.path) {
          case '/api/auth/login':
            return http.Response('{"role":"$role","token":"sesi-contoh"}', 200);
          case '/api/buildings':
            return http.Response('[]', 200);
          case '/api/auth/logout':
            expect(request.method, 'POST');
            expect(request.headers['Authorization'], 'Bearer sesi-contoh');
            logouts++;
            return http.Response('', 204);
          default:
            throw StateError('Permintaan tidak terduga: ${request.url.path}');
        }
      }));
    });
  }

  for (final width in [360.0, 1000.0]) {
    testWidgets('Navigasi gedung dan posisi tombol pada lebar $width', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 800);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(() => api.role.value = null);
      const building = '{"id":"q","name":"Gedung Q"}';
      final responses = {
        '/api/buildings': '[$building]',
        '/api/buildings/q/occupancy': '{"building":$building,"photo":null}',
        '/api/settings': '{"model_dir":"/model","model":"","conf":0.25,"overlap":0.3}',
        '/api/browse': '{"path":"/model","dirs":[],"models":[]}',
      };
      await http.runWithClient(() async {
        api.role.value = 'user';
        await tester.pumpWidget(const ParkingApp());
        await tester.pumpAndSettle();
        void checkLogoutAlignment() {
          final button = find.widgetWithText(OutlinedButton, 'Keluar');
          expect((tester.getCenter(button) - tester.getCenter(find.text('Keluar'))).distance, lessThan(1));
        }
        checkLogoutAlignment();
        await tester.tap(find.text('Gedung Q'));
        await tester.pumpAndSettle();
        final back = find.byTooltip('Kembali ke daftar gedung');
        expect(tester.getCenter(back).dx, lessThan(tester.getCenter(find.text('PetraPark')).dx));
        expect(find.text('Ganti gedung'), findsNothing);
        await tester.tap(back);
        await tester.pumpAndSettle();
        expect(find.text('Ketersediaan parkir kampus'), findsOneWidget);

        api.role.value = 'admin';
        await tester.pumpAndSettle();
        checkLogoutAlignment();
        await tester.tap(width < 600 ? find.byTooltip('Model deteksi') : find.text('Model deteksi'));
        await tester.pumpAndSettle();
        expect(find.byType(ModelPage), findsOneWidget);
        final field = tester.getRect(find.byType(TextField).first);
        final open = tester.getCenter(find.text('Buka'));
        final active = tester.getCenter(find.text('Folder aktif'));
        expect(open.dy, closeTo(active.dy, 1));
        expect(active.dx, greaterThan(open.dx));
        if (width < 600) {
          expect(open.dy, greaterThan(field.bottom));
        } else {
          expect(open.dy, closeTo(field.center.dy, 1));
        }
      }, () => MockClient((request) async => http.Response(responses[request.url.path]!, 200)));
    });
  }
}
