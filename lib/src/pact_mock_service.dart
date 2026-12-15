import 'dart:convert';
import 'dart:ffi';
import 'package:ffi/ffi.dart';

import 'package:pact_dart/src/errors.dart';
import 'package:pact_dart/src/interaction.dart';
import 'package:pact_dart/src/bindings/bindings.dart';
import 'package:pact_dart/src/bindings/constants.dart';

import 'package:pact_dart/gen/library.dart' show PactSpecification;
import 'package:pact_dart/src/utils/logging.dart';

/// The Pact specification version a [PactMockService] writes.
///
/// [v4] is needed for matchers that only exist in V4, such as
/// [PactMatchers.ArrayContaining].
enum PactSpecVersion {
  v3(PactSpecification.PactSpecification_V3),
  v4(PactSpecification.PactSpecification_V4);

  const PactSpecVersion(this.ffiValue);

  final PactSpecification ffiValue;
}

class PactMockService {
  int port = 1235;
  String host = '127.0.0.1';

  late int handle;

  List<Interaction> interactions = [];

  PactMockService(String consumer, String provider,
      {String? host,
      int? port,
      String logLevelEnv = 'PACT_LOG_LEVEL',
      PactSpecVersion specification = PactSpecVersion.v3}) {
    final clogLevelEnv = logLevelEnv.toNativeUtf8().cast<Char>();

    try {
      bindings.pactffi_init(clogLevelEnv);
    } finally {
      calloc.free(clogLevelEnv);
    }

    final cConsumer = consumer.toNativeUtf8().cast<Char>();
    final cProvider = provider.toNativeUtf8().cast<Char>();

    try {
      handle = bindings.pactffi_new_pact(cConsumer, cProvider);
    } finally {
      calloc.free(cConsumer);
      calloc.free(cProvider);
    }

    if (!bindings.pactffi_with_specification(handle, specification.ffiValue)) {
      throw StateError(
          'Unable to set the Pact specification to ${specification.name}');
    }

    if (port != null) {
      this.port = port;
    }

    if (host != null) {
      this.host = host;
    }
  }

  String get addr {
    return '$host:$port';
  }

  bool hasMatchedInteractions() {
    return bindings.pactffi_mock_server_matched(port);
  }

  bool reset() {
    return bindings.pactffi_cleanup_mock_server(port);
  }

  /// Creates a new "Interaction" that describes the interaction
  /// between the provider and consumer.
  Interaction newInteraction({String description = ''}) {
    final interaction = Interaction(handle, description);
    interactions.add(interaction);

    return interaction;
  }

  /// Sends the Pact Handle to the a newly created "Mock Server"
  /// so that the interactions can be mocked
  void run({bool secure = false}) {
    if (secure) {
      log.warning(
          'Secure is currently no longer supported. https://github.com/matthewshirley/pact_dart/issues/6');
    }

    if (interactions.isEmpty) {
      throw NoInteractionsError();
    }

    log.info('Starting mock server on $addr');
    final hostUtf8 = host.toNativeUtf8().cast<Char>();
    final transportUtf8 = 'http'.toNativeUtf8().cast<Char>();
    final transportConfigUtf8 =
        jsonEncode({'corsPreflight': true}).toNativeUtf8().cast<Char>();

    try {
      final portOrStatus = bindings.pactffi_create_mock_server_for_transport(
          handle, hostUtf8, port, transportUtf8, transportConfigUtf8);

      if (portOrStatus != port) {
        throw PactCreateMockServerError(portOrStatus);
      }
    } finally {
      calloc.free(hostUtf8);
      calloc.free(transportUtf8);
      calloc.free(transportConfigUtf8);
    }
  }

  void onPactMismatches() {}

  /// Verifies the interactions were matched and writes the JSON contract
  void writePactFile({String directory = 'contracts', bool overwrite = false}) {
    final hasMatchedInteractions = this.hasMatchedInteractions();

    if (!hasMatchedInteractions) {
      final mismatches = bindings
          .pactffi_mock_server_mismatches(port)
          .cast<Utf8>()
          .toDartString();
      throw PactMatchFailure(mismatches);
    }

    final dir = directory.toNativeUtf8().cast<Char>();
    try {
      final result = bindings.pactffi_write_pact_file(port, dir, overwrite);

      if (result != PactWriteStatusCodes.OK) {
        throw PactWriteError(result);
      }
    } finally {
      calloc.free(dir);
    }
  }
}
