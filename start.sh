#!/bin/bash
# 启动 N 个 CarlaAir 实例
# 用法: bash start.sh [数量] [地图] [渲染模式]
# 示例: bash start.sh 3                    # 3 个有窗口实例
#       bash start.sh 2 Town10HD_Opt off   # 2 个无头实例
#       bash start.sh 1                    # 1 个 (等同于 docker compose up)

COUNT="${1:-1}"
MAP="${2:-Town10HD_Opt}"
HEADLESS="${3:-}"

if [ "$COUNT" -lt 1 ] || [ "$COUNT" -gt 5 ]; then
    echo "数量必须是 1-5"
    exit 1
fi

PORTS=(2000 3000 4000 5000 6000)
AIRSIM_PORTS=(41451 51451 61451 71451 81451)

# 构建启动命令
SERVICES=""
for ((i=0; i<COUNT; i++)); do
    SERVICES="$SERVICES carla$((i+1))"
done

# 设置环境变量
if [ "$HEADLESS" = "off" ]; then
    export RENDER_MODE="-RenderOffScreen"
else
    export RENDER_MODE="-windowed -ResX=1280 -ResY=720 -opengl4"
fi
export MAP="$MAP"

echo "启动 $COUNT 个实例 (地图: $MAP, 渲染: ${RENDER_MODE})"
echo "端口:"

for ((i=0; i<COUNT; i++)); do
    echo "  carla$((i+1)): CARLA=${PORTS[$i]}, AirSim=${AIRSIM_PORTS[$i]}"
done

# 删除同名旧容器（忽略错误）
for ((i=0; i<COUNT; i++)); do
    docker rm -f carla$((i+1)) 2>/dev/null
done

docker compose up -d $SERVICES
