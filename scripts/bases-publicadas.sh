#!/bin/zsh
# Vuelve a escribir las bases de las versiones publicadas (revisión externa del 10-dic, 3.ª captura) con el código de
# cada una, sacado de git: Packages/ChirograKit/Tests/BasesPublicadas/<versión>/. Las migra y compara
# `PublishedStoresTests` (en cada `swift test`). Solo hace falta correrlo para añadir otra versión publicada (sumarla a
# VERSIONES y a `PublishedStoresTests.versions`): las de antes no cambian.
#
#   zsh scripts/bases-publicadas.sh            # todas
#   zsh scripts/bases-publicadas.sh 1.4.0-74   # una
#
# Tarda unos minutos por versión (compila el paquete de esa versión). Hace falta sqlite3 (viene con macOS).
set -euo pipefail
cd "$(dirname "$0")/.."
RAIZ=$PWD
DESTINO=$RAIZ/Packages/ChirograKit/Tests/BasesPublicadas
TRABAJO=${TMPDIR:-/tmp}/chirogra-bases-publicadas
GENERADOR=$RAIZ/scripts/bases-publicadas/GenerarBasePublicada.swift

# versión-build  commit  banderas (CON_APARATO: la versión apunta el aparato en la bitácora)
VERSIONES=(
  "1.0.1-15 c214680 -"
  "1.3.0-64 2c05bbf CON_APARATO"
  "1.4.0-74 611c0a2 CON_APARATO"
)

for fila in $VERSIONES; do
  read -r version commit banderas <<< "$fila"
  if (( $# > 0 )) && [[ " $* " != *" $version "* ]]; then continue; fi
  echo "== $version ($commit)"
  copia=$TRABAJO/$version
  rm -rf "$copia" && mkdir -p "$copia"
  git archive "$commit" Packages/ChirograKit | tar -x -C "$copia"
  paquete=$copia/Packages/ChirograKit
  cp "$GENERADOR" "$paquete/Tests/ChirograDataTests/"
  salida=$copia/base
  extra=()
  [[ $banderas != - ]] && extra=(-Xswiftc "-D$banderas")
  (cd "$paquete" && CHIROGRA_GENERAR=$salida swift test --filter GenerarBasePublicada $extra 2>&1 | grep -E "error:|✘|✔|passed|failed" | cut -c1-300 | head -20)
  [[ -f $salida/manifiesto.json ]] || { echo "No se escribió la base de $version"; exit 1; }
  # Todo dentro del archivo (sin -wal) y sin páginas viejas.
  sqlite3 "$salida/Chirogra.store" "PRAGMA wal_checkpoint(TRUNCATE); VACUUM; PRAGMA journal_mode=DELETE;" > /dev/null
  rm -f "$salida/Chirogra.store-wal" "$salida/Chirogra.store-shm"
  # El repo es público: nada del Mac donde se generó.
  marcas=()
  for m in "$(id -un)" "$(id -F)" "$(hostname -s)" "$(scutil --get ComputerName 2>/dev/null)"; do
    (( ${#m} >= 5 )) && marcas+=(-e "$m")   # «Mac» a secas sale en «Mac de pruebas»
  done
  if LC_ALL=C grep -a -i -F -r $marcas "$salida" > /dev/null; then
    echo "La base de $version lleva el nombre del usuario o del Mac: no se copia"; exit 1
  fi
  rm -rf "$DESTINO/$version" && mkdir -p "$DESTINO/$version"
  cp -R "$salida/." "$DESTINO/$version/"
  echo "   $(du -sh "$DESTINO/$version" | cut -f1) en Tests/BasesPublicadas/$version"
done
rm -rf "$TRABAJO"
