# App 工单与提醒接口

> 日期：2026-11-23　服务：`app-service`（`/api/app/v1`，端口 18080）
> 页面：`lib/features/todo`（待办）、`lib/features/reminder`（提醒）

---

## 1. 为什么放在 app-service 而不是 szjc

- App 的登录/令牌已经在这里（`app_token`），复用它就不必再做一套鉴权；
- 数据仍是老库：`app_dispatch`（工单）、`app_reminder`（提醒）；
- 写操作只有「接单」这一条轻量状态流转，其余写方仍是 szjc / task。

## 2. 接口

### 2.1 待办列表

```
GET /api/app/v1/orders/todo?scope=mine|all&stationId=&limit=50
Authorization: Bearer <token>
```

- `scope=mine`（默认）：`order_taker_id = 当前用户`
- `scope=all`：仅 `role=admin` 生效，看全部站点
- 只返回 `task_status in (0,1)`（待接单 / 处理中），按 `task_time desc`

响应（`code=0`）：

```json
{
  "code": 0,
  "total": 2,
  "data": [{
    "id": 436689,
    "task_number": "njwrysyz-byhc-20261123-000003",
    "task_type": "告警工单",
    "task_status": 0,
    "task_time": "2026-11-23T14:51:36",
    "station_id": 82,
    "station_name": "南京污染源试用站",
    "task_content": "标样核查首次自动校准后复测仍不合格（第2轮，误差 11%）",
    "dispatch_reason": "标样核查不合格",
    "device_name": "氨氮",
    "order_taker_name": "沈石"
  }]
}
```

> `task_time` 是 `LocalDateTime` 序列化的 ISO 形式，App 侧统一把 `T` 换成空格展示。

### 2.2 工单详情 / 接单

```
GET  /api/app/v1/orders/{id}
POST /api/app/v1/orders/{id}/accept      # 0 待接单 → 1 处理中（幂等，仅本人）
```

接单返回 `{ code:0, data:{ updated:1, status:1 } }`；重复接单 `updated=0`。

### 2.3 提醒

```
GET  /api/app/v1/reminders/mine?unreadOnly=false&limit=50
GET  /api/app/v1/reminders/unread-count
POST /api/app/v1/reminders/{id}/read
```

数据来自 `app_reminder`（task 在标样核查**首轮**不合格时写入，唯一键 `type+biz_ref+user_id` 保幂等）。

---

## 3. App 侧实现

| 文件 | 说明 |
|---|---|
| `features/todo/domain/todo_order.dart` | 工单模型（状态文案、时间格式化） |
| `features/todo/data/order_repository.dart` | Dio 调用 + `todoOrdersProvider` |
| `features/todo/presentation/todo_page.dart` | 列表 / 下拉刷新 / 详情底部弹层 / 接单 |
| `features/reminder/data/reminder_repository.dart` | 提醒列表、未读数、已读 |
| `features/reminder/presentation/reminder_page.dart` | 列表 / 单条已读 / 全部已读 |
| `features/shell/presentation/home_shell_page.dart` | 底部「提醒」角标改用后端未读数 |

Riverpod 3 注意：没有 `FutureProvider.autoDispose`（默认就是 autoDispose），`AsyncValue` 取当前值用 `asData?.value`。

---

## 4. 真机实测（2026-11-23，MI 8 / Android 10）

| 用例 | 结果 |
|---|---|
| 启动 → 待办列表 | 2 条：自动派发的「标样核查」工单 + 一条演示工单，站点/类型/设备/时间正常 |
| 接单（接口） | `updated=1, status=1`；App 刷新后状态变「处理中」 |
| 提醒角标 | 初始 1；再触发一条真实 2062 不合格后变 **2** |
| 提醒列表 | 2 条未读，内容含站点/标样/测值/相对误差 |

**限制**：MIUI 关了「USB 调试(安全设置)」时，`adb shell input tap` 会抛 `INJECT_EVENTS`，页面点击需要手工操作（或在开发者选项里打开该开关）。

---

## 5. 通知还差什么（重要）

现在的「提醒」是 **App 内消息中心 + 角标**，不是系统通知栏推送。要做到「手机没开 App 也能弹通知」，两条路：

| 方案 | 做法 | 现状 |
|---|---|---|
| 阿里云 EMAS 推送 | 控制台按 deviceId / 全量发一条，或后端调 OpenAPI | SDK 已接入并注册成功；**缺发送端** |
| 本地通知（降级） | 加 `flutter_local_notifications`，轮询到新提醒就弹 | 未接入（依赖也没加） |

建议：先用 EMAS 控制台发一条验证通道（1 分钟），再由后端做「task 写 `app_reminder` 时同时调推送」。


---

## 工单处理与办结（2026-11-24 新增）

### GET `/api/app/v1/orders/{id}/candidate-checks`

候选核查记录：本站点 + 本因子 + **接单之后**的 2062 核查记录。

