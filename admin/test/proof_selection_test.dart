import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/proof_selection.dart';

void main() {
  testWidgets('browser opening or file reading failure releases the picker', (
    tester,
  ) async {
    var cleaned = 0;
    final picker = ProofSelection<String>(
      read: () async => throw const FormatException('Unreadable'),
      cleanup: () {
        cleaned++;
      },
    );
    final failed = expectLater(picker.future, throwsA(isA<FormatException>()));
    await picker.changed();
    await failed;
    expect(cleaned, 1);
    final opening = ProofSelection<String>(
      read: () async => null,
      cleanup: () {
        cleaned++;
      },
    );
    final rejected = expectLater(opening.future, throwsA(isA<StateError>()));
    opening.fail(StateError('Browser refused'), StackTrace.current);
    await rejected;
    expect(cleaned, 2);
  });
  testWidgets(
    'focus without change reads the selected file once and cleans up',
    (tester) async {
      var reads = 0, cleaned = 0;
      String? value;
      final picker = ProofSelection<String>(
        read: () async {
          reads++;
          return 'synthetic.pdf';
        },
        cleanup: () {
          cleaned++;
        },
      );
      picker.future.then((v) => value = v);
      picker.returnedFocus();
      picker.returnedFocus();
      await tester.pump(const Duration(seconds: 1));
      expect(value, 'synthetic.pdf');
      await picker.changed();
      picker.cancel();
      expect(reads, 1);
      expect(cleaned, 1);
    },
  );

  testWidgets('cancel or empty selection resolves without a file', (
    tester,
  ) async {
    var cleaned = 0;
    final picker = ProofSelection<String>(
      read: () async => null,
      cleanup: () {
        cleaned++;
      },
    );
    final result = expectLater(picker.future, completion(isNull));
    picker.returnedFocus();
    await tester.pump(const Duration(seconds: 1));
    await result;
    picker.cancel();
    expect(cleaned, 1);
    final cancel = ProofSelection<String>(
      read: () async => throw StateError('Must not read'),
      cleanup: () {
        cleaned++;
      },
    );
    final cancelled = expectLater(cancel.future, completion(isNull));
    cancel.cancel();
    await cancelled;
    expect(cleaned, 2);
  });

  testWidgets(
    'missing all browser events expires and ignores a late selection',
    (tester) async {
      var reads = 0, cleaned = 0;
      final picker = ProofSelection<String>(
        read: () async {
          reads++;
          return 'late';
        },
        cleanup: () {
          cleaned++;
        },
      );
      final failed = expectLater(
        picker.future,
        throwsA(isA<FormatException>()),
      );
      await tester.pump(const Duration(minutes: 2));
      await failed;
      await picker.changed();
      expect(reads, 0);
      expect(cleaned, 1);
    },
  );

  testWidgets('late file read cannot complete a timed out picker twice', (
    tester,
  ) async {
    final read = Completer<String?>();
    var cleaned = 0;
    final picker = ProofSelection<String>(
      read: () => read.future,
      cleanup: () {
        cleaned++;
      },
    );
    final failed = expectLater(picker.future, throwsA(isA<FormatException>()));
    final loading = picker.changed();
    await tester.pump(const Duration(minutes: 2));
    await failed;
    read.complete('late');
    await loading;
    expect(cleaned, 1);
  });
}
