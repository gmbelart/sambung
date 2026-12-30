import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'strings.dart';

/// Satu pilihan di palet perintah.
class Command {
  const Command(this.title, this.icon, this.run, {this.subtitle = ''});
  final String title, subtitle;
  final IconData icon;
  final VoidCallback run;
}

/// Pencarian cepat untuk sesi, host, dan perintah, cukup dengan keyboard.
class CommandPalette extends StatefulWidget {
  const CommandPalette({
    super.key,
    required this.commands,
    required this.typed,
  });

  final List<Command> commands;

  /// Pilihan yang dibuat dari teks yang diketik, misalnya sambung cepat.
  final Command? Function(String text) typed;

  @override
  State<CommandPalette> createState() => _CommandPaletteState();
}

class _CommandPaletteState extends State<CommandPalette> {
  static const _row = 56.0;
  final _query = TextEditingController();
  final _scroll = ScrollController();
  int _index = 0;

  @override
  void dispose() {
    _query.dispose();
    _scroll.dispose();
    super.dispose();
  }

  List<Command> get _found {
    final words = _query.text.toLowerCase().trim().split(RegExp(r'\s+'));
    return [
      ?widget.typed(_query.text),
      for (final c in widget.commands)
        if (words.every('${c.title} ${c.subtitle}'.toLowerCase().contains)) c,
    ];
  }

  void _run(Command c) {
    Navigator.pop(context);
    c.run();
  }

  void _move(int by) {
    final n = _found.length;
    if (n == 0) return;
    setState(() => _index = (_index + by) % n);
    final top = _index * _row, height = _scroll.position.viewportDimension;
    if (top < _scroll.offset) _scroll.jumpTo(top);
    if (top + _row > _scroll.offset + height) {
      _scroll.jumpTo(top + _row - height);
    }
  }

  @override
  Widget build(BuildContext context) {
    final found = _found;
    final c = Theme.of(context).colorScheme;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => _move(1),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => _move(-1),
      },
      child: Dialog(
        alignment: const Alignment(0, -.6),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560, maxHeight: 440),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: TextField(
                  controller: _query,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: context.tr.searchCommands,
                    prefixIcon: const Icon(Icons.search),
                  ),
                  onChanged: (_) => setState(() => _index = 0),
                  onSubmitted: (_) {
                    if (found.isNotEmpty) _run(found[_index]);
                  },
                ),
              ),
              if (found.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
                  child: Text(context.tr.nothingMatches),
                )
              else
                Flexible(
                  child: ListView.builder(
                    controller: _scroll,
                    shrinkWrap: true,
                    itemExtent: _row,
                    itemCount: found.length,
                    itemBuilder: (_, i) => ListTile(
                      selected: i == _index,
                      selectedColor: c.onPrimaryContainer,
                      selectedTileColor: c.primaryContainer,
                      leading: Icon(found[i].icon),
                      title: Text(
                        found[i].title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 220),
                        child: Text(
                          found[i].subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      onTap: () => _run(found[i]),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
