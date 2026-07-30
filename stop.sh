#!/bin/bash
# 停止并删除 N 个 CarlaAir 实例（默认全部 5 个）
# 用法: bash stop.sh      # 停止全部
#       bash stop.sh 3    # 只停止前 3 个

COUNT="${1:-5}"
SERVICES=""
for ((i=0; i<COUNT; i++)); do
    SERVICES="$SERVICES carla$((i+1))"
done

echo "停止: $SERVICES"
docker compose stop $SERVICES
docker compose rm -f $SERVICES
