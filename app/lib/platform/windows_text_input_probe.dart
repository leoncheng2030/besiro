import 'dart:ffi';

import 'package:ffi/ffi.dart';

/// Polls Windows UI Automation for whether the focused control accepts text
/// input. The actual UIA COM work happens in the bundled native
/// `besiro_input_focus.dll` so it can never crash the Dart runtime through a bad
/// COM vtable call.
class WindowsTextInputProbe {
  WindowsTextInputProbe();

  DynamicLibrary? _library;
  int Function()? _isTextInput;

  Future<void> start() async {
    try {
      final library = DynamicLibrary.open('besiro_input_focus.dll');
      final function = library.lookupFunction<Int32 Function(), int Function()>(
        'besiro_input_focus_is_text_input',
      );
      _library = library;
      _isTextInput = function;
    } on Object {
      _library = null;
      _isTextInput = null;
    }
  }

  Future<bool> isTextInputFocused() async {
    final function = _isTextInput;
    if (function == null) return false;
    try {
      return function() != 0;
    } on Object {
      return false;
    }
  }

  Future<void> stop() async {
    _isTextInput = null;
    _library = null;
  }
}
