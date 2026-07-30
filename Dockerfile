# ============================================================
#  CarlaAir v0.1.7 — Docker Image
# ============================================================
#  NVIDIA GPU libs + Vulkan ICD are injected at runtime by
#  nvidia-container-toolkit. We only need libvulkan1 (loader).
# ============================================================

FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    sudo \
    build-essential \
    python3 \
    python3-pip \
    python3-venv \
    libvulkan1 \
    vulkan-tools \
    libgl1 \
    libglib2.0-0 \
    libsdl2-2.0-0 \
    libomp5 \
    xdg-user-dirs \
    git \
    git-lfs \
    wget \
    curl \
    ca-certificates \
    unzip \
    rsync \
    && rm -rf /var/lib/apt/lists/*

RUN groupadd -f carla && \
    useradd -m -s /bin/bash -g carla carla && \
    mkdir -p /home/carla/Documents/AirSim && \
    chown -R carla:carla /home/carla

RUN curl -LsSf https://astral.sh/uv/install.sh | sh
ENV PATH="/root/.local/bin:${PATH}"

COPY docker/entrypoint.sh /entrypoint.sh
COPY deploy_carlaair.sh /opt/deploy_carlaair.sh
RUN chmod +x /entrypoint.sh /opt/deploy_carlaair.sh

WORKDIR /workspace
ENTRYPOINT ["/entrypoint.sh"]
CMD ["Town10HD"]
