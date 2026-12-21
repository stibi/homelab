# syntax=docker/dockerfile:1
#
# Builds neolink from an upstream tag with the patches in patches/ applied.
# Run it with `make neolink-build`; the binary lands in builds/neolink/out/.
# See "Neolink" in the README for why, and for how to bump any pin.
#
# Every input is pinned: the base image by digest, the upstream source by tag
# AND commit, the Rust toolchain by version (rustup checks its downloads), the
# rustup installer by checksum, and the crates by upstream's Cargo.lock
# (--locked). What floats is the trixie -dev packages from apt, so a rebuild
# months apart is the same program but not necessarily the same bytes.

# Trixie, the release moje runs, so the binary links the GStreamer it will
# load (upstream's own builds are bookworm).
ARG DEBIAN_IMAGE=docker.io/library/debian:trixie-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979
# Name of the output, and the version neolink prints at startup. Change the
# suffix whenever patches/ changes, and set neolink_build_name to match.
ARG BUILD_NAME=0.6.3.rc.2+pr438

FROM ${DEBIAN_IMAGE} AS build
ARG DEBIAN_IMAGE

ARG NEOLINK_REPO=https://github.com/QuantumEntangledAndy/neolink.git
ARG NEOLINK_TAG=v0.6.3.rc.2
ARG NEOLINK_COMMIT=7158943fc8b86a3d7ffe72248945540ddc4e80f0
ARG BUILD_NAME

# Stable Rust when upstream's CI built this tag (August 2024), so the code
# meets the compiler it was written for.
ARG RUST_VERSION=1.80.1
ARG RUSTUP_VERSION=1.29.4
ARG RUSTUP_SHA256=dd881cd289f588cae10e098b675fe77e2dc66cba7246a2ef2381f33a0f363c13

ENV DEBIAN_FRONTEND=noninteractive
# Upstream's Dockerfile list, minus libgtk2.0-dev (no GUI is built) and plus
# pkgconf, which gtk used to pull in and the gstreamer-sys crates need.
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      build-essential ca-certificates curl git pkgconf protobuf-compiler \
      libssl-dev libglib2.0-dev libgstreamer1.0-dev \
      libgstreamer-plugins-base1.0-dev libgstrtspserver-1.0-dev \
 && rm -rf /var/lib/apt/lists/*

ENV RUSTUP_HOME=/opt/rustup CARGO_HOME=/opt/cargo PATH=/opt/cargo/bin:$PATH
RUN curl -fsSL -o /tmp/rustup-init \
      "https://static.rust-lang.org/rustup/archive/${RUSTUP_VERSION}/x86_64-unknown-linux-gnu/rustup-init" \
 && echo "${RUSTUP_SHA256}  /tmp/rustup-init" | sha256sum -c - \
 && chmod +x /tmp/rustup-init \
 && /tmp/rustup-init -y --no-modify-path --profile minimal --default-toolchain "${RUST_VERSION}" \
 && rm /tmp/rustup-init \
 && rustc --version

WORKDIR /src
RUN git clone --depth 1 --branch "${NEOLINK_TAG}" "${NEOLINK_REPO}" . \
 && test "$(git rev-parse HEAD)" = "${NEOLINK_COMMIT}" \
 || { echo "tag ${NEOLINK_TAG} is not commit ${NEOLINK_COMMIT}" >&2; exit 1; }

# Fetch crates in their own layer, so changing a patch does not download
# them again.
RUN cargo fetch --locked

COPY patches/ /patches/
RUN set -e; for p in /patches/*.patch; do echo "applying $p"; git apply --verbose "$p"; done

# GITHUB_SHA is what build.rs puts in the startup line ("Neolink <x> release").
RUN GITHUB_SHA="${BUILD_NAME}" cargo build --release --locked --offline \
 && ./target/release/neolink --version

# A record of what went in, beside the binary.
RUN { echo "build_name: ${BUILD_NAME}"; \
      echo "upstream: ${NEOLINK_REPO} ${NEOLINK_TAG} ${NEOLINK_COMMIT}"; \
      echo "base_image: ${DEBIAN_IMAGE}"; \
      echo "rustc: $(rustc --version)"; \
      echo "patches:"; for p in /patches/*.patch; do echo "  $(sha256sum "$p" | cut -c1-64)  $(basename "$p")"; done; \
      echo "build_packages:"; dpkg-query -W -f='  ${Package} ${Version}\n' \
        libgstreamer1.0-dev libgstrtspserver-1.0-dev libgstreamer-plugins-base1.0-dev libssl-dev; \
    } > /BUILDINFO

FROM scratch AS out
ARG BUILD_NAME
COPY --from=build /src/target/release/neolink /neolink-${BUILD_NAME}
COPY --from=build /BUILDINFO /neolink-${BUILD_NAME}.buildinfo