```json
{"code":0,"total":1,"data":[{
  "id":10,"check_time":"2026-11-23 15:37:54","std_conc":1.0,
  "measured_value":1.13,"rel_error":13.0,"is_pass":0,
  "mode":"AUTO","manual_check":0,"episode_id":"d7c43e…",
  "factor_name":"氨氮","claimed_order_id":null,"claimed_order_no":null
}]}
```

- `is_pass=0` 的记录也返回，前端置灰（让运维看到"为什么不合格"，而不是列表突然为空）；
- `claimed_order_id` 非空表示已被别的工单认领，不可再选。

### POST `/api/app/v1/orders/{id}/finish`

```json
{
  "check_id": 11,
  "fault_category": "INSTRUMENT",
  "handle_process": "现场情况及运维工作内容",
  "photos": "url1,url2",
  "form": { }
}
```

`fault_category` 三选一，`form` 对应字段：

| 分类 | 附表 | 必填 | 建议字段 |
|---|---|---|---|
| `INSTRUMENT` | `app_repair_record` | `fault_time`、`fault_cause`、`process_result`、`resume_time` | 口径同 `POST /forms/repair`（附录E，form/13 §2）：设备三列查台账带出、运维人员取登录用户，都不接受客户端传值；`resume_time` 不早于 `fault_time` |
| `REAGENT` | `app_consumable_change` | `item_name`、`change_time` | `spec_model`、`unit`、`qty`、`reason`、`batch_no`、`expire_date`、`operator_name`、`checker_name` |
| `STANDARD_SAMPLE` | `app_standard_sample_change` | `item_name`、`change_time` | `conc`、`unit`、`prep_time`、`qty`、`prep_user`、`operator_name`、`checker_name`、`expire_date`、`certificate_no` |

成功返回：

```json
{"code":0,"data":{"order_id":436689,"status":2,"check_id":11,
 "fault_category":"INSTRUMENT","form_table":"app_repair_record","form_id":1,
 "episode_id":"d7c43e…","episode_status":"RESOLVED"}}
```

失败返回 `{"code":400,"message":"所选核查记录不合格，请继续处理后再办结"}`（见 form/06 §13.2 的 11 条校验）。

`resume_time` 与 `fault_time` 都会传时，**停机时长由服务端算**，前端不用传 `duration_minutes`。

> 2026-12-06：`INSTRUMENT` 附表改为与「填报 → 附录E 检修记录」同一口径，11-24 那 10 项老字段停收。
> 检修记录工单（`task_type=检修记录工单`）的办结表单就是这张附录E，没有单独的「现场情况」框，
> `handle_process` 传「处理过程及结果」。老版 App 把描述写在 `fault_desc`、没传 `process_result` 的仍可提交
> （分别回落到 `fault_cause` 与 `handle_process`），但 `resume_time` 必填。

---

## 「填报」到站打卡（2026-12-10 新增）

「填报」入口的 6 张单与「待办 → 确认接单」一个样：进表单前先定站点、到站打卡（App 复用同一个 `AcceptOrderPage`、同一套围栏规则），打卡位置随提交上送、随记录留档。
需求与实现记录见 [填报到站打卡-需求说明-2026-12-10.md](../../填报到站打卡-需求说明-2026-12-10.md)。

### 附录E~I 提交体新增 `location`

`POST /forms/repair`、`/forms/consumable`、`/forms/standard-sample`、`/forms/waste-liquid`、`/forms/water-compare/save`：

```json
"location": { "lng": 118.75, "lat": 32.05, "accuracy": 12.5, "address": "南京路 1 号附近", "time": 1765335000000 }
```

- 坐标 GCJ-02；`address` 只留档、不参与判定；`time` 是打卡取点时间的毫秒时间戳，可省略。
- 附录H 只在新建记录（不带 `id`）时校验、留档；续编草稿 / 补填标准值不传。
- 服务端按接单同一套规则校验（`GeoService.checkReportLocation`），错误码同接单：`LOCATION_REQUIRED` / `STATION_COORD_MISSING` / `LOCATION_ACCURACY_LOW` / `LOCATION_OUT_OF_RANGE`（`code=400`，`data.error`）。
- 开关 `app.location.report-enforce`（默认 `true`）：`false` 时只记录不拦截，与接单的 `enforce` 互不影响。
- 落库：V16 给 `app_consumable_change` / `app_standard_sample_change` / `app_water_compare_record` / `app_waste_liquid_record` 加 `longitude / latitude / location_accuracy / location_address / location_distance / location_time`；`app_repair_record` 只补后两列。

### 附录B 发起巡检带位置

`POST /inspect/stations/{stationId}/order`，请求体与接单同键名：`{ longitude, latitude, accuracy, address, coordType }`。
当天已有巡检单时直接回显、不校验；否则校验通过才建单，位置写进 `app_dispatch` 的接单位置列。不带位置时开关开着即拒绝。

> 兼容：后端上线后，不带位置的老版本 App（≤ 0.3.0）主动填报会全部提交失败。需与新 APK 同时发布，或过渡期把 `report-enforce` 设为 `false`。
