# syntax=docker/dockerfile:1

FROM quay.io/fedora/fedora-coreos:45.20261118.3.1@sha256:e936aceab105c8c3317aa42dedb1f2838ab78aee6f89a4dec7ac14130620adce

# Disable SELinux
COPY --link ./selinux/selinux.conf /etc/selinux/config

# Utility programs
RUN dnf install -y screen ncdu glibc-langpack-en glibc-langpack-es && dnf clean all

# Replace Docker with Podman
RUN dnf remove -y docker-cli moby-engine && dnf clean all
RUN dnf install -y podman-docker && dnf clean all
RUN systemctl enable podman-restart.service

# Install Tailscale
ADD https://pkgs.tailscale.com/stable/fedora/tailscale.repo /etc/yum.repos.d/tailscale.repo
RUN dnf install -y tailscale && dnf clean all
RUN systemctl enable tailscaled

# Add Tailscale configuration unit
COPY --link ./tailscale/systemd/* /etc/systemd/system/
RUN systemctl enable tailscale-config.service

# Allow IP forwarding for Tailscale
COPY --link ./tailscale/ip-forwarding.conf /etc/sysctl.d/99-tailscale.conf

# Install Cockpit and plugins
RUN dnf install -y \
  cockpit \
  cockpit-files \
  cockpit-machines \
  cockpit-networkmanager \
  cockpit-ostree \
  cockpit-podman \
  cockpit-storaged \
  cockpit-system \
  && dnf clean all
RUN systemctl enable cockpit.socket

# Use Tailscale TLS certificate for Cockpit
COPY --link ./cockpit/systemd/* /etc/systemd/system/
COPY --link ./cockpit/cockpit-tailscale-cert.sh /usr/libexec/cockpit-tailscale-cert.sh
RUN systemctl enable cockpit-tailscale-cert.service cockpit-tailscale-cert.timer

# Add Rclone and FUSE
RUN dnf install -y rclone fuse && dnf clean all

# Install Incus
RUN dnf install -y incus && dnf clean all
COPY --link ./incus/systemd/* /etc/systemd/system/
RUN systemctl enable incus.service incus-startup.service incus-subids.service

# Copy quadlets
COPY --link ./hass/quadlet/* /etc/containers/systemd/
COPY --link ./portainer/quadlet/* /etc/containers/systemd/
COPY --link ./tsidp/quadlet/* /etc/containers/systemd/
COPY --link ./paperless/quadlet/* /etc/containers/systemd/

# Copy extra Paperless files
COPY --link ./paperless/systemd/* /etc/systemd/system/
COPY --link ./paperless/db-dump.py /usr/libexec/paperless-db-dump.py
RUN systemctl enable paperless-db-backup.timer

# Enable bootc automatic updates
COPY --link ./bootc/systemd/* /etc/systemd/system/
RUN systemctl enable bootc-fetch-apply-updates.timer

# Enable daily Podman image pruning
COPY --link ./podman/systemd/* /etc/systemd/system/
RUN systemctl enable podman-image-prune.timer

# Install Claude
COPY --link ./claude/claude-code.repo /etc/yum.repos.d/claude-code.repo
RUN dnf install -y claude-code && dnf clean all

# Add Wifi support
RUN dnf install -y NetworkManager-wifi realtek-firmware && dnf clean all

# Install Rex
COPY --link ./rex/rex.repo /etc/yum.repos.d/rex.repo
COPY --link ./rex/sysusers.conf /usr/lib/sysusers.d/rex.conf
RUN dnf install -y rex && dnf clean all
RUN systemctl enable rex.socket

RUN bootc container lint
