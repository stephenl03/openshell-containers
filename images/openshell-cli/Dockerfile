# syntax=docker/dockerfile:1
#
# The OpenShell CLI alone, for in-cluster automation (not a sandbox image).
# k3s-cluster runs it as a Flux-managed CronJob that applies sandbox policies
# from git (cluster/apps/default/openshell/policies):
#
#   openshell --gateway-endpoint http://openshell.openshell.svc:8080 \
#     policy set hermes --policy /policies/hermes.yaml --wait
#
# Keep VERSION equal to the gateway version.

ARG BASE_IMAGE=nvcr.io/nvidia/base/ubuntu:24.04@sha256:d9461f428eea54e553add3a5158a0f245c6e1ea73efc59fff8e98e3d4a38e378

# fetch: download the pinned musl release tarball and check its sha256
# (from openshell-checksums-sha256.txt on the GitHub release).
FROM ${BASE_IMAGE} AS fetch
ARG OPENSHELL_VERSION=0.1.10
ARG OPENSHELL_SHA256=2467a09d839bb9af43bf1d649d72e77e596578cbd8e567b6e55a0c504c222f5f
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl \
 && rm -rf /var/lib/apt/lists/*
RUN curl -fsSLo /tmp/openshell.tgz "https://github.com/NVIDIA/OpenShell/releases/download/v${OPENSHELL_VERSION}/openshell-x86_64-unknown-linux-musl.tar.gz" \
 && echo "${OPENSHELL_SHA256}  /tmp/openshell.tgz" | sha256sum -c - \
 && tar -xzf /tmp/openshell.tgz -C /tmp openshell \
 && install -m 0755 /tmp/openshell /openshell

FROM ${BASE_IMAGE}
ARG OPENSHELL_VERSION=0.1.10
COPY --from=fetch /openshell /usr/local/bin/openshell
RUN groupadd -g 10001 openshell \
 && useradd -u 10001 -g 10001 -d /home/openshell -m -s /usr/sbin/nologin openshell \
 && openshell --version
USER 10001:10001
ENV HOME=/home/openshell
LABEL io.openshell.cli.version=${OPENSHELL_VERSION}
ENTRYPOINT ["/usr/local/bin/openshell"]
