import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path/path.dart' as p;

import 'files.dart';

enum ImageFormat {
  jpg('JPG', 'jpg', CompressFormat.jpeg),
  png('PNG', 'png', CompressFormat.png),
  webp('WebP', 'webp', CompressFormat.webp),
  heic('HEIC', 'heic', CompressFormat.heic);

  const ImageFormat(this.label, this.ext, this.native);
  final String label;
  final String ext;
  final CompressFormat native;

  bool get lossy => this != png;

  static ImageFormat? fromPath(String path) => switch (p.extension(path).toLowerCase()) {
    '.jpg' || '.jpeg' => jpg,
    '.png' => png,
    '.webp' => webp,
    '.heic' || '.heif' => heic,
    _ => null,
  };
}

class ImageResult {
  const ImageResult(this.source, this.output, this.before, this.after);
  final String source;
  final String output;
  final int before;
  final int after;
}

/// Mã hóa/giải mã ảnh bằng codec của hệ điều hành (nhanh, có tăng tốc phần
/// cứng, hỗ trợ HEIC) thay vì codec viết bằng Dart.
class ImageService {
  ImageService._();

  /// Kích thước ảnh sau khi áp dụng hướng xoay EXIF, không cần giải mã toàn bộ.
  static Future<(int, int)> sizeOf(String path) async {
    var size = (0, 0);
    final buffer = await ui.ImmutableBuffer.fromFilePath(path);
    final codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (w, h) {
        size = (w, h);
        return const ui.TargetImageSize(width: 1, height: 1);
      },
    );
    codec.dispose();
    return size;
  }

  /// Nén ảnh. [maxSide] giới hạn cạnh dài; [targetBytes] tự dò chất lượng để
  /// file không vượt quá dung lượng cho trước.
  static Future<ImageResult> compress(
    String path, {
    required ImageFormat format,
    int quality = 75,
    int? maxSide,
    int? targetBytes,
    bool keepExif = false,
  }) async {
    final (w, h) = await sizeOf(path);
    final scale = maxSide == null ? 1.0 : min(1.0, maxSide / max(w, h));
    final tw = max(1, (w * scale).round()), th = max(1, (h * scale).round());
    final flat = await _flattenIfNeeded(path, format);

    Future<Uint8List> encode(int q) => _encode(flat, format, tw, th, q, keepExif);
    final Uint8List bytes;
    if (targetBytes != null && format.lossy) {
      bytes = await fitToSize(encode, targetBytes);
    } else {
      bytes = await encode(quality);
    }

    final before = await File(path).length();
    // Nén cùng định dạng mà file lớn hơn thì trả lại bản gốc.
    final useOriginal =
        bytes.length >= before && scale == 1 && ImageFormat.fromPath(path) == format;
    final out = await WorkFiles.newPath('${baseName(path)}_nen.${format.ext}');
    if (useOriginal) {
      await File(path).copy(out);
    } else {
      await File(out).writeAsBytes(bytes);
    }
    return ImageResult(path, out, before, useOriginal ? before : bytes.length);
  }

  static Future<ImageResult> convert(String path, ImageFormat format, {int quality = 92}) async {
    final (w, h) = await sizeOf(path);
    final bytes = await _encode(await _flattenIfNeeded(path, format), format, w, h, quality, false);
    final out = await WorkFiles.newPath('${baseName(path)}.${format.ext}');
    await File(out).writeAsBytes(bytes);
    return ImageResult(path, out, await File(path).length(), bytes.length);
  }

  /// Đổi về đúng [width]×[height]. Giải mã thẳng ở kích thước đích nên ảnh
  /// 50 MP thu nhỏ cũng không tốn bộ nhớ cho bản đầy đủ.
  static Future<ImageResult> resize(
    String path, {
    required int width,
    required int height,
    required ImageFormat format,
    int quality = 92,
  }) async {
    final png = await _redraw(path, width, height, whiteBackground: format == ImageFormat.jpg);
    final bytes = await _encode(png, format, width, height, quality, false);
    final out = await WorkFiles.newPath('${baseName(path)}_${width}x$height.${format.ext}');
    await File(out).writeAsBytes(bytes);
    return ImageResult(path, out, await File(path).length(), bytes.length);
  }

  /// Bản JPEG đã xoay đúng chiều và vừa phải để đưa vào OCR. Ảnh 48 MP không
  /// giúp nhận dạng tốt hơn mà chỉ tốn RAM và thời gian.
  static Future<String> prepareForOcr(String path, {int maxSide = 3000}) async {
    final (w, h) = await sizeOf(path);
    final s = min(1.0, maxSide / max(w, h));
    final bytes = await _encode(
      path,
      ImageFormat.jpg,
      max(1, (w * s).round()),
      max(1, (h * s).round()),
      92,
      false,
    );
    final out = await WorkFiles.newPath('ocr.jpg');
    await File(out).writeAsBytes(bytes);
    return out;
  }

  static Future<Uint8List> _encode(
    String path,
    ImageFormat format,
    int w,
    int h,
    int quality,
    bool keepExif,
  ) async {
    final bytes = await FlutterImageCompress.compressWithFile(
      path,
      minWidth: w,
      minHeight: h,
      quality: quality,
      format: format.native,
      keepExif: keepExif && format == ImageFormat.jpg,
    );
    if (bytes == null || bytes.isEmpty) {
      throw StateError('Thiết bị không mã hóa được ${format.label}');
    }
    return bytes;
  }

  /// JPG không có alpha: phần trong suốt sẽ thành màu đen nếu không lót nền.
  static Future<String> _flattenIfNeeded(String path, ImageFormat target) async {
    final src = ImageFormat.fromPath(path);
    if (target != ImageFormat.jpg || src == ImageFormat.jpg || src == ImageFormat.heic) {
      return path;
    }
    final (w, h) = await sizeOf(path);
    return _redraw(path, w, h, whiteBackground: true);
  }

  static Future<String> _redraw(
    String path,
    int width,
    int height, {
    required bool whiteBackground,
  }) async {
    final buffer = await ui.ImmutableBuffer.fromFilePath(path);
    final codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (_, _) => ui.TargetImageSize(width: width, height: height),
    );
    final frame = (await codec.getNextFrame()).image;
    codec.dispose();
    var image = frame;
    if (whiteBackground) {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder)
        ..drawColor(const ui.Color(0xFFFFFFFF), ui.BlendMode.src)
        ..drawImage(frame, ui.Offset.zero, ui.Paint());
      final picture = recorder.endRecording();
      image = await picture.toImage(width, height);
      picture.dispose();
      frame.dispose();
    }
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final out = await WorkFiles.newPath('redraw.png');
      await File(out).writeAsBytes(Uint8List.sublistView(data!));
      return out;
    } finally {
      image.dispose();
    }
  }
}

/// Tìm nhị phân chất lượng cao nhất sao cho kết quả ≤ [target] byte. Nếu mức
/// thấp nhất vẫn quá lớn thì trả về kết quả của mức đó.
Future<Uint8List> fitToSize(Future<Uint8List> Function(int quality) encode, int target) async {
  var lo = 5, hi = 95;
  Uint8List? best;
  while (lo <= hi) {
    final mid = (lo + hi) ~/ 2;
    final b = await encode(mid);
    if (b.length <= target) {
      best = b;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  return best ?? await encode(5);
}
