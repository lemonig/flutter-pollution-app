# 运维管理（Web 平台端）模块说明

> 日期：2026-11-22　工程：`wuranyuan-ng21`（Angular 21 + ng-alain 21 + ng-zorro）
> 参考：演示平台「运维管理」四个子菜单（告警台账 / 告警工单 / 巡检工单 / 运维表单）。

---

## 1. 菜单与路由

顶部导航新增一级菜单 **运维管理**（`i.operation` 图标），下拉四项：

| 菜单 | 路由 | 组件 | 说明 |
|---|---|---|---|
| 告警台账 | `/operation/alarm-book` | `AlarmBookComponent` | 告警事件清单（超标 / 恒值 / 离群 / 标液核查不合格 / 故障诊断） |
| 告警工单 | `/operation/alarm-order` | `AlarmOrderComponent` | 告警派生工单，默认只筛「告警工单」类型 |
| 巡检工单 | `/operation/inspect-order` | `InspectOrderComponent` | 周期巡检工单，默认只筛「巡检工单」类型 |
| 运维表单 | `/operation/forms` | `OpFormsComponent` | **新页面（结构版）**：HJ355 附录 A~J 十个页签，列定义来自 `form/data/hj355-appendix.json`；数据未接 |

代码位置：`src/app/routes/operation/`

```
operation/
├── operation.module.ts            声明 4 个页面组件
├── operation-routing.module.ts    /alarm-book /alarm-order /inspect-order /forms /opform
├── alarm-book/                    告警台账
├── order/                         工单列表（基类 OrderListBase + 两个子类，共用模板）
└── forms/                         运维表单（新）：页签 + 列定义驱动
    ├── forms.component.*
    └── appendix-defs.ts           ⚠️ 由 form/data/hj355-appendix.json 生成，勿手改
```

旧「运维表单」页（`routes/maintenance/`）**原样保留**，路由 `/maintenance` 与 `/operation/opform` 仍可访问（不在菜单里），用于过渡期对照。

改动点（除新增目录外）：

1. `routes/routes.ts` — 新增 `operation` 懒加载模块（`/maintenance` 旧入口保留，兼容老书签）。
2. `layout/default/header/header.component.html` — 顶部原「运维表单」一级菜单替换为「运维管理」下拉。
3. `routes/passport/login/login.component.ts` — `others` 白名单补 4 个 URL（`menuGuard` 按 `localStorage.menuList` 校验，**改完必须重新登录才生效**）。

---

## 2. 页面与接口

### 2.1 告警台账

- 数据源：`POST /api/alarm/station/query` → 表 `alarm_data`（由 task 服务按告警规则写入）
- 入参（注意分页字段名）：`{ start_page, limit, staion_ids:[站点id], factor_ids:[], data_type, from, to }`
  - `data_type`：`hour` 小时值 / `day` 日均值 / `week` 周均值 / `month` 月均值
- 出参：`{ success, data:[{ gmt_create, station_name, factor_name, rule_name, rule_describe, datatime }], additional_data:{ total } }`
- 导出：沿用 `api/alarm/list/export`（Excel）

### 2.2 告警工单 / 巡检工单

- 数据源：`POST /api/dispatch/list` → 表 `z_demo_dispatch`
- 入参：`{ start_page, limit, stationId, begin, end, taskStatus? }`
  - `stationId` **必传**（后端 SQL 是 `where station_id = #{stationId}`）
  - `begin` / `end` 为 `yyyyMMdd` 整数
- 出参：`{ success, data:[Dispatch], additional_data:{ total } }`
- 详情：`POST /api/dispatch/detailById`，body `{ id }`
- 状态值：后端**没有枚举**，前端按 `0=待接单 / 1=处理中 / 2=已办结` 展示（待后端确认后统一到常量表）

### 2.3 运维表单

直接复用既有页面（左侧站点树 + 表单类型下拉 + 列表 / 新建 / 编辑 / 下载），数据来自 `e_*` 电子台账与 `/api/eInstrument/**`、`/api/maintenance/**`。

---

## 3. 实测记录（2026-11-22，dev server + Chrome）

| 页面 | 结果 |
|---|---|
| 登录 → 首页 | 通过；`localStorage.menuList` 已含 `/operation/*` |
| 运维管理下拉 | 4 项正常显示 |
| 告警台账 | 渲染正常；`alarm_data` 当前 0 行 → 空态「暂无数据」 |
| 告警工单 | 2 行（演示数据）；状态标签、来源、详情抽屉正常 |
| 巡检工单 | 1 行（演示数据）；已办结绿色标签正常 |
| 运维表单 | 10 行真实台账数据正常 |

