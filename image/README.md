# OPNsense image for Azure

Builds the image the module starts from. No Azure Marketplace involved:

```
FreeBSD 15.x BASIC-CLOUDINIT (download.freebsd.org, SHA-512 verified)
  -> QEMU + Packer: opnsense-bootstrap -r <newest series>, opnsense-update
  -> first-boot hook, generic closed config, build traces removed
  -> fixed VHD -> Azure Compute Gallery image version
```

| File | Role |
|---|---|
| `build.sh` | Picks the newest OPNsense series and a matching FreeBSD release, downloads and verifies the image, runs Packer, makes the VHD |
| `opnsense.pkr.hcl` | Packer template (QEMU builder) |
| `scripts/10-install-opnsense.sh` | FreeBSD -> OPNsense (`opnsense-bootstrap`) |
| `scripts/20-update.sh` | Newest minor release (base, kernel, packages) |
| `scripts/30-finalize.sh` | Installs the first-boot hook and the generic config, removes build traces |
| `files/azure-provision` | First-boot hook: reports ready to Azure, grows the disk, installs `config.xml` from `user_data` |
| `files/image-config.xml` | Generic config in the image: WAN DHCP on `hn0`, nothing open |
| `files/build-config.xml` | Config used only during the build (SSH with a temporary key) |
| `publish.sh` | Uploads the VHD and creates the gallery version |

A public build is in the Azure Community Gallery, see the main
[README](../README.md#the-opnsense-image). Build your own only if you want
the image in your subscription.

To publish your gallery to the community as well, create it with community
sharing (it cannot be switched on later), then run
`az sig share enable-community`:

```sh
az sig create -g $RG -r <gallery> --permissions Community \
  --publisher-uri <url> --publisher-email <email> --eula <url> --public-name-prefix <prefix>
```

## Build with GitHub Actions (recommended)

The workflow [image.yml](../.github/workflows/image.yml) runs every Monday and
on demand (*Actions → image → Run workflow*). It builds in about 5 minutes
(KVM on the GitHub runner) and publishes only when the OPNsense version is new.

One-time Azure setup (Azure CLI, your subscription):

```sh
RG=rg-opnsense-images; LOC=swedencentral; REPO=<owner>/terraform-azurerm-opnsense
az group create -n $RG -l $LOC
APP=$(az ad app create --display-name github-opnsense-image --query appId -o tsv)
SP=$(az ad sp create --id $APP --query id -o tsv)
SCOPE=$(az group show -n $RG --query id -o tsv)
az role assignment create --assignee-object-id $SP --assignee-principal-type ServicePrincipal --role Contributor --scope $SCOPE
az role assignment create --assignee-object-id $SP --assignee-principal-type ServicePrincipal --role "Storage Blob Data Contributor" --scope $SCOPE
```

Federated credential for the `main` branch. GitHub sends the subject with
owner and repository IDs; the exact value is printed by the `Azure login`
step if it does not match:

```sh
az ad app federated-credential create --id $APP --parameters '{
  "name": "github-main",
  "issuer": "https://token.actions.githubusercontent.com",
  "subject": "repo:<owner>@<owner-id>/<repo>@<repo-id>:ref:refs/heads/main",
  "audiences": ["api://AzureADTokenExchange"]
}'
```

Repository secrets (*Settings → Secrets and variables → Actions*), stored as
secrets so that GitHub masks them in the public logs: `AZURE_CLIENT_ID`
(= `$APP`), `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID` and
`AZURE_STORAGE_ACCOUNT` (globally unique, used only for the upload).
Repository variables: `AZURE_IMAGE_RG`, `AZURE_LOCATION`, `AZURE_GALLERY`
(e.g. `gal_opnsense`) and optionally `AZURE_TARGET_REGIONS` (space
separated). Without `AZURE_CLIENT_ID` the workflow only builds and keeps the
VHD as an artifact for 7 days.

## Build on your own Linux machine

```sh
sudo apt-get install qemu-system-x86 qemu-utils xorriso   # plus packer
image/build.sh               # newest versions; or: image/build.sh 26.7 15.2-RELEASE
az login
AZURE_IMAGE_RG=rg-opnsense-images AZURE_LOCATION=swedencentral \
AZURE_GALLERY=gal_opnsense AZURE_STORAGE_ACCOUNT=<unique> image/publish.sh
```

The VHD (`image/work/opnsense-<version>.vhd`) also runs in Hyper-V, and
converted with `qemu-img` in VirtualBox or KVM; there the network cards are
not `hn*`, so assign the interfaces on the console.

## Versions

`publish.sh` keeps the newest 2 versions (`KEEP_VERSIONS`) and deletes older
ones: every version is stored in each target region, so old versions add up
in cost. VMs made from a deleted version keep running.

Gallery versions are numbers only: OPNsense `26.7.11p3` becomes `26.7.1103`
(patch × 100 + hotfix). The tags of each version hold the exact OPNsense and
FreeBSD versions and the build date.
