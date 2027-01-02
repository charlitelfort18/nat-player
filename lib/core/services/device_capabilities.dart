import 'dart:io';

import 'package:flutter/services.dart';

import 'app_logger.dart';

/// Hardware video/audio capabilities queried from Android's MediaCodecList
/// so Jellyfin's /Items/{id}/PlaybackInfo receives an accurate DeviceProfile.
class AndroidDeviceCapabilities {
  const AndroidDeviceCapabilities({
    this.model = 'FireTV',
    this.sdkInt = 28,
    this.supportsHevc = true,
    this.supportsHevc10Bit = false,
    this.supportsHdr10 = false,
    this.supportsDolbyVision = false,
    this.supportsAv1 = false,
    this.supportsVp9 = true,
    this.supportsH26410Bit = false,
    this.maxWidth = 1920,
    this.maxHeight = 1080,
    this.maxH264Level = 41,
    this.maxHevcLevel = 120,
    this.supportsAc3 = true,
    this.supportsEac3 = true,
    this.supportsDts = false,
    this.supportsTrueHd = false,
    this.supportsOpus = true,
    this.supportsFlac = true,
  });

  final String model;
  final int sdkInt;
  final bool supportsHevc;
  final bool supportsHevc10Bit;
  final bool supportsHdr10;
  final bool supportsDolbyVision;
  final bool supportsAv1;
  final bool supportsVp9;
  final bool supportsH26410Bit;
  final int maxWidth;
  final int maxHeight;
  final int maxH264Level;
  final int maxHevcLevel;
  final bool supportsAc3;
  final bool supportsEac3;
  final bool supportsDts;
  final bool supportsTrueHd;
  final bool supportsOpus;
  final bool supportsFlac;

  factory AndroidDeviceCapabilities.fromMap(Map<Object?, Object?> map) {
    bool b(String k, bool fallback) => map[k] is bool ? map[k]! as bool : fallback;
    int i(String k, int fallback) => map[k] is num ? (map[k]! as num).toInt() : fallback;
    return AndroidDeviceCapabilities(
      model: map['model'] as String? ?? 'FireTV',
      sdkInt: i('sdkInt', 28),
      supportsHevc: b('supportsHevc', true),
      supportsHevc10Bit: b('supportsHevc10Bit', false),
      supportsHdr10: b('supportsHdr10', false),
      supportsDolbyVision: b('supportsDolbyVision', false),
      supportsAv1: b('supportsAv1', false),
      supportsVp9: b('supportsVp9', true),
      supportsH26410Bit: b('supportsH26410Bit', false),
      maxWidth: i('maxWidth', 1920),
      maxHeight: i('maxHeight', 1080),
      maxH264Level: i('maxH264Level', 41),
      maxHevcLevel: i('maxHevcLevel', 120),
      supportsAc3: b('supportsAc3', true),
      supportsEac3: b('supportsEac3', true),
      supportsDts: b('supportsDts', false),
      supportsTrueHd: b('supportsTrueHd', false),
      supportsOpus: b('supportsOpus', true),
      supportsFlac: b('supportsFlac', true),
    );
  }

