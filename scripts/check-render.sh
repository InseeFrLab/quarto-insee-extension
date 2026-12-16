#!/usr/bin/env bash
# Vérifie que template.qmd se rend correctement, avec et sans embed-resources :
#   1. dans ce dépôt (extension dans _extensions/insee-clair)
#   2. après `quarto use template` depuis ce dépôt (extension à plat)
#   3. après installation depuis GitHub (extension dans _extensions/<owner>/insee-clair)
#
# Échoue si quarto renvoie une erreur, si une ressource est introuvable
# ("Could not fetch resource"), sur tout autre avertissement quarto (shortcode,
# variable ou métadonnée inconnus…), si une image n'est pas
# intégrée au HTML (embed-resources: true) ou, sans embed-resources, si un fichier
# référencé manque ou a un chemin absolu (HTML non déplaçable).
#
# Usage : ./scripts/check-render.sh            (depuis la racine du dépôt)

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FAILED=0
N=0

check() { # $1 = libellé, $2 = dossier, $3 = fichier .qmd
  check_one "$1" "$2" "$3" embed
  check_one "$1" "$2" "$3" noembed
}

check_one() { # $4 = embed | noembed
  N=$((N + 1))
  local mode="$4" label="$1 [$4]" src="$2" qmd="$3" log="$WORK/render-$N.log"
  local dir="$WORK/run-$N"
  cp -r "$src" "$dir"   # chaque rendu dans sa propre copie
  local opts=()
  [ "$mode" = noembed ] && opts=(-M embed-resources:false)
  ( cd "$dir" && quarto render "$qmd" --to insee-clair-revealjs "${opts[@]}" ) >"$log" 2>&1
  local status=$?
  local html
  html="$(find "$dir" -name "${qmd%.qmd}.html" -not -path '*/_extensions/*' | head -1)"

  local problems=()
  [ $status -ne 0 ]                                  && problems+=("quarto render a échoué (code $status)")
  grep -q "Could not fetch resource" "$log"          && problems+=("$(grep -c 'Could not fetch resource' "$log") ressource(s) introuvable(s)")
  grep -qE "^(\x1b\[[0-9;]*m)?ERROR" "$log"          && problems+=("erreur(s) dans la sortie quarto")
  local warns
  warns="$(grep -E "WARN" "$log" | grep -v "Could not fetch resource" | sed -E 's/.*WARN[A-Z]*[^)]*\)? *//' | sort -u)"
  [ -n "$warns" ]                                    && problems+=("avertissement(s) quarto : $(echo "$warns" | tr '\n' ';')")
  if [ -z "$html" ]; then
    problems+=("aucun HTML produit")
  elif [ "$mode" = noembed ]; then
    local refs
    refs="$(python3 -I "$REPO/scripts/check_refs.py" "$html")" || problems+=("$(echo "$refs" | head -5 | tr '\n' ';')")
  else
    # avec embed-resources, toute image locale doit être intégrée (data:) dans le HTML
    local leftovers
    leftovers="$(grep -oE '(src|href|data-src|data-background-image)="[^"#:]+\.(svg|png|jpe?g|gif)"' "$html" | sort -u)"
    [ -n "$leftovers" ] && problems+=("ressource(s) non intégrée(s) : $(echo "$leftovers" | tr '\n' ' ')")
  fi

  if [ ${#problems[@]} -eq 0 ]; then
    echo "OK    $label"
  else
    echo "ÉCHEC $label"
    printf '        - %s\n' "${problems[@]}"
    grep -E "Could not fetch resource|ERROR" "$log" | sort -u | head -10 | sed 's/^/          /'
    FAILED=1
  fi
}

# 1. Dans le dépôt (copie, pour ne pas polluer le dossier de travail)
mkdir "$WORK/repo"
( cd "$REPO" && tar --exclude=.git --exclude=_output --exclude=renv/library -cf - . ) | tar -xf - -C "$WORK/repo"
check "dans le dépôt" "$WORK/repo" template.qmd

# 2. Après `quarto use template` (installation locale -> _extensions/insee-clair)
mkdir "$WORK/flat"
( cd "$WORK/flat" && quarto use template "$REPO" --no-prompt ) >"$WORK/use-template.log" 2>&1 \
  || { echo "ÉCHEC quarto use template"; tail -5 "$WORK/use-template.log"; exit 1; }
check "après quarto use template" "$WORK/flat" flat.qmd

# 3. Comme après une installation depuis GitHub (-> _extensions/<owner>/insee-clair)
cp -r "$WORK/flat" "$WORK/owner"
mkdir -p "$WORK/owner/_extensions/someowner"
mv "$WORK/owner/_extensions/insee-clair" "$WORK/owner/_extensions/someowner/"
mv "$WORK/owner/flat.qmd" "$WORK/owner/owner.qmd"
rm -f "$WORK/owner/flat.html"
check "extension sous _extensions/<owner>/" "$WORK/owner" owner.qmd

exit $FAILED
