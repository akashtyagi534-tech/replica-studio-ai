import 'dart:convert';
import 'package:flutter/material.dart';
import '../models/studio_models.dart';
import '../services/app_picker_service.dart';
import 'glass_widgets.dart';

class InstalledAppPickerSheet extends StatefulWidget {
  final AppPickerService pickerService;

  const InstalledAppPickerSheet({
    super.key,
    required this.pickerService,
  });

  @override
  State<InstalledAppPickerSheet> createState() => _InstalledAppPickerSheetState();
}

class _InstalledAppPickerSheetState extends State<InstalledAppPickerSheet> {
  final _searchCtrl = TextEditingController();
  List<InstalledAppInfo> _apps = [];
  bool _loading = true;
  bool _extracting = false;
  String? _extractingPkg;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadApps();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadApps() async {
    try {
      final list = await widget.pickerService.getInstalledApps();
      if (!mounted) return;
      setState(() {
        _apps = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _pickAndExtract(InstalledAppInfo app) async {
    setState(() {
      _extracting = true;
      _extractingPkg = app.packageName;
    });
    try {
      final meta = await widget.pickerService.extractApkMetadata(app.packageName);
      if (!mounted) return;
      Navigator.of(context).pop(meta);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _extracting = false;
        _extractingPkg = null;
        _error = 'Failed extracting ${app.appName}: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchCtrl.text.trim().toLowerCase();
    final filtered = query.isEmpty
        ? _apps
        : _apps
            .where((a) =>
                a.appName.toLowerCase().contains(query) ||
                a.packageName.toLowerCase().contains(query))
            .toList();

    return Container(
      height: MediaQuery.of(context).size.height * 0.78,
      decoration: const BoxDecoration(
        color: StudioColors.navyBg,
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 44,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
            child: Row(
              children: [
                const Icon(Icons.apps_rounded, color: StudioColors.emerald),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    '📦 Pick Installed App to Clone',
                    style: TextStyle(
                      color: StudioColors.textPrimary,
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, color: StudioColors.textMuted),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (_) => setState(() {}),
              style: const TextStyle(color: StudioColors.textPrimary, fontSize: 13),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Search installed apps or package ID...',
                hintStyle: const TextStyle(color: StudioColors.textMuted, fontSize: 12.5),
                prefixIcon: const Icon(Icons.search_rounded, color: StudioColors.cyan, size: 19),
                filled: true,
                fillColor: StudioColors.glassSurface,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: Colors.white.withOpacity(0.10)),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (_extracting)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: LinearProgressIndicator(
                color: StudioColors.emerald,
                backgroundColor: StudioColors.glassSurface,
              ),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: GlassCard(
                borderColor: StudioColors.danger.withOpacity(0.5),
                child: Text(
                  _error!,
                  style: const TextStyle(color: StudioColors.danger, fontSize: 12.5),
                ),
              ),
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator(color: StudioColors.cyan))
                : filtered.isEmpty
                    ? const Center(
                        child: Text(
                          'No matching user-installed apps found.',
                          style: TextStyle(color: StudioColors.textMuted),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final app = filtered[idx];
                          final busy = _extracting && _extractingPkg == app.packageName;
                          return InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: _extracting ? null : () => _pickAndExtract(app),
                            child: GlassCard(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              child: Row(
                                children: [
                                  _buildIcon(app.iconBase64),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          app.appName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: StudioColors.textPrimary,
                                            fontWeight: FontWeight.w700,
                                            fontSize: 13.5,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          app.packageName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: StudioColors.cyan,
                                            fontFamily: 'monospace',
                                            fontSize: 11,
                                          ),
                                        ),
                                        Text(
                                          'v${app.versionName} • ${app.sizeMb} MB',
                                          style: const TextStyle(
                                            color: StudioColors.textMuted,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (busy)
                                    const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  else
                                    const Icon(
                                      Icons.auto_awesome_rounded,
                                      color: StudioColors.emerald,
                                      size: 20,
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildIcon(String b64) {
    if (b64.isNotEmpty) {
      try {
        final bytes = base64Decode(b64);
        return ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.memory(bytes, width: 40, height: 40, fit: BoxFit.cover),
        );
      } catch (_) {}
    }
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: StudioColors.glassSurfaceAlt,
        borderRadius: BorderRadius.circular(10),
      ),
      child: const Icon(Icons.android_rounded, color: StudioColors.emerald),
    );
  }
}
