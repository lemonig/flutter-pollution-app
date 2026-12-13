#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
水质运维 App —— 本地 Mock 后端（零第三方依赖）

用途：内网 192.168.168.9:18080 不可达时，让 App 走真实 Dio + 真实 Repository，
只把"数据来源"换成本机。Dart 层零改动。

启动：
    python3 mock_server.py              # 监听 127.0.0.1:18080
    python3 mock_server.py --port 18081 # 换端口
    python3 mock_server.py --host 0.0.0.0   # 真机联调：让同一 WiFi 下的 iPhone 能访问

App 侧：
    flutter run --dart-define=USE_MOCK_API=false \
      --dart-define=API_BASE_URL=http://127.0.0.1:18080/api/app/v1

约定：响应外壳与真实后端一致 —— {"code":0,"message":"ok","data":...}
未实现的接口统一返回空 data，保证页面能渲染空态而不崩。
"""

from __future__ import annotations

import argparse
import json
import math
import re
import sys
from datetime import datetime, timedelta
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

API_PREFIX = "/api/app/v1"

# ---------------------------------------------------------------- 夹具数据

DEMO_ACCOUNTS = {
    # 账号 -> (密码, 用户)
    "admin": ("wjl3941858", {
        "id": "1", "name": "王佳乐", "role": "admin",
        "phone": "13800000001", "orgName": "鹏城信息 · 运维中心",
        "stationIds": ["101", "102", "103"],
    }),
    "wry": ("lj123456", {
        "id": "2", "name": "沈石", "role": "operator",
        "phone": "13800000002", "orgName": "鹏城信息 · 运维一组",
        "stationIds": ["101"],
    }),
}

STATIONS = [
    {
        "id": 101, "name": "南京污染源试用站", "station_code": "NJ-WRY-001",
        "connected": True, "is_running": True,
        "address": "江苏省南京市建邺区江东中路 1 号",
        "enterprise": "南京某化工有限公司", "operate_company": "鹏城信息",
        "emergency_contact": "张工", "emergency_call": "13900000001",
        "build_date": "2024-03-12", "acceptance_time": "2024-04-01",
        "longitude": 118.7969, "latitude": 32.0603, "radius": 100,
    },
    {
        "id": 102, "name": "江宁水质自动监测站", "station_code": "NJ-JN-002",
        "connected": True, "is_running": True,
        "address": "江苏省南京市江宁区将军大道 8 号",
        "enterprise": "江宁某水务集团", "operate_company": "鹏城信息",
        "emergency_contact": "李工", "emergency_call": "13900000002",
        "build_date": "2023-11-20", "acceptance_time": "2023-12-15",
        "longitude": 118.8480, "latitude": 31.9530, "radius": 150,
    },
    {
        "id": 103, "name": "浦口入江口监测站", "station_code": "NJ-PK-003",
        "connected": False, "is_running": True,
        "address": "江苏省南京市浦口区江浦街道 66 号",
        "enterprise": "浦口某环保公司", "operate_company": "鹏城信息",
        "emergency_contact": "赵工", "emergency_call": "13900000003",
        "build_date": "2022-06-08", "acceptance_time": "2022-07-01",
        "longitude": 118.6280, "latitude": 32.0580, "radius": 100,
    },
]


def _now(offset_minutes: int = 0) -> str:
    return (datetime.now() + timedelta(minutes=offset_minutes)).strftime("%Y-%m-%dT%H:%M:%S")


ORDERS = [
    {
        "id": 436689, "task_number": "njwrysyz-byhc-20261213-000001",
        "task_type": "告警工单", "task_status": 0, "task_time": _now(-35),
        "station_id": 101, "station_name": "南京污染源试用站",
        "task_content": "标样核查首次自动校准后复测仍不合格（第2轮，误差 11%）",
        "dispatch_reason": "标样核查不合格", "device_name": "氨氮",
        "order_taker_name": None, "handle_result": None,
        "task_source_code": "zn_alarm_data", "rule_code": "2062",
        "source_key": "STD_CHECK:20261213:101",
    },
    {
        "id": 436690, "task_number": "njwrysyz-byhc-20261213-000002",
        "task_type": "告警工单", "task_status": 0, "task_time": _now(-90),
        "station_id": 102, "station_name": "江宁水质自动监测站",
        "task_content": "COD 连续 6 小时恒值，疑似管路堵塞",
        "dispatch_reason": "数据恒值", "device_name": "COD",
        "order_taker_name": None, "handle_result": None,
        "task_source_code": "zn_alarm_data", "rule_code": "3001",
        "source_key": "ALARM:20261213:102",
    },
    {
        "id": 436688, "task_number": "njwrysyz-byhc-20261212-000018",
        "task_type": "巡检工单", "task_status": 1, "task_time": _now(-60 * 26),
        "station_id": 101, "station_name": "南京污染源试用站",
        "task_content": "站房日巡检：门窗、采水管路、试剂余量",
        "dispatch_reason": "日常巡检计划", "device_name": None,
        "order_taker_name": "沈石", "handle_result": None,
        "task_source_code": "plan", "rule_code": None,
        "source_key": "PLAN:DAILY",
    },
    {
        "id": 436687, "task_number": "njwrysyz-byhc-20261212-000017",
        "task_type": "检修记录工单", "task_status": 1, "task_time": _now(-60 * 30),
        "station_id": 103, "station_name": "浦口入江口监测站",
        "task_content": "采水泵异响，需现场检修",
        "dispatch_reason": "设备异常", "device_name": "采水泵",
        "order_taker_name": "沈石", "handle_result": None,
        "task_source_code": "zn_alarm_data", "rule_code": "4002",
        "source_key": "ALARM:20261212:103",
    },
    {
        "id": 436686, "task_number": "njwrysyz-byhc-20261213-000003",
        "task_type": "建站工单", "task_status": 0, "task_time": _now(-15),
        "station_id": 102, "station_name": "江宁水质自动监测站",
        "task_content": "新建站点上传参数：IP 10.20.30.41，端口 9000",
        "dispatch_reason": "新建站点", "device_name": None,
        "order_taker_name": None, "handle_result": None,
        "task_source_code": "station_build", "rule_code": None,
        "source_key": "STATION_BUILD:20261213:102",
    },
    {
        "id": 436685, "task_number": "njwrysyz-byhc-20261211-000009",
        "task_type": "告警工单", "task_status": 0, "task_time": _now(-60 * 50),
        "station_id": 101, "station_name": "南京污染源试用站",
        "task_content": "总磷超限（0.42 mg/L，限值 0.3）",
        "dispatch_reason": "超标报警", "device_name": "总磷",
        "order_taker_name": None, "handle_result": None,
        "task_source_code": "zn_alarm_data", "rule_code": "1005",
        "source_key": "ALARM:20261211:101",
    },
]

REMINDERS = [
    {
        "id": 9001, "station_id": 101, "station_name": "南京污染源试用站",
        "data_time": _now(-40), "device_code": "W01018", "device_name": "氨氮",
        "unit_name": "分析单元", "rule_id": "R2062", "rule_name": "标样核查不合格",
        "severity": "一般", "severity_level": 2,
        "alarm_description": "标样核查第 2 轮复测误差 11%，超出 ±10% 范围",
        "gmt_create": _now(-39), "assignment_status": 1, "qa": 1,
        "dispatch_id": 436689, "dispatch_task_number": "njwrysyz-byhc-20261213-000001",
        "dispatch_task_status": 0, "dispatch_task_type": "告警工单",
        "dispatch_generation_type": "auto",
    },
    {
        "id": 9002, "station_id": 102, "station_name": "江宁水质自动监测站",
        "data_time": _now(-95), "device_code": "W01019", "device_name": "COD",
        "unit_name": "分析单元", "rule_id": "R3001", "rule_name": "数据恒值",
        "severity": "一般", "severity_level": 2,
        "alarm_description": "COD 连续 6 小时数值无变化",
        "gmt_create": _now(-94), "assignment_status": 1, "qa": 0,
        "dispatch_id": 436690, "dispatch_task_number": "njwrysyz-byhc-20261213-000002",
        "dispatch_task_status": 0, "dispatch_task_type": "告警工单",
        "dispatch_generation_type": "auto",
    },
    {
        "id": 9003, "station_id": 101, "station_name": "南京污染源试用站",
        "data_time": _now(-60 * 26), "device_code": "W01001", "device_name": "pH",
        "unit_name": "仪器", "rule_id": "R1001", "rule_name": "试剂余量不足",
        "severity": "提示", "severity_level": 1,
        "alarm_description": "pH 试剂余量低于 5%",
        "gmt_create": _now(-60 * 26), "assignment_status": 0, "qa": 0,
        "dispatch_id": None, "dispatch_task_number": None,
        "dispatch_task_status": None, "dispatch_task_type": None,
        "dispatch_generation_type": None,
    },
    {
        "id": 9004, "station_id": 103, "station_name": "浦口入江口监测站",
        "data_time": _now(-60 * 50), "device_code": "W21003", "device_name": "总磷",
        "unit_name": "分析单元", "rule_id": "R1005", "rule_name": "超标报警",
        "severity": "严重", "severity_level": 3,
        "alarm_description": "总磷 0.42 mg/L 超过限值 0.3 mg/L",
        "gmt_create": _now(-60 * 50), "assignment_status": 1, "qa": 0,
        "dispatch_id": 436685, "dispatch_task_number": "njwrysyz-byhc-20261211-000009",
        "dispatch_task_status": 0, "dispatch_task_type": "告警工单",
        "dispatch_generation_type": "auto",
    },
]

READ_REMINDER_IDS: set[int] = set()


def station_by_id(station_id: int) -> dict | None:
    for s in STATIONS:
        if s["id"] == station_id:
            return s
    return None


def order_by_id(order_id: int) -> dict | None:
    for o in ORDERS:
        if o["id"] == order_id:
            return o
    return None


def haversine_m(lng1: float, lat1: float, lng2: float, lat2: float) -> int:
    """GCJ-02 经纬度直线距离（米）。同坐标系下够用，不做坐标转换。"""
    r = 6371000.0
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp = p2 - p1
    dl = math.radians(lng2 - lng1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return int(2 * r * math.asin(math.sqrt(a)))


# ---------------------------------------------------------------- HTTP 服务

class Handler(BaseHTTPRequestHandler):
    server_version = "WaterOpsMock/1.0"

    # ---------- 基础工具

    def _send(self, body: dict, status: int = 200) -> None:
        raw = json.dumps(body, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(raw)))
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Headers", "*")
        self.send_header("Access-Control-Allow-Methods", "GET,POST,PUT,DELETE,OPTIONS")
        self.end_headers()
        self.wfile.write(raw)

    def ok(self, data, total: int | None = None) -> None:
        body = {"code": 0, "message": "ok", "data": data}
        if total is not None:
            body["total"] = total
        self._send(body)

    def fail(self, message: str, code: int = 400, data=None) -> None:
        """业务失败：与 app-service 一致，返回**非 2xx** HTTP 状态。

        注意：`GeoRepository.accept` 只会在 DioException 分支里构造 AcceptRejected，
        所以接单被拒必须是 4xx；若返回 HTTP 200 + code:400，App 会把拒绝当成功。
        """
        status = code if 400 <= code <= 599 else 400
        self._send({"code": code, "message": message, "data": data}, status=status)

    def log_message(self, fmt: str, *args) -> None:
        sys.stdout.write("[mock] %s - %s\n" % (self.address_string(), fmt % args))

    def _body(self) -> dict:
        length = int(self.headers.get("Content-Length") or 0)
        if length <= 0:
            return {}
        try:
            return json.loads(self.rfile.read(length).decode("utf-8"))
        except Exception:
            return {}

    def do_OPTIONS(self) -> None:  # noqa: N802
        self._send({}, status=204)

    def do_GET(self) -> None:  # noqa: N802
        self._route("GET")

    def do_POST(self) -> None:  # noqa: N802
        self._route("POST")

    def do_PUT(self) -> None:  # noqa: N802
        self._route("PUT")

    def do_DELETE(self) -> None:  # noqa: N802
        self._route("DELETE")

    # ---------- 路由

    def _route(self, method: str) -> None:
        parsed = urlparse(self.path)
        path = parsed.path
        query = parse_qs(parsed.query)

        if not path.startswith(API_PREFIX):
            self.fail("未知接口前缀：%s" % path, 404)
            return
        path = path[len(API_PREFIX):] or "/"

        try:
            if method == "POST" and path == "/auth/login":
                return self.login()
            if method == "POST" and path == "/auth/logout":
                return self.ok({})
            if method == "GET" and path == "/auth/me":
                return self.ok(self.current_user())
            if method == "GET" and path == "/profile":
                return self.ok(self.current_user())

            if method == "GET" and path == "/orders/todo":
                return self.todo_orders(query)
            m = re.fullmatch(r"/orders/(\d+)", path)
            if method == "GET" and m:
                return self.order_detail(int(m.group(1)))
            m = re.fullmatch(r"/orders/(\d+)/(accept|finish|alarm-data|"
                             r"candidate-checks|episode-timeline|station-build/complete)", path)
            if m:
                oid, action = int(m.group(1)), m.group(2)
                return self.order_action(method, oid, action)

            if method == "GET" and path == "/reminders/alarms":
                return self.reminders()
            m = re.fullmatch(r"/reminders/alarms/(\d+)/dispatch", path)
            if method == "POST" and m:
                return self.create_dispatch(int(m.group(1)))
            m = re.fullmatch(r"/reminders/(\d+)/read", path)
            if method == "POST" and m:
                READ_REMINDER_IDS.add(int(m.group(1)))
                return self.ok({"updated": 1})

            if method == "GET" and path == "/stations/mine":
                return self.my_stations()
            if method == "GET" and path == "/geo/check":
                return self.geo_check(query)

            if method == "GET" and path == "/dashboard":
                return self.dashboard()

            if method == "GET" and path == "/station-data/stations":
                return self.ok([self._station_brief(s) for s in STATIONS])

            # 其余一律空 data，保证页面不崩
            if method == "GET":
                return self.ok([], total=0)
            return self.ok({})
        except Exception as exc:  # 不吞异常信息，方便排查
            sys.stderr.write("[mock] ERROR %s %s -> %r\n" % (method, path, exc))
            self.fail("mock 内部错误：%r" % (exc,), 500)

    # ---------- 认证

    def login(self) -> None:
        body = self._body()
        account = str(body.get("account", "")).strip()
        password = str(body.get("password", ""))
        if not account or not password:
            return self.fail("账号或密码不能为空")

        account_key = account.lower()
        if account_key not in DEMO_ACCOUNTS:
            return self.fail("账号不存在")
        expected, user = DEMO_ACCOUNTS[account_key]
        if password != expected:
            return self.fail("账号或密码错误")

        token = "mock.%s.%d" % (user["id"], int(datetime.now().timestamp() * 1000))
        self.ok({
            "access_token": token,
            "refresh_token": token + ".refresh",
            "expires_in": 7 * 24 * 3600,
            "token_type": "Bearer",
            "user": user,
        })

    def current_user(self) -> dict:
        """按 token 里的用户 id 返回；无 token 时回落到 admin，便于调试。"""
        auth = self.headers.get("Authorization") or ""
        uid = None
        m = re.match(r"Bearer\s+mock\.(\d+)\.", auth)
        if m:
            uid = m.group(1)
        for user in (u for _, (_, u) in DEMO_ACCOUNTS.items()):
            if user["id"] == uid:
                return user
        return DEMO_ACCOUNTS["admin"][1]

    # ---------- 工单

    def todo_orders(self, query: dict) -> None:
        scope = (query.get("scope") or ["mine"])[0]
        user = self.current_user()
        rows = [o for o in ORDERS if o["task_status"] in (0, 1)]
        if scope != "all" or user.get("role") != "admin":
            allowed = set(user.get("stationIds") or [])
            rows = [o for o in rows if str(o["station_id"]) in allowed]
        if user.get("role") != "admin":
            rows = [o for o in rows
                    if o["task_status"] == 0 or o.get("order_taker_name") == user["name"]]
        rows.sort(key=lambda o: o["task_time"] or "", reverse=True)
        self.ok(rows, total=len(rows))

    def order_detail(self, order_id: int) -> None:
        order = order_by_id(order_id)
        if order is None:
            return self.fail("工单不存在", 404)
        detail = dict(order)
        station = station_by_id(order["station_id"] or 0)
        if station:
            detail["station_address"] = station["address"]
            detail["station_code"] = station["station_code"]
        self.ok(detail)

    def order_action(self, method: str, order_id: int, action: str) -> None:
        order = order_by_id(order_id)
        if order is None:
            return self.fail("工单不存在", 404)

        if action == "alarm-data":
            # 非 2062 工单返回 null，前端会走 AlarmCheckData.empty
            self.ok(None)
            return
        if action == "candidate-checks":
            self.ok([])
            return
        if action == "episode-timeline":
            self.ok({})
            return
        if action == "accept" and method == "POST":
            body = self._body()
            lng = body.get("longitude")
            lat = body.get("latitude")
            if lng is None or lat is None:
                return self.fail("缺少定位信息，请先获取定位")
            station = station_by_id(order["station_id"] or 0)
            if station:
                dist = haversine_m(float(lng), float(lat),
                                   station["longitude"], station["latitude"])
                radius = station["radius"]
                if dist > radius:
                    return self.fail(
                        "距离站点 %d 米，超出 %d 米范围，无法接单" % (dist, radius),
                        400,
                        {"error": "OUT_OF_RANGE", "distance": dist, "radius": radius},
                    )
            if order["task_status"] != 0:
                return self.ok({"updated": 0, "status": order["task_status"]})
            order["task_status"] = 1
            order["order_taker_name"] = self.current_user()["name"]
            return self.ok({"updated": 1, "status": 1})
        if action == "finish" and method == "POST":
            body = self._body()
            if not str(body.get("handle_process") or "").strip():
                return self.fail("请填写处理过程")
            order["task_status"] = 2
            order["handle_result"] = str(body.get("handle_process"))[:40]
            return self.ok({"updated": 1, "status": 2})
        if action == "station-build/complete" and method == "POST":
            order["task_status"] = 2
            return self.ok({"updated": 1, "status": 2})
        return self.fail("不支持的操作：%s" % action, 405)

    # ---------- 提醒

    def reminders(self) -> None:
        rows = []
        for r in REMINDERS:
            item = dict(r)
            item["is_read"] = 1 if r["id"] in READ_REMINDER_IDS else 0
            rows.append(item)
        self.ok({"list": rows, "total": len(rows),
                 "unreadCount": sum(1 for r in rows if not r["is_read"])})

    def create_dispatch(self, alarm_id: int) -> None:
        new_id = 436700 + alarm_id % 100
        self.ok({
            "dispatchId": new_id,
            "taskNumber": "njwrysyz-byhc-%s-%06d" % (datetime.now().strftime("%Y%m%d"), new_id % 1000),
            "taskType": "告警工单",
            "taskStatus": 0,
        })

    # ---------- 站点与定位

    @staticmethod
    def _station_brief(s: dict) -> dict:
        return {"id": s["id"], "name": s["name"],
                "station_code": s["station_code"],
                "longitude": s["longitude"], "latitude": s["latitude"]}

    def my_stations(self) -> None:
        user = self.current_user()
        allowed = set(user.get("stationIds") or [])
        rows = [self._public_station(s) for s in STATIONS
                if user.get("role") == "admin" or str(s["id"]) in allowed]
        self.ok(rows, total=len(rows))

    @staticmethod
    def _public_station(s: dict) -> dict:
        return {k: v for k, v in s.items() if k not in ("longitude", "latitude", "radius")}

    def geo_check(self, query: dict) -> None:
        def arg(name: str, default=None):
            v = query.get(name)
            return v[0] if v else default

        try:
            station_id = int(arg("stationId", 0) or 0)
            lng = float(arg("longitude", 0) or 0)
            lat = float(arg("latitude", 0) or 0)
        except (TypeError, ValueError):
            return self.fail("定位参数不合法")

        station = station_by_id(station_id)
        if station is None:
            return self.fail("站点不存在", 404)

        radius = int(station["radius"])
        dist = haversine_m(lng, lat, station["longitude"], station["latitude"])
        if dist >= 1000:
            dist_text = "%.1f 公里" % (dist / 1000.0)
        else:
            dist_text = "%d 米" % dist

        self.ok({
            "station": {
                "id": station["id"], "name": station["name"],
                "radius": radius, "coordConfigured": True,
                "longitude": station["longitude"], "latitude": station["latitude"],
            },
            "radius": radius,
            "distance": dist,
            "distanceText": dist_text,
            "inRange": dist <= radius,
            "accuracyLimit": 100,
        })

    # ---------- 看板

    def dashboard(self) -> None:
        self.ok({
            "stationCount": len(STATIONS),
            "onlineCount": sum(1 for s in STATIONS if s["connected"] and s["is_running"]),
            "pendingOrderCount": sum(1 for o in ORDERS if o["task_status"] == 0),
            "unreadReminderCount": len([r for r in REMINDERS if r["id"] not in READ_REMINDER_IDS]),
            "stations": [self._station_brief(s) for s in STATIONS],
        })


def main() -> None:
    parser = argparse.ArgumentParser(description="水质运维 App 本地 Mock 后端")
    parser.add_argument("--host", default="127.0.0.1",
                        help="监听地址；真机联调需要 0.0.0.0（默认 127.0.0.1）")
    parser.add_argument("--port", type=int, default=18080, help="监听端口，默认 18080")
    args = parser.parse_args()

    try:
        server = ThreadingHTTPServer((args.host, args.port), Handler)
    except OSError as exc:
        sys.stderr.write("端口 %d 无法监听：%s\n" % (args.port, exc))
        sys.stderr.write("换端口：python3 mock_server.py --port 18081\n")
        sys.exit(1)

    print("=" * 62)
    print(" 水质运维 App · Mock 后端已启动")
    print(" 地址   http://%s:%d%s" % (args.host, args.port, API_PREFIX))
    print(" 账号   admin / wjl3941858   （管理员，3 个站点）")
    print("         wry   / lj123456     （运维，1 个站点）")
    print(" 示例   curl http://%s:%d%s/orders/todo" % (args.host, args.port, API_PREFIX))
    print(" 退出   Ctrl+C")
    print("=" * 62)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\n[mock] 已停止")
        server.server_close()


if __name__ == "__main__":
    main()
