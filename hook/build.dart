// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:code_assets/code_assets.dart';
import 'package:crypto/crypto.dart';
import 'package:hooks/hooks.dart';

/// The library that lib/s_comm/code_editor/python/wasmtime.dart calls.
///
/// Wasmtime only has builds for these systems. Elsewhere, like on 32 bit
/// phones, the app has no Run button. The wheels on PyPI are the smallest
/// official builds of the library. To update: take the addresses and checksums
/// from https://pypi.org/pypi/wasmtime/json, and do the same in
/// nix/wasmtime.nix.
const _host = 'https://files.pythonhosted.org/packages';
const _builds = {
  (OS.android, Architecture.arm64): (
    '95/89/093b8f94d2e200a8b3aea966400e8daf5bf1ee3fbd0841b67d479aa73f5a/'
        'wasmtime-51.0.0-py3-none-android_26_arm64_v8a.whl',
    'ae46ab75887a5671698116de1cd1996d3a4cdce2a10dcceb412581c9269d083e',
  ),
  (OS.android, Architecture.x64): (
    'e4/3e/ece54166dcccd74b164dbe6d9ee4352a01fea9125d04d8e5df5fb079e58c/'
        'wasmtime-51.0.0-py3-none-android_26_x86_64.whl',
    '3064481dd2e8ab6c7363ce667827f9f891397f448e4e10c9347393fe80fbb768',
  ),
  (OS.linux, Architecture.x64): (
    '37/86/b15ec450e98047a9a468f6c883ebe3fba259ea6ddd2503f20aa450c3e957/'
        'wasmtime-51.0.0-py3-none-manylinux1_x86_64.whl',
    'cb4a48bae3de3c0ca99a67e05debbe4bfe48bea7f25ac71ee42fb3fd681ef93c',
  ),
  (OS.linux, Architecture.arm64): (
    '71/a3/44a3ece3508bd475c20932bb5a7574126c9b68b1a2c41055c53f38b5c1e5/'
        'wasmtime-51.0.0-py3-none-manylinux2014_aarch64.whl',
    '4c1ea115c98b1b0fe6dca5f7feb72691ec570fd153a6f9402920233118cacadb',
  ),
  (OS.windows, Architecture.x64): (
    '8c/77/4ab35eab43a4c333c19b41c6150335444b95cb45069959e3ea73b3b6ad7b/'
        'wasmtime-51.0.0-py3-none-win_amd64.whl',
    'ee0f1c5da515e1b8caaeb755102421a610704777830771d06290fb1e37a9cc49',
  ),
};

Future<void> main(List<String> args) => build(args, (input, output) async {
  if (!input.config.buildCodeAssets) return;
  final code = input.config.code;
  final target = (code.targetOS, code.targetArchitecture);
  final wheel = _builds[target];
  if (wheel == null) return;

  final name = target.$1 == OS.windows
      ? 's_comm_wasmtime.dll'
      : 'libs_comm_wasmtime.so';
  // Nix builds have no network, so nix/package.nix puts it here.
  var library = File.fromUri(input.packageRoot.resolve('hook/$name'));
  if (library.existsSync()) {
    output.dependencies.add(library.uri);
  } else {
    library = File.fromUri(
      input.outputDirectoryShared.resolve('${wheel.$2}/$name'),
    );
    if (!library.existsSync()) await _download(wheel, library);
  }
  output.assets.code.add(
    CodeAsset(
      package: input.packageName,
      name: 's_comm/code_editor/python/wasmtime.dart',
      linkMode: DynamicLoadingBundled(),
      file: library.uri,
    ),
  );
});

Future<void> _download((String, String) wheel, File library) async {
  final (path, checksum) = wheel;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 30);
  final BytesBuilder bytes;
  try {
    final request = await client.getUrl(Uri.parse('$_host/$path'));
    final response = await request.close();
    if (response.statusCode != 200) {
      throw HttpException('HTTP ${response.statusCode}', uri: request.uri);
    }
    bytes = await response
        .timeout(const Duration(seconds: 60))
        .fold(BytesBuilder(copy: false), (all, part) => all..add(part));
  } finally {
    client.close(force: true);
  }
  final data = bytes.takeBytes();
  if ('${sha256.convert(data)}' != checksum) {
    throw StateError('$path has the wrong checksum');
  }
  final entry = ZipDecoder()
      .decodeBytes(data)
      .files
      .singleWhere(
        (file) => RegExp(r'wasmtime\.(so|dll)$').hasMatch(file.name),
      );
  library.parent.createSync(recursive: true);
  // Renamed at the end, so a build that is stopped leaves no half of it.
  final part = File('${library.path}.$pid');
  part.writeAsBytesSync(entry.content);
  part.renameSync(library.path);
}
