#if !defined INCLUDE_LIB_WATER_OPTICS
#define INCLUDE_LIB_WATER_OPTICS

#include "/lib/atmosphere/FogMedium.glsl"

#ifdef PER_BIOME_FOG
    uniform float waterTurbidity;
#endif

FogMedium GetWaterMedium() {
    vec3 absorption = vec3(WATER_ABSORPTION_R, WATER_ABSORPTION_G, WATER_ABSORPTION_B) * sRGB_2_Rec2020;
    vec3 scattering = vec3(WATER_SCATTERING_R, WATER_SCATTERING_G, WATER_SCATTERING_B) * sRGB_2_Rec2020 * 0.25;
    #ifdef PER_BIOME_FOG
        // Organic matter preferentially absorbs blue. Rain entrains more sediment in turbid water.
        absorption *= 1.0 + vec3(0.23, 0.35, 1.2) * waterTurbidity;
        scattering *= 1.0 + vec3(1.2, 1.2, 0.73) * waterTurbidity * (1.0 + wetnessCustom);
    #endif
    return FogMedium(absorption + scattering, scattering);
}

#ifdef WATER_CAUSTICS
    const bool waterCausticsEnabled = WATER_WAVE_HEIGHT > 0.0 && WATER_IOR != 1.0;
#else
    const bool waterCausticsEnabled = false;
#endif

//================================================================================================//

// Signed water slope and divergence in shadowcolor0.rgb, centered on code 128.
const vec3 waterShadowRange = vec3(0.18, 0.18, 1.0);
const float waterShadowZero = 128.0 * rcp255;

vec3 DecodeWaterShadow(vec3 data) {
    return (data - waterShadowZero) * (waterShadowRange * (255.0 / 127.0));
}

// Scale of refracted slope changes for small tilts of the water normal.
float WaterSlopeSpread(vec3 lightDir) {
    return WATER_WAVE_HEIGHT * saturate(1.0 - shadowDirWorld.y / maxEps(WATER_IOR * lightDir.y));
}

//================================================================================================//

// Unpolarized reflectance. n is the transmitted IOR divided by the incident IOR.
float WaterFresnel(float cosI, float n) {
    float n2 = n * n;
    float k = n2 - 1.0 + cosI * cosI;
    if (n == 1.0) return 0.0;
    if (k <= 0.0) return 1.0;
    float nCosT = sqrt(k);
    vec2 c = vec2(cosI, n2 * cosI);
    return 0.5 * sdot((c - nCosT) / (c + nCosT));
}

vec3 WaterLightDir(vec3 light) {
    return -refract(-light, vec3(0.0, 1.0, 0.0), 1.0 / WATER_IOR);
}

vec3 WaterLightDir() {
    return WaterLightDir(shadowDirWorld);
}

float WaterVerticalDepth(float shadowDepthDelta) {
    return max0(shadowDepthDelta * shadowProjectionInverse[2].z * 10.0 * shadowDirWorld.y);
}

#endif // INCLUDE_LIB_WATER_OPTICS
