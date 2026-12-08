import 'package:dio/dio.dart';

import '../models/job.dart';

class PhotogrammetryApi {
  PhotogrammetryApi()
    : _dio = Dio(
        BaseOptions(
          baseUrl: const String.fromEnvironment(
            'API_BASE_URL',
            defaultValue: 'http://10.0.2.2:8000',
          ),
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 30),
        ),
      );

  final Dio _dio;

  String get baseUrl => _dio.options.baseUrl;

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
