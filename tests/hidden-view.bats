#!/usr/bin/env bats

load helpers/harness

@test "hidden: the panel toggles a relist view and pins the displayed digest" {
  if ! command -v node >/dev/null; then skip "node not installed"; fi
  run node --test "$REPO_ROOT/tests/hidden-view.test.mjs"
  [ "$status" -eq 0 ]
  grep -F 'label: Model.hiddenButtonLabel(root.mode)' "$REPO_ROOT/Panel.qml"
  grep -F 'listBin, "--unlisted"' "$REPO_ROOT/Panel.qml"
  grep -F 'id: hiddenProc' "$REPO_ROOT/Panel.qml"
  grep -F 'id: hiddenEmpty' "$REPO_ROOT/Panel.qml"
  grep -F 'No hidden AppImages' "$REPO_ROOT/Panel.qml"
  grep -F 'label: "Relist"' "$REPO_ROOT/Panel.qml"
  grep -F 'root.considerPath(String(row.modelData.payload || ""))' "$REPO_ROOT/Panel.qml"
  grep -F 'textFormat: Text.PlainText' "$REPO_ROOT/Panel.qml"
  grep -F 'hashProc.startedPath = path' "$REPO_ROOT/Panel.qml"
  grep -F 'named === started' "$REPO_ROOT/Panel.qml"
}
