import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/services/api_service.dart';
import '../models/lpk_model.dart';
import '../../../course/data/models/course_model.dart';
import '../../../../core/widgets/organisms/hero_banner.dart';

class HomeRepository {
  final ApiClient apiClient;

  HomeRepository({required this.apiClient});

  Future<List<CourseModel>> getCourses({
    String? search,
    String? category,
    int perPage = 50,
  }) async {
    try {
      final response = await apiClient.get(
        '/courses',
        queryParameters: {
          'per_page': perPage,
          if (search != null && search.isNotEmpty)
            'search': search,

          if (category != null && category.isNotEmpty)
            'category': category,
        },
      );

      List<dynamic> data = [];

      if (response.data is List) {
        data = response.data;
      } else if (response.data is Map) {
  if (response.data['data'] is List) {
    data = response.data['data'];
  } else if (response.data['data'] is Map &&
      response.data['data']['data'] is List) {
    data = response.data['data']['data'];
  }
}

      if (kDebugMode) {
        debugPrint('COURSES PARSED LENGTH: ${data.length}');
      }

      return data
          .map((json) => CourseModel.fromJson(json))
          .toList();
    } on DioException catch (e) {
      if (kDebugMode) debugPrint('DioException getCourses: ${e.message}');
      return [];
    } catch (e) {
      if (kDebugMode) debugPrint('Exception getCourses: $e');
      return [];
    }
  }

  Future<List<LpkModel>> getLpks({
    String? search,
    String? location,
    int perPage = 50,
  }) async {
    try {
      final response = await apiClient.get(
        '/lpks',
        queryParameters: {
          'per_page': perPage,
          if (search != null && search.isNotEmpty)
            'search': search,

          if (location != null &&
              location.isNotEmpty &&
              location != 'Semua')
            'location': location,
        },
      );

      List<dynamic> data = [];

      if (response.data is List) {
        data = response.data;
      } else if (response.data is Map) {
        if (response.data['data'] is List) {
          data = response.data['data'];
        } else if (response.data['data'] is Map &&
            response.data['data']['data'] is List) {
          data = response.data['data']['data'];
        }
      }

      final result = <LpkModel>[];

for (final item in data) {
  try {
    result.add(LpkModel.fromJson(item));
  } catch (e) {
    if (kDebugMode) debugPrint('ERROR PARSING LPK: $e');
  }
}

return result;
    } on DioException catch (e) {
      if (kDebugMode) debugPrint('DioException getLpks: ${e.message}');
      return [];
    } catch (e) {
      if (kDebugMode) debugPrint('Exception getLpks: $e');
      return [];
    }
  }

  Future<List<BannerItem>> getBanners() async {
    try {
      final response = await apiClient.get('/banners');

      List<dynamic> data = [];

      if (response.data is Map &&
          response.data['data'] is List) {
        data = response.data['data'];
      }

      return data.map((item) {
    return BannerItem(
      id: item['id']?.toString() ?? '',
      title: item['title']?.toString() ?? '',
      subtitle: item['subtitle']?.toString(),
      imageUrl: ApiService.toFullUrl(item['image_url']?.toString() ?? ''),
      tag: 'Promo',
    );
  }).toList();
    } catch (e) {
      if (kDebugMode) debugPrint('ERROR GET BANNERS: $e');
      return [];
    }
  }
}