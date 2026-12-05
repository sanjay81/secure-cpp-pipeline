FROM ubuntu:24.04

ARG CONAN_VERSION=2.9.2
ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    cmake \
    ninja-build \
    git \
    ca-certificates \
    curl \
    python3 \
    python3-venv \
    python3-pip \
    cppcheck \
    && rm -rf /var/lib/apt/lists/*

# Conan in an isolated venv (Ubuntu 24.04 blocks system-wide pip install)
RUN python3 -m venv /opt/conan-venv \
    && /opt/conan-venv/bin/pip install --no-cache-dir conan==${CONAN_VERSION}
ENV PATH="/opt/conan-venv/bin:${PATH}"

# Non-root user for running builds
RUN useradd -m -u 1001 builder
USER builder
WORKDIR /workspace

LABEL org.opencontainers.image.title="secure-cpp-build" \
      org.opencontainers.image.description="A Docker image for building C++ projects securely with Conan and CMake." \