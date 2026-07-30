#!/bin/bash
# ============================================================
#  CarlaAir Docker Entrypoint
# ============================================================
#  1. git clone CarlaAir (one time)
#  2. bash deploy_carlaair.sh --skip-clone (one time)
#  3. ./carlaAir.sh (every time)
# ============================================================
set -e

REPO_DIR="/workspace/CarlaAir"
export PATH="/root/.local/bin:${PATH}"
MAP="${1:-Town10HD}"

# ── Step 1: Clone project (first run) ──────────────────────
if [ ! -d "${REPO_DIR}/.git" ]; then
    echo ""
    echo "================================================================="
    echo "  [1/3] Cloning CarlaAir from GitHub..."
    echo "================================================================="
    git clone --depth 1 https://github.com/louiszengCN/CarlaAir.git "$REPO_DIR"
    cd "$REPO_DIR"
    git lfs pull 2>/dev/null || true
    echo "  Done."
else
    cd "$REPO_DIR"
    echo "  Project already cloned."
fi

# ── Step 2: Run deploy script (first run) ──────────────────
if [ ! -f "${REPO_DIR}/.deploy_done" ]; then
    echo ""
    echo "================================================================="
    echo "  [2/3] Running deploy_carlaair.sh..."
    echo "  This downloads CarlaUE4 (~17GB) and installs Python deps."
    echo "  Estimated: 10–30 minutes depending on network."
    echo "================================================================="
    echo ""

    # Copy deploy script into the cloned project so it finds
    # requirements.txt and env_setup/ (SCRIPT_DIR = project root)
    cp /opt/deploy_carlaair.sh "${REPO_DIR}/deploy_carlaair.sh"
    cd "${REPO_DIR}"
    if bash deploy_carlaair.sh --skip-clone -y; then
        # Clean up temp download dir + debug symbols
        # (AirSim build dir cleanup is handled by deploy script itself)
        rm -rf "${REPO_DIR}/.carlaair_download" 2>/dev/null || true
        rm -f "${REPO_DIR}/CarlaUE4/Binaries/Linux/"*.debug 2>/dev/null || true
        touch "${REPO_DIR}/.deploy_done"
        echo ""
        echo "================================================================="
        echo "  Deployment successful!"
        echo "================================================================="
    else
        echo ""
        echo "================================================================="
        echo "  Deployment FAILED."
        echo "  Fix the issue and restart the container (docker compose restart)."
        echo "  Keeping container alive for debugging..."
        echo "================================================================="
        exec bash
    fi
fi

# ── Step 3: Verify binary exists ───────────────────────────
BINARY="${REPO_DIR}/CarlaUE4/Binaries/Linux/CarlaUE4-Linux-Shipping"
if [ ! -f "$BINARY" ]; then
    echo ""
    echo "================================================================="
    echo "  ERROR: CarlaUE4 binary not found!"
    echo "  ${BINARY}"
    echo ""
    echo "  Remove .deploy_done and re-run deploy:"
    echo "    rm ${REPO_DIR}/.deploy_done"
    echo "    bash ${REPO_DIR}/deploy_carlaair.sh --skip-clone -y"
    echo "================================================================="
    exec bash
fi

# ── Step 4: Launch ─────────────────────────────────────────
# Ensure AirSim settings exist (carlaAir.sh needs them)
AIRSIM_CFG="/home/carla/Documents/AirSim/settings.json"
AIRSIM_PORT="${AIRSIM_PORT:-41451}"
if [ ! -f "$AIRSIM_CFG" ]; then
    mkdir -p "$(dirname "$AIRSIM_CFG")"
    cat > "$AIRSIM_CFG" << EOF
{
    "SettingsVersion": 1.2,
    "SimMode": "Multirotor",
    "LocalHostIp": "0.0.0.0",
    "ApiServerPort": ${AIRSIM_PORT},
    "Vehicles": {
        "SimpleFlight": {
            "VehicleType": "SimpleFlight",
            "AutoCreate": true,
            "Cameras": {
                "0": {
                    "CaptureSettings": [
                        { "ImageType": 0, "Width": 1280, "Height": 960 }
                    ],
                    "X": 0.5, "Y": 0.0, "Z": 0.1,
                    "Pitch": 0.0, "Roll": 0.0, "Yaw": 0.0
                }
            }
        }
    }
}
EOF
fi
chown -R carla:carla /home/carla/Documents 2>/dev/null || true

# CarlaAir refuses to run as root, switch to carla user
chown -R carla:carla "$REPO_DIR" 2>/dev/null || true

CARLA_PORT="${CARLA_PORT:-2000}"
RENDER_MODE="${RENDER_MODE:--windowed -ResX=1280 -ResY=720 -opengl4}"
CARLA_EXTRA="${CARLA_EXTRA:-}"

echo ""
echo "================================================================="
echo "  CarlaAir v0.1.7"
echo "  Map:        ${MAP}"
echo "  CARLA port: ${CARLA_PORT}"
echo "  AirSim port: ${AIRSIM_PORT}"
echo "  Render:     ${RENDER_MODE}"
echo "================================================================="
echo ""

# su (without -) preserves env vars like VK_ICD_FILENAMES from docker-compose
exec su carla -c "
export DISPLAY=${DISPLAY:-:1} XDG_RUNTIME_DIR=/tmp &&
cd ${REPO_DIR} && source .venv/bin/activate &&
exec ./CarlaUE4/Binaries/Linux/CarlaUE4-Linux-Shipping CarlaUE4 ${MAP} \
  ${RENDER_MODE} \
  -carla-rpc-port=${CARLA_PORT} \
  -quality-level=Epic \
  -unattended -nosound \
  ${CARLA_EXTRA} \
  > /workspace/CarlaAir/CarlaAir.log 2>&1"
