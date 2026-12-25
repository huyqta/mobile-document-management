import 'dart:io';

import 'package:native_exif/native_exif.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';

import '../core/format.dart';
import 'image_service.dart';
import 'pdf_service.dart';

class FileMetadata {
  const FileMetadata(this.sections, this.location);
  final Map<String, Map<String, String>> sections;

  /// Vĩ độ, kinh độ nếu ảnh có GPS.
  final (double, double)? location;
}

class MetadataService {
  MetadataService._();

  static Future<FileMetadata> read(String path, {PdfPasswordProvider? passwordProvider}) async {
    final stat = await File(path).stat();
    final file = {
      'Tên': p.basename(path),
      'Dung lượng': '${formatBytes(stat.size)} (${stat.size} byte)',
    };
    if (p.extension(path).toLowerCase() == '.pdf') {
      final doc = await PdfDocument.openFile(path, passwordProvider: passwordProvider);
      try {
        file['Số trang'] = '${doc.pages.length}';
        file['Mã hóa'] = doc.isEncrypted ? 'Có' : 'Không';
        final page = doc.pages.first;
        String mm(double pt) => (pt * 25.4 / 72).toStringAsFixed(0);
        file['Khổ trang đầu'] = '${mm(page.width)} × ${mm(page.height)} mm';
        return FileMetadata({'Tệp': file, 'PDF': await PdfService.readInfo(doc)}, null);
      } finally {
        await doc.dispose();
      }
    }

    final (w, h) = await ImageService.sizeOf(path);
    file['Kích thước'] = '$w × $h px (${(w * h / 1e6).toStringAsFixed(1)} MP)';
    final exif = await Exif.fromPath(path);
    try {
      final all = await exif.getAttributes() ?? {};
      final gps = await exif.getLatLong();
      return FileMetadata({
        'Tệp': file,
        ...groupExif(all),
      }, gps == null ? null : (gps.latitude, gps.longitude));
    } finally {
      await exif.close();
    }
  }
}

const _camera = {
  'Make', 'Model', 'LensMake', 'LensModel', 'Software', 'BodySerialNumber', 'LensSerialNumber', //
};
const _shot = {
  'FNumber', 'ApertureValue', 'ExposureTime', 'ShutterSpeedValue', 'ISOSpeedRatings', //
  'PhotographicSensitivity', 'FocalLength', 'FocalLengthIn35mmFilm', 'Flash', 'WhiteBalance',
  'ExposureProgram', 'ExposureBiasValue', 'MeteringMode', 'ExposureMode',
};

/// Gom thẻ EXIF thành nhóm dễ đọc, bỏ các giá trị rỗng.
Map<String, Map<String, String>> groupExif(Map<String, Object> attributes) {
  final out = {
    for (final g in ['Thiết bị', 'Thông số chụp', 'Thời gian', 'GPS', 'Khác'])
      g: <String, String>{},
  };
  for (final k in attributes.keys.toList()..sort()) {
    final v = '${attributes[k]}'.trim();
    if (v.isEmpty) continue;
    final group = switch (k) {
      _ when _camera.contains(k) => 'Thiết bị',
      _ when _shot.contains(k) => 'Thông số chụp',
      _ when k.startsWith('GPS') => 'GPS',
      _ when k.startsWith('DateTime') || k.startsWith('OffsetTime') || k.startsWith('SubSecTime') =>
        'Thời gian',
      _ => 'Khác',
    };
    out[group]![k] = k == 'ExposureTime' ? formatExposure(v) : v;
  }
  return out..removeWhere((_, m) => m.isEmpty);
}

/// 0.004 → 1/250 s
String formatExposure(String raw) {
  final v = double.tryParse(raw);
  if (v == null || v <= 0) return raw;
  return v >= 0.5 ? '${v.toStringAsFixed(1)} s' : '1/${(1 / v).round()} s';
}
