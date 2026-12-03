import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maslaki/features/games/data/game_error.dart';
import 'package:maslaki/features/games/state/knowledge_match_controller.dart';

DioException _rejected(int status, Object? data) {
  final request = RequestOptions(path: '/api/games');
  return DioException.badResponse(
    statusCode: status,
    requestOptions: request,
    response: Response(requestOptions: request, statusCode: status, data: data),
  );
}

void main() {
  test('reads the code the real server sends in message', () {
    // Exactly what error.middleware.js returns.
    final error = _rejected(403, {
      'message': 'MAFIA_ROOM_FORBIDDEN',
      'requestId': 'x',
    });
    expect(gameErrorCode(error), 'MAFIA_ROOM_FORBIDDEN');
    expect('$error'.contains('MAFIA_ROOM_FORBIDDEN'), isFalse);
    expect(
      knowledgeErrorCode(_rejected(409, {'message': 'DISTRICT_INVALID'})),
      'DISTRICT_INVALID',
    );
  });

  test('prefers code over readable text and ignores readable text', () {
    expect(
      gameErrorCode(
        _rejected(426, {
          'code': 'GAME_UPDATE_REQUIRED',
          'message': 'حدّث التطبيق',
        }),
      ),
      'GAME_UPDATE_REQUIRED',
    );
    expect(gameErrorCode(_rejected(500, {'message': 'حدث خطأ'})), '');
    expect(gameErrorCode(_rejected(502, '<html>')), '');
    expect(knowledgeErrorCode(_rejected(502, '<html>')), '502');
    expect(
      gameErrorCode(StateError('MICROPHONE_PERMISSION_DENIED')),
      'MICROPHONE_PERMISSION_DENIED',
    );
    expect(gameErrorCode(StateError('network offline')), '');
  });

  test('a rejected district explains itself', () {
    expect(
      knowledgeErrorText(_rejected(409, {'message': 'DISTRICT_INVALID'})),
      contains('المنطقة'),
    );
    expect(
      knowledgeErrorText(_rejected(429, {'message': 'RATE_LIMIT_EXCEEDED'})),
      contains('طلبات كثيرة'),
    );
  });
}
