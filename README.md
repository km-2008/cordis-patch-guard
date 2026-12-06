# cordis-patch-guard

DSH 桌面端保存设置时，会**整份重写** profile 配置 `cordis.patch.yml`，只保留它自己有表单的那几条，你手写的条目（额外的 MCP、自定义 agent preset、额外的 ui-settings 行）会被静默丢掉。

这个脚本把它们补回来 —— **合并，不是覆盖**：外壳写进去的设置值保留，只把缺掉的自定义条目追加回去。

## 一行用法

```powershell
# 先存一份已知好快照（只在第一次做，或你主动改过配置之后）
powershell -ExecutionPolicy Bypass -File .\guard-cordis-patch.ps1 -RefreshSnapshot

# 平时只需要这一条：检查 + 修复
powershell -ExecutionPolicy Bypass -File .\guard-cordis-patch.ps1 -Fix
```

## 它到底改了什么

| 文件 | 作用 |
|---|---|
| `guard-cordis-patch.ps1` | 检查 / 合并修复 / 刷新快照 |
| `restore-cordis-patch.ps1` | 整体回滚到快照（粗暴版，不合并） |
| `watch-cordis-patch.ps1` | 常驻守护：文件一变就等 4 秒，然后自动调 guard -Fix |
| `cordis.patch.yml.known-good` | 快照。**不入库**，你自己生成 |

## 判定规则

外壳自己管理的 5 个顶层条目（`ui-settings-account` / `ui-chat` / `ui-settings` / `agent-preset-registry` / `agent-default-model`）不碰。

**快照里存在、live 里消失、且不属于上面 5 个的任何条目**，都当作你的自定义条目，原样补回。脚本永远不会新增快照里没有的东西。

判定键同时支持 `id:` 和 `insert:` 两种写法。想自己指定保护哪些键，用 `-CustomKeys a,b`。

## 退出码

| 码 | 含义 |
|---|---|
| 0 | 全部自定义条目都在 |
| 1 | 刚做了合并（有东西被补回） |
| 2 | 有漂移（`-Check` 只看不动时） |
| 3 | 快照不存在，先去 `-RefreshSnapshot` |
| 4 | `-RefreshSnapshot` 被拒：live 还缺条目，先 `-Fix` |

合并和回滚前都会把当前文件备份成 `cordis.patch.yml.bak-guard-<时间>` / `.bak-restore-<时间>`，**不覆盖证据**。

## 常驻守护（可选）

```powershell
# 后台静默跑
powershell -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File .\watch-cordis-patch.ps1

# 停掉：在这个目录建一个空文件
New-Item .\watch-cordis-patch.stop -ItemType File
```

profile 配置是热重载的，合并后**不用重启 DSH**。

要开机自启，把上面的命令做成快捷方式丢进 `shell:startup`。

## 换 profile

默认守 `~/.dsh/profiles/desktop`。其它 profile 传名字：

```powershell
.\guard-cordis-patch.ps1 -Profile web -Fix
```

## 边界

- 只处理**顶层 YAML 序列**（`- ` 开头的块），不解析嵌套结构、不做 YAML 语法校验。
- 快照是把整份文件存下来，含你的模型名、路径等设置值。`guard.log` 记时间戳和条目名，不记内容。
- 这是绕过外壳行为的补丁，不是根治。外壳哪天改成增量写配置，这套就可以退休。

## License

MIT
