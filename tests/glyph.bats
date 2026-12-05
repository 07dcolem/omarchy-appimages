#!/usr/bin/env bats

load helpers/harness

@test "glyph: the bar and the panel header draw the cube" {
  for file in BarWidget.qml Panel.qml; do
    qml="$REPO_ROOT/$file"
    grep -F 'component CubeGlyph: Shape' "$qml"
    grep -F 'import QtQuick.Shapes' "$qml"
    grep -F 'property color color: Commons.Color.foreground' "$qml"
    grep -F 'strokeWidth: 12' "$qml"
    grep -F 'ShapePath.RoundCap' "$qml"
    grep -F 'ShapePath.RoundJoin' "$qml"
    grep -F 'PathLine { x: 183.4; y: 96 }' "$qml"
    grep -F 'PathLine { x: 128; y: 192 }' "$qml"
    grep -F 'PathLine { x: 72.6; y: 96 }' "$qml"
    grep -F 'glyph.color.a * 0.35' "$qml"
    grep -F 'PathMove { x: 128; y: 128 }' "$qml"
    ! grep -F 'resolvedUrl("assets/icon.svg")' "$qml"
    ! grep -F 'assets/icon.svg' "$qml"
    ! grep -F 'assets/logo.svg' "$qml"
    ! grep -F '#fb7185' "$qml"
    ! grep -F '#11141b' "$qml"
    ! grep -F '#2a303c' "$qml"
  done

  grep -F 'button.foreground || root.foreground' "$REPO_ROOT/BarWidget.qml"
  grep -F 'root.dragHover ? Commons.Color.accent' "$REPO_ROOT/BarWidget.qml"
  grep -F 'color: Commons.Color.accent' "$REPO_ROOT/Panel.qml"
  grep -F 'width: Style.space(18)' "$REPO_ROOT/Panel.qml"
  grep -F 'headerIcon.width / ink' "$REPO_ROOT/Panel.qml"
  ! grep -F 'LogoGlyph.qml' "$REPO_ROOT/BarWidget.qml"
  ! grep -F 'LogoGlyph.qml' "$REPO_ROOT/Panel.qml"
}
