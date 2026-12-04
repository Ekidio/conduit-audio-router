# Ötlet: app → app hang (SysAU Receive AU plugin)

**Állapot:** félretéve (2026-12-04), a SysAU finomítása az elsődleges.

## A cél
Egy app hangja (pl. Chrome / YouTube) közvetlenül egy DAW sávjára kerüljön (Logic, REAPER, Ableton…).

## Megfontolt utak
- **BlackHole (már most is megy):** Chrome → BlackHole a térképen, a DAW bemenete a BlackHole. Hátránya: egy közös sztereó csatorna, külső driver.
- **A – saját virtuális eszköz („SysAU Bus”, 16 csatorna):** Core Audio driver (AudioServerPlugIn), minden appal működik (OBS, Zoom is), de a telepítéséhez rendszergazdai jelszó és telepítőcsomag kell. A legnagyobb munka.
- **B – AU fogadó plugin („SysAU Receive”, EKIDIO SOUND):** a DAW sávján fut, kiválasztható benne az app. Nincs driver. **Ez tetszett.**

## A B terve
1. **Átvitel:** a SysAU minden app hangját (a tap után) appokként egy körpufferbe írja egy közös memóriaterületen (~1 s sztereó, név, mintavételi frekvencia, életjel). A plugin olvassa, zár és memóriafoglalás nélkül.
   - Kockázat: a Logic a pluginokat külön, sandboxolt folyamatban futtatja (AUHostingServiceXPC), ezért POSIX shm helyett lehet, hogy egy közös fájl kell (pl. `/Users/Shared/SysAU/`).
2. **Órajel-kiegyenlítés:** a plugin ~20 ms tartalékkal olvas, a puffer telítettségét figyelve finom átmintavételezéssel (néhány tized ezrelék) tartja állandóan; a 44,1 / 48 kHz különbséget is ez kezeli. Ha a SysAU nem fut: csend és „SysAU not running”.
3. **Plugin felület:** az appok listája ikonnal és szintmérővel, GAIN, MODE (Replace / Mix), állapot (kapcsolat, késés, korrekció). A választott app a projektben mentődik (app kulcs alapján).
   - Logic: Aux sáv első helyére (az Aux mindig fut), felvétel buszon át. REAPER: bármelyik sáv, élesítve vagy monitorozással.
4. **SysAU térkép:** lila „DAW” csomópont; ha egy plugin épp olvas egy appot, lila vonal a DAW nevével (a plugin életjellel jelez vissza).
5. **Lépések:** próba-plugin (shm / fájl elérése Logicban és REAPER-ben) → SysAU oldali író → plugin hangmotor + csúszásteszt (szimulált órajel-eltérés, 1 óra) → felület → térkép → build/aláírás/telepítés (`~/Library/Audio/Plug-Ins/Components`). Helye: `Plugin/` mappa a SysAU repóban, saját C++/Obj-C++ kód (a DAWEKI fájljaihoz nem nyúlunk).

## Önálló (SysAU nélküli) változat
- A process tap-hez az appnak (itt a DAW-nak) kellene `NSAudioCaptureUsageDescription` az Info.plist-ben; **sem a Logic Pro, sem a REAPER nem tartalmazza** (2026-12-04, ellenőrizve) → pluginból valószínűleg nem megy.
- **ScreenCaptureKit** (mint az OBS) működhet: nem kell Info.plist kulcs, de a DAW-nak kell a „Képernyő- és rendszerhang-felvétel” engedély, látszik a felvétel-jelző, és a macOS időnként újra rákérdez.
- Javasolt: **hibrid** – ha a SysAU fut, tőle kapja a hangot; ha nem, önállóan ScreenCaptureKittel. Így külön termékként is kiadható.

## Nyitott kérdések (még nem döntöttük el)
- Rendben van-e, hogy a hang egy közös mappában lévő fájlon megy át (más programok is olvashatják)?
- A DAW-ba menő hangra hasson-e a SysAU-beli app-hangerő és MUTE, vagy mindig a tiszta hang menjen?
- Működik-e a ScreenCaptureKit a Logic plugin-folyamatából (AUHostingServiceXPC) és a REAPER-ben? → a próba-plugin dönti el.
