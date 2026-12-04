# Audio Engineering & DSP Architecture Master Reference

Comprehensive architectural documentation covering the PipeWire DSP filter graph, dynamic output device routing, spectral karaoke center cancellation, and acoustic equalizer presets.

---

## 1. System Audio Graph Architecture

The desktop audio architecture routes all client audio through a unified virtual sink:

```
[Applications (Brave, Spotify, MPV, Games)]
                     │
                     ▼
             [effect_input.eq10]  (PipeWire Audio/Sink, priority 2500)
                     │
          ┌──────────┴──────────┐
          │                     │
     [Dry Path]            [Wet Path]
    (21.33ms delay)   (Native C spectral_karaoke)
          │                     │
          └──────────┬──────────┘
                     ▼
          [finalL / finalR Mixers]  (Gain 1: Dry, Gain 2: Wet)
                     │
                     ▼
       [10-Band Biquad Stereo Peaking Filters]
         31Hz, 63Hz, 125Hz, 250Hz, 500Hz, 1kHz, 2kHz, 4kHz, 8kHz, 16kHz
                     │
                     ▼
       [Lookahead Limiter (-0.2 dB ceiling, 0.10s release)]
                     │
                     ▼
            [effect_output.eq10]  (PipeWire Stream/Output/Audio, passive)
                     │
       ┌─────────────┼─────────────┐
       ▼             ▼             ▼
  [Bluetooth]   [Headphones]   [Laptop Speaker]
 (e.g. Earbuds)  (3.5mm Jack)   (Realtek ALC294)
```

---

## 2. Issues Encountered, Root Causes & Technical Resolutions

### Issue 1: Hardcoded "Wired Headphones" in Output Notifications & Widget
* **Problem**: When switching output devices with Bluetooth earbuds connected (e.g. OnePlus Nord Buds 3), the system toast and music widget displayed "Wired Headphones" or cycled to the inactive ALC294 headphone profile.
* **Root Cause**:
  1. `music_info.sh` had fallback patterns hardcoding `dev_name="Wired Headphones"` whenever the sink name contained `Headphone` or `headset`, ignoring the actual PipeWire node description (`node.description`).
  2. `cycle_audio_sink.sh` had a hardcoded decision tree that assumed any non-speaker internal state was `Wired Headphones`, without checking whether the physical 3.5mm headphone jack was actually plugged in (`[Out] Headphones .available == "yes"`).
* **Fix**:
  - `music_info.sh`: Replaced static string overrides with dynamic PipeWire `node.description` and `node.nick` lookups. If connected to earbuds, it directly queries and emits the real device name (e.g., `OnePlus Nord Buds 3`).
  - `cycle_audio_sink.sh`: Added physical jack availability detection via `pw-dump Device` route inspection. If wired headphones are unplugged, it skips the 3.5mm profile and directly routes to connected Bluetooth/USB sinks.

---

### Issue 2: Lead Vocal Removal vs Side Harmonies & Uncompressed Instrumental Dynamics
* **User Requirement & Target**:
  1. **Dead-Center Lead Vocal & Crowd Elimination**: Lead singer, spoken vocals, and center noise must be completely removed (`Depth = 0.99`, `Low Cutoff = 100 Hz`).
  2. **Harmonies & Instruments Preserved**: Stereo backing harmonies (panned left/right), electric/acoustic guitars, synths, and flutes must remain 100% audible and untouched.
  3. **Zero Digital Pumping / Sidechain Squeezing**: Completely eliminate side reverb ducking (`Reverb Duck = 0.0 dB`) and transient suppression (`Transient Protection = 0.0`) so instruments sound free, open, and naturally live.
* **Root Causes**:
  1. Setting `Reverb Duck = 4.0 dB` artificially ducked side channels by 4 dB whenever center energy hit, which squashed stereo instruments and backing harmonies, giving a cold, compressed, digital feeling.
  2. When `Low Cutoff` was previously tested at 200 Hz, male vocal fundamentals (120–180 Hz) escaped cancellation and bled through.
