#!/bin/sh
# Runs as root inside the build VM, last thing before Proxmox turns it into a
# template. Everything here is about clones: each must come up as its own
# machine, configured by cloud-init, with no build credentials left behind.
set -eux

export DEBIAN_FRONTEND=noninteractive
apt-get -y autoremove --purge
apt-get clean

# The installer wrote a DHCP stanza for the build NIC into
# /etc/network/interfaces. Left there, it would run alongside the
# 50-cloud-init file that cloud-init writes from the Proxmox network settings,
# and a clone given a static IP would also take a lease. Leave only loopback,
# plus the `source` line that picks up cloud-init's file.
cat >/etc/network/interfaces <<'EOF'
# Interfaces other than loopback are configured by cloud-init, in
# /etc/network/interfaces.d/50-cloud-init.
source /etc/network/interfaces.d/*

auto lo
iface lo inet loopback
EOF

# Make the next boot a first boot for cloud-init. --machine-id resets
# /etc/machine-id so clones do not share one, and with it the DHCP client ID.
# SSH host keys are left in place on purpose: cloud-init's default
# ssh_deletekeys replaces them on each clone's first boot, and a clone booted
# without cloud-init would still have a working sshd.
cloud-init clean --logs --seed --machine-id

# The packer account has password "packer" and passwordless sudo, as set in
# preseed.cfg. Clones get their users from cloud-init, so lock it. This must
# stay last: the current SSH session survives, new logins do not.
rm -f /etc/sudoers.d/90-nopasswd-sudo
gpasswd -d packer sudo
usermod --lock --expiredate 1 packer

# Return freed blocks to the thin zvol, so the template stays small.
fstrim -av
