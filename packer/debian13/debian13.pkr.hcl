packer {
  required_plugins {
    proxmox = {
      version = "~> 1.2.4"
      source  = "github.com/hashicorp/proxmox"
    }
  }
}

# Adapted from the work iac repo (packer/onprem/debian13), with three
# differences that follow from the home setup:
#
# - One standalone node, so one source instead of six parallel builds.
# - The build VM takes a DHCP lease from the UDM on the flat home LAN, and
#   Packer reads the address back through the QEMU guest agent. Work assigns
#   static per-node IPs on kernel parameters only because six builds share
#   one VLAN.
# - The preseed comes from Packer's own HTTP server. At work Packer runs on a
#   laptop the build VMs cannot reach, hence the bastion HAProxy; here it runs
#   on zase-prace, which sits on the same LAN as the Proxmox bridge.

locals {
  packer_timestamp = formatdate("YYYYMMDD-hhmm", timestamp())
}

source "proxmox-iso" "debian13" {
  # Credentials come from PROXMOX_URL, PROXMOX_USERNAME and PROXMOX_TOKEN in
  # the environment; see the Makefile. The PVE API certificate is the
  # node's self-signed one.
  insecure_skip_tls_verify = true

  node    = var.node
  vm_id   = var.vm_id
  vm_name = var.vm_name

  bios            = var.bios_type
  machine         = var.machine_type
  cpu_type        = var.cpu_type
  sockets         = var.nb_cpu
  cores           = var.nb_core
  memory          = var.nb_ram
  os              = "l26"
  qemu_agent      = true
  scsi_controller = var.scsi_controller_type

  tags                 = var.tags
  template_description = "${var.vm_info} - ${local.packer_timestamp}"

  cloud_init              = true
  cloud_init_storage_pool = var.storage_pool
  # ipconfig0 is not settable here (proxmox-iso has no ipconfig block); the
  # Makefile's build target sets it on the finished template.

  boot_iso {
    iso_file = var.iso_file
    unmount  = true
  }

  disks {
    discard      = true
    disk_size    = var.disk_size
    io_thread    = false
    storage_pool = var.storage_pool
    type         = "scsi"
  }

  network_adapters {
    bridge   = var.bridge_name
    firewall = false
    model    = "virtio"
  }

  # HTTPIP is taken from this interface: zase-prace's LAN address, which the
  # build VM reaches directly on vmbr0. A fixed port range keeps it
  # predictable should a firewall ever appear on this host.
  http_directory = "http"
  http_interface = var.http_interface
  http_port_min  = 8800
  http_port_max  = 8809

  boot_wait = var.boot_wait
  boot_command = [
    "<esc><wait>",
    "auto url=http://{{ .HTTPIP }}:{{ .HTTPPort }}/preseed.cfg ",
    # Asked before the preseed is fetched, so they must come from the
    # kernel command line; the preseed's own values would be too late.
    "hostname=${var.vm_name} domain= ",
    "console-setup/ask_detect=false ",
    "debconf/frontend=noninteractive ",
    "fb=false",
    "<enter>",
  ]

  communicator           = "ssh"
  ssh_username           = var.ssh_username
  ssh_password           = var.ssh_password
  ssh_pty                = true
  ssh_timeout            = var.ssh_timeout
  ssh_handshake_attempts = var.ssh_handshake_attempts
}

build {
  sources = ["source.proxmox-iso.debian13"]

  # Work runs its ansible/bootstrap.yml here. Home has no server baseline
  # playbook, so the template stays a plain Debian install, and this only
  # makes it safe to clone. See the script for what and why.
  provisioner "shell" {
    execute_command = "sudo -E sh -eux '{{ .Path }}'"
    script          = "scripts/template-cleanup.sh"
  }
}
