import 'dart:async';
import 'dart:convert';

import 'package:bananada/core/config/app_env.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

/// User-facing error raised during photo selection, compression, or upload.
class PhotoUploadException implements Exception {
  const PhotoUploadException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Contract for selecting, compressing (EXIF-free), and uploading photos to
/// the `upload-photo` Edge Function.
abstract interface class PhotoUploadService {
  Future<UploadedPhoto?> pickAndUpload({
    required ImageSource source,
    required String? accessToken,
    String purpose = 'point',
  });
}

/// Production [PhotoUploadService] that strips EXIF locally via
/// [FlutterImageCompress] (WebP with JPEG fallback) and sends `full` + `thumb`
/// multipart files to the `upload-photo` Edge Function.
class DefaultPhotoUploadService implements PhotoUploadService {
  DefaultPhotoUploadService({
    ImagePicker? picker,
    http.Client? httpClient,
    this.uploadTimeout = const Duration(seconds: 25),
  })  : _picker = picker ?? ImagePicker(),
        _httpClient = httpClient ?? http.Client();

  final ImagePicker _picker;
  final http.Client _httpClient;
  final Duration uploadTimeout;

  static const int _fullMaxEdge = 1440;
  static const int _fullQuality = 82;
  static const int _thumbMaxEdge = 320;
  static const int _thumbQuality = 76;
  static const int _maxFullBytes = 2 * 1024 * 1024;
  static const int _maxThumbBytes = 400 * 1024;

  @override
  Future<UploadedPhoto?> pickAndUpload({
    required ImageSource source,
    required String? accessToken,
    String purpose = 'point',
  }) async {
    final uploadUri = AppEnv.uploadPhotoUri;
    if (uploadUri == null) {
      throw const PhotoUploadException(
        'Загрузка фото доступна только при подключённом облаке Supabase.',
      );
    }

    final token = accessToken?.trim() ?? '';
    if (token.isEmpty) {
      throw const PhotoUploadException(
        'Войдите в аккаунт, чтобы прикреплять фотографии.',
      );
    }

    XFile? picked;
    try {
      picked = await _picker.pickImage(source: source);
    } on PlatformException {
      throw PhotoUploadException(
        source == ImageSource.camera
            ? 'Нет доступа к камере. Разрешите камеру в настройках телефона или выберите фото из галереи.'
            : 'Нет доступа к галерее. Разрешите доступ к фотографиям в настройках телефона.',
      );
    } catch (_) {
      throw const PhotoUploadException(
        'Не удалось открыть выбор фотографии. Попробуйте ещё раз.',
      );
    }
    if (picked == null) {
      return null;
    }

    var fullBuffer = await _compressVariant(
      picked,
      maxEdge: _fullMaxEdge,
      quality: _fullQuality,
    );
    if (fullBuffer.bytes.length > _maxFullBytes) {
      fullBuffer = await _compressVariant(
        picked,
        maxEdge: 1080,
        quality: 68,
      );
    }
    if (fullBuffer.bytes.length > _maxFullBytes) {
      throw const PhotoUploadException(
        'Фотография слишком большая даже после сжатия (более 2 МБ). Попробуйте другой снимок.',
      );
    }

    var thumbBuffer = await _compressVariant(
      picked,
      maxEdge: _thumbMaxEdge,
      quality: _thumbQuality,
    );
    if (thumbBuffer.bytes.length > _maxThumbBytes) {
      thumbBuffer = await _compressVariant(
        picked,
        maxEdge: 240,
        quality: 65,
      );
    }
    final includeThumb = thumbBuffer.bytes.length <= _maxThumbBytes;

    final request = http.MultipartRequest('POST', uploadUri)
      ..headers['Authorization'] = 'Bearer $token'
      ..headers['apikey'] = AppEnv.supabasePublishableKey
      ..fields['purpose'] = purpose
      ..files.add(
        http.MultipartFile.fromBytes(
          'full',
          fullBuffer.bytes,
          filename: 'full.${fullBuffer.ext}',
        ),
      );
    if (includeThumb) {
      request.files.add(
        http.MultipartFile.fromBytes(
          'thumb',
          thumbBuffer.bytes,
          filename: 'thumb.${thumbBuffer.ext}',
        ),
      );
    }

    http.StreamedResponse streamed;
    String bodyText;
    try {
      streamed = await _httpClient.send(request).timeout(uploadTimeout);
      bodyText = await streamed.stream.bytesToString().timeout(uploadTimeout);
    } on TimeoutException {
      throw const PhotoUploadException(
        'Загрузка фото заняла слишком много времени. Проверьте связь и попробуйте снова.',
      );
    } catch (_) {
      throw const PhotoUploadException(
        'Не удалось отправить фото. Проверьте подключение к интернету.',
      );
    }

    final status = streamed.statusCode;

    if (status == 401) {
      throw const PhotoUploadException(
        'Сессия истекла. Войдите в аккаунт повторно и загрузите фото.',
      );
    }
    if (status == 403) {
      throw const PhotoUploadException(
        'Загрузка фото сейчас недоступна для вашего аккаунта.',
      );
    }
    if (status == 413) {
      throw const PhotoUploadException(
        'Файл слишком большой даже после сжатия. Попробуйте другое фото.',
      );
    }
    if (status == 429) {
      throw const PhotoUploadException(
        'Достигнут суточный лимит загрузки фотографий. Попробуйте завтра.',
      );
    }
    if (status < 200 || status >= 300) {
      throw const PhotoUploadException(
        'Сервер не смог обработать фото. Попробуйте ещё раз.',
      );
    }

    final dynamic decoded = _tryDecodeJson(bodyText);
    if (decoded is! Map<String, dynamic> || decoded['ok'] != true) {
      throw const PhotoUploadException(
        'Некорректный ответ сервера при загрузке фотографии.',
      );
    }

    final fullPath = (decoded['full_path'] as String?)?.trim() ?? '';
    final thumbPath = (decoded['thumb_path'] as String?)?.trim() ?? fullPath;
    if (fullPath.isEmpty) {
      throw const PhotoUploadException(
        'Сервер не вернул путь к загруженной фотографии.',
      );
    }

    return UploadedPhoto(
      bucket: (decoded['bucket'] as String?) ?? 'point-photos',
      fullPath: fullPath,
      thumbPath: thumbPath,
      publicFullUrl: decoded['public_full_url'] as String?,
      publicThumbUrl: decoded['public_thumb_url'] as String?,
      localPreviewBytes: thumbBuffer.bytes,
    );
  }

