import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme.dart';
import '../../../core/widgets/app_card.dart';
import '../../../data/game_repository.dart';
import '../domain/game.dart';
import '../domain/ozzie_look.dart';
import 'ozzie_view.dart';

/// Name Ozzie and choose how he looks. Nothing is stored until Save.
class OzzieEditorScreen extends ConsumerWidget {
  const OzzieEditorScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final game = ref.watch(gameProvider);
    final state = game.value;
    if (state != null) return _Editor(initial: state);
    return Scaffold(
      appBar: AppBar(title: const Text('Customize')),
      body: Padding(
        padding: AppSpace.page,
        child: game.isLoading
            ? const LinearProgressIndicator(minHeight: 2)
            : const Text('Could not load your running buddy. Go back to Play and try again.'),
      ),
    );
  }
}

class _Editor extends ConsumerStatefulWidget {
  const _Editor({required this.initial});
  final GameState initial;

  @override
  ConsumerState<_Editor> createState() => _EditorState();
}

class _EditorState extends ConsumerState<_Editor> {
  // What was saved when the screen opened; later refreshes do not touch the edits.
  late final String _savedName = widget.initial.name;
  late final OzzieLook _savedLook = widget.initial.look;
  late final _name = TextEditingController(text: _savedName);
  late OzzieLook _look = _savedLook;
  final _random = math.Random();
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String get _trimmed => _name.text.trim();
  bool get _changed => _trimmed != _savedName || _look != _savedLook;

  // The database counts code points; the field counts what people see, so an
  // emoji can still be too long.
  String? get _nameProblem => _trimmed.isEmpty
      ? 'Enter a name'
      : _trimmed.runes.length > maxOzzieName
      ? 'This name is too long'
      : null;

  void _set(OzzieLook look) => setState(() => _look = look);

  Future<void> _save() async {
    if (_saving || _nameProblem != null) return;
    final name = _trimmed;
    final messenger = ScaffoldMessenger.of(context);
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      await ref.read(gameRepositoryProvider).setCharacter(name, _look);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not save the new look. Please try again.')),
      );
      return;
    }
    if (!mounted) return;
    ref.invalidate(gameProvider);
    messenger.showSnackBar(SnackBar(content: Text('$name is ready to run')));
    context.go('/play');
  }

  Future<void> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard changes?'),
        content: const Text('The new look is not saved yet.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) context.go('/play');
  }

  @override
  Widget build(BuildContext context) {
    final look = _look;
    return PopScope(
      canPop: !_changed && !_saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_saving) _confirmDiscard();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Customize'),
          actions: [
            IconButton(
              tooltip: 'Surprise me',
              onPressed: _saving ? null : () => _set(OzzieLook.random(_random)),
              icon: const Icon(Icons.casino_outlined),
            ),
            IconButton(
              tooltip: 'Back to the original look',
              onPressed: _saving || look == const OzzieLook()
                  ? null
                  : () => _set(const OzzieLook()),
              icon: const Icon(Icons.restart_alt),
            ),
          ],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: LayoutBuilder(
              builder: (context, box) => Column(
                children: [
                  // Always the relaxed pose: pyjamas would hide the kit.
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppSpace.s),
                    child: OzzieView(
                      mood: OzzieMood.content,
                      level: widget.initial.level,
                      look: look,
                      // Smaller while the keyboard is open, to leave room for the field.
                      size: math.min(150, box.maxHeight * 0.25),
                      semanticLabel: 'Preview of the new look',
                    ),
                  ),
                  Expanded(
                    child: AbsorbPointer(
                      absorbing: _saving,
                      child: ListView(
                        padding: AppSpace.page,
                        children: [
                          TextField(
                            controller: _name,
                            maxLength: maxOzzieName,
                            textCapitalization: TextCapitalization.words,
                            decoration: InputDecoration(
                              labelText: 'Name',
                              errorText: _nameProblem,
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                          _swatches('Skin', OzzieSkin.values, look.skin, (o) => o.label,
                              (o) => o.color, (o) => _set(_look.copyWith(skin: o))),
                          _chips('Hair', OzzieHair.values, look.hair, (o) => o.label,
                              (o) => _set(_look.copyWith(hair: o))),
                          _chips('Facial hair', OzzieFacialHair.values, look.facialHair,
                              (o) => o.label, (o) => _set(_look.copyWith(facialHair: o))),
                          // Also colours the eyebrows, so it stays when he is bald.
                          _swatches('Hair color', OzzieHairColor.values, look.hairColor,
                              (o) => o.label, (o) => o.color,
                              (o) => _set(_look.copyWith(hairColor: o))),
                          _chips('Eyewear', OzzieEyewear.values, look.eyewear, (o) => o.label,
                              (o) => _set(_look.copyWith(eyewear: o))),
                          _chips('Headwear', OzzieHeadwear.values, look.headwear, (o) => o.label,
                              (o) => _set(_look.copyWith(headwear: o))),
                          if (look.headwear != OzzieHeadwear.none)
                            _gear('${look.headwear.label} color', look.headwearColor,
                                (o) => _set(_look.copyWith(headwearColor: o))),
                          _gear('Shirt', look.shirt, (o) => _set(_look.copyWith(shirt: o))),
                          _gear('Shoes', look.shoes, (o) => _set(_look.copyWith(shoes: o))),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, AppSpace.s, 20, AppSpace.m),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _changed && !_saving && _nameProblem == null ? _save : null,
                        child: Text(_saving ? 'Saving…' : 'Save'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _section(String title, List<Widget> options) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: AppSpace.s),
      SectionHeader(title),
      Wrap(spacing: AppSpace.s, runSpacing: AppSpace.s, children: options),
    ],
  );

  Widget _chips<T>(String title, List<T> options, T selected, String Function(T) label,
          ValueChanged<T> onPick) =>
      _section(title, [
        for (final option in options)
          ChoiceChip(
            label: Text(label(option)),
            selected: option == selected,
            onSelected: (_) => onPick(option),
          ),
      ]);

  Widget _swatches<T>(String title, List<T> options, T selected, String Function(T) label,
          Color Function(T) color, ValueChanged<T> onPick) =>
      _section(title, [
        for (final option in options)
          _Swatch(
            label: '$title: ${label(option)}',
            color: color(option),
            selected: option == selected,
            onTap: () => onPick(option),
          ),
      ]);

  Widget _gear(String title, OzzieGearColor selected, ValueChanged<OzzieGearColor> onPick) =>
      _swatches(title, OzzieGearColor.values, selected, (o) => o.label, (o) => o.color, onPick);
}

/// A round colour choice with a 44-point touch target.
class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: 44,
          height: 44,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: selected ? scheme.onSurface : Colors.transparent,
              width: 2.5,
            ),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: scheme.outlineVariant),
            ),
          ),
        ),
      ),
    );
  }
}
