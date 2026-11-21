import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:zhuxiang_app/app/config/app_config.dart';
import 'package:zhuxiang_app/app/config/app_env.dart';
import 'package:zhuxiang_app/features/house/data/models/immersive_tour.dart';
import 'package:zhuxiang_app/features/house/presentation/immersive_tour_payload.dart';

void main() {
  final originalEnv = AppConfig.currentEnv;
  tearDown(() => AppConfig.initialize(env: originalEnv));

  ImmersiveTour fixture() => ImmersiveTour.fromJson({
    'tourId': 'tour1',
    'houseId': 'house1',
    'title': 'Test tour',
    'coverImageUrl': '/api/uploads/immersive/cover.jpg',
    'floorPlanUrl': '/uploads/immersive/floor.jpg',
    'scenes': [
      {
        'sceneId': 'panorama',
        'renderMode': 'PANORAMA',
        'images': [
          {
            'imageId': 'panorama1',
            'imageUrl': '/api/uploads/immersive/panorama.jpg',
            'hotspots': [
              {'targetImageUrl': '/api/uploads/immersive/next.jpg'},
            ],
          },
        ],
        'hotspots': [
          {'targetImageUrl': '/api/uploads/immersive/scene-next.jpg'},
        ],
      },
      {
        'sceneId': 'photo',
        'renderMode': 'PHOTO',
        'images': [
          {'imageId': 'photo1', 'imageUrl': 'uploads/immersive/photo.jpg'},
          {
            'imageId': 'cdn',
            'imageUrl': 'https://cdn.example.com/photo.jpg?sign=abc',
          },
        ],
      },
    ],
  });

  test(
    'WebView receives absolute URLs for panorama, photo, plan and hotspots',
    () {
      AppConfig.initialize(env: AppEnv.prod);
      final tour = fixture();
      final payload =
          jsonDecode(jsonEncode(buildImmersiveTourPayload(tour)))
              as Map<String, dynamic>;
      final panorama = payload['scenes'][0];
      final photo = payload['scenes'][1];
      expect(
        payload['coverImageUrl'],
        'https://liuzongxian.top/api/uploads/immersive/cover.jpg',
      );
      expect(
        payload['floorPlanUrl'],
        'https://liuzongxian.top/api/uploads/immersive/floor.jpg',
      );
      expect(
        panorama['images'][0]['imageUrl'],
        'https://liuzongxian.top/api/uploads/immersive/panorama.jpg',
      );
      expect(
        photo['images'][0]['imageUrl'],
        'https://liuzongxian.top/api/uploads/immersive/photo.jpg',
      );
      expect(
        photo['images'][1]['imageUrl'],
        'https://cdn.example.com/photo.jpg?sign=abc',
      );
      expect(
        panorama['images'][0]['hotspots'][0]['targetImageUrl'],
        'https://liuzongxian.top/api/uploads/immersive/next.jpg',
      );
      expect(
        panorama['hotspots'][0]['targetImageUrl'],
        'https://liuzongxian.top/api/uploads/immersive/scene-next.jpg',
      );
      expect(
        tour.scenes.first.images.first.imageUrl,
        '/api/uploads/immersive/panorama.jpg',
      );
    },
  );

  test(
    'WebView URLs follow the selected environment and preserve empty images',
    () {
      for (final env in AppEnv.values) {
        AppConfig.initialize(env: env);
        final payload = buildImmersiveTourPayload(fixture());
        final url = Uri.parse(
          payload['scenes'][0]['images'][0]['imageUrl'] as String,
        );
        expect(url.origin, Uri.parse(AppConfig.baseUrl).origin);
      }
      expect(
        buildImmersiveTourPayload(
          const ImmersiveTour(
            tourId: 'empty',
            houseId: 'house',
            title: 'Empty',
          ),
        )['coverImageUrl'],
        '',
      );
    },
  );
}
