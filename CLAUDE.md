# CLAUDE_1 — CarlaAir Docker 化踩坑记录
## 总任务
你的任务最终是做出一个可复用，可迁移到其他机器上运行的部署了CarlaAIr的docker,所以**拒绝一切**为了适应本机器而做出的临时设计！！
### 最终验收标准
* 在删除所有本地缓存后，使用docker compose up仍然可以部署好所有环境
* 所有软件环境全部实现自给自足，不依赖宿主机的拷贝或者宿主机的特定软件包
## GPU / 渲染

### 1. Dual-GPU (Optimus) + Docker = GLX 跨 GPU 崩溃

**现象**：Intel 集显驱动 X11、NVIDIA 独显做渲染的笔记本上，Docker 内任何 GPU
渲染（Vulkan/OpenGL/EGL）都 segfault，日志：`NV-GLX BadMatch`。

**根因**：nvidia-container-toolkit 不支持 Optimus 的 GLX 跨 GPU 帧传输
（需要内核级 DMA-BUF 和 PRIME 同步，toolkit 没暴露）。宿主机 `on-demand`
模式靠 `__NV_PRIME_RENDER_OFFLOAD=1` 正常，但 Docker 里无效。

**解决**：`sudo prime-select nvidia` 切成纯独显，重启 X11。

### 2. DISPLAY 默认值不能写死 `:0`

**现象**：`docker-compose.yml` 里 `DISPLAY=${DISPLAY:-:0}`，但宿主机 DISPLAY 是 `:1`。

**解决**：默认值改为 `:1`，或让用户通过环境变量传入。

### 3. Vulkan passthrough 在 nvidia-container-toolkit 上不完善

**现象**：`VK_ICD_FILENAMES` 正确、ICD 文件存在、符号全在，但
`vkCreateInstance` 返回 `ERROR_INCOMPATIBLE_DRIVER`。Driver 595.84，
多个 GitHub Issue 和 NVIDIA 论坛确认此问题，非个案。

**解决**：Docker 里用 `-opengl4`，放弃 Vulkan。等 toolkit 更新后再试。

### 4. UE4 拒绝 root 运行

**现象**：`Refusing to run with the root privileges`。

**解决**：entrypoint 里必须 `su carla -c "..."` 启动二进制，且用 `su` 不用
`su -`（后者会清环境变量）。

### 5. CarlaUE4 依赖 Engine/ 下的 PhysX .so

**现象**：`libApexFramework.so: cannot open shared object file`。

**根因**：Git 仓库只有骨架 Engine（186MB，7 个 PhysX .so），完整 Engine
（~17GB）在 HuggingFace Release 包里。deploy 脚本从 HF 下载后
rsync 拷贝 Engine/，但 rsync 错误被 `2>/dev/null` 吞掉，拷贝失败也静默继续，
后续清理又把下载缓存删了，Engine/ 丢失。

**解决**：rsync 不去掉 stderr；拷贝后验证目标路径确实存在再继续。

---

## deploy_carlaair.sh 脚本 Bug

### 6. `uv python install` 后 python3.10 不在 PATH

**Bug 位置**：Step 5，第 476 行附近。

```bash
uv python install "${PYTHON_VERSION}"  # 安装到 ~/.local/share/uv/python/...
PYTHON_CMD="python3.10"                # ← 这个路径不在 PATH 里！
ok "Python: $(${PYTHON_CMD} --version)" # ← 崩
```

**修复**：
```bash
PYTHON_CMD=$(uv python find "${PYTHON_VERSION}" 2>/dev/null || echo "python${PYTHON_VERSION}")
```

### 7. AirSim 用 editable install 装完就删源码

**Bug 位置**：Step 7。

```bash
uv pip install -e . --no-build-isolation   # editable install → 指向 .airsim_build
# ...
rm -rf "${AIRSIM_BUILD_DIR}"               # 删源码 → import 炸
```

**根因**：`pip install -e .` 创建的是符号链接到源码的 `.pth` 文件，不是真正
复制到 site-packages。删源码后 Python 找不到 airsim 模块。

**修复**：优先用非 editable 安装（`uv pip install . --no-build-isolation`），
只在非 editable 失败时才 fallback 到 editable，且 editable 成功则不删源码。

### 8. `huggingface-cli` 已废弃

**Bug 位置**：Step 4，下载方法 1。

新版 `huggingface_hub` 中 `huggingface-cli` 已被 `hf` 替代。
旧命令直接报错退出，不会 fallback 到 wget（因为 `check_cmd huggingface-cli`
返回 true——二进制存在只是功能废止）。

**修复**：脚本里所有 `huggingface-cli` 替换为 `hf`，`--resume-download` →
`--resume`。

### 9. HuggingFace 下载无重试机制

