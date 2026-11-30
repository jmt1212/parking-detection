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

  testWidgets('Pengunjung dapat masuk sebagai admin dan kembali dari Kelola tanpa keluar', (tester) async {
    var buildings = '[]';
    var loginAllowed = false;
    var logouts = 0;
    await http.runWithClient(() async {
      await tester.pumpWidget(const ParkingApp());
      await tester.pumpAndSettle();
      expect(find.text('Ketersediaan parkir kampus'), findsOneWidget);
      expect(find.text('Kelola'), findsNothing);
      expect(find.text('Keluar'), findsNothing);
      await tester.tap(find.text('Masuk sebagai admin'));
      await tester.pumpAndSettle();
      expect(find.text('Daftar'), findsNothing);
      await tester.tap(find.text('Masuk'));
      await tester.pumpAndSettle();
      expect(find.text('Masukkan nama pengguna.'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'contoh');
      await tester.enterText(find.byType(TextField).last, 'contoh-sandi');
      await tester.tap(find.text('Masuk'));
      await tester.pumpAndSettle();
      expect(find.text('Hanya admin yang dapat masuk.'), findsOneWidget);
      expect(api.authHeaders, isEmpty);
      loginAllowed = true;
      await tester.tap(find.text('Masuk'));
      await tester.pumpAndSettle();
      expect(find.text('Ketersediaan parkir kampus'), findsOneWidget);
      await tester.tap(find.text('Kelola'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tambah gedung'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Gedung P');
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Kembali ke tampilan pengunjung'));
      await tester.pumpAndSettle();
      expect(find.text('Gedung P'), findsOneWidget);
      expect(find.text('Kelola'), findsOneWidget);
      await tester.tap(find.text('Keluar'));
      await tester.pumpAndSettle();
      expect(logouts, 1);
      expect(api.authHeaders, isEmpty);
      expect(find.text('Gedung P'), findsOneWidget);
      expect(find.text('Masuk sebagai admin'), findsOneWidget);
      expect(find.text('Kelola'), findsNothing);
    }, () => MockClient((request) async {
      switch (request.url.path) {
        case '/api/auth/login':
          return loginAllowed
              ? http.Response('{"role":"admin","token":"sesi-contoh"}', 200)
              : http.Response('{"detail":"Hanya admin yang dapat masuk."}', 403);
        case '/api/buildings':
          if (request.method == 'POST') {
            expect(request.headers['Authorization'], 'Bearer sesi-contoh');
            const added = '{"id":"p","name":"Gedung P"}';
            buildings = '[$added]';
            return http.Response(added, 201);
          }
          return http.Response(buildings, 200);
        case '/api/auth/logout':
          expect(request.headers['Authorization'], 'Bearer sesi-contoh');
          logouts++;
          return http.Response('', 204);
        default:
          throw StateError('Permintaan tidak terduga: ${request.url.path}');
      }
    }));
  });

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
        await tester.pumpWidget(const ParkingApp());
        await tester.pumpAndSettle();
        void checkAlignment(String label) {
          final button = find.widgetWithText(OutlinedButton, label);
          expect((tester.getCenter(button) - tester.getCenter(find.text(label))).distance, lessThan(1));
        }
        checkAlignment('Masuk sebagai admin');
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
        checkAlignment('Keluar');
        checkAlignment('Kelola');
        expect(tester.getCenter(find.text('Keluar')).dy, closeTo(tester.getCenter(find.text('Kelola')).dy, 1));
        await tester.tap(find.text('Kelola'));
        await tester.pumpAndSettle();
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
