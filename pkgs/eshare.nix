{ lib
, stdenv
, fetchurl
, dpkg
, autoPatchelfHook
, makeWrapper
, alsa-lib
, dbus
, fontconfig
, freetype
, fribidi
, glib
, gst_all_1
, harfbuzz
, libdrm
, libGL
, libgpg-error
, libpulseaudio
, libuuid
, libva
, pango
, pipewire
, pulseaudio
, systemdLibs
, wayland
, libice
, libsm
, libx11
, libxcb
, zlib
}:

stdenv.mkDerivation rec {
  pname = "eshare";
  version = "7.7.0721";

  src = fetchurl {
    url = "https://dl.eshare.app/versions/EShare_Linux/EShare_Linux_v${version}.deb";
    hash = "sha256-JGOhUz2AaYx3vp4tN/Z2jaQgvEB+luCWD34siDSSO9w=";
  };

  nativeBuildInputs = [
    dpkg
    autoPatchelfHook
    makeWrapper
    glib # glib-compile-schemas
  ];

  buildInputs = [
    alsa-lib
    dbus
    fontconfig
    freetype
    fribidi
    glib
    gst_all_1.gstreamer
    gst_all_1.gst-plugins-base
    harfbuzz
    libdrm
    libGL
    libgpg-error
    libpulseaudio
    libuuid
    libva
    pango
    pipewire
    stdenv.cc.cc.lib
    systemdLibs
    wayland
    libice
    libsm
    libx11
    libxcb
    zlib
  ];

  dontConfigure = true;
  dontBuild = true;
  dontStrip = true;

  unpackPhase = ''
    runHook preUnpack
    dpkg-deb -x "$src" source
    runHook postUnpack
  '';

  installPhase = ''
    runHook preInstall

    local appdir="$out/opt/EShare"
    mkdir -p "$appdir" "$out/bin" "$out/share/applications" "$out/share/icons/hicolor/72x72/apps"

    cp -a source/opt/EShare/. "$appdir/"

    local schemadir="$out/share/gsettings-schemas/${pname}-${version}/glib-2.0/schemas"
    install -Dm644 "$appdir/org.gnome.audio-recorder.gschema.xml" "$schemadir/org.gnome.audio-recorder.gschema.xml"
    glib-compile-schemas "$schemadir"

    # Drop distro-specific bundled docs, legacy Ubuntu 18.04 PulseAudio/pactl,
    # extralib overrides, and libs better supplied by nixpkgs (matches vendor postinst for 24.04+).
    rm -rf "$appdir/doc" "$appdir/extralib_2004" "$appdir/extralib_2204" \
      "$appdir/pulseaudio" "$appdir/pactl" \
      "$appdir/org.gnome.audio-recorder.gschema.xml" \
      "$appdir/lib"/libgst* \
      "$appdir/lib"/libpulse* \
      "$appdir/lib"/libdbus-1.so.3 \
      "$appdir/lib"/libsystemd.so.0 \
      "$appdir/lib"/libva*.so.2 \
      "$appdir/lib"/libwayland-*.so.*

    # Ensure vendored libraries are discoverable by autoPatchelfHook.
    addAutoPatchelfSearchPath "$appdir/lib"

    install -Dm644 "$appdir/eshare.png" "$out/share/icons/hicolor/72x72/apps/eshare.png"

    cat > "$out/share/applications/EShare.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=EShare
Comment=Wireless screen sharing client
Exec=$out/bin/eshare
Icon=eshare
Terminal=false
Categories=AudioVideo;Network;Utility;
EOF

    makeWrapper "$appdir/EShare" "$out/bin/eshare" \
      --set QT_QPA_PLATFORM xcb \
      --prefix XDG_DATA_DIRS : "$out/share/gsettings-schemas/${pname}-${version}" \
      --prefix PATH : "${lib.makeBinPath [ pulseaudio ]}" \
      --prefix GST_PLUGIN_SYSTEM_PATH_1_0 : "${lib.makeSearchPath "lib/gstreamer-1.0" [
        gst_all_1.gstreamer
        gst_all_1.gst-plugins-base
        gst_all_1.gst-plugins-good
      ]}"

    runHook postInstall
  '';

  meta = with lib; {
    description = "EShare wireless screen sharing client";
    homepage = "https://eshare.app/";
    license = licenses.unfree;
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ sourceTypes.binaryNativeCode ];
    mainProgram = "eshare";
  };
}
