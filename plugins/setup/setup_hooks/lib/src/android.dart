import 'package:code_assets/code_assets.dart';
import 'package:path/path.dart' as p;

import 'error.dart';
import 'target.dart';

/// bindgen runs the host's libclang, which does not know the NDK's headers.
Map<String, String> androidBindgenEnvironment(CodeConfig code) {
  if (code.targetOS != OS.android) return const {};
  final compiler = code.cCompiler?.compiler;
  if (compiler == null) {
    throw BuildException('An Android build needs the NDK, and none is set up');
  }
  final triple = rustTargetTriple(code);
  final clang = triple.replaceFirst('armv7-', 'armv7a-');
  final sysroot = p.join(p.dirname(p.dirname(p.fromUri(compiler))), 'sysroot');
  return {
    'BINDGEN_EXTRA_CLANG_ARGS_${triple.replaceAll('-', '_')}':
        '"--sysroot=$sysroot" --target=$clang${code.android.targetNdkApi}',
  };
}
