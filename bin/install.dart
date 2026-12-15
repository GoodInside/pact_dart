/// Install the `libpact` dependency.
///
/// Currently, this is not managed by `pub` due to limitations:
///   - https://github.com/dart-lang/pub/issues/39
///   - https://github.com/dart-lang/pub/issues/3693
library;

import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:args/args.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;

const defaultVersion = '0.5.14';

/// SHA-256 of each release asset, keyed by version and asset name.
///
/// The release's own `.sha256` files are served from the same place as the
/// assets, so they only catch a corrupted download. These pins are what catch
/// a replaced one. A version without pins is still checked against the
/// release's `.sha256` file, with a warning.
const pinnedChecksums = <String, Map<String, String>>{
  '0.5.14': {
    'libpact_ffi-linux-x86_64.so.gz':
        'c13673fdb3047f7cd5a4d6656f7b24951a15cdb6b8ad4f10ef205b6a0eeefd5f',
    'libpact_ffi-linux-aarch64.so.gz':
        '9d0857d12469e0d43210d20fdd0a7aff2a483eecfa412ca69a212a29f29dae8b',
    'libpact_ffi-macos-x86_64.dylib.gz':
        '9a8c92c9fe723f4e1b7ff9d5a2e9864005accf41f273af8cf1a112d1d0902864',
    'libpact_ffi-macos-aarch64.dylib.gz':
        'f26af95d96603f76cf38d4037474df08103a651a255775b9ab13e9c2b7855fa2',
    'pact_ffi-windows-x86_64.dll.gz':
        '318a1b7d38633346c9d4d91fc5cf7a2ba5379d19a8de7986e710be0731497ff6',
    'pact_ffi-windows-aarch64.dll.gz':
        '7bae98b2e374b61cb48db78cf5e3ae904a9f8a56badd54d9087ef0e948885845',
  },
};

String getPlatformFileType() {
  switch (Platform.operatingSystem) {
    case 'macos':
      return 'dylib';

    case 'linux':
      return 'so';

    case 'windows':
      return 'dll';

    default:
      throw UnsupportedError(
        '${Platform.operatingSystem} is unsupported by pact_dart.',
      );
  }
}

String getLibDirectory() {
  final env = Platform.environment['PACT_DART_LIB_DOWNLOAD_PATH'];
  if (env != null && env.isNotEmpty) {
    return env;
  }

  switch (Platform.operatingSystem) {
    case 'windows':
      final programFiles =
          Platform.environment['ProgramFiles'] ?? 'C:\\Program Files';
      return '$programFiles\\PactDart';

    case 'macos':
    case 'linux':
      return '/usr/local/lib';

    default:
      final home = Platform.environment['HOME'] ??
          Platform.environment['USERPROFILE'] ??
          '.';
      return '$home/.pact_dart/lib';
  }
}

String getArchitecture() {
  final abi = Abi.current().toString();
  final arch = abi.split('_').last;

  switch (arch) {
    case 'arm64':
    case 'arm':
      return 'aarch64';

    case 'x64':
      return 'x86_64';

    case 'ia32':
      return 'x86';

    case 'riscv64':
    case 'riscv32':
      throw UnsupportedError('RISC-V is not currently supported');

    default:
      print('Warning: Unknown architecture: $arch, defaulting to x86_64');
      return 'x86_64';
  }
}

String getAssetName(String name) {
  return '$name-${Platform.operatingSystem}-${getArchitecture()}.${getPlatformFileType()}.gz';
}

Uri getReleaseUri(String version, String fileName) {
  final path =
      '/pact-foundation/pact-reference/releases/download/libpact_ffi-v$version/$fileName';

  return Uri(scheme: 'https', host: 'github.com', path: path);
}

Uri getHeadersUri(String version) => getReleaseUri(version, 'pact.h');

String sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();

/// The first field of a `.sha256` file, which is formatted as
/// `<hash>  <file name>`.
String parsePublishedChecksum(String sha256File) {
  final hash = sha256File.trim().split(RegExp(r'\s+')).first;
  if (hash.isEmpty) {
    throw FormatException('Empty .sha256 file');
  }

  return hash.toLowerCase();
}

