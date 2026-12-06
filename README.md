# Conduit – Audio Router

**EKIDIO SOUND** · ingyenes macOS-app (14.5+, Apple Silicon) a rendszerhanghoz. (A forráskód belső neve továbbra is `SysAU`.)

*Free macOS app that routes your Mac's sound app by app to several outputs at once, with your own Audio Unit effects
and no virtual driver. Open source under the MIT license.*

**Letöltés / Download:** [Releases](https://github.com/Ekidio/conduit-audio-router/releases/latest) ·
[ekidio.hu/conduit](https://ekidio.hu/conduit/). Az app saját (nem Apple) tanúsítvánnyal van aláírva: első indításkor
jobb klikk → Megnyitás, vagy Rendszerbeállítások → Adatvédelem és biztonság → „Megnyitás mégis”.

- **Útválasztás térképen (ROUTING / MAP):** minden app színes vonallal kötődik a kimenetekhez; húzással
  „csak ide”, SHIFT + húzással még egy kimenet, üres helyre „mindenhol”. Menüből: All Outputs (minden ismert eszköz),
  All Live Outputs (a most bekapcsoltak), No Output, vagy tetszőleges eszközök. Semmi nem kapcsol/köt át magától.
- **Appok:** hangerő (görgetés a kockán), MUTE, élő szint; a hallgató appok bekötése megmarad;
  a nem futó app jobb klikk → Remove App-pal levehető (⌘Z visszahozza a bekötését)
- **Több kimenet egyszerre:** beépített, vezetékes és Bluetooth együtt; eszközönként késleltetés (0–1000 ms), szint és
  **saját AU effektlánc**. **AUTO SYNC:** a Mac mikrofonjával méri a késéseket; a késések kimenet-kombinációnként
  mentődnek. Eszközök átnevezhetők; a nem csatlakoztatott (emlékezetben lévő) eszközök is látszanak.
- **Master:** fő hangerő (= macOS hangerő), BOOST 200%-ig, balansz, AU effektlánc
  (a loopback mellékkimenet – pl. BlackHole, más appok felvételéhez – nem követi a fő hangerőt, teljes szinten kapja)
- Beépített effekt nincs: bármilyen AU v2/v3 használható (pl. DAWEKI FX Bundle, EKIDIO RACK); a pluginok futó
  lejátszást látnak (host transport), így a mérőik is mérnek
- Presetek (⌘1…⌘9, menüsor-panel), indítás bejelentkezéskor (csak menüsor), About panel
- **Animációk:** a vonalakon hangcsomagok mennek, a kimenet teljes késésével (eszköz + késleltetés) arányos idő alatt
  érnek oda – szinkronban egyszerre érkeznek; Auto Sync közben szonár a térképen; bekapcsoláskor „rack-indulás”;
  rámutatásra egy app / eszköz vonalai kiemelve
- **Menüsoros mini kezelő:** appok kimenet-gombokkal (be/ki, ALL), némítás, görgetéssel hangerő; kimenetek be/ki
- **Témák (Settings, ⌘, vagy a fejléc fogaskereke):** Studio, Silver (világosszürke), Crimson (fekete-piros), Aurora (üveges, északi fény,
  spektrum, LED-mérő); a menüsoros panel is követi, váltáskor azonnal átvált
- **Visszavonás:** ⌘Z / ⇧⌘Z a bekötésekre, hangerőre, némításra, kimenetekre
- **Megbízhatóság:** ébredés és mintavételi frekvencia váltás után újraindul; ha nem megy át hang, a fejléc jelez

![Conduit](docs/screenshot.png)

## Fordítás és futtatás

```bash
./build.sh && open build/Conduit.app
```

Első bekapcsoláskor a macOS engedélyt kér a **rendszerhang-felvételhez**
(Rendszerbeállítások → Adatvédelem és biztonság → Képernyő- és rendszerhang-felvétel).
Ad-hoc aláírásnál minden újrafordítás után újra kérheti; ez a `setup-signing.sh` által készített „SysAU Dev”
tanúsítvánnyal vagy saját fejlesztői tanúsítvánnyal megszűnik: `SIGN_IDENTITY="Apple Development: …" ./build.sh`

Minimum macOS 14.5 (`Package.swift`, `Info.plist`). A `build.sh` a binárisba a valódi SDK-verziót írja (`vtool`),
különben a macOS 26+ régi megjelenéssel futtatná. A 15 alatti rendszeren a `SysAUAppLegacy` indul (a launch/restoration
jelenet-beállítások csak 15-től léteznek). macOS 14/15 alatt még nincs kipróbálva.

Kiadás (Developer ID aláírás, notarizálás, DMG): `release.sh` (a beállítás lépései a script elején).
Ikon: `swift Tools/make_icon.swift && iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns`

Azonosító: `hu.ekidio.SysAU` (a régi `local.sysau.SysAU` beállításait első induláskor átveszi).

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
- `FlowMap.swift` – útválasztási térkép (appok → eszközök, animált vonalak, húzás, nem csatlakoztatott eszközök)
- `HostTransport.swift` – „mindig lejátszás” host transport a pluginoknak
- `LoginItem.swift`, `AboutView.swift` – indítás bejelentkezéskor, About ablak, Presets menü
- `MenuPanel.swift` – menüsor gyorspanel és mini kezelő
- `Theme.swift` – témák (színpaletták, háttér, spektrum), Settings ablak

Fejlesztéshez: `SYSAU_OPEN_PLUGINS=1 build/Conduit.app/Contents/MacOS/Conduit` induláskor megnyitja a lánc
plugin-ablakait; `SYSAU_SHOW_MENU=1` a menüsoros panelt külön ablakban is megnyitja. Diagnosztikai napló: `~/Library/Logs/SysAU.log` (és terminálból indítva stderr).

## Licenc

MIT – lásd a [LICENSE](LICENSE) fájlt. A betűtípusok saját licence (SIL OFL): `Resources/Fonts/licenses/`.
