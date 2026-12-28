# Proof — BUG-20261228-006 (Catalog at 412)

Catalog width captures at 1280 / 860 / 412 after collapsing the collections
side rail below `drawerReplace` (600) into a Saved filters bottom sheet.

Generated with:

```bash
cd flutter/apps/windows_host
flutter test test/new_ui_proof_bug_20261228_006_capture_test.dart \
  --tags proof_capture --update-goldens
```

This branch is proof-only and must not merge.
