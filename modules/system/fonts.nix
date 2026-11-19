{ pkgs, ... }:

{
  fonts.packages = with pkgs; [
    nerd-fonts.jetbrains-mono
    nerd-fonts.iosevka
    nerd-fonts.symbols-only

    noto-fonts
    noto-fonts-cjk-sans
    noto-fonts-color-emoji
    font-awesome
    liberation_ttf
    stix-two
    courier-prime
    cormorant
  ];

  fonts.fontconfig = {
    enable = true;
    hinting.style = "slight";
    subpixel.rgba = "none";
    defaultFonts = {
      monospace = [ "JetBrainsMono Nerd Font" "Noto Sans CJK JP" "Symbols Nerd Font" ];
      sansSerif = [ "Noto Sans" "Noto Sans CJK JP" ];
      serif = [ "Noto Serif" "Noto Serif CJK JP" ];
      emoji = [ "Noto Color Emoji" ];
    };

    localConf = ''
      <?xml version="1.0"?>
      <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
      <fontconfig>
        <!-- Map legacy/generic JetBrains Mono name to JetBrainsMono Nerd Font -->
        <match target="pattern">
          <test qual="any" name="family"><string>JetBrains Mono</string></test>
          <edit name="family" mode="assign" binding="same"><string>JetBrainsMono Nerd Font</string></edit>
        </match>
        <!-- Map legacy/generic Iosevka name to Iosevka Nerd Font -->
        <match target="pattern">
          <test qual="any" name="family"><string>Iosevka</string></test>
          <edit name="family" mode="assign" binding="same"><string>Iosevka Nerd Font</string></edit>
        </match>
      </fontconfig>
    '';
  };
}