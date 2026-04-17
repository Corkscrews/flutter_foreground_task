import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ServiceAlreadyStartedException', () {
    test('default message', () {
      final e = ServiceAlreadyStartedException();
      expect(e.message, 'The service has already started.');
    });

    test('custom message', () {
      final e = ServiceAlreadyStartedException('custom');
      expect(e.message, 'custom');
    });

    test('toString', () {
      final e = ServiceAlreadyStartedException();
      expect(
        e.toString(),
        'ServiceAlreadyStartedException: The service has already started.',
      );
    });

    test('implements Exception', () {
      expect(ServiceAlreadyStartedException(), isA<Exception>());
    });
  });

  group('ServiceNotInitializedException', () {
    test('default message', () {
      final e = ServiceNotInitializedException();
      expect(
        e.message,
        'Not initialized. Please call this function after calling the init function.',
      );
    });

    test('custom message', () {
      final e = ServiceNotInitializedException('custom');
      expect(e.message, 'custom');
    });

    test('toString', () {
      final e = ServiceNotInitializedException();
      expect(
        e.toString(),
        contains('ServiceNotInitializedException:'),
      );
    });

    test('implements Exception', () {
      expect(ServiceNotInitializedException(), isA<Exception>());
    });
  });

  group('ServiceNotStartedException', () {
    test('default message', () {
      final e = ServiceNotStartedException();
      expect(e.message, 'The service is not started.');
    });

    test('custom message', () {
      final e = ServiceNotStartedException('stopped');
      expect(e.message, 'stopped');
    });

    test('toString', () {
      final e = ServiceNotStartedException();
      expect(
        e.toString(),
        'ServiceNotStartedException: The service is not started.',
      );
    });

    test('implements Exception', () {
      expect(ServiceNotStartedException(), isA<Exception>());
    });
  });

  group('ServiceTimeoutException', () {
    test('default message', () {
      final e = ServiceTimeoutException();
      expect(e.message, contains('timed out'));
    });

    test('custom message', () {
      final e = ServiceTimeoutException('timeout');
      expect(e.message, 'timeout');
    });

    test('toString', () {
      final e = ServiceTimeoutException();
      expect(e.toString(), contains('ServiceTimeoutException:'));
    });

    test('implements Exception', () {
      expect(ServiceTimeoutException(), isA<Exception>());
    });
  });
}
