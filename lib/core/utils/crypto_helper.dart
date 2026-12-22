import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:encrypt/encrypt.dart' as enc;
import '../constants/app_constants.dart';

class CryptoHelper {
  static final Uint8List _defaultPassBytes =
      Uint8List.fromList(utf8.encode(AppConstants.secureKey));
  static const List<int> _saltedHeader = <int>[
    0x53,
    0x61,
    0x6C,
    0x74,
    0x65,
    0x64,
    0x5F,
    0x5F,
  ]; // "Salted__"

  static Uint8List _deriveKeyAndIv(Uint8List passBytes, Uint8List salt) {
    final passLen = passBytes.length;
    final saltLen = salt.length;
    final d = Uint8List(48);

    // d_0 = MD5(passphrase + salt)
    final firstInput = Uint8List(passLen + saltLen)
      ..setRange(0, passLen, passBytes)
      ..setRange(passLen, passLen + saltLen, salt);
    var dI = md5.convert(firstInput).bytes;
    d.setRange(0, 16, dI);

    // d_1 = MD5(d_0 + passphrase + salt), d_2 = MD5(d_1 + passphrase + salt)
    final nextInput = Uint8List(16 + passLen + saltLen)
      ..setRange(16, 16 + passLen, passBytes)
      ..setRange(16 + passLen, 16 + passLen + saltLen, salt);

    nextInput.setRange(0, 16, dI);
    dI = md5.convert(nextInput).bytes;
    d.setRange(16, 32, dI);

    nextInput.setRange(0, 16, dI);
    dI = md5.convert(nextInput).bytes;
    d.setRange(32, 48, dI);

    return d;
  }

  /// Encrypts plaintext using CryptoJS AES format (compatible with React CryptoJS.AES.encrypt)
  static String? encryptCryptoJS(String plaintext, [String? passphrase]) {
    if (plaintext.trim().isEmpty) return null;

    try {
      final rand = math.Random.secure();
      final salt = Uint8List.fromList(List.generate(8, (_) => rand.nextInt(256)));
      final passBytes = (passphrase == null || passphrase == AppConstants.secureKey)
          ? _defaultPassBytes
          : Uint8List.fromList(utf8.encode(passphrase));

      final d = _deriveKeyAndIv(passBytes, salt);
      final key = Uint8List.sublistView(d, 0, 32);
      final iv = Uint8List.sublistView(d, 32, 48);

      final encrypter = enc.Encrypter(enc.AES(enc.Key(key), mode: enc.AESMode.cbc, padding: 'PKCS7'));
      final encrypted = encrypter.encrypt(plaintext, iv: enc.IV(iv));

      final saltedBytes = Uint8List(8 + salt.length + encrypted.bytes.length)
        ..setRange(0, 8, _saltedHeader)
        ..setRange(8, 16, salt)
        ..setRange(16, 16 + encrypted.bytes.length, encrypted.bytes);

      return base64.encode(saltedBytes);
    } catch (_) {
      return null;
    }
  }

  /// Decrypts CryptoJS AES ciphertext (OpenSSL format: Salted__ + salt + ciphertext)
  static String? decryptCryptoJS(String? ciphertextBase64, [String? passphrase]) {
    if (ciphertextBase64 == null) return null;
    final trimmed = ciphertextBase64.trim();
    if (trimmed.isEmpty) return null;

    try {
      final cipherBytes = base64.decode(trimmed);
      if (cipherBytes.length < 16) return null;

      // Check for "Salted__" header directly without UTF-8 decoding
      for (int i = 0; i < 8; i++) {
        if (cipherBytes[i] != _saltedHeader[i]) return null;
      }

      final salt = Uint8List.sublistView(cipherBytes, 8, 16);
      final encrypted = Uint8List.sublistView(cipherBytes, 16);
      final passBytes = (passphrase == null || passphrase == AppConstants.secureKey)
          ? _defaultPassBytes
          : Uint8List.fromList(utf8.encode(passphrase));

      final d = _deriveKeyAndIv(passBytes, salt);
      final key = Uint8List.sublistView(d, 0, 32);
      final iv = Uint8List.sublistView(d, 32, 48);

      final encrypter = enc.Encrypter(enc.AES(enc.Key(key), mode: enc.AESMode.cbc, padding: 'PKCS7'));
      return encrypter.decrypt(enc.Encrypted(encrypted), iv: enc.IV(iv));
    } catch (_) {}
    return null;
  }
}
