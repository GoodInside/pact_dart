import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:test/test.dart';

import '../../bin/install.dart';

void main() {
  final archive = utf8.encode('verified archive');
  final archiveHash = sha256Hex(archive);

  group('parsePublishedChecksum', () {
    test('reads the hash from a sha256sum line', () {
      expect(parsePublishedChecksum('ABC123  libpact_ffi.so.gz\n'), 'abc123');
    });

    test('rejects an empty file', () {
      expect(() => parsePublishedChecksum('  \n'),
          throwsA(isA<FormatException>()));
    });
  });

  group('checksumError', () {
    test('accepts bytes matching the release and the pin', () {
      expect(
          checksumError(archive, published: archiveHash, pinned: archiveHash),
          isNull);
    });

    test('accepts bytes matching the release when nothing is pinned', () {
      expect(
          checksumError(archive, published: archiveHash, pinned: null), isNull);
    });

    test('rejects bytes that do not match the release .sha256', () {
      expect(checksumError(archive, published: 'f' * 64, pinned: archiveHash),
          contains('release .sha256'));
    });

    test('rejects bytes that match the release but not the pin', () {
      expect(checksumError(archive, published: archiveHash, pinned: 'f' * 64),
          contains('pinned'));
    });
  });

  group('isInstalledFrom', () {
    late Directory directory;
    late File archiveFile;
    late File libFile;
    final library = utf8.encode('native library bytes');
    final compressed = GZipCodec().encode(library);

    setUp(() {
      directory = Directory.systemTemp.createTempSync('pact_install_');
      archiveFile = File(path.join(directory.path, 'lib.gz'))
        ..writeAsBytesSync(compressed);
      libFile = File(path.join(directory.path, 'lib'))
        ..writeAsBytesSync(library);
    });

    tearDown(() => directory.deleteSync(recursive: true));

    test('is true when the archive matches the pin and holds the library', () {
      expect(
          isInstalledFrom(archiveFile, libFile, sha256Hex(compressed)), isTrue);
    });

    test('is false when the archive does not match the pin', () {
      expect(isInstalledFrom(archiveFile, libFile, 'f' * 64), isFalse);
    });

    test('is false when the installed library was changed', () {
      libFile.writeAsBytesSync([...library, 0]);
      expect(isInstalledFrom(archiveFile, libFile, sha256Hex(compressed)),
          isFalse);
    });

    test('is false when the library is missing', () {
      libFile.deleteSync();
      expect(isInstalledFrom(archiveFile, libFile, sha256Hex(compressed)),
          isFalse);
    });
  });

  group('writeAtomically', () {
    late Directory directory;

    setUp(() {
      directory = Directory.systemTemp.createTempSync('pact_install_');
    });

    tearDown(() => directory.deleteSync(recursive: true));

    test('concurrent writes to the same file all succeed', () async {
      final target = File(path.join(directory.path, 'lib'));
      final bytes = utf8.encode('library');

      await Future.wait(
          List.generate(8, (_) => writeAtomically(target, bytes)));

      expect(target.readAsBytesSync(), bytes);
      expect(directory.listSync(), hasLength(1));
    });
  });
}