/// Returns why [bytes] must not be installed, or null if they can be.
String? checksumError(
  List<int> bytes, {
  required String published,
  required String? pinned,
}) {
  final actual = sha256Hex(bytes);
  if (actual != published) {
    return 'Checksum mismatch: got $actual, the release .sha256 says $published';
  }

  if (pinned != null && actual != pinned) {
    return 'Checksum mismatch: got $actual, pinned $pinned';
  }

  return null;
}

/// Whether [libFile] is already the library inside the verified [archiveFile].
bool isInstalledFrom(File archiveFile, File libFile, String pinned) {
  if (!archiveFile.existsSync() || !libFile.existsSync()) {
    return false;
  }

  final archiveBytes = archiveFile.readAsBytesSync();
  if (sha256Hex(archiveBytes) != pinned) {
    return false;
  }

  return sha256Hex(GZipCodec().decode(archiveBytes)) ==
      sha256Hex(libFile.readAsBytesSync());
}

Future<Uint8List> download(Uri uri) async {
  final res = await http.get(uri);
  if (res.statusCode != 200) {
    throw Exception(
      'Resource returned a non-success status code (got ${res.statusCode})',
    );
  }

  return res.bodyBytes;
}

/// Writes to a temporary file next to [target] and renames it into place, so
/// an interrupted write never leaves a partial file at [target]. Each call
/// gets its own directory from the OS, so writes running at the same time, in
/// this process or another, never share a temporary file.
Future<void> writeAtomically(File target, List<int> bytes) async {
  await target.parent.create(recursive: true);
  final staging =
      await target.parent.createTemp('.${path.basename(target.path)}.');
  try {
    final temporary = File(path.join(staging.path, 'download'));
    await temporary.writeAsBytes(bytes, flush: true);
    await temporary.rename(target.path);
  } finally {
    await staging.delete(recursive: true);
  }
}

void main(List<String> args) async {
  final parser = ArgParser()
    ..addOption(
      'version',
      abbr: 'v',
      defaultsTo: defaultVersion,
      help: 'Pact FFI version to install',
    )
    ..addFlag(
      "include-headers",
      abbr: "i",
      defaultsTo: false,
      help: "Download Pact FFI headers for development",
    );

  final options = parser.parse(args);
  final version = options['version'] as String;
  final includeHeaders = options['include-headers'];

  final libName = Platform.isWindows ? 'pact_ffi' : 'libpact_ffi';
  final assetName = getAssetName(libName);
  final libDir = getLibDirectory();
  final libFile = File(path.join(libDir, '$libName.${getPlatformFileType()}'));
  final archiveFile = File(path.join(libDir, assetName));
  final pinned = pinnedChecksums[version]?[assetName];

  if (pinned != null && isInstalledFrom(archiveFile, libFile, pinned)) {
    print('Pact FFI $version is already installed at ${libFile.path}');
  } else {
    final libUri = getReleaseUri(version, assetName);
    print('Getting $libName $version from $libUri...');

    final Uint8List archiveBytes;
    final String published;
    try {
      archiveBytes = await download(libUri);
      published = parsePublishedChecksum(
        String.fromCharCodes(
          await download(getReleaseUri(version, '$assetName.sha256')),
        ),
      );
    } catch (e) {
      print('Unable to download $libName: $e.');
      exit(1);
    }

    final error = checksumError(
      archiveBytes,
      published: published,
      pinned: pinned,
    );
    if (error != null) {
      print('Refusing to install $assetName. $error');
      exit(1);
    }

    if (pinned == null) {
      print(
        'Warning: no pinned checksum for $assetName in version $version. It was checked only against the release .sha256 file.',
      );
    }

    print('Saving $libName to $libDir...');
    try {
      await writeAtomically(libFile, GZipCodec().decode(archiveBytes));
      await writeAtomically(archiveFile, archiveBytes);
    } catch (e) {
      print('Unable to save library to disk: $e');
      exit(1);
    }
  }

  if (includeHeaders == true) {
    final headerUri = getHeadersUri(version);
    print("Getting `pact.h` from $headerUri");

    try {
      final bytes = await download(headerUri);
      await writeAtomically(File('pact.h'), bytes);
    } catch (e) {
      print("Unable to download pact.h: $e.");
      exit(1);
    }
  }
}
