import 'package:flutter/material.dart';

import '../api.dart';
import '../common.dart';

/// Pilih folder model (.pt), model aktif, ambang deteksi, dan alamat server.
class ModelPage extends StatefulWidget {
  const ModelPage({super.key});

  @override
  State<ModelPage> createState() => _ModelPageState();
}

class _ModelPageState extends State<ModelPage> {
  Settings? _settings;
  BrowseResult? _browse;
  String? _error;
  bool _busy = false;
  double _conf = 0.35;
  double _overlap = 0.30;
  final _pathController = TextEditingController();
  final _serverController = TextEditingController(text: api.baseUrl);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _pathController.dispose();
    _serverController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final settings = await api.settings();
      final browse = await api.browse(settings.modelDir);
      if (!mounted) return;
      setState(() {
        _settings = settings;
        _conf = settings.conf;
        _overlap = settings.overlap;
        _showFolder(browse);
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  void _showFolder(BrowseResult browse) {
    _browse = browse;
    _pathController.text = browse.path;
  }

  /// Gabungkan path dengan nama subfolder memakai pemisah milik server.
  String _childPath(String parent, String name) {
    final sep = parent.contains('\\') ? '\\' : '/';
    return parent.endsWith(sep) ? '$parent$name' : '$parent$sep$name';
  }

  Future<void> _open(String path) async {
    try {
      final browse = await api.browse(path);
      if (mounted) setState(() => _showFolder(browse));
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    }
  }

  Future<void> _apply(Future<Settings> Function() update, String success) async {
    setState(() => _busy = true);
    try {
      final settings = await update();
      if (!mounted) return;
      setState(() => _settings = settings);
      showMessage(context, success);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _useModel(String folder, String model) =>
      _apply(() => api.updateSettings(modelDir: folder, model: model), 'Model aktif: $model');

  void _useFolder(String folder) =>
      _apply(() => api.updateSettings(modelDir: folder), 'Folder model: $folder');

  void _saveThresholds() => _apply(() => api.updateSettings(conf: _conf, overlap: _overlap), 'Ambang deteksi disimpan');

  Future<void> _saveServer() async {
    final url = _serverController.text.trim().replaceAll(RegExp(r'/+$'), '');
    if (url.isEmpty) return;
    try {
      await ApiClient(url).health();
      if (!mounted) return;
      if (url == api.baseUrl) {
        showMessage(context, 'Terhubung ke $url');
        return;
      }
      await api.logout();
      api.baseUrl = url;
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final settings = _settings;
    final browse = _browse;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pengaturan Model'),
        actions: const [LogoutButton()],
        bottom: _busy ? const PreferredSize(preferredSize: Size.fromHeight(4), child: LinearProgressIndicator()) : null,
      ),
      body: _error != null
          ? ErrorView(message: _error!, onRetry: _load)
          : settings == null || browse == null
          ? const Center(child: CircularProgressIndicator())
          : Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Card(
                      child: ListTile(
                        leading: browse.exists
                            ? const Icon(Icons.check_circle, color: Color(0xFF2E9E5B))
                            : Icon(Icons.folder_off_outlined, color: theme.colorScheme.error),
                        title: Text(settings.model.isEmpty ? '(belum ada model)' : 'Model aktif: ${settings.model}'),
                        subtitle: Text(browse.exists ? settings.modelDir : '${settings.modelDir} (tidak ditemukan)'),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text('Folder model', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 4),
                    Text(
                      'Folder di komputer server yang berisi file model YOLO (.pt).',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    _folderControls(browse, settings),
                    const SizedBox(height: 8),
                    if (!browse.exists)
                      _missingFolderCard(browse)
                    else ...[
                      Card(
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: [
                            if (browse.parent != null)
                              ListTile(
                                dense: true,
                                leading: const Icon(Icons.arrow_upward),
                                title: const Text('Folder induk'),
                                onTap: () => _open(browse.parent!),
                              ),
                            for (final dir in browse.dirs)
                              ListTile(
                                dense: true,
                                leading: const Icon(Icons.folder_outlined),
                                title: Text(dir),
                                onTap: () => _open(_childPath(browse.path, dir)),
                              ),
                            if (browse.dirs.isEmpty && browse.parent == null)
                              const ListTile(dense: true, title: Text('Tidak ada subfolder')),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text('Model di folder ini (${browse.models.length})', style: theme.textTheme.titleSmall),
                      const SizedBox(height: 4),
                      if (browse.models.isEmpty)
                        Text('Tidak ada file .pt di folder ini.', style: theme.textTheme.bodySmall)
                      else
                        for (final m in browse.models)
                          Card(
                            child: ListTile(
                              leading: const Icon(Icons.memory),
                              title: Text(m.name),
                              subtitle: Text('${m.sizeMb} MB'),
                              selected: settings.modelDir == browse.path && settings.model == m.name,
                              trailing: settings.modelDir == browse.path && settings.model == m.name
                                  ? const Chip(label: Text('Aktif'))
                                  : FilledButton.tonal(
                                      onPressed: _busy ? null : () => _useModel(browse.path, m.name),
                                      child: const Text('Gunakan'),
                                    ),
                            ),
                          ),
                    ],
                    const Divider(height: 40),
                    Text('Ambang deteksi', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 8),
                    _slider(
                      'Confidence minimum',
                      'Kotak mobil dengan keyakinan di bawah nilai ini diabaikan.',
                      _conf,
                      (v) => setState(() => _conf = v),
                    ),
                    _slider(
                      'Batas overlap slot',
                      'Mobil dihitung masuk slot jika menutupi lebih dari nilai ini dari luas slot.',
                      _overlap,
                      (v) => setState(() => _overlap = v),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton(
                        onPressed: _busy || (_conf == settings.conf && _overlap == settings.overlap)
                            ? null
                            : _saveThresholds,
                        child: const Text('Simpan ambang'),
                      ),
                    ),
                    const Divider(height: 40),
                    Text('Alamat server', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _serverController,
                            decoration: const InputDecoration(
                              labelText: 'URL backend',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            onSubmitted: (_) => _saveServer(),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(onPressed: _saveServer, child: const Text('Hubungkan')),
                      ],
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _folderControls(BrowseResult browse, Settings settings) {
    final pathField = TextField(
      controller: _pathController,
      decoration: const InputDecoration(labelText: 'Lokasi folder', isDense: true),
      onSubmitted: _open,
    );
    final active = settings.modelDir == browse.path;
    final actions = Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        OutlinedButton(onPressed: () => _open(_pathController.text), child: const Text('Buka')),
        if (browse.exists)
          OutlinedButton.icon(
            onPressed: active || _busy ? null : () => _useFolder(browse.path),
            icon: const Icon(Icons.check, size: 16),
            label: Text(active ? 'Folder aktif' : 'Pakai folder ini'),
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 540 * MediaQuery.textScalerOf(context).scale(1)) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [pathField, const SizedBox(height: 8), actions],
          );
        }
        return Row(
          children: [Expanded(child: pathField), const SizedBox(width: 8), actions],
        );
      },
    );
  }

  /// Tampilan saat folder model tidak ada: jangan buntu, beri jalan untuk pindah folder.
  Widget _missingFolderCard(BrowseResult browse) {
    final theme = Theme.of(context);
    final onCard = theme.colorScheme.onErrorContainer;
    return Card(
      color: theme.colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.folder_off_outlined, color: onCard),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Folder model tidak ditemukan',
                    style: theme.textTheme.titleSmall?.copyWith(color: onCard, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              browse.message ?? 'Folder tidak ditemukan: ${browse.path}',
              style: theme.textTheme.bodySmall?.copyWith(color: onCard),
            ),
            const SizedBox(height: 4),
            Text(
              'Ubah lokasi di atas, atau buka folder terdekat lalu pilih folder model yang benar.',
              style: theme.textTheme.bodySmall?.copyWith(color: onCard),
            ),
            if (browse.nearest != null || browse.parent != null) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (browse.nearest != null)
                    Tooltip(
                      message: browse.nearest!,
                      child: FilledButton.tonalIcon(
                        onPressed: () => _open(browse.nearest!),
                        icon: const Icon(Icons.folder_open),
                        label: const Text('Buka folder terdekat'),
                      ),
                    ),
                  if (browse.parent != null && browse.parent != browse.nearest)
                    Tooltip(
                      message: browse.parent!,
                      child: OutlinedButton.icon(
                        onPressed: () => _open(browse.parent!),
                        icon: const Icon(Icons.arrow_upward),
                        label: const Text('Folder induk'),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _slider(String title, String help, double value, ValueChanged<double> onChanged) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(title)),
            Text('${(value * 100).round()}%', style: const TextStyle(fontWeight: FontWeight.w600)),
          ],
        ),
        Slider(value: value, min: 0.05, max: 0.95, divisions: 18, onChanged: onChanged),
        Text(help, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 12),
      ],
    );
  }
}
