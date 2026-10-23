import 'dart:typed_data';

class ProofFile {
  ProofFile(this.name, this.mimeType, this.bytes);
  final String name, mimeType;
  final Uint8List bytes;
  void validate() {
    if (!['image/png', 'image/jpeg', 'application/pdf'].contains(mimeType) ||
        bytes.isEmpty ||
        bytes.length > 5 * 1024 * 1024) {
      throw const FormatException(
        'Choisis un PDF, PNG ou JPEG de 1 octet à 5 Mio.',
      );
    }
  }
}