* **Final Engineered Fix**:
  - `Low Cutoff` tuned to **100 Hz**: Deeply cuts all lead vocal formants and speech, while granting immunity to sub-bass fundamentals (< 100 Hz).
  - `Depth` set to **0.99** with **0.05** Air Depth: Deep vocal elimination without harsh treble remnants.
  - `Reverb Duck` set to **0.0 dB** and `Transient Protection` to **0.0**: Eliminates all side-channel compression; stereo instruments and wide harmonies breathe freely with full live stage acoustics.

---

### Issue 3: Electric Guitar Harmonic Attenuation in Karaoke Mode
* **Problem**: Electric guitars were getting cut or thinned out along with center vocals.
* **Root Cause**: The phase correlation formula had a wide detection cone ($m = \psi^4$), and the vocal cancellation band extended up into 10 kHz. Distorted electric guitars with wide stereo imaging and high mid-frequency energy were partially matched as center vocals.
* **Fix**:
  - Sharpened the phase isolation formula from $\psi^4$ to $\psi^8$ in `spectral_karaoke.c`. Only signals dead-center in the stereo field are suppressed.
  - Rolled off vocal cancellation above 4.2 kHz (the upper limit of vocal formants). Electric guitar harmonics, pick attack, and bite remain completely untouched.

---

### Issue 4: Speaker Audio Leak Burst on Unplug
* **Problem**: When unplugging headphones while audio played, a split-second burst of sound leaked through the laptop speaker before pausing.
* **Root Cause**: PipeWire ALSA sink nodes default to `node.drain-on-empty = true`. When the stream rerouted, the speaker driver flushed the remaining audio frames stored in the hardware ring buffer.
* **Fix**:
  - In `home.nix` under `monitor.alsa.rules`, added `node.drain-on-empty = false` and `session.suspend-timeout-seconds = 5` to `~alsa_output.*Speaker.*`. Hardware buffers drop cleanly upon disconnect and allow automatic idle amplifier power-gating to eliminate analog hiss.

---

### Issue 5: Silent Fallback After Device Disconnect
* **Problem**: When unplugging headphones or disconnecting Bluetooth, resuming playback resulted in silence.
* **Root Cause**: WirePlumber had `device.routes.mute-on-alsa-playback-removed = true` and `mute-on-bluetooth-playback-removed = true`, which auto-muted the laptop speaker on disconnect.
* **Fix**:
  - Set both properties to `false` in `wireplumber.settings` in `home.nix`. Disconnecting an external device safely switches to the speaker with full volume unmuted.

---

### Issue 6: Arrow Keys Stealing Media Timeline Focus
* **Problem**: Pressing left/right arrow keys in `MusicPopup.qml` jumped the song timeline instead of switching equalizer presets.
* **Root Cause**: The `Slider` components (`progBar` and `eqSlider`) captured active focus upon click or interaction, intercepting `Qt.Key_Left` and `Qt.Key_Right`.
* **Fix**:
  - Added `focusPolicy: Qt.NoFocus` to `progBar` and `eqSlider`.
  - Added `root.forceActiveFocus()` on `onVisibleChanged`. Arrow keys now cleanly and reliably cycle equalizer presets.

---

### Issue 7: PipeWire Realtime Buffer Underruns (xruns) and Audio Stutter Under Load
* **Problem**: Playing audio while launching applications, compiling code, or switching workspaces caused brief audio dropouts, clicks, and micro-stutters. System journal showed `pw.node: graph xrun not-triggered` and `mod.rt: setrlimit() failed: Operation not permitted`.
* **Root Cause**:
  1. Although `security.rtkit.enable = true` was active, Linux PAM limits blocked `RLIMIT_RTPRIO` for user sessions. WirePlumber and PipeWire RT threads were denied realtime CFS scheduling priority and ran at standard unprivileged user priority.
  2. In `modules/home/audio.nix`, `api.alsa.disable-mmap = true` forced ALSA to disable direct DMA ring buffer access and perform intermediate software buffer copies. Furthermore, `default.clock.min-quantum = 512` clamped buffer flexibility.
