/// 我运维的站点（我的页）：与 app-service `GET /stations/mine` 返回字段对应。
class MyStation {
  const MyStation({
    required this.id,
    required this.name,
    this.stationCode,
    this.connected = false,
    this.isRunning = true,
    this.address,
    this.enterprise,
    this.operateCompany,
    this.emergencyContact,
    this.emergencyCall,
    this.buildDate,
    this.acceptanceTime,
  });

  final int id;
  final String name;
  final String? stationCode;
  final bool connected;
  final bool isRunning;
  final String? address;

  /// 所属企业 / 运维单位（老库 station 字段，可能为空）
  final String? enterprise;
  final String? operateCompany;

  /// 站房应急联系人 / 电话
  final String? emergencyContact;
  final String? emergencyCall;
  final String? buildDate;
  final String? acceptanceTime;

  /// 在线状态：通讯在线且在运行
  bool get online => connected && isRunning;

  String get statusLabel {
    if (!connected) return '离线';
    if (!isRunning) return '停运';
    return '在线';
  }

  factory MyStation.fromJson(Map<String, dynamic> json) {
    return MyStation(
      id: (json['id'] as num).toInt(),
      name: json['name']?.toString() ?? '',
      stationCode: json['station_code']?.toString(),
      connected: json['connected'] == true,
      isRunning: json['is_running'] != false,
      address: json['address']?.toString(),
      enterprise: json['enterprise']?.toString(),
      operateCompany: json['operate_company']?.toString(),
      emergencyContact: json['emergency_contact']?.toString(),
      emergencyCall: json['emergency_call']?.toString(),
      buildDate: json['build_date']?.toString(),
      acceptanceTime: json['acceptance_time']?.toString(),
    );
  }
}
