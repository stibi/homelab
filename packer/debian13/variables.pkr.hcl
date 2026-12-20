# Proxmox placement
variable "node" {
  type    = string
  default = "sklepjet"
}

# 9000 holds the July 2026 template built from the work repo, before this
# directory existed. A new ID builds beside it rather than replacing it.
variable "vm_id" {
  type    = number
  default = 9001
}

variable "storage_pool" {
  type    = string
  default = "data"
}

variable "bridge_name" {
  type    = string
  default = "vmbr0"
}

# Interface on the machine running packer that the build VM can reach.
variable "http_interface" {
  type    = string
  default = "eth0"
}

# VM template settings
variable "vm_name" {
  type = string
}

variable "vm_info" {
  type = string
}

variable "tags" {
  type = string
}

# Hardware
variable "bios_type" {
  type = string
}

variable "cpu_type" {
  type    = string
  default = "x86-64-v2-AES"
}

variable "machine_type" {
  type    = string
  default = "q35"
}

variable "nb_core" {
  type    = number
  default = 1
}

variable "nb_cpu" {
  type    = number
  default = 1
}

variable "nb_ram" {
  type    = number
  default = 2048
}

variable "disk_size" {
  type    = string
  default = "12G"
}

variable "scsi_controller_type" {
  type    = string
  default = "virtio-scsi-pci"
}

# ISO, already in the node's `local` storage
variable "iso_file" {
  type = string
}

# Boot
variable "boot_wait" {
  type    = string
  default = "10s"
}

# SSH. The password is the one preseed.cfg gives the packer user; the
# cleanup script locks that account before the VM becomes a template.
variable "ssh_username" {
  type    = string
  default = "packer"
}

variable "ssh_password" {
  type      = string
  sensitive = true
  default   = "packer"
}

variable "ssh_timeout" {
  type    = string
  default = "35m"
}

variable "ssh_handshake_attempts" {
  type    = number
  default = 6
}
