## Summary

<!-- 用 1-3 条 bullet 说明这次改了什么。 -->
<!-- - 变更点 1 -->

## Impact

- [ ] 不涉及架构边界、目录职责、依赖方向或持久化格式变化。
- [ ] 涉及以上变化，已在说明中解释原因，并同步更新 `docs/architecture.md` 或 `docs/development.md`。
- [ ] 不涉及构建、发版或 CI 流程变化。
- [ ] 涉及构建、发版或 CI 流程变化，已同步 `docs/build.md`、`justfile` 与工作流。

## Test Plan

- [ ] `just check`（`just test` + `just build`）
- [ ] 构建/发版变更时：`just inspect`，必要时 `just package`
- [ ] 界面变更时：`just dev` 并检查目标 macOS 版本
- [ ] 未运行某项检查时，已在下方说明原因。

未运行检查说明：

<!-- 如果没有跑某项，在这里写原因；没有则写“无”。 -->

## Checklist

- [ ] PR 标题使用 Conventional Commits。
- [ ] 没有提交 `.build/`、`dist/` 或本地打包产物。
- [ ] 没有手改 release-please 维护的 `CHANGELOG.md`。
- [ ] 保留了 `LICENSE` 与第三方许可声明。
