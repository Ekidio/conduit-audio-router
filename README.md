# Conduit – Audio Router

**English** · [Magyar](README.hu.md)

Free macOS app by **EKIDIO SOUND** that routes your Mac's sound app by app to several outputs at once, with your own
Audio Unit effects and no virtual driver. macOS 14.5 or later, Apple Silicon. Open source under the MIT license.

**Download:** [Releases](https://github.com/Ekidio/conduit-audio-router/releases/latest) ·
[ekidio.hu/conduit](https://ekidio.hu/conduit/)

The app is signed with a self-made (non-Apple) certificate. If macOS blocks the first launch, open
**System Settings → Privacy & Security** and click **Open Anyway**. On macOS 14 you can also right-click the app and choose **Open**.

![Conduit](docs/screenshot.png)

## Features

- **Routing on a map (ROUTING / MAP):** a coloured line connects each app to its outputs. Drag an app to an output to play
  it only there, SHIFT-drag to add another output, or drag to an empty area to play it everywhere. From the menu, choose
  All Outputs (every known device), All Live Outputs (the ones switched on now), No Output, or any set of devices.
  Nothing switches or reroutes by itself.
- **Apps:** volume (scroll on the app's tile), MUTE and live level. Silent apps keep their routing. To take an app that is
  not running off the list, right-click it and choose Remove App (⌘Z restores its routing).
- **Several outputs at once:** built-in, wired and Bluetooth together. Each device has its own delay (0–1000 ms), level and
  **AU effect chain**. **AUTO SYNC** measures the delays with your Mac's microphone and saves them for each combination of
  outputs. You can rename devices, and remembered devices stay visible when they are not connected.
- **Master:** main volume (the same as the macOS volume), BOOST up to 200%, balance and an AU effect chain. A secondary
  loopback output, such as BlackHole for recording in another app, does not follow the main volume and gets the full level.
- **Your own effects:** there are no built-in effects. Use any AU v2 or v3 plugin, such as the DAWEKI FX Bundle or EKIDIO RACK.
  Plugins see a running host transport, so their meters work too.
- **Presets:** ⌘1…⌘9 or the menu bar panel. Conduit can also start at login, in the menu bar only.
- **Menu bar mini controller:** switch each app's outputs on or off (or ALL), mute, scroll for volume, and switch outputs on or off.
- **Animations:** packets of sound travel along the lines in proportion to each output's total delay (device + added delay),
  so when the outputs are in sync, they arrive together. Auto Sync shows a sonar on the map, and pointing at an app or device highlights its lines.
- **Themes:** Studio, Silver (light grey), Crimson (black and red) and Aurora (glass, northern lights, spectrum and LED meter).
  Open Settings with ⌘, or the gear in the header. The menu bar panel follows the theme.
- **Undo:** ⌘Z / ⇧⌘Z for routing, volume, mute and outputs.
- **Reliability:** restarts after sleep and sample rate changes, and the header warns you if no sound is passing through.

## Build and run

The source code still uses the internal name `SysAU`.

```bash
./build.sh && open build/Conduit.app
```

When you first switch it on, macOS asks for permission to **record system audio**
(System Settings → Privacy & Security → Screen & System Audio Recording).
With ad-hoc signing, it may ask again after every rebuild. To avoid that, use the "SysAU Dev" certificate created by
`setup-signing.sh`, or your own developer certificate: `SIGN_IDENTITY="Apple Development: …" ./build.sh`

The minimum is macOS 14.5 (`Package.swift`, `Info.plist`). `build.sh` writes the real SDK version into the binary (`vtool`);
otherwise macOS 26 and later would run it with the old appearance. Below macOS 15, `SysAUAppLegacy` starts instead, because the
launch and restoration scene settings only exist from 15 on. Not yet tested on macOS 14 and 15.

Release (Developer ID signing, notarization, DMG): `release.sh` (the setup steps are at the top of the script).
Icon: `swift Tools/make_icon.swift && iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns`

Bundle identifier: `hu.ekidio.SysAU` (on first launch it takes over the settings of the old `local.sysau.SysAU`).

## How it works

```
Process taps (original sound muted): tap 0 = everything else, tap 1… = apps
        │
private aggregate device: [main output (clock)] + [other outputs, drift-compensated] + taps ── IOProc
        │
AVAudioEngines (manual realtime rendering):
  0: main mix    – apps set to all outputs: source → AUs → fader → summing bus → master AUs
  1…N: per output: main mix + the apps routed only there → the output's AU chain
        │
per output: (its own engine, or the main mix if it has none) → volume/balance · level → delay ring buffer → device channels
```

- `SystemAudioTap.swift` – `CATapDescription` + `AudioHardwareCreateProcessTap`, aggregate device, IOProc, realtime-safe render core
- `EffectEngine.swift` – AVAudioEngine graphs (main and per output), AU chain, list of installed effects
- `AppModel.swift` – state, device and process monitoring, saving (UserDefaults)
- `PluginWindows.swift` – plugin interfaces (custom view or `AUGenericView`)
- `DesignSystem.swift` – grey tile design: colours, tiles, capsule controls
- `MainWindow.swift` – main window in the style of a studio monitor controller: header (presets), MASTER panel (large volume knob with glowing arcs, balance, BOOST, MUTE, L/R meter, master FX, output, on/off)
- `Mixer.swift` – apps panel (volume, mute, output) and outputs panel (devices on/off, main, delay, level, AU chain, measured sync)
- `SyncMeasure.swift` – measured sync: test tones + microphone recording, arrival detection (energy above the noise floor)
- `StudioStyle.swift` – studio components: panels, chrome knobs, glowing arcs, buttons, level meters, slider
- `Resources/Fonts` – Bebas Neue, Plus Jakarta Sans, JetBrains Mono (OFL; made from the DAWEKI fonts by `Tools/make_fonts.py`)
- `FlowMap.swift` – routing map (apps → devices, animated lines, dragging, disconnected devices)
- `HostTransport.swift` – "always playing" host transport for plugins
- `LoginItem.swift`, `AboutView.swift` – start at login, About window, Presets menu
- `MenuPanel.swift` – menu bar quick panel and mini controller
- `Theme.swift` – themes (colour palettes, background, spectrum), Settings window

For development: `SYSAU_OPEN_PLUGINS=1 build/Conduit.app/Contents/MacOS/Conduit` opens the chain's plugin windows at launch, and
`SYSAU_SHOW_MENU=1` also opens the menu bar panel in its own window. Diagnostic log: `~/Library/Logs/SysAU.log` (and stderr when started from a terminal).

## License

MIT – see [LICENSE](LICENSE). The fonts have their own license (SIL OFL): `Resources/Fonts/licenses/`.
