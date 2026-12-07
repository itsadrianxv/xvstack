# __PROJECT__ 个人工作流备忘（仅给人看）

本文件只给人类看，agent 不读取。用于快速提醒自己在这个仓库里怎么推进日常开发。

## 基本信息

- Windows 主工作树：`__REPO__`
- 远端仓库：`__REMOTE__`
- WSL 镜像构建目录：`~/build/__PROJECT__/`
- 持久 WSL clone：`__WSL_CLONE__`
- 常规设计文档位置：`__DESIGN_DOCS__`

## 日常推进步骤

1. **规划一个功能块**
   - 小功能（单会话能谈清）：在主工作树开新会话，调用 `$grill-with-docs`，澄清完顺接 `$to-spec` 和 `$to-tickets`。
   - 大功能 / 需跨会话先调研：在主工作树开新会话，调用 `$wayfinder`，用 `.scratch/<feature>/map.md` 分轮推进并发布工单。
2. **建集成分支 worktree（每个功能块一次）**
   - `git -C __REPO__ pull --ff-only`（有远端时）
   - `git -C __REPO__ worktree add -b feat/<feature> .worktrees/feat/<feature> __PRIMARY_BRANCH__`
3. **并行跑工单**
   - 自动派工：在主工作树开会话运行 `$dispatch-tickets <feature> [并发上限，默认 3]`。
   - 手动跑单张实现票：`$run-ticket .scratch/<feature>/issues/<NN>-<slug>.md`。
4. **功能块收尾与合并**
   - 全部工单完成后，确认功能块收尾；在 WSL 跑一次干净冷验证（`features/<feature> clean`）。
   - 有远端时：推送 `feat/<feature>`，开 draft PR，人工验收后标记 ready 并合并，最后跑 `pwsh -NoProfile -File scripts/_merge-sync.ps1 -Feature <feature> -PullRequest <编号>` 收尾。
   - 无远端时：人工确认后本地快进合并进 `__PRIMARY_BRANCH__`，再手动清理 worktree 和镜像。
5. **复盘**
   - 某个功能块或会话走弯路后，运行 `$retro`，把稳定教训沉淀回 `AGENTS.md` 或 xvstack。

## 本仓库专属备忘

（记你自己的手动操作提醒，例如：谁负责合并 PR、是否需要在模拟盘或真机手工验证、怎么跑 E2E、哪些文件禁止修改等。）
