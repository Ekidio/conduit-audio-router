#!/bin/zsh
# Egyszeri beállítás: saját aláíró tanúsítvány ("SysAU Dev") egy külön kulcskarikában.
# Így az app aláírása minden fordításnál ugyanaz marad, és a macOS megjegyzi a
# rendszerhang-felvételi engedélyt (ad-hoc aláírásnál minden build "új appnak" számít).
#
# Létrehozza:
#   ~/Library/Keychains/sysau-dev.keychain-db   – a kulcskarika (felveszi a keresési listára)
#   ~/.config/sysau/keychain-pass                – a kulcskarika jelszava (csak a build.sh használja)
set -euo pipefail

NAME="SysAU Dev"
KC="$HOME/Library/Keychains/sysau-dev.keychain-db"
CONF_DIR="$HOME/.config/sysau"
PASS_FILE="$CONF_DIR/keychain-pass"

if [[ -f "$KC" ]] && security find-identity -p codesigning "$KC" | grep -q "$NAME"; then
    echo "Már beállítva: \"$NAME\" ($KC)"
    exit 0
fi

mkdir -p "$CONF_DIR"
chmod 700 "$CONF_DIR"
if [[ ! -f "$PASS_FILE" ]]; then
    openssl rand -hex 24 > "$PASS_FILE"
    chmod 600 "$PASS_FILE"
fi
KC_PASS=$(cat "$PASS_FILE")

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/cert.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
EOF

openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -config "$TMP/cert.cnf" 2>/dev/null
P12_PASS=$(openssl rand -hex 12)
openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "$NAME" \
    -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1 \
    -passout "pass:$P12_PASS" -out "$TMP/id.p12"

[[ -f "$KC" ]] || security create-keychain -p "$KC_PASS" "$KC"
security set-keychain-settings "$KC"            # ne zárjon le magától
security unlock-keychain -p "$KC_PASS" "$KC"
security import "$TMP/id.p12" -k "$KC" -P "$P12_PASS" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KC_PASS" "$KC" >/dev/null

# felvétel a felhasználói kulcskarika-keresési listára (a meglévők megtartásával)
EXISTING=(${(f)"$(security list-keychains -d user | sed -e 's/^ *"//' -e 's/"$//')"})
if [[ ${EXISTING[(Ie)$KC]} -eq 0 ]]; then
    security list-keychains -d user -s "${EXISTING[@]}" "$KC"
fi

echo "Kész: \"$NAME\" tanúsítvány a $KC kulcskarikában."
