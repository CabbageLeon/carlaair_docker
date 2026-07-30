
一键部署 CarlaAir 仿真环境到 Docker，自动下载 CarlaUE4 二进制、配置 Python 环境和 AirSim。

前置要求

- Ubuntu 22.04 / 24.04
- NVIDIA 显卡 + 驱动（prime-select query 必须是 nvidia）
- 至少 50GB 磁盘空间
  
## 1. 安装 Docker
``` bash
curl -fsSL https://get.docker.com | sudo bash
sudo usermod -aG docker $USER
newgrp docker # 执行后重新登陆或重启，否则docker相关的指令用sudo运行
```
## 2. 配置 GPU 透传
```bash
curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey | \
  sudo gpg --dearmor -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg
curl -s -L https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list | \
  sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' | \
  sudo tee /etc/apt/sources.list.d/nvidia-container-toolkit.list

sudo apt update && sudo apt install -y nvidia-container-toolkit
sudo nvidia-ctk runtime configure --runtime=docker
sudo systemctl restart docker
```
## 3. 检查 DISPLAY
``` bash
echo $DISPLAY          # 记住这个值，如果是 :0 需要修改 docker-compose.yml
ls /tmp/.X11-unix/
```
##启动
``` bash
# 创建容器
git clone git@github.com:CabbageLeon/carlaair_docker.git
cd carlaair_docker
#给脚本添加可执行权限
chmod 777 * 
cd docker 
chmod 777 *
# 构建容器
docker compose up
```
首次启动会：
1. 构建 Docker 镜像（~1 分钟）
2. 克隆 CarlaAir 仓库（~3 分钟）
3. 下载 CarlaUE4 二进制 ~6.4GB（取决于网速）
4. 配置 Python 环境和 venv
5. 启动 CarlaUE4
  
之后再次 docker compose up 会直接启动 UE4，不再重复下载。

## 进入容器&开发

### 进入容器

在容器运行时，新开终端进入：
```bash
docker exec -it carlaair bash
```
容器内直接是 root 权限，不需要 sudo。激活 Python 环境：
```bash
cd /workspace/CarlaAir
source .venv/bin/activate
python -c "import carla; import airsim; print('ok')"
```
要以 carla 用户身份进入（和 UE4 进程相同用户）：
```bash
docker exec -it carlaair su carla -c bash
```
### 开发
开发目录在/workspace/src下，此目录挂载在宿主机，重启不丢失
### 启动&停止
```bash
bash start.sh n #(n为启动的容器实例数量)
bash stop.sh #停止所有容器
```