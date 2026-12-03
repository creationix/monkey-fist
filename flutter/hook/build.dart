// Builds the board generator, the Encantis core as C (../encantis/c, from
// `encantis lib`), into the app for each platform; lib/core/generator.dart
// calls it.
import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

const _sources = ['core.c', 'wasm-rt-exceptions-impl.c', 'wasm-rt-impl.c', 'wasm-rt-mem-impl.c', 'core-ffi.c'];

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final os = input.config.code.targetOS;
    await CBuilder.library(
      name: 'core',
      assetName: 'core/generator.dart',
      sources: [for (final f in _sources) '../encantis/c/$f'],
      includes: ['../encantis/c'],
      defines: {if (os == OS.windows) 'CORE_FFI_DLL': null},
      libraries: [if (os == OS.android || os == OS.linux) 'm'],
    ).run(input: input, output: output);
  });
}
