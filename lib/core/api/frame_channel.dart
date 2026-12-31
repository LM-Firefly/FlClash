import 'dart:typed_data';

/// One connection, over once [frames] is done.
abstract interface class FrameChannel {
  Stream<Uint8List> get frames;

  void send(List<int> frame);

  Future<void> close();
}
