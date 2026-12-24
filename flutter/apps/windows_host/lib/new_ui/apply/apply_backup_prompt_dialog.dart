import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/new_ui_button_style.dart';
import '../theme/new_ui_tokens.dart';

/// Dialog title (mockup 09).
const String kApplyBackupPromptTitle = "Back up what you're wearing first?";

/// Hint under the generated name.
const String kApplyBackupPromptHint =
    'You can edit the name later. Items are never dismantled or deleted '
    '(0 deletions, 0 dismantles).';

const String kApplyBackupPromptEscHint = 'Press Esc to cancel';

const String kApplyBackupPromptCancel = 'Cancel';
const String kApplyBackupPromptWithout = 'Apply without backup';
const String kApplyBackupPromptPrimary = 'Back up and apply';

enum ApplyBackupPromptResult {
  cancel,
  applyWithoutBackup,
  backupAndApply,
}

String applyBackupPromptBody(String buildName) {
  final name = buildName.trim().isEmpty ? 'this build' : buildName.trim();
  return "What you're wearing isn't saved as a build yet. Save it as a new "
      'build before applying $name.';
}

/// Shows the New UI Apply backup prompt once. Esc / barrier → cancel.
///
/// Focus returns to the caller (Apply) when the dialog route pops.
Future<ApplyBackupPromptResult> showApplyBackupPromptDialog({
  required BuildContext context,
  required String applyBuildName,
  required String generatedBackupName,
}) async {
  final result = await showDialog<ApplyBackupPromptResult>(
    context: context,
    barrierDismissible: true,
    builder: (dialogContext) {
      return ApplyBackupPromptDialog(
        applyBuildName: applyBuildName,
        generatedBackupName: generatedBackupName,
      );
    },
  );
  return result ?? ApplyBackupPromptResult.cancel;
}

/// Modal: back up worn gear before Apply (default and New UI paths).
class ApplyBackupPromptDialog extends StatelessWidget {
  const ApplyBackupPromptDialog({
    super.key,
    required this.applyBuildName,
    required this.generatedBackupName,
  });

  final String applyBuildName;
  final String generatedBackupName;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    final body = applyBackupPromptBody(applyBuildName);

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): () {
          Navigator.of(context).pop(ApplyBackupPromptResult.cancel);
        },
      },
      child: Focus(
        autofocus: true,
        child: AlertDialog(
          key: const Key('new_ui_apply_backup_prompt'),
          backgroundColor: tokens.panelRaised,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(2),
            side: BorderSide(color: tokens.hairlineStrong),
          ),
          title: Text(
            kApplyBackupPromptTitle,
            key: const Key('new_ui_apply_backup_prompt_title'),
            style: TextStyle(
              color: tokens.foreground,
              fontSize: 18,
              fontWeight: FontWeight.w700,
              height: 1.25,
            ),
          ),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  body,
                  key: const Key('new_ui_apply_backup_prompt_body'),
                  style: TextStyle(
                    color: tokens.muted,
                    fontSize: 13,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: NewUiTokens.spaceLg),
                Text(
                  'NEW BUILD NAME',
                  style: TextStyle(
                    color: tokens.muted,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
                const SizedBox(height: NewUiTokens.spaceXs),
                // Shown, not edited in this dialog (rename is later).
                Semantics(
                  label: 'New build name',
                  value: generatedBackupName,
                  child: ExcludeSemantics(
                    child: InputDecorator(
                      key: const Key('new_ui_apply_backup_prompt_name'),
                      decoration: InputDecoration(
                        prefixIcon: Icon(
                          Icons.edit_outlined,
                          size: 16,
                          color: tokens.muted,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(2),
                          borderSide: BorderSide(color: tokens.hairlineStrong),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(2),
                          borderSide: BorderSide(color: tokens.hairlineStrong),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: NewUiTokens.spaceMd,
                          vertical: NewUiTokens.spaceSm,
                        ),
                        isDense: true,
                      ),
                      child: Text(
                        generatedBackupName,
                        style: newUiMonoStyle(
                          context,
                          color: tokens.foreground,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: NewUiTokens.spaceSm),
                Text(
                  kApplyBackupPromptHint,
                  key: const Key('new_ui_apply_backup_prompt_hint'),
                  style: TextStyle(
                    color: tokens.muted,
                    fontSize: 11,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          actionsAlignment: MainAxisAlignment.spaceBetween,
          actionsPadding: const EdgeInsets.fromLTRB(
            NewUiTokens.spaceLg,
            0,
            NewUiTokens.spaceLg,
            NewUiTokens.spaceLg,
          ),
          actions: [
            Text(
              kApplyBackupPromptEscHint,
              style: TextStyle(color: tokens.muted, fontSize: 11),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                OutlinedButton(
                  key: const Key('new_ui_apply_backup_prompt_cancel'),
                  style: newUiOutlinedButtonStyle(
                    context,
                    foreground: tokens.foreground,
                    border: tokens.hairlineStrong,
                  ),
                  onPressed: () => Navigator.of(context).pop(
                    ApplyBackupPromptResult.cancel,
                  ),
                  child: const Text(kApplyBackupPromptCancel),
                ),
                const SizedBox(width: NewUiTokens.spaceSm),
                OutlinedButton(
                  key: const Key('new_ui_apply_backup_prompt_without'),
                  style: newUiOutlinedButtonStyle(
                    context,
                    foreground: tokens.foreground,
                    border: tokens.hairlineStrong,
                  ),
                  onPressed: () => Navigator.of(context).pop(
                    ApplyBackupPromptResult.applyWithoutBackup,
                  ),
                  child: const Text(kApplyBackupPromptWithout),
                ),
                const SizedBox(width: NewUiTokens.spaceSm),
                FilledButton(
                  key: const Key('new_ui_apply_backup_prompt_primary'),
                  style: newUiFilledButtonStyle(
                    context,
                    background: tokens.signal,
                    foreground: const Color(0xFF0A0E12),
                  ),
                  onPressed: () => Navigator.of(context).pop(
                    ApplyBackupPromptResult.backupAndApply,
                  ),
                  child: const Text(kApplyBackupPromptPrimary),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
