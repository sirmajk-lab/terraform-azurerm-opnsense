#!/usr/bin/env bash
# Builds the OPNsense Azure image (fixed VHD) on Linux with QEMU and Packer.
#
#   image/build.sh [opnsense-series] [freebsd-release]
#
#   opnsense-series   e.g. 26.7. Default: the newest series on pkg.opnsense.org.
#   freebsd-release   e.g. 15.1-RELEASE. Default: the newest release of the
#                     FreeBSD major version that series is built on, taken
#                     from download.freebsd.org/releases/VM-IMAGES.
#
# Needs: qemu-system-x86_64, qemu-img, xorriso (or mkisofs), packer, curl, xz.
# Output in $IMAGE_WORK_DIR (default image/work): opnsense-<version>.vhd, build-info.env.
set -euo pipefail

cd "$(dirname "$0")"
WORK="${IMAGE_WORK_DIR:-work}"
mkdir -p "$WORK"

PKG=https://pkg.opnsense.org
VMI=https://download.freebsd.org/releases/VM-IMAGES

# --- Versions ---------------------------------------------------------------

SERIES="${1:-}"
if [ -z "$SERIES" ]; then
  SERIES=$(curl -fsS "$PKG/releases/" | grep -oE 'href="[0-9]{2}\.[17]/"' | grep -oE '[0-9]{2}\.[17]' | sort -V | tail -n 1)
fi

FREEBSD="${2:-}"
if [ -z "$FREEBSD" ]; then
  MAJOR=""
  for m in 16 15 14; do
    if curl -fsS -o /dev/null "$PKG/FreeBSD:$m:amd64/$SERIES/"; then MAJOR=$m; break; fi
  done
  [ -n "$MAJOR" ] || { echo "no FreeBSD package tree found for OPNsense $SERIES" >&2; exit 1; }
  for r in $(curl -fsS "$VMI/" | grep -oE "href=\"$MAJOR\.[0-9]+-RELEASE/\"" | grep -oE "$MAJOR\.[0-9]+-RELEASE" | sort -Vr); do
    if curl -fsS "$VMI/$r/amd64/Latest/" | grep -q "BASIC-CLOUDINIT-ufs.qcow2.xz"; then FREEBSD=$r; break; fi
  done
  [ -n "$FREEBSD" ] || { echo "no FreeBSD $MAJOR.x BASIC-CLOUDINIT image found" >&2; exit 1; }
fi

echo "==> OPNsense $SERIES on FreeBSD $FREEBSD"

# --- FreeBSD image, verified ------------------------------------------------

IMG="FreeBSD-$FREEBSD-amd64-BASIC-CLOUDINIT-ufs.qcow2"
BASE="$VMI/$FREEBSD/amd64/Latest"
if [ ! -f "$WORK/$IMG" ]; then
  curl -fsSL -o "$WORK/$IMG.xz" "$BASE/$IMG.xz"
  curl -fsSL -o "$WORK/CHECKSUM.SHA512" "$BASE/CHECKSUM.SHA512"
  want=$(sed -n "s/^SHA512 (${IMG//./\\.}\.xz) = \([0-9a-f]*\)$/\1/p" "$WORK/CHECKSUM.SHA512")
  [ -n "$want" ] || { echo "no checksum for $IMG.xz" >&2; exit 1; }
  echo "$want  $WORK/$IMG.xz" | sha512sum -c -
  xz -d "$WORK/$IMG.xz"
fi

# --- Build --------------------------------------------------------------------

rm -rf "$WORK/output" "$WORK/build-key" "$WORK/build-key.pub"
ssh-keygen -q -t ed25519 -N '' -C opnsense-image-build -f "$WORK/build-key"

ACCEL=tcg
[ -w /dev/kvm ] && ACCEL=kvm
echo "==> QEMU accelerator: $ACCEL"

packer init opnsense.pkr.hcl
PACKER_LOG_FILE="$WORK/packer.log"
packer build -color=false \
  -var "freebsd_image=$WORK/$IMG" \
  -var "opnsense_series=$SERIES" \
  -var "ssh_public_key_file=$WORK/build-key.pub" \
  -var "ssh_private_key_file=$WORK/build-key" \
  -var "output_directory=$WORK/output" \
  -var "accelerator=$ACCEL" \
  opnsense.pkr.hcl | tee "$PACKER_LOG_FILE"

VERSION=$(sed -n 's/.*==> OPNsense \([0-9][0-9._a-z]*\) on .*/\1/p' "$PACKER_LOG_FILE" | tail -n 1)
[ -n "$VERSION" ] || VERSION="$SERIES"
rm -f "$WORK/build-key" "$WORK/build-key.pub"

# --- Fixed VHD for Azure (size must be a whole number of MiB) ---------------

VHD="$WORK/opnsense-$VERSION.vhd"
qemu-img convert -f raw -O vpc -o subformat=fixed,force_size "$WORK/output/opnsense.raw" "$VHD"
rm -rf "$WORK/output"

cat > "$WORK/build-info.env" <<EOF
OPNSENSE_SERIES=$SERIES
OPNSENSE_VERSION=$VERSION
FREEBSD_RELEASE=$FREEBSD
VHD=$VHD
EOF
echo "==> done: $VHD"
cat "$WORK/build-info.env"