**现象**：CDN token 有时效性、中国网络不稳定。`wget` 只顺序试 6 个文件名，
一旦全部 404/超时就放弃。

**建议**：加上 `wget --tries=3 --timeout=30` 重试参数；考虑支持手动指定本地
文件路径跳过下载。

---

## Docker 基础设施

### 10. Volume 命名不一致导致数据丢失

docker-compose 的 volume name 是 `{项目名}_{volume名}`，项目名来自目录名。
如果目录名是 `carlaAir_docker`，volume 全名是 `carlaair_docker_carlaair_project`。
在不同目录下 `docker compose up` 会创建不同 volume，以为丢了数据。

**解决**：在 `docker-compose.yml` 里显式指定 volume name，或固定工作目录。

### 11. `.carlaair_download` 下载缓存不清理 = 24GB 浪费

deploy 脚本在成功后 `rm -rf ${TMP_DIR}`，但如果后续步骤（Step 5-8）
失败，脚本退出，entrypoint 的 `else exec bash` 不会清理。

**修复**：entrypoint 里 deploy 成功后加 `rm -rf .carlaair_download .airsim_build`。

### 12. `.debug` 符号文件 = 1.6GB 浪费

`CarlaUE4-Linux-Shipping.debug` 运行时不需要。

**修复**：entrypoint 里 deploy 后 `rm -f *.debug`。

### 13. Volume 内文件权限问题

Volume 挂载后文件 owner 是宿主机用户（uid 1000 = shuning），容器内 carla
用户也是 uid 1000，一般没问题。但 `docker cp` 进去的文件可能是 root 所有，
导致 `su carla -c` 启动 CarlaUE4 时写日志失败。

**解决**：launch 前 `chown -R carla:carla ${REPO_DIR}`。

### 14. `/tmp` 被 Claude Code 工具日志填满

每次 Bash/Monitor/Background 调用在 `/tmp/claude-1000/` 下写输出文件，
长时间调试后 /tmp 满了，所有工具无法工作（ENOSPC）。

**解决**：定期 `rm -rf /tmp/claude-1000/`。

---

## 快速排查清单（下次遇到类似问题）

```bash
# GPU 模式
prime-select query                    # 必须是 nvidia

# DISPLAY
echo $DISPLAY; ls /tmp/.X11-unix/    # 必须匹配

# Docker Vulkan 测试
docker run --rm --gpus all --entrypoint bash carlaair:v0.1.7 \
  -c "vulkaninfo --summary 2>&1 | grep deviceName"

# Docker OpenGL 测试
docker run --rm --gpus all -e DISPLAY=$DISPLAY \
  -v /tmp/.X11-unix:/tmp/.X11-unix:rw --entrypoint bash carlaair:v0.1.7 \
  -c "apt install -y mesa-utils && glxinfo | grep 'OpenGL vendor'"

# 二进制依赖检查
ldd CarlaUE4/Binaries/Linux/CarlaUE4-Linux-Shipping | grep "not found"

# Volume 状况
docker system df                      # 查看空间占用
docker volume ls                      # 确认 volume 未被 prune

# 部署日志
docker logs carlaair | tr '\r' '\n' | grep -E "✓|✗|Step|FAIL|Error"
```
# Repository Guidelines

## Project Structure & Module Organization

CARLA-Air combines CARLA, AirSim, and Unreal Engine integration. Core C++ sources and tests are under `LibCarla/source/`; Unreal content and blueprints live in `Content/`. Build and maintenance scripts are in `Util/BuildTools/` and `Util/`. Python user-facing examples are in `examples/`, with ROS 2 examples in `examples/ros2/`. The distributable layout and source-build notes are under `CarlaAir_Release/`; use `docs/` for documentation assets and PDFs. Runtime settings are JSON files such as `AirSimConfig/settings.json`.

## Build, Test, and Development Commands
# Repository Guidelines

## Project Structure & Module Organization

CARLA-Air combines CARLA, AirSim, and Unreal Engine integration. Core C++ sources and tests are under `LibCarla/source/`; Unreal content and blueprints live in `Content/`. Build and maintenance scripts are in `Util/BuildTools/` and `Util/`. Python user-facing examples are in `examples/`, with ROS 2 examples in `examples/ros2/`. The distributable layout and source-build notes are under `CarlaAir_Release/`; use `docs/` for documentation assets and PDFs. Runtime settings are JSON files such as `AirSimConfig/settings.json`.

## Build, Test, and Development Commands

For the supported binary workflow, run `bash env_setup/setup_env.sh`, activate `carlaAir`, then run `bash env_setup/test_env.sh` to validate Python, CARLA, and AirSim dependencies. Launch a map with `./CarlaAir.sh Town10HD`, then run an example such as `python3 examples/quick_start_showcase.py` in another terminal.

