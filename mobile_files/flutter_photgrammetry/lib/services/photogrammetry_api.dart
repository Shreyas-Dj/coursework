import 'package:dio/dio.dart';

import '../models/job.dart';
import 'app_preferences.dart';

class PhotogrammetryApi {
  PhotogrammetryApi() : _dio = _sharedDio;

  static final Dio _sharedDio = Dio(
    BaseOptions(
      baseUrl: AppPreferences.serverBaseUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );

  final Dio _dio;

  static void setBaseUrl(String value) {
    _sharedDio.options.baseUrl = value.trim().replaceFirst(RegExp(r'/+$'), '');
  }

  String get baseUrl => _dio.options.baseUrl;

  Future<void> checkHealth() async {
    await _dio.get<void>('/health');
  }

  static Future<void> testHealthAt(String baseUrl) async {
    final client = Dio(
      BaseOptions(
        baseUrl: baseUrl.trim().replaceFirst(RegExp(r'/+$'), ''),
        connectTimeout: const Duration(seconds: 5),
        receiveTimeout: const Duration(seconds: 5),
      ),
    );
    await client.get<void>('/health');
  }

  Future<List<Job>> listJobs() async {
    final response = await _dio.get<List<dynamic>>('/jobs');
    final data = response.data;
    if (data == null) {
      throw const FormatException('The server returned an empty job list.');
    }

    return data.map((item) {
      if (item is! Map<String, dynamic>) {
        throw const FormatException('The server returned an invalid job.');
      }
      return Job.fromJson(item);
    }).toList();
  }

  Future<Job> createJob({
    required String projectName,
    required String objectSize,
    required String outputFormat,
    required String meshDensity,
    required List<String> photoPaths,
  }) async {
    final photos = await Future.wait(
      photoPaths.indexed.map(
        (entry) => MultipartFile.fromFile(
          entry.$2,
          filename: 'photo_${entry.$1 + 1}.jpg',
          contentType: DioMediaType('image', 'jpeg'),
        ),
      ),
    );
    final form = FormData.fromMap({
      'project_name': projectName,
      'object_size': objectSize.toLowerCase(),
      'output_format': outputFormat.toLowerCase(),
      'mesh_density': meshDensity.toLowerCase(),
      'files': photos,
    });

    final response = await _dio.post<Map<String, dynamic>>(
      '/jobs',
      data: form,
      options: Options(
        sendTimeout: const Duration(hours: 2),
        receiveTimeout: const Duration(seconds: 30),
      ),
    );
    final data = response.data;
    if (data == null || data['job_id'] is! String) {
      throw const FormatException(
        'The server returned an invalid job response.',
      );
    }
    return Job.fromJson(data);
  }
}
