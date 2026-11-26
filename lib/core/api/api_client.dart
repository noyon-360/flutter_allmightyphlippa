// lib/core/network/api_client.dart

import 'dart:async';
import '../services/viewer_profile_service.dart';
import 'dart:convert';
import 'package:dartz/dartz.dart';
import 'package:dio/dio.dart';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart' hide FormData;

import '../../features/auth/screens/login_screen.dart';
import '../../features/notifications/services/notification_inbox_service.dart';
import '../common/models/base_response.dart';
import '../common/models/network_failure.dart';
import '../common/models/network_success.dart';
import '../constants/api_constants.dart';
import '../services/api_cache_service.dart';
import '../services/auth_storage_service.dart';
import '../services/connectivity_service.dart';
import '../services/request_queue_service.dart';
import '../services/revenuecat_service.dart';
import 'dio_error_handler.dart';
import 'package:flutx_core/core/debug_print.dart';

class ApiClient {
  late final Dio _dio;
  late final ConnectivityService _connectivityService;
  late final ApiCacheService _cacheService;

  bool _isRefreshing = false;
  bool _isLoggingOut = false;
  final List<Completer<bool>> _pendingRequests = [];
  final Completer<void> _initCompleter = Completer<void>();

  // Singleton instance
  static final ApiClient _instance = ApiClient._internal();
  factory ApiClient() => _instance;

  // final SecureStoreServices _secureStoreServices = SecureStoreServices();
  final AuthStorageService _authStorageService = AuthStorageService();

  // factory ApiClient() {
  //   _instance ??= ApiClient._internal();
  //   _instance!._initialize();
  //   return _instance!;
  // }

  bool _isInitialized = false;

  ApiClient._internal() {
    _init();
  }

  Future<void> _init() async {
    if (!_isInitialized) {
      await _initialize();
      _isInitialized = true;
    }
    if (!_initCompleter.isCompleted) {
      _initCompleter.complete();
    }
  }

  Future<void> _initialize() async {
    // Initialize connectivity service with error handling
    try {
      _connectivityService = ConnectivityService.instance;
      await _connectivityService.initialize();
    } catch (e) {
      if (kDebugMode) DPrint.log("Using fallback connectivity: $e");
      // _connectivityService = _FallbackConnectivityService();
    }

    _cacheService = ApiCacheService();
    try {
      await _cacheService.initialize();
    } catch (e) {
      DPrint.error("Failed to initialize ApiCacheService, continuing without cache: $e");
    }

    _dio = Dio(
      BaseOptions(
        baseUrl: ApiConstants.baseDomain,
        connectTimeout: const Duration(seconds: 60),
        receiveTimeout: const Duration(seconds: 60),
        sendTimeout: const Duration(seconds: 60),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        validateStatus: (status) => status != null && status < 400,
      ),
    );
  }

  /// Check connectivity before making requests
  Future<Either<NetworkFailure, void>> _checkConnectivity() async {
    if (!_connectivityService.isConnected) {
      // Try to wait for connection briefly
      try {
        await _connectivityService.waitForConnection(
          timeout: const Duration(seconds: 2),
        );
      } catch (e) {
        return const Left(NoInternetFailure());
      }
    }
    return const Right(null);
  }

