import 'package:flutter_test/flutter_test.dart';
import 'package:water_ops_app/core/network/api_exception.dart';
import 'package:water_ops_app/features/auth/data/mock_auth_repository.dart';
import 'package:water_ops_app/features/auth/domain/entities/app_user.dart';

import '../../support/fakes.dart';

void main() {
  group('MockAuthRepository', () {
    test('管理员账号登录成功并写入会话', () async {
      final InMemorySessionStore store = InMemorySessionStore();
      final MockAuthRepository repo = MockAuthRepository(store);

      final session = await repo.login(account: 'admin', password: 'admin123');

      expect(session.user.role, UserRole.admin);
      expect(session.user.isAdmin, isTrue);
      expect(session.token, isNotEmpty);
      expect(store.token, session.token);
      expect(repo.restore()?.user.name, session.user.name);
    });

    test('运维账号仅负责部分站点', () async {
      final MockAuthRepository repo = MockAuthRepository(InMemorySessionStore());

      final session = await repo.login(account: 'yunwei', password: '123456');

      expect(session.user.isOperator, isTrue);
      expect(session.user.stationIds, isNotEmpty);
      expect(session.user.canAccessStation('ST001'), isTrue);
      expect(session.user.canAccessStation('ST999'), isFalse);
    });

    test('密码错误抛出业务异常且不写会话', () async {
      final InMemorySessionStore store = InMemorySessionStore();
      final MockAuthRepository repo = MockAuthRepository(store);

      await expectLater(
        repo.login(account: 'admin', password: 'wrong-pass'),
        throwsA(
          isA<ApiException>().having(
            (ApiException e) => e.message,
            'message',
            '账号或密码不正确',
          ),
        ),
      );
      expect(store.token, isNull);
    });

    test('账号前后空格被忽略', () async {
      final MockAuthRepository repo = MockAuthRepository(InMemorySessionStore());

      final session = await repo.login(
        account: '  admin  ',
        password: 'admin123',
      );

      expect(session.user.id, 'U1001');
    });

    test('退出登录清空会话', () async {
      final InMemorySessionStore store = InMemorySessionStore();
      final MockAuthRepository repo = MockAuthRepository(store);

      await repo.login(account: 'admin', password: 'admin123');
      await repo.logout();

      expect(store.token, isNull);
      expect(repo.restore(), isNull);
    });

    test('缓存损坏时按未登录处理', () {
      final InMemorySessionStore store = InMemorySessionStore(
        token: 'abc',
        userJson: '{not-json',
      );
      final MockAuthRepository repo = MockAuthRepository(store);

      expect(repo.restore(), isNull);
    });
  });
}
