# __PROJECT__

__ONE_LINER__

代码只在 Windows 侧的 git worktree 中读写。所有构建、静态检查和测试都在 WSL 镜像目录中执行。

## 先读什么

（如果是已有仓库，把仓库自带的权威文档列在前面，例如 `CLAUDE.md`、`CONSTITUTION.md`、`CONTRIBUTING.md`；全新仓库没有就删掉本行。）

- `GLOSSARY.md`（存在时）：领域术语。对话、工单、测试和文档只使用这里定义的名称。
- `docs/adr/`（存在时）：已确认的架构决策。
- `docs/agents/issue-tracker.md`：本地 `.scratch/<feature>/` 工单、地图与依赖规则。
- `docs/agents/domain.md`：领域文档读取规则。

## 本地文件（不进 git）

以下路径由 `.git/info/exclude` 排除，不要执行 `git clean -fdx`：本文件、`HINTS.md`、`GLOSSARY.md`、`.agents/`、`.scratch/`、`.worktrees/`、`docs/adr/`、`docs/agents/`、`scripts/_*`、`tmp/`。（若其中某项已被仓库跟踪，从本清单中删除。）

## 红线

- 未经用户明确同意，不得合并 PR，不得把 draft PR 标为 ready。（无远端时：未经用户明确同意，不得将集成分支并入主分支。）
- 不在主分支直接提交或推送；所有代码改动必须经 worktree 与集成分支进入主分支。
- 集成分支 `feat/<feature>` 只做快进和合入主分支的合并提交，不 rebase，不强推。
- 密钥与凭据不进 git（`.env`、`.env.*`、凭据目录）；日志和输出中必须脱敏。
- 文档冲突保留两边；若同一词条/段落双方都改，或代码/测试/配置冲突，立刻中止 rebase 并停下问用户。
- 想法和结构移动方案先交用户确认，批准后再落文件、再改代码。

（项目专属红线追加在这里；没有就删掉本行。）

## 分支与 worktree

- 主分支：`__PRIMARY_BRANCH__`
- 集成分支：`feat/<feature>`，工作树在 `__REPO__\.worktrees\feat\<feature>`
- 工单分支：`<feature>/<NN>-<slug>`，工作树在 `__REPO__\.worktrees\<feature>\<NN>-<slug>`，永不推送，合并后清理
- 会话开在主工作树 `__REPO__`。读写源码和执行 git 一律使用 worktree 的绝对路径（或 `git -C`），禁止依赖相对路径误改主工作树。

## 构建、验证与锁

全量构建、测试、冷验证和工单合入通过 `scripts/_with-lock.ps1` 获取整机全局验证锁（同一时刻整台机器只跑一个重型 WSL 验证）。读写本地工单文件使用 `-Lock tracker`。命令在主工作树执行：

| 操作 | 命令 |
| --- | --- |
| 工单全量验证（增量镜像） | `pwsh -NoProfile -File scripts/_with-lock.ps1 -CommandLine "wsl.exe -d __DISTRO__ --cd '__REPO__' --exec bash scripts/_verify-worktree.sh tickets/<feature>/<ticket> incremental"` |
| 功能块冷验证（干净镜像） | `pwsh -NoProfile -File scripts/_with-lock.ps1 -CommandLine "wsl.exe -d __DISTRO__ --cd '__REPO__' --exec bash scripts/_verify-worktree.sh features/<feature> clean"` |
| 工单合入集成分支 | `pwsh -NoProfile -File scripts/_merge-ticket.ps1 -Feature <feature> -Ticket <NN>-<slug>` |
| PR 合入后收尾清理（有远端） | `pwsh -NoProfile -File scripts/_merge-sync.ps1 -Feature <feature> -PullRequest <number>` |

- 验证入口：`__VERIFY_ENTRY__`（在 WSL 镜像 `~/build/__PROJECT__/<slot>/src` 中运行，构建产物写入 `$XV_BUILD_DIR`）。
- 仅跑单个测试文件或子集时，使用下述定向命令，无需占用全局验证锁：`__SUBSET_CMD__`
- 调用 WSL 时先设 `$env:WSL_UTF8 = '1'`；禁止用 Windows git 操作 `\\wsl.localhost\` 下的路径。
- （可选，仅启用 WSL clone 时保留）持久运行/E2E 克隆位于 `__WSL_CLONE__`。

## 模型配置

不同职责使用各自指定的模型与推理强度（填 `inherit` 表示沿用当前会话默认模型）：

| 用途 | 模型与推理强度 | 备注 |
| --- | --- | --- |
| 执行工单（`run-ticket`、`prototype`、`task`） | `__EXEC_MODEL__` | `dispatch-tickets` 调 `t3_thread_launch` 时通过 `modelSelection` 传入 |
| 规划讨论（`grilling` 工单） | `__GRILLING_MODEL__` | `dispatch-tickets` 启动 `grilling` 线程时传入 |
| 调研（`research` 工单与会话内调研 subagent） | `__RESEARCH_MODEL__` | `__RESEARCH_LIMIT__` |
| 代码评审（`code-review` 双轴 subagent） | `__REVIEW_MODEL__` | `code-review` 及 `run-ticket` 评审阶段并行拉起时使用 |

## 项目工作流定制

（默认遵循 `.agents/skills/` 中的通用流程：功能块所有工单在本地合入 `feat/<feature>`，等用户确认收尾后再冷验证并开 draft PR。仅在这里写本项目对通用流程的覆盖项，例如：独立设计仓库路径、首单即开 draft PR、模拟盘/E2E 手工验收门槛、PR 合并责任人等；无覆盖项则写“无”。）

## Agent skills

### Issue tracker

Local Markdown files under `.scratch/<feature-slug>/`. See `docs/agents/issue-tracker.md`.

### Domain docs

__DOMAIN_LAYOUT_SUMMARY__ See `docs/agents/domain.md`.

## 语言规则

- 与用户对话：English.
- 本地 `.scratch/` 工单、spec、地图：中文。
- 进仓库的工程文字（提交信息、代码标识符、PR 标题与正文、ADR）：__REPO_TEXT_LANG__。

## 编码规范

`code-review` 的 Standards 轴读取本节（与仓库已有的规范文件一起生效）：

- 语言与工具链：__TOOLCHAIN_STANDARDS__
- 目录与测试布局：__LAYOUT_STANDARDS__
- 外部依赖与测试替身：只在系统边界使用替身，内部模块与协作者保持真实。
- 文本编码：进仓库的文本文件统一 UTF-8、LF。