  /// Refresh token method
  Future<bool> _refreshToken() async {
    try {
      final refreshToken = await _authStorageService.getRefreshToken();
      DPrint.info("Refreshing ...");

      if (refreshToken == null) {
        // No refresh token and no access token means nobody was logged in
        // (e.g. first launch, still on Welcome) — there's no session to end,
        // and navigating to Login here would pull the user off Welcome.
        if (await _authStorageService.getAccessToken() != null) {
          await _logout();
        }
        return false;
      }

      // The backend keeps one session per device; the device id lets it move
      // a pre-upgrade (single-token) session onto this device.
      final response = await _dio.post(
        ApiConstants.auth.refreshToken,
        data: {'refreshToken': refreshToken},
        options: Options(
          headers: {
            'X-Device-ID': await _authStorageService.getOrCreateDeviceId(),
          },
        ),
      );

      final baseResponse = BaseResponse<Map<String, dynamic>>.fromJson(
        response.data,
        (json) => json,
      );

      DPrint.log(
        "🔄 Refresh Token Response -> ${ApiConstants.auth.refreshToken} ${response.statusCode} ${response.data}",
      );

      if (baseResponse.success && baseResponse.data != null) {
        final newAccessToken = baseResponse.data!['accessToken'] as String?;
        final newRefreshToken = baseResponse.data!['refreshToken'] as String?;

        if (newAccessToken == null || newRefreshToken == null) {
          DPrint.error("Refresh token response missing accessToken or refreshToken");
          return false;
        }

        await _authStorageService.storeAccessToken(accessToken: newAccessToken);
        await _authStorageService.storeRefreshToken(
          refreshToken: newRefreshToken,
        );

        return true;
      }

      // success == false means the refresh token itself is rejected by the server
      await _logout();
      return false;
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      DPrint.error("Refresh token DioException: $e | status: $status");
      // Only logout when the server explicitly rejects the refresh token
      if (status == 401 || status == 403) {
        await _logout();
      }
      // For 500s, timeouts, or network errors — don't logout, just fail
      return false;
    } catch (e) {
      // Unexpected errors (e.g. JSON parse) — don't logout, just fail silently
      DPrint.error("Refresh token unexpected error: $e");
      return false;
    }
  }

  Future<void> _logout() async {
    if (_isLoggingOut) return;
    _isLoggingOut = true;
    try {
      if (Get.isRegistered<RevenueCatService>()) {
        await Get.find<RevenueCatService>().logoutUser();
      }
      if (Get.isRegistered<NotificationInboxService>()) {
        await NotificationInboxService.to.clear();
      }
      await _authStorageService.clearAuthData();
      await Future.delayed(Duration.zero);
      // Requests still in flight when the user logs out come back 401 and land
      // here while LoginScreen is already showing. Pushing a second one makes
      // GetX delete the LoginController the visible screen is using (and
      // dispose its text fields), so only navigate if we're not there yet.
      if (Get.currentRoute != '/LoginScreen') {
        Get.offAll(() => LoginScreen(), transition: Transition.leftToRight);
      }
      // Intentionally NOT resetting _isLoggingOut here — guard stays active
      // until the user successfully logs in via resetLogoutState(), preventing
      // duplicate navigations from concurrent in-flight 403 responses.
    } catch (e) {
      DPrint.error("Logout error: $e");
      _isLoggingOut = false;
    }
  }

  /// Call this after a successful login so the 403 guard is re-armed.
  void resetLogoutState() {
    _isLoggingOut = false;
  }

