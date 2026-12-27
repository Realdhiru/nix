# Single source of truth for the system motion language.
# dotfiles/hypr/motion.lua and dotfiles/hypr/scripts/quickshell/Motion.qml
# are generated from this attrset; the flake check regenerates both and
# byte-compares against the checked-in files.
{
  enter = { ms = 200; bezier = [ 0.16 1 0.3 1 ]; easing = "OutQuart"; };
  exit = { ms = 140; bezier = [ 0.3 0 0.8 0.15 ]; easing = "InQuad"; };
  move = { ms = 220; bezier = [ 0.22 1 0.36 1 ]; easing = "OutQuint"; };
  fade = { ms = 140; bezier = [ 0.25 0.1 0.25 1 ]; easing = "InOutQuad"; };
  # Brief exit phase before repositioning during widget-to-widget swaps.
  swapOut = { ms = 90; };

  # Press-hold progress fill (keep-or-delete: progress feedback).
  # Interaction affordance, not surface motion; single shared hold time.
  hold = { ms = 700; easing = "Linear"; };

  # State-carrying ambient loop (connected-ring breathing, glow pulse).
  # Slow InOutSine loop.
  ambient = { ms = 3200; easing = "InOutSine"; };

  # Settling moves between move and hero (panel reflows, larger hovers).
  settle = { ms = 300; easing = "OutCubic"; };

  # Popup entrance choreography (staggered intro sequences).
  intro = { ms = 300; easing = "OutQuart"; };
  # Delay between staggered entrance sections.
  stagger = { ms = 35; };

  # Rare large-surface morphs (power toggle, core state change). Ease-out.
  hero = { ms = 360; easing = "OutCubic"; };

  # Fast flow phase for hold/connecting waves and data-flow pulses.
  # Linear phase -> constant travel speed and exact repaint quantization.
  flow = { ms = 800; easing = "Linear"; };

  # Marquee (keep-or-delete: information reveal on text overflow).
  msPerPx = 30;
  pauseMs = 2500;
}
