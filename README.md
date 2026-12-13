# 水质运维 App（water_ops_app）

面向水环境监测站点运维人员的移动端 App：异常提醒推送、每日巡检填报（定位 + 表单）、水质数据看板、工单待办。

- 平台：Android / iOS（Web 仅用于调试预览）
- 技术栈：Flutter 3.47 + Material 3、Riverpod、go_router、dio、freezed/json_serializable、fl_chart、Hive
- 设计：莱茵蓝 `#1B4D8F` × 冰川青 `#29C2E8`，浅色为主 + 夜间暗色

## 文档

| 文件 | 内容 |
|---|---|
| [docs/01-需求规格说明.md](docs/01-需求规格说明.md) | 全部功能需求、附录表单清单、UI 规范、待确认问题 |
| [docs/02-登录模块说明.md](docs/02-登录模块说明.md) | 架构分层、认证流程、接口约定、演示账号 |
| [docs/03-第三方SDK与凭据.md](docs/03-第三方SDK与凭据.md) | 高德 Key 与绑定 SHA1、定位方案（不含地图）、阿里云 EMAS 推送凭据 |
| [docs/04-后端落位方案建议.md](docs/04-后端落位方案建议.md) | 后端写在 szjc 内还是独立服务的论证、App 网关层边界、接口契约 |
| [docs/05-项目全景与后台落位决策.md](docs/05-项目全景与后台落位决策.md) | 全链路数据流、数据资产盘点、43 万条工单的重构策略、工单/表单域模型 |
| [docs/06-第一阶段表单设计与存法决策.md](docs/06-第一阶段表单设计与存法决策.md) | 第一阶段三张表单（参数设置/标样核查/检修）的字段与存法 |
| [docs/07-推送接入说明.md](docs/07-推送接入说明.md) | 阿里云 EMAS 推送接入、JNA 坑、真机验证记录 |
| [docs/08-运维管理Web模块.md](docs/08-运维管理Web模块.md) | Web 平台「运维管理」菜单与 4 个页面（路由、接口、缺口清单） |
| [docs/09-App工单与提醒接口.md](docs/09-App工单与提醒接口.md) | App 待办/接单/提醒接口、页面实现、真机实测与通知差距 |

## 快速开始

```bash
flutter pub get
dart run build_runner build
flutter run
```

演示账号（Mock 模式默认开启）：`admin / admin123`（管理员）、`yunwei / 123456`（运维）。

接真实后端：

```bash
flutter run --dart-define=USE_MOCK_API=false --dart-define=API_BASE_URL=https://host/api
```

## 校验

```bash
flutter analyze   # 0 issue
flutter test      # 17 项通过
```

## 目录约定

```
lib/core      主题、网络、存储、路由、通用组件
lib/features  按业务域划分：auth / todo / reminder / dashboard / report / station / profile
              每个 feature 内分 data / domain / providers / presentation
```

## 进度

- [x] M0 需求记录 + 工程骨架 + 主题规范
- [x] M1 登录（账号密码）+ 会话持久化 + 路由守卫 + 5 Tab 外壳
- [ ] M2 待办工单（站点标签筛选、派单改派）
- [ ] M3 提醒（类型分类、已读、角标）
- [x] M4 数据看板（站点水样：最新一组 / 历史 / 趋势 / 标液核查 / 校准记录）
- [ ] M5 填报（附录 B~I）+ 定位判定站点（已开放 附录E 检修 / F 试剂更换 / G 标准样品更换 / H 实际水样比对（草稿→提交→补填标准值→自动算误差，做样时间精确到秒自动读仪器值；检测报告 PDF 已支持 App 上传/查看/更换/删除，一张记录一份） / 废液收集存储转移清单；「我的填报」五 Tab）
  - 2026-12-10 起「填报」入口先到站打卡：点表单 →（选站点）→ 定位确认在站点范围内 → 才进表单，与「待办 → 确认接单」同一个打卡页，打卡位置随记录留档。需求与实现记录见 `F:\pollution\填报到站打卡-需求说明-2026-12-10.md`
- [ ] M6 推送（极光 + 本地通知 + 深链接）
- [ ] M7 站点管理（管理员）