  Future<_CompressedBuffer> _compressVariant(
    XFile source, {
    required int maxEdge,
    required int quality,
  }) async {
    try {
      final webpBytes = await FlutterImageCompress.compressWithFile(
        source.path,
        minWidth: maxEdge,
        minHeight: maxEdge,
        quality: quality,
        autoCorrectionAngle: true,
        keepExif: false,
        format: CompressFormat.webp,
      );
      if (webpBytes != null && webpBytes.isNotEmpty) {
        return _CompressedBuffer(bytes: webpBytes, ext: 'webp');
      }
    } catch (_) {
      // Fall back to JPEG below on devices without WebP encoder support.
    }

    try {
      final jpegBytes = await FlutterImageCompress.compressWithFile(
        source.path,
        minWidth: maxEdge,
        minHeight: maxEdge,
        quality: quality,
        autoCorrectionAngle: true,
        keepExif: false,
        format: CompressFormat.jpeg,
      );
      if (jpegBytes != null && jpegBytes.isNotEmpty) {
        return _CompressedBuffer(bytes: jpegBytes, ext: 'jpg');
      }
    } catch (_) {
      // Final fallback reads raw bytes (server still validates & strips EXIF).
    }

    final rawBytes = await source.readAsBytes();
    if (rawBytes.isEmpty) {
      throw const PhotoUploadException('Выбранный файл оказался пустым.');
    }
    return _CompressedBuffer(bytes: rawBytes, ext: 'jpg');
  }

  static dynamic _tryDecodeJson(String text) {
    try {
      return jsonDecode(text);
    } catch (_) {
      return null;
    }
  }
}

final class _CompressedBuffer {
  const _CompressedBuffer({
    required this.bytes,
    required this.ext,
  });

  final Uint8List bytes;
  final String ext;
}
