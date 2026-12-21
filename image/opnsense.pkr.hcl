# OPNsense image for Azure, built from the official FreeBSD VM image.
#
#   FreeBSD 15.x BASIC-CLOUDINIT (download.freebsd.org)
#     -> opnsense-bootstrap -r <series>   (OPNsense, newest release)
#     -> updates, Azure first-boot hook, generic config
#     -> raw disk (image/build.sh turns it into a fixed VHD for Azure)
#
# Run through image/build.sh, which downloads and verifies the FreeBSD image
# and creates the temporary SSH key.

packer {
  required_version = ">= 1.10.0"
  required_plugins {
    qemu = {
      source  = "github.com/hashicorp/qemu"
      version = ">= 1.1.0"
    }
  }
}

variable "freebsd_image" {
  type        = string
  description = "Path to the unpacked FreeBSD BASIC-CLOUDINIT qcow2 image (checksum verified by build.sh)."
}

variable "opnsense_series" {
  type        = string
  description = "OPNsense release series to install, e.g. 26.7. Must be built on the same FreeBSD major version as the image."
}

variable "ssh_public_key_file" {
  type = string
}

variable "ssh_private_key_file" {
  type = string
}

variable "disk_size" {
  type        = string
  default     = "8G"
  description = "Size of the image disk. VMs can use a larger OS disk; the first boot grows the file system."
}

variable "output_directory" {
  type    = string
  default = "output"
}

variable "accelerator" {
  type        = string
  default     = "kvm"
  description = "kvm on Linux with /dev/kvm, tcg (slow, software) otherwise."
}

source "qemu" "opnsense" {
  iso_url          = var.freebsd_image
  iso_checksum     = "none" # verified against CHECKSUM.SHA512 by build.sh
  disk_image       = true
  use_backing_file = false
  disk_size        = var.disk_size
  format           = "raw"
  output_directory = var.output_directory
  vm_name          = "opnsense.raw"

  accelerator    = var.accelerator
  headless       = true
  cpus           = 2
  memory         = 4096
  disk_interface = "virtio"
  net_device     = "virtio-net"

  # Serial console to a file: the full boot and install log for debugging.
  qemuargs = [["-serial", "file:${var.output_directory}-serial.log"]]

  # NoCloud seed for nuageinit (FreeBSD's cloud-init): lets root in with the
  # temporary build key. Removed from the image by 30-finalize.sh.
  cd_label = "cidata"
  cd_content = {
    "meta-data" = "instance-id: opnsense-image-build\nlocal-hostname: opnsense-build\n"
    "user-data" = templatefile("${path.root}/cloud-init/user-data.tftpl", {
      ssh_public_key = trimspace(file(var.ssh_public_key_file))
    })
  }

  communicator         = "ssh"
  ssh_username         = "root"
  ssh_private_key_file = var.ssh_private_key_file
  ssh_timeout          = "15m"
  shutdown_command     = "sh /tmp/image-files/shutdown.sh"
  shutdown_timeout     = "10m"
}

locals {
  # The OPNsense root shell is csh: pass variables through env, run with sh.
  execute_command = "chmod +x {{ .Path }}; env {{ .Vars }} /bin/sh {{ .Path }}"
}

build {
  sources = ["source.qemu.opnsense"]

  # 1. FreeBSD -> OPNsense, then a reboot into OPNsense.
  provisioner "file" {
    source      = "${path.root}/files/build-config.xml"
    destination = "/tmp/build-config.xml"
  }

  provisioner "shell" {
    execute_command   = local.execute_command
    script            = "${path.root}/scripts/10-install-opnsense.sh"
    environment_vars  = ["OPNSENSE_SERIES=${var.opnsense_series}"]
    expect_disconnect = true
  }

  # 2. Latest minor release of the series (base, kernel, packages), reboot.
  provisioner "shell" {
    execute_command     = local.execute_command
    pause_before        = "1m"
    start_retry_timeout = "30m"
    script              = "${path.root}/scripts/20-update.sh"
    expect_disconnect   = true
  }

  # 3. Azure: first-boot hook, generic config, clean up build traces.
  provisioner "shell" {
    execute_command     = local.execute_command
    pause_before        = "1m"
    start_retry_timeout = "15m"
    inline              = ["mkdir -p /tmp/image-files"]
  }

  provisioner "file" {
    source      = "${path.root}/files/"
    destination = "/tmp/image-files"
  }

  provisioner "shell" {
    execute_command = local.execute_command
    script          = "${path.root}/scripts/30-finalize.sh"
  }
}
