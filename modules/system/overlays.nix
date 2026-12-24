{ inputs, ... }:

{
  nixpkgs.overlays = [
    (_final: prev: {
      buuf-nestort-icon-theme = prev.callPackage ../../pkgs/buuf-nestort.nix { };
      hypr-kdeconnect-portal = prev.callPackage ../../pkgs/hypr-kdeconnect-portal.nix { };
      gameclean = prev.callPackage ../../pkgs/gameclean.nix { };
      tesseract-fast = prev.callPackage ../../pkgs/tesseract-fast.nix { };
      ladspa-spectral-karaoke = inputs.acapellaminus.packages.${prev.stdenv.hostPlatform.system}.default;
      focustime = prev.callPackage ../../pkgs/focustime.nix { };
      eshare = prev.callPackage ../../pkgs/eshare.nix { };
      pcmanfm-qt = prev.pcmanfm-qt.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [ ../../pkgs/pcmanfm-qt-appid.patch ];
      });
    } // (
      let
        patchFHS = orig:
          let
            wrapped = args:
              orig (
                if builtins.isFunction args then
                  (finalAttrs: (args finalAttrs) // { dieWithParent = false; })
                else
                  args // { dieWithParent = false; }
              );
          in prev.lib.makeOverridable wrapped;
      in {
        buildFHSEnv = patchFHS prev.buildFHSEnv;
        buildFHSEnvChroot = patchFHS prev.buildFHSEnvChroot;
      }
    ))
    (final: _prev: {
      gamescope = inputs.gamescope-pkgs.legacyPackages.${final.stdenv.hostPlatform.system}.gamescope;
    })
    inputs.chatgpt.overlays.default
    inputs.budslink.overlays.default
  ];
}
