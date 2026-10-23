abstract class RealtimeWire {
  Stream<String> get messages;
  void send(String packet);
  void close();
}
