import 'package:flutter/material.dart';

import '../api.dart';
import '../common.dart';
import '../theme.dart';
import '../widgets/petra.dart';
import '../widgets/slot_canvas.dart';
import 'auth_page.dart';

/// Langkah 2: ketersediaan lot satu gedung. Tiap foto yang sudah dideteksi dianggap
/// satu sudut kamera CCTV; jumlah lot tersedia adalah total dari semua kamera.
class OccupancyPage extends StatefulWidget {
  const OccupancyPage({super.key, required this.building});
  final Building building;

  @override
  State<OccupancyPage> createState() => _OccupancyPageState();
}

class _OccupancyPageState extends State<OccupancyPage> {
  late var _building = widget.building;
  List<Photo> _photos = [];
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await api.occupancy(_building.id);
      if (!mounted) return;
      setState(() {
        _building = data.building;
        _photos = data.photos.where((p) => p.lastResult != null).toList();
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = _building.occupancy;
    final hasResult = _photos.isNotEmpty && total != null;
    return PetraShell(
      step: 2,
      actions: [if (api.role.value == 'admin') const LogoutButton() else const AdminLoginButton()],
      onBack: () => Navigator.pop(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SelectedBuildingBar(building: _building),
          const SizedBox(height: 24),
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else if (_error != null)
            ErrorView(message: _error!, onRetry: _load)
          else ...[
            PageHeading(
              title: hasResult ? '${total.empty} lot tersedia' : 'Ketersediaan belum diketahui',
              subtitle: hasResult
                  ? _headingSubtitle()
                  : 'Belum ada hasil deteksi lot parkir untuk ${_building.name}.',
            ),
            if (hasResult) ...[
              const SizedBox(height: 12),
              SummaryChips(summary: total),
            ],
            const SizedBox(height: 20),
            if (_photos.isNotEmpty) ...[
              const Text(
                'Pilih kamera untuk melihat peta dan status setiap lot.',
                style: TextStyle(fontSize: 13, color: Pk.muted),
              ),
              const SizedBox(height: 12),
              _CameraGrid(photos: _photos),
              const SizedBox(height: 24),
            ],
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('Perbarui ketersediaan'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _headingSubtitle() {
    final cameras = _photos.length == 1 ? '1 kamera' : 'Gabungan ${_photos.length} kamera';
    DateTime? latest;
    for (final p in _photos) {
      final t = p.lastResult!.detectedAt;
      if (t != null && (latest == null || t.isAfter(latest))) latest = t;
    }
    return latest == null ? '$cameras · berdasarkan hasil deteksi terakhir pengelola.' : '$cameras · ${_timeLabel(latest)}';
  }
}

String _timeLabel(DateTime? time) {
  if (time == null) return 'Waktu deteksi tidak diketahui';
  String two(int value) => value.toString().padLeft(2, '0');
  return 'Deteksi terakhir ${two(time.day)}/${two(time.month)}/${time.year}, ${two(time.hour)}.${two(time.minute)}';
}

/// Kumpulan kartu foto kamera. Klik kartu untuk membuka detailnya.
class _CameraGrid extends StatelessWidget {
  const _CameraGrid({required this.photos});
  final List<Photo> photos;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        const gap = 16.0;
        final columns = c.maxWidth >= 900 ? 3 : c.maxWidth >= 560 ? 2 : 1;
        final width = (c.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (var i = 0; i < photos.length; i++)
              SizedBox(
                width: width,
                child: _CameraCard(
                  index: i + 1,
                  photo: photos[i],
                  onTap: () => _openCamera(context, i + 1, photos[i]),
                ),
              ),
          ],
        );
      },
    );
  }

  void _openCamera(BuildContext context, int index, Photo photo) {
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierDismissible: true,
        barrierColor: Colors.black54,
        barrierLabel: 'Tutup',
        transitionDuration: const Duration(milliseconds: 280),
        reverseTransitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (_, _, _) => _CameraDetail(index: index, photo: photo),
        transitionsBuilder: (_, animation, _, child) => FadeTransition(opacity: animation, child: child),
      ),
    );
  }
}

String _heroTag(Photo photo) => 'camera-${photo.id}';

/// Kartu satu kamera: hanya foto, label kamera, dan jumlah lot tersedia.
class _CameraCard extends StatelessWidget {
  const _CameraCard({required this.index, required this.photo, required this.onTap});
  final int index;
  final Photo photo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final summary = photo.lastResult!.summary;
    return Material(
      color: Pk.page,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(border: Border.all(color: Pk.line)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AspectRatio(
                aspectRatio: 16 / 10,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Hero(
                      tag: _heroTag(photo),
                      child: Image.network(
                        api.photoImageUrl(photo.id),
                        headers: api.authHeaders,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const Center(child: Icon(Icons.broken_image_outlined)),
                      ),
                    ),
                    Positioned(left: 8, top: 8, child: TagLabel('KAMERA $index')),
                    const Positioned(
                      right: 8,
                      bottom: 8,
                      child: DecoratedBox(
                        decoration: BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                        child: Padding(
                          padding: EdgeInsets.all(6),
                          child: Icon(Icons.zoom_in, size: 18, color: Colors.white),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Text(
                  '${summary.empty} dari ${summary.total} lot tersedia',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tampilan kamera yang diperbesar: peta lot berwarna dan status setiap lot.
class _CameraDetail extends StatelessWidget {
  const _CameraDetail({required this.index, required this.photo});
  final int index;
  final Photo photo;

  @override
  Widget build(BuildContext context) {
    final result = photo.lastResult!;
    final warnings = [?result.warning, ?result.layoutWarning];
    final narrow = MediaQuery.sizeOf(context).width < 600;
    return SafeArea(
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(narrow ? 12 : 32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: Material(
              color: Pk.page,
              child: SingleChildScrollView(
                padding: EdgeInsets.all(narrow ? 14 : 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        TagLabel('KAMERA $index'),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '${result.summary.empty} dari ${result.summary.total} lot tersedia · '
                            '${_timeLabel(result.detectedAt)}',
                            style: const TextStyle(fontSize: 12, color: Pk.muted),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Tutup',
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (warnings.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(warnings.join('\n'), style: const TextStyle(fontSize: 12)),
                      ),
                    TwoColumn(
                      main: AspectRatio(
                        aspectRatio: photo.width / photo.height,
                        child: Hero(
                          tag: _heroTag(photo),
                          child: SlotCanvas.result(
                            imageUrl: api.photoImageUrl(photo.id),
                            imageSize: photo.size,
                            slots: [for (final slot in result.slots) Slot(label: slot.label, points: slot.points)],
                            statuses: result.statuses,
                          ),
                        ),
                      ),
                      side: Panel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text('Status lot', style: TextStyle(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 10),
                            SummaryChips(summary: result.summary),
                            const Divider(height: 24),
                            for (final slot in result.slots)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                child: Row(
                                  children: [
                                    Expanded(child: Text(slot.label)),
                                    Container(width: 8, height: 8, color: statusColors[slot.status]),
                                    const SizedBox(width: 8),
                                    Text(
                                      statusLabels[slot.status] ?? 'Belum diketahui',
                                      style: const TextStyle(color: Pk.muted),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
