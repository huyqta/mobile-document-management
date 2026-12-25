import 'dart:io';

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:pdfrx/pdfrx.dart';

import 'files.dart';
import 'image_service.dart';
import 'pdf_service.dart';

/// OCR chạy hoàn toàn trên máy bằng ML Kit; model Latin đóng gói sẵn trong app
/// nên dùng được khi không có mạng.
class OcrService {
  final _recognizer = TextRecognizer(script: TextRecognitionScript.latin);

  Future<void> close() => _recognizer.close();

  Future<String> image(String path) async =>
      _recognizeAndDelete(await ImageService.prepareForOcr(path));

  /// Xử lý tuần tự từng trang để bộ nhớ ổn định với tài liệu dài. Trang nào có
  /// sẵn lớp chữ thì lấy trực tiếp: nhanh hơn và chính xác tuyệt đối.
  Stream<OcrPage> pdf(PdfDocument doc) async* {
    for (final page in doc.pages) {
      final embedded = (await page.loadText())?.fullText ?? '';
      if (hasUsableText(embedded)) {
        yield OcrPage(page.pageNumber, embedded.trim(), fromTextLayer: true);
        continue;
      }
      final file = await WorkFiles.newPath('page.jpg');
      await File(file).writeAsBytes(await PdfService.renderJpeg(page));
      yield OcrPage(page.pageNumber, await _recognizeAndDelete(file), fromTextLayer: false);
    }
  }

  Future<String> _recognizeAndDelete(String path) async {
    try {
      return (await _recognizer.processImage(InputImage.fromFilePath(path))).text;
    } finally {
      await File(path).parent.delete(recursive: true);
    }
  }
}

class OcrPage {
  const OcrPage(this.number, this.text, {required this.fromTextLayer});
  final int number;
  final String text;
  final bool fromTextLayer;
}

/// Trang scan thường chỉ có số trang hoặc rác trong lớp chữ, nên đòi hỏi một
/// lượng chữ tối thiểu; nhiều ký tự thay thế U+FFFD nghĩa là font hỏng.
bool hasUsableText(String text) {
  final letters = RegExp(r'[\p{L}\p{N}]', unicode: true).allMatches(text).length;
  final broken = '\uFFFD'.allMatches(text).length;
  return letters >= 20 && broken * 10 < letters;
}
