{ config, lib, pkgs, user, ... }:

let
  suspendTimeout = if user.audio.keepInternalSpeakerAwake then 0 else 5;
in
{
  # Keep the unresolved internal-camera workaround in the audio/WirePlumber
  # owner; camera functionality remains parked for later diagnosis.
  xdg.configFile."wireplumber/wireplumber.conf.d/50-disable-libcamera.conf" = {
    force = true;
    text = ''
      wireplumber.profiles = {
        main = {
          monitor.libcamera = disabled
        }
      }
    '';
  };

  # WirePlumber: Prioritize external audio devices (Bluetooth, USB DAC/headsets, Headphones) over internal speaker
  xdg.configFile."wireplumber/wireplumber.conf.d/51-device-autoswitch.conf" = {
    force = true;
    text = ''
      monitor.bluez.rules = [
        {
          matches = [
            {
              device.name = "~bluez_card.*"
            }
          ]
          actions = {
            update-props = {
              "session.dont-restore-off-profile" = true
              "bluez5.auto-connect" = [ "a2dp_sink" ]
              "bluez5.hw-volume" = [ "a2dp_sink" ]
              "device.routes.default-sink-volume" = 1.0
            }
          }
        }
        {
          matches = [
            {
              node.name = "~bluez_output.*"
            }
          ]
          actions = {
            update-props = {
              priority.session = 2150
              priority.driver = 2150
            }
          }
        }
        {
          matches = [
            {
              node.name = "~bluez_input.*"
            }
          ]
          actions = {
            update-props = {
              priority.session = 2000
              priority.driver = 2000
            }
          }
        }
      ]

      monitor.alsa.rules = [
        {
          matches = [
            {
              device.name = "~alsa_card.*"
            }
          ]
          actions = {
            update-props = {
              "session.dont-restore-off-profile" = true
              "api.acp.auto-profile" = true
              "api.acp.auto-port" = true
            }
          }
        }
        {
          matches = [
            {
              node.name = "~alsa_output.*usb.*"
            }
          ]
          actions = {
            update-props = {
              priority.session = 2150
              priority.driver = 2150
            }
          }
        }
        {
          matches = [
            {
              node.name = "~alsa_output.*Headphones.*"
            }
          ]
          actions = {
            update-props = {
              priority.session = 2150
              priority.driver = 2150
              "session.suspend-timeout-seconds" = ${toString suspendTimeout}
            }
          }
        }
        {
          matches = [
            {
              node.name = "~alsa_output.*headset.*"
            }
          ]
          actions = {
            update-props = {
              priority.session = 2150
              priority.driver = 2150
              "session.suspend-timeout-seconds" = ${toString suspendTimeout}
            }
          }
        }
        {
          matches = [
            {
              node.name = "~alsa_output.*Speaker.*"
            }
          ]
          actions = {
            update-props = {
              priority.session = 1000
              priority.driver = 1000
              "node.drain-on-empty" = false
              "session.suspend-timeout-seconds" = ${toString suspendTimeout}
            }
          }
        }
        {
          matches = [
            {
              node.name = "~alsa_output.*HDMI.*"
            }
          ]
          actions = {
            update-props = {
              priority.session = 500
              priority.driver = 500
            }
          }
        }
        {
          matches = [
            {
              node.name = "~alsa_output.*"
            }
          ]
          actions = {
            update-props = {
              "api.alsa.headroom" = 1024
            }
          }
        }
      ]

      wireplumber.settings = {
        "linking.allow-moving-streams" = true
        "linking.follow-default-target" = true
        "node.stream.restore-target" = false
        "device.restore-profile" = false
        "bluetooth.autoswitch-to-headset-profile" = false
        "bluetooth.profile-preference" = "quality"
        "bluetooth.use-persistent-storage" = false
        "device.routes.mute-on-bluetooth-playback-removed" = false
        "device.routes.mute-on-alsa-playback-removed" = false
        "device.routes.default-sink-volume" = 1.0
        "session.suspend-timeout-seconds" = ${toString suspendTimeout}
      }
    '';
  };

  # PipeWire: Quantum bounds to eliminate buffer underruns on Intel SOF DSP
  xdg.configFile."pipewire/pipewire.conf.d/10-quantum.conf" = {
    force = true;
    text = ''
      context.properties = {
          default.clock.min-quantum = 128
          default.clock.max-quantum = 2048
          default.clock.quantum = 1024
      }
    '';
  };
  # Equalizer + karaoke filter-chain (default sink). Signal path per channel:
  # dry delay | spectral karaoke -> mode mixer -> bass shelf -> 10 bands -> protection high-pass -> limiter.
  # Runtime controls (bands, shelf, high-pass, limiter gain, karaoke) are set by music/equalizer.sh.
  xdg.configFile."pipewire/pipewire.conf.d/99-equalizer-sink.conf".text =
    let
      bands = [ 31 63 125 250 500 1000 2000 4000 8000 16000 ];
      ch = [ "l" "r" ];
      bq = name: label: freq: q: ''{ type = builtin name = ${name} label = ${label} control = { "Freq" = ${toString freq}.0 "Q" = ${q} "Gain" = 0.0 } }'';
      chainNodes = c: [ "bass_${c}" ] ++ lib.imap1 (i: _: "eq_band_${toString i}_${c}") bands ++ [ "hpf_${c}" ];
      chainLinks = c: lib.concatStringsSep "\n              " (lib.zipListsWith
        (a: b: ''{ output = "${a}:Out" input = "${b}:In" }'')
        (lib.init (chainNodes c)) (lib.tail (chainNodes c)));
      perChannel = c: ''
              { type = builtin label = delay name = delay${lib.toUpper c} config = { "max-delay" = 0.1 } control = { "Delay (s)" = 0.0 } }
              { type = builtin label = mixer name = final${lib.toUpper c} control = { "Gain 1" = 1.0 "Gain 2" = 0.0 } }
              ${bq "bass_${c}" "bq_lowshelf" 80 "0.707"}
              ${lib.concatStringsSep "\n              " (lib.imap1 (i: f: bq "eq_band_${toString i}_${c}" "bq_peaking" f "1.414") bands)}
              ${bq "hpf_${c}" "bq_highpass" 20 "0.707"}
'';
    in
    ''
    context.modules = [
      { name = libpipewire-module-filter-chain
        args = {
          node.description = "PipeWire Equalizer"
          media.name       = "PipeWire Equalizer"
          filter.graph = {
            nodes = [
              { type = builtin label = copy name = inL }
              { type = builtin label = copy name = inR }
              ${lib.concatMapStrings perChannel ch}
              # Depth 0 = bypass (no FFT work); equalizer.sh sets it in Karaoke mode.
              { type = ladspa name = spectral_karaoke
                plugin = "${pkgs.ladspa-spectral-karaoke}/lib/ladspa/spectral_karaoke.so"
                label = spectral_karaoke
                control = { "Depth" = 0.0 "Low Cutoff (Hz)" = 150.0 "Air Depth" = 0.20
                            "Transient Protection" = 0.0 "Release (ms)" = 40.0 "Reverb Duck (dB)" = 0.0 } }
              # -1 dB ceiling leaves inter-sample headroom; 0.2 s release avoids audible pumping.
              { type = ladspa name = limiter
                plugin = "${pkgs.ladspaPlugins}/lib/ladspa/fast_lookahead_limiter_1913.so"
                label = fastLookaheadLimiter
                control = { "Input gain (dB)" = 0.0 "Limit (dB)" = -1.0 "Release time (s)" = 0.20 } }
            ]
            links = [
              { output = "inL:Out" input = "delayL:In" }
              { output = "inR:Out" input = "delayR:In" }
              { output = "inL:Out" input = "spectral_karaoke:Input L" }
              { output = "inR:Out" input = "spectral_karaoke:Input R" }
              { output = "delayL:Out" input = "finalL:In 1" }
              { output = "delayR:Out" input = "finalR:In 1" }
              { output = "spectral_karaoke:Output L" input = "finalL:In 2" }
              { output = "spectral_karaoke:Output R" input = "finalR:In 2" }
              { output = "finalL:Out" input = "bass_l:In" }
              { output = "finalR:Out" input = "bass_r:In" }
              ${chainLinks "l"}
              ${chainLinks "r"}
              { output = "hpf_l:Out" input = "limiter:Input 1" }
              { output = "hpf_r:Out" input = "limiter:Input 2" }
            ]
            inputs  = [ "inL:In" "inR:In" ]
            outputs = [ "limiter:Output 1" "limiter:Output 2" ]
          }
          audio.channels = 2
          audio.position = [ FL FR ]
          capture.props = {
            node.name        = "effect_input.eq10"
            media.class      = "Audio/Sink"
            priority.session = 2500
          }
          playback.props = {
            node.name    = "effect_output.eq10"
            node.passive = true
          }
        }
      }
    ]
  '';

  # WebRTC echo-cancellation, noise suppression & AGC on the built-in mic.
  # The capture target is a host fact (user.audio.echoCancelInput); null lets
  # WirePlumber pick the default physical source.
  xdg.configFile."pipewire/pipewire.conf.d/60-echo-cancel.conf".text = ''
    context.modules = [
      {
        name = libpipewire-module-echo-cancel
        args = {
          monitor.mode = true
          capture.props = {
            node.name = "echo_cancel_capture"
            node.passive = true
${lib.optionalString (user.audio.echoCancelInput != null) "            target.object = \"${user.audio.echoCancelInput}\"\n"}          }
          source.props = {
            node.name = "echo_cancel_source"
            node.description = "Clean Microphone (WebRTC Echo-Cancelled & Denoised)"
            media.class = "Audio/Source"
            priority.driver = 2100
            priority.session = 2100
          }
        }
      }
    ]
  '';
  services.playerctld.enable = true;
  # Re-applies the saved equalizer mode whenever PipeWire recreates the graph
  # (restart exits pw-link, systemd restarts this) and when the output device changes.
  systemd.user.services.eq-restore = {
    Unit = {
      Description = "Restore equalizer mode";
      After = [ "pipewire.service" "wireplumber.service" ];
      PartOf = [ "pipewire.service" ];
    };
    Service = {
      ExecStart = "${pkgs.bash}/bin/bash ${config.xdg.configHome}/hypr/scripts/quickshell/music/equalizer.sh watch";
      Environment = [ "PATH=/etc/profiles/per-user/${config.home.username}/bin:/run/current-system/sw/bin" ];
      Restart = "always";
      RestartSec = 1;
    };
    Install.WantedBy = [ "pipewire.service" ];
  };

  systemd.user.services.playerctld = {
    Unit = {
      StartLimitIntervalSec = "60s";
      StartLimitBurst = 3;
    };
    Service = {
      Restart = "on-failure";
      RestartSec = "5s";
    };
  };
}
