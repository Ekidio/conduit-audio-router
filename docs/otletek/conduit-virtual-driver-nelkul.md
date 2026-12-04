# Conduit Virtual (bemenet más appoknak) – driver nélkül NEM megy

2026-12-05-én kipróbálva és kivéve (macOS 27.2.1, Apple Silicon). Ha újra előkerül, **saját HAL audio plugin
(AudioServerPlugIn, mint a BlackHole/Loopback)** kell, nem process tap.

## Amit kipróbáltunk
Nyilvános aggregate eszköz (`kAudioAggregateDeviceIsPrivateKey: false`) egy nyilvános process tappel
(`CATapDescription.isPrivate = false`). A rendszer bemenetként látja, más processz olvassa, a kiválasztott appok
hangja átjön – **elsőre**.

## Ami miatt használhatatlan
- **Ha egy app az utolsó IOProc-ját is lezárja az eszközön, ugyanabban a processzben minden további kapcsolat
  csendet kap erről az eszközpéldányról.** Már egy el sem indított „próba” megnyitás-bezárás is elég – a Logic
  (és szinte minden hangos app) induláskor pont így tesz, ezért a Logic szintjelzője nem mozdult, miközben egy másik
  processz ugyanabban a pillanatban kapta a hangot.
- Nem segített: tap csere, TapList / Composition újraírása, mintavételi frekvencia váltása (futás közben sem),
  TapAutoStart ki, aldevice nélkül, drift compensation ki, stacked, clock device, deviceUID-hoz kötött tap, mono,
  „keeper” IOProc másik processzben. Csak egy új eszközpéldány (új AudioObjectID) gyógyítja – de az új ID alól a
  már kiválasztó appok kicsúsznak (`!dev`).
- Tapes aggregate egy másik aggregate-be ágyazva 0 bemeneti csatornát ad (Logic eltérő be/kimenetnél így tenne).
- A nyilvános aggregate túléli a létrehozóját (összeomlás után ott marad).
- Kilépéskor ha előbb a Conduit privát motorja, utána a nyilvános eszköz szűnt meg, a nyitott Audio MIDI Setup
  összeomlott (`NSArray insertObject nil` egy HALPropertyListener blokkban); fordított sorrendben nem.

## Addig is
Más app felé a BlackHole (vagy hasonló) virtuális eszköz a megoldás: a Conduit térképén az appot a BlackHole
kimenetre kötni, a felvevő appban a BlackHole a bemenet.
