package com.natplayer.nat_player

import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.os.Build

/**
 * Queries Android's MediaCodecList for actual hardware decoder capabilities on
 * this Firestick / Android TV device so Jellyfin's /Items/{id}/PlaybackInfo
 * receives an accurate DeviceProfile (matching official Jellyfin Android TV).
 */
object DeviceCapabilitiesProbe {
    fun getCapabilities(): Map<String, Any> {
        var supportsHevc = false
        var supportsHevc10Bit = false
        var supportsHdr10 = false
        var supportsDolbyVision = false
        var supportsAv1 = false
        var supportsVp9 = false
        var supportsH26410Bit = false
        var maxWidth = 1920
        var maxHeight = 1080
        var maxH264Level = 41
        var maxHevcLevel = 120

        var supportsAc3 = false
        var supportsEac3 = false
        var supportsDts = false
        var supportsTrueHd = false
        var supportsOpus = false
        var supportsFlac = false

        try {
            val codecList = MediaCodecList(MediaCodecList.REGULAR_CODECS)
            for (info in codecList.codecInfos) {
                if (info.isEncoder) continue
                val nameLower = info.name.lowercase()
                val isSoftware = nameLower.startsWith("omx.google.") ||
                    nameLower.startsWith("c2.android.") ||
                    nameLower.contains(".sw.") ||
                    nameLower.contains("ffmpeg")

                for (type in info.supportedTypes) {
                    val mime = type.lowercase()

                    // Audio decoders (software audio decoding in ExoPlayer/Android is fine)
                    when (mime) {
                        "audio/ac3" -> supportsAc3 = true
                        "audio/eac3", "audio/eac3-joc" -> supportsEac3 = true
                        "audio/vnd.dts", "audio/vnd.dts.hd" -> supportsDts = true
                        "audio/true-hd" -> supportsTrueHd = true
                        "audio/opus" -> supportsOpus = true
                        "audio/flac" -> supportsFlac = true
                    }

                    // For video, only advertise codecs backed by real hardware decoders
                    if (isSoftware) continue

                    val caps = try {
                        info.getCapabilitiesForType(type)
                    } catch (_: Exception) {
                        continue
                    }

                    val videoCaps = caps.videoCapabilities
                    if (videoCaps != null) {
                        val w = videoCaps.supportedWidths.upper
                        val h = videoCaps.supportedHeights.upper
                        if (w >= 3840 && h >= 2160) {
                            maxWidth = maxOf(maxWidth, 3840)
                            maxHeight = maxOf(maxHeight, 2160)
                        }
                    }

                    when (mime) {
                        "video/avc" -> {
                            for (pl in caps.profileLevels) {
                                if (pl.profile == MediaCodecInfo.CodecProfileLevel.AVCProfileHigh10) {
                                    supportsH26410Bit = true
                                }
                                if (pl.level >= MediaCodecInfo.CodecProfileLevel.AVCLevel51) {
                                    maxH264Level = maxOf(maxH264Level, 51)
                                } else if (pl.level >= MediaCodecInfo.CodecProfileLevel.AVCLevel42) {
                                    maxH264Level = maxOf(maxH264Level, 42)
                                }
                            }
                        }

                        "video/hevc" -> {
                            supportsHevc = true
                            for (pl in caps.profileLevels) {
                                if (pl.profile == MediaCodecInfo.CodecProfileLevel.HEVCProfileMain10) {
                                    supportsHevc10Bit = true
                                }
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N &&
                                    pl.profile == MediaCodecInfo.CodecProfileLevel.HEVCProfileMain10HDR10
                                ) {
                                    supportsHevc10Bit = true
                                    supportsHdr10 = true
                                }
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
                                    pl.profile == MediaCodecInfo.CodecProfileLevel.HEVCProfileMain10HDR10Plus
                                ) {
                                    supportsHevc10Bit = true
                                    supportsHdr10 = true
                                }
                                if (pl.level >= MediaCodecInfo.CodecProfileLevel.HEVCMainTierLevel51) {
                                    maxHevcLevel = maxOf(maxHevcLevel, 153)
                                } else if (pl.level >= MediaCodecInfo.CodecProfileLevel.HEVCMainTierLevel5) {
                                    maxHevcLevel = maxOf(maxHevcLevel, 150)
                                }
                            }
                        }

                        "video/dolby-vision" -> {
                            supportsDolbyVision = true
                        }

                        "video/x-vnd.on2.vp9" -> {
                            supportsVp9 = true
                        }

                        "video/av01" -> {
                            supportsAv1 = true
                        }
                    }
                }
            }
        } catch (_: Exception) {
            // Safe conservative defaults already initialized above
        }

        return mapOf(
            "model" to Build.MODEL,
            "sdkInt" to Build.VERSION.SDK_INT,
            "supportsHevc" to supportsHevc,
            "supportsHevc10Bit" to supportsHevc10Bit,
            "supportsHdr10" to supportsHdr10,
            "supportsDolbyVision" to supportsDolbyVision,
            "supportsAv1" to supportsAv1,
            "supportsVp9" to supportsVp9,
            "supportsH26410Bit" to supportsH26410Bit,
            "maxWidth" to maxWidth,
            "maxHeight" to maxHeight,
            "maxH264Level" to maxH264Level,
            "maxHevcLevel" to maxHevcLevel,
            "supportsAc3" to supportsAc3,
            "supportsEac3" to supportsEac3,
            "supportsDts" to supportsDts,
            "supportsTrueHd" to supportsTrueHd,
            "supportsOpus" to supportsOpus,
            "supportsFlac" to supportsFlac,
        )
    }
}
