#if !defined INCLUDE_LIB_WATER_INTERFACE
#define INCLUDE_LIB_WATER_INTERFACE

// colortex12 is RGBA16. Reserve the upper half of R for water and keep its
// view depth independent of the opaque layer that the refracted ray will hit.
// Alpha preserves this interface when a nearer pane of glass is drawn.
vec4 PackWaterInterface(float viewDepth, vec2 octNormal, float skylight) {
    float depth = 0.5 + log2(1.0 + viewDepth) * rcp(32.0);
    float normal = float(Pack2x8U(octNormal * 0.5 + 0.5)) * rcp(65535.0);
    return vec4(depth, normal, skylight, 1.0);
}

vec3 WaterInterfaceNormal(vec4 data) {
    return OctDecodeUnorm(Unpack2x8U(uint(data.y * 65535.0 + 0.5)));
}

float WaterBackFraction(vec4 data, float frontZ, float backZ) {
    if (data.w < 0.5 || data.x < 0.5 || backZ >= frontZ) return 0.0;
    float surfaceZ = 1.0 - exp2((data.x - 0.5) * 32.0);
    // The refracted texel may belong to water in front of the glass. Allow
    // half a logarithmic UNORM16 depth step for touching surfaces.
    if (surfaceZ > frontZ + 0.00017 * (1.0 - frontZ)) return 0.0;
    return saturate((surfaceZ - backZ) / (frontZ - backZ));
}

#endif // INCLUDE_LIB_WATER_INTERFACE
