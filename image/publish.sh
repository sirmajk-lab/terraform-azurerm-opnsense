#!/usr/bin/env bash
# Publishes the VHD made by build.sh as a new version in an Azure Compute
# Gallery. Creates the storage account, gallery and image definition if
# they are missing. Needs a logged-in az CLI.
#
# Environment:
#   AZURE_IMAGE_RG          resource group, e.g. rg-opnsense-images
#   AZURE_LOCATION          its region, e.g. swedencentral
#   AZURE_GALLERY           gallery name, e.g. gal_opnsense
#   AZURE_IMAGE_DEFINITION  image definition, default opnsense
#   AZURE_STORAGE_ACCOUNT   storage account for the upload (staging only)
#   AZURE_TARGET_REGIONS    space separated, default AZURE_LOCATION
#   IMAGE_WORK_DIR          build.sh output, default image/work
#   FORCE                   1 = publish even if this OPNsense version exists
#   KEEP_VERSIONS           newest versions kept in the gallery, default 2;
#                           older ones are deleted (each version is stored in
#                           every target region, so old ones add up in cost)
#
# Gallery versions are numbers only, so OPNsense 26.7.11p3 (or 26.7.11_3)
# becomes 26.7.1103 (patch * 100 + hotfix); the exact versions go into tags.
set -euo pipefail

cd "$(dirname "$0")"
WORK="${IMAGE_WORK_DIR:-work}"
# shellcheck disable=SC1091
source "$WORK/build-info.env"

: "${AZURE_IMAGE_RG:?}" "${AZURE_LOCATION:?}" "${AZURE_GALLERY:?}" "${AZURE_STORAGE_ACCOUNT:?}"
DEF="${AZURE_IMAGE_DEFINITION:-opnsense}"
REGIONS="${AZURE_TARGET_REGIONS:-$AZURE_LOCATION}"

# 26.7 -> 26.7.0, 26.7.11 -> 26.7.1100, 26.7.11p3 / 26.7.11_3 -> 26.7.1103
[[ "$OPNSENSE_VERSION" =~ ^([0-9]+)\.([0-9]+)(\.([0-9]+))?([p_]([0-9]+))?$ ]] ||
  { echo "unexpected OPNsense version: $OPNSENSE_VERSION" >&2; exit 1; }
MAJ="${BASH_REMATCH[1]}"
MIN="${BASH_REMATCH[2]}"
PATCH="${BASH_REMATCH[4]:-0}"
REV="${BASH_REMATCH[6]:-0}"
GALLERY_VERSION="$MAJ.$MIN.$((PATCH * 100 + REV))"
echo "==> OPNsense $OPNSENSE_VERSION (FreeBSD $FREEBSD_RELEASE) -> gallery version $GALLERY_VERSION"

az group create -n "$AZURE_IMAGE_RG" -l "$AZURE_LOCATION" -o none

if ! az sig show -g "$AZURE_IMAGE_RG" -r "$AZURE_GALLERY" -o none 2> /dev/null; then
  az sig create -g "$AZURE_IMAGE_RG" -r "$AZURE_GALLERY" -l "$AZURE_LOCATION" \
    --description "OPNsense images built by terraform-azurerm-opnsense" -o none
fi

if ! az sig image-definition show -g "$AZURE_IMAGE_RG" -r "$AZURE_GALLERY" -i "$DEF" -o none 2> /dev/null; then
  az sig image-definition create -g "$AZURE_IMAGE_RG" -r "$AZURE_GALLERY" -i "$DEF" -l "$AZURE_LOCATION" \
    --publisher MajkDevOps --offer opnsense --sku opnsense-azure \
    --os-type Linux --os-state Generalized --hyper-v-generation V2 --architecture x64 \
    --description "OPNsense firewall, built from the official FreeBSD VM image" -o none
fi

if [ "${FORCE:-0}" != 1 ] && az sig image-version show -g "$AZURE_IMAGE_RG" -r "$AZURE_GALLERY" -i "$DEF" -e "$GALLERY_VERSION" -o none 2> /dev/null; then
  echo "==> $GALLERY_VERSION is published already, nothing to do (FORCE=1 to replace)"
  exit 0
fi

if ! az storage account show -g "$AZURE_IMAGE_RG" -n "$AZURE_STORAGE_ACCOUNT" -o none 2> /dev/null; then
  az storage account create -g "$AZURE_IMAGE_RG" -n "$AZURE_STORAGE_ACCOUNT" -l "$AZURE_LOCATION" \
    --sku Standard_LRS --kind StorageV2 --min-tls-version TLS1_2 \
    --allow-blob-public-access false -o none
fi
SA_ID=$(az storage account show -g "$AZURE_IMAGE_RG" -n "$AZURE_STORAGE_ACCOUNT" --query id -o tsv)

BLOB="opnsense-$OPNSENSE_VERSION-$(date -u +%Y%m%d%H%M).vhd"
az storage container create --auth-mode login --account-name "$AZURE_STORAGE_ACCOUNT" -n vhds -o none
echo "==> uploading $VHD as page blob $BLOB"
az storage blob upload --auth-mode login --account-name "$AZURE_STORAGE_ACCOUNT" \
  -c vhds -n "$BLOB" -f "$VHD" --type page --overwrite -o none

[ "${FORCE:-0}" = 1 ] && az sig image-version delete -g "$AZURE_IMAGE_RG" -r "$AZURE_GALLERY" -i "$DEF" -e "$GALLERY_VERSION" 2> /dev/null || true

echo "==> creating image version $GALLERY_VERSION in: $REGIONS"
# shellcheck disable=SC2086
az sig image-version create -g "$AZURE_IMAGE_RG" -r "$AZURE_GALLERY" -i "$DEF" -e "$GALLERY_VERSION" \
  -l "$AZURE_LOCATION" --target-regions $REGIONS --replica-count 1 \
  --os-vhd-uri "https://$AZURE_STORAGE_ACCOUNT.blob.core.windows.net/vhds/$BLOB" \
  --os-vhd-storage-account "$SA_ID" \
  --tags "opnsense=$OPNSENSE_VERSION" "freebsd=$FREEBSD_RELEASE" "built=$(date -u +%Y-%m-%d)" \
  -o none

az storage blob delete --auth-mode login --account-name "$AZURE_STORAGE_ACCOUNT" -c vhds -n "$BLOB" -o none

# Keep the newest KEEP_VERSIONS versions, delete the rest. VMs made from a
# deleted version keep running: the module ignores later image changes.
KEEP="${KEEP_VERSIONS:-2}"
OLD=$(az sig image-version list -g "$AZURE_IMAGE_RG" -r "$AZURE_GALLERY" -i "$DEF" --query "[].name" -o tsv |
  sort -t. -k1,1n -k2,2n -k3,3n | head -n -"$KEEP")
for v in $OLD; do
  echo "==> deleting old image version $v (keeping the newest $KEEP)"
  az sig image-version delete -g "$AZURE_IMAGE_RG" -r "$AZURE_GALLERY" -i "$DEF" -e "$v"
done

ID=$(az sig image-version show -g "$AZURE_IMAGE_RG" -r "$AZURE_GALLERY" -i "$DEF" -e "$GALLERY_VERSION" --query id -o tsv)
echo "==> published: $ID"
[ -n "${GITHUB_STEP_SUMMARY:-}" ] && printf '### OPNsense %s\n\n`%s`\n' "$OPNSENSE_VERSION" "$ID" >> "$GITHUB_STEP_SUMMARY"
exit 0