  /// Main request method using Either
  Future<Either<NetworkFailure, NetworkSuccess<T>>> _request<T>({
    required String method,
    required String endpoint,
    required T Function(dynamic) fromJsonT,
    dynamic data,
    FormData? fromData,
    Map<String, dynamic>? queryParameters,
    Options? options,
    Duration? cacheDuration,
    CancelToken? cancelToken,
    ProgressCallback? onSendProgress,
    ProgressCallback? onReceiveProgress,
  }) async {
    await _initCompleter.future;

    final bool isGet = method.toUpperCase() == 'GET';
    final bool cache = isGet && cacheDuration != null;
    final connectivityCheck = await _checkConnectivity();
    if (connectivityCheck.isLeft()) {
      if (cache) {
        final cachedData = await _cacheService.getCachedData(
          endpoint,
          requestData: queryParameters,
        );

        if (cachedData != null) {
          DPrint.info('Serving cached data for $endpoint (offline)');
          return Right(
            NetworkSuccess<T>(
              data: fromJsonT(cachedData),
              message: 'Served from cache (offline)',
              statusCode: 200,
              isFromCache: true,
            ),
          );
        }
      }
      return const Left(NoInternetFailure());
    }

    try {
      if (_isRefreshing) {
        final completer = Completer<bool>();
        _pendingRequests.add(completer);
        final refreshed = await completer.future;
        if (!refreshed) {
          return const Left(UnauthorizedFailure(message: 'Session expired', statusCode: 401));
        }
      }

      options = await _addAuthHeader(options);

      if (data != null) {
        DPrint.log("🛜 Api Endpoint -> $method ||=> $endpoint \n Data: $data");
      } else if (fromData != null) {
        DPrint.log(
          "🛜 Api Endpoint -> $method ||=> $endpoint \n FormData: $fromData",
        );
      } else {
        DPrint.warn("No Data");
      }

      final requestData = fromData ?? data;

      final response = await _dio.request(
        endpoint,
        data: requestData,
        queryParameters: queryParameters,
        options: options..method = method,
        cancelToken: cancelToken,
        onSendProgress: onSendProgress,
        onReceiveProgress: onReceiveProgress,
      );

      DPrint.log(
        "☁️  BASE Response -> $method ||=> ${response.statusCode} ||=> Api: $endpoint \n Api: ${response.data}",
      );

      final baseResponse = BaseResponse<T>.fromJson(response.data, fromJsonT);

      // final data = (baseResponse.data as T);

      if (baseResponse.success) {
        final message = baseResponse.message;
        final statusCode = response.statusCode ?? 200;

        final successResult = NetworkSuccess<T>(
          data: baseResponse.data as T,
          message: message,
          statusCode: statusCode,
        );

        // 4. Cache the fresh response if it's a cached GET request
        if (cache) {
          final rawResponseData = response.data as Map<String, dynamic>?;
          final dataToCache = rawResponseData?['data'];

          if (dataToCache != null) {
            await _cacheService.cacheData(
              endpoint,
              data: dataToCache,
              requestData: queryParameters,
              cacheDuration: cacheDuration,
            );
            DPrint.info('Cached fresh response for $endpoint');
          }
        }

        return Right(successResult);
      }

      return Left(
        ServerFailure(
          message: baseResponse.combinedErrorMessage,
          statusCode: response.statusCode ?? 400,
        ),
      );
    } on DioException catch (error) {
      // DPrint.error("Api DioException : $error");
      if (error.response?.statusCode == 401 && !_isRefreshing) {
        _isRefreshing = true;
        bool refreshed = false;
        try {
          refreshed = await _refreshToken();
          if (refreshed) {
            return _request<T>(
              method: method,
              endpoint: endpoint,
              fromJsonT: fromJsonT,
              data: data,
              queryParameters: queryParameters,
              options: options,
              cancelToken: cancelToken,
              onSendProgress: onSendProgress,
              onReceiveProgress: onReceiveProgress,
            );
          }
        } finally {
          _isRefreshing = false;
          for (var completer in _pendingRequests) {
            completer.complete(refreshed);
          }
          _pendingRequests.clear();
        }
      }

      // Device session kicked: another device logged in on this account
      if (error.response?.statusCode == 403) {
        final msg = (error.response?.data as Map<String, dynamic>?)?['message'] as String? ?? '';
        if (msg.toLowerCase().contains('device')) {
          if (!_isLoggingOut) {
            Get.snackbar(
              'Session Ended',
              'Your account is now active on another device.',
              duration: const Duration(seconds: 4),
            );
          }
          await _logout();
        }
      }

      return Left(_handleDioError(error));
    } catch (e) {
      DPrint.log("Unexpected error: $e");
      return const Left(
        UnknownFailure(message: "An unexpected error occurred"),
      );
    }
  }

