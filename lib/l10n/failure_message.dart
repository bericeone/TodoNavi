import 'dart:io';

import 'package:flutter/foundation.dart';

import 'app_locale.dart';

/// A validation message prepared for display at the point of failure.
class UserFacingFailure implements Exception {
  const UserFacingFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

class UserFacingFormatException extends FormatException
    implements UserFacingFailure {
  const UserFacingFormatException(super.message);
}

class UserFacingStateError extends StateError implements UserFacingFailure {
  UserFacingStateError(super.message);
}

class UserFacingFileException extends FileSystemException
    implements UserFacingFailure {
  const UserFacingFileException(super.message);
}

String failureMessage(Object failure, String en, String zh) {
  if (failure is UserFacingFailure) return failure.message;
  debugPrint('$en $failure');
  return tr(en, zh);
}