控制台仅有两条与本次无关的既有报错（`assets/sunlogin/slcc-browser.js` 404）。

---

## 4. 当前缺口（需要后端配合）

1. **工单类型被后端覆写**：`DispatchService.manuallyAdd` 里写死了
   `taskType = "临时任务"`、`generationType = "手动生成"`、`dispatchReason = "临时任务"`。
   所以**平台手动下发根本无法生成「告警工单 / 巡检工单」**——这是工单重构必须改的第一处。
2. **`/api/dispatch/list` 缺参数**：没有 `taskType`（类型只能前端过滤当前页）、没有 `orderTakerId`（App「我的待办」没法查）、`stationId` 必传（无法跨站点汇总）。
3. **告警台账缺处置状态**：`alarm_data` 只有「发生了什么」，没有 `status / 已转工单 / 处理人`，页面暂时无法展示「是否已派单」。
4. **告警 → 工单 的联动没有落地**：目前靠 task 服务的规则生成派单，Web 端「一键转工单」还没有接口（建议 `POST /api/dispatch/from-alarm`）。
5. **`alarm_data` 无数据**：测试库 0 行，页面只能验证空态与筛选逻辑。

建议的重构顺序（与 `docs/05` 的 P1~P3 对齐）：

```
P1  manuallyAdd 放开 taskType（取入参，不覆写）+ list 增加 taskType / orderTakerId 查询
P2  工单状态枚举 + 合法流转，Web 与 App 共用
P3  告警台账增加处置状态列与「转工单」接口
```

---

## 5. 运行与自测

```bash
# 1) 后端（szjc）需在 6567：proxy.conf.json 的 /api → 127.0.0.1:6567
# 2) 前端
cd F:/pollution/wuranyuan-ng21
npx ng serve --port 4300

# 3) 浏览器打开 http://127.0.0.1:4300 ，账号 wuranyuan / lj123456
#    首次进入前若菜单不显示「运维管理」，是 localStorage.menuList 里没有新 URL → 退出重登一次
```

构建：

```bash
npx ng build            # 生产构建，产物 dist/ng-alain
```

---

## 6. 演示数据（可随时删除）

为验证表格 / 状态标签 / 详情抽屉，在测试库插了 3 条工单（站点 82 南京污染源试用站）：

```
DEMO-20261122-0001  告警工单  待接单
DEMO-20261121-0002  告警工单  处理中（沈石）
DEMO-20261120-0003  巡检工单  已办结（沈石）
```

清理：

```sql
DELETE FROM z_demo_dispatch WHERE task_number LIKE 'DEMO-%';
```


---

## 7. 运维表单：新页面与旧代码并存（2026-11-22）

| | 旧页面 | 新页面 |
|---|---|---|
| 路由 | `/maintenance`、`/operation/opform` | `/operation/forms` |
| 组件 | `routes/maintenance/maintenance-form` | `routes/operation/forms` |
| 数据 | `e_*` 电子台账（`/api/eInstrument/**`、`/api/maintenance/**`） | 未接（契约见 `form/02-接口契约草案.md`） |
| 列定义 | 页面内写死 9 种类型 | `appendix-defs.ts`（10 附录 / 100 字段，由 JSON 生成） |
| 定位 | 现有 Web 功能，继续可用 | 逐步替代，逐张附录迁移 |

文档与中间产物统一放在仓库根目录 `form/`：

```
form/
├── README.md                 目录约定与数据流
├── 01-运维表单功能设计.md      页面结构、交互规则、旧→新迁移矩阵、待决策
├── 02-接口契约草案.md          接口 / 字段映射 / 错误码
├── data/hj355-appendix.json   ★ 字段唯一源头（10 附录 / 100 字段）
├── data/hj355-appendix.md     人读版
└── tools/gen_appendix_ts.py   由 JSON 生成前端 TS
```

改动字段的顺序：**先改 JSON → 跑 `python form/tools/gen_appendix_ts.py` → 前端自动生效**，不要直接改 `appendix-defs.ts`。

实测（2026-11-22）：`/operation/forms` 十个页签正常，附录A 12 列、附录D 11 列且带时间筛选、附录C 无时间筛选并有变更日志卡；`ng build` 生产构建通过（operation-module 55.66 kB）。
