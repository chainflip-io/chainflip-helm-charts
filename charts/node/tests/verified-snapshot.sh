#!/usr/bin/env bash
# Exercise the packaged restore script with a small locally signed snapshot.
set -euo pipefail
script=$(realpath "$(dirname "$0")/../files/verified-snapshot.sh")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
export GNUPGHOME=$work/gpg SNAPSHOT_NETWORK=fixture DATABASE_PATH=$work/db SOURCE=$work/source
mkdir -m 700 "$GNUPGHOME"
mkdir -p bin "$SOURCE/paritydb/full"
printf 'sample' > "$SOURCE/paritydb/full/metadata"
gpg --batch --passphrase '' --quick-generate-key fixture ed25519 sign 0
export SNAPSHOT_KEYRING_B64
SNAPSHOT_KEYRING_B64=$(gpg --export fixture | base64 -w0)
archive=cf_chaindata_pruned_paritydb.tar.gz
(
  cd "$SOURCE"
  tar -czf "$archive" paritydb
  sha512sum "$archive" > "$archive.sha512"
  gpg --batch --armor --detach-sign "$archive.sha512"
)
cat > bin/curl <<'SH'
#!/usr/bin/env bash
set -eu
while [[ $1 != -o ]]; do shift; done
cp "$SOURCE/${3##*/}" "$2"
SH
# Keep the fixture independent of free space on the test runner.
cat > bin/df <<'SH'
#!/bin/sh
echo 53687091200
SH
chmod +x bin/*
export PATH="$work/bin:$PATH"

sign_archive() {
  (cd "$SOURCE"; sha512sum "$archive" > "$archive.sha512"; gpg --batch --yes --armor --detach-sign "$archive.sha512")
}
reject_archive() {
  export DATABASE_PATH="$work/rejected-${1}"
  if bash "$script"; then echo "Accepted invalid snapshot: $1" >&2; exit 1; fi
  test ! -e "$DATABASE_PATH/paritydb"
  test ! -e "$DATABASE_PATH/.snapshot-restore"
}

cp "$SOURCE/$archive.sha512" valid.sha512
echo tampered >> "$SOURCE/$archive.sha512"
if bash "$script"; then exit 1; fi
test ! -e "$DATABASE_PATH/paritydb"
cp valid.sha512 "$SOURCE/$archive.sha512"
printf 'broken' >> "$SOURCE/$archive"
if bash "$script"; then exit 1; fi
test ! -e "$DATABASE_PATH/paritydb"
truncate -s -6 "$SOURCE/$archive"
bash "$script"
cmp "$SOURCE/paritydb/full/metadata" "$DATABASE_PATH/paritydb/full/metadata"
mv "$SOURCE" "$work/offline"
bash "$script"
rm "$DATABASE_PATH/paritydb/.snapshot.sha512"
# Enabling verification must preserve existing databases from older releases.
bash "$script"
mv "$work/offline" "$SOURCE"

export DATABASE_PATH="$work/incomplete"
mkdir -p "$DATABASE_PATH/paritydb/full"
if bash "$script"; then echo 'Accepted incomplete database' >&2; exit 1; fi

printf 'unchanged' > "$work/outside"
ln -s "$work/outside" "$SOURCE/paritydb/full/link"
(cd "$SOURCE"; tar -czf "$archive" paritydb)
sign_archive
reject_archive symlink
test "$(cat "$work/outside")" = unchanged
rm "$SOURCE/paritydb/full/link"

ln "$SOURCE/paritydb/full/metadata" "$SOURCE/paritydb/full/hardlink"
(cd "$SOURCE"; tar -czf "$archive" paritydb)
sign_archive
reject_archive hardlink
rm "$SOURCE/paritydb/full/hardlink"

for path in '../outside' '/outside' 'paritydb/full/../outside' 'paritydb/full/bad name'; do
  (cd "$SOURCE"; tar -czf "$archive" --transform="s|^paritydb/full/metadata$|$path|" paritydb)
  sign_archive
  reject_archive unsafe-path
done

(cd "$SOURCE"; tar -czf "$archive" paritydb/full/metadata paritydb/full/metadata)
sign_archive
reject_archive duplicate

(cd "$SOURCE"; tar -czf "$archive" paritydb)
truncate -s -8 "$SOURCE/$archive"
sign_archive
reject_archive truncated

# Space is checked before each file, without another archive decompression.
cat > "$work/bin/df" <<'SH'
#!/bin/sh
if test -f cf_chaindata_pruned_paritydb.tar.gz; then echo 10737418241; else echo 53687091200; fi
SH
(cd "$SOURCE"; tar -czf "$archive" paritydb)
sign_archive
reject_archive disk-space

echo 'PASS: signature, checksum, safe single-pass extraction, atomic failure, existing databases and disk-space checks.'
