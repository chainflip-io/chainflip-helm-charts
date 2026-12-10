#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
umask 077
unset TAR_OPTIONS
[[ $SNAPSHOT_NETWORK =~ ^[a-z0-9][a-z0-9_-]*$ ]] || { echo 'Invalid snapshot network.' >&2; exit 1; }
mkdir -p "$DATABASE_PATH"
cd "$DATABASE_PATH"
exec 9>.snapshot-restore.lock
flock -n 9
stage=.snapshot-restore
# A previous init may have stopped before publishing its verified database.
rm -rf --one-file-system -- "$stage"
if [[ -e paritydb || -L paritydb ]]; then
  [[ ! -L paritydb && -s paritydb/full/metadata ]] ||
    { echo 'Incomplete existing ParityDB requires recovery.' >&2; exit 1; }
  echo 'Existing ParityDB found; snapshot bootstrap skipped.'
  exit 0
fi

mkdir -m 700 "$stage"
trap 'rm -rf --one-file-system -- "$stage"' EXIT
(
  cd "$stage"
  archive=cf_chaindata_pruned_paritydb.tar.gz
  url="https://snapshots.chainflip.io/$SNAPSHOT_NETWORK"
  printf '%s' "$SNAPSHOT_KEYRING_B64" | base64 -d > snapshot-keyring.gpg
  echo 'Verify signed snapshot manifest.'
  for file in "$archive.sha512" "$archive.sha512.asc"; do
    (ulimit -f 64; curl -fsS --proto '=https' --connect-timeout 10 --max-time 60 --max-filesize 65536 -o "$file" "$url/$file")
  done
  gpgv --homedir "$PWD" --keyring "$PWD/snapshot-keyring.gpg" "$archive.sha512.asc" "$archive.sha512"
  digest=$(awk -v file="$archive" 'NR == 1 && NF == 2 && length($1)==128 && $1 ~ /^[0-9a-f]+$/ && $2==file {print $1; ok=1} END {exit !(NR == 1 && ok)}' "$archive.sha512")

  reserve=$((10*1024**3))
  free_bytes() { df -B1 --output=avail . | tail -1; }
  budget=$(( $(free_bytes) - reserve ))
  (( budget > 1024 )) || { echo 'Insufficient space to download the snapshot.' >&2; exit 1; }
  hard_blocks=$(ulimit -Hf)
  if [[ $hard_blocks != unlimited ]] && (( budget / 1024 > hard_blocks )); then budget=$((hard_blocks * 1024)); fi
  echo 'Download snapshot archive.'
  (ulimit -f "$((budget/1024))"; curl -fS --progress-bar --proto '=https' --connect-timeout 10 --speed-limit 32768 --speed-time 90 --max-filesize "$budget" -o "$archive" "$url/$archive")
  echo 'Verify complete archive SHA-512.'
  printf '%s  %s\n' "$digest" "$archive" | sha512sum --check --strict

  # Validate regular files before writing; tar itself never creates archive entries.
  mkdir -m 700 -p paritydb/full
  export SNAPSHOT_EXTRACTOR="$PWD/extract-file.sh" SNAPSHOT_RESERVE="$reserve"
  cat > "$SNAPSHOT_EXTRACTOR" <<'EXTRACT'
#!/usr/bin/env bash
set -euo pipefail
[[ $TAR_FILETYPE == f && $TAR_REALNAME =~ ^paritydb/full/[a-zA-Z0-9_-]+(\.[a-zA-Z0-9_-]+)*$ && $TAR_SIZE =~ ^[0-9]{1,15}$ ]] ||
  { echo 'Unexpected snapshot member.' >&2; exit 1; }
available=$(df -B1 --output=avail . | tail -1)
(( available >= TAR_SIZE + SNAPSHOT_RESERVE )) || { echo 'Insufficient space to extract the snapshot.' >&2; exit 1; }
set -o noclobber
cat > "$TAR_REALNAME"
EXTRACT
  echo 'Extract verified snapshot; validate paths and space in the same pass.'
  tar --extract --gzip --verbose --verbose --numeric-owner --quoting-style=escape \
      --file="$archive" --to-command='bash "$SNAPSHOT_EXTRACTOR"' |
    awk 'NF != 6 {exit 1}
      $1 ~ /^d/ && ($6=="paritydb/" || $6=="paritydb/full/") {next}
      $1 ~ /^-/ && $3 ~ /^[0-9]+$/ && $6 ~ /^paritydb\/full\/[a-zA-Z0-9_-]+(\.[a-zA-Z0-9_-]+)*$/ {
        if ($6=="paritydb/full/metadata" && $3>0) meta=1; next
      }
      {exit 1} END {if (!meta) exit 1}'
  test -s paritydb/full/metadata
  printf '%s\n' "$digest" > paritydb/.snapshot.sha512
  sync -f paritydb
)
mv -T "$stage/paritydb" paritydb
sync -f .
echo 'Verified pruned snapshot restored.'
