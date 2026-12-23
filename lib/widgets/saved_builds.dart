// The saved builds as chips: tap one to open it, "New build" starts another, and the dots
// hold rename, duplicate and delete. Delete has an Undo.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../core/build_state.dart';
import '../core/locale_notifier.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import 'pill_chip.dart';
import 'toast.dart';

class SavedBuilds extends StatelessWidget {
  const SavedBuilds({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([buildState, appLocale]),
    builder: (context, _) => Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < buildState.builds.length; i++)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 190),
                      child: PillChip(
                        label: buildState.nameOf(i),
                        selected: i == buildState.active,
                        onTap: () {
                          FocusScope.of(context).unfocus();
                          buildState.openBuild(i);
                        },
                      ),
                    ),
                  ),
                PillChip(
                  label: t('build_new'),
                  icon: Icons.add_rounded,
                  onTap: () => _add(context, buildState.newBuild),
                ),
              ],
            ),
          ),
        ),
        IconButton(
          tooltip: t('build_options'),
          onPressed: () => _options(context),
          icon: Icon(Icons.more_vert_rounded, color: palette(context).text),
        ),
      ],
    ),
  );

  void _add(BuildContext context, VoidCallback make) {
    if (buildState.builds.length >= BuildState.maxBuilds) {
      toast(context, t('build_full'), icon: Icons.info_outline_rounded);
    } else {
      make();
    }
  }

  void _options(BuildContext context) {
    final i = buildState.active, name = buildState.nameOf(i);
    showModalBottomSheet<void>(
      context: context,
      sheetAnimationStyle: kSheetMotion,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        final p = palette(ctx);
        Widget act(IconData icon, String key, VoidCallback go, [Color? c]) =>
            ListTile(
              leading: Icon(icon, color: c ?? p.green),
              title: Text(t(key)),
              onTap: () {
                HapticFeedback.lightImpact();
                Navigator.pop(ctx);
                if (context.mounted) go();
              },
            );
        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: p.text,
                    ),
                  ),
                ),
                act(Icons.edit_outlined, 'build_rename', () async {
                  final to = await showDialog<String>(
                    context: context,
                    builder: (_) => _NameDialog(name: name),
                  );
                  if (to != null) buildState.renameBuild(i, to);
                }),
                act(
                  Icons.copy_all_rounded,
                  'build_copy',
                  () => _add(
                    context,
                    () => buildState.duplicateBuild(
                      i,
                      t('build_copy_name', {'name': name}),
                    ),
                  ),
                ),
                act(Icons.delete_outline_rounded, 'build_delete', () {
                  final undo = buildState.deleteBuild(i);
                  toast(
                    context,
                    t('build_deleted', {'name': name}),
                    icon: Icons.delete_outline_rounded,
                    onUndo: undo,
                  );
                }, p.red),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _NameDialog extends StatefulWidget {
  final String name;
  const _NameDialog({required this.name});

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _c = TextEditingController(
    text: widget.name,
  )..selection = TextSelection(baseOffset: 0, extentOffset: widget.name.length);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(t('build_name')),
    content: TextField(
      controller: _c,
      autofocus: true,
      maxLength: 24,
      textInputAction: TextInputAction.done,
      onSubmitted: (v) => Navigator.pop(context, v),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(t('cancel')),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _c.text),
        child: Text(t('save')),
      ),
    ],
  );
}
