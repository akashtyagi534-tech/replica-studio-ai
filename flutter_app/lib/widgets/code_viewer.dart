import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/studio_models.dart';
import 'glass_widgets.dart';

class CodeTreeEditorWorkspace extends StatefulWidget {
  final List<GeneratedFileItem> files;
  final String? selectedPath;
  final ValueChanged<String> onSelectPath;
  final void Function(String path, String newContent) onUpdateFile;

  const CodeTreeEditorWorkspace({
    super.key,
    required this.files,
    required this.selectedPath,
    required this.onSelectPath,
    required this.onUpdateFile,
  });

  @override
  State<CodeTreeEditorWorkspace> createState() => _CodeTreeEditorWorkspaceState();
}

class _CodeTreeEditorWorkspaceState extends State<CodeTreeEditorWorkspace> {
  bool _editMode = false;
  late TextEditingController _editorCtrl;
  String _loadedPath = '';

  @override
  void initState() {
    super.initState();
    _editorCtrl = TextEditingController();
    _syncController();
  }

  @override
  void didUpdateWidget(covariant CodeTreeEditorWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncController();
  }

  GeneratedFileItem? get _activeFile {
    if (widget.files.isEmpty) return null;
    for (final f in widget.files) {
      if (f.path == widget.selectedPath) return f;
    }
    return widget.files.first;
  }

  void _syncController() {
    final active = _activeFile;
    if (active == null) {
      _loadedPath = '';
      _editorCtrl.text = '';
      return;
    }
    if (active.path != _loadedPath || (!_editMode && _editorCtrl.text != active.content)) {
      _loadedPath = active.path;
      _editorCtrl.text = active.content;
    }
  }

  @override
  void dispose() {
    _editorCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.files.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Run Recon or the 11-Stage Pipeline to populate the generated file tree.',
            textAlign: TextAlign.center,
            style: TextStyle(color: StudioColors.textMuted),
          ),
        ),
      );
    }

    final active = _activeFile!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 42,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: widget.files.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, idx) {
              final f = widget.files[idx];
              final selected = f.path == active.path;
              return ChoiceChip(
                selected: selected,
                selectedColor: StudioColors.emerald.withOpacity(0.22),
                backgroundColor: StudioColors.glassSurface,
                side: BorderSide(
                  color: selected ? StudioColors.emerald : Colors.white.withOpacity(0.12),
                ),
                label: Text(
                  f.path,
                  style: TextStyle(
                    fontSize: 12,
                    fontFamily: 'monospace',
                    color: selected ? const Color(0xFF6EE7B7) : StudioColors.textMuted,
                  ),
                ),
                onSelected: (_) {
                  setState(() => _editMode = false);
                  widget.onSelectPath(f.path);
                },
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: GlassCard(
            padding: const EdgeInsets.all(10),
            child: Column(
              children: [
                Row(
                  children: [
                    const Icon(Icons.insert_drive_file_outlined, size: 16, color: StudioColors.cyan),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        active.path,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                          color: StudioColors.textPrimary,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () {
                        if (_editMode) {
                          widget.onUpdateFile(active.path, _editorCtrl.text);
                        }
                        setState(() => _editMode = !_editMode);
                      },
                      icon: Icon(_editMode ? Icons.check_rounded : Icons.edit_outlined, size: 15),
                      label: Text(_editMode ? 'Save' : 'Edit', style: const TextStyle(fontSize: 12)),
                    ),
                    IconButton(
                      tooltip: 'Copy file content',
                      icon: const Icon(Icons.copy_rounded, size: 17, color: StudioColors.emerald),
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: active.content));
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Copied ${active.path}')),
                          );
                        }
                      },
                    ),
                  ],
                ),
                const Divider(color: Colors.white12, height: 8),
                Expanded(
                  child: Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: const Color(0xFF070B16),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    padding: const EdgeInsets.all(10),
                    child: _editMode
                        ? TextField(
                            controller: _editorCtrl,
                            maxLines: null,
                            expands: true,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                              color: StudioColors.textPrimary,
                              height: 1.4,
                            ),
                            decoration: const InputDecoration(border: InputBorder.none),
                          )
                        : SingleChildScrollView(
                            child: SelectableText.rich(
                              _highlightCode(active.content),
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 12,
                                height: 1.45,
                              ),
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  TextSpan _highlightCode(String code) {
    final lines = code.split('\n');
    final spans = <TextSpan>[];
    final kwRegex = RegExp(
      r'\b(import|export|from|def|class|async|await|return|const|final|let|var|void|CREATE|TABLE|SELECT|FROM|WHERE|if|else|for|in)\b',
    );
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      spans.add(
        TextSpan(
          text: '${(i + 1).toString().padLeft(3)}  ',
          style: const TextStyle(color: Color(0xFF475569)),
        ),
      );
      if (line.trimLeft().startsWith('#') ||
          line.trimLeft().startsWith('//') ||
          line.trimLeft().startsWith('--')) {
        spans.add(TextSpan(text: '$line\n', style: const TextStyle(color: Color(0xFF64748B))));
        continue;
      }
      var last = 0;
      for (final match in kwRegex.allMatches(line)) {
        if (match.start > last) {
          spans.add(
            TextSpan(
              text: line.substring(last, match.start),
              style: const TextStyle(color: Color(0xFFE2E8F0)),
            ),
          );
        }
        spans.add(
          TextSpan(
            text: match.group(0),
            style: const TextStyle(color: StudioColors.cyan, fontWeight: FontWeight.w600),
          ),
        );
        last = match.end;
      }
      if (last < line.length) {
        spans.add(
          TextSpan(
            text: line.substring(last),
            style: const TextStyle(color: Color(0xFFE2E8F0)),
          ),
        );
      }
      spans.add(const TextSpan(text: '\n'));
    }
    return TextSpan(children: spans);
  }
}