  /// Stream-based request method for "Cache-first then Remote"
  Stream<Either<NetworkFailure, NetworkSuccess<T>>> _streamRequest<T>({
    required String method,
    required String endpoint,
    required T Function(dynamic) fromJsonT,
    dynamic data,
    FormData? fromData,
    Map<String, dynamic>? queryParameters,
    Options? options,
    Duration? cacheDuration,
    bool forceEmitRemote = false,
    CancelToken? cancelToken,
    ProgressCallback? onSendProgress,
    ProgressCallback? onReceiveProgress,
  }) async* {
    await _initCompleter.future;

    final bool isGet = method.toUpperCase() == 'GET';
    final bool cache = isGet && cacheDuration != null;
    dynamic cachedRawData;

    // 1. Emit cached data if available
    if (cache) {
      cachedRawData = await _cacheService.getCachedData(
        endpoint,
        requestData: queryParameters,
      );

      if (cachedRawData != null) {
        DPrint.info('Serving cached data stream for $endpoint');
        yield Right(
          NetworkSuccess<T>(
            data: fromJsonT(cachedRawData),
            message: 'Served from cache',
            statusCode: 200,
            isFromCache: true,
          ),
        );
      }
    }

    // 2. Perform network request
    final result = await _request<T>(
      method: method,
      endpoint: endpoint,
      fromJsonT: fromJsonT,
      data: data,
      fromData: fromData,
      queryParameters: queryParameters,
      options: options,
      cacheDuration: cacheDuration,
      cancelToken: cancelToken,
      onSendProgress: onSendProgress,
      onReceiveProgress: onReceiveProgress,
    );

    if (result.isRight()) {
      final success = result.getOrElse(
        () => throw Exception("Should not happen"),
      );
      final remoteRawData = (await _cacheService.getCachedData(
        endpoint,
        requestData: queryParameters,
      )); // Get what was just cached in _request

      // logic to check if data is updated
      bool isUpdated = true;
      if (cachedRawData != null && remoteRawData != null) {
        isUpdated = _isDataUpdated(cachedRawData, remoteRawData);
      }

      if (isUpdated || cachedRawData == null || forceEmitRemote) {
        DPrint.info(
          'Serving remote data stream for $endpoint (Updated: $isUpdated, Forced: $forceEmitRemote)',
        );
        yield Right(success);
      } else {
        DPrint.info(
          'Remote data is same as cache for $endpoint, skipping emission',
        );
      }
    } else {
      // If error but we already showed cache, we might want to just stop or show error
      // The user said: "if any problem in remote data ... try to show the remote data first"
      // Wait, if there's a problem, we can't show remote data.
      // I'll yield the failure so the UI can handle it (e.g. snackbar) while still showing cache.
      yield result;
    }
  }

  bool _isDataUpdated(dynamic oldData, dynamic newData) {
    try {
      if (oldData is Map && newData is Map) {
        // Check updatedAt if available
        final oldUpdate = oldData['updatedAt'];
        final newUpdate = newData['updatedAt'];
        if (oldUpdate != null && newUpdate != null) {
          return oldUpdate.toString() != newUpdate.toString();
        }
      }
      // Fallback to full content comparison
      return jsonEncode(oldData) != jsonEncode(newData);
    } catch (e) {
      return true; // Assume updated if error in comparison
    }
  }

  /// HTTP Methods using Either
  Future<Either<NetworkFailure, NetworkSuccess<T>>> get<T>({
    required String endpoint,
    Map<String, dynamic>? queryParameters,
    required T Function(dynamic) fromJsonT,
    Options? options,
    CancelToken? cancelToken,
    Duration? cacheDuration,
    ProgressCallback? onReceiveProgress,
  }) => _request(
    method: 'GET',
    endpoint: endpoint,
    fromJsonT: fromJsonT,
    queryParameters: queryParameters,
    options: options,
    cancelToken: cancelToken,
    cacheDuration: cacheDuration,
    onReceiveProgress: onReceiveProgress,
  );

  Stream<Either<NetworkFailure, NetworkSuccess<T>>> getStream<T>({
    required String endpoint,
    Map<String, dynamic>? queryParameters,
    required T Function(dynamic) fromJsonT,
    Options? options,
    CancelToken? cancelToken,
    Duration? cacheDuration,
    bool forceEmitRemote = false,
    ProgressCallback? onReceiveProgress,
  }) => _streamRequest(
    method: 'GET',
    endpoint: endpoint,
    fromJsonT: fromJsonT,
    queryParameters: queryParameters,
    options: options,
    cancelToken: cancelToken,
    cacheDuration: cacheDuration,
    forceEmitRemote: forceEmitRemote,
    onReceiveProgress: onReceiveProgress,
  );

