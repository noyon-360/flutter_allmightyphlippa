import '../../../core/api/network_result.dart';
import '../models/viewer_profile.dart';

abstract class ViewerProfileRepo {
  NetworkResult<ViewerProfileList> list();
  NetworkResult<ViewerProfile> create({required String name, required String avatar});
  NetworkResult<ViewerProfile> update(
    String id, {
    String? name,
    String? avatar,
  });
  NetworkResult<void> delete(String id);
}
