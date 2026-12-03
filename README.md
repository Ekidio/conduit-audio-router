# SysAU

Ingyenes macOS-app (26+) a rendszerhanghoz – az eqMac, a SoundDesk és a SoundSource egyszerűbb keveréke:

- **Appok:** appenként hangerő, némítás és kimenet (minden kimenet / egy eszköz)
- **Több kimenet egyszerre:** a fő keverék egyszerre szólhat pl. a beépített hangszórón, a fülhallgatón és egy
  Bluetooth hangszórón; eszközönként késleltetés (0–1000 ms), szint és **saját AU effektlánc** (minden hangszóró
  máshogy szól). **MÉRT SYNC:** minden kimenet sorban ad egy rövid zajlöketet, a Mac mikrofonja meghallgatja,
  és ebből állítja be a késleltetéseket (utána a csúszkával finomítható)
- **Master:** fő hangerő (= macOS hangerő), BOOST 200%-ig, balansz, AU effektlánc
- Beépített effekt nincs: bármilyen AU v2/v3 használható (pl. DAWEKI FX Bundle, EKIDIO RACK), presetek, menüsor-panel

![SysAU](docs/screenshot.png)

## Fordítás és futtatás

```bash
./build.sh && open build/SysAU.app
```

Első bekapcsoláskor a macOS engedélyt kér a **rendszerhang-felvételhez**
(Rendszerbeállítások → Adatvédelem és biztonság → Képernyő- és rendszerhang-felvétel).
Ad-hoc aláírásnál minden újrafordítás után újra kérheti; ez saját fejlesztői tanúsítvánnyal megszűnik:
`SIGN_IDENTITY="Apple Development: …" ./build.sh`

## Működés

```
Process tapek (eredeti hang némítva): tap 0 = minden más, tap 1… = appok
        │
privát aggregate eszköz: [fő kimenet (óra)] + [további kimenetek, drift-kompenzálva] + tapek ── IOProc
        │
AVAudioEngine-ek (manuális realtime render):
  0: fő keverék   – a „minden kimenet” appok: forrás → AU-k → fader → gyűjtősín → master AU-k
  1…N: kimenetenként: fő keverék + a csak oda irányított appok → a kimenet AU lánca
        │
kimenetenként: (saját engine, vagy ha nincs, a fő keverék) → hangerő/balansz · szint → késleltető gyűrűpuffer → az eszköz csatornái
```

- `SystemAudioTap.swift` – `CATapDescription` + `AudioHardwareCreateProcessTap`, aggregate eszköz, IOProc, RT-biztos render mag
- `EffectEngine.swift` – AVAudioEngine graphok (fő + kimenetenkénti), AU lánc, telepített effektek listája
- `AppModel.swift` – állapot, eszköz/processz figyelés, mentés (UserDefaults)
- `PluginWindows.swift` – plugin felületek (saját nézet vagy `AUGenericView`)
- `DesignSystem.swift` – szürke csempés dizájn: színek, csempék, kapszula-vezérlők
- `MainWindow.swift` – fő ablak stúdiós monitor-kontroller stílusban: fejléc (presetek), MASTER panel (nagy hangerőgomb fénylő ívekkel, balansz, BOOST, MUTE, L/R mérő, master FX, kimenet, be/ki)
- `Mixer.swift` – ALKALMAZÁSOK panel (hangerő, némítás, kimenet) és KIMENETEK panel (eszközök be/ki, fő, késleltetés, szint, AU lánc, MÉRT SYNC)
- `SyncMeasure.swift` – mért szinkron: teszt-hangok + mikrofonfelvétel, beérkezés-keresés (zajszint fölötti energia)
- `StudioStyle.swift` – a stúdiós komponensek: panelek, krómgombok, fénylő ívek, gombok, szintmérők, csúszka
- `Resources/Fonts` – Bebas Neue, Plus Jakarta Sans, JetBrains Mono (OFL; `Tools/make_fonts.py` készíti a DAWEKI betűiből)
- `MenuPanel.swift` – menüsor gyorspanel

Fejlesztéshez: `SYSAU_OPEN_PLUGINS=1 build/SysAU.app/Contents/MacOS/SysAU` induláskor megnyitja a lánc
plugin-ablakait. Diagnosztikai napló: `~/Library/Logs/SysAU.log` (és terminálból indítva stderr).