Source builds require the customized UE4/CARLA environment described in `CarlaAir_Release/source/BUILD_GUIDE.md`. Common targets are `make CarlaUE4Editor ARGS="-module=AirSim"`, `make CarlaUE4Editor ARGS="-module=Carla"`, and `make launch`. Use `make package ARGS="--config=Shipping --no-zip"` for a shipping package.

## Coding Style & Naming Conventions

Follow the local style of the file being changed. Python uses four-space indentation, `snake_case` functions and variables, and descriptive runnable example names such as `record_drone.py`. C++ follows the existing CARLA style: two-space indentation within namespaces, PascalCase types, and `snake_case` helpers. Format C++ with the repository configuration at `Util/Formatting/clang-format`; do not introduce an unrelated formatter. Keep generated Unreal assets and configuration changes minimal and intentional.

# Behavioural Guides
# Repository Guidelines

## Project Structure & Module Organization

CARLA-Air combines CARLA, AirSim, and Unreal Engine integration. Core C++ sources and tests are under `LibCarla/source/`; Unreal content and blueprints live in `Content/`. Build and maintenance scripts are in `Util/BuildTools/` and `Util/`. Python user-facing examples are in `examples/`, with ROS 2 examples in `examples/ros2/`. The distributable layout and source-build notes are under `CarlaAir_Release/`; use `docs/` for documentation assets and PDFs. Runtime settings are JSON files such as `AirSimConfig/settings.json`.

## Build, Test, and Development Commands

For the supported binary workflow, run `bash env_setup/setup_env.sh`, activate `carlaAir`, then run `bash env_setup/test_env.sh` to validate Python, CARLA, and AirSim dependencies. Launch a map with `./CarlaAir.sh Town10HD`, then run an example such as `python3 examples/quick_start_showcase.py` in another terminal.

Source builds require the customized UE4/CARLA environment described in `CarlaAir_Release/source/BUILD_GUIDE.md`. Common targets are `make CarlaUE4Editor ARGS="-module=AirSim"`, `make CarlaUE4Editor ARGS="-module=Carla"`, and `make launch`. Use `make package ARGS="--config=Shipping --no-zip"` for a shipping package.

## Coding Style & Naming Conventions

Follow the local style of the file being changed. Python uses four-space indentation, `snake_case` functions and variables, and descriptive runnable example names such as `record_drone.py`. C++ follows the existing CARLA style: two-space indentation within namespaces, PascalCase types, and `snake_case` helpers. Format C++ with the repository configuration at `Util/Formatting/clang-format`; do not introduce an unrelated formatter. Keep generated Unreal assets and configuration changes minimal and intentional.

# Behavioural Guides

## 1. Think Before Coding

**Don't assume. Don't hide confusion. Surface tradeoffs.**

Before implementing:
- State your assumptions explicitly. If uncertain, ask.
- If multiple interpretations exist, present them - don't pick silently.
- If a simpler approach exists, say so. Push back when warranted.
- If something is unclear, stop. Name what's confusing. Ask.

## 2. Simplicity First

**Minimum code that solves the problem. Nothing speculative.**

- No features beyond what was asked.
- No abstractions for single-use code.
- No "flexibility" or "configurability" that wasn't requested.
- No error handling for impossible scenarios.
- If you write 200 lines and it could be 50, rewrite it.

Ask yourself: "Would a senior engineer say this is overcomplicated?" If yes, simplify.

## 3. Surgical Changes

**Touch only what you must. Clean up only your own mess.**

When editing existing code:
- Don't "improve" adjacent code, comments, or formatting.
- Don't refactor things that aren't broken.
- Match existing style, even if you'd do it differently.
- If you notice unrelated dead code, mention it - don't delete it.

When your changes create orphans:
- Remove imports/variables/functions that YOUR changes made unused.
- Don't remove pre-existing dead code unless asked.

The test: Every changed line should trace directly to the user's request.

## 4. Goal-Driven Execution

**Define success criteria. Loop until verified.**

Transform tasks into verifiable goals:
- "Add validation" → "Write tests for invalid inputs, then make them pass"
- "Fix the bug" → "Write a test that reproduces it, then make it pass"
- "Refactor X" → "Ensure tests pass before and after"

For multi-step tasks, state a brief plan:
```
1. [Step] → verify: [check]
2. [Step] → verify: [check]
3. [Step] → verify: [check]
```

Strong success criteria let you loop independently. Weak criteria ("make it work") require constant clarification.

---

**These guidelines are working if:** fewer unnecessary changes in diffs, fewer rewrites due to overcomplication, and clarifying questions come before implementation rather than after mistakes.

## 1. Think Before Coding

**Don't assume. Don't hide confusion. Surface tradeoffs.**

Before implementing:
- State your assumptions explicitly. If uncertain, ask.
- If multiple interpretations exist, present them - don't pick silently.
- If a simpler approach exists, say so. Push back when warranted.
- If something is unclear, stop. Name what's confusing. Ask.

