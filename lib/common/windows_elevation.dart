import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:fl_clash/enum/enum.dart';

import 'print.dart';
import 'system.dart';

final class _ShellExecuteInfoW extends Struct {
  @Uint32()
  external int cbSize;
  @Uint32()
  external int fMask;
  @IntPtr()
  external int hwnd;
  external Pointer<Utf16> lpVerb;
  external Pointer<Utf16> lpFile;
  external Pointer<Utf16> lpParameters;
  external Pointer<Utf16> lpDirectory;
  @Int32()
  external int nShow;
  @IntPtr()
  external int hInstApp;
  external Pointer<Void> lpIDList;
  external Pointer<Utf16> lpClass;
  @IntPtr()
  external int hkeyClass;
  @Uint32()
  external int dwHotKey;
  @IntPtr()
  external int hIconOrMonitor;
  @IntPtr()
  external int hProcess;
}

class WindowsElevation {
  static const _swShowNormal = 1;
  static const _seeMaskFlagNoUi = 0x00000400;

  final _shell32 = DynamicLibrary.open('shell32.dll');

  /// False when it did not start, the user's refusal included.
  bool run(String command, String arguments) {
    final commandPtr = command.toNativeUtf16();
    final argumentsPtr = arguments.toNativeUtf16();
    final operationPtr = 'runas'.toNativeUtf16();
    final info = calloc<_ShellExecuteInfoW>();
    try {
      info.ref
        ..cbSize = sizeOf<_ShellExecuteInfoW>()
        ..fMask = _seeMaskFlagNoUi
        ..lpVerb = operationPtr
        ..lpFile = commandPtr
        ..lpParameters = argumentsPtr
        ..nShow = _swShowNormal;
      final shellExecuteEx = _shell32
          .lookupFunction<
            Int32 Function(Pointer<_ShellExecuteInfoW>),
            int Function(Pointer<_ShellExecuteInfoW>)
          >('ShellExecuteExW');
      final started = shellExecuteEx(info) != 0;
      if (!started) {
        commonPrint.log(
          'windows runas failed: $command $arguments',
          logLevel: LogLevel.warning,
        );
      }
      return started;
    } finally {
      calloc.free(info);
      calloc.free(commandPtr);
      calloc.free(argumentsPtr);
      calloc.free(operationPtr);
    }
  }
}

final windowsElevation = system.isWindows ? WindowsElevation() : null;
