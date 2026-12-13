# Port Atlas

Port Atlas 是一个仅在本机运行的端口态势仪表盘。它读取当前计算机的 TCP/UDP 端点，把 `0–65535` 聚合为 12 个固定区段，并显示监听端口、连接状态、近期新增频率、应用名称和经过筛选的观察信号。

## 功能

- 12 个固定端口区段，按操作系统使用不同的标准/临时端口分布。
- 实时显示监听端口、占用端口、活动端点和新增连接频率。
- 将 PID、进程名、产品名、公司信息和常见软件家族转换为普通用户可理解的应用名称。
- 按应用身份、绑定范围、端口语义、进程类别和历史变化综合评分，检查新增外部监听和异常增长。
- 提供低噪声、平衡、高覆盖三档观察阈值，可在不重置观察基线的情况下即时切换。
- 点击区段查看完整端口列表；点击信号查看连接、进程、地址和风险依据。
- 外部监听按系统服务、应用软件和未识别应用分类查看。
- 三档观察状态：保持观察、暂停观察、停止观察。
- 仅监听 `127.0.0.1`，不把页面暴露到局域网。
- 页面隐藏时停止轮询；重新可见时立即恢复，减少后台 CPU 和系统调用。
- 多个标签页或快速刷新会复用短时间内已生成的快照，避免重复推进观察基线。

## 平台支持

| 平台 | 采集方式 | 最低要求 | 状态 |
| --- | --- | --- | --- |
| Windows | IP Helper API；失败时使用 `netstat` | Windows PowerShell 5.1 或 PowerShell 7 | 实机与 CI 测试 |
| Linux | `ss -H -tuanp` | PowerShell 7、iproute2 | CI 实机测试 |
| macOS | `lsof -nP -iTCP -iUDP -FpcPnT` | PowerShell 7、系统自带 `lsof` | CI 实机测试 |

CI 会在三个平台启动真实本地服务并执行采集、规则和端到端检查。解析器同时使用固定夹具覆盖格式变化。

## 启动

### Windows

双击：

```text
Start-PortAtlas.cmd
```

浏览器会打开 `http://127.0.0.1:18765/`。

### Linux / macOS

```bash
chmod +x start-port-atlas.sh stop-port-atlas.sh
./start-port-atlas.sh
```

如果系统已有 `pwsh`，也可以直接运行：

```powershell
pwsh -NoProfile -File scripts/control.ps1 -Action start
```

指定其他端口：

```powershell
pwsh -NoProfile -File scripts/control.ps1 -Action start -Port 19000
```

停止本地服务：

```powershell
pwsh -NoProfile -File scripts/control.ps1 -Action stop
```

## 观察状态

- `保持观察`：持续采样并更新仪表盘。
- `暂停观察`：中止当前采样，保留现有结果；恢复后继续同一会话。
- `停止观察`：结束当前会话并重置观察基线；再次保持观察时重新开始。

关闭页面后不会继续产生新采样，但本地服务进程仍会等待下一次打开。使用停止脚本可完全关闭服务。
页面切到后台时同样会暂停前端采样，恢复页面后自动继续。

## 观察阈值

观察信号面板提供三档阈值：

- `低噪声`：优先查准率，长时间后台观察时减少已知开发、同步和系统行为干扰。
- `平衡`：默认档位，兼顾日常查准率与召回率。
- `高覆盖`：保留更多低分候选，适合排障、应急核查或需要更高召回率的场景。

切换阈值只改变候选信号的显示和风险等级，不会推进采样基线，也不会丢弃同一会话中已经观察到的候选。

## 本地端口历史

Port Atlas 会在项目一级目录的 `runtime-data/` 中维护
`application-port-history.json`，记录应用使用过的本地监听端口、协议、地址、首末观察时间和计数。
该文件不会记录远程 IP、连接内容或网络数据包，并已加入 `.gitignore`。

观察信号会结合历史判断：

- 应用是否首次出现。
- 未知应用是否首次出现。
- 已知应用是否开始使用其历史中未出现过的端口。
- 端口是否首次进入全局历史。
- 应用是否在短时间内快速轮换多个新监听端口。

端口历史信息与“外部监听概况”同级显示，并展示记录文件的绝对路径和“打开记录目录”按钮。
右上角观察控制统一为“保持观察”“暂停观察”“清除观察”：暂停保留当前结果和历史；
清除会同时清空当前观察结果、重置观察基线并将历史文件归零。再次保持观察时从零建立新的基线。
删除 `runtime-data/` 后，服务会在下一次采样时自动重新创建它。

使用 `Stop-PortAtlas.cmd`、`stop-port-atlas.sh` 或停止控制脚本只会正常结束本地服务，
不会删除或清空端口历史文件。

## 规则配置

- `config/port-profiles.json`：Windows、Linux、macOS 和通用端口区段。
- `config/signal-rules.json`：系统进程、浏览器进程、采样阈值和降噪规则。
- `config/app-aliases.json`：各平台的应用名称映射。
- `config/known-services.json`：常见服务端口说明。

规则说明见 [docs/rules.md](docs/rules.md)，应用名称识别和手动编辑方式见
[docs/application-identity.md](docs/application-identity.md)，架构和扩展方式见
[docs/architecture.md](docs/architecture.md)。

采样间隔、监听持续时间、信号冷却时间、连接激增阈值和特权端口边界均从
`config/signal-rules.json` 读取，修改后重启本地服务即可生效。

默认采样间隔为 `5` 秒；页面隐藏时停止采样，多个标签页在短时间内复用同一次快照。

## 测试

先运行静态检查：

```powershell
pwsh -NoProfile -File tests/static-checks.ps1
```

运行不依赖实时服务的配置、解析和规则测试：

```powershell
pwsh -NoProfile -File tests/run-tests.ps1
```

加入真实服务端到端检查：

```powershell
pwsh -NoProfile -File tests/run-tests.ps1 -BaseUrl http://127.0.0.1:18765/
```

Windows 界面截图验收工具：

```powershell
powershell.exe -NoProfile -File tests/capture-ui.ps1 `
  -Url http://127.0.0.1:18765/ `
  -NoScreenshot `
  -WaitFor 'typeof snapshot !== "undefined" && snapshot !== null'
```

截图默认写入系统临时目录；工具拒绝写入项目目录，并会自动删除本次运行使用的 Chrome profile。

## 隐私和限制

- 数据只在本机读取，不会上传。
- 不主动扫描端口，因此“未出现”只能表示系统端点表中没有记录，不能证明端口在远端扫描中关闭。
- 采样间隔内的极短连接可能被遗漏。
- 风险提示用于辅助核对，不构成安全结论。

## 许可证

[MIT](LICENSE)
