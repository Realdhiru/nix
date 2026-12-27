# Generates the two runtime motion files from motion-tokens.nix.
# Consumed by flake checks; runtime files must match byte-for-byte.
{ lib }:
let
  fmt = v:
    if lib.isList v then lib.concatStringsSep ", " (map fmt v)
    else if lib.isBool v then (if v then "true" else "false")
    else if lib.isInt v then toString v
    else if lib.isFloat v then toString v
    else if lib.isAttrs v then lib.concatStringsSep ", " (lib.mapAttrsToList (k: x: "${k} = ${fmt x}") v)
    else toString v;

  luaCurve = name: pair: # pair = [ x0 y0 x1 y1 ]
    ''
hl.curve("${name}", { type = "bezier", points = { { ${fmt (builtins.elemAt pair 0)}, ${fmt (builtins.elemAt pair 1)} }, { ${fmt (builtins.elemAt pair 2)}, ${fmt (builtins.elemAt pair 3)} } } })'';

  luaAnimation = leaf: enabled: speedMs: curve: style:
    if !enabled then ''
hl.animation({ leaf = "${leaf}", enabled = false })'' else
    ''
hl.animation({ leaf = "${leaf}", enabled = ${fmt enabled}, speed = ${fmt (speedMs / 100.0)}, bezier = "${curve}"${lib.optionalString (style != null) ", style = \"${style}\""} })'';

  qmlSingleton = tokens: ''
pragma Singleton
import QtQuick

QtObject {
    readonly property int enterMs: ${fmt tokens.enter.ms}
    readonly property int exitMs: ${fmt tokens.exit.ms}
    readonly property int moveMs: ${fmt tokens.move.ms}
    readonly property int fadeMs: ${fmt tokens.fade.ms}
    readonly property int swapOutMs: ${fmt tokens.swapOut.ms}

    readonly property int enterEasing: Easing.${tokens.enter.easing}
    readonly property int exitEasing: Easing.${tokens.exit.easing}
    readonly property int moveEasing: Easing.${tokens.move.easing}
    readonly property int fadeEasing: Easing.${tokens.fade.easing}

    readonly property int holdMs: ${fmt tokens.hold.ms}
    readonly property int holdEasing: Easing.${tokens.hold.easing}

    readonly property int ambientMs: ${fmt tokens.ambient.ms}
    readonly property int ambientEasing: Easing.${tokens.ambient.easing}

    readonly property int settleMs: ${fmt tokens.settle.ms}
    readonly property int settleEasing: Easing.${tokens.settle.easing}

    readonly property int heroMs: ${fmt tokens.hero.ms}
    readonly property int heroEasing: Easing.${tokens.hero.easing}

    readonly property int introMs: ${fmt tokens.intro.ms}
    readonly property int introEasing: Easing.${tokens.intro.easing}
    readonly property int staggerMs: ${fmt tokens.stagger.ms}

    readonly property int flowMs: ${fmt tokens.flow.ms}
    readonly property int flowEasing: Easing.${tokens.flow.easing}

    readonly property real marqueeMsPerPx: ${fmt tokens.msPerPx}
    readonly property int marqueePauseMs: ${fmt tokens.pauseMs}
}

'';

  luaFull = tokens: ''
-- Unified motion system. GENERATED from motion-tokens.nix - edit the tokens, not this file.
${luaCurve "enter" tokens.enter.bezier}
${luaCurve "exit_curve" tokens.exit.bezier}
${luaCurve "move" tokens.move.bezier}
${luaCurve "fade" tokens.fade.bezier}

${luaAnimation "windows" true tokens.move.ms "move" null}
${luaAnimation "windowsMove" true tokens.move.ms "move" null}
${luaAnimation "windowsIn" true tokens.enter.ms "enter" "popin 92%"}
${luaAnimation "windowsOut" true tokens.exit.ms "exit_curve" "popin 92%"}
${luaAnimation "layersIn" true tokens.enter.ms "enter" "popin 95%"}
${luaAnimation "layersOut" true tokens.exit.ms "exit_curve" "popin 95%"}
${luaAnimation "fade" true tokens.fade.ms "fade" null}
${luaAnimation "fadeIn" true tokens.enter.ms "enter" null}
${luaAnimation "fadeOut" true tokens.exit.ms "exit_curve" null}
${luaAnimation "fadeLayersIn" true tokens.enter.ms "enter" null}
${luaAnimation "fadeLayersOut" true tokens.exit.ms "exit_curve" null}
${luaAnimation "border" true tokens.fade.ms "fade" null}
${luaAnimation "workspaces" true tokens.move.ms "move" "slidefade 15%"}
${luaAnimation "specialWorkspace" true tokens.move.ms "move" "slidefadevert 10%"}
${luaAnimation "specialWorkspaceIn" true tokens.enter.ms "enter" "slidefadevert 10%"}
${luaAnimation "specialWorkspaceOut" true tokens.exit.ms "exit_curve" "slidefadevert 10%"}
${luaAnimation "zoomFactor" true tokens.move.ms "move" null}
${luaAnimation "monitorAdded" true tokens.fade.ms "fade" null}
${luaAnimation "borderangle" false 0 "fade" null}
${luaAnimation "shadowangle" false 0 "fade" null}
${luaAnimation "glowangle" false 0 "fade" null}
'';
in
{
  motionLua = tokens: luaFull tokens;
  motionQml = tokens: qmlSingleton tokens;
}
