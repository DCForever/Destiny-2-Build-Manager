import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'builds_mock_apply.dart';

/// Title when the user must pick among class-matching characters (DBR-EQP-005).
const String kApplyCharacterPickerTitle = 'Choose character';

const String kApplyCharacterPickerBody =
    'More than one matching character is on this account. '
    'Pick which one Apply should equip.';

const String kApplyCharacterPickerCancel = 'Cancel';

/// Shows a modal list of [candidates]. Returns the chosen target, or null
/// when the user cancels / dismisses (Esc / barrier).
///
/// Does not start Apply writes — the caller continues only after a non-null
/// return. Never dismantles or deletes items.
Future<BuildsMockApplyTarget?> showApplyCharacterPickerDialog({
  required BuildContext context,
  required List<BuildsMockApplyTarget> candidates,
}) async {
  if (candidates.length < 2) {
    return candidates.isEmpty ? null : candidates.first;
  }
  return showDialog<BuildsMockApplyTarget>(
    context: context,
    barrierDismissible: true,
    builder: (dialogContext) {
      return ApplyCharacterPickerDialog(candidates: candidates);
    },
  );
}

/// Modal: pick one class-matching character before Apply proceeds.
class ApplyCharacterPickerDialog extends StatelessWidget {
  const ApplyCharacterPickerDialog({
    super.key,
    required this.candidates,
  });

  final List<BuildsMockApplyTarget> candidates;

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): () {
          Navigator.of(context).pop();
        },
      },
      child: Focus(
        autofocus: true,
        child: AlertDialog(
          key: const Key('apply_character_picker'),
          title: const Text(
            kApplyCharacterPickerTitle,
            key: Key('apply_character_picker_title'),
          ),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  kApplyCharacterPickerBody,
                  key: Key('apply_character_picker_body'),
                ),
                const SizedBox(height: 12),
                for (final target in candidates) ...[
                  ListTile(
                    key: Key(
                      'apply_character_picker_${target.characterId}',
                    ),
                    title: Text(
                      formatBuildsMockApplyTargetLabel(target.character),
                    ),
                    onTap: () => Navigator.of(context).pop(target),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              key: const Key('apply_character_picker_cancel'),
              onPressed: () => Navigator.of(context).pop(),
              child: const Text(kApplyCharacterPickerCancel),
            ),
          ],
        ),
      ),
    );
  }
}