  /// Builds a Jellyfin DeviceProfile matching the official Jellyfin Android TV
  /// ExoPlayer client so supported streams Direct Play untouched on SurfaceView
  /// while unsupported 10-bit/HDR/DV profiles transcode/tone-map cleanly server-side.
  Map<String, dynamic> toJellyfinDeviceProfile() {
    final videoCodecs = <String>[
      'h264',
      if (supportsHevc) 'hevc',
      if (supportsVp9) 'vp9',
      if (supportsAv1) 'av1',
    ];
    final audioCodecs = <String>[
      'aac',
      'mp3',
      'mp2',
      'vorbis',
      'pcm',
      'wav',
      if (supportsAc3) 'ac3',
      if (supportsEac3) 'eac3',
      if (supportsOpus) 'opus',
      if (supportsFlac) 'flac',
      if (supportsDts) 'dts',
      if (supportsTrueHd) 'truehd',
    ];

    final hevcRangeTypes = <String>[
      'SDR',
      if (supportsHdr10) ...['HDR10', 'HLG', 'HDR10Plus'],
      if (supportsDolbyVision) ...[
        'DOVI',
        'DOVIWithHDR10',
        'DOVIWithHLG',
        'DOVIWithSDR',
        'DOVIWithHDR10Plus',
      ],
    ];

    final codecProfiles = <Map<String, dynamic>>[
      {
        'Type': 'Video',
        'Codec': 'h264',
        'Conditions': [
          {
            'Condition': 'LessThanEqual',
            'Property': 'VideoBitDepth',
            'Value': supportsH26410Bit ? '10' : '8',
            'IsRequired': false,
          },
          {
            'Condition': 'LessThanEqual',
            'Property': 'VideoLevel',
            'Value': '$maxH264Level',
            'IsRequired': false,
          },
          {
            'Condition': 'LessThanEqual',
            'Property': 'Width',
            'Value': '$maxWidth',
            'IsRequired': true,
          },
          {
            'Condition': 'LessThanEqual',
            'Property': 'Height',
            'Value': '$maxHeight',
            'IsRequired': true,
          },
        ],
      },
      if (supportsHevc)
        {
          'Type': 'Video',
          'Codec': 'hevc',
          'Conditions': [
            {
              'Condition': 'LessThanEqual',
              'Property': 'VideoBitDepth',
              'Value': supportsHevc10Bit ? '10' : '8',
              'IsRequired': true,
            },
            {
              'Condition': 'LessThanEqual',
              'Property': 'VideoLevel',
              'Value': '$maxHevcLevel',
              'IsRequired': false,
            },
            {
              'Condition': 'EqualsAny',
              'Property': 'VideoRangeType',
              'Value': hevcRangeTypes.join('|'),
              'IsRequired': true,
            },
            {
              'Condition': 'LessThanEqual',
              'Property': 'Width',
              'Value': '$maxWidth',
              'IsRequired': true,
            },
            {
              'Condition': 'LessThanEqual',
              'Property': 'Height',
              'Value': '$maxHeight',
              'IsRequired': true,
            },
          ],
        },
    ];

    return {
      'Name': 'NAT Player (AndroidTV ExoPlayer - $model)',
      'MaxStreamingBitrate': 120000000,
      'MaxStaticBitrate': 120000000,
      'DirectPlayProfiles': [
        {
          'Container': 'mkv,mp4,m4v,mov,ts,mpegts,webm',
          'Type': 'Video',
          'VideoCodec': videoCodecs.join(','),
          'AudioCodec': audioCodecs.join(','),
        },
        {
          'Container': 'mp3,aac,m4a,flac,opus,ogg,wav',
          'Type': 'Audio',
        },
      ],
      'TranscodingProfiles': [
        {
          'Container': 'ts',
          'Type': 'Video',
          'VideoCodec': 'h264',
          'AudioCodec': [
            'aac',
            if (supportsAc3) 'ac3',
            if (supportsEac3) 'eac3',
            'mp3',
          ].join(','),
          'Protocol': 'hls',
          'Context': 'Streaming',
          'SegmentLength': 6,
          'MinSegments': 2,
          'BreakOnNonKeyFrames': true,
        },
      ],
      'CodecProfiles': codecProfiles,
      'SubtitleProfiles': [
        {'Format': 'srt', 'Method': 'Embed'},
        {'Format': 'srt', 'Method': 'External'},
        {'Format': 'subrip', 'Method': 'Embed'},
        {'Format': 'subrip', 'Method': 'External'},
        {'Format': 'vtt', 'Method': 'Embed'},
        {'Format': 'vtt', 'Method': 'External'},
        {'Format': 'ass', 'Method': 'Embed'},
        {'Format': 'ass', 'Method': 'External'},
        {'Format': 'ssa', 'Method': 'Embed'},
        {'Format': 'ssa', 'Method': 'External'},
        {'Format': 'pgssub', 'Method': 'Embed'},
        {'Format': 'dvdsub', 'Method': 'Embed'},
      ],
    };
  }
}

class DeviceCapabilitiesService {
  static const _channel =
      MethodChannel('com.natplayer.nat_player/device_capabilities');
  static AndroidDeviceCapabilities? _cached;

  static Future<AndroidDeviceCapabilities> getAndroidCapabilities() async {
    if (_cached != null) return _cached!;
    if (!Platform.isAndroid) {
      return const AndroidDeviceCapabilities();
    }
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'getCapabilities',
      );
      if (raw != null) {
        _cached = AndroidDeviceCapabilities.fromMap(raw);
        AppLogger.instance.log(
          'PLAYER',
          'Hardware codecs (${_cached!.model}): HEVC=${_cached!.supportsHevc}, '
              '10bit=${_cached!.supportsHevc10Bit}, HDR10=${_cached!.supportsHdr10}, '
              'DV=${_cached!.supportsDolbyVision}, max=${_cached!.maxWidth}x${_cached!.maxHeight}',
        );
        return _cached!;
      }
    } catch (e) {
      AppLogger.instance.log('PLAYER', 'Codec probe fallback: $e');
    }
    _cached = const AndroidDeviceCapabilities();
    return _cached!;
  }
}