  /// Generic request method for background/queued requests where type doesn't matter
  Future<Either<NetworkFailure, NetworkSuccess<dynamic>>> requestGeneric({
    required String method,
    required String endpoint,
    dynamic data,
  }) async {
    return _request<dynamic>(
      method: method,
      endpoint: endpoint,
      fromJsonT: (json) => json,
      data: data,
    );
  }

  /// Updated mutation methods with queuing support
  Future<Either<NetworkFailure, NetworkSuccess<T>>> post<T>({
    required String endpoint,
    dynamic data,
    required T Function(dynamic) fromJsonT,
    Options? options,
    CancelToken? cancelToken,
    ProgressCallback? onSendProgress,
    FormData? formData,
    List<String>? invalidatePaths,
    bool useQueue = false,
  }) async {
    final connectivity = await _checkConnectivity();
    if (connectivity.isLeft() && useQueue) {
      Get.find<RequestQueueService>().addToQueue(
        method: 'POST',
        endpoint: endpoint,
        data: data,
      );
      return const Left(
        NoInternetFailure(),
      ); // We return failure but it's queued
    }

    final result = await _request(
      method: 'POST',
      endpoint: endpoint,
      fromJsonT: fromJsonT,
      data: data,
      options: options,
      cancelToken: cancelToken,
      onSendProgress: onSendProgress,
      fromData: formData,
    );

    if (result.isRight() && invalidatePaths != null) {
      for (final path in invalidatePaths) {
        await _cacheService.clearCache(path);
      }
    }

    return result;
  }

  Future<Either<NetworkFailure, NetworkSuccess<T>>> patch<T>({
    required String endpoint,
    dynamic data,
    required T Function(dynamic) fromJsonT,
    Options? options,
    CancelToken? cancelToken,
    FormData? formData,
    List<String>? invalidatePaths,
    bool useQueue = false,
  }) async {
    final connectivity = await _checkConnectivity();
    if (connectivity.isLeft() && useQueue) {
      Get.find<RequestQueueService>().addToQueue(
        method: 'PATCH',
        endpoint: endpoint,
        data: data,
      );
      return const Left(NoInternetFailure());
    }

    final result = await _request(
      method: 'PATCH',
      endpoint: endpoint,
      fromJsonT: fromJsonT,
      data: data,
      options: options,
      cancelToken: cancelToken,
      fromData: formData,
    );

    if (result.isRight() && invalidatePaths != null) {
      for (final path in invalidatePaths) {
        await _cacheService.clearCache(path);
      }
    }

    return result;
  }

  Future<Either<NetworkFailure, NetworkSuccess<T>>> put<T>({
    required String endpoint,
    dynamic data,
    required T Function(dynamic) fromJsonT,
    Options? options,
    CancelToken? cancelToken,
    FormData? formData,
    List<String>? invalidatePaths,
    bool useQueue = false,
  }) async {
    final connectivity = await _checkConnectivity();
    if (connectivity.isLeft() && useQueue) {
      Get.find<RequestQueueService>().addToQueue(
        method: 'PUT',
        endpoint: endpoint,
        data: data,
      );
      return const Left(NoInternetFailure());
    }

    final result = await _request(
      method: 'PUT',
      endpoint: endpoint,
      fromJsonT: fromJsonT,
      data: data,
      options: options,
      cancelToken: cancelToken,
      fromData: formData,
    );

    if (result.isRight() && invalidatePaths != null) {
      for (final path in invalidatePaths) {
        await _cacheService.clearCache(path);
      }
    }

    return result;
  }

