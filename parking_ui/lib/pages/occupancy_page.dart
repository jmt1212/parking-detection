import 'package:flutter/material.dart';

import '../api.dart';
import '../common.dart';
import '../theme.dart';
import '../widgets/petra.dart';
import '../widgets/slot_canvas.dart';
import 'auth_page.dart';

class OccupancyPage extends StatefulWidget {
  const OccupancyPage({super.key, required this.building});
  final Building building;

  @override
  State<OccupancyPage> createState() => _OccupancyPageState();
}

class _OccupancyPageState extends State<OccupancyPage> {
  late var _building = widget.building;
  Photo? _photo;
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
        _photo = data.photo;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final photo = _photo;
    final result = photo?.lastResult;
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
              title: result == null ? 'Ketersediaan belum diketahui' : '${result.summary.empty} lot tersedia',
              subtitle: result == null
                  ? 'Belum ada hasil deteksi lot parkir untuk ${_building.name}.'
                  : _updatedLabel(result.detectedAt),
            ),
            const SizedBox(height: 16),
            if (photo != null && result != null) ...[
              if (result.warning != null || result.layoutWarning != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text([?result.warning, ?result.layoutWarning].join('\n')),
                ),
              TwoColumn(
                main: Panel(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Peta lot parkir', style: TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 12),
                      AspectRatio(
                        aspectRatio: photo.width / photo.height,
                        child: SlotCanvas.result(
                          imageUrl: api.photoImageUrl(photo.id),
                          imageSize: photo.size,
                          slots: [for (final slot in result.slots) Slot(label: slot.label, points: slot.points)],
                          statuses: result.statuses,
                        ),
                      ),
                    ],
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
                              Text(statusLabels[slot.status] ?? 'Belum diketahui', style: const TextStyle(color: Pk.muted)),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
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

  String _updatedLabel(DateTime? time) {
    if (time == null) return 'Berdasarkan hasil deteksi terakhir pengelola.';
    String two(int value) => value.toString().padLeft(2, '0');
    return 'Deteksi terakhir · ${two(time.day)}/${two(time.month)}/${time.year}, ${two(time.hour)}.${two(time.minute)}';
  }
}
