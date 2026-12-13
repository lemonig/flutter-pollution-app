# 本地 Mock 后端（离线开发用）

内网 `192.168.168.9:18080` 不可达时，用本服务顶替。**App 侧零代码改动**，
只是把 `API_BASE_URL` 指向本机，走的仍是真实 `Dio` → 真实 `Repository` → 真实模型反序列化。

## 一、启动

```bash
cd tools/mock_server
python3 mock_server.py                 # 127.0.0.1:18080
python3 mock_server.py --port 18081    # 端口被占用时换端口
python3 mock_server.py --host 0.0.0.0  # 真机联调：让同 WiFi 下的 iPhone 访问本机
```

启动后终端会打印可用账号与示例 curl。

## 二、App 侧运行

**模拟器 / macOS / Chrome**

```bash
flutter run -d <device> \
  --dart-define=USE_MOCK_API=false \
  --dart-define=API_BASE_URL=http://127.0.0.1:18080/api/app/v1
```

**真机（iPhone）**：先用 `ipconfig getifaddr en0` 取本机局域网 IP，Mock 用 `--host 0.0.0.0` 启动：

```bash
flutter run -d <iphone-id> \
  --dart-define=USE_MOCK_API=false \
  --dart-define=API_BASE_URL=http://192.168.x.x:18080/api/app/v1
```

> 首次连接会弹「允许访问本地网络」，选允许。Info.plist 已加
> `NSAllowsLocalNetworking` 与 `NSLocalNetworkUsageDescription`。

## 三、演示账号

| 账号 | 密码 | 角色 | 可见站点 |
|---|---|---|---|
| `admin` | `wjl3941858` | 管理员 | 3 个 |
| `wry` | `lj123456` | 运维人员 | 1 个（南京污染源试用站） |

## 四、已实现的接口

| 方法 | 路径 | 说明 |
|---|---|---|
| POST | `/auth/login` | 返回 `access_token` + `user` |
| POST | `/auth/logout` | 恒成功 |
| GET | `/auth/me`、`/profile` | 当前用户 |
| GET | `/orders/todo?scope=mine\|all` | 待办（6 条夹具，按角色过滤） |
| GET | `/orders/{id}` | 工单详情 |
| POST | `/orders/{id}/accept` | 接单，**做真实距离判定**（超半径返回 `code:400` + `OUT_OF_RANGE`） |
| POST | `/orders/{id}/finish` | 办结 |
| GET | `/orders/{id}/alarm-data` | 恒 `data:null`（非核查单） |
| GET | `/orders/{id}/candidate-checks` | 空列表 |
| GET | `/orders/{id}/episode-timeline` | 空对象 |
| GET | `/reminders/alarms` | 4 条提醒 + 未读数 |
| POST | `/reminders/alarms/{id}/dispatch` | 生成工单号 |
| POST | `/reminders/{id}/read` | 标记已读 |
| GET | `/stations/mine` | 我的站点（按角色过滤） |
| GET | `/geo/check` | 站点围栏 + 距离（haversine）+ `inRange` |
| GET | `/dashboard` | 站点数 / 在线数 / 待办数 / 未读数 |
| 其他 | `*` | 兜底返回 `{"code":0,"data":[]}`，保证页面空态不崩 |

## 五、夹具坐标（用于打卡测试）

| 站点 | 经度 | 纬度 | 围栏半径 |
|---|---|---|---|
| 南京污染源试用站（101） | 118.7969 | 32.0603 | 100 m |
| 江宁水质自动监测站（102） | 118.8480 | 31.9530 | 150 m |
| 浦口入江口监测站（103） | 118.6280 | 32.0580 | 100 m |

真机在高德定位下不会正好落在这三个点，**打卡会被判定超距**——这是预期行为，
用来验证"超距拦截"分支。要在店内演示"打卡成功"，把站点坐标改成你当前所在地即可
（`STATIONS` 里的 `longitude` / `latitude`），或临时把 `radius` 调大。

## 六、安全与边界

- 默认只监听 `127.0.0.1`，不暴露到局域网。
- 只有 `--host 0.0.0.0` 才会被同网段设备访问，**仅在可信网络下临时使用**。
- 账号密码是演示用的假数据，不涉及真实凭据。
- 数据全在内存，重启即复位；`accept` / `finish` 的状态变更不会持久化。

## 七、已知限制

- 数据是固定夹具，不模拟分页、排序、并发。
- `/station-data/**`、`/inspect/**`、`/forms/**` 一律返回空数据：页面能打开、能渲染空态，但看不到图表与表单内容。
- 真实后端字段若有增减，需要同步改本文件（见 `08-开发实施计划.md` 的 S1-4）。