  Future<Either<NetworkFailure, NetworkSuccess<T>>> delete<T>({
    required String endpoint,
    dynamic data,
    required T Function(dynamic) fromJsonT,
    Options? options,
    CancelToken? cancelToken,
    FormData? formData,
    List<String>? invalidatePaths,
    bool useQueue = false,
  }) async {
    final connectivity = await _checkConnectivity();
    if (connectivity.isLeft() && useQueue) {
      Get.find<RequestQueueService>().addToQueue(
        method: 'DELETE',
        endpoint: endpoint,
        data: data,
      );
      return const Left(NoInternetFailure());
    }

    final result = await _request(
      method: 'DELETE',
      endpoint: endpoint,
      fromJsonT: fromJsonT,
      data: data,
      options: options,
      cancelToken: cancelToken,
      fromData: formData,
    );

    if (result.isRight() && invalidatePaths != null) {
      for (final path in invalidatePaths) {
        await _cacheService.clearCache(path);
      }
    }

    return result;
  }

  /// Helper Methods
  Future<Options> _addAuthHeader(Options? options) async {
    options ??= Options();

    final accessToken = await _authStorageService.getAccessToken();
    final deviceId = await _authStorageService.getOrCreateDeviceId();

    if (kDebugMode) DPrint.log("Current Access Token: $accessToken");

    options.headers ??= {};
    if (accessToken != null) {
      options.headers!['Authorization'] = 'Bearer $accessToken';
    }
    options.headers!['X-Device-ID'] = deviceId;
    // Viewer profile ("Who's Watching"); without it the backend uses the
    // account's main profile.
    final profileId = Get.isRegistered<ViewerProfileService>()
        ? Get.find<ViewerProfileService>().headerProfileId
        : null;
    if (profileId != null && profileId.isNotEmpty) {
      options.headers!['X-Profile-ID'] = profileId;
    }

    if (kDebugMode) DPrint.log("Authorization header : ${options.headers}");
    return options;
  }

  /// Updated error handling to return NetworkFailure instead of ApiResult
  NetworkFailure _handleDioError(DioException error) {
    // The profile in use was deleted on another device: ask again.
    final body = error.response?.data;
    if (error.response?.statusCode == 409 &&
        body is Map &&
        '${body['message']}'.contains('PROFILE_NOT_FOUND') &&
        Get.isRegistered<ViewerProfileService>()) {
      Get.find<ViewerProfileService>().handleProfileGone();
    }
    // Check if we have a response with error details
    if (error.response != null) {
      if (kDebugMode) DPrint.log("** Dio Error: ${error.response!.data}");
      try {
        final responseData = error.response?.data;
        if (responseData is Map) {
          if (responseData.containsKey('errorSources')) {
            final baseResponse = BaseResponse<void>.fromJson(
              responseData as Map<String, dynamic>,
              (json) {},
            );

            // Check if it's validation errors
            if (baseResponse.errorSources != null &&
                baseResponse.errorSources!.isNotEmpty) {
              return ValidationFailure(
                message: baseResponse.combinedErrorMessage,
                errors: baseResponse.errorSources!
                    .map((e) => e.message)
                    .toList(),
                statusCode: error.response?.statusCode ?? 400,
              );
            }

            return ServerFailure(
              message: baseResponse.combinedErrorMessage,
              statusCode: error.response?.statusCode ?? 400,
            );
          }
          if (responseData.containsKey('message')) {
            return ServerFailure(
              message: responseData['message'] as String,
              statusCode: error.response?.statusCode ?? 400,
            );
          }
        }
      } catch (e) {
        DPrint.log("Error parsing error response: $e");
      }
    }

    // Handle specific error types
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return TimeoutFailure(
          message: dioErrorToUserMessage(error),
          statusCode: error.response?.statusCode ?? 408,
        );

      case DioExceptionType.connectionError:
        return const ConnectionFailure(message: "No internet connection");

      default:
        if (error.response?.statusCode == 401) {
          return UnauthorizedFailure(
            message: dioErrorToUserMessage(error),
            statusCode: 401,
          );
        }

        return ServerFailure(
          message: dioErrorToUserMessage(error),
          statusCode: error.response?.statusCode ?? 0,
        );
    }
  }

  /// Get connectivity service instance
  ConnectivityService get connectivityService => _connectivityService;
}