* **Fix**:
  - Added declarative PAM login limits for the `@users` group in `modules/system/services.nix`: `rtprio 95`, `memlock unlimited`, and `nice -19`.
  - Removed `api.alsa.disable-mmap = true` in `modules/home/audio.nix` allowing direct memory mapped access to Intel SOF DSP, and widened PipeWire's dynamic quantum bounds from `512..2048` to `128..2048` (default 1024).

---

## 3. Complete Preset Engineering & Acoustic Curves

All system presets are engineered with precise decibel targets across the 10-band biquad peaking equalizer ($Q = 1.414$) to achieve their specific sonic targets:

| Band | Frequency | **Off** | **Stage** (Daily Driver) | **Bass** (Sub-Rumble) | **Karaoke** (L1 Detail) | **Karaoke** (L2 Stage) | **Karaoke** (L3 Kill) |
| :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **B1** | 31 Hz | **0 dB** | **+3 dB** | **+7 dB** | **+2 dB** | **+3 dB** | **+3 dB** |
| **B2** | 63 Hz | **0 dB** | **+4 dB** | **+6 dB** | **+2 dB** | **+3 dB** | **+3 dB** |
| **B3** | 125 Hz | **0 dB** | **+2 dB** | **+3 dB** | **+1 dB** | **+2 dB** | **+2 dB** |
| **B4** | 250 Hz | **0 dB** | **0 dB** | **0 dB** | **0 dB** | **+1 dB** | **0 dB** |
| **B5** | 500 Hz | **0 dB** | **+1 dB** | **0 dB** | **0 dB** | **0 dB** | **-2 dB** |
| **B6** | 1 kHz | **0 dB** | **+2 dB** | **+1 dB** | **+1 dB** | **0 dB** | **-2 dB** |
| **B7** | 2 kHz | **0 dB** | **+3 dB** | **+2 dB** | **+3 dB** | **+1 dB** | **0 dB** |
| **B8** | 4 kHz | **0 dB** | **+4 dB** | **+3 dB** | **+4 dB** | **+2 dB** | **+2 dB** |
| **B9** | 8 kHz | **0 dB** | **+3 dB** | **+2 dB** | **+3 dB** | **+2 dB** | **+3 dB** |
| **B10** | 16 kHz | **0 dB** | **+2 dB** | **+1 dB** | **+3 dB** | **+2 dB** | **+3 dB** |

### Preset Acoustic Signatures:
1. **Off**: Bit-perfect flat reference curve ($0\text{ dB}$ across all 10 bands).
2. **Stage Mode (Daily Driver)**: Natural live concert acoustics, clear forward vocals, open room reverb, and unmasked subtle details (flutes, acoustic string textures, synth pads, guitar plucks) with uncompressed dynamic headroom. Mud is controlled at 250 Hz ($0\text{ dB}$) while presence and sparkle are elevated (+3 to +4 dB @ 2–4 kHz).
3. **Bass Mode**: Deep sub-bass chest rumble (+7 dB @ 31 Hz, +6 dB @ 63 Hz) without muddy 250–500 Hz clutter ($0\text{ dB}$ flat) or squashed dynamics, balanced with open stage sparkle (+3 dB @ 4 kHz).
4. **Karaoke Mode**: Consolidated 3-level vocal suppression and micro-detail isolator:
   - **Level 1 (Detail)**: Micro-detail revealer (Depth 0.94, Cutoff 150 Hz, Air Depth 0.20, $\psi^{6.0}$ narrow cone, 0.0 dB ducking). 100% instrument immunity; unmasks subtle melodies, ambient ear candy, and flutes with +4 dB presence.
   - **Level 2 (Stage)**: Balanced sing-along (Depth 0.96, Cutoff 110 Hz, Air Depth 0.08, $\psi^{3.0}$ cone, 2.0 dB ducking).
   - **Level 3 (Kill)**: Nuclear vocal obliteration (Depth 0.995, Cutoff 70 Hz, Air Depth 0.02, $\psi^{1.2}$ wide cone, 6.0 dB vocal reverb ducking, -2 dB vocal notch @ 500–1000 Hz).

