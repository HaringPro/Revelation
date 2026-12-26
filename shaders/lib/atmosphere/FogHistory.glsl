#if !defined INCLUDE_LIB_ATMOSPHERE_FOG_HISTORY
#define INCLUDE_LIB_ATMOSPHERE_FOG_HISTORY

uniform usampler2D fogHistoryTex;

struct FogSample {
    mat2x3 fog;       // In-scattering and transmission. Water stores the source only.
    float pathLength;
    uint waterTag;    // 0 air, 1 submerged, 2 exits through the surface.
    vec2 stats;       // Effective frame count and relative noise.
};

uint WaterFogTag(bool waterMask, float dirY) {
    return waterMask && dirY > 0.0 ? 2u : 1u;
}

float FogPathLength(float viewDistance) {
    #ifdef DIMENSION_NETHER
        if (isEyeInWater == 0) return min(viewDistance, min(128.0, lodRenderDist));
    #endif
    return min(viewDistance, lodRenderDist);
}

//================================================================================================//

// Clamp within one frame before adding its horizontal atlas offset.
ivec2 FogHistoryTexel(ivec2 cell, int frame) {
    cell = clamp(cell, ivec2(0), ivec2(scaledHalfViewSize) - 1);
    return cell + ivec2((frame & 1) * int(scaledHalfViewSize.x), 0);
}

// RGBA32UI history
// XY  scattering.rgb, transmission.r (FP16 pairs)
// Z   transmission.gb in air, exit tag in water
// W   signed path length (negative in water), low 12 bits hold frames (5) and noise (7)
const uint fogPathMask = 0xfffff000u;

uvec4 PackFogHistory(FogSample ray) {
    vec3 color = clamp(ray.fog[0], 0.0, FP16_MAX);
    vec3 transmission = saturate(ray.fog[1]);
    bool water = ray.waterTag != 0u;
    uint path = floatBitsToUint(water ? -ray.pathLength : ray.pathLength);
    uint stats = uint(round(ray.stats.x)) | (uint(round(saturate(ray.stats.y) * 127.0)) << 5u);
    return uvec4(
        packHalf2x16(color.rg), packHalf2x16(vec2(color.b, transmission.r)),
        water ? ray.waterTag : packHalf2x16(transmission.gb), ((path + 0x800u) & fogPathMask) | stats
    );
}

uvec4 FetchFog(ivec2 cell, int frame) {
    return texelFetch(fogHistoryTex, FogHistoryTexel(cell, frame), 0);
}

//================================================================================================//

float FogHistoryPath(uvec4 data) {
    return abs(uintBitsToFloat(data.w & fogPathMask));
}

uint FogHistoryTag(uvec4 data) {
    return int(data.w) < 0 ? data.z : 0u;
}

vec2 FogHistoryStats(uvec4 data) {
    return vec2(data.w & 31u, (data.w >> 5u) & 127u) * vec2(1.0, 1.0 / 127.0);
}

mat2x3 UnpackFog(uvec4 data) {
    vec2 br = unpackHalf2x16(data.y);
    vec3 light = vec3(unpackHalf2x16(data.x), br.x);
    vec3 transmission = vec3(br.y, unpackHalf2x16(data.z));
    return mat2x3(light, transmission);
}

#endif // INCLUDE_LIB_ATMOSPHERE_FOG_HISTORY
