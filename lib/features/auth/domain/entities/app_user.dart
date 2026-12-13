import 'package:freezed_annotation/freezed_annotation.dart';

part 'app_user.freezed.dart';
part 'app_user.g.dart';

/// 角色：决定待办/提醒/看板的可见范围与派单权限。
enum UserRole {
  @JsonValue('operator')
  operator,
  @JsonValue('admin')
  admin,
  @JsonValue('unknown')
  unknown,
}

@freezed
abstract class AppUser with _$AppUser {
  const factory AppUser({
    required String id,
    required String name,
    @Default(UserRole.operator) UserRole role,
    String? phone,
    String? avatarUrl,
    String? orgName,
    @Default(<String>[]) List<String> stationIds,
  }) = _AppUser;

  factory AppUser.fromJson(Map<String, dynamic> json) =>
      _$AppUserFromJson(json);
}

extension AppUserX on AppUser {
  bool get isAdmin => role == UserRole.admin;

  bool get isOperator => role == UserRole.operator;

  String get roleLabel => switch (role) {
    UserRole.admin => '管理员',
    UserRole.operator => '运维人员',
    UserRole.unknown => '未知角色',
  };

  /// 头像兜底：姓名首字
  String get initial => name.isEmpty ? '?' : name.substring(0, 1);

  bool canAccessStation(String stationId) =>
      isAdmin || stationIds.contains(stationId);
}
