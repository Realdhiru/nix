{ lib, rustPlatform, pkg-config, sqlite }:

rustPlatform.buildRustPackage {
  pname = "focustime";
  version = "0.1.0";

  src = ../dotfiles/hypr/scripts/quickshell/focustime/rust;

  cargoLock = {
    lockFile = ../dotfiles/hypr/scripts/quickshell/focustime/rust/Cargo.lock;
  };

  nativeBuildInputs = [ pkg-config ];
  buildInputs = [ sqlite ];

  meta = with lib; {
    description = "Focus time tracking daemon and statistics reporter";
    homepage = "https://github.com/Realdhiru/nix";
    license = licenses.gpl3Plus;
    platforms = platforms.linux;
    mainProgram = "focus_daemon";
  };
}