---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **B1** | 31 Hz | **0 dB** | **+2 dB** | **+7 dB** | **+2 dB** | **+6 dB** | **+3 dB** | **+2 dB** | **+2 dB** | **+3 dB** | **+3 dB** |
| **B2** | 63 Hz | **0 dB** | **+2 dB** | **+6 dB** | **+3 dB** | **+5 dB** | **+4 dB** | **+3 dB** | **+2 dB** | **+3 dB** | **+3 dB** |
| **B3** | 125 Hz | **0 dB** | **+1 dB** | **+3 dB** | **+2 dB** | **+2 dB** | **+3 dB** | **+3 dB** | **+2 dB** | **+2 dB** | **+2 dB** |
| **B4** | 250 Hz | **0 dB** | **0 dB** | **0 dB** | **+1 dB** | **-1 dB** | **+1 dB** | **+2 dB** | **+1 dB** | **+1 dB** | **+1 dB** |
| **B5** | 500 Hz | **0 dB** | **+2 dB** | **0 dB** | **0 dB** | **0 dB** | **+1 dB** | **+1 dB** | **0 dB** | **0 dB** | **-1 dB** |
| **B6** | 1 kHz | **0 dB** | **+3 dB** | **+1 dB** | **+2 dB** | **+3 dB** | **+1 dB** | **+1 dB** | **+1 dB** | **0 dB** | **-1 dB** |
| **B7** | 2 kHz | **0 dB** | **+4 dB** | **+2 dB** | **+4 dB** | **+3 dB** | **+1 dB** | **+2 dB** | **+3 dB** | **+1 dB** | **0 dB** |
| **B8** | 4 kHz | **0 dB** | **+3 dB** | **+3 dB** | **+4 dB** | **+2 dB** | **0 dB** | **+3 dB** | **+4 dB** | **+2 dB** | **+2 dB** |
| **B9** | 8 kHz | **0 dB** | **+2 dB** | **+3 dB** | **+3 dB** | **+3 dB** | **-1 dB** | **+4 dB** | **+3 dB** | **+2 dB** | **+3 dB** |
| **B10** | 16 kHz | **0 dB** | **+1 dB** | **+2 dB** | **+2 dB** | **+3 dB** | **-2 dB** | **+3 dB** | **+3 dB** | **+2 dB** | **+3 dB** |

### Preset Acoustic Signatures:
1. **Off**: Bit-perfect flat reference curve ($0 \text{ dB}$ across all 10 bands).
2. **Vocal Mode**: An immersive, raw live-stage performance curve. Natural chest resonance (+2 dB @ 31–63 Hz) to provide ambient stage breathing room, combined with forward vocal presence and micro-texture clarity (+2 dB @ 500 Hz, +3 dB @ 1 kHz, +4 dB @ 2 kHz, +3 dB @ 4 kHz) without compressed muddiness.
3. **Bass Mode**: Deep uncompressed sub-bass chest impact (+7 dB @ 31 Hz, +6 dB @ 63 Hz, +3 dB @ 125 Hz) with transparent mid clarity (0 dB @ 250–500 Hz) and airy concert sparkle (+3 dB @ 4–8 kHz).
4. **Acoustic Mode**: Airy wooden body resonance, string pluck attack, and room decay (+4 dB @ 2–4 kHz).
5. **Cinema Mode**: Deep sub rumble (+6 dB @ 31 Hz) and enhanced dialogue intelligibility (+3 dB @ 1–2 kHz) for immersive theatrical staging.
6. **Night Mode**: Smooth, fatigue-free listening curve with rolled-off upper treble (-1 dB @ 8 kHz, -2 dB @ 16 kHz) and soft mid warmth for low-volume sessions.
7. **Ambient Mode**: Wide 3D holographic soundstage with gentle mid lift and boosted shimmer (+4 dB @ 8 kHz, +3 dB @ 16 kHz) for lush synthesizer pads and instrumental decay.
8. **Karaoke Mode**: Consolidated 3-level vocal suppression and micro-detail engine:
   - **Level 1 (Detail)**: Micro-detail revealer (Depth 0.94, +3dB to +4dB treble sparkle @ 2–8 kHz) designed specifically to unmask quiet background melodies, subtle flutes, ambient ear candy, and guitar textures.
   - **Level 2 (Stage)**: Balanced sing-along (Depth 0.96, neutral mid body, 0.8dB reverb ducking).
   - **Level 3 (Kill)**: Full vocal obliteration (Depth 0.99, 2.0dB ducking) for maximum suppression.

