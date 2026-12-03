import 'package:maslaki/core/network/api_error_mapper.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

void main() {
  group('api error mapper', () {
    test('extracts phone verification code for recoverable cart actions', () {
      final request = RequestOptions(path: '/api/coupons/validate');
      final error = DioException(
        requestOptions: request,
        response: Response(
          requestOptions: request,
          statusCode: 428,
          data: {'message': 'PHONE_VERIFICATION_REQUIRED'},
        ),
      );

      expect(extractApiErrorCode(error), 'PHONE_VERIFICATION_REQUIRED');
    });

    test('maps phone verification requirement instead of a server error', () {
      final request = RequestOptions(path: '/api/orders/my');
      final error = DioException(
        requestOptions: request,
        response: Response(
          requestOptions: request,
          statusCode: 428,
          data: {'message': 'PHONE_VERIFICATION_REQUIRED'},
        ),
      );

      final english = Intl.withLocale(
        'en',
        () => mapDioError(error, fallback: 'Unable to connect to the server.'),
      );
      final arabic = Intl.withLocale(
        'ar',
        () => mapDioError(error, fallback: 'تعذر الاتصال بالخادم.'),
      );

      expect(english, 'Please verify your account to continue.');
      expect(arabic, 'يرجى تأكيد حسابك للمتابعة.');
    });

    test('maps stable backend codes using current locale', () {
      final error = DioException(
        requestOptions: RequestOptions(path: '/api/auth/login'),
        response: Response(
          requestOptions: RequestOptions(path: '/api/auth/login'),
          statusCode: 409,
          data: {'message': 'PHONE_EXISTS'},
        ),
      );

      final english = Intl.withLocale(
        'en',
        () => mapDioError(error, fallback: 'fallback'),
      );
      final arabic = Intl.withLocale(
        'ar',
        () => mapDioError(error, fallback: 'fallback'),
      );

      expect(english, 'This phone number is already registered.');
      expect(arabic, 'رقم الهاتف مسجل مسبقًا.');
    });

    test('builds localized validation messages from field list', () {
      final error = DioException(
        requestOptions: RequestOptions(path: '/api/payments'),
        response: Response(
          requestOptions: RequestOptions(path: '/api/payments'),
          statusCode: 422,
          data: {
            'message': 'VALIDATION_ERROR',
            'fields': ['amount', 'merchantId'],
          },
        ),
      );

      final message = Intl.withLocale(
        'en',
        () => mapDioError(error, fallback: 'fallback'),
      );

      expect(message, 'Enter a valid amount.\nSelect a merchant first.');
    });

    test('parses field map and form code from validation payload', () {
      final parsed = parseBackendFieldErrors({
        'message': 'VALIDATION_ERROR',
        'fields': {
          'phone': 'PHONE_EXISTS',
          'buildingNumber': 'REQUIRED',
          '_form': 'ADDRESS_INVALID',
        },
      });

      expect(parsed.messageCode, 'VALIDATION_ERROR');
      expect(parsed.codeFor('phone'), 'PHONE_EXISTS');
      expect(parsed.codeFor('buildingNumber'), 'REQUIRED');
      expect(parsed.formCode, 'ADDRESS_INVALID');
    });

    test('parses details.fields when top-level fields are absent', () {
      final error = DioException(
        requestOptions: RequestOptions(path: '/api/company/branch'),
        response: Response(
          requestOptions: RequestOptions(path: '/api/company/branch'),
          statusCode: 400,
          data: {
            'message': 'VALIDATION_ERROR',
            'details': {
              'fields': {'apartment': 'REQUIRED', '_form': 'ADDRESS_INVALID'},
            },
          },
        ),
      );

      final parsed = parseBackendFieldErrors(error);

      expect(parsed.codeFor('apartment'), 'REQUIRED');
      expect(parsed.formCode, 'ADDRESS_INVALID');
    });

    test('treats public NO_TOKEN responses as generic failures', () {
      final error = DioException(
        requestOptions: RequestOptions(path: '/api/realtime/token'),
        response: Response(
          requestOptions: RequestOptions(path: '/api/realtime/token'),
          statusCode: 401,
          data: {'message': 'NO_TOKEN'},
        ),
      );

      final message = Intl.withLocale(
        'en',
        () => mapDioError(error, fallback: 'fallback'),
      );

      expect(message, 'fallback');
    });

    test('maps forbidden app surface errors to a clear message', () {
      final error = DioException(
        requestOptions: RequestOptions(path: '/api/auth/login'),
        response: Response(
          requestOptions: RequestOptions(path: '/api/auth/login'),
          statusCode: 403,
          data: {'message': 'FORBIDDEN_APP_SURFACE'},
        ),
      );

      final message = Intl.withLocale(
        'en',
        () => mapDioError(error, fallback: 'fallback'),
      );

      expect(message, 'This account is not allowed on this app surface.');
    });

    test('maps expired OTP proof to a recoverable registration message', () {
      final request = RequestOptions(path: '/api/auth/register');
      final error = DioException(
        requestOptions: request,
        response: Response(
          requestOptions: request,
          statusCode: 403,
          data: {'message': 'OTP_PROOF_INVALID_OR_EXPIRED'},
        ),
      );

      final message = Intl.withLocale(
        'en',
        () => mapDioError(error, fallback: 'fallback'),
      );

      expect(
        message,
        'Phone verification expired. Request a new OTP and try again.',
      );
    });

    test('maps owner already has merchant errors to a clear message', () {
      final error = DioException(
        requestOptions: RequestOptions(path: '/api/owner/register'),
        response: Response(
          requestOptions: RequestOptions(path: '/api/owner/register'),
          statusCode: 409,
          data: {'message': 'OWNER_ALREADY_HAS_MERCHANT'},
        ),
      );

      final english = Intl.withLocale(
        'en',
        () => mapDioError(error, fallback: 'fallback'),
      );
      final arabic = Intl.withLocale(
        'ar',
        () => mapDioError(error, fallback: 'fallback'),
      );

      expect(english, 'This owner account is already linked to another store.');
      expect(arabic, 'هذا الحساب مرتبط بمتجر آخر بالفعل.');
    });

    test(
      'treats provider registration NO_TOKEN responses as generic failures',
      () {
        final error = DioException(
          requestOptions: RequestOptions(
            path: '/api/services/provider/register',
          ),
          response: Response(
            requestOptions: RequestOptions(
              path: '/api/services/provider/register',
            ),
            statusCode: 401,
            data: {'message': 'NO_TOKEN'},
          ),
        );

        final message = Intl.withLocale(
          'en',
          () => mapDioError(error, fallback: 'fallback'),
        );

        expect(message, 'fallback');
      },
    );
  });
}
