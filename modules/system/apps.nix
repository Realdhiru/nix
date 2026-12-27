# Default desktop applications included out of the box.
# Core compositor, shell, audio, networking and archive plumbing stay in packages.nix.
{ pkgs, ... }:
let
  onlyofficeSystemTitlebar = pkgs.symlinkJoin {
    name = "onlyoffice-desktopeditors-system-titlebar";
    paths = [ pkgs.onlyoffice-desktopeditors ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/onlyoffice-desktopeditors --add-flags --system-title-bar
      for f in $out/share/applications/*.desktop; do
        src=$(readlink -f "$f"); rm "$f"
        sed "s|${pkgs.onlyoffice-desktopeditors}/bin/|$out/bin/|g" "$src" > "$f"
      done
    '';
  };
in
{
  environment.systemPackages = with pkgs; [
    chromium
    gram
    opencode
    onlyofficeSystemTitlebar
    (mpv.override { scripts = [ mpvScripts.mpris ]; })
    loupe
    kdePackages.okular
  ];
}