## 2. Simplicity First

**Minimum code that solves the problem. Nothing speculative.**

- No features beyond what was asked.
- No abstractions for single-use code.
- No "flexibility" or "configurability" that wasn't requested.
- No error handling for impossible scenarios.
- If you write 200 lines and it could be 50, rewrite it.

Ask yourself: "Would a senior engineer say this is overcomplicated?" If yes, simplify.

## 3. Surgical Changes

**Touch only what you must. Clean up only your own mess.**

When editing existing code:
- Don't "improve" adjacent code, comments, or formatting.
- Don't refactor things that aren't broken.
- Match existing style, even if you'd do it differently.
- If you notice unrelated dead code, mention it - don't delete it.

When your changes create orphans:
- Remove imports/variables/functions that YOUR changes made unused.
- Don't remove pre-existing dead code unless asked.

The test: Every changed line should trace directly to the user's request.

## 4. Goal-Driven Execution

**Define success criteria. Loop until verified.**

Transform tasks into verifiable goals:
- "Add validation" → "Write tests for invalid inputs, then make them pass"
- "Fix the bug" → "Write a test that reproduces it, then make it pass"
- "Refactor X" → "Ensure tests pass before and after"

For multi-step tasks, state a brief plan:
```
1. [Step] → verify: [check]
2. [Step] → verify: [check]
3. [Step] → verify: [check]
```

Strong success criteria let you loop independently. Weak criteria ("make it work") require constant clarification.

---

**These guidelines are working if:** fewer unnecessary changes in diffs, fewer rewrites due to overcomplication, and clarifying questions come before implementation rather than after mistakes.

For the supported binary workflow, run `bash env_setup/setup_env.sh`, activate `carlaAir`, then run `bash env_setup/test_env.sh` to validate Python, CARLA, and AirSim dependencies. Launch a map with `./CarlaAir.sh Town10HD`, then run an example such as `python3 examples/quick_start_showcase.py` in another terminal.

Source builds require the customized UE4/CARLA environment described in `CarlaAir_Release/source/BUILD_GUIDE.md`. Common targets are `make CarlaUE4Editor ARGS="-module=AirSim"`, `make CarlaUE4Editor ARGS="-module=Carla"`, and `make launch`. Use `make package ARGS="--config=Shipping --no-zip"` for a shipping package.

## Coding Style & Naming Conventions

Follow the local style of the file being changed. Python uses four-space indentation, `snake_case` functions and variables, and descriptive runnable example names such as `record_drone.py`. C++ follows the existing CARLA style: two-space indentation within namespaces, PascalCase types, and `snake_case` helpers. Format C++ with the repository configuration at `Util/Formatting/clang-format`; do not introduce an unrelated formatter. Keep generated Unreal assets and configuration changes minimal and intentional.

# Behavioural Guides

## 1. Think Before Coding

**Don't assume. Don't hide confusion. Surface tradeoffs.**

Before implementing:
- State your assumptions explicitly. If uncertain, ask.
- If multiple interpretations exist, present them - don't pick silently.
- If a simpler approach exists, say so. Push back when warranted.
- If something is unclear, stop. Name what's confusing. Ask.

## 2. Simplicity First

**Minimum code that solves the problem. Nothing speculative.**

- No features beyond what was asked.
- No abstractions for single-use code.
- No "flexibility" or "configurability" that wasn't requested.
- No error handling for impossible scenarios.
- If you write 200 lines and it could be 50, rewrite it.

Ask yourself: "Would a senior engineer say this is overcomplicated?" If yes, simplify.

## 3. Surgical Changes

**Touch only what you must. Clean up only your own mess.**

When editing existing code:
- Don't "improve" adjacent code, comments, or formatting.
- Don't refactor things that aren't broken.
- Match existing style, even if you'd do it differently.
- If you notice unrelated dead code, mention it - don't delete it.

When your changes create orphans:
- Remove imports/variables/functions that YOUR changes made unused.
- Don't remove pre-existing dead code unless asked.

The test: Every changed line should trace directly to the user's request.

## 4. Goal-Driven Execution

**Define success criteria. Loop until verified.**

Transform tasks into verifiable goals:
- "Add validation" → "Write tests for invalid inputs, then make them pass"
- "Fix the bug" → "Write a test that reproduces it, then make it pass"
- "Refactor X" → "Ensure tests pass before and after"

For multi-step tasks, state a brief plan:
```
1. [Step] → verify: [check]
2. [Step] → verify: [check]
3. [Step] → verify: [check]
```

Strong success criteria let you loop independently. Weak criteria ("make it work") require constant clarification.

---

**These guidelines are working if:** fewer unnecessary changes in diffs, fewer rewrites due to overcomplication, and clarifying questions come before implementation rather than after mistakes.