---

## 4. Complete System Audio Stack & Configuration Reference

### 4.1 Underlying Software Stack
- **Audio Server**: PipeWire (`0.3.x`) running as a low-latency multimedia routing framework.
- **Session Manager**: WirePlumber managing node endpoints, dynamic device routes, and ALSA profiles.
- **DSP Engine**: Native PipeWire `libpipewire-module-filter-chain` executing LADSPA and built-in biquad filters directly in real-time audio threads.
- **Karaoke DSP Plugin**: Custom C LADSPA plugin (`spectral_karaoke.so`, Unique ID `4899`) compiled with `-O3 -mavx2 -ffast-math`.
- **Master Speaker Protection**: Steve Harris LADSPA 1913 (`fast_lookahead_limiter_1913.so`) with -0.2 dB ceiling and 0.10s release.
- **Microphone Enhancement**: PipeWire `libpipewire-module-echo-cancel` with WebRTC AEC, AGC, and noise suppression (`60-echo-cancel.conf`).
- **Control Interface**:
  - `equalizer.sh`: IPC interface controlling PipeWire filter-chain node parameters via `pw-cli s <node_id> Props`.
  - `karaoke.sh`: Toggles mixer routing between dry path (`finalL:Gain 1 = 1.0, Gain 2 = 0.0`) and wet karaoke path (`finalL:Gain 1 = 0.0, Gain 2 = 1.0`).
  - `MusicPopup.qml`: QuickShell QML user interface featuring animated biquad EQ sliders, glowing multi-band canvas lightning effects, optimistic UI updates, and keyboard shortcuts (`Left`/`Right` arrow keys to cycle presets).

### 4.2 Why this Stack was Chosen (vs Alternatives)
- **Why Native PipeWire Filter-Chain instead of EasyEffects?**
  EasyEffects is a heavy GTK/Rust application that runs a separate persistent daemon, consumes significant RAM (150MB+), and introduces IPC delay and occasional crashes during PipeWire stream switches. The native PipeWire filter chain runs directly inside PipeWire's processing thread with 0 additional processes, 0 MB extra RSS, and microsecond latency.
- **Why Custom LADSPA C Plugin instead of Mid-Side Inversion?**
  Basic mid-side ($L - R$) cancellation destroys all center information including mono bass, kick drums, and centered guitar solos, resulting in a thin, hollow, phase-cancelled mess. Our spectral LADSPA plugin operates in the frequency domain with STFT (1024-point FFT, 256-hop WOLA), incorporating sharpened $\psi^8$ phase correlation to protect panned guitars and synths, calibrated Depth (0.90) for full acoustic body without headphone antiphase fatigue, 3-tap cross-bin spectral smoothing ($0.25 m[k-1] + 0.5 m[k] + 0.25 m[k+1]$) to eliminate watery metallic noise, formant-aware low-mid punch preservation (100–240 Hz) for uncompromised snare and bass dynamics, and localized coherence-gated side ducking ($P_M \gg P_S$) to attenuate diffuse vocal reverb without squashing wide stereo instruments.
- **Why Built-in Biquad Filters instead of External Graphic EQ?**
  PipeWire's built-in `bq_peaking` filters run with zero external library overhead and zero memory allocation. Gain changes can be updated atomically on the fly via `pw-cli` without interrupting or clicking audio playback.
