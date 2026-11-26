import '../../../core/api/api_client.dart';
import '../../../core/api/network_result.dart';
import '../../../core/constants/api_constants.dart';
import '../models/viewer_profile.dart';
import 'viewer_profile_repo.dart';

class ViewerProfileRepoImpl implements ViewerProfileRepo {
  final ApiClient _apiClient;

  ViewerProfileRepoImpl({required ApiClient apiClient}) : _apiClient = apiClient;

  @override
  NetworkResult<ViewerProfileList> list() => _apiClient.get(
    endpoint: ApiConstants.viewerProfiles.list,
    fromJsonT: (json) =>
        ViewerProfileList.fromJson(Map<String, dynamic>.from(json)),
  );

  @override
  NetworkResult<ViewerProfile> create({
    required String name,
    required String avatar,
  }) => _apiClient.post(
    endpoint: ApiConstants.viewerProfiles.create,
    data: {'name': name, 'avatar': avatar},
    fromJsonT: (json) =>
        ViewerProfile.fromJson(Map<String, dynamic>.from(json)),
  );

  @override
  NetworkResult<ViewerProfile> update(String id, {String? name, String? avatar}) =>
      _apiClient.patch(
        endpoint: ApiConstants.viewerProfiles.byId(id),
        data: {'name': ?name, 'avatar': ?avatar},
        fromJsonT: (json) =>
            ViewerProfile.fromJson(Map<String, dynamic>.from(json)),
      );

  @override
  NetworkResult<void> delete(String id) => _apiClient.delete(
    endpoint: ApiConstants.viewerProfiles.byId(id),
    fromJsonT: (_) {},
  );
}
