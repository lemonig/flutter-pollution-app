// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_user.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_AppUser _$AppUserFromJson(Map<String, dynamic> json) => _AppUser(
  id: json['id'] as String,
  name: json['name'] as String,
  role:
      $enumDecodeNullable(_$UserRoleEnumMap, json['role']) ?? UserRole.operator,
  phone: json['phone'] as String?,
  avatarUrl: json['avatarUrl'] as String?,
  orgName: json['orgName'] as String?,
  stationIds:
      (json['stationIds'] as List<dynamic>?)
          ?.map((e) => e as String)
          .toList() ??
      const <String>[],
);

Map<String, dynamic> _$AppUserToJson(_AppUser instance) => <String, dynamic>{
  'id': instance.id,
  'name': instance.name,
  'role': _$UserRoleEnumMap[instance.role]!,
  'phone': instance.phone,
  'avatarUrl': instance.avatarUrl,
  'orgName': instance.orgName,
  'stationIds': instance.stationIds,
};

const _$UserRoleEnumMap = {
  UserRole.operator: 'operator',
  UserRole.admin: 'admin',
  UserRole.unknown: 'unknown',
};
